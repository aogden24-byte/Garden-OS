import SwiftUI
import SwiftData

struct BedsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var app
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var soils: [SoilProfile]
    @Query private var obstructions: [Obstruction]
    @Query private var plants: [YardPlant]
    @State private var selectedID: PersistentIdentifier?
    @State private var pendingDelete: GardenBed?
    @State private var confirmingDelete = false

    private var selected: GardenBed? { beds.first { $0.persistentModelID == selectedID } }

    var body: some View {
        SplitPage {
            List(selection: $selectedID) {
                ForEach(beds) { bed in
                    ListRow(bed.name, subtitle: "\(Int(bed.widthFt)) × \(Int(bed.lengthFt)) ft · \(bed.activePlantings.count) growing")
                        .tag(bed.persistentModelID)
                        .contextMenu { Button("Delete…", role: .destructive) { askDelete(bed) } }
                }
            }
            .onDeleteCommand { if let bed = selected { askDelete(bed) } }
            .overlay {
                if beds.isEmpty {
                    EmptyHint(title: "No beds yet", symbol: "square.dashed", message: "Add a bed with the + button, or place one on the Sun Map so its sun hours are worked out for you.")
                }
            }
        } detail: {
            if let bed = selected {
                BedDetail(bed: bed, soils: soils, casters: ShadeCaster.all(obstructions, plants, frame: Home.frame)) { askDelete(bed) }
                    .id(bed.persistentModelID)
            } else {
                EmptyHint(title: beds.isEmpty ? "Beds and plantings" : "Select a bed", symbol: "square.grid.2x2",
                          message: "Each bed keeps its plantings, harvests and crop-rotation history.")
            }
        }
        #if DEBUG
        .task {
            // `-uiBed 0` selects the first bed for screen captures.
            let d = UserDefaults.standard
            if d.object(forKey: "uiBed") != nil, beds.indices.contains(d.integer(forKey: "uiBed")) { selectedID = beds[d.integer(forKey: "uiBed")].persistentModelID }
        }
        #endif
        .toolbar {
            Button(action: addBed) { Label("Add Bed", systemImage: "plus") }
                .help("Add a bed")
        }
        .onAppear(perform: showTarget)
        .onChange(of: app.target) { showTarget() }
        .confirmDelete("Delete \(pendingDelete?.name ?? "this bed")?", message: deleteMessage, isPresented: $confirmingDelete) {
            guard let bed = pendingDelete else { return }
            if selectedID == bed.persistentModelID { selectedID = nil }
            context.delete(bed)
            try? context.save()
            pendingDelete = nil
        }
    }

    /// Opens the bed a search result asked for.
    private func showTarget() {
        guard case .bed(let id)? = app.target else { return }
        app.target = nil
        selectedID = id
    }

    private var deleteMessage: String {
        let n = pendingDelete?.plantings.count ?? 0
        return n == 0 ? "This can't be undone."
            : "Its \(n) planting record\(n == 1 ? "" : "s"), harvests and watering log go with it. This can't be undone."
    }

    private func askDelete(_ bed: GardenBed) {
        pendingDelete = bed
        confirmingDelete = true
    }

    private func addBed() {
        // Place near home, offset so new beds don't stack exactly.
        let c = Home.frame.toCoord(SIMD2(Double(beds.count) * 3, -10))
        let b = GardenBed(name: "Bed \(beds.count + 1)", latitude: c.latitude, longitude: c.longitude)
        b.soil = soils.first
        context.insert(b)
        try? context.save()
        selectedID = b.persistentModelID
    }
}

struct BedDetail: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SunZone.sortOrder) private var zones: [SunZone]
    @Bindable var bed: GardenBed
    let soils: [SoilProfile]
    let casters: [ShadeCaster]
    let onDelete: () -> Void
    @Query private var seeds: [SeedPacket]
    @State private var adding = false
    @State private var logging = false
    @State private var pendingDelete: Planting?
    @State private var confirmingDelete = false

    private var plantings: [Planting] { bed.plantings.sorted { $0.datePlanted > $1.datePlanted } }

    var body: some View {
        Form {
            Section {
                Button { logging = true } label: { Label("Log an Update…", systemImage: "square.and.pencil") }
                    .help("Note how things are growing, a pest you spotted, a feeding or a pruning")
            }
            Section("Bed") {
                TextField("Name", text: $bed.name)
                NumberField("Width (ft)", value: $bed.widthFt, in: 0.5...200, decimals: 1)
                NumberField("Length (ft)", value: $bed.lengthFt, in: 0.5...200, decimals: 1)
                Toggle("Raised bed", isOn: $bed.isRaised)
                Picker("Soil", selection: $bed.soil) {
                    Text("Unspecified").tag(SoilProfile?.none)
                    ForEach(soils) { Text($0.name).tag(Optional($0)) }
                }
                Picker("Measured sun zone", selection: $bed.sunZone) {
                    Text("None (use the app's shade estimate)").tag(SunZone?.none)
                    ForEach(zones) { Text("\($0.area): \($0.name)").tag(Optional($0)) }
                }
            }
            Section("Sun") {
                let cool = SunExposure.bedSunHours(bed, frame: Home.frame, period: .coolSeason, casters: casters)
                let spring = SunExposure.bedSunHours(bed, frame: Home.frame, period: .springSeason, casters: casters)
                LabeledContent("Cool season (estimated)", value: "\(cool.oneDecimal) h a day")
                LabeledContent("Spring season (estimated)", value: "\(spring.oneDecimal) h a day")
                if let z = bed.sunZone {
                    let m = Calendar.current.component(.month, from: .now)
                    LabeledContent("Measured this month (\(z.name))", value: z.hours(month: m).map { "\($0.oneDecimal) h · \(z.window(month: m) ?? "")" } ?? "Unknown")
                }
            }
            Section {
                if plantings.isEmpty {
                    Text("Nothing planted yet. Add a planting to track its harvest date, yield and water needs.").foregroundStyle(.secondary)
                }
                ForEach(plantings) { p in
                    PlantingRow(p: p)
                        .contextMenu { Button("Delete Planting…", role: .destructive) { pendingDelete = p; confirmingDelete = true } }
                }
                Button { adding = true } label: { Label("Add Planting…", systemImage: "plus") }
                    .help("Record something you planted in this bed")
            } header: {
                Text("Plantings")
            }
            Section {
                let families = plantings.compactMap { p in p.crop.map { "\(p.datePlanted.formatted(.dateTime.month().year())): \($0.family.rawValue)" } }
                if families.isEmpty {
                    Text("No history yet").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(families.prefix(6).enumerated()), id: \.offset) { _, line in Text(line) }
                }
            } header: {
                Text("Rotation history")
            } footer: {
                Text("Don't follow a crop with one from the same family for 2–3 seasons. That breaks pest and disease cycles, which matters most for nematodes (root-damaging soil worms) in Florida sand.")
            }
            CareHistorySection(events: bed.careEvents + bed.plantings.flatMap(\.careEvents), waterLogs: bed.waterLogs)
            Section("Notes") { TextEditor(text: $bed.notes).frame(minHeight: 60).accessibilityLabel("Notes") }
            Section { Button("Delete Bed…", role: .destructive, action: onDelete) }
        }
        .detailForm()
        .sheet(isPresented: $adding) { AddPlantingSheet(bed: bed, seeds: seeds) }
        .sheet(isPresented: $logging) { CareLogSheet(target: .bed(bed)) }
        #if DEBUG
        .task {
            // `-uiCareLog YES` opens the update window; `-uiSeedCare YES` logs a sample pest first (throwaway copy only).
            let d = UserDefaults.standard
            if d.bool(forKey: "uiSeedCare"), UISnapshots.requested, bed.careEvents.isEmpty {
                context.insert(CareEvent(kind: .pest, date: .now.addingTimeInterval(-86400), note: "Clusters under the lower leaves", pestID: "aphid", bed: bed))
                context.insert(CareEvent(kind: .fed, date: .now.addingTimeInterval(-9 * 86400), note: "Blood meal, 1 cup along the row", bed: bed))
                try? context.save()
            }
            if d.bool(forKey: "uiCareLog") { try? await Task.sleep(for: .milliseconds(400)); logging = true }
        }
        #endif
        .confirmDelete("Delete this \(pendingDelete?.crop?.name.lowercased() ?? "planting") record?",
                       message: "Its harvest history goes with it. To keep the history, mark it finished instead.",
                       isPresented: $confirmingDelete) {
            if let p = pendingDelete { context.delete(p); try? context.save() }
            pendingDelete = nil
        }
    }
}

struct PlantingRow: View {
    @Bindable var p: Planting
    @State private var harvestLbs: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.crop?.name ?? p.cropID).fontWeight(.semibold)
                if !p.variety.isEmpty { Text(p.variety).foregroundStyle(.secondary) }
                if !p.isActive { Badge(text: "Finished", color: .secondary) }
                Spacer()
                Text("\(p.yieldLbs.oneDecimal) lb · \(Finance.value(of: p).currency)").monospacedDigit().foregroundStyle(.green)
                    .help("Harvested so far, and what it would cost at the store")
            }
            Text(summary).font(.caption).foregroundStyle(.secondary)
            HStack {
                NumberField("Pounds", optional: $harvestLbs, in: 0...2000, prompt: "lb").frame(width: 64)
                    .labelsHidden().accessibilityLabel("Pounds harvested")
                    .onSubmit(logHarvest)
                Button("Log Harvest", action: logHarvest).disabled((harvestLbs ?? 0) <= 0)
                Spacer()
                if p.isActive {
                    Button("Mark Finished") { p.isActive = false; p.harvestEnded = .now }
                        .help("The crop is pulled or done producing")
                } else {
                    Button("Reopen") { p.isActive = true; p.harvestEnded = nil }
                        .help("Put this planting back in the ground")
                }
            }
            .controlSize(.small)
        }
        .padding(.vertical, 2)
    }

    private var summary: String {
        var parts = ["Planted \(p.datePlanted.formatted(date: .abbreviated, time: .omitted))"]
        if p.isActive {
            parts.append("day \(p.daysSincePlanting)")
            if let h = p.expectedHarvest { parts.append("first harvest about \(h.formatted(.dateTime.month().day()))") }
        } else if let e = p.harvestEnded {
            parts.append("finished \(e.formatted(date: .abbreviated, time: .omitted))")
        }
        parts.append("quantity \(p.quantity)")
        return parts.joined(separator: " · ")
    }

    private func logHarvest() {
        guard let lbs = harvestLbs, lbs > 0 else { return }
        p.yieldLbs += lbs
        p.modelContext?.insert(HarvestLog(lbs: lbs, planting: p))
        try? p.modelContext?.save()
        harvestLbs = nil
    }
}

struct AddPlantingSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let bed: GardenBed
    let seeds: [SeedPacket]
    @State private var cropID = AddPlantingSheet.defaultCropID
    @State private var variety = ""
    @State private var date = Date()
    @State private var qty = 1
    @State private var seedPacket: SeedPacket?
    @State private var seedsUsed: Double?

    /// Starts on something that can go in the ground this month.
    private static var defaultCropID: String {
        let m = Calendar.current.component(.month, from: .now)
        return (CropDatabase.sorted.first { $0.isPlantable(month: m) } ?? CropDatabase.sorted.first)?.id ?? ""
    }

    var body: some View {
        Form {
            Section {
                Picker("Crop", selection: $cropID) { ForEach(CropDatabase.sorted) { Text($0.name).tag($0.id) } }
                TextField("Variety", text: $variety, prompt: Text("Optional"))
                DatePicker("Date planted", selection: $date, in: ...Date.now, displayedComponents: .date)
                HStack {
                    NumberField("Plants or Row-Feet", count: $qty, in: 1...10_000)
                    Stepper("Plants or row-feet", value: $qty, in: 1...10_000).labelsHidden()
                }
            } header: {
                Text("New planting in \(bed.name)")
            } footer: {
                if let c = CropDatabase.crop(cropID) {
                    VStack(alignment: .leading, spacing: 6) {
                        if !c.isPlantable(month: Calendar.current.component(.month, from: date)) {
                            Label("Outside the Central Florida planting window (\(c.plantMonthsText))", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                        Text(c.tip)
                    }
                }
            }
            let matching = seeds.filter { $0.cropID == cropID }
            if !matching.isEmpty {
                Section("Seed vault") {
                    Picker("Take seed from", selection: $seedPacket) {
                        Text("Don't deduct").tag(SeedPacket?.none)
                        ForEach(matching) { s in Text("\(s.variety.isEmpty ? s.displayName : s.variety) (\(String(s.packedForYear)))").tag(Optional(s)) }
                    }
                    if let s = seedPacket {
                        NumberField("Amount Used (\(s.unit.label))", optional: $seedsUsed, in: 0...max(s.quantity, 0), prompt: "of \(s.quantity.formatted())")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: cropID) { seedPacket = nil; seedsUsed = nil }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    let p = Planting(cropID: cropID, variety: variety.isEmpty ? (seedPacket?.variety ?? "") : variety, datePlanted: date, quantity: qty, bed: bed)
                    context.insert(p)
                    if let s = seedPacket, let used = seedsUsed, used > 0 { s.quantity = max(0, s.quantity - used) }
                    try? context.save()
                    dismiss()
                }
                .disabled(CropDatabase.crop(cropID) == nil)
            }
        }
    }
}
