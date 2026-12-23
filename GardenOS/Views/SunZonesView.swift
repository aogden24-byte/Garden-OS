import SwiftUI
import SwiftData
import Charts

struct SunZonesView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var app
    @Query(sort: \SunZone.sortOrder) private var zones: [SunZone]
    @Query private var obstructions: [Obstruction]
    @Query private var plants: [YardPlant]
    @State private var selectedID: PersistentIdentifier?
    @State private var confirmingDelete = false

    private var selected: SunZone? { zones.first { $0.persistentModelID == selectedID } }

    var body: some View {
        SplitPage {
            List(selection: $selectedID) {
                ForEach(Dictionary(grouping: zones, by: \.area).sorted { $0.key < $1.key }, id: \.key) { area, items in
                    Section(area) {
                        ForEach(items) { z in
                            ListRow(z.name, subtitle: "Dec \(hoursText(z, 12)) · Jun \(hoursText(z, 6)) · \(z.beds.count) bed\(z.beds.count == 1 ? "" : "s")")
                                .tag(z.persistentModelID)
                                .contextMenu { Button("Delete…", role: .destructive) { selectedID = z.persistentModelID; confirmingDelete = true } }
                        }
                    }
                }
            }
            .onDeleteCommand { if selected != nil { confirmingDelete = true } }
        } detail: {
            if let z = selected {
                ZoneDetail(zone: z, casters: ShadeCaster.all(obstructions, plants, frame: Home.frame)) { confirmingDelete = true }
                    .id(z.persistentModelID)
            } else {
                overview
            }
        }
        .toolbar {
            Button { selectedID = nil } label: { Label("Compare Zones", systemImage: "chart.xyaxis.line") }
                .help("Show the chart comparing all zones")
                .disabled(selectedID == nil)
            Button {
                let z = SunZone(name: "New zone", area: "Measured areas", monthlyHours: Array(repeating: -1, count: 12),
                                sunWindows: Array(repeating: "", count: 12), sortOrder: (zones.map(\.sortOrder).max() ?? -1) + 1)
                context.insert(z)
                try? context.save()
                selectedID = z.persistentModelID
            } label: { Label("Add Zone", systemImage: "plus") }
                .help("Add a spot where you've measured the sun")
        }
        .onAppear(perform: showTarget)
        .onChange(of: app.target) { showTarget() }
        .confirmDelete("Delete \(selected?.name ?? "this zone")?",
                       message: "Its measured sun hours are removed. Beds linked to it go back to the app's own shade estimate. This can't be undone.",
                       isPresented: $confirmingDelete) {
            if let z = selected { selectedID = nil; context.delete(z); try? context.save() }
        }
    }

    /// Opens the zone a search result asked for.
    private func showTarget() {
        guard case .zone(let id)? = app.target else { return }
        app.target = nil
        selectedID = id
    }

    private func hoursText(_ z: SunZone, _ month: Int) -> String {
        z.hours(month: month).map { "\($0.oneDecimal) h" } ?? "not measured"
    }

    private var overview: some View {
        Page {
                PageHeader("Sun Zones", subtitle: "Spots where you've measured direct sun month by month. Where a bed is linked to a zone, your measurements replace the app's own shade estimate.")
                Card("Measured direct sun by month", symbol: "sun.max.fill", tint: .orange) {
                    if zones.isEmpty {
                        Text("No zones yet. Add one with the + button and type in the hours of direct sun you measure each month.").foregroundStyle(.secondary)
                    } else {
                        ZoneChart(zones: zones)
                    }
                    Text("Dashed lines: 6 hours is full sun, which most fruiting crops need. 4 hours is the least leafy greens will take. Round dots are months you measured; squares are estimates.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Card("What your measurements say", symbol: "text.magnifyingglass") {
                    let notes = SunZoneInsights.notes(zones)
                    if notes.isEmpty {
                        Text("Type in at least one month of sun hours for a zone and Garden OS will sum it up here.").foregroundStyle(.secondary)
                    } else {
                        Bullets(items: notes)
                    }
                }
                Card("How Garden OS uses these measurements", symbol: "lightbulb.fill", tint: .orange) {
                    Bullets(items: [
                        "A bed linked to a zone uses the hours you measured, in place of the app's own shade estimate, averaged over the months a crop is in the ground.",
                        "Planting suggestions name the hours of sun and warn about any month where a crop would drop below what it needs.",
                        "Zones marked as sitting between the house and solar panels get a height check, so tall crops that would shade the panels are moved down the list.",
                        "Each zone compares the shade estimate with your measurements for its beds. Adjust the heights of the fence, houses and trees on the Sun Map until the two agree, and the map becomes trustworthy for the rest of the yard.",
                        "The To-Do List uses the zones to say where not to put winter crops, and which months still need measuring.",
                    ])
                }
        }
    }
}

/// Plain-language reading of the measured sun hours, worked out from whatever zones exist.
enum SunZoneInsights {
    @MainActor static func notes(_ zones: [SunZone]) -> [String] {
        var out: [String] = []
        let measured = zones.filter { z in (1...12).contains { z.hours(month: $0) != nil } }
        for z in measured {
            let full = (1...12).filter { (z.hours(month: $0) ?? -1) >= 6 }
            let part = (1...12).filter { m in z.hours(month: m).map { $0 >= 4 && $0 < 6 } ?? false }
            let low = (1...12).filter { m in z.hours(month: m).map { $0 < 4 } ?? false }
            var parts: [String] = []
            if !full.isEmpty { parts.append("full sun (6 hours or more) in \(months(full))") }
            if !part.isEmpty { parts.append("enough for leafy greens and herbs (4 to 6 hours) in \(months(part))") }
            if !low.isEmpty { parts.append("too shady for most vegetables (under 4 hours) in \(months(low))") }
            out.append("\(z.name): " + parts.joined(separator: "; ") + ".")
        }
        guard !measured.isEmpty else { return out }
        let cool = [10, 11, 12, 1, 2]
        let coolKnown = measured.contains { z in cool.contains { z.hours(month: $0) != nil } }
        if coolKnown, !measured.contains(where: { z in cool.contains { (z.hours(month: $0) ?? -1) >= 6 } }) {
            out.append("No measured spot gets 6 hours between October and February, which is Central Florida's main vegetable season. Put tomatoes, broccoli and other sun-hungry winter crops somewhere sunnier, and use these spots for greens and herbs.")
        }
        if measured.count > 1, let best = measured.compactMap({ z in z.hours(month: 12).map { (z, $0) } }).max(by: { $0.1 < $1.1 }) {
            out.append("Your sunniest measured spot in December is \(best.0.name), with \(best.1.formatted()) hours.")
        }
        let summer = [5, 6, 7, 8]
        if measured.contains(where: { z in summer.contains { (z.hours(month: $0) ?? -1) >= 6 } }) {
            out.append("Spots with 6 hours or more in summer suit heat-lovers such as southern peas, sweet potatoes, okra, peppers and basil.")
        }
        let gaps = measured.filter { z in (1...12).contains { z.hours(month: $0) == nil } }
        if !gaps.isEmpty {
            out.append("Still to measure: " + gaps.map { z in "\(z.name) (\(months((1...12).filter { z.hours(month: $0) == nil })))" }.joined(separator: ", ") + ". Until then the app's shade estimate fills those months in.")
        }
        return out
    }

    /// "Apr–Aug, Oct" style list. A run that wraps the new year reads "Oct–Feb".
    static func months(_ ms: [Int]) -> String {
        guard !ms.isEmpty else { return "" }
        if ms.count == 12 { return "every month" }
        var runs: [[Int]] = []
        for m in ms.sorted() {
            if let last = runs.last?.last, m == last + 1 { runs[runs.count - 1].append(m) } else { runs.append([m]) }
        }
        if runs.count > 1, runs.first?.first == 1, runs.last?.last == 12 {
            runs[0] = runs.removeLast() + runs[0]
        }
        let names = Calendar.current.shortMonthSymbols
        return runs.map { r in r.count == 1 ? names[r[0] - 1] : "\(names[r[0] - 1])–\(names[r[r.count - 1] - 1])" }.joined(separator: ", ")
    }
}

struct ZoneChart: View {
    let zones: [SunZone]

    /// One line per zone, even when two zones share a name.
    private var series: [(zone: SunZone, label: String)] {
        var seen: [String: Int] = [:]
        return zones.map { z in
            let n = (seen[z.name] ?? 0) + 1
            seen[z.name] = n
            return (z, n == 1 ? z.name : "\(z.name) (\(n))")
        }
    }

    var body: some View {
        let top = max(8, (zones.flatMap { z in (1...12).compactMap { z.hours(month: $0) } }.max() ?? 8).rounded(.up))
        Chart {
            ForEach(series, id: \.label) { item in
                ForEach(1...12, id: \.self) { m in
                    if let h = item.zone.hours(month: m) {
                        LineMark(x: .value("Month", Calendar.current.shortMonthSymbols[m - 1]), y: .value("Hours", h))
                            .foregroundStyle(by: .value("Zone", item.label))
                        PointMark(x: .value("Month", Calendar.current.shortMonthSymbols[m - 1]), y: .value("Hours", h))
                            .foregroundStyle(by: .value("Zone", item.label))
                            .symbol(item.zone.measuredMonths.contains(m) ? .circle : .square)
                    }
                }
            }
            RuleMark(y: .value("Full sun", 6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(.orange)
                .annotation(position: .top, alignment: .leading) { Text("Full sun").font(.caption2).foregroundStyle(.secondary) }
            RuleMark(y: .value("Greens floor", 4)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(.teal)
                .annotation(position: .bottom, alignment: .leading) { Text("Least for greens").font(.caption2).foregroundStyle(.secondary) }
        }
        .chartXScale(domain: Calendar.current.shortMonthSymbols)
        .chartYScale(domain: 0...top)
        .chartYAxisLabel("Hours of direct sun")
        .frame(height: 240)
    }
}

struct ZoneDetail: View {
    @Bindable var zone: SunZone
    let casters: [ShadeCaster]
    let onDelete: () -> Void

    private var hasLimit: Binding<Bool> {
        Binding(get: { zone.maxPlantHeightFt != nil }, set: { zone.maxPlantHeightFt = $0 ? (zone.maxPlantHeightFt ?? 4) : nil })
    }
    private var limit: Binding<Double> {
        Binding(get: { zone.maxPlantHeightFt ?? 4 }, set: { zone.maxPlantHeightFt = $0 })
    }

    var body: some View {
        Form {
            Section("Zone") {
                TextField("Name", text: $zone.name)
                TextField("Area", text: $zone.area)
                Toggle("Between the House and Solar Panels", isOn: $zone.panelShadeRisk)
                    .help("Tall plants here could shade the panels, so a height limit applies")
                if zone.panelShadeRisk {
                    Toggle("I Know How High the Panels' Lower Edge Is", isOn: hasLimit)
                    if hasLimit.wrappedValue {
                        NumberField("Tallest Plant Allowed (ft)", value: limit, in: 0.5...30, decimals: 1)
                    } else {
                        Label("Measure from the ground to the panels' lower edge. Until then Garden OS can't keep tall crops out of this zone.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                Text(zone.source).font(.caption).foregroundStyle(.secondary)
            }
            Section("Hours of Direct Sun on a Clear Day") {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    GridRow {
                        Text("Month").bold(); Text("Hours").bold(); Text("Window").bold(); Text("Basis").bold()
                    }
                    ForEach(1...12, id: \.self) { m in
                        GridRow {
                            Text(Calendar.current.monthSymbols[m - 1])
                            NumberField("Hours", optional: hoursBinding(m), in: 0...16, decimals: 1, prompt: "h").frame(width: 56)
                                .labelsHidden().accessibilityLabel("\(Calendar.current.monthSymbols[m - 1]) hours of sun")
                            TextField("Sun window", text: windowBinding(m), prompt: Text("10:00–14:00")).frame(width: 130)
                                .labelsHidden().accessibilityLabel("\(Calendar.current.monthSymbols[m - 1]) sun window")
                            Toggle("Measured", isOn: measuredBinding(m)).toggleStyle(.checkbox)
                                .help("On: you measured this month. Off: it's an estimate.")
                        }
                    }
                }
                Text("Leave a month blank if you haven't measured it; the app's shade estimate fills it in. Readings within half an hour are close enough.").font(.caption).foregroundStyle(.secondary)
            }
            Section("What Fits Here, by Planting Month") {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                    ForEach(1...12, id: \.self) { m in
                        GridRow {
                            Text(Calendar.current.shortMonthSymbols[m - 1]).bold().frame(width: 34, alignment: .leading)
                            Text(fits(plantMonth: m)).font(.callout)
                        }
                    }
                }
                Text("Crops the University of Florida lists for planting that month in Central Florida, and that would get enough sun here while they grow\(zone.panelShadeRisk ? " and stay under the panel height limit" : "").")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Check the Shade Estimate Against Your Measurements") {
                if zone.beds.isEmpty {
                    Text("Link a bed to this zone (Yard → Beds, or the side panel of the Sun Map) to compare the app's estimate with your measurements.").foregroundStyle(.secondary)
                } else if casters.isEmpty {
                    Text("Trace the house, fence and trees on the Sun Map first. Nothing on the map casts shade yet.").foregroundStyle(.secondary)
                } else {
                    ForEach(zone.beds) { bed in calibration(bed) }
                }
            }
            Section("Notes") { TextEditor(text: $zone.notes).frame(minHeight: 50).accessibilityLabel("Notes") }
            Section { Button("Delete Zone…", role: .destructive, action: onDelete) }
        }
        .detailForm()
    }

    private func calibration(_ bed: GardenBed) -> some View {
        let rows: [(Int, Double, Double)] = (1...12).compactMap { m in
            zone.hours(month: m).map { (m, $0, SunExposure.monthlyModelHours(bed, month: m, frame: Home.frame, casters: casters)) }
        }
        let bias = rows.isEmpty ? 0 : rows.map { $0.2 - $0.1 }.reduce(0, +) / Double(rows.count)
        return VStack(alignment: .leading, spacing: 4) {
            Text(bed.name).bold()
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 2) {
                GridRow { Text("Month").bold(); Text("Measured").bold(); Text("Estimated").bold(); Text("Difference").bold() }
                ForEach(rows, id: \.0) { m, meas, model in
                    GridRow {
                        Text(Calendar.current.shortMonthSymbols[m - 1])
                        Text("\(meas.oneDecimal) h")
                        Text("\(model.oneDecimal) h")
                        Label(String(format: "%+.1f h", model - meas), systemImage: abs(model - meas) <= 0.5 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(abs(model - meas) <= 0.5 ? .green : .orange)
                    }
                }
            }
            .font(.callout.monospacedDigit())
            Text(abs(bias) <= 0.5 ? "The estimate matches your measurements to within half an hour on average."
                 : bias > 0 ? "The estimate shows \(bias.oneDecimal) h more sun than you measured. On the Sun Map, make the fence, houses and trees taller or the tree canopies wider."
                 : "The estimate shows \((-bias).oneDecimal) h less sun than you measured. On the Sun Map, lower those heights or shrink the canopies, or check where the bed sits.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func fits(plantMonth m: Int) -> String {
        let limit = zone.panelShadeRisk ? zone.maxPlantHeightFt : nil
        let crops = CropDatabase.sorted.filter { c in
            guard c.isPlantable(month: m) else { return false }
            let hs = CropDatabase.growthMonths(c, plantMonth: m).compactMap { zone.hours(month: $0) }
            guard !hs.isEmpty else { return false }
            if let limit, (CropDatabase.matureHeightFt[c.id] ?? 2) > limit { return false }
            return hs.reduce(0, +) / Double(hs.count) >= c.minSunHours
        }
        if (1...12).allSatisfy({ zone.hours(month: $0) == nil }) { return "—" }
        return crops.isEmpty ? "Nothing meets its sun minimum" : crops.map(\.name).joined(separator: ", ")
    }

    private func hoursBinding(_ m: Int) -> Binding<Double?> {
        Binding(get: { zone.hours(month: m) },
                set: { v in var a = zone.monthlyHours; while a.count < 12 { a.append(-1) }; a[m - 1] = v ?? -1; zone.monthlyHours = a })
    }
    private func windowBinding(_ m: Int) -> Binding<String> {
        Binding(get: { zone.window(month: m) ?? "" },
                set: { v in var a = zone.sunWindows; while a.count < 12 { a.append("") }; a[m - 1] = v; zone.sunWindows = a })
    }
    private func measuredBinding(_ m: Int) -> Binding<Bool> {
        Binding(get: { zone.measuredMonths.contains(m) },
                set: { on in zone.measuredMonths = on ? Array(Set(zone.measuredMonths + [m])).sorted() : zone.measuredMonths.filter { $0 != m } })
    }
}
