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
    case addBed = "Add bed"
    case addTree = "Add tree"
    case addBuilding = "Add building / fence"
    var id: String { rawValue }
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
    @Environment(\.modelContext) private var context
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var obstructions: [Obstruction]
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
    @State private var inspectorShown = false

    private var frame: LocalFrame { Home.frame }
    private var casters: [ShadeCaster] { obstructions.map { ShadeCaster($0, frame: frame) } }
    private var highlightCrop: Crop? { CropDatabase.crop(highlightCropID) }
    /// Changes whenever any shade geometry changes, to trigger heatmap recompute.
    private var geometryKey: String {
        obstructions.map { "\($0.latitude),\($0.longitude),\($0.heightFt),\($0.radiusFt),\($0.widthFt),\($0.lengthFt),\($0.rotationDeg),\($0.kindRaw)" }.joined(separator: "|") + "\(period.rawValue)\(yardRadiusM)"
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
                            .foregroundStyle(.gray.opacity(0.35))
                            .stroke(isSelected(o) ? .white : .gray, lineWidth: isSelected(o) ? 3 : 1.5)
                    } else {
                        MapCircle(center: o.coordinate, radius: o.radiusFt * 0.3048)
                            .foregroundStyle(.green.opacity(0.18))
                            .stroke(isSelected(o) ? .white : .green, lineWidth: isSelected(o) ? 3 : 1.5)
                    }
                    Annotation(o.name, coordinate: o.coordinate) {
                        Image(systemName: o.kind.symbol)
                            .padding(5).background(.black.opacity(0.6), in: Circle()).foregroundStyle(.white)
                            .onTapGesture { select(.obstruction(o.persistentModelID)) }
                    }
                }
                ForEach(beds) { bed in
                    MapPolygon(coordinates: frame.rectangle(center: bed.coordinate, widthFt: bed.widthFt, lengthFt: bed.lengthFt, rotationDeg: bed.rotationDeg))
                        .foregroundStyle(.brown.opacity(0.55))
                        .stroke(isSelected(bed) ? .white : .orange, lineWidth: isSelected(bed) ? 3 : 2)
                    Annotation(bed.name, coordinate: bed.coordinate) {
                        Image(systemName: "leaf.fill").font(.caption)
                            .padding(4).background(.orange, in: Circle()).foregroundStyle(.white)
                            .onTapGesture { select(.bed(bed.persistentModelID)) }
                    }
                }
                Marker("Home", systemImage: "house.fill", coordinate: Home.coordinate).tint(.blue)
            }
            .mapStyle(.imagery(elevation: .flat))
            .mapControls { MapCompass(); MapScaleView(); MapZoomStepper() }
            .onTapGesture { pt in
                guard tool != .select, let c = proxy.convert(pt, from: .local) else { return }
                place(at: c)
            }
        }
        .overlay(alignment: .topLeading) { controls.padding(12) }
        .overlay(alignment: .bottomLeading) { legend.padding(12) }
        .inspector(isPresented: $inspectorShown) { inspector.inspectorColumnWidth(min: 280, ideal: 320) }
        .toolbar {
            ToolbarItemGroup {
                Picker("Tool", selection: $tool) {
                    ForEach(MapTool.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Pick a tool, then click the satellite image to place it")
                Button { inspectorShown.toggle() } label: { Label("Inspector", systemImage: "sidebar.right") }
            }
        }
        .navigationTitle("Sun Map")
        .task(id: geometryKey) { await computeHeat() }
    }

    // MARK: Overlays

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Sun for", selection: $period) {
                ForEach(SunExposure.Period.allCases) { Text($0.rawValue).tag($0) }
            }
            .frame(width: 280)
            HStack {
                Toggle("Sun-hours heatmap", isOn: $showHeat)
                if computing { ProgressView().controlSize(.small) }
            }
            Toggle("Sun path", isOn: $showSunPath)
            if showSunPath {
                DatePicker("Path date", selection: $sunDate, displayedComponents: .date).frame(width: 220)
            }
            Toggle("Shadows at", isOn: $showShadows)
            if showShadows {
                HStack {
                    Slider(value: $shadowHour, in: 7...19.5, step: 0.25).frame(width: 160)
                    Text(hourLabel(shadowHour)).monospacedDigit()
                }
            }
            Picker("Best spots for", selection: $highlightCropID) {
                Text("—").tag("")
                ForEach(CropDatabase.sorted) { Text($0.name).tag($0.id) }
            }
            .frame(width: 280)
            if let c = highlightCrop {
                Text("Highlighting areas with ≥ \(Int(c.minSunHours)) h of direct sun").font(.caption).foregroundStyle(.secondary)
            }
            if tool != .select {
                Label("Click the map to place: \(tool.rawValue.lowercased())", systemImage: "hand.tap")
                    .font(.callout.bold()).foregroundStyle(.yellow)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Direct sun per day (\(period == .today ? "today" : "average"))").font(.caption.bold())
            HStack(spacing: 0) {
                ForEach(0..<11) { h in
                    Rectangle().fill(SunColor.color(hours: Double(h))).frame(width: 22, height: 10)
                }
            }
            HStack {
                Text("0 h"); Spacer(); Text("Part shade 3–6"); Spacer(); Text("10 h+")
            }
            .font(.caption2).frame(width: 242)
            let s = SolarCalculator.summary(date: sunDate, latitude: Home.latitude, longitude: Home.longitude)
            if let r = s.sunrise, let st = s.sunset {
                Text("☀︎ \(r.formatted(date: .omitted, time: .shortened)) – \(st.formatted(date: .omitted, time: .shortened)) · \(s.daylightHours.oneDecimal) h daylight · noon altitude \(Int(s.maxElevation))°")
                    .font(.caption2)
            }
            Text("Shade comes from the trees and buildings you trace on the map. Satellite imagery has no height data.")
                .font(.caption2).foregroundStyle(.secondary).frame(width: 260, alignment: .leading)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: Inspector

    @ViewBuilder private var inspector: some View {
        switch selection {
        case .bed(let id):
            if let bed = beds.first(where: { $0.persistentModelID == id }) {
                BedInspector(bed: bed, soils: soils, frame: frame, casters: casters) { context.delete(bed); selection = nil }
            } else { yardSummary }
        case .obstruction(let id):
            if let o = obstructions.first(where: { $0.persistentModelID == id }) {
                ObstructionInspector(o: o) { context.delete(o); selection = nil }
            } else { yardSummary }
        case nil:
            yardSummary
        }
    }

    private var yardSummary: some View {
        Form {
            Section("How to map your yard") {
                Text("1. Pick **Add tree** and click the center of each tree canopy you can see on the satellite image. Drag the radius until the circle matches the canopy, and enter an estimated height.")
                Text("2. Use **Add building / fence** for the house, sheds, and privacy fences. Match the footprint and set the height (a one-story roof peak is about 15–18 ft).")
                Text("3. Add **beds** where you grow, or want to. Each bed's sun hours update automatically.")
                Text("4. Use **Best spots for** to see where a crop will get enough sun.")
            }
            Section("Map area") {
                Slider(value: $yardRadiusM, in: 15...70, step: 5) { Text("Radius \(Int(yardRadiusM)) m") }
            }
            Section("Beds by sun (\(period.rawValue))") {
                if beds.isEmpty { Text("No beds yet").foregroundStyle(.secondary) }
                ForEach(beds) { bed in
                    let h = SunExposure.bedSunHours(bed, frame: frame, period: period, casters: casters)
                    Button { select(.bed(bed.persistentModelID)) } label: {
                        HStack {
                            Circle().fill(SunColor.color(hours: h)).frame(width: 10)
                            Text(bed.name)
                            Spacer()
                            Text("\(h.oneDecimal) h · \(SunExposure.label(hours: h))").foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Actions

    private func isSelected(_ b: GardenBed) -> Bool { selection == .bed(b.persistentModelID) }
    private func isSelected(_ o: Obstruction) -> Bool { selection == .obstruction(o.persistentModelID) }

    private func select(_ s: MapSelection) {
        selection = s
        inspectorShown = true
    }

    private func place(at c: CLLocationCoordinate2D) {
        switch tool {
        case .select: return
        case .addBed:
            let bed = GardenBed(name: "Bed \(beds.count + 1)", latitude: c.latitude, longitude: c.longitude)
            bed.soil = soils.first
            context.insert(bed)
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

    private func computeHeat() async {
        computing = true
        let frame = self.frame, casters = self.casters, period = self.period, radius = yardRadiusM
        let lat = Home.latitude, lon = Home.longitude
        let cells = await Task.detached(priority: .userInitiated) { () -> [HeatCell] in
            let n = 28
            let size = radius * 2 / Double(n)
            let dates = period.dates(year: Calendar.current.component(.year, from: .now))
            let sampleSets = dates.map { (Calendar.current.component(.month, from: $0), SolarCalculator.daySamples(date: $0, latitude: lat, longitude: lon)) }
            var out: [HeatCell] = []
            out.reserveCapacity(n * n)
            for i in 0..<n {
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
        }.value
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
        return obstructions.map { o in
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
    let onDelete: () -> Void

    var body: some View {
        Form {
            Section("Bed") {
                TextField("Name", text: $bed.name)
                Stepper("Width \(Int(bed.widthFt)) ft", value: $bed.widthFt, in: 1...50)
                Stepper("Length \(Int(bed.lengthFt)) ft", value: $bed.lengthFt, in: 1...100)
                Slider(value: $bed.rotationDeg, in: 0...180, step: 5) { Text("Rotate \(Int(bed.rotationDeg))°") }
                Toggle("Raised bed", isOn: $bed.isRaised)
                Picker("Soil", selection: $bed.soil) {
                    Text("Unspecified").tag(SoilProfile?.none)
                    ForEach(soils) { Text($0.name).tag(Optional($0)) }
                }
                Picker("Measured sun zone", selection: $bed.sunZone) {
                    Text("None (use shade model)").tag(SunZone?.none)
                    ForEach(zones) { Text("\($0.area): \($0.name)").tag(Optional($0)) }
                }
                NudgeControl(lat: $bed.latitude, lon: $bed.longitude)
            }
            Section("Sun exposure\(bed.sunZone != nil ? " (model, see zone for measured)" : "")") {
                if let z = bed.sunZone {
                    let m = Calendar.current.component(.month, from: .now)
                    LabeledContent("Measured this month", value: z.hours(month: m).map { "\($0.oneDecimal) h \(z.window(month: m) ?? "")" } ?? "Unknown")
                }
                ForEach([SunExposure.Period.coolSeason, .springSeason, .summer, .winterSolstice, .summerSolstice]) { p in
                    let h = SunExposure.bedSunHours(bed, frame: frame, period: p, casters: casters)
                    LabeledContent(p.rawValue) {
                        Text("\(h.oneDecimal) h").foregroundStyle(SunColor.color(hours: h))
                    }
                }
            }
            Section("Good fits for this spot") {
                let h = SunExposure.bedSunHours(bed, frame: frame, period: .coolSeason, casters: casters)
                let hs = SunExposure.bedSunHours(bed, frame: frame, period: .springSeason, casters: casters)
                let fits = CropDatabase.sorted.filter { $0.minSunHours <= ($0.season == .cool ? h : hs) }
                Text(fits.map(\.name).joined(separator: ", ")).font(.callout)
            }
            Section("Notes") { TextEditor(text: $bed.notes).frame(minHeight: 60) }
            Button("Delete bed", role: .destructive, action: onDelete)
        }
        .formStyle(.grouped)
    }
}

struct ObstructionInspector: View {
    @Bindable var o: Obstruction
    let onDelete: () -> Void

    var body: some View {
        Form {
            Section("Shade source") {
                TextField("Name", text: $o.name)
                Picker("Type", selection: Binding(get: { o.kind }, set: { o.kind = $0 })) {
                    ForEach(ObstructionKind.allCases) { Text($0.label).tag($0) }
                }
                Stepper("Height \(Int(o.heightFt)) ft", value: $o.heightFt, in: 3...120)
                if o.kind.isRectangular {
                    Stepper("Width \(Int(o.widthFt)) ft", value: $o.widthFt, in: 1...200)
                    Stepper("Length \(Int(o.lengthFt)) ft", value: $o.lengthFt, in: 1...200)
                    Slider(value: $o.rotationDeg, in: 0...180, step: 1) { Text("Rotate \(Int(o.rotationDeg))°") }
                } else {
                    Slider(value: $o.radiusFt, in: 2...50, step: 1) { Text("Canopy radius \(Int(o.radiusFt)) ft") }
                }
                NudgeControl(lat: $o.latitude, lon: $o.longitude)
            }
            Section {
                Text(hint).font(.callout).foregroundStyle(.secondary)
            }
            Button("Delete", role: .destructive, action: onDelete)
        }
        .formStyle(.grouped)
    }

    private var hint: String {
        switch o.kind {
        case .building: "One-story Florida home: about 12 ft eaves, 16–20 ft ridge. Two-story: about 25–28 ft."
        case .fence: "A standard privacy fence is 6 ft. Set the width to 0.5 ft for a thin fence line."
        case .evergreenTree: "Live oaks run 40–60 ft, slash and longleaf pines 50–80 ft. Match the circle to the canopy edge on the imagery."
        case .deciduousTree: "Modeled as leafless (30% shade) Dec–Feb and full shade the rest of the year."
        case .palm: "Sabal (cabbage) palms run 30–50 ft with a thin canopy, about 50% shade."
        }
    }
}

/// Fine-position control: nudge by 1 ft in any direction.
struct NudgeControl: View {
    @Binding var lat: Double
    @Binding var lon: Double

    var body: some View {
        LabeledContent("Nudge 1 ft") {
            HStack(spacing: 4) {
                Button { move(0, 1) } label: { Image(systemName: "arrow.up") }
                Button { move(0, -1) } label: { Image(systemName: "arrow.down") }
                Button { move(-1, 0) } label: { Image(systemName: "arrow.left") }
                Button { move(1, 0) } label: { Image(systemName: "arrow.right") }
            }
            .buttonStyle(.bordered).controlSize(.small)
        }
    }

    private func move(_ dx: Double, _ dy: Double) {
        let f = LocalFrame(origin: .init(latitude: lat, longitude: lon))
        let c = f.toCoord(SIMD2(dx * 0.3048, dy * 0.3048))
        lat = c.latitude; lon = c.longitude
    }
}
