import SwiftUI
import SwiftData
import simd

/// A spot or an outline in the yard that is about to become a plant record: where it is and how big the mark was.
struct PlantArea: Identifiable {
    let id = UUID()
    /// Meters east and north of the home point.
    var center: SIMD2<Double>
    var lengthFt: Double
    var spreadFt: Double
    var rotationDeg: Double
    /// True when it came from a loop drawn around something, so the size is real. False for a drop at a spot.
    var fromLoop: Bool

    /// Fits the loop's points with a box: its middle, its long and short sides, and which way the long side runs.
    static func fitting(_ pts: [SIMD2<Double>]) -> PlantArea {
        let n = Double(pts.count)
        let c = pts.reduce(SIMD2<Double>.zero, +) / n
        var sxx = 0.0, syy = 0.0, sxy = 0.0
        for p in pts { let d = p - c; sxx += d.x * d.x; syy += d.y * d.y; sxy += d.x * d.y }
        // The direction the points spread most along: the long side.
        let theta = 0.5 * atan2(2 * sxy, sxx - syy)
        let u = SIMD2(cos(theta), sin(theta)), v = SIMD2(-sin(theta), cos(theta))
        var lo1 = Double.infinity, hi1 = -Double.infinity, lo2 = Double.infinity, hi2 = -Double.infinity
        for p in pts {
            let d = p - c
            lo1 = min(lo1, simd_dot(d, u)); hi1 = max(hi1, simd_dot(d, u))
            lo2 = min(lo2, simd_dot(d, v)); hi2 = max(hi2, simd_dot(d, v))
        }
        let long = max(1, (hi1 - lo1) / 0.3048), short = max(1, (hi2 - lo2) / 0.3048)
        // The long side's bearing, degrees clockwise from north (u is east, north).
        let bearing = (atan2(u.x, u.y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 180)
        return PlantArea(center: c, lengthFt: long, spreadFt: short, rotationDeg: bearing, fromLoop: true)
    }
}

/// "What's growing here?": pick from the plant list, check the size, and save it as a plant on record.
struct IdentifyPlantSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let area: PlantArea
    let onSaved: (YardPlant) -> Void

    @State private var filter = ""
    @State private var picked: LandscapePlant?
    @State private var name = ""
    @State private var variety = ""
    @State private var kind = PlantKind.shrub
    @State private var heightFt = 6.0
    @State private var spreadFt = 5.0
    @State private var lengthFt = 5.0
    @State private var alreadyHere = true
    @State private var plantedAt = Date.now
    @State private var notes = ""

    private var frame: LocalFrame { Home.frame }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("What's growing here?").font(.title2.weight(.semibold))
                    Text(area.fromLoop ? "You marked about \(area.lengthFt.formatted(.number.precision(.fractionLength(0)))) × \(area.spreadFt.formatted(.number.precision(.fractionLength(0)))) ft. Pick what it is; Garden OS keeps it on the map and counts its shade."
                                       : "Pick what to put at that spot. Garden OS keeps it on the map and counts its shade.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            Divider()
            HStack(spacing: 0) {
                list.frame(width: 300)
                Divider()
                details.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(alreadyHere ? "Add to the Map" : "Plant It") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(picked == nil || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
        }
        .frame(width: 760, height: 580)
    }

    private var list: some View {
        VStack(spacing: 0) {
            FilterField(prompt: "Find a plant (tangelo, hedge, palm, edible, medicinal…)", text: $filter).padding(10)
            List(selection: Binding(get: { picked?.id }, set: { id in if let id, let p = LandscapePlants.plant(id) { choose(p) } })) {
                if filter.trimmingCharacters(in: .whitespaces).isEmpty {
                    ForEach(PlantGroup.allCases) { group in
                        let items = LandscapePlants.sorted.filter { $0.group == group }
                        if !items.isEmpty {
                            Section(group.rawValue) { ForEach(items) { row($0) } }
                        }
                    }
                } else {
                    let found = LandscapePlants.search(filter)
                    if found.isEmpty { Text("Nothing matches. Pick “Something else” and name it.").foregroundStyle(.secondary) }
                    ForEach(found) { row($0) }
                }
            }
        }
    }

    private func row(_ p: LandscapePlant) -> some View {
        HStack {
            Image(systemName: p.kind.symbol).foregroundStyle(Color.accentColor).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(p.name)
                Text("\(p.kind.label) · about \(p.heightFt.formatted()) ft tall · \(Int(p.minSunHours))+ h sun").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            TraitTags(traits: .of(p), compact: true)
        }
        .tag(p.id)
    }

    @ViewBuilder private var details: some View {
        if let p = picked {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Variety", text: $variety, prompt: Text("Optional, like Minneola"))
                    Picker("Shape", selection: $kind) { ForEach(PlantKind.allCases) { Text($0.label).tag($0) } }
                } header: { Text(p.name) } footer: { Text(p.tip) }
                Section("Size now, in feet") {
                    TextField("Height", value: $heightFt, format: .number.precision(.fractionLength(0...1)))
                    TextField(kind == .hedge ? "Thickness" : "Spread (how wide)", value: $spreadFt, format: .number.precision(.fractionLength(0...1)))
                    if kind == .hedge || area.fromLoop {
                        TextField("Length of the run", value: $lengthFt, format: .number.precision(.fractionLength(0...1)))
                    }
                }
                Section("When it went in") {
                    Toggle("Already here when Garden OS started", isOn: $alreadyHere)
                    if !alreadyHere { DatePicker("Planted", selection: $plantedAt, in: ...Date.now, displayedComponents: .date) }
                }
                if !PlantTraits.of(p).tags.isEmpty {
                    Section("Uses and cautions") { TraitLines(traits: .of(p)) }
                }
                Section("Care") {
                    LabeledContent("Water", value: p.water)
                    LabeledContent("Sun", value: "At least \(Int(p.minSunHours)) h a day")
                }
                Section("Notes") { TextEditor(text: $notes).frame(minHeight: 50) }
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("Pick a plant from the list", systemImage: "leaf", description: Text("Search by name, or browse the groups. “Something else” covers anything not listed."))
        }
    }

    private func choose(_ p: LandscapePlant) {
        picked = p
        if name.isEmpty || name == LandscapePlants.plant(picked?.id ?? "")?.name || true { name = p.name }
        kind = p.kind
        heightFt = p.heightFt
        if area.fromLoop {
            spreadFt = p.kind == .hedge ? min(area.spreadFt, p.spreadFt) : max(area.spreadFt, area.lengthFt)
            lengthFt = area.lengthFt
            if area.lengthFt > max(area.spreadFt, 4) * 1.6, p.kind == .shrub { kind = .hedge }
        } else {
            spreadFt = p.spreadFt
            lengthFt = p.spreadFt
        }
    }

    private func save() {
        guard let p = picked else { return }
        let c = frame.toCoord(area.center)
        let plant = YardPlant(name: name.trimmingCharacters(in: .whitespaces), catalogID: p.id, kind: kind, latitude: c.latitude, longitude: c.longitude,
                              heightFt: max(0.5, heightFt), spreadFt: max(0.5, spreadFt), lengthFt: kind == .hedge || area.fromLoop ? max(0.5, lengthFt) : nil,
                              rotationDeg: area.rotationDeg, plantedAt: alreadyHere ? nil : plantedAt, variety: variety, notes: notes)
        context.insert(plant)
        try? context.save()
        onSaved(plant)
        dismiss()
    }
}

/// The side panel for a plant on record in the 3D Yard.
struct PlantInspector: View {
    @Bindable var plant: YardPlant
    let frame: LocalFrame
    let casters: [ShadeCaster]
    let onDone: () -> Void
    let onDelete: () -> Void
    /// Set when the panel is shown away from the yard (in Beds & Plantings): a button that leads to the plant in the 3D Yard.
    var showInYard: (() -> Void)? = nil
    @State private var logging = false
    @Environment(WeatherService.self) private var weather
    @Environment(\.modelContext) private var context
    @Query private var gauge: [RainGaugeReading]

    /// The next month it is due a feed, in words.
    private var nextFeedText: String? {
        guard let f = CareAdvisor.feeding(for: plant), !f.months.isEmpty else { return nil }
        let cal = Calendar.current, month = cal.component(.month, from: .now), year = cal.component(.year, from: .now)
        let fedThisMonth = plant.careEvents.contains { $0.kind == .fed && cal.isDate($0.date, equalTo: .now, toGranularity: .month) }
        if f.months.contains(month) && !fedThisMonth { return "Due this month (\(cal.monthSymbols[month - 1]))" }
        let next = f.months.first { $0 > month } ?? f.months[0]
        return "\(cal.monthSymbols[next - 1]) \(String(next > month ? year : year + 1))"
    }

    /// "Feb, May and Aug: citrus fertilizer…", or that it needs none.
    private var feedingText: String {
        guard let f = CareAdvisor.feeding(for: plant) else { return "Needs no feeding once it's settled in." }
        let names = f.months.map { Calendar.current.shortMonthSymbols[$0 - 1] }
        return "Feed in \(names.formatted(.list(type: .and))) with \(f.what). Garden OS puts it on the To-Do List when the month comes."
    }

    private var sunNow: Double {
        SunExposure.averageSunHours(at: frame.toXY(plant.coordinate), period: .month(Calendar.current.component(.month, from: .now)),
                                    latitude: Home.latitude, longitude: Home.longitude, casters: casters.filter { $0.center != frame.toXY(plant.coordinate) },
                                    // The scan shows the plant itself; its own canopy is not shade on it.
                                    own: YardRect(center: frame.toXY(plant.coordinate), widthM: plant.spreadFt * 0.3048 * 1.2,
                                                  lengthM: (plant.isRun ? plant.lengthFt : plant.spreadFt) * 0.3048 * 1.2, rotationDeg: plant.rotationDeg))
    }

    var body: some View {
        Form {
            if showInYard == nil { InspectorHeader(title: plant.kind.label, onDone: onDone) }
            Section {
                Button { logging = true } label: { Label("Log an Update…", systemImage: "square.and.pencil") }
                    .help("Note how it's growing, a pest you spotted, a feeding or a pruning")
                if let showInYard {
                    Button(action: showInYard) { Label("Show in the 3D Yard", systemImage: "view.3d") }
                        .help("Opens the yard and flies to this plant")
                }
            }
            if plant.isActive {
                Section("What to expect") {
                    if let f = PlantOutlook.fruitForecast(for: plant) {
                        LabeledContent("Next fruit") { Text(f.headline).foregroundStyle(f.inSeason ? .green : .primary).multilineTextAlignment(.trailing) }
                        Text(f.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Not grown for fruit.").font(.callout).foregroundStyle(.secondary)
                    }
                }
                Section {
                    let w = PlantOutlook.watering(for: plant, weather: weather.days, gauge: gauge)
                    LabeledContent("Next watering") { Text(w.headline).foregroundStyle(w.dueNow ? .blue : .primary).multilineTextAlignment(.trailing) }
                    Text(w.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        if let last = plant.lastWateredAt {
                            Text("Last watered \(last.formatted(.dateTime.weekday(.abbreviated).month().day())).").font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("I Watered It") { plant.lastWateredAt = .now; try? context.save() }
                            .help("Records a watering today, so the next date is worked out from it")
                    }
                } header: {
                    Text("Water")
                } footer: {
                    Text("Worked out from the rain that has fallen, the forecast, and how fast the air is drying things this time of year. It is an estimate: a finger in the soil is the final word.")
                }
                Section("Feeding") {
                    if let next = nextFeedText { LabeledContent("Next feed", value: next) }
                    Text(feedingText).font(.callout).fixedSize(horizontal: false, vertical: true)
                    if plant.inPot {
                        Text("In a pot, use half the amount on the label and feed a little more often: watering washes the feed out of the mix.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Section {
                TextField("Name", text: $plant.name)
                TextField("Variety", text: $plant.variety, prompt: Text("Optional"))
                Picker("Shape", selection: $plant.kind) { ForEach(PlantKind.allCases) { Text($0.label).tag($0) } }
                if let c = plant.catalog { LabeledContent("Listed as", value: c.name) }
                Toggle("Grows in a pot", isOn: $plant.inPot)
                    .help("Turn on for a plant in a pot or planter. It is then listed under Potted plants")
            }
            if let c = plant.catalog, !PlantTraits.of(c).tags.isEmpty {
                Section("Uses and cautions") { TraitLines(traits: .of(c)) }
            }
            Section {
                TextField("Height", value: $plant.heightFt, format: .number.precision(.fractionLength(0...1)))
                TextField(plant.isRun ? "Thickness" : "Spread", value: $plant.spreadFt, format: .number.precision(.fractionLength(0...1)))
                if plant.kind == .hedge || plant.isRun {
                    TextField("Length of the run", value: $plant.lengthFt, format: .number.precision(.fractionLength(0...1)))
                    TextField("Runs toward (degrees from north)", value: $plant.rotationDeg, format: .number.precision(.fractionLength(0)))
                }
            } header: {
                Text("Size, in feet")
            } footer: {
                Text("Shade is worked out from these, so update them as it grows.")
            }
            Section("Planted") {
                Toggle("Already here when Garden OS started", isOn: Binding(get: { plant.plantedAt == nil }, set: { plant.plantedAt = $0 ? nil : .now }))
                if let d = plant.plantedAt {
                    DatePicker("Date", selection: Binding(get: { d }, set: { plant.plantedAt = $0 }), in: ...Date.now, displayedComponents: .date)
                }
                Text(plant.ageText).foregroundStyle(.secondary)
            }
            Section("Sun at its spot this month") {
                LabeledContent("Direct sun", value: "\(sunNow.oneDecimal) h a day (estimated)")
                if let c = plant.catalog {
                    if sunNow + 0.01 < c.minSunHours {
                        Label("Less than the \(Int(c.minSunHours)) h it wants. Expect slow growth or little fruit.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    } else {
                        Label("Enough: it wants at least \(Int(c.minSunHours)) h.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
            }
            Section("Care") {
                if let c = plant.catalog {
                    LabeledContent("Water", value: c.water)
                    Text(c.tip).font(.callout)
                }
                if plant.inPot {
                    Label("In a pot it dries out far faster than in the ground, and rain often misses it. Push a finger into the mix: water when the top inch or two is dry, until water runs out of the bottom. Feed lightly but more often, since watering washes the feed out. Move it to a pot one size up when roots circle the inside or come out of the holes.",
                          systemImage: "drop.fill").font(.callout).foregroundStyle(.secondary)
                }
                if let valve = plant.waterSwitch, !valve.isEmpty {
                    LabeledContent("On the water line run by", value: valve)
                }
            }
            CareHistorySection(events: plant.careEvents)
            Section("Notes") { TextEditor(text: $plant.notes).frame(minHeight: 60).accessibilityLabel("Notes") }
            Section { Button("Delete Plant…", role: .destructive, action: onDelete) }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $logging) { CareLogSheet(target: .plant(plant)) }
    }
}
