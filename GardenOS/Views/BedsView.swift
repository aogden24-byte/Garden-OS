import SwiftUI
import SwiftData

struct BedsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var app
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var soils: [SoilProfile]
    @Query private var obstructions: [Obstruction]
    @Query(sort: \YardPlant.name) private var plants: [YardPlant]
    @Query(sort: \SeedTray.dateSown, order: .reverse) private var trays: [SeedTray]
    @State private var pendingTrayDelete: SeedTray?
    @State private var confirmingTrayDelete = false
    @State private var selectedID: PersistentIdentifier?
    @State private var pendingDelete: GardenBed?
    @State private var confirmingDelete = false
    @State private var pendingPlantDelete: YardPlant?
    @State private var confirmingPlantDelete = false

    private var selected: GardenBed? { beds.first { $0.persistentModelID == selectedID } }
    private var selectedPlant: YardPlant? { plants.first { $0.persistentModelID == selectedID } }
    private var selectedTray: SeedTray? { trays.first { $0.persistentModelID == selectedID } }

    private var pottedPlants: [YardPlant] { plants.filter(\.inPot) }
    private var groundPlants: [YardPlant] { plants.filter { !$0.inPot } }
    private var pottedTrays: [SeedTray] { trays.filter { $0.isPotted && $0.isGrowing } }
    private var startedTrays: [SeedTray] { trays.filter { !$0.isPotted } }

    private func plantLine(_ p: YardPlant) -> String {
        let size = "\(p.heightFt.formatted(.number.precision(.fractionLength(0...1)))) ft tall"
        let what = p.inPot ? "\(p.kind.shortLabel) in a pot" : p.kind.shortLabel
        return p.isActive ? "\(what) · \(size)" : "\(what) · removed"
    }

    var body: some View {
        SplitPage {
            List(selection: $selectedID) {
                Section("Beds") {
                    ForEach(beds) { bed in
                        ListRow(bed.name, subtitle: bed.sizeLine)
                            .tag(bed.persistentModelID)
                            .contextMenu { Button("Delete…", role: .destructive) { askDelete(bed) } }
                    }
                    if beds.isEmpty && !plants.isEmpty {
                        Text("No beds yet. Add one with the + button.").font(.callout).foregroundStyle(.secondary)
                    }
                }
                if !startedTrays.isEmpty {
                    Section("Seedlings and cuttings started inside") {
                        ForEach(startedTrays) { t in
                            ListRow(t.displayName, subtitle: t.isGrowing ? t.statusLine : (t.statusRaw == "plantedOut" ? "Planted out" : "Didn't make it")) {
                                if let c = t.crop { TraitTags(traits: .of(c), compact: true) }
                            }
                                .tag(t.persistentModelID)
                                .contextMenu { Button("Delete…", role: .destructive) { pendingTrayDelete = t; confirmingTrayDelete = true } }
                        }
                    }
                }
                if !pottedPlants.isEmpty || !pottedTrays.isEmpty {
                    Section("Potted plants") {
                        ForEach(pottedPlants) { p in
                            ListRow(p.displayName, subtitle: plantLine(p)) { TraitTags(traits: .of(p), compact: true) }
                                .tag(p.persistentModelID)
                                .contextMenu {
                                    Button("Now Planted in the Ground") { p.inPot = false; try? context.save() }
                                    Button("Delete…", role: .destructive) { askDelete(p) }
                                }
                        }
                        ForEach(pottedTrays) { t in
                            ListRow(t.displayName, subtitle: t.isGrowing ? t.statusLine : (t.statusRaw == "plantedOut" ? "Planted out" : "Didn't make it")) {
                                if let c = t.crop { TraitTags(traits: .of(c), compact: true) }
                            }
                                .tag(t.persistentModelID)
                                .contextMenu { Button("Delete…", role: .destructive) { pendingTrayDelete = t; confirmingTrayDelete = true } }
                        }
                    }
                }
                if !groundPlants.isEmpty {
                    Section("Trees, shrubs and hedges") {
                        ForEach(groundPlants) { p in
                            ListRow(p.displayName, subtitle: plantLine(p)) { TraitTags(traits: .of(p), compact: true) }
                                .tag(p.persistentModelID)
                                .contextMenu {
                                    Button("It Grows in a Pot") { p.inPot = true; try? context.save() }
                                    Button("Delete…", role: .destructive) { askDelete(p) }
                                }
                        }
                    }
                }
            }
            .onDeleteCommand { if let bed = selected { askDelete(bed) } else if let p = selectedPlant { askDelete(p) } }
            .overlay {
                if beds.isEmpty && plants.isEmpty {
                    EmptyHint(title: "No beds yet", symbol: "square.dashed", message: "Add a bed with the + button, or place one on the Sun Map so its sun hours are worked out for you. Trees and shrubs you mark in the 3D Yard show up here too.")
                }
            }
        } detail: {
            if let bed = selected {
                BedDetail(bed: bed, soils: soils, casters: ShadeCaster.all(obstructions, plants, frame: Home.frame)) { askDelete(bed) }
                    .id(bed.persistentModelID)
            } else if let t = selectedTray {
                SeedTrayDetail(tray: t) { pendingTrayDelete = t; confirmingTrayDelete = true }
                    .id(t.persistentModelID)
            } else if let p = selectedPlant {
                PlantInspector(plant: p, frame: Home.frame, casters: ShadeCaster.all(obstructions, plants, frame: Home.frame),
                               onDone: { selectedID = nil }, onDelete: { askDelete(p) },
                               showInYard: p.isActive ? { app.open(.plantInYard(p.persistentModelID)) } : nil)
                    .frame(maxWidth: 820).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(p.persistentModelID)
            } else {
                EmptyHint(title: beds.isEmpty && plants.isEmpty ? "Beds and plantings" : plants.isEmpty ? "Select a bed" : "Select a bed or a plant", symbol: "square.grid.2x2",
                          message: "Each bed keeps its plantings, harvests and crop-rotation history.")
            }
        }
        #if DEBUG
        .task {
            // `-uiBed 0` selects the first bed for screen captures.
            let d = UserDefaults.standard
            if d.object(forKey: "uiBed") != nil, beds.indices.contains(d.integer(forKey: "uiBed")) { selectedID = beds[d.integer(forKey: "uiBed")].persistentModelID }
            // `-uiSeedTray YES` adds sample seedlings and selects them (throwaway copy only).
            if d.bool(forKey: "uiSeedTray"), UISnapshots.requested {
                let t = trays.first ?? SeedTray(cropID: "tomato", variety: "Brandywine Pink", dateSown: .now.addingTimeInterval(-30 * 86400), count: 12, place: .shed)
                if trays.isEmpty { context.insert(t); try? context.save() }
                selectedID = t.persistentModelID
            }
            // `-uiTower YES` adds a sample planter tower and selects it (throwaway copy only).
            if d.bool(forKey: "uiTower"), UISnapshots.requested {
                let c = Home.frame.toCoord(SIMD2(14, -9))
                let t = beds.first(where: \.isTower) ?? GardenBed.sampleTower(in: context, at: (c.latitude, c.longitude))
                selectedID = t.persistentModelID
            }
            // `-uiPots YES` marks some sample plants as potted (throwaway copy only).
            if d.bool(forKey: "uiPots"), UISnapshots.requested {
                for p in plants where ["olive", "ponytail", "autographtree"].contains(p.catalogID) { p.inPot = true }
                try? context.save()
                selectedID = plants.first(where: \.inPot)?.persistentModelID
            }
            // `-uiBedPlant 0` selects the first tree or shrub instead.
            if d.object(forKey: "uiBedPlant") != nil, plants.indices.contains(d.integer(forKey: "uiBedPlant")) { selectedID = plants[d.integer(forKey: "uiBedPlant")].persistentModelID }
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
        .confirmDelete("Delete \(pendingTrayDelete?.displayName ?? "these seedlings")?", message: "This removes the record of these seedlings. This can't be undone.",
                       isPresented: $confirmingTrayDelete) {
            guard let t = pendingTrayDelete else { return }
            if selectedID == t.persistentModelID { selectedID = nil }
            context.delete(t)
            try? context.save()
            pendingTrayDelete = nil
        }
        .confirmDelete("Delete \(pendingPlantDelete?.displayName ?? "this plant")?",
                       message: "It disappears from the yard and stops casting shade, and its history of updates goes with it. This can't be undone.",
                       isPresented: $confirmingPlantDelete) {
            guard let p = pendingPlantDelete else { return }
            if selectedID == p.persistentModelID { selectedID = nil }
            context.delete(p)
            try? context.save()
            pendingPlantDelete = nil
        }
    }

    /// Opens the bed or plant a search result asked for.
    private func showTarget() {
        switch app.target {
        case .bed(let id)?, .plant(let id)?:
            app.target = nil
            selectedID = id
        default: break
        }
    }

    private func askDelete(_ plant: YardPlant) {
        pendingPlantDelete = plant
        confirmingPlantDelete = true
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
    @State private var plantingSlot: Int?
    @State private var autoPlanning = false
    @State private var loggingPlanting: Planting?
    @Environment(WeatherService.self) private var weather
    @State private var pendingDelete: Planting?
    @State private var confirmingDelete = false

    private var plantings: [Planting] { bed.plantings.sorted { $0.datePlanted > $1.datePlanted } }

    var body: some View {
        Form {
            Section {
                HStack {
                    Button { logging = true } label: { Label("Log an Update…", systemImage: "square.and.pencil") }
                        .help("Note how things are growing, a pest you spotted, a feeding or a pruning")
                    Button { autoPlanning = true } label: { Label(bed.isTower ? "Auto Create Tower…" : "Auto Create Bed…", systemImage: "wand.and.stars") }
                        .help(bed.isTower ? "Let Garden OS pick the best plant for each empty pocket. You can change any of them before they are planted"
                                          : "Let Garden OS pick the best crops for this bed's free space. You can change any of them before they are planted")
                }
            }
            if bed.isTower {
                Section {
                    TowerSlotsGrid(bed: bed, plant: { plantingSlot = $0 }, log: { loggingPlanting = $0 })
                } header: {
                    Text("Pockets")
                }
                Section {
                    TowerSunCard(bed: bed, casters: casters)
                } header: {
                    Text("Sunlight where it stands")
                }
                Section {
                    TowerWaterCard(bed: bed, weather: weather.days, titled: false)
                } header: {
                    Text("Watering schedule")
                }
            }
            Section(bed.isTower ? "Planter tower" : "Bed") {
                TextField("Name", text: $bed.name)
                if bed.isTower {
                    Stepper("Tiers: \(bed.tiers)", value: Binding(get: { bed.tiers }, set: { bed.towerTiers = $0; bed.seatUnplaced() }), in: 1...12)
                    Stepper("Pockets on each tier: \(bed.pockets)", value: Binding(get: { bed.pockets }, set: { bed.towerPockets = $0; bed.seatUnplaced() }), in: 1...8)
                    NumberField("Width across (ft)", value: Binding(get: { bed.widthFt }, set: { bed.widthFt = $0; bed.lengthFt = $0 }), in: 0.5...20, decimals: 1)
                } else {
                    NumberField("Width (ft)", value: $bed.widthFt, in: 0.5...200, decimals: 1)
                    NumberField("Length (ft)", value: $bed.lengthFt, in: 0.5...200, decimals: 1)
                    Toggle("Raised bed", isOn: $bed.isRaised)
                }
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
                Button { if bed.isTower { plantingSlot = bed.freeSlots.first } else { adding = true } } label: { Label("Add Planting…", systemImage: "plus") }
                    .help(bed.isTower ? "Plant the next empty pocket" : "Record something you planted in this bed")
                    .disabled(bed.isTower && bed.freeSlots.isEmpty)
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
            Section { Button(bed.isTower ? "Delete Planter Tower…" : "Delete Bed…", role: .destructive, action: onDelete) }
        }
        .detailForm()
        .sheet(isPresented: $adding) { AddPlantingSheet(bed: bed, seeds: seeds) }
        .sheet(isPresented: $autoPlanning) { AutoPlanSheet(bed: bed, seeds: seeds, casters: casters) }
        .sheet(isPresented: Binding(get: { plantingSlot != nil }, set: { if !$0 { plantingSlot = nil } })) {
            AddPlantingSheet(bed: bed, seeds: seeds, slot: plantingSlot)
        }
        .sheet(isPresented: Binding(get: { loggingPlanting != nil }, set: { if !$0 { loggingPlanting = nil } })) {
            CareLogSheet(target: .bed(bed))
        }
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
            // `-uiAutoPlan YES` opens the Auto Create window.
            if d.bool(forKey: "uiAutoPlan") { try? await Task.sleep(for: .milliseconds(400)); autoPlanning = true }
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
    @Environment(AppState.self) private var app
    @Bindable var p: Planting
    @State private var harvestLbs: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.crop?.name ?? p.cropID).fontWeight(.semibold)
                if !p.variety.isEmpty { Text(p.variety).foregroundStyle(.secondary) }
                if !p.isActive { Badge(text: "Finished", color: .secondary) }
                if let c = p.crop { TraitTags(traits: .of(c), compact: true) }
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
                    Button("Transplant…") { app.startTransplant(p.persistentModelID) }
                        .help("Move it to another bed. Garden OS says whether it is worth it and where it would do best")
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
    /// The tower pocket being planted, when the bed is a planter tower.
    var slot: Int? = nil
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
                if !bed.isTower {
                    HStack {
                        NumberField("Plants or Row-Feet", count: $qty, in: 1...10_000)
                        Stepper("Plants or row-feet", value: $qty, in: 1...10_000).labelsHidden()
                    }
                }
            } header: {
                Text(slot.map { "New planting in \(bed.name): \(bed.slotName($0).lowercased())" } ?? "New planting in \(bed.name)")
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
                    let p = Planting(cropID: cropID, variety: variety.isEmpty ? (seedPacket?.variety ?? "") : variety, datePlanted: date, quantity: bed.isTower ? 1 : qty, bed: bed)
                    context.insert(p)
                    if bed.isTower { p.slot = slot ?? bed.freeSlots.first }
                    if let s = seedPacket, let used = seedsUsed, used > 0 { s.quantity = max(0, s.quantity - used) }
                    try? context.save()
                    dismiss()
                }
                .disabled(CropDatabase.crop(cropID) == nil)
            }
        }
    }
}
