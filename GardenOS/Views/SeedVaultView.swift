import SwiftUI
import SwiftData

struct SeedVaultView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var app
    @Query(sort: \SeedPacket.packedForYear) private var seeds: [SeedPacket]
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var obstructions: [Obstruction]
    @Query private var plants: [YardPlant]
    @Query private var trays: [SeedTray]
    @State private var selection: SeedPacket.ID?
    @State private var editing: SeedPacket?
    @State private var search = ""
    @State private var pendingDelete: Set<SeedPacket.ID> = []
    @State private var confirmingDelete = false
    @State private var sortOrder = [KeyPathComparator(\SeedPacket.displayName)]

    private var filtered: [SeedPacket] {
        (search.isEmpty ? seeds : seeds.filter { $0.displayName.localizedCaseInsensitiveContains(search) || $0.variety.localizedCaseInsensitiveContains(search) })
            .sorted(using: sortOrder)
    }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                FilterField(prompt: "Filter seeds", text: $search)
                ScrollViewReader { proxy in
                    Table(filtered, selection: $selection, sortOrder: $sortOrder) {
                        TableColumn("Crop", value: \.displayName) { s in
                            HStack(spacing: 6) {
                                Text(s.displayName).lineLimit(1)
                                Spacer(minLength: 2)
                                if let c = s.crop { TraitTags(traits: .of(c), compact: true) }
                            }
                        }.width(min: 200, ideal: 250)
                        TableColumn("Variety", value: \.variety)
                        TableColumn("Amount", value: \.quantity) { s in Text(s.unit.amount(s.quantity)) }.width(110)
                        TableColumn("Year", value: \.packedForYear) { s in Text(String(s.packedForYear)).monospacedDigit() }.width(50)
                        TableColumn("Age") { s in Text(s.ageYears == 1 ? "1 year" : "\(s.ageYears) years").monospacedDigit() }.width(60)
                        TableColumn("Will It Sprout?", value: \.estimatedGermination) { s in
                            HStack {
                                Badge(text: s.viability.rawValue, color: s.viability.swiftColor)
                                Text("about \(Int(s.estimatedGermination * 100))%").font(.caption).foregroundStyle(.secondary)
                            }
                        }.width(170)
                        TableColumn("Plant Next") { s in
                            if let c = s.crop, let m = RecommendationEngine.nextPlantingMonth(c) {
                                let now = Calendar.current.component(.month, from: .now) == m
                                Text(now ? "Now" : Calendar.current.monthSymbols[m - 1]).fontWeight(now ? .semibold : .regular).foregroundStyle(now ? .green : .primary)
                            } else { Text("—").foregroundStyle(.secondary) }
                        }.width(90)
                        TableColumn("Stored", value: \.storageLocation)
                    }
                    .contextMenu(forSelectionType: SeedPacket.ID.self) { ids in
                        if ids.count == 1 { Button("Edit…") { editing = seeds.first { $0.id == ids.first } } }
                        if !ids.isEmpty { Button("Delete…", role: .destructive) { askDelete(ids) } }
                    } primaryAction: { ids in editing = seeds.first { $0.id == ids.first } }
                    .onDeleteCommand { if let id = selection { askDelete([id]) } }
                    .onAppear { show(proxy) }
                    .onChange(of: app.target) { show(proxy) }
                }
            }
            .frame(minWidth: 560)
            .overlay {
                if seeds.isEmpty {
                    EmptyHint(title: "Your Seed Vault is empty", symbol: "archivebox", message: "Use Add Seed in the toolbar for each packet or jar you have in storage. Garden OS then tells you what is still good and when to sow it.")
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }

            Group {
                if let id = selection, let s = seeds.first(where: { $0.id == id }) {
                    SeedDetail(seed: s, beds: beds, casters: ShadeCaster.all(obstructions, plants, frame: Home.frame)) { editing = s }
                        .id(id)
                } else { summary }
            }
            .frame(minWidth: 320, idealWidth: 360, maxWidth: 440, maxHeight: .infinity)
        }
        .toolbar {
            Button { selection = nil } label: { Label("What to Start Now", systemImage: "calendar.badge.clock") }
                .help("Show which of your seeds to start inside or sow outside now")
                .disabled(selection == nil)
            Button { editing = SeedPacket(cropID: CropDatabase.sorted.first?.id ?? "custom") } label: { Label("Add Seed", systemImage: "plus") }
                .help("Add a packet or jar of seed")
        }
        .sheet(item: $editing) { s in SeedEditor(seed: s) }
        .confirmDelete(pendingDelete.count == 1 ? "Delete this seed lot?" : "Delete \(pendingDelete.count) seed lots?",
                       message: "This can't be undone.", isPresented: $confirmingDelete) {
            if let id = selection, pendingDelete.contains(id) { selection = nil }
            seeds.filter { pendingDelete.contains($0.id) }.forEach(context.delete)
            try? context.save()
            pendingDelete = []
        }
    }

    /// Opens the seed a search result asked for.
    private func show(_ proxy: ScrollViewProxy) {
        guard case .seed(let id)? = app.target else { return }
        app.target = nil
        search = ""
        selection = id
        // Up or down only: centering sideways as well slides the first column out of view.
        Task { proxy.scrollTo(id, anchor: UnitPoint(x: 0, y: 0.5)) }
    }

    @ViewBuilder private func startGroup(_ title: String, symbol: String, items: [SeedStartAdvisor.Item], empty: String) -> some View {
        Label(title, systemImage: symbol).font(.subheadline.weight(.semibold))
        if items.isEmpty { Text(empty).foregroundStyle(.secondary) }
        ForEach(items) { item in
            Button { selection = item.lots.first?.id } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(item.crop.name)
                        Text(item.lots.map(\.variety).filter { !$0.isEmpty }.joined(separator: ", ")).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        TraitTags(traits: .of(item.crop), compact: true)
                        if let s = item.lots.first { Badge(text: s.viability.rawValue, color: s.viability.swiftColor) }
                    }
                    Text(item.why).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let t = trays.first(where: { $0.isGrowing && $0.cropID == item.crop.id }) {
                        Label("Already started \(t.place.short) on \(t.dateSown.formatted(.dateTime.month().day()))", systemImage: "checkmark.circle.fill")
                            .font(.caption).foregroundStyle(.green)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func askDelete(_ ids: Set<SeedPacket.ID>) {
        pendingDelete = ids
        confirmingDelete = true
    }

    private var summary: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Card("In the vault", symbol: "archivebox.fill", tint: .brown) {
                    LabeledContent("Packets and jars", value: "\(seeds.count)")
                    LabeledContent("Different crops", value: "\(Set(seeds.map(\.cropID)).count)")
                    ForEach([Viability.good, .declining, .test, .poor], id: \.self) { v in
                        LabeledContent(v.rawValue, value: "\(seeds.filter { $0.viability == v }.count)")
                    }
                }
                let plan = SeedStartAdvisor.plan(seeds: seeds)
                Card("What to start now", symbol: "calendar.badge.clock", tint: .green) {
                    Text("From the seed you have, for \(Date.now.formatted(.dateTime.month(.wide).day())) in Central Florida. Click a crop to open its packet.")
                        .font(.caption).foregroundStyle(.secondary)
                    startGroup("Start inside now", symbol: "house.fill", items: plan.inside, empty: "Nothing to start in trays right now.")
                    Divider()
                    startGroup("Sow outside now", symbol: "sun.max.fill", items: plan.outside, empty: "Nothing to sow in the beds right now.")
                }
                if !plan.soon.isEmpty || !plan.later.isEmpty || !plan.unknown.isEmpty {
                    Card("Coming up", symbol: "calendar", tint: .blue) {
                        if !plan.soon.isEmpty { startGroup("In the next 8 weeks", symbol: "hourglass", items: plan.soon, empty: "") }
                        if !plan.soon.isEmpty && !plan.later.isEmpty { Divider() }
                        if !plan.later.isEmpty { startGroup("Later this year", symbol: "moon.zzz.fill", items: plan.later, empty: "") }
                        if !plan.unknown.isEmpty {
                            Text("No timing for: \(plan.unknown.map(\.displayName).joined(separator: ", ")). Garden OS only knows the crops in its own list.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Card("Storage tips", symbol: "snowflake", tint: .cyan) {
                    Bullets(items: [
                        "Keep seed cool, dark and dry. It lasts longest when the temperature in °F plus the humidity in % adds up to less than 100.",
                        "In Florida, store seed in airtight jars with a silica gel packet, inside the house or the fridge, never in a garage or shed.",
                        "Let jars from the fridge reach room temperature before opening so condensation doesn't form.",
                        "Test old seed: roll 10 seeds in a damp paper towel inside a bag, and count how many sprout after a week or two. Record the result on the packet's page here.",
                        "Onion, leek, parsnip, and corn seed is short-lived (1–2 years), so buy it fresh.",
                    ])
                }
            }
            .padding(Theme.gap)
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
                    Button("Edit…", action: onEdit)
                }
                if !seed.variety.isEmpty { Text(seed.variety).font(.title3).foregroundStyle(.secondary) }
                if let c = seed.crop { TraitTags(traits: .of(c)) }
                Card("Will it sprout?", symbol: "leaf.arrow.triangle.circlepath", tint: seed.viability.swiftColor) {
                    HStack {
                        Badge(text: seed.viability.rawValue, color: seed.viability.swiftColor)
                        Text("About \(Int(seed.estimatedGermination * 100))% should sprout\(seed.germTestPercent != nil ? " (from your test)" : " (estimated from its age)")")
                    }
                    if let c = seed.crop { Text("\(c.name) seed usually keeps for \(c.seedLongevity) year\(c.seedLongevity == 1 ? "" : "s"). This seed is \(seed.ageYears) year\(seed.ageYears == 1 ? "" : "s") old.").font(.callout) }
                    Text(seed.sowingAdvice).font(.callout.bold())
                }
                if let c = seed.crop {
                    Card("When to plant", symbol: "calendar") {
                        LabeledContent("Plant in Central Florida", value: c.plantMonthsText)
                        if let w = AlmanacData.springWindows[c.id] {
                            if let x = w.startIndoors { LabeledContent("Almanac: start indoors", value: x.text) }
                            if let x = w.transplant { LabeledContent("Almanac: move outdoors", value: x.text) }
                            if let x = w.directSow { LabeledContent("Almanac: sow outdoors", value: x.text) }
                        }
                        let moon = MoonCalculator.favorableRanges(.forGroup(c.moonGroup), days: 45).prefix(3)
                        LabeledContent("Next good Moon dates", value: moon.map(MoonCalculator.format).joined(separator: ", "))
                        LabeledContent("How to start it", value: c.method.rawValue)
                        LabeledContent("Days to harvest", value: "\(c.daysToMaturity.lowerBound)–\(c.daysToMaturity.upperBound)")
                    }
                    if !PlantTraits.of(c).tags.isEmpty {
                        Card("Uses and neighbors", symbol: "person.2.fill", tint: .blue) { TraitLines(traits: .of(c)) }
                    }
                    Card("Where to plant", symbol: "map") {
                        let month = RecommendationEngine.nextPlantingMonth(c) ?? Calendar.current.component(.month, from: .now)
                        let fits = RecommendationEngine.rankBeds(for: c, beds: beds, frame: Home.frame, casters: casters, month: month)
                        if fits.isEmpty { Text("Needs at least \(Int(c.minSunHours)) hours of direct sun, and does best with \(Int(c.idealSunHours)). Add your beds under Yard → Beds and Garden OS will name the best one.").font(.callout) }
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
            .padding(Theme.gap)
        }
    }
}

struct SeedEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var seed: SeedPacket
    @State private var hasTest = false
    @State private var testPct = 80.0
    @State private var original: Original?

    /// What the lot looked like when the sheet opened, so Cancel can put it back.
    private struct Original {
        let cropID, customName, variety, unitRaw, source, storageLocation, notes: String
        let quantity: Double
        let packedForYear: Int
        let germTestPercent: Double?
        let isOpenPollinated, savedMyself: Bool

        init(_ s: SeedPacket) {
            cropID = s.cropID; customName = s.customName; variety = s.variety; unitRaw = s.unitRaw; source = s.source
            storageLocation = s.storageLocation; notes = s.notes; quantity = s.quantity; packedForYear = s.packedForYear
            germTestPercent = s.germTestPercent; isOpenPollinated = s.isOpenPollinated; savedMyself = s.savedMyself
        }

        func restore(_ s: SeedPacket) {
            s.cropID = cropID; s.customName = customName; s.variety = variety; s.unitRaw = unitRaw; s.source = source
            s.storageLocation = storageLocation; s.notes = notes; s.quantity = quantity; s.packedForYear = packedForYear
            s.germTestPercent = germTestPercent; s.isOpenPollinated = isOpenPollinated; s.savedMyself = savedMyself
        }
    }

    private var isNew: Bool { seed.modelContext == nil }

    var body: some View {
        Form {
            Picker("Crop", selection: $seed.cropID) {
                ForEach(CropDatabase.sorted) { Text($0.name).tag($0.id) }
                Text("Something Else").tag("custom")
            }
            if seed.cropID == "custom" { TextField("Name", text: $seed.customName) }
            TextField("Variety", text: $seed.variety)
            HStack {
                NumberField("Amount (roughly)", value: $seed.quantity, in: 0...1_000_000)
                Picker("Unit", selection: Binding(get: { seed.unit }, set: { seed.unit = $0 })) {
                    ForEach(SeedUnit.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().frame(width: 160)
            }
            Stepper("Year packed or harvested: \(String(seed.packedForYear))", value: $seed.packedForYear,
                    in: 1990...Calendar.current.component(.year, from: .now) + 1)
            TextField("Where It Came From", text: $seed.source, prompt: Text("Seed company, swap, saved"))
            TextField("Where It's Stored", text: $seed.storageLocation, prompt: Text("Fridge, pantry jar"))
            Toggle("Heirloom or Open-Pollinated", isOn: $seed.isOpenPollinated)
                .help("Seed saved from these plants grows the same variety again. Hybrid seed doesn't.")
            Toggle("Saved from My Own Garden", isOn: $seed.savedMyself)
            Toggle("I Tested How Many Sprout", isOn: $hasTest)
            if hasTest { Slider(value: $testPct, in: 0...100, step: 5) { Text("\(Int(testPct))% sprouted") } }
            TextField("Notes", text: $seed.notes, axis: .vertical).lineLimit(3...6)
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            original = Original(seed)
            if let g = seed.germTestPercent { hasTest = true; testPct = g }
        }
        .interactiveDismissDisabled()
        .toolbar {
            ToolbarItem(placement: .principal) { Text(isNew ? "Add Seed" : "Edit Seed").font(.headline) }
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    if !isNew { original?.restore(seed) }
                    dismiss()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isNew ? "Add" : "Save") {
                    seed.quantity = max(0, seed.quantity)
                    seed.germTestPercent = hasTest ? testPct : nil
                    if isNew { context.insert(seed) }
                    try? context.save()
                    dismiss()
                }
                .disabled(seed.cropID == "custom" && seed.customName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}
