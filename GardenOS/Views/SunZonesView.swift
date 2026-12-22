import SwiftUI
import SwiftData
import Charts

struct SunZonesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SunZone.sortOrder) private var zones: [SunZone]
    @Query private var obstructions: [Obstruction]
    @State private var selected: SunZone?

    var body: some View {
        HSplitView {
            List(selection: $selected) {
                ForEach(Dictionary(grouping: zones, by: \.area).sorted { $0.key < $1.key }, id: \.key) { area, items in
                    Section(area) {
                        ForEach(items) { z in
                            VStack(alignment: .leading) {
                                Text(z.name).bold()
                                Text("Dec \(z.hours(month: 12).map { "\($0.oneDecimal) h" } ?? "?") · Jun \(z.hours(month: 6).map { "\($0.oneDecimal) h" } ?? "?") · \(z.beds.count) bed(s)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .tag(z)
                        }
                    }
                }
            }
            .frame(minWidth: 240, maxWidth: 320)

            Group {
                if let z = selected { ZoneDetail(zone: z, casters: obstructions.map { ShadeCaster($0, frame: Home.frame) }) { context.delete(z); selected = nil } }
                else { overview }
            }
            .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Sun Zones")
        .toolbar {
            Button {
                let z = SunZone(name: "New zone", area: "Measured areas", monthlyHours: Array(repeating: -1, count: 12),
                                sunWindows: Array(repeating: "", count: 12), sortOrder: zones.count)
                context.insert(z); selected = z
            } label: { Label("Add zone", systemImage: "plus") }
        }
    }

    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Card("Measured direct sun by month", symbol: "sun.max.fill") {
                    ZoneChart(zones: zones)
                    Text("Dashed lines: 6 h (full sun, needed by most fruiting crops) and 4 h (the floor for leafy greens).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Card("How the app uses these measurements", symbol: "lightbulb.fill") {
                    Bullets(items: [
                        "Beds linked to a zone use these measured hours instead of the geometric shade model, averaged across the months the crop is in the ground.",
                        "Each recommendation names the sun window (e.g. \"Sun 10:15–17:10\") and flags months where a crop dips below its minimum.",
                        "Beds between the house and the fence panels get a height check, so tall crops that would shade the panels are ranked down.",
                        "Calibration: each zone compares the model with your measurements for its linked beds. Adjust the traced fence, neighbor house and tree heights until they match, and the heatmap becomes reliable for the rest of the yard.",
                        "What to Do Next uses the zones to say where not to put winter crops, and when summer data is missing.",
                    ])
                }
                Card("What your NE side-yard data says", symbol: "text.magnifyingglass") {
                    Bullets(items: [
                        "No zone reaches 6 h from September through March, and Oct–Feb is 1–3.5 h. That's below the 4 h floor even for lettuce and greens. Don't plan the main cool-season garden here.",
                        "April–August, the fence zone gets 6–7 h, enough for basil, southern peas, sweet potatoes, Malabar spinach and peppers (7 h is marginal). That's Florida's hard season, so pick heat-lovers.",
                        "The fence SE end is the best winter spot (3.5 h in Dec). Use it for shade-tolerant herbs and greens to stretch the cool season, not for fruiting crops.",
                        "Summer sun here is late morning to mid-afternoon, the harshest light. 'Part shade' plants still need to tolerate strong midday sun.",
                        "Keep crops between the house and panels short (lettuce, herbs, strawberries, bush beans) until you've set the panel clearance height.",
                    ])
                }
            }
            .padding()
        }
    }
}

struct ZoneChart: View {
    let zones: [SunZone]
    var body: some View {
        Chart {
            ForEach(zones) { z in
                ForEach(1...12, id: \.self) { m in
                    if let h = z.hours(month: m) {
                        LineMark(x: .value("Month", Calendar.current.shortMonthSymbols[m - 1]), y: .value("Hours", h))
                            .foregroundStyle(by: .value("Zone", z.name))
                        PointMark(x: .value("Month", Calendar.current.shortMonthSymbols[m - 1]), y: .value("Hours", h))
                            .foregroundStyle(by: .value("Zone", z.name))
                            .symbol(z.measuredMonths.contains(m) ? .circle : .square)
                    }
                }
            }
            RuleMark(y: .value("Full sun", 6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(.orange)
            RuleMark(y: .value("Greens floor", 4)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(.teal)
        }
        .chartXScale(domain: Calendar.current.shortMonthSymbols)
        .chartYScale(domain: 0...8)
        .frame(height: 220)
    }
}

struct ZoneDetail: View {
    @Bindable var zone: SunZone
    let casters: [ShadeCaster]
    let onDelete: () -> Void
    @State private var hasLimit = false
    @State private var limit = 4.0

    var body: some View {
        Form {
            Section("Zone") {
                TextField("Name", text: $zone.name)
                TextField("Area", text: $zone.area)
                Toggle("Between the house and solar panels (height limit applies)", isOn: $zone.panelShadeRisk)
                if zone.panelShadeRisk {
                    Toggle("Panel lower-edge height known", isOn: $hasLimit)
                    if hasLimit {
                        Stepper("Max plant height \(limit.oneDecimal) ft", value: $limit, in: 0.5...12, step: 0.5)
                    } else {
                        Text("Measure the panels' lower edge (clear it with Andrew, per your sun profile) so tall crops are kept out of this zone.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                Text(zone.source).font(.caption).foregroundStyle(.secondary)
            }
            Section("Monthly direct sun (clear day, ±30 min)") {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    GridRow {
                        Text("Month").bold(); Text("Hours").bold(); Text("Window").bold(); Text("Basis").bold()
                    }
                    ForEach(1...12, id: \.self) { m in
                        GridRow {
                            Text(Calendar.current.monthSymbols[m - 1])
                            TextField("h", value: hoursBinding(m), format: .number).frame(width: 50)
                            TextField("e.g. 10:00–14:00", text: windowBinding(m)).frame(width: 130)
                            Toggle("Measured", isOn: measuredBinding(m)).toggleStyle(.checkbox)
                        }
                    }
                }
                Text("Leave hours blank for unknown months. The shade model fills them in.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Fits this zone") {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                    ForEach(1...12, id: \.self) { m in
                        GridRow {
                            Text(Calendar.current.shortMonthSymbols[m - 1]).bold().frame(width: 34, alignment: .leading)
                            Text(fits(plantMonth: m)).font(.callout)
                        }
                    }
                }
                Text("Crops plantable that month (UF/IFAS Central FL) whose average sun over their growing months meets their minimum\(zone.panelShadeRisk ? ", and that stay under the panel height limit" : "").")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Calibrate the shade model") {
                if zone.beds.isEmpty {
                    Text("Link a bed to this zone (Beds & Plantings or the Sun Map inspector) to compare the model with your measurements.").foregroundStyle(.secondary)
                } else if casters.isEmpty {
                    Text("Trace the house, fence and trees on the Sun Map first. The model has nothing to cast shade yet.").foregroundStyle(.secondary)
                } else {
                    ForEach(zone.beds) { bed in calibration(bed) }
                }
            }
            Section("Notes") { TextEditor(text: $zone.notes).frame(minHeight: 50) }
            Button("Delete zone", role: .destructive, action: onDelete)
        }
        .formStyle(.grouped)
        .onAppear { hasLimit = zone.maxPlantHeightFt != nil; limit = zone.maxPlantHeightFt ?? 4 }
        .onChange(of: hasLimit) { zone.maxPlantHeightFt = hasLimit ? limit : nil }
        .onChange(of: limit) { if hasLimit { zone.maxPlantHeightFt = limit } }
    }

    private func calibration(_ bed: GardenBed) -> some View {
        let rows: [(Int, Double, Double)] = (1...12).compactMap { m in
            zone.hours(month: m).map { (m, $0, SunExposure.monthlyModelHours(bed, month: m, frame: Home.frame, casters: casters)) }
        }
        let bias = rows.isEmpty ? 0 : rows.map { $0.2 - $0.1 }.reduce(0, +) / Double(rows.count)
        return VStack(alignment: .leading, spacing: 4) {
            Text(bed.name).bold()
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 2) {
                GridRow { Text("Month").bold(); Text("Measured").bold(); Text("Model").bold(); Text("Δ").bold() }
                ForEach(rows, id: \.0) { m, meas, model in
                    GridRow {
                        Text(Calendar.current.shortMonthSymbols[m - 1])
                        Text("\(meas.oneDecimal) h")
                        Text("\(model.oneDecimal) h")
                        Text(String(format: "%+.1f", model - meas)).foregroundStyle(abs(model - meas) <= 0.5 ? .green : .orange)
                    }
                }
            }
            .font(.callout.monospacedDigit())
            Text(abs(bias) <= 0.5 ? "The model matches your measurements within ±30 min on average."
                 : bias > 0 ? "The model shows \(bias.oneDecimal) h more sun than measured. Raise the traced heights or widen the canopies of the fence, neighbor house and trees, especially to the east (morning) and southwest (the house)."
                 : "The model shows \((-bias).oneDecimal) h less sun than measured. Lower the traced heights or shrink the canopies, or check the bed's position.")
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
