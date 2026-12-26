import SwiftUI
import SwiftData
import MapKit

struct HeatCell: Identifiable, Sendable {
    let id: Int
    let corners: [CLLocationCoordinate2D]
    let hours: Double
}

enum MapTool: String, CaseIterable, Identifiable {
    case select = "Select"
    case addBed = "Add Bed"
    case addTree = "Add Tree"
    case addBuilding = "Add Building or Fence"
    var id: String { rawValue }
    /// What a click on the map will place, for the on-map hint.
    var placing: String {
        switch self {
        case .select: ""
        case .addBed: "a bed"
        case .addTree: "a tree"
        case .addBuilding: "a building or fence"
        }
    }
    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .addBed: "square.dashed"
        case .addTree: "tree"
        case .addBuilding: "house"
        }
    }
}

enum MapSelection: Hashable {
    case bed(PersistentIdentifier)
    case obstruction(PersistentIdentifier)
}

struct GardenMapView: View {
    /// Lets the Today panel jump to other screens.
    @Binding var appSection: AppSection?
    @Environment(\.modelContext) private var context
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var obstructions: [Obstruction]
    @Query private var plants: [YardPlant]
    @Query private var soils: [SoilProfile]

    @AppStorage("yardRadiusM") private var yardRadiusM = 35.0
    @State private var position: MapCameraPosition = .camera(.init(centerCoordinate: Home.coordinate, distance: 180))
    @State private var tool: MapTool = .select
    @State private var selection: MapSelection?
    @State private var period: SunExposure.Period = .coolSeason
    @State private var showHeat = true
    @State private var showSunPath = true
    @State private var showShadows = false
    @State private var shadowHour = 15.0
    @State private var sunDate = Date()
    @State private var heat: [HeatCell] = []
    @State private var computing = false
    @State private var highlightCropID: String = ""
    @State private var inspectorShown = true
    @State private var showLayers = true
    @State private var showHelp = false
    @State private var confirmingDelete = false
    @FocusState private var mapFocused: Bool

    init(selection: Binding<AppSection?>) { _appSection = selection }

    private var frame: LocalFrame { Home.frame }
    private var casters: [ShadeCaster] { ShadeCaster.all(obstructions, plants, frame: frame) }
    private var highlightCrop: Crop? { CropDatabase.crop(highlightCropID) }
    /// Changes whenever anything the Sun Hours colors depend on changes, to trigger a recompute.
    private var geometryKey: String {
        obstructions.map { "\($0.latitude),\($0.longitude),\($0.heightFt),\($0.radiusFt),\($0.widthFt),\($0.lengthFt),\($0.rotationDeg),\($0.kindRaw)" }.joined(separator: "|")
            + "\(period.rawValue)\(yardRadiusM)\(Home.latitude),\(Home.longitude)" + (ScanShade.current?.id ?? "")
    }

    var body: some View {
        MapReader { proxy in
            Map(position: $position, interactionModes: .all) {
                if showHeat {
                    ForEach(heat) { cell in
                        MapPolygon(coordinates: cell.corners)
                            .foregroundStyle(cellColor(cell).opacity(cellOpacity(cell)))
                    }
                }
                if showSunPath {
                    MapPolyline(coordinates: sunPath.map(\.coord))
                        .stroke(.yellow, style: StrokeStyle(lineWidth: 3, dash: [6, 4]))
                    ForEach(sunPath.filter(\.isHour), id: \.label) { p in
                        Annotation("", coordinate: p.coord) {
                            Text(p.label).font(.caption2.bold()).padding(3)
                                .background(.yellow, in: RoundedRectangle(cornerRadius: 4)).foregroundStyle(.black)
                        }
                    }
                }
                if showShadows {
                    ForEach(Array(shadowPolygons.enumerated()), id: \.offset) { _, poly in
                        MapPolygon(coordinates: poly).foregroundStyle(.black.opacity(0.45))
                    }
                }
                ForEach(obstructions) { o in
                    if o.kind.isRectangular {
                        MapPolygon(coordinates: frame.rectangle(center: o.coordinate, widthFt: o.widthFt, lengthFt: o.lengthFt, rotationDeg: o.rotationDeg))
                            .foregroundStyle(.gray.opacity(o.kind.castsShade ? 0.35 : 0))
                            .stroke(isSelected(o) ? .white : o.kind.castsShade ? .gray : .yellow, lineWidth: isSelected(o) ? 3 : 1.5)
                    } else {
                        MapCircle(center: o.coordinate, radius: o.radiusFt * 0.3048)
                            .foregroundStyle(.green.opacity(0.18))
                            .stroke(isSelected(o) ? .white : .green, lineWidth: isSelected(o) ? 3 : 1.5)
                    }
                    Annotation(o.name, coordinate: o.coordinate) {
                        Image(systemName: o.kind.symbol)
                            .frame(width: 26, height: 26).background(.black.opacity(0.6), in: Circle()).foregroundStyle(.white)
                            .overlay { if isSelected(o) { Circle().stroke(.white, lineWidth: 2) } }
                            .contentShape(Circle())
                            .onTapGesture { select(.obstruction(o.persistentModelID)) }
                            .accessibilityLabel(o.name)
                            .accessibilityAddTraits(.isButton)
                    }
                }
                ForEach(beds) { bed in
                    MapPolygon(coordinates: frame.rectangle(center: bed.coordinate, widthFt: bed.widthFt, lengthFt: bed.lengthFt, rotationDeg: bed.rotationDeg))
                        .foregroundStyle(.brown.opacity(0.55))
                        .stroke(isSelected(bed) ? .white : .orange, lineWidth: isSelected(bed) ? 3 : 2)
                    Annotation(bed.name, coordinate: bed.coordinate) {
                        Image(systemName: "leaf.fill").font(.caption)
                            .frame(width: 26, height: 26).background(.orange, in: Circle()).foregroundStyle(.white)
                            .overlay { if isSelected(bed) { Circle().stroke(.white, lineWidth: 2) } }
                            .contentShape(Circle())
                            .onTapGesture { select(.bed(bed.persistentModelID)) }
                            .accessibilityLabel(bed.name)
                            .accessibilityAddTraits(.isButton)
                    }
                }
                Marker("Home", systemImage: "house.fill", coordinate: Home.coordinate).tint(.blue)
            }
            .mapStyle(.imagery(elevation: .flat))
            .mapControls { MapCompass(); MapScaleView(); MapZoomStepper() }
            .onTapGesture { pt in
                if tool == .select {
                    // Click a bed, tree or building anywhere on its shape to select it; click open ground to deselect.
                    if let s = hit(pt, proxy) { select(s) } else { selection = nil }
                    mapFocused = true
                } else if let c = proxy.convert(pt, from: .local) {
                    place(at: c)
                }
            }
            .focusable()
            .focused($mapFocused)
            .focusEffectDisabled()
            .onDeleteCommand { if selection != nil { confirmingDelete = true } }
        }
        .overlay(alignment: .topLeading) { controls.padding(12) }
        .overlay(alignment: .bottomLeading) { legend.padding(.leading, 12).padding(.bottom, 34) }   // clear of the Maps logo
        .overlay(alignment: .top) {
            if tool != .select {
                HStack(spacing: 10) {
                    Label("Click the map to place \(tool.placing)", systemImage: "hand.tap")
                    Button("Cancel") { tool = .select }.controlSize(.small).keyboardShortcut(.cancelAction)
                }
                .font(.callout.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
                .padding(12)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.15), value: tool)
        .inspector(isPresented: $inspectorShown) {
            // Solid backing: without it the satellite photo shows through the panel and the text is hard to read.
            inspector
                .scrollContentBackground(.hidden)
                .background(Color(nsColor: .windowBackgroundColor))
                .inspectorColumnWidth(min: 290, ideal: 330, max: 420)
        }
        .toolbar {
            ToolbarItemGroup {
                Picker("Tool", selection: $tool) {
                    ForEach(MapTool.allCases) { t in
                        Label(t.rawValue, systemImage: t.symbol).labelStyle(.iconOnly).help(t.rawValue).tag(t)
                    }
                }
                .pickerStyle(.segmented)
                .help("Pick what to add, then click the map to place it")
                Button { showHelp.toggle() } label: { Label("How to Map Your Yard", systemImage: "questionmark.circle") }
                    .help("How to map your yard")
                    .popover(isPresented: $showHelp, arrowEdge: .bottom) { mappingHelp }
                Button { inspectorShown.toggle() } label: { Label("Side Panel", systemImage: "sidebar.right") }
                    .help(inspectorShown ? "Hide the side panel" : "Show the side panel")
            }
        }
        .confirmDelete(deleteTitle, message: deleteMessage, isPresented: $confirmingDelete, action: deleteSelection)
        .task(id: geometryKey) { await computeHeat() }
    }

    // MARK: Overlays

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.15)) { showLayers.toggle() } } label: {
                HStack {
                    Label("Map Layers", systemImage: "square.3.layers.3d").font(.headline)
                    Spacer()
                    if computing { ProgressView().controlSize(.small) }
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showLayers ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(showLayers ? "Collapses the layer controls" : "Expands the layer controls")
            if showLayers {
                Picker("Sun for", selection: $period) {
                    ForEach(SunExposure.Period.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Best spots for", selection: $highlightCropID) {
                    Text("Any crop").tag("")
                    Divider()
                    ForEach(CropDatabase.sorted) { Text($0.name).tag($0.id) }
                }
                if let c = highlightCrop {
                    Text("Green areas get at least \(Int(c.minSunHours)) h of direct sun, enough for \(c.name.lowercased()).")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                Toggle("Sun Hours Colors", isOn: $showHeat)
                    .help("Color the ground by how many hours of direct sun it gets")
                Toggle("Sun's Path Across the Sky", isOn: $showSunPath)
                    .help("The dashed yellow line shows where the sun is through the day")
                Toggle("Shadows at a Time of Day", isOn: $showShadows)
                    .help("Show where trees and buildings cast shade at the time you pick")
                if showShadows {
                    HStack {
                        Text("Time")
                        Slider(value: $shadowHour, in: 7...19.5, step: 0.25) { Text("Time of day for shadows") }.labelsHidden()
                            .accessibilityValue(clockLabel(shadowHour))
                        Text(clockLabel(shadowHour)).monospacedDigit().frame(width: 62, alignment: .trailing)
                    }
                }
                if showSunPath || showShadows {
                    DatePicker("On Date", selection: $sunDate, displayedComponents: .date)
                }
            }
        }
        .padding(14)
        .frame(width: 290)
        .floatingPanel()
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(highlightCrop.map { "Enough sun for \($0.name.lowercased())?" } ?? "Direct sun per day (\(period == .today ? "today" : "average"))")
                .font(.caption.weight(.semibold))
            if highlightCrop != nil {
                HStack(spacing: 12) {
                    swatch(.green.opacity(0.75), "Green: enough")
                    swatch(.black.opacity(0.7), "Darkened: too little")
                }
                .font(.caption2)
            } else {
                HStack(spacing: 0) {
                    ForEach(0..<11) { h in
                        Rectangle().fill(SunColor.color(hours: Double(h))).frame(width: 22, height: 10)
                    }
                }
                .clipShape(Capsule())
                .accessibilityHidden(true)
                HStack {
                    Text("0 h"); Spacer(); Text("Part shade 3–6 h"); Spacer(); Text("10 h+")
                }
                .font(.caption2).foregroundStyle(Color.primary.opacity(0.7)).frame(width: 242)
            }
            let s = SolarCalculator.summary(date: sunDate, latitude: Home.latitude, longitude: Home.longitude)
            if let r = s.sunrise, let st = s.sunset {
                Label("\(r.formatted(date: .omitted, time: .shortened)) – \(st.formatted(date: .omitted, time: .shortened)) · \(s.daylightHours.oneDecimal) h of daylight", systemImage: "sun.max")
                    .font(.caption2).foregroundStyle(Color.primary.opacity(0.7))
            }
            if ScanShade.current != nil {
                Label {
                    Text("Shade comes from your 3D scan, plus anything you trace. The scan only reaches about 20 ft up, so trace taller trees and the roof peak.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "cube.transparent").accessibilityHidden(true)
                }
                .font(.caption2).frame(width: 242, alignment: .leading)
            } else if obstructions.isEmpty {
                Label {
                    Text("No trees or buildings traced yet, so nothing casts shade. Use the ? button to see how.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                }
                .font(.caption2).frame(width: 242, alignment: .leading)
            }
        }
        .padding(12)
        .floatingPanel()
    }

    private func swatch(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12)
                .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(.secondary.opacity(0.6)) }
                .accessibilityHidden(true)
            Text(text)
        }
    }

    private var mappingHelp: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How to map your yard").font(.headline)
            Text("The satellite photo has no height information. Shade comes from your 3D scan, if you have one, and from the trees and buildings you trace here.")
                .font(.callout).foregroundStyle(.secondary)
            Label("Pick **Add Tree** in the toolbar and click the center of each tree's leafy top. Then set how wide and tall it is in the side panel.", systemImage: "tree")
            Label("Use **Add Building or Fence** for the house, sheds and privacy fences. Match the outline and set the height (a one-story roof peak is about 15–18 ft).", systemImage: "house")
            Label("Use **Add Bed** where you grow, or want to. Each bed's sun hours update on their own.", systemImage: "square.dashed")
            Label("Choose a crop under **Best spots for** to see where it gets enough sun.", systemImage: "leaf")
            Label("Click anything on the map to change it. Click open ground to go back to the yard summary. Press Delete to remove what's selected.", systemImage: "cursorarrow")
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .frame(width: 380)
    }

    // MARK: Inspector

    @ViewBuilder private var inspector: some View {
        switch selection {
        case .bed(let id):
            if let bed = beds.first(where: { $0.persistentModelID == id }) {
                BedInspector(bed: bed, soils: soils, frame: frame, casters: casters, onDone: { selection = nil }) { confirmingDelete = true }
                    .id(id)
            } else { yardPanel }
        case .obstruction(let id):
            if let o = obstructions.first(where: { $0.persistentModelID == id }) {
                ObstructionInspector(o: o, onDone: { selection = nil }) { confirmingDelete = true }
                    .id(id)
            } else { yardPanel }
        case nil:
            yardPanel
        }
    }

    /// Shown when nothing on the map is selected: today's essentials, then the beds.
    private var yardPanel: some View {
        Form {
            YardTodaySections(selection: $appSection)
            Section("Beds by sun (\(period.rawValue.lowercased()))") {
                if beds.isEmpty {
                    Text("No beds yet. Pick Add Bed in the toolbar, then click the map.").foregroundStyle(.secondary)
                }
                ForEach(beds) { bed in
                    let h = SunExposure.bedSunHours(bed, frame: frame, period: period, casters: casters)
                    Button { select(.bed(bed.persistentModelID)) } label: {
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
            Section {
                Slider(value: $yardRadiusM, in: 15...70, step: 5) { Text("\(Int(yardRadiusM * 2 * 3.281)) ft across") }
                    .help("How much ground around the house gets Sun Hours colors")
            } header: {
                Text("Area colored on the map")
            } footer: {
                Text("A smaller area shows finer detail. A larger one reaches the far corners of the lot.")
            }
        }
        .formStyle(.grouped)
    }

    private var deleteTitle: String {
        switch selection {
        case .bed(let id): "Delete \(beds.first { $0.persistentModelID == id }?.name ?? "this bed")?"
        case .obstruction(let id): "Delete \(obstructions.first { $0.persistentModelID == id }?.name ?? "this item")?"
        case nil: "Delete?"
        }
    }

    private var deleteMessage: String {
        if case .bed(let id) = selection, let bed = beds.first(where: { $0.persistentModelID == id }), !bed.plantings.isEmpty {
            return "Its \(bed.plantings.count) planting record\(bed.plantings.count == 1 ? "" : "s") and harvest history go with it. This can't be undone."
        }
        return "This can't be undone."
    }

    private func deleteSelection() {
        switch selection {
        case .bed(let id): beds.first { $0.persistentModelID == id }.map(context.delete)
        case .obstruction(let id): obstructions.first { $0.persistentModelID == id }.map(context.delete)
        case nil: break
        }
        selection = nil
        try? context.save()
    }

    // MARK: Actions

    private func isSelected(_ b: GardenBed) -> Bool { selection == .bed(b.persistentModelID) }
    private func isSelected(_ o: Obstruction) -> Bool { selection == .obstruction(o.persistentModelID) }

    private func select(_ s: MapSelection) {
        selection = s
        inspectorShown = true
    }

    /// What a click landed on: an item's round icon first, then the smallest shape that contains the point.
    private func hit(_ pt: CGPoint, _ proxy: MapProxy) -> MapSelection? {
        var icons: [(CGFloat, MapSelection)] = []
        func icon(_ c: CLLocationCoordinate2D, _ s: MapSelection) {
            guard let p = proxy.convert(c, to: .local) else { return }
            let d = hypot(p.x - pt.x, p.y - pt.y)
            if d <= 16 { icons.append((d, s)) }
        }
        beds.forEach { icon($0.coordinate, .bed($0.persistentModelID)) }
        obstructions.forEach { icon($0.coordinate, .obstruction($0.persistentModelID)) }
        if let nearest = icons.min(by: { $0.0 < $1.0 }) { return nearest.1 }

        guard let c = proxy.convert(pt, from: .local) else { return nil }
        let p = frame.toXY(c)
        let bed = beds
            .filter { inRectangle(p, center: $0.coordinate, widthFt: $0.widthFt, lengthFt: $0.lengthFt, rotationDeg: $0.rotationDeg) }
            .min { $0.widthFt * $0.lengthFt < $1.widthFt * $1.lengthFt }
        if let bed { return .bed(bed.persistentModelID) }
        // A property line surrounds everything, so a click inside it is not a click on it.
        let under = obstructions.filter { o in
            if !o.kind.castsShade { return false }
            if o.kind.isRectangular {
                return inRectangle(p, center: o.coordinate, widthFt: o.widthFt, lengthFt: o.lengthFt, rotationDeg: o.rotationDeg)
            }
            let d = p - frame.toXY(o.coordinate)
            return (d.x * d.x + d.y * d.y).squareRoot() <= o.radiusFt * 0.3048
        }
        return under.min { footprintSqFt($0) < footprintSqFt($1) }.map { .obstruction($0.persistentModelID) }
    }

    private func footprintSqFt(_ o: Obstruction) -> Double {
        o.kind.isRectangular ? o.widthFt * o.lengthFt : .pi * o.radiusFt * o.radiusFt
    }

    /// Whether a point (meters from home) is inside a rotated rectangle. The inverse of `LocalFrame.rectangle`.
    private func inRectangle(_ p: SIMD2<Double>, center: CLLocationCoordinate2D, widthFt: Double, lengthFt: Double, rotationDeg: Double) -> Bool {
        let d = p - frame.toXY(center), r = rotationDeg * .pi / 180
        let x = d.x * cos(r) - d.y * sin(r), y = d.x * sin(r) + d.y * cos(r)
        // Treat everything as at least 2 ft wide so a thin fence line is still easy to click.
        return abs(x) <= max(widthFt, 2) * 0.3048 / 2 && abs(y) <= max(lengthFt, 2) * 0.3048 / 2
    }

    private func place(at c: CLLocationCoordinate2D) {
        switch tool {
        case .select: return
        case .addBed:
            let bed = GardenBed(name: "Bed \(beds.count + 1)", latitude: c.latitude, longitude: c.longitude)
            bed.soil = soils.first
            context.insert(bed)
            ZonePlacement.assign(bed, zones: (try? context.fetch(FetchDescriptor<SunZone>())) ?? [], frame: Home.frame)
            try? context.save()
            select(.bed(bed.persistentModelID))
        case .addTree:
            let o = Obstruction(name: "Tree \(obstructions.filter { !$0.kind.isRectangular }.count + 1)", kind: .evergreenTree,
                                latitude: c.latitude, longitude: c.longitude, heightFt: 35, radiusFt: 15)
            context.insert(o)
            try? context.save()
            select(.obstruction(o.persistentModelID))
        case .addBuilding:
            let o = Obstruction(name: obstructions.contains { $0.kind == .building } ? "Structure" : "House", kind: .building,
                                latitude: c.latitude, longitude: c.longitude, heightFt: 16, widthFt: 45, lengthFt: 55)
            context.insert(o)
            try? context.save()
            select(.obstruction(o.persistentModelID))
        }
        tool = .select
    }

    // MARK: Heatmap

    private func cellColor(_ c: HeatCell) -> Color {
        if let crop = highlightCrop {
            return c.hours >= crop.minSunHours ? .green : .black
        }
        return SunColor.color(hours: c.hours)
    }

    private func cellOpacity(_ c: HeatCell) -> Double {
        if let crop = highlightCrop { return c.hours >= crop.minSunHours ? 0.45 : 0.35 }
        return 0.42
    }

    /// Runs under `.task(id: geometryKey)`, which cancels this run and starts a new one on every change.
    private func computeHeat() async {
        // Dragging a slider fires many changes; wait for a pause before doing the work.
        if !heat.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
        guard !Task.isCancelled else { return }
        computing = true
        let frame = self.frame, casters = self.casters, period = self.period, radius = yardRadiusM
        let lat = Home.latitude, lon = Home.longitude
        let work = Task.detached(priority: .userInitiated) { () -> [HeatCell] in
            let n = 28
            let size = radius * 2 / Double(n)
            let dates = period.dates(year: Calendar.current.component(.year, from: .now))
            let sampleSets = dates.map { (Calendar.current.component(.month, from: $0), SolarCalculator.daySamples(date: $0, latitude: lat, longitude: lon)) }
            var out: [HeatCell] = []
            out.reserveCapacity(n * n)
            for i in 0..<n {
                if Task.isCancelled { return [] }
                for j in 0..<n {
                    let x0 = -radius + Double(i) * size, y0 = -radius + Double(j) * size
                    let center = SIMD2(x0 + size / 2, y0 + size / 2)
                    let hours = sampleSets.reduce(0.0) { acc, s in
                        acc + SunExposure.directSunHours(at: center, samples: s.1, casters: casters, month: s.0)
                    } / Double(max(sampleSets.count, 1))
                    let corners = [SIMD2(x0, y0), SIMD2(x0 + size, y0), SIMD2(x0 + size, y0 + size), SIMD2(x0, y0 + size)].map(frame.toCoord)
                    out.append(HeatCell(id: i * n + j, corners: corners, hours: hours))
                }
            }
            return out
        }
        let cells = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        // A newer run has taken over; it will set the colors and clear the spinner itself.
        guard !Task.isCancelled else { return }
        heat = cells
        computing = false
    }

    // MARK: Sun path (sky-dome projection: horizon at the yard edge, zenith at home)

    private struct PathPoint { let coord: CLLocationCoordinate2D; let isHour: Bool; let label: String }

    private var sunPath: [PathPoint] {
        let samples = SolarCalculator.daySamples(date: sunDate, latitude: Home.latitude, longitude: Home.longitude, stepMinutes: 15)
        var cal = Calendar(identifier: .gregorian); cal.timeZone = SolarCalculator.tz
        let r = yardRadiusM * 0.95
        return samples.map { d, p in
            let dist = r * (1 - p.elevation / 90)
            let a = p.azimuth * .pi / 180
            let c = frame.toCoord(SIMD2(sin(a) * dist, cos(a) * dist))
            let comps = cal.dateComponents([.hour, .minute], from: d)
            let isHour = comps.minute == 0 && (comps.hour ?? 0) % 2 == 0
            return PathPoint(coord: c, isHour: isHour, label: hourLabel(Double(comps.hour ?? 0)))
        }
    }

    /// A full clock time such as "3:15 PM", for the shadow slider.
    private func clockLabel(_ h: Double) -> String {
        let hr = Int(h), min = Int(((h - Double(hr)) * 60).rounded())
        return String(format: "%d:%02d %@", hr % 12 == 0 ? 12 : hr % 12, min, hr < 12 ? "AM" : "PM")
    }

    private func hourLabel(_ h: Double) -> String {
        let hr = Int(h), min = Int((h - Double(hr)) * 60)
        let h12 = hr % 12 == 0 ? 12 : hr % 12
        return min == 0 ? "\(h12)\(hr < 12 ? "a" : "p")" : String(format: "%d:%02d%@", h12, min, hr < 12 ? "a" : "p")
    }

    // MARK: Shadows

    private var shadowPolygons: [[CLLocationCoordinate2D]] {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = SolarCalculator.tz
        let t = cal.startOfDay(for: sunDate).addingTimeInterval(shadowHour * 3600)
        let sun = SolarCalculator.position(at: t, latitude: Home.latitude, longitude: Home.longitude)
        guard sun.elevation > 1 else { return [] }
        let a = (sun.azimuth + 180) * .pi / 180
        let away = SIMD2(sin(a), cos(a))
        return obstructions.filter(\.kind.castsShade).map { o in
            let len = min(o.heightFt * 0.3048 / tan(sun.elevation * .pi / 180), 150)
            var pts: [SIMD2<Double>]
            if o.kind.isRectangular {
                pts = frame.rectangle(center: o.coordinate, widthFt: o.widthFt, lengthFt: o.lengthFt, rotationDeg: o.rotationDeg).map(frame.toXY)
            } else {
                let c = frame.toXY(o.coordinate), r = o.radiusFt * 0.3048
                pts = (0..<24).map { k in let th = Double(k) / 24 * 2 * .pi; return c + SIMD2(cos(th) * r, sin(th) * r) }
            }
            let hull = Geometry.convexHull(pts + pts.map { $0 + away * len })
            return hull.map(frame.toCoord)
        }
    }
}

enum Geometry {
    static func convexHull(_ points: [SIMD2<Double>]) -> [SIMD2<Double>] {
        let p = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard p.count > 2 else { return p }
        func cross(_ o: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [SIMD2<Double>] = [], upper: [SIMD2<Double>] = []
        for pt in p {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], pt) <= 0 { lower.removeLast() }
            lower.append(pt)
        }
        for pt in p.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], pt) <= 0 { upper.removeLast() }
            upper.append(pt)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }
}

// MARK: - Inspectors

struct BedInspector: View {
    @Query(sort: \SunZone.sortOrder) private var zones: [SunZone]
    @Bindable var bed: GardenBed
    let soils: [SoilProfile]
    let frame: LocalFrame
    let casters: [ShadeCaster]
    let onDone: () -> Void
    let onDelete: () -> Void
    @State private var logging = false
    @State private var plantingSlot: Int?
    @State private var autoPlanning = false
    @Query private var seeds: [SeedPacket]
    @Environment(WeatherService.self) private var weather

    var body: some View {
        Form {
            InspectorHeader(title: bed.isTower ? "Planter Tower" : "Bed", onDone: onDone)
            Section {
                Button { logging = true } label: { Label("Log an Update…", systemImage: "square.and.pencil") }
                    .help("Note how things are growing, a pest you spotted, a feeding or a pruning")
                    .sheet(isPresented: $logging) { CareLogSheet(target: .bed(bed)) }
                Button { autoPlanning = true } label: { Label(bed.isTower ? "Auto Create Tower…" : "Auto Create Bed…", systemImage: "wand.and.stars") }
                    .help("Let Garden OS pick the best plants for the free space here. You can change any of them before they are planted")
                    .sheet(isPresented: $autoPlanning) { AutoPlanSheet(bed: bed, seeds: seeds, casters: casters) }
            }
            if bed.isTower {
                Section("Pockets") {
                    TowerSlotsGrid(bed: bed, plant: { plantingSlot = $0 }, log: { _ in logging = true })
                        .sheet(isPresented: Binding(get: { plantingSlot != nil }, set: { if !$0 { plantingSlot = nil } })) {
                            AddPlantingSheet(bed: bed, seeds: seeds, slot: plantingSlot)
                        }
                }
                Section("Sunlight where it stands") { TowerSunCard(bed: bed, casters: casters) }
                Section("Watering schedule") { TowerWaterCard(bed: bed, weather: weather.days, titled: false) }
            }
            Section {
                TextField("Name", text: $bed.name)
                if bed.isTower {
                    Stepper("Tiers: \(bed.tiers)", value: Binding(get: { bed.tiers }, set: { bed.towerTiers = $0; bed.seatUnplaced() }), in: 1...12)
                    Stepper("Pockets on each tier: \(bed.pockets)", value: Binding(get: { bed.pockets }, set: { bed.towerPockets = $0; bed.seatUnplaced() }), in: 1...8)
                    NumberField("Width across (ft)", value: Binding(get: { bed.widthFt }, set: { bed.widthFt = $0; bed.lengthFt = $0 }), in: 0.5...20, decimals: 1)
                } else {
                    NumberField("Width (ft)", value: $bed.widthFt, in: 0.5...200, decimals: 1)
                    NumberField("Length (ft)", value: $bed.lengthFt, in: 0.5...200, decimals: 1)
                    Slider(value: $bed.rotationDeg, in: 0...180, step: 1) { Text("Turn \(Int(bed.rotationDeg.rounded()))°") }
                    Toggle("Raised Bed", isOn: $bed.isRaised)
                }
                Picker("Soil", selection: $bed.soil) {
                    Text("Unspecified").tag(SoilProfile?.none)
                    ForEach(soils) { Text($0.name).tag(Optional($0)) }
                }
                Picker("Measured sun zone", selection: $bed.sunZone) {
                    Text("None (use the app's shade estimate)").tag(SunZone?.none)
                    // The part of the yard is only worth the room when there's more than one.
                    let oneArea = Set(zones.map(\.area)).count < 2
                    ForEach(zones) { Text(oneArea ? $0.name : "\($0.area): \($0.name)").tag(Optional($0)) }
                }
                // A bed nudged across the edge of a measured sun zone joins or leaves it, the same as one dragged there.
                NudgeControl(lat: $bed.latitude, lon: $bed.longitude) { ZonePlacement.assign(bed, zones: zones, frame: frame) }
            }
            Section {
                if let z = bed.sunZone {
                    let m = Calendar.current.component(.month, from: .now)
                    LabeledContent("Measured this month", value: z.hours(month: m).map { "\($0.oneDecimal) h \(z.window(month: m) ?? "")" } ?? "Unknown")
                }
                ForEach([SunExposure.Period.coolSeason, .springSeason, .summer, .winterSolstice, .summerSolstice]) { p in
                    let h = SunExposure.bedSunHours(bed, frame: frame, period: p, casters: casters)
                    LabeledContent(p.rawValue) {
                        HStack(spacing: 6) {
                            Text("\(h.oneDecimal) h · \(SunExposure.label(hours: h))")
                            Circle().fill(SunColor.color(hours: h)).frame(width: 9, height: 9).accessibilityHidden(true)
                        }
                    }
                }
            } header: {
                Text(bed.sunZone == nil ? "Direct sun per day" : "Direct sun per day (estimated)")
            } footer: {
                let source = ScanShade.current == nil ? "the trees and buildings traced on the map" : "your 3D scan and anything traced on the map"
                Text(bed.sunZone == nil
                     ? "Estimated from \(source)."
                     : "The estimates come from \(source). Planting advice uses your measured sun zone where it has numbers.")
            }
            Section("Good fits for this spot") {
                let h = typicalSun(.coolSeason, months: [10, 11, 12, 1, 2, 3])
                let hs = typicalSun(.springSeason, months: [2, 3, 4, 5])
                let fits = CropDatabase.sorted.filter { $0.minSunHours <= ($0.season == .cool ? h : hs) }
                if fits.isEmpty {
                    Text("Nothing Garden OS knows grows well on this little sun (about \(h.oneDecimal) h a day in the cool season, \(hs.oneDecimal) h in spring).")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text(fits.map(\.name).joined(separator: ", ")).font(.callout)
                }
            }
            Section("Notes") { TextEditor(text: $bed.notes).frame(minHeight: 60).accessibilityLabel("Notes") }
            Section { Button(bed.isTower ? "Delete Planter Tower…" : "Delete Bed…", role: .destructive, action: onDelete) }
        }
        .formStyle(.grouped)
    }

    /// Sun per day over a stretch of months: the measured zone's hours where the bed has them, otherwise the estimate.
    private func typicalSun(_ period: SunExposure.Period, months: [Int]) -> Double {
        let measured = months.compactMap { bed.sunZone?.hours(month: $0) }
        return measured.isEmpty ? SunExposure.bedSunHours(bed, frame: frame, period: period, casters: casters) : measured.reduce(0, +) / Double(measured.count)
    }
}

/// First row of the side panel when something on the map is selected: a way back to the yard summary, and what's selected.
struct InspectorHeader: View {
    let title: String
    let onDone: () -> Void

    var body: some View {
        Section {
            HStack {
                Button(action: onDone) { Label("Yard Summary", systemImage: "chevron.backward") }
                    .buttonStyle(.link)
                    .help("Back to the yard summary. Clicking open ground on the map does the same.")
                Spacer()
                Text(title).foregroundStyle(.secondary)
            }
        }
    }
}

struct ObstructionInspector: View {
    @Bindable var o: Obstruction
    let onDone: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Form {
            InspectorHeader(title: o.kind.castsShade ? "Casts shade" : o.kind.shortLabel, onDone: onDone)
            Section {
                TextField("Name", text: $o.name)
                Picker("Type", selection: Binding(get: { o.kind }, set: { o.kind = $0 })) {
                    ForEach(ObstructionKind.allCases) { Text($0.label).tag($0) }
                }
                if o.kind.castsShade { NumberField("Height (ft)", value: $o.heightFt, in: 1...150, decimals: 1) }
                if o.kind.isRectangular {
                    NumberField("Width (ft)", value: $o.widthFt, in: 0.5...300, decimals: 1)
                    NumberField("Length (ft)", value: $o.lengthFt, in: 0.5...300, decimals: 1)
                    Slider(value: $o.rotationDeg, in: 0...180, step: 1) { Text("Turn \(Int(o.rotationDeg))°") }
                } else {
                    Slider(value: $o.radiusFt, in: 2...50, step: 1) { Text("Leafy top: \(Int(o.radiusFt * 2)) ft across") }
                }
                NudgeControl(lat: $o.latitude, lon: $o.longitude)
            } footer: {
                Text(hint)
            }
            Section { Button("Delete…", role: .destructive, action: onDelete) }
        }
        .formStyle(.grouped)
    }

    private var hint: String {
        switch o.kind {
        case .building: "One-story Florida home: about 12 ft eaves, 16–20 ft ridge. Two-story: about 25–28 ft."
        case .fence: "A standard privacy fence is 6 ft. Set the width to 0.5 ft for a thin fence line."
        case .evergreenTree: "Live oaks run 40–60 ft, slash and longleaf pines 50–80 ft. Match the circle to the edge of the leaves in the photo."
        case .deciduousTree: "Counted as bare (30% shade) December–February and full shade the rest of the year."
        case .palm: "Sabal (cabbage) palms run 30–50 ft with thin fronds, counted as about 50% shade."
        case .habitat: "A shelf or table under cover where seedlings grow under a light. It casts no shade. Set up its grow light in the 3D Yard."
        case .boundary: "The edge of your property, as an outline. It casts no shade. It's easiest to drag and resize in the 3D Yard."
        case .solarPanel: "A ground-mounted array: set the length and width to its footprint and the height to its high edge. The one in the side yard is 50 × 7.5 ft, low edge 1.7 ft, high edge 6.7 ft."
        }
    }
}

/// Fine-position control: nudge by 1 ft in any direction.
struct NudgeControl: View {
    @Binding var lat: Double
    @Binding var lon: Double
    /// Called after each move.
    var onMove: () -> Void = {}

    var body: some View {
        LabeledContent("Move 1 ft") {
            HStack(spacing: 4) {
                Button { move(0, 1) } label: { Label("North", systemImage: "arrow.up") }.help("Move 1 ft north")
                Button { move(0, -1) } label: { Label("South", systemImage: "arrow.down") }.help("Move 1 ft south")
                Button { move(-1, 0) } label: { Label("West", systemImage: "arrow.left") }.help("Move 1 ft west")
                Button { move(1, 0) } label: { Label("East", systemImage: "arrow.right") }.help("Move 1 ft east")
            }
            .labelStyle(.iconOnly).buttonStyle(.bordered).controlSize(.small)
        }
    }

    private func move(_ dx: Double, _ dy: Double) {
        let f = LocalFrame(origin: .init(latitude: lat, longitude: lon))
        let c = f.toCoord(SIMD2(dx * 0.3048, dy * 0.3048))
        lat = c.latitude; lon = c.longitude
        onMove()
    }
}

/// The top of the side panel when nothing is selected: weather, the next few actions and water needs.
struct YardTodaySections: View {
    @Binding var selection: AppSection?
    @Environment(\.modelContext) private var context
    @Environment(WeatherService.self) private var weather
    private var q = ActionQueries()

    init(selection: Binding<AppSection?>) { _selection = selection }

    var body: some View {
        let done = q.doneKeys
        let open = ActionPlanner.plan(q.inputs, weather: weather).filter { !done.contains($0.id) }
        let statuses = q.beds.map { WaterBalance.status(for: $0, weather: weather.days, gaugeReadings: q.gauge) }.filter { $0.action != .noCrops }
        Section {
            if let t = weather.today {
                Label {
                    Text("\(Int(t.highF.rounded()))° / \(Int(t.lowF.rounded()))° · \(weather.rain(lastDays: 7).inches) rain in 7 days")
                } icon: {
                    WeatherIcon(symbol: t.conditionSymbol)
                }
            } else if weather.isLoading {
                Label("Loading weather…", systemImage: "cloud")
            } else {
                Label("Weather unavailable", systemImage: "cloud.slash").foregroundStyle(.secondary)
            }
            ForEach(weather.alerts.prefix(2), id: \.self) { alert in
                Label { Text(alert) } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                }
                .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Today in the yard")
        }
        Section("Do next") {
            if open.isEmpty { Text("All caught up.").foregroundStyle(.secondary) }
            ForEach(open.prefix(3)) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Button { ActionCompleter.toggle(item, done: false, completions: q.completions, beds: q.beds, plants: q.plants, context: context) } label: {
                        Image(systemName: "circle").foregroundStyle(.secondary).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Mark as done")
                    .accessibilityLabel("Mark \(item.title) as done")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).fixedSize(horizontal: false, vertical: true)
                        if let d = item.due { Text(d).font(.caption).foregroundStyle(.orange) }
                    }
                }
            }
            LinkButton(open.count > 3 ? "See All \(open.count) To-Dos" : "Open To-Do List") { selection = .next }
        }
        if !statuses.isEmpty {
            Section("Water") {
                ForEach(statuses) { s in
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.bedName)
                            Text(s.recommendation).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    } icon: {
                        Image(systemName: s.action.symbol).foregroundStyle(s.action.color)
                    }
                }
                LinkButton("Open Water") { selection = .water }
            }
        }
    }
}
