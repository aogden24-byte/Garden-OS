import SwiftUI
import SwiftData

struct SeedVaultView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SeedPacket.packedForYear) private var seeds: [SeedPacket]
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var obstructions: [Obstruction]
    @State private var selection: SeedPacket.ID?
    @State private var editing: SeedPacket?
    @State private var search = ""

    private var filtered: [SeedPacket] {
        search.isEmpty ? seeds : seeds.filter { $0.displayName.localizedCaseInsensitiveContains(search) || $0.variety.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        HSplitView {
            Table(filtered, selection: $selection) {
                TableColumn("Crop") { s in Text(s.displayName) }
                TableColumn("Variety") { s in Text(s.variety) }
                TableColumn("Qty") { s in Text("\(s.quantity.formatted()) \(s.unit.label)") }.width(110)
                TableColumn("Year") { s in Text(String(s.packedForYear)) }.width(50)
                TableColumn("Age") { s in Text("\(s.ageYears) yr") }.width(45)
                TableColumn("Viability") { s in
                    HStack {
                        Badge(text: s.viability.rawValue, color: s.viability.swiftColor)
                        Text("~\(Int(s.estimatedGermination * 100))%").font(.caption).foregroundStyle(.secondary)
                    }
                }.width(150)
                TableColumn("Next window") { s in
                    if let c = s.crop, let m = RecommendationEngine.nextPlantingMonth(c) {
                        let now = Calendar.current.component(.month, from: .now) == m
                        Text(now ? "Now" : Calendar.current.monthSymbols[m - 1]).foregroundStyle(now ? .green : .primary)
                    } else { Text("—") }
                }.width(90)
                TableColumn("Stored") { s in Text(s.storageLocation) }
            }
            .contextMenu(forSelectionType: SeedPacket.ID.self) { ids in
                Button("Edit") { editing = seeds.first { $0.id == ids.first } }
                Button("Delete", role: .destructive) { seeds.filter { ids.contains($0.id) }.forEach(context.delete) }
            } primaryAction: { ids in editing = seeds.first { $0.id == ids.first } }
            .frame(minWidth: 600)
            .overlay { if seeds.isEmpty { EmptyHint(title: "Seed vault is empty", symbol: "archivebox", message: "Add each packet or jar of seed you have in storage.") } }

            Group {
                if let id = selection, let s = seeds.first(where: { $0.id == id }) {
                    SeedDetail(seed: s, beds: beds, casters: obstructions.map { ShadeCaster($0, frame: Home.frame) }) { editing = s }
                } else { summary }
            }
            .frame(minWidth: 320, idealWidth: 360, maxWidth: 440, maxHeight: .infinity)
        }
        .searchable(text: $search, prompt: "Search seeds")
        .navigationTitle("Seed Vault")
        .toolbar {
            Button { editing = SeedPacket(cropID: CropDatabase.sorted.first!.id) } label: { Label("Add seed", systemImage: "plus") }
        }
        .sheet(item: $editing) { s in SeedEditor(seed: s) }
    }

    private var summary: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Card("Vault summary", symbol: "archivebox.fill") {
                    LabeledContent("Lots", value: "\(seeds.count)")
                    LabeledContent("Crops", value: "\(Set(seeds.map(\.cropID)).count)")
                    ForEach([Viability.good, .declining, .test, .poor], id: \.self) { v in
                        LabeledContent(v.rawValue, value: "\(seeds.filter { $0.viability == v }.count)")
                    }
                }
                let now = Calendar.current.component(.month, from: .now)
                let plantNow = seeds.filter { $0.crop?.isPlantable(month: now) == true && $0.quantity > 0 }
                Card("Sow from the vault this month", symbol: "leaf") {
                    if plantNow.isEmpty { Text("Nothing in your vault is in season right now.").foregroundStyle(.secondary) }
                    ForEach(plantNow) { s in
                        HStack { Text(s.displayName); Text(s.variety).foregroundStyle(.secondary); Spacer(); Badge(text: s.viability.rawValue, color: s.viability.swiftColor) }
                    }
                }
                Card("Storage tips", symbol: "snowflake") {
                    Bullets(items: [
                        "Cool, dark, and dry. Seed lasts longest when temperature (°F) plus humidity (%) adds up to less than 100.",
                        "In Florida, store seed in airtight jars with a silica gel packet, inside the house or the fridge, never in a garage or shed.",
                        "Let jars from the fridge reach room temperature before opening so condensation doesn't form.",
                        "Test old seed: roll 10 seeds in a damp paper towel inside a bag and count sprouts after the crop's germination time. Log the % here.",
                        "Onion, leek, parsnip, and corn seed is short-lived (1–2 years), so buy it fresh.",
                    ])
                }
            }
            .padding()
        }
    }
}

struct SeedDetail: View {
    let seed: SeedPacket
    let beds: [GardenBed]
    let casters: [ShadeCaster]
    let onEdit: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(seed.displayName).font(.title2.bold())
                    Spacer()
                    Button("Edit", action: onEdit)
                }
                if !seed.variety.isEmpty { Text(seed.variety).font(.title3).foregroundStyle(.secondary) }
                Card("Viability", symbol: "leaf.arrow.triangle.circlepath") {
                    HStack {
                        Badge(text: seed.viability.rawValue, color: seed.viability.swiftColor)
                        Text("Est. germination ~\(Int(seed.estimatedGermination * 100))%\(seed.germTestPercent != nil ? " (your test)" : "")")
                    }
                    if let c = seed.crop { Text("\(c.name) seed typically keeps \(c.seedLongevity) yr. This lot is \(seed.ageYears) yr old.").font(.callout) }
                    Text(seed.sowingAdvice).font(.callout.bold())
                }
                if let c = seed.crop {
                    Card("When to plant", symbol: "calendar") {
                        LabeledContent("Central FL (UF/IFAS)", value: c.plantMonthsText)
                        if let w = AlmanacData.springWindows[c.id] {
                            if let x = w.startIndoors { LabeledContent("Almanac start indoors", value: x.text) }
                            if let x = w.transplant { LabeledContent("Almanac transplant", value: x.text) }
                            if let x = w.directSow { LabeledContent("Almanac direct sow", value: x.text) }
                        }
                        let moon = MoonCalculator.favorableRanges(.forGroup(c.moonGroup), days: 45).prefix(3)
                        LabeledContent("Next moon dates", value: moon.map(MoonCalculator.format).joined(separator: ", "))
                        LabeledContent("Method", value: c.method.rawValue)
                        LabeledContent("Days to harvest", value: "\(c.daysToMaturity.lowerBound)–\(c.daysToMaturity.upperBound)")
                    }
                    Card("Where to plant", symbol: "map") {
                        let month = RecommendationEngine.nextPlantingMonth(c) ?? Calendar.current.component(.month, from: .now)
                        let fits = RecommendationEngine.rankBeds(for: c, beds: beds, frame: Home.frame, casters: casters, month: month)
                        if fits.isEmpty { Text("Needs \(Int(c.minSunHours))+ h sun (ideal \(Int(c.idealSunHours)) h). Add beds on the Sun Map to get a pick.").font(.callout) }
                        ForEach(fits.prefix(3)) { f in
                            VStack(alignment: .leading) {
                                Text(f.bedName).bold()
                                Text(f.reasons.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Text(c.tip).font(.callout).foregroundStyle(.secondary)
                }
                if !seed.notes.isEmpty { Card("Notes", symbol: "note.text") { Text(seed.notes) } }
            }
            .padding()
        }
    }
}

struct SeedEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var seed: SeedPacket
    @State private var hasTest = false
    @State private var testPct = 80.0

    var body: some View {
        Form {
            Picker("Crop", selection: $seed.cropID) {
                ForEach(CropDatabase.sorted) { Text($0.name).tag($0.id) }
                Text("Other (custom)").tag("custom")
            }
            if seed.cropID == "custom" { TextField("Name", text: $seed.customName) }
            TextField("Variety", text: $seed.variety)
            HStack {
                TextField("Approx. quantity", value: $seed.quantity, format: .number)
                Picker("", selection: Binding(get: { seed.unit }, set: { seed.unit = $0 })) {
                    ForEach(SeedUnit.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().frame(width: 160)
            }
            Stepper("Packed for / harvested: \(String(seed.packedForYear))", value: $seed.packedForYear, in: 1990...2100)
            TextField("Source (company, swap, saved)", text: $seed.source)
            TextField("Storage location", text: $seed.storageLocation)
            Toggle("Open-pollinated / heirloom (seed-saveable)", isOn: $seed.isOpenPollinated)
            Toggle("Saved from my own garden", isOn: $seed.savedMyself)
            Toggle("I ran a germination test", isOn: $hasTest)
            if hasTest { Slider(value: $testPct, in: 0...100, step: 5) { Text("Germination \(Int(testPct))%") } }
            TextField("Notes", text: $seed.notes, axis: .vertical).lineLimit(3...6)
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .onAppear {
            if let g = seed.germTestPercent { hasTest = true; testPct = g }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    if seed.modelContext == nil { dismiss(); return }
                    context.rollback(); dismiss()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    seed.germTestPercent = hasTest ? testPct : nil
                    if seed.modelContext == nil { context.insert(seed) }
                    try? context.save()
                    dismiss()
                }
            }
        }
    }
}
