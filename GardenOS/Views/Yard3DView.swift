import SwiftUI
import SwiftData
import simd
import UniformTypeIdentifiers

/// Which way the 3D view is facing. Kept apart from the screen's own state so turning the view only redraws the compass.
@Observable @MainActor
final class YardHeading {
    var degrees = 0.0
}

/// The bed or zone being dragged right now. Kept apart from the screen's own state so a drag only redraws its readout.
@Observable @MainActor
final class YardLiveDrag {
    var move: YardMove?
}

/// The yard in 3D, built from an iPhone scan: turn it, move the sun, and drag beds around on the real ground.
struct Yard3DView: View {
    /// Lets the Today panel jump to other screens.
    @Binding var appSection: AppSection?
    @Environment(ScanStore.self) private var scans
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.undoManager) private var undo
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query(sort: \SunZone.sortOrder) private var zones: [SunZone]
    @Query private var obstructions: [Obstruction]
    @Query private var soils: [SoilProfile]
    @Query(sort: \YardPlant.name) private var plants: [YardPlant]
    @Query(sort: \WaterLine.name) private var waterLines: [WaterLine]

    @AppStorage("yard3D.look") private var look = YardLook.photo
    @AppStorage("yard3D.showSun") private var showSun = true
    @AppStorage("yard3D.showSunPath") private var showSunPath = true
    @AppStorage("yard3D.showTraced") private var showTraced = true
    @AppStorage("yard3D.showZones") private var showZones = true
    @State private var day = Date.now
    @State private var hour = Yard3DView.startingHour
    @State private var period: SunExposure.Period = .coolSeason
    @State private var selectedBed: PersistentIdentifier?
    @State private var selectedZone: PersistentIdentifier?
    @State private var selectedPlant: PersistentIdentifier?
    /// Drawing a loop around something that is already growing in the yard.
    @State private var marking = false
    /// A loop or a drop waiting to be named.
    @State private var identifying: PlantArea?
    @State private var confirmingPlantDelete = false
    /// A traced tree, building, fence or panel array picked in the yard.
    @State private var selectedObstacle: PersistentIdentifier?
    @State private var confirmingObstacleDelete = false
    @State private var selectedLine: PersistentIdentifier?
    /// Laying a water line point by point.
    @State private var drawingWater = false
    @State private var draftPoints: [SIMD2<Double>] = []
    @State private var draftLine: DraftLine?
    @State private var confirmingLineDelete = false
    @State private var live = YardLiveDrag()
    /// What the last drop did, in a sentence. Fades after a few seconds.
    @State private var notice: String?
    @State private var placingBed = false
    @State private var aligning = false
    @State private var slideStepFt = 1.0
    @State private var cameraMoves = 0
    @State private var camera = YardCamera.wholeYard
    @State private var heading = YardHeading()
    @State private var preparing = false
    @State private var inspectorShown = true
    @State private var showControls = true
    @State private var showHelp = false
    @State private var confirmingDelete = false
    @State private var confirmingRemoveScan = false
    @State private var importing = false
    @State private var importProblem: String?

    init(selection: Binding<AppSection?>) { _appSection = selection }

    private static let scanType = UTType(filenameExtension: "glb") ?? .data
    private var frame: LocalFrame { Home.frame }
    private var casters: [ShadeCaster] { ShadeCaster.all(obstructions, plants, frame: frame) }
    private var bed: GardenBed? { beds.first { $0.persistentModelID == selectedBed } }
    private var zone: SunZone? { zones.first { $0.persistentModelID == selectedZone } }
    private var plant: YardPlant? { plants.first { $0.persistentModelID == selectedPlant } }
    private var line: WaterLine? { waterLines.first { $0.persistentModelID == selectedLine } }
    private var obstruction: Obstruction? { showTraced ? obstructions.first { $0.persistentModelID == selectedObstacle } : nil }
    /// The plants drawn in the yard, in the order the 3D view numbers them.
    private var shownPlants: [YardPlant] { plants.filter(\.isActive) }
    /// The zones drawn in the yard, in the order the 3D view numbers them.
    private var shownZones: [SunZone] { showZones ? zones.filter { $0.footprint != nil } : [] }
    /// The direction the house's walls run. Beds being turned click into line with it.
    private var houseDeg: Double {
        obstructions.first { $0.kind == .building && $0.name.hasPrefix("House") }?.rotationDeg ?? GardenProfile.current.houseRotationDeg
    }

    /// Now if the sun is up, otherwise midday, so the yard doesn't open in the dark.
    private static var startingHour: Double {
        let up = SolarCalculator.position(at: .now, latitude: Home.latitude, longitude: Home.longitude).elevation > 5
        guard up else { return 12 }
        var calendar = Calendar.current
        calendar.timeZone = SolarCalculator.tz
        let parts = calendar.dateComponents([.hour, .minute], from: .now)
        return Double(parts.hour ?? 12) + (Double(parts.minute ?? 0) / 15).rounded() / 4
    }

    private var sunDate: Date { SolarCalculator.startOfLocalDay(day).addingTimeInterval(hour * 3600) }
    private var sun: SunPosition { SolarCalculator.position(at: sunDate, latitude: Home.latitude, longitude: Home.longitude) }

    private var config: YardSceneConfig {
        var c = YardSceneConfig()
        c.scanID = scans.loaded?.file.id
        c.alignment = scans.alignment
        c.look = look
        c.sunDate = sunDate
        c.showSun = showSun
        c.showSunPath = showSunPath
        c.aligning = aligning
        c.cameraMoves = cameraMoves
        c.camera = camera
        c.beds = beds.map {
            YardBedShape(name: $0.name, position: frame.toXY($0.coordinate), widthM: $0.widthFt * 0.3048, lengthM: $0.lengthFt * 0.3048,
                         rotationDeg: $0.rotationDeg, selected: $0.persistentModelID == selectedBed, tiers: $0.isTower ? $0.tiers : 0)
        }
        c.zones = shownZones.compactMap { z in
            z.footprint.map {
                let r = ZonePlacement.rect($0, frame: frame)
                return YardZoneShape(name: z.name, position: r.center, widthM: r.widthM, lengthM: r.lengthM, rotationDeg: r.rotationDeg,
                                     selected: z.persistentModelID == selectedZone)
            }
        }
        c.plants = shownPlants.map {
            YardPlantShape(name: $0.name, position: frame.toXY($0.coordinate), heightM: $0.heightFt * 0.3048, spreadM: $0.spreadFt * 0.3048,
                           lengthM: $0.lengthFt * 0.3048, rotationDeg: $0.rotationDeg, kind: $0.kind, isRun: $0.isRun,
                           selected: $0.persistentModelID == selectedPlant)
        }
        c.waterLines = waterLines.map {
            YardWaterLineShape(name: $0.name, points: $0.points.map { frame.toXY($0) }, kind: $0.kind,
                               selected: $0.persistentModelID == selectedLine, running: WaterRunner.shared.endTime(for: $0.valveEntity) != nil)
        }
        c.draftLine = draftPoints
        c.arranging = !placingBed && !app.pickingSpot && !marking && !drawingWater
        c.marking = marking
        c.houseDeg = houseDeg
        if showTraced {
            c.obstacles = obstructions.map {
                YardObstacleShape(name: $0.name, selected: $0.persistentModelID == selectedObstacle,
                                  outline: $0.kind == .boundary, glow: $0.kind == .habitat, fixedWidth: $0.kind == .fence,
                                  position: frame.toXY($0.coordinate), heightM: $0.heightFt * 0.3048, isTree: !$0.kind.isRectangular,
                                  radiusM: $0.radiusFt * 0.3048, widthM: $0.widthFt * 0.3048, lengthM: $0.lengthFt * 0.3048, rotationDeg: $0.rotationDeg)
            }
        }
        return c
    }

    var body: some View {
        content
            .inspector(isPresented: $inspectorShown) {
                inspector
                    .scrollContentBackground(.hidden)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .inspectorColumnWidth(min: 290, ideal: 330, max: 420)
            }
            .toolbar {
                ToolbarItemGroup {
                    Toggle(isOn: $placingBed) { Label("Add Bed", systemImage: "square.dashed") }
                        .help("Add a bed: turn this on, then click the ground where the bed goes")
                        .disabled(scans.loaded == nil || aligning || app.pickingSpot || marking)
                    Toggle(isOn: $marking) { Label("Mark a Plant", systemImage: "lasso") }
                        .help("Mark something already growing here: turn this on, then drag a loop around it on the ground")
                        .disabled(scans.loaded == nil || aligning || app.pickingSpot || placingBed || drawingWater)
                    Toggle(isOn: $drawingWater) { Label("Draw Water Line", systemImage: "drop.triangle") }
                        .help("Lay misters, drip line or sprinklers: turn this on, click along the ground where the line runs, then press Done")
                        .disabled(scans.loaded == nil || aligning || app.pickingSpot || placingBed || marking)
                    Button { moveCamera(.wholeYard) } label: { Label("Reset View", systemImage: "arrow.counterclockwise") }
                        .help("Go back to the starting view: the whole yard from the south, looking north")
                        .disabled(scans.loaded == nil)
                    Button { moveCamera(.straightDown) } label: { Label("Top View", systemImage: "map") }
                        .help("Look straight down, like a map")
                        .disabled(scans.loaded == nil)
                    Button { undo?.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                        .help(undo?.canUndo == true ? (undo?.undoMenuItemTitle ?? "Undo") + " (⌘Z)" : "Nothing to undo yet. Moving or turning a bed can be undone here.")
                        .disabled(undo?.canUndo != true)
                    Button { showHelp.toggle() } label: { Label("How to Use the 3D Yard", systemImage: "questionmark.circle") }
                        .help("How to use the 3D yard")
                        .popover(isPresented: $showHelp, arrowEdge: .bottom) { help }
                    Button { inspectorShown.toggle() } label: { Label("Side Panel", systemImage: "sidebar.right") }
                        .help(inspectorShown ? "Hide the side panel" : "Show the side panel")
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [Self.scanType]) { result in
                if case .success(let url) = result { add(url) }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first(where: { $0.pathExtension.lowercased() == "glb" }) else { return false }
                add(url)
                return true
            }
            .alert("Garden OS couldn't use that file", isPresented: Binding(get: { importProblem != nil }, set: { if !$0 { importProblem = nil } })) {
                Button("OK") {}
            } message: {
                Text(importProblem ?? "")
            }
            .confirmDelete("Delete \(bed?.name ?? "this bed")?", message: deleteMessage, isPresented: $confirmingDelete, action: deleteBed)
            .confirmDelete("Delete \(plant?.name ?? "this plant")?", message: "It comes off the map and stops casting shade. This can't be undone.",
                           isPresented: $confirmingPlantDelete, action: deletePlant)
            .confirmDelete("Delete \(obstruction?.name ?? "this shape")?", message: "It comes off the yard and the Sun Map and stops casting shade. This can't be undone.",
                           isPresented: $confirmingObstacleDelete, action: deleteObstacle)
            // Picking anything else lets go of the traced shape.
            .onChange(of: [selectedBed, selectedZone, selectedPlant, selectedLine]) { _, now in if now.contains(where: { $0 != nil }) { selectedObstacle = nil } }
            .confirmDelete("Delete \(line?.name ?? "this water line")?", message: "The beds and plants on it are taken off its valve. Nothing changes in Home Assistant. This can't be undone.",
                           isPresented: $confirmingLineDelete, action: deleteLine)
            .sheet(item: $draftLine) { d in
                WaterLineSheet(points: d.points) { l in
                    draftPoints = []
                    selectedBed = nil; selectedZone = nil; selectedPlant = nil
                    selectedLine = l.persistentModelID
                    inspectorShown = true
                    notice = "\(l.name) is on the map. Run it from the side panel, or from a watering to-do."
                }
            }
            .onChange(of: drawingWater) { _, on in if !on && draftLine == nil { draftPoints = [] } }
            .onChange(of: draftLine == nil) { _, closed in if closed { draftPoints = [] } }
            .sheet(item: $identifying) { area in
                IdentifyPlantSheet(area: area) { p in
                    selectedBed = nil; selectedZone = nil
                    selectedPlant = p.persistentModelID
                    inspectorShown = true
                    notice = "\(p.name) is on the map and counts toward shade now."
                }
            }
            .confirmDelete("Remove this scan?", message: "The scan file is removed from Garden OS. The copy you added it from isn't touched.",
                           isPresented: $confirmingRemoveScan) {
                if let s = scans.selected { scans.remove(s) }
            }
            .onChange(of: scans.selectedID) { aligning = false; placingBed = false; marking = false }
            .onAppear(perform: showTarget)
            .onChange(of: app.target) { showTarget() }
            .task(id: notice) {
                guard notice != nil else { return }
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { withAnimation { notice = nil } }
            }
            #if DEBUG
            .task {
                // Capture aids for `-uiSnapshots`: `-uiYardHour 16.5`, `-uiYardTop YES`, `-uiYardAlign YES`,
                // `-uiYardBed 0` and `-uiYardZone 1` (select the first bed, the second zone).
                let d = UserDefaults.standard
                if d.object(forKey: "uiYardBed") != nil, beds.indices.contains(d.integer(forKey: "uiYardBed")) { selectedBed = beds[d.integer(forKey: "uiYardBed")].persistentModelID }
                if d.object(forKey: "uiYardZone") != nil, zones.indices.contains(d.integer(forKey: "uiYardZone")) { selectedZone = zones[d.integer(forKey: "uiYardZone")].persistentModelID }
                if d.object(forKey: "uiYardHour") != nil { hour = d.double(forKey: "uiYardHour") }
                if d.bool(forKey: "uiYardTop") { moveCamera(.straightDown) }
                if d.bool(forKey: "uiYardAlign") { aligning = true }
                if d.bool(forKey: "uiYardPlace") { placingBed = true }
                if d.bool(forKey: "uiYardPick") { app.pickingSpot = true }
                if d.bool(forKey: "uiYardMark") { marking = true }
                // `-uiYardSeedPlant YES` puts a sample tree and hedge in the garden for screen captures; `-uiYardPlant 0` selects one.
                // Only ever on the throwaway copy that `-uiSnapshots` works on, never on the real garden.
                if d.bool(forKey: "uiYardSeedPlant"), UISnapshots.requested, plants.isEmpty {
                    let t = frame.toCoord(SIMD2(14, -12)), h = frame.toCoord(SIMD2(9, 3))
                    context.insert(YardPlant(name: "Tangelo", catalogID: "tangelo", kind: .tree, latitude: t.latitude, longitude: t.longitude, heightFt: 12, spreadFt: 10, variety: "Minneola"))
                    context.insert(YardPlant(name: "Podocarpus", catalogID: "podocarpus", kind: .hedge, latitude: h.latitude, longitude: h.longitude, heightFt: 6, spreadFt: 3,
                                             lengthFt: 20, rotationDeg: houseDeg.truncatingRemainder(dividingBy: 180)))
                    try? context.save()
                }
                // `-uiYardSeedShapes YES` drops a sample fence and property line, as the strip at the bottom would
                // (throwaway copy only).
                if d.bool(forKey: "uiYardSeedShapes"), UISnapshots.requested, !obstructions.contains(where: { $0.kind == .boundary }) {
                    dropped("boundary", at: SIMD2(2, -2))
                    dropped("fence", at: SIMD2(16, 4))
                    try? await Task.sleep(for: .milliseconds(300))
                }
                // `-uiYardTower YES` drops a sample planter tower with a few pockets planted (throwaway copy only).
                if d.bool(forKey: "uiYardTower"), UISnapshots.requested, !beds.contains(where: \.isTower) {
                    dropped("tower", at: SIMD2(9, -7))
                    try? await Task.sleep(for: .milliseconds(300))
                    if let t = beds.first(where: \.isTower) {
                        for (n, id) in ["lettuce", "basil", "strawberry", "tomato", "parsley"].enumerated() {
                            let p = Planting(cropID: id, datePlanted: .now.addingTimeInterval(-Double(20 + n * 6) * 86400), quantity: 1, bed: t)
                            context.insert(p); p.slot = [0, 1, 4, 18, 9][n]
                        }
                        try? context.save()
                    }
                }
                // `-uiYardSeedHabitat YES` drops a sample seedling habitat with tomato seedlings in it (throwaway copy only).
                if d.bool(forKey: "uiYardSeedHabitat"), UISnapshots.requested, !obstructions.contains(where: { $0.kind == .habitat }) {
                    dropped("habitat", at: SIMD2(3, 2))
                    try? await Task.sleep(for: .milliseconds(300))
                    if let h = obstructions.first(where: { $0.kind == .habitat }) {
                        let t = SeedTray(cropID: "tomato", variety: "Brandywine Pink", dateSown: .now.addingTimeInterval(-2 * 86400), count: 12, place: .house)
                        context.insert(t); t.habitat = h
                        h.lightEntity = "switch.grow_light"
                        try? context.save()
                    }
                }
                // `-uiYardShape 0` selects a traced shape (in name order), as a click on it would.
                if d.object(forKey: "uiYardShape") != nil {
                    try? await Task.sleep(for: .seconds(1))
                    let sorted = obstructions.sorted { $0.name < $1.name }, i = d.integer(forKey: "uiYardShape")
                    if sorted.indices.contains(i) { select(sorted[i]) }
                }
                if d.object(forKey: "uiYardPlant") != nil {
                    try? await Task.sleep(for: .seconds(1))
                    let i = d.integer(forKey: "uiYardPlant")
                    if shownPlants.indices.contains(i) { clicked(.plant(i)) }
                }
                // `-uiYardSeedWater YES` lays a sample mister line in the side yard (throwaway copy only); `-uiYardLine 0` selects it.
                if d.bool(forKey: "uiYardSeedWater"), UISnapshots.requested, waterLines.isEmpty {
                    let pts = [SIMD2(9.5, 1.0), SIMD2(10.5, 5.0), SIMD2(11.5, 9.0), SIMD2(12.5, 13.0)].map { frame.toCoord($0) }
                    let l = WaterLine(name: "Side-yard misters", kind: .mister, valveEntity: "switch.mist_control", points: pts, ratePerHour: 0.3)
                    context.insert(l)
                    for b in beds { b.waterSwitch = l.valveEntity; b.applicationRateInPerHr = l.ratePerHour }
                    try? context.save()
                }
                if d.object(forKey: "uiYardLine") != nil {
                    try? await Task.sleep(for: .seconds(1))
                    let i = d.integer(forKey: "uiYardLine")
                    if waterLines.indices.contains(i) { clicked(.water(i)) }
                }
                if d.bool(forKey: "uiYardDrawWater") { drawingWater = true; draftPoints = [SIMD2(6, -14), SIMD2(10, -14.5)] }
            }
            #endif
    }

    // MARK: The 3D view

    @ViewBuilder private var content: some View {
        switch scans.status {
        case .empty:
            ContentUnavailableView {
                Label("No 3D scan of your yard yet", systemImage: "cube.transparent")
            } description: {
                Text("Scan the yard with a scanning app on an iPhone Pro, export the scan as a GLB file, and add it here. Garden OS then shows the yard in 3D and uses the scan to work out shade.")
            } actions: {
                Button("Add Scan…") { importing = true }
            }
        case .failed(let why):
            ContentUnavailableView {
                Label("This scan couldn't be opened", systemImage: "exclamationmark.triangle")
            } description: {
                Text(why)
            } actions: {
                Button("Add Scan…") { importing = true }
            }
        case .loading:
            ProgressView("Reading the scan…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            YardSceneView(config: config, scan: scans.loaded, onHit: clicked, onDrag: { [live] in live.move = $0 }, onMoved: moved,
                          onHeading: { [heading] in heading.degrees = $0 }, onPreparing: { preparing = $0 }, onMarked: marked, onDrop: dropped)
                .onDeleteCommand { if selectedBed != nil { confirmingDelete = true } }
                .overlay { if preparing { ProgressView("Building the 3D view…").padding(18).floatingPanel() } }
                .overlay(alignment: .topLeading) { if !aligning { controls.padding(12) } }
                .overlay(alignment: .topTrailing) { YardCompass(heading: heading).padding(12) }
                .overlay(alignment: .bottomLeading) {
                    if !aligning {
                        VStack(alignment: .leading, spacing: 8) {
                            YardDragReadout(live: live, notice: notice, beds: beds, zones: shownZones, frame: frame, houseDeg: houseDeg, plants: shownPlants,
                                            shapes: showTraced ? obstructions.map { $0.name.isEmpty ? $0.kind.shortLabel : $0.name } : [])
                            sunLine
                        }
                        .padding(12)
                        // The strip of things to drag sits along the bottom; stay clear of it.
                        .padding(.bottom, !marking && !app.pickingSpot ? 50 : 0)
                    }
                }
                .overlay(alignment: .top) { hint }
                .overlay(alignment: .bottom) { if aligning { alignPanel.padding(16).transition(.move(edge: .bottom).combined(with: .opacity)) } }
                .overlay(alignment: .bottomTrailing) {
                    if !aligning && !marking && !app.pickingSpot { palette.padding(12).transition(.move(edge: .bottom).combined(with: .opacity)) }
                }
                .animation(.easeOut(duration: 0.15), value: placingBed)
                .animation(.easeOut(duration: 0.15), value: app.pickingSpot)
                .animation(.easeOut(duration: 0.15), value: marking)
                .animation(.easeOut(duration: 0.2), value: aligning)
        }
    }

    @ViewBuilder private var hint: some View {
        if app.pickingSpot {
            hintCapsule("Click a bed, or the ground where you want to plant", cancel: app.cancelPickingSpot)
        } else if marking {
            hintCapsule("Drag a loop around the plant or hedge on the ground, then let go") { marking = false }
        } else if drawingWater {
            HStack(spacing: 10) {
                Label(draftPoints.isEmpty ? "Click the ground where the water line starts" : "Click along the line. \(draftPoints.count) point\(draftPoints.count == 1 ? "" : "s") so far",
                      systemImage: "hand.tap")
                if draftPoints.count >= 2 {
                    Button("Done") { draftLine = DraftLine(points: draftPoints); drawingWater = false }.controlSize(.small).keyboardShortcut(.defaultAction)
                }
                if !draftPoints.isEmpty { Button("Undo Point") { draftPoints.removeLast() }.controlSize(.small) }
                Button("Cancel") { drawingWater = false }.controlSize(.small).keyboardShortcut(.cancelAction)
            }
            .font(.callout.weight(.medium))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
            .padding(12)
            .transition(.move(edge: .top).combined(with: .opacity))
        } else if placingBed {
            hintCapsule("Click the ground to place a bed") { placingBed = false }
        } else if !scans.alignment.linedUp && !aligning {
            HStack(spacing: 10) {
                Label {
                    Text("This scan isn't lined up with the map yet, so beds may sit in the wrong place and its shade isn't counted.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                }
                Button("Line Up With Map…") { startAligning() }.controlSize(.small)
            }
            .font(.callout)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .frame(maxWidth: 560)
            .floatingPanel()
            .padding(12)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.15)) { showControls.toggle() } } label: {
                HStack {
                    Label("Sun and Shade", systemImage: "sun.max").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showControls ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(showControls ? "Collapses the sun controls" : "Expands the sun controls")
            if showControls {
                Toggle("Sunlight and Shadows", isOn: $showSun)
                    .help("Light the yard the way the sun does at the time you pick, shadows included")
                if showSun {
                    HStack {
                        Text("Time")
                        Slider(value: $hour, in: 5...21, step: 0.25) { Text("Time of day") }.labelsHidden()
                            .accessibilityValue(clock(hour))
                        Text(clock(hour)).monospacedDigit().frame(width: 66, alignment: .trailing)
                    }
                    HStack {
                        DatePicker("Date", selection: $day, displayedComponents: .date)
                        Button("Now") { day = .now; hour = Self.startingHour }
                            .help("Jump to today (to this moment if the sun is up, otherwise to midday)")
                    }
                    Toggle("Sun's Path Across the Sky", isOn: $showSunPath)
                        .help("Yellow dots show where the sun is through the day you picked")
                }
                Divider()
                Picker("Look", selection: $look) {
                    ForEach(YardLook.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Photo shows the scan's own colors. Shape hides them so shadows are easier to read.")
                if zones.contains(where: { $0.footprint != nil }) {
                    Toggle("Measured Sun Zones", isOn: $showZones)
                        .help("Show the measured sun zones as blue patches on the ground. A bed dragged onto one takes on that zone's sun hours.")
                }
                if !obstructions.isEmpty {
                    Toggle("Buildings, Fences and Property Line", isOn: $showTraced)
                        .help("Show the traced shapes as see-through blocks. Click one to move, resize or change it")
                }
            }
        }
        .padding(14)
        .frame(width: 300)
        .floatingPanel()
    }

    /// One line in plain words about where the sun is at the picked time.
    private var sunLine: some View {
        let s = SolarCalculator.summary(date: sunDate, latitude: Home.latitude, longitude: Home.longitude)
        let now = sun
        return VStack(alignment: .leading, spacing: 4) {
            if showSun {
                Label(now.elevation > 0 ? "Sun is \(Int(now.elevation.rounded()))° above the horizon, to the \(Self.compassWords(now.azimuth))"
                                        : "The sun is down at \(clock(hour))",
                      systemImage: now.elevation > 0 ? "sun.max.fill" : "moon.fill")
                    .font(.caption.weight(.semibold))
            }
            if let r = s.sunrise, let st = s.sunset {
                Text("Sunrise \(r.formatted(date: .omitted, time: .shortened)) · Sunset \(st.formatted(date: .omitted, time: .shortened)) · \(s.daylightHours.oneDecimal) h of daylight")
                    .font(.caption2).foregroundStyle(Color.primary.opacity(0.7))
            }
        }
        .padding(10)
        .floatingPanel()
    }

    private var alignPanel: some View {
        let a = scans.alignment
        return VStack(alignment: .leading, spacing: 12) {
            Text("Line up the scan with the satellite photo").font(.headline)
            Text("The scan is see-through. Turn and slide it until its walls, driveway and pool sit on top of the same things in the photo underneath.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Turn").frame(width: 40, alignment: .leading)
                Slider(value: Binding(get: { a.turnDeg }, set: { turn(to: $0) }), in: -180...180) { Text("Turn the scan") }.labelsHidden()
                Text("\(a.turnDeg.oneDecimal)°").monospacedDigit().frame(width: 58, alignment: .trailing)
                Button { turn(to: a.turnDeg - 0.5) } label: { Label("Turn Left a Little", systemImage: "arrow.counterclockwise") }
                    .help("Turn half a degree counter-clockwise")
                Button { turn(to: a.turnDeg + 0.5) } label: { Label("Turn Right a Little", systemImage: "arrow.clockwise") }
                    .help("Turn half a degree clockwise")
            }
            .labelStyle(.iconOnly)
            HStack {
                Text("Slide").frame(width: 40, alignment: .leading)
                Group {
                    Button { slide(east: -1, north: 0) } label: { Label("West", systemImage: "arrow.left") }.help("Slide the scan west")
                    Button { slide(east: 1, north: 0) } label: { Label("East", systemImage: "arrow.right") }.help("Slide the scan east")
                    Button { slide(east: 0, north: 1) } label: { Label("North", systemImage: "arrow.up") }.help("Slide the scan north")
                    Button { slide(east: 0, north: -1) } label: { Label("South", systemImage: "arrow.down") }.help("Slide the scan south")
                }
                .labelStyle(.titleAndIcon)
                .fixedSize()
                Spacer()
                Picker("Each click moves", selection: $slideStepFt) {
                    Text("3 in").tag(0.25)
                    Text("1 ft").tag(1.0)
                    Text("5 ft").tag(5.0)
                }
                .fixedSize()
            }
            Divider()
            HStack {
                Button("Start Over") { scans.resetAlignment() }
                    .help("Put the scan back where it was before anyone lined it up")
                Spacer()
                Button("Cancel") { scans.cancelAlignment(); aligning = false }.keyboardShortcut(.cancelAction)
                Button("Done") { scans.commitAlignment(); aligning = false }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 640)
        .floatingPanel()
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How to use the 3D yard").font(.headline)
            Text("This is your yard as the iPhone scanned it. Shade here comes from the real walls, fences and plants in the scan.")
                .font(.callout).foregroundStyle(.secondary)
            Label("**Drag open ground** to turn the yard. **Pinch** to zoom. **Scroll with two fingers** to slide it. **Reset View** and **Top View** in the toolbar bring you back.", systemImage: "rotate.3d")
            Label("Move the **Time** slider and pick a **Date** to watch the shadows move across the beds.", systemImage: "sun.max")
            Label("Turn on **Add Bed**, then click the ground. Click a bed to change it. Press Delete to remove it.", systemImage: "square.dashed")
            Label("**Drag a bed** to move it. Click it and **drag its white ball** to turn it; it clicks into line with the house. The **arrow keys** slide it 3 inches (a foot with Shift). **Top View** is the most exact, and **⌘Z** undoes a move.", systemImage: "hand.draw")
            Label("The **blue patches** are your measured sun zones. Drop a bed on one and it takes on that zone's sun hours, which planting advice then uses. Click a patch to move or resize the zone itself.", systemImage: "sun.max.trianglebadge.exclamationmark")
            Label("The scan only reaches about 20 ft up. Trace taller trees and the roof peak on the **Sun Map** so their shade counts too.", systemImage: "tree")
            Label("Took a new scan? Use **Add Scan…** in the side panel, then **Line Up With Map…** once.", systemImage: "cube.transparent")
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .frame(width: 440)
    }

    // MARK: Side panel

    @ViewBuilder private var inspector: some View {
        if let bed {
            BedInspector(bed: bed, soils: soils, frame: frame, casters: casters, onDone: { selectedBed = nil }) { confirmingDelete = true }
                .id(bed.persistentModelID)
        } else if let plant {
            PlantInspector(plant: plant, frame: frame, casters: casters, onDone: { selectedPlant = nil }) { confirmingPlantDelete = true }
                .id(plant.persistentModelID)
        } else if let line {
            WaterLineInspector(line: line, beds: beds, plants: plants, onDone: { selectedLine = nil }) { confirmingLineDelete = true }
                .id(line.persistentModelID)
        } else if let obstruction {
            YardShapeInspector(shape: obstruction, onDone: { selectedObstacle = nil }) { confirmingObstacleDelete = true }
                .id(obstruction.persistentModelID)
        } else if let zone {
            ZoneYardInspector(zone: zone, onDone: { selectedZone = nil }, onChange: { refit(zone) }, openZones: { appSection = .zones })
                .id(zone.persistentModelID)
        } else {
            yardPanel
        }
    }

    private var yardPanel: some View {
        @Bindable var scans = scans
        return Form {
            YardTodaySections(selection: $appSection)
            Section {
                if shownPlants.isEmpty {
                    Text("Nothing on record yet. Turn on Mark a Plant in the toolbar and drag a loop around a tree or hedge, or drag one in from the strip at the bottom.")
                        .foregroundStyle(.secondary)
                }
                ForEach(shownPlants) { p in
                    Button { clicked(.plant(shownPlants.firstIndex { $0.persistentModelID == p.persistentModelID } ?? 0)) } label: {
                        HStack {
                            Image(systemName: p.kind.symbol).foregroundStyle(.green).frame(width: 16).accessibilityHidden(true)
                            Text(p.displayName).lineLimit(1)
                            TraitTags(traits: .of(p), compact: true)
                            Spacer()
                            Text(p.plantedAt == nil ? "Already here" : p.ageText).foregroundStyle(.secondary).font(.callout).lineLimit(1)
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Show \(p.name) up close")
                }
            } header: {
                Text("Plants in the yard")
            }
            if !obstructions.isEmpty {
                Section {
                    ForEach(obstructions.sorted { $0.name < $1.name }) { o in
                        Button { select(o) } label: {
                            HStack {
                                Image(systemName: o.kind.symbol).foregroundStyle(.secondary).frame(width: 16).accessibilityHidden(true)
                                Text(o.name.isEmpty ? o.kind.shortLabel : o.name)
                                Spacer()
                                Text(o.kind.castsShade ? "\(o.heightFt.formatted(.number.precision(.fractionLength(0...1)))) ft tall"
                                                       : "\(Int(o.widthFt.rounded())) × \(Int(o.lengthFt.rounded())) ft").foregroundStyle(.secondary).font(.callout)
                                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Show \(o.name.isEmpty ? "this shape" : o.name) up close, to move, resize or change it")
                    }
                } header: {
                    Text("Buildings, fences, panels, habitats and property line")
                } footer: {
                    Text("Click one here or in the yard to move it, resize it or set its height. Add more from the strip at the bottom of the yard.")
                }
            }
            Section("Beds by sun") {
                Picker("Sun for", selection: $period) {
                    ForEach(SunExposure.Period.allCases) { Text($0.rawValue).tag($0) }
                }
                if beds.isEmpty {
                    Text("No beds yet. Turn on Add Bed in the toolbar, then click the ground.").foregroundStyle(.secondary)
                }
                ForEach(beds) { bed in
                    let h = SunExposure.bedSunHours(bed, frame: frame, period: period, casters: casters)
                    Button { selectedZone = nil; selectedBed = bed.persistentModelID } label: {
                        HStack {
                            Circle().fill(SunColor.color(hours: h)).frame(width: 10).accessibilityHidden(true)
                            Text(bed.name)
                            Spacer()
                            Text("\(h.oneDecimal) h · \(SunExposure.label(hours: h))").foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if !zones.isEmpty {
                Section {
                    ForEach(zones) { z in
                        if z.footprint != nil {
                            Button { selectedBed = nil; showZones = true; selectedZone = z.persistentModelID } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(z.name)
                                        Text(z.beds.isEmpty ? "No beds in it" : z.beds.map(\.name).sorted().joined(separator: ", "))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(z.hours(month: Calendar.current.component(.month, from: .now)).map { "\($0.oneDecimal) h now" } ?? "No hours yet")
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        } else {
                            LabeledContent(z.name) {
                                Button("Place in Yard") { placeInYard(z) }
                                    .help("Put this zone in the middle of the yard as a blue patch, then drag it to where it belongs")
                                    .disabled(scans.loaded == nil)
                            }
                        }
                    }
                } header: {
                    Text("Measured sun zones")
                } footer: {
                    Text("Drag a bed onto a zone's blue patch and the bed takes on that zone's measured sun hours. Drag it off and it goes back to the shade worked out from the scan.")
                }
            }
            Section {
                if scans.scans.count > 1 {
                    Picker("Showing", selection: $scans.selectedID) {
                        ForEach(scans.scans) { Text($0.title).tag(Optional($0.id)) }
                    }
                } else if let s = scans.selected {
                    LabeledContent("Showing", value: s.title)
                }
                if scans.selected != nil {
                    LabeledContent("Position on the map", value: scans.alignment.linedUp ? "Lined up" : "Not lined up yet")
                    Toggle("Use Scan for Shade", isOn: $scans.useForShade)
                        .help("Count the walls, fences and plants in the scan when working out each bed's sun hours")
                        .disabled(!scans.alignment.linedUp)
                    Button("Line Up With Map…") { startAligning() }
                        .help("Turn and slide the scan until it matches the satellite photo")
                        .disabled(scans.loaded == nil || aligning)
                }
                HStack {
                    Button("Add Scan…") { importing = true }
                        .help("Add a newer scan (a GLB file). You can also drag the file onto the 3D view.")
                    if let s = scans.selected, !s.builtIn {
                        Button("Remove…") { confirmingRemoveScan = true }
                            .help("Remove this scan from Garden OS")
                    }
                }
            } header: {
                Text("3D scan")
            } footer: {
                Text("The scan only reaches about 20 ft above the ground. Taller trees and the roof peak cast shade only once you trace them on the Sun Map.")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Actions

    /// Things to drag onto the yard.
    private var palette: some View {
        // Every chip keeps its whole name. In a narrow window the words in front go first, then the strip scrolls sideways.
        ViewThatFits(in: .horizontal) {
            paletteRow(lead: true)
            paletteRow(lead: false)
            ScrollView(.horizontal, showsIndicators: false) { paletteRow(lead: false) }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
    }

    private func paletteRow(lead: Bool) -> some View {
        HStack(spacing: 10) {
            if lead { Text("Drag onto the yard:").font(.callout).foregroundStyle(.secondary).lineLimit(1).fixedSize() }
            paletteChip("Bed", "square.dashed", item: "bed", help: "Drop a new 4 × 8 ft bed where it goes")
            paletteChip("Planter Tower", "square.stack.3d.up.fill", item: "tower", help: "Drop a stacked planter with 7 tiers of 3 pockets where it stands, then fill its pockets one by one")
            paletteChip("Tree or Shrub", "tree.fill", item: "plant", help: "Drop a plant where it goes, then say what it is")
            paletteChip("Solar Panels", "rectangle.grid.3x2.fill", item: "panel", help: "Drop a panel array where it stands, then drag, turn and resize it to match. It casts shade")
            paletteChip("Fence", "rectangle.split.3x1", item: "fence", help: "Drop a run of fence or wall, then drag it into place, pull an end to its real length and set its height. It casts shade")
            paletteChip("Seedling Habitat", "lightbulb.fill", item: "habitat", help: "Drop a seedling shelf with a grow light where it stands, in the house or the shed. Garden OS switches its light through Home Assistant")
            paletteChip("Property Line", "square.dashed.inset.filled", item: "boundary", help: "Drop the outline of your property, then drag it, turn it and pull its corners to match the real edges. It casts no shade")
        }
    }

    private func paletteChip(_ title: String, _ symbol: String, item: String, help: String) -> some View {
        Label(title, systemImage: symbol)
            .lineLimit(1)
            .fixedSize()
            .font(.callout.weight(.medium))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.fill.tertiary, in: Capsule())
            .contentShape(Capsule())
            .onDrag { NSItemProvider(object: (YardSCNView.palettePrefix + item) as NSString) }
            .help(help)
    }

    /// The instruction shown at the top while the yard waits for a click.
    private func hintCapsule(_ text: String, cancel: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Label(text, systemImage: "hand.tap")
            Button("Cancel", action: cancel).controlSize(.small).keyboardShortcut(.cancelAction)
        }
        .font(.callout.weight(.medium))
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
        .padding(12)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    /// Selects the plant another screen asked to see, once the yard is on screen.
    private func showTarget() {
        guard case .plantInYard(let id)? = app.target else { return }
        app.target = nil
        if let i = shownPlants.firstIndex(where: { $0.persistentModelID == id }) { clicked(.plant(i)) }
    }

    private func clicked(_ hit: YardHit) {
        guard !aligning, !marking else { return }
        if app.pickingSpot { pickSpot(hit); return }
        if drawingWater {
            // Each click on the ground adds a point to the line being drawn.
            switch hit {
            case .ground(let p), .zone(_, let p), .obstacle(_, let p): draftPoints.append(p)
            default: break
            }
            return
        }
        switch hit {
        case .obstacle(let i, let p):
            // While a bed is being placed, a click through a traced shape is a click on the ground behind it.
            if placingBed { addBed(at: p); return }
            guard obstructions.indices.contains(i) else { return }
            select(obstructions[i])
        case .water(let i):
            guard !placingBed, waterLines.indices.contains(i) else { return }
            let l = waterLines[i]
            selectedBed = nil; selectedZone = nil; selectedPlant = nil
            selectedLine = l.persistentModelID
            inspectorShown = true
            let pts = l.points.map { frame.toXY($0) }
            if let first = pts.first {
                let c = pts.reduce(SIMD2<Double>.zero, +) / Double(pts.count)
                moveCamera(.focus(c, max(3, pts.map { simd_distance($0, first) }.max() ?? 3)))
            }
        case .bed(let i):
            guard !placingBed, beds.indices.contains(i) else { return }
            let bed = beds[i]
            selectedZone = nil; selectedPlant = nil; selectedLine = nil
            selectedBed = bed.persistentModelID
            inspectorShown = true
            moveCamera(.focus(frame.toXY(bed.coordinate), max(bed.widthFt, bed.lengthFt) * 0.3048))
        case .plant(let i):
            guard !placingBed, shownPlants.indices.contains(i) else { return }
            let p = shownPlants[i]
            selectedBed = nil; selectedZone = nil; selectedLine = nil
            selectedPlant = p.persistentModelID
            inspectorShown = true
            moveCamera(.focus(frame.toXY(p.coordinate), max(p.spreadFt, p.lengthFt, p.heightFt) * 0.3048))
        case .zone(let i, let p):
            if placingBed { addBed(at: p); return }
            guard shownZones.indices.contains(i) else { return }
            selectedBed = nil; selectedPlant = nil; selectedLine = nil
            selectedZone = shownZones[i].persistentModelID
            inspectorShown = true
        case .ground(let p):
            guard placingBed else { selectedBed = nil; selectedZone = nil; selectedPlant = nil; selectedLine = nil; selectedObstacle = nil; return }
            addBed(at: p)
        case .nothing:
            if !placingBed { selectedBed = nil; selectedZone = nil; selectedPlant = nil; selectedLine = nil; selectedObstacle = nil }
        }
    }

    /// Picks a traced shape, shows it up close and opens its panel.
    private func select(_ o: Obstruction) {
        showTraced = true
        selectedBed = nil; selectedZone = nil; selectedPlant = nil; selectedLine = nil
        selectedObstacle = o.persistentModelID
        inspectorShown = true
        let across = o.kind.isRectangular ? max(o.widthFt, o.lengthFt) : o.radiusFt * 2
        moveCamera(.focus(frame.toXY(o.coordinate), min(18, max(across, o.heightFt) * 0.3048)))
    }

    private func deleteObstacle() {
        guard let obstruction else { return }
        context.delete(obstruction)
        try? context.save()
        selectedObstacle = nil
    }

    private func deleteLine() {
        guard let line else { return }
        for b in beds where b.waterSwitch == line.valveEntity { b.waterSwitch = nil }
        for p in plants where p.waterSwitch == line.valveEntity { p.waterSwitch = nil }
        context.delete(line)
        try? context.save()
        selectedLine = nil
    }

    /// A loop was drawn around something in the yard: ask what it is.
    private func marked(_ pts: [SIMD2<Double>]) {
        marking = false
        identifying = PlantArea.fitting(pts)
    }

    /// Something from the palette landed on the ground.
    private func dropped(_ item: String, at p: SIMD2<Double>) {
        switch item {
        case "bed": addBed(at: p)
        case "tower": addBed(at: p, tower: true)
        case "plant": identifying = PlantArea(center: p, lengthFt: 5, spreadFt: 5, rotationDeg: houseDeg.truncatingRemainder(dividingBy: 180), fromLoop: false)
        case "panel": addPanels(at: p)
        case "fence":
            let n = obstructions.filter { $0.kind == .fence }.count
            addShape(Obstruction(name: n == 0 ? "Fence" : "Fence \(n + 1)", kind: .fence, latitude: 0, longitude: 0, heightFt: 6, radiusFt: 4, widthFt: 0.5, lengthFt: 30,
                                 rotationDeg: houseDeg.truncatingRemainder(dividingBy: 180)), at: p,
                     notice: "Fence added. Drag it onto the real fence, pull a corner knob to its true length, pull the white ball to turn it, and set its height in the side panel.")
        case "habitat":
            let n = obstructions.filter { $0.kind == .habitat }.count
            addShape(Obstruction(name: n == 0 ? "Seedling habitat" : "Seedling habitat \(n + 1)", kind: .habitat, latitude: 0, longitude: 0, heightFt: 5, radiusFt: 2,
                                 widthFt: 2, lengthFt: 4, rotationDeg: houseDeg.truncatingRemainder(dividingBy: 180)), at: p,
                     notice: "Seedling habitat added. Drag it to where the shelf really is, then choose its grow light's switch in the side panel.")
        case "boundary":
            if let have = obstructions.first(where: { $0.kind == .boundary }) {
                select(have)
                notice = "Your property line is already on the map. Drag it, turn it and pull its corners to match the real edges."
            } else {
                addShape(Obstruction(name: "Property line", kind: .boundary, latitude: 0, longitude: 0, heightFt: 0, radiusFt: 4, widthFt: 70, lengthFt: 110,
                                     rotationDeg: houseDeg.truncatingRemainder(dividingBy: 180)), at: p,
                         notice: "Property line added as a 70 × 110 ft outline. Drag it, pull the white ball to turn it, and pull the corner knobs out to your real edges.")
            }
        default: break
        }
    }

    /// Puts a new traced shape where it was dropped and selects it, ready to be adjusted.
    private func addShape(_ o: Obstruction, at p: SIMD2<Double>, notice text: String) {
        let c = frame.toCoord(p)
        o.latitude = c.latitude; o.longitude = c.longitude
        context.insert(o)
        try? context.save()
        select(o)
        notice = text
    }

    /// A ground-mounted panel array, the size of the one in the side yard, lined up with the house.
    private func addPanels(at p: SIMD2<Double>) {
        let c = frame.toCoord(p)
        let o = Obstruction(name: "Solar panels", kind: .solarPanel, latitude: c.latitude, longitude: c.longitude, heightFt: 7,
                            radiusFt: 4, widthFt: 7.5, lengthFt: 50, rotationDeg: houseDeg.truncatingRemainder(dividingBy: 180))
        context.insert(o)
        try? context.save()
        select(o)
        notice = "Solar panels added. Drag them into place, pull a corner to resize, and set the height in the side panel. Plants near them should stay under the low edge."
    }

    private func deletePlant() {
        guard let plant else { return }
        context.delete(plant)
        try? context.save()
        selectedPlant = nil
    }

    /// The "Plant…" window asked where: a bed is that bed, and anywhere else is a spot on the ground.
    private func pickSpot(_ hit: YardHit) {
        switch hit {
        case .bed(let i):
            guard beds.indices.contains(i) else { return }
            app.pickedSpot(.bed(beds[i].persistentModelID))
        case .zone(_, let p), .ground(let p), .obstacle(_, let p):
            // A click inside a bed's outline that missed its box still means that bed.
            if let bed = beds.first(where: { ZonePlacement.rect($0, frame: frame).contains(p) }) {
                app.pickedSpot(.bed(bed.persistentModelID))
            } else {
                app.pickedSpot(.ground(p))
            }
        case .plant, .water, .nothing:
            break
        }
    }

    private func addBed(at p: SIMD2<Double>, tower: Bool = false) {
        let c = frame.toCoord(p)
        let towers = beds.filter(\.isTower).count
        let bed = tower ? GardenBed(name: towers == 0 ? "Planter tower" : "Planter tower \(towers + 1)", latitude: c.latitude, longitude: c.longitude, widthFt: 2, lengthFt: 2)
                        : GardenBed(name: "Bed \(beds.count - towers + 1)", latitude: c.latitude, longitude: c.longitude)
        if tower { bed.towerTiers = 7; bed.towerPockets = 3 }
        bed.soil = soils.first
        // Along the side yard, a new bed starts out lined up with the house instead of with north.
        bed.rotationDeg = houseDeg.truncatingRemainder(dividingBy: 180)
        context.insert(bed)
        ZonePlacement.assign(bed, zones: zones, frame: frame)
        try? context.save()
        placingBed = false
        selectedZone = nil
        selectedBed = bed.persistentModelID
        inspectorShown = true
        if let z = bed.sunZone { notice = "\(bed.name) is in “\(z.name)”: \(z.sunThisMonth())." }
        if tower { notice = "Planter tower added with 7 tiers of 3 pockets. Drag it to where it stands, then fill its pockets in the side panel or under Yard → Beds." }
    }

    /// A bed or zone was dropped somewhere new (or slid with the arrow keys).
    private func moved(_ m: YardMove) {
        let c = frame.toCoord(m.position)
        switch m.item {
        case .obstacle(let i):
            guard obstructions.indices.contains(i) else { return }
            let o = obstructions[i]
            o.latitude = c.latitude; o.longitude = c.longitude
            if o.kind.isRectangular {
                o.rotationDeg = m.rotationDeg
                if m.corner != nil { o.widthFt = max(0.5, m.widthM / 0.3048); o.lengthFt = max(0.5, m.lengthM / 0.3048) }
            } else if m.corner != nil {
                o.radiusFt = max(0.5, m.widthM / 0.3048 / 2)
            }
            try? context.save()
            let name = o.name.isEmpty ? o.kind.shortLabel : o.name
            notice = m.corner != nil ? (o.kind == .fence ? "\(name) is now about \(Int(o.lengthFt.rounded())) ft long. Its shade changes with it."
                                        : o.kind == .boundary ? "Your property line is now about \(Int(o.widthFt.rounded())) × \(Int(o.lengthFt.rounded())) ft."
                                        : o.kind.isRectangular ? "\(name) is now about \(Int(o.widthFt.rounded())) × \(Int(o.lengthFt.rounded())) ft. Its shade changes with it."
                                                             : "\(name) is now about \(Int((o.radiusFt * 2).rounded())) ft across. Its shade changes with it.")
                   : m.turning ? "\(name) turned to \(Int(m.rotationDeg.rounded()))° from north."
                   : o.kind.castsShade ? "\(name) moved. Sun hours everywhere are worked out again from where it stands now." : "\(name) moved."
            return
        case .plant(let i):
            guard shownPlants.indices.contains(i) else { return }
            let p = shownPlants[i]
            p.latitude = c.latitude; p.longitude = c.longitude; p.rotationDeg = m.rotationDeg
            if m.corner != nil {
                p.spreadFt = max(0.5, m.widthM / 0.3048)
                p.lengthFt = p.isRun || p.kind == .hedge ? max(0.5, m.lengthM / 0.3048) : p.spreadFt
            }
            try? context.save()
            selectedBed = nil; selectedZone = nil
            selectedPlant = p.persistentModelID
            notice = m.corner != nil ? "\(p.name) is now about \(Int(p.spreadFt.rounded())) × \(Int(p.lengthFt.rounded())) ft across. Its shade changes with it."
                   : m.turning ? "\(p.name) turned to \(Int(m.rotationDeg.rounded()))° from north." : nil
            return
        case .waterPoint(let n, let k):
            guard waterLines.indices.contains(n) else { return }
            var pts = waterLines[n].points
            guard pts.indices.contains(k) else { return }
            pts[k] = c
            waterLines[n].points = pts
            try? context.save()
            return
        case .bed(let i):
            guard beds.indices.contains(i) else { return }
            let bed = beds[i], was = bed.sunZone
            var spot = YardEdits.BedSpot(latitude: c.latitude, longitude: c.longitude, rotationDeg: m.rotationDeg,
                                         zone: ZonePlacement.zone(for: bed, at: m.position, zones: zones, frame: frame))
            if m.corner != nil { spot.widthFt = max(0.5, m.widthM / 0.3048); spot.lengthFt = max(0.5, m.lengthM / 0.3048) }
            YardEdits.put(bed, at: spot, name: m.corner != nil ? "Resize \(bed.name)" : m.turning ? "Turn \(bed.name)" : "Move \(bed.name)", undo: undo, context: context)
            selectedZone = nil
            selectedBed = bed.persistentModelID
            if let z = bed.sunZone, z.footprint != nil {
                let limit = z.maxPlantHeightFt.map { " Keep plants under \($0.formatted()) ft here." } ?? ""
                notice = "\(bed.name) is in “\(z.name)”: \(z.sunThisMonth()).\(limit)"
            } else if was?.footprint != nil {
                notice = "\(bed.name) is outside the measured sun zones now. Its sun hours come from \(ScanShade.current == nil ? "what's traced on the Sun Map" : "the 3D scan")."
            } else {
                notice = nil
            }
        case .zone(let i):
            guard shownZones.indices.contains(i), var spot = shownZones[i].footprint else { return }
            let zone = shownZones[i]
            spot.latitude = c.latitude; spot.longitude = c.longitude; spot.rotationDeg = m.rotationDeg
            if m.corner != nil { spot.widthFt = max(0.5, m.widthM / 0.3048); spot.lengthFt = max(0.5, m.lengthM / 0.3048) }
            YardEdits.put(zone, at: spot, name: m.corner != nil ? "Resize Sun Zone" : "Move Sun Zone", undo: undo, context: context)
            notice = zone.beds.isEmpty ? "No beds are inside “\(zone.name)” where it is now."
                                       : "“\(zone.name)” now covers \(zone.beds.map(\.name).sorted().formatted(.list(type: .and)))."
        }
    }

    /// After a zone's size or position is edited in the side panel: beds inside it join it, beds left outside leave it.
    private func refit(_ zone: SunZone) {
        ZonePlacement.refit(zone, beds: beds, zones: zones, frame: frame)
        try? context.save()
    }

    /// Gives a zone with no place in the yard a starting patch in the middle of the scan, ready to be dragged.
    private func placeInYard(_ zone: SunZone) {
        var middle = SIMD2<Double>(0, 0)
        if let mesh = scans.loaded?.mesh {
            middle = scans.alignment.toMap(SIMD2(Double(mesh.min.x + mesh.max.x) / 2, Double(mesh.min.z + mesh.max.z) / 2))
        }
        let c = frame.toCoord(middle)
        zone.footprint = ZoneFootprint(latitude: c.latitude, longitude: c.longitude, widthFt: 6, lengthFt: 12, rotationDeg: houseDeg.truncatingRemainder(dividingBy: 180))
        refit(zone)
        showZones = true
        selectedBed = nil
        selectedZone = zone.persistentModelID
    }

    private var deleteMessage: String {
        guard let bed, !bed.plantings.isEmpty else { return "This can't be undone." }
        return "Its \(bed.plantings.count) planting record\(bed.plantings.count == 1 ? "" : "s") and harvest history go with it. This can't be undone."
    }

    private func deleteBed() {
        if let bed { undo?.removeAllActions(withTarget: bed) }
        bed.map(context.delete)
        selectedBed = nil
        try? context.save()
    }

    private func moveCamera(_ to: YardCamera) {
        camera = to
        cameraMoves += 1
    }

    private func add(_ url: URL) {
        do { try scans.add(from: url) } catch { importProblem = error.localizedDescription }
    }

    private func startAligning() {
        placingBed = false
        selectedBed = nil
        selectedZone = nil
        aligning = true
    }

    /// Turns the scan about its own middle, so it spins in place instead of swinging away.
    private func turn(to degrees: Double) {
        guard let mesh = scans.loaded?.mesh else { return }
        let middle = SIMD2(Double(mesh.min.x + mesh.max.x) / 2, Double(mesh.min.z + mesh.max.z) / 2)
        scans.nudge { a in
            let before = a.toMap(middle)
            a.turnDeg = min(180, max(-180, (degrees * 10).rounded() / 10))
            let after = a.toMap(middle)
            a.eastM += before.x - after.x
            a.northM += before.y - after.y
        }
    }

    private func slide(east: Double, north: Double) {
        let step = slideStepFt * 0.3048
        scans.nudge { $0.eastM += east * step; $0.northM += north * step }
    }

    private func clock(_ h: Double) -> String {
        let hr = Int(h), min = Int(((h - Double(hr)) * 60).rounded())
        return String(format: "%d:%02d %@", hr % 12 == 0 ? 12 : hr % 12, min, hr < 12 ? "AM" : "PM")
    }

    static func compassWords(_ bearing: Double) -> String {
        let names = ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
        let b = (bearing.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return names[Int((b / 45).rounded()) % 8]
    }
}

/// Changes to where things sit in the yard. Each can be undone and redone from the Edit menu.
@MainActor
enum YardEdits {
    struct BedSpot {
        var latitude: Double, longitude: Double, rotationDeg: Double
        var zone: SunZone?
        /// Set when the bed was resized as well as moved.
        var widthFt: Double? = nil, lengthFt: Double? = nil
    }

    static func put(_ bed: GardenBed, at spot: BedSpot, name: String, undo: UndoManager?, context: ModelContext) {
        // A bed deleted since the move can't be put back.
        guard bed.modelContext != nil, !bed.isDeleted else { return }
        let before = BedSpot(latitude: bed.latitude, longitude: bed.longitude, rotationDeg: bed.rotationDeg, zone: bed.sunZone,
                             widthFt: spot.widthFt == nil ? nil : bed.widthFt, lengthFt: spot.lengthFt == nil ? nil : bed.lengthFt)
        bed.latitude = spot.latitude; bed.longitude = spot.longitude; bed.rotationDeg = spot.rotationDeg
        if let w = spot.widthFt { bed.widthFt = w }
        if let l = spot.lengthFt { bed.lengthFt = l }
        bed.sunZone = spot.zone?.modelContext == nil ? nil : spot.zone
        try? context.save()
        undo?.registerUndo(withTarget: bed) { [weak undo] bed in
            MainActor.assumeIsolated { put(bed, at: before, name: name, undo: undo, context: context) }
        }
        undo?.setActionName(name)
    }

    /// Moves a zone, then links the beds now inside it and unlinks the ones left outside.
    static func put(_ zone: SunZone, at spot: ZoneFootprint, name: String, undo: UndoManager?, context: ModelContext) {
        guard zone.modelContext != nil, !zone.isDeleted, let before = zone.footprint else { return }
        zone.footprint = spot
        ZonePlacement.refit(zone, beds: (try? context.fetch(FetchDescriptor<GardenBed>())) ?? [],
                            zones: (try? context.fetch(FetchDescriptor<SunZone>())) ?? [], frame: Home.frame)
        try? context.save()
        undo?.registerUndo(withTarget: zone) { [weak undo] zone in
            MainActor.assumeIsolated { put(zone, at: before, name: name, undo: undo, context: context) }
        }
        undo?.setActionName(name)
    }
}

/// The line at the bottom of the 3D view: what a bed being dragged is over and how close it is to its neighbors,
/// or what the last drop did.
private struct YardDragReadout: View {
    let live: YardLiveDrag
    let notice: String?
    let beds: [GardenBed]
    let zones: [SunZone]
    let frame: LocalFrame
    let houseDeg: Double
    var plants: [YardPlant] = []
    /// The names of the traced shapes, in the order the 3D view numbers them.
    var shapes: [String] = []

    var body: some View {
        if let text = live.move.flatMap(words) ?? notice {
            Text(text)
                .font(.callout.weight(.medium))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: 520, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
                .floatingPanel()
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private func words(_ m: YardMove) -> String? {
        switch m.item {
        case .plant(let i):
            guard plants.indices.contains(i) else { return nil }
            let p = plants[i]
            if m.corner != nil { return "\(p.name) · about \(Int((m.widthM / 0.3048).rounded())) × \(Int((m.lengthM / 0.3048).rounded())) ft" }
            if m.turning { return "\(p.name) · turned \(Int(m.rotationDeg.rounded()))° from north" }
            return p.name
        case .waterPoint:
            return "Moving a point of the water line"
        case .obstacle(let i):
            guard shapes.indices.contains(i) else { return nil }
            if m.corner != nil { return "\(shapes[i]) · about \(Int((m.widthM / 0.3048).rounded())) × \(Int((m.lengthM / 0.3048).rounded())) ft" }
            if m.turning { return "\(shapes[i]) · turned \(Int(m.rotationDeg.rounded()))° from north" }
            return shapes[i]
        case .bed(let i):
            if m.corner != nil, beds.indices.contains(i) {
                return "\(beds[i].name) · about \(Int((m.widthM / 0.3048).rounded())) × \(Int((m.lengthM / 0.3048).rounded())) ft"
            }
            guard beds.indices.contains(i) else { return nil }
            let bed = beds[i]
            if m.turning {
                let off = (m.rotationDeg - houseDeg).remainder(dividingBy: 90)
                return "\(bed.name) · turned \(Int(m.rotationDeg.rounded()))° from north" + (abs(off) < 0.5 ? " · lined up with the house" : "")
            }
            let here = YardRect(center: m.position, widthM: bed.widthFt * 0.3048, lengthM: bed.lengthFt * 0.3048, rotationDeg: m.rotationDeg)
            var parts = [bed.name]
            if let z = ZonePlacement.zone(at: m.position, zones: zones, frame: frame) {
                parts.append("in “\(z.name)”, \(z.sunThisMonth())")
            } else if !zones.isEmpty {
                parts.append("outside the measured sun zones")
            }
            let others = beds.indices.filter { $0 != i }.map { (beds[$0].name, here.gap(to: ZonePlacement.rect(beds[$0], frame: frame))) }
            if let (name, gap) = others.min(by: { $0.1 < $1.1 }), gap < 6 {
                parts.append(gap == 0 ? "overlaps \(name)" : "\(Self.distance(gap)) from \(name)")
            }
            return parts.joined(separator: " · ")
        case .zone(let i):
            guard zones.indices.contains(i), let f = zones[i].footprint else { return nil }
            var rect = ZonePlacement.rect(f, frame: frame)
            rect.center = m.position
            let inside = beds.filter { rect.contains(frame.toXY($0.coordinate)) }.map(\.name)
            return "“\(zones[i].name)” · " + (inside.isEmpty ? "no beds inside" : "covers \(inside.formatted(.list(type: .and)))")
        }
    }

    /// "8 in" under a foot, "2.5 ft" above.
    private static func distance(_ meters: Double) -> String {
        let feet = meters / 0.3048
        return feet < 1 ? "\(max(1, Int((feet * 12).rounded()))) in" : "\(feet.oneDecimal) ft"
    }
}

/// The side panel for a measured sun zone picked in the 3D yard: what it measured, and where it sits.
/// The side panel for a traced tree, building, fence or panel array picked in the 3D Yard.
private struct YardShapeInspector: View {
    @Bindable var shape: Obstruction
    let onDone: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Form {
            InspectorHeader(title: shape.kind.shortLabel, onDone: onDone)
            Section {
                TextField("Name", text: $shape.name)
                Picker("What it is", selection: $shape.kind) { ForEach(ObstructionKind.allCases) { Text($0.label).tag($0) } }
            }
            Section {
                if shape.kind.castsShade {
                    TextField(shape.kind == .solarPanel ? "Height of the top edge" : "Height", value: $shape.heightFt, format: .number.precision(.fractionLength(0...1)))
                }
                if shape.kind.isRectangular {
                    TextField(shape.kind == .fence ? "Thickness" : "Width", value: $shape.widthFt, format: .number.precision(.fractionLength(0...1)))
                    TextField("Length", value: $shape.lengthFt, format: .number.precision(.fractionLength(0...1)))
                    TextField("Runs toward (degrees from north)", value: $shape.rotationDeg, format: .number.precision(.fractionLength(0)))
                } else {
                    TextField("Canopy width", value: Binding(get: { shape.radiusFt * 2 }, set: { shape.radiusFt = max(0.5, $0 / 2) }),
                              format: .number.precision(.fractionLength(0...1)))
                }
            } header: {
                Text("Size, in feet")
            } footer: {
                Text((shape.kind.castsShade ? "Shade everywhere in the yard is worked out from these. " : "") + "In the yard, drag the shape to move it, pull a corner knob to resize it\(shape.kind.isRectangular ? ", and pull the white ball to turn it" : "").")
            }
            if shape.kind == .habitat {
                HabitatSections(habitat: shape)
            } else {
                Section {
                    Label(shadeText, systemImage: "sun.max.trianglebadge.exclamationmark").foregroundStyle(.secondary)
                }
            }
            Section { Button("Delete This Shape…", role: .destructive, action: onDelete) }
        }
        .formStyle(.grouped)
    }

    private var shadeText: String {
        switch shape.kind {
        case .building, .fence: "Blocks all direct sun behind it."
        case .boundary: "Marks the edge of your property. It casts no shade."
        case .habitat: "A seedling shelf under cover. It casts no shade."
        case .solarPanel: "Blocks all direct sun behind it. Plants beside the low edge should stay shorter than that edge so they don't shade the panels."
        case .evergreenTree: "Lets a little light through its leaves all year."
        case .deciduousTree: "Lets most winter sun through (December to February), and little the rest of the year."
        case .palm: "Lets about half the light through."
        }
    }
}

private struct ZoneYardInspector: View {
    @Bindable var zone: SunZone
    let onDone: () -> Void
    /// Called after the zone's size or position changes, so beds can be linked afresh.
    let onChange: () -> Void
    let openZones: () -> Void

    /// One of the zone's measurements in feet or degrees, calling `onChange` when edited.
    private func value(_ path: WritableKeyPath<ZoneFootprint, Double>) -> Binding<Double> {
        Binding(get: { zone.footprint?[keyPath: path] ?? 0 },
                set: { new in
                    guard var f = zone.footprint, f[keyPath: path] != new else { return }
                    f[keyPath: path] = new
                    zone.footprint = f
                    onChange()
                })
    }

    var body: some View {
        Form {
            InspectorHeader(title: "Sun zone", onDone: onDone)
            Section {
                LabeledContent("Name", value: zone.name)
                LabeledContent("Part of the yard", value: zone.area)
                LabeledContent("Sun this month", value: zone.sunThisMonth().prefix(1).uppercased() + zone.sunThisMonth().dropFirst())
                if let limit = zone.maxPlantHeightFt {
                    LabeledContent("Tallest plants", value: "\(limit.formatted()) ft")
                }
                Button("Open Sun Zones", action: openZones)
                    .help("See and edit this zone's sun hours for every month")
            }
            Section {
                NumberField("Width (ft)", value: value(\.widthFt), in: 1...200, decimals: 1)
                NumberField("Length (ft)", value: value(\.lengthFt), in: 1...200, decimals: 1)
                Slider(value: value(\.rotationDeg), in: 0...180, step: 1) { Text("Turn \(Int((zone.rotationDeg ?? 0).rounded()))°") }
                NudgeControl(lat: value(\.latitude), lon: value(\.longitude))
            } header: {
                Text("Where it is in the yard")
            } footer: {
                Text("Garden OS can only guess where a zone is. Drag the blue patch, or use these controls, until it covers the ground the measurements were taken on.")
            }
            Section {
                if zone.beds.isEmpty {
                    Text("No beds here yet. Drag a bed onto the blue patch and it's linked to this zone.").foregroundStyle(.secondary)
                }
                ForEach(zone.beds.sorted { $0.name < $1.name }) { Text($0.name) }
            } header: {
                Text("Beds in this zone")
            } footer: {
                Text("Planting advice for these beds uses this zone's measured sun hours.")
            }
        }
        .formStyle(.grouped)
    }
}

/// A small compass in the corner of the 3D view: the red tip points north however the view is turned.
private struct YardCompass: View {
    let heading: YardHeading

    var body: some View {
        ZStack {
            Circle().fill(.thickMaterial)
            Circle().strokeBorder(.separator.opacity(0.5), lineWidth: 0.5)
            VStack(spacing: 1) {
                Image(systemName: "arrowtriangle.up.fill").font(.system(size: 9)).foregroundStyle(.red)
                Text("N").font(.system(size: 11, weight: .bold))
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
            .rotationEffect(.degrees(-heading.degrees))
        }
        .frame(width: 46, height: 46)
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        .help("The red tip points north")
        .accessibilityElement()
        .accessibilityLabel("Compass")
        .accessibilityValue("The view is facing \(Yard3DView.compassWords(heading.degrees))")
    }
}
