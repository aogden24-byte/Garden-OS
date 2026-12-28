import SwiftUI
import SwiftData

extension PlantFit {
    var symbol: String {
        switch self { case .good: "checkmark.circle.fill"; case .fair: "exclamationmark.triangle.fill"; case .poor: "xmark.octagon.fill" }
    }
    var tint: Color {
        switch self { case .good: .green; case .fair: .orange; case .poor: .red }
    }
}

/// The guided "Plant…" flow: where, what, how it would do there, then write it down.
struct PlantSheet: View {
    @Environment(AppState.self) private var app
    @Environment(WeatherService.self) private var weather
    @Environment(ScanStore.self) private var scans
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query(sort: \SunZone.sortOrder) private var zones: [SunZone]
    @Query private var obstructions: [Obstruction]
    @Query private var soils: [SoilProfile]
    @Query private var plants: [YardPlant]
    @Query(sort: \SeedPacket.packedForYear) private var seeds: [SeedPacket]
    @Query private var trays: [SeedTray]
    private var habitats: [Obstruction] { obstructions.filter { $0.kind == .habitat }.sorted { $0.name < $1.name } }
    @State private var filter = ""
    /// Sun, soil and zone for the chosen place. Worked out once per place, after the first draw.
    @State private var facts: PlaceFacts?
    /// "Good to plant now" at the foot of the first step. Nil while it is being worked out.
    @State private var ideas: [PlantNow.Idea]?

    private var frame: LocalFrame { Home.frame }
    private var casters: [ShadeCaster] { ShadeCaster.all(obstructions, plants, frame: frame) }
    private var month: Int { Calendar.current.component(.month, from: .now) }
    /// The direction the house's walls run, so a new bed starts out lined up with the house.
    private var houseDeg: Double {
        obstructions.first { $0.kind == .building && $0.name.hasPrefix("House") }?.rotationDeg ?? GardenProfile.current.houseRotationDeg
    }

    var body: some View {
        if let draft = app.planting {
            flow(draft)
        } else {
            // The window is on its way out; nothing left to show.
            Color.clear.frame(width: 1, height: 1)
        }
    }

    private func flow(_ draft: PlantDraft) -> some View {
        VStack(spacing: 0) {
            header(draft)
            Divider()
            Group {
                switch draft.step {
                case .place: placeStep(draft)
                case .crop: cropStep(draft)
                case .advice: if draft.indoors { indoorAdviceStep(draft) } else { adviceStep(draft) }
                case .record: if draft.indoors { indoorRecordStep(draft) } else { recordStep(draft) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer(draft)
        }
        .frame(width: 680, height: 640)
        .task(id: draft.spot) { await loadFacts(draft) }
        .onChange(of: draft.cropID) { draft.seedPacketID = nil; draft.seedsUsed = nil }
        #if DEBUG
        .task { debugJump(draft) }
        #endif
    }

    private func advice(_ draft: PlantDraft) -> PlantAdvice? {
        guard let facts, let crop = draft.crop else { return nil }
        return PlantingAdvisor.advice(for: crop, at: facts, date: .now, weather: weather)
    }

    // MARK: Header and footer

    private func header(_ draft: PlantDraft) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title(draft)).font(.title2.weight(.semibold))
                Text(subtitle(draft)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Text("Step \(draft.step.rawValue + 1) of 4").font(.callout).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
    }

    private func title(_ draft: PlantDraft) -> String {
        if draft.indoors {
            return switch draft.step {
            case .place: "Where do you want to plant?"
            case .crop: draft.startKind == .seed ? "What seeds are you starting?" : "What plant is the cutting from?"
            case .advice: draft.startKind == .seed ? (draft.crop.map { "Starting \($0.name) inside" } ?? "Starting seeds inside")
                                                   : (draft.crop.map { "Rooting \($0.name) from a cutting" } ?? "Rooting a cutting")
            case .record: draft.startKind == .seed ? "Write down what you sowed" : "Write down the cuttings"
            }
        }
        return switch draft.step {
        case .place: draft.trayID == nil ? "Where do you want to plant?" : "Where are the seedlings going?"
        case .crop: "What do you want to plant?"
        case .advice: draft.crop.map { "How \($0.name) would do \(placeWords(withZone: false))" } ?? "How it would do there"
        case .record: "Write down the planting"
        }
    }

    private func subtitle(_ draft: PlantDraft) -> String {
        if draft.indoors {
            return switch draft.step {
            case .place: "Choose one of your beds, or click a spot in the 3D Yard."
            case .crop: "In trays or pots, in the house or the shed. Crops you have seed for come first."
            case .advice: "Judged on the time of year and how this crop takes to being moved."
            case .record: "Garden OS keeps track of the seedlings and tells you when to plant them out."
            }
        }
        return switch draft.step {
        case .place: "Choose one of your beds, or click a spot in the 3D Yard."
        case .crop: "Planting \(placeWords(withZone: true)). Crops you have seed for come first."
        case .advice: "Judged on the sun, soil, space and time of year \(placeWords(withZone: true))."
        case .record: "Garden OS adds it to \(facts?.bed?.name ?? "a new bed") and starts tracking its water and harvests."
        }
    }

    /// "in Bed 1 (in “Middle of yard”)" or "at the spot you picked".
    private func placeWords(withZone: Bool) -> String {
        guard let facts else { return "there" }
        var s = facts.bed.map { "in \($0.name)" } ?? "at the spot you picked"
        if withZone, let z = facts.zone { s += " (in “\(z.name)”)" }
        return s
    }

    private func footer(_ draft: PlantDraft) -> some View {
        HStack(spacing: 12) {
            Button("Cancel", action: app.finishPlanting).keyboardShortcut(.cancelAction)
            Spacer()
            if draft.step != .place {
                Button("Back") { back(draft) }
            }
            switch draft.step {
            case .place, .crop:
                EmptyView()
            case .advice:
                if draft.indoors {
                    Button("Start Them") { draft.step = .record }.keyboardShortcut(.defaultAction).disabled(draft.crop == nil)
                } else {
                    Button(advice(draft)?.fit == .poor ? "Plant It Anyway" : "Plant It") { draft.step = .record }
                        .keyboardShortcut(.defaultAction)
                        .disabled(advice(draft) == nil)
                }
            case .record:
                if draft.indoors {
                    Button("Save") { saveTray(draft) }.keyboardShortcut(.defaultAction).disabled(draft.crop == nil)
                } else {
                    Button("Plant") { save(draft) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(facts == nil || draft.crop == nil)
                }
            }
        }
        .padding(16)
    }

    private func back(_ draft: PlantDraft) {
        switch draft.step {
        case .place: break
        case .crop: draft.step = .place; draft.indoors = false
        case .advice: draft.step = draft.trayID == nil ? .crop : .place
        case .record: draft.step = .advice
        }
    }

    // MARK: Step 1, where

    private func placeStep(_ draft: PlantDraft) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button(action: app.pickSpotInYard) {
                    HStack(spacing: 14) {
                        Image(systemName: "cube.transparent").font(.title).foregroundStyle(Color.accentColor).frame(width: 36).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Pick a Spot in the 3D Yard").font(.headline)
                            Text(scans.loaded == nil ? "Add a 3D scan of the yard first (Yard → 3D Yard)."
                                                     : "This window steps aside. Click a bed, or any patch of ground, and Garden OS judges that exact spot.")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Theme.shape)
                }
                .buttonStyle(.plain)
                .background(.fill.quaternary, in: Theme.shape)
                .overlay(Theme.shape.strokeBorder(.separator.opacity(0.35), lineWidth: 0.5))
                .disabled(scans.loaded == nil)
                .help("Hide this window and click where you want to plant in the 3D Yard")

                if draft.trayID == nil {
                    Button { draft.indoors = true; draft.startKind = .stem; draft.spot = nil; if draft.habitatID == nil { draft.habitatID = habitats.first?.persistentModelID }; draft.step = .crop } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "scissors").font(.title).foregroundStyle(Color.accentColor).frame(width: 36).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Propagate from a Cutting").font(.headline)
                                Text("Root a stem, a leaf or a division of a plant you already have. Garden OS tracks it while it roots and tells you when to plant it out.")
                                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Theme.shape)
                    }
                    .buttonStyle(.plain)
                    .background(.fill.quaternary, in: Theme.shape)
                    .overlay(Theme.shape.strokeBorder(.separator.opacity(0.35), lineWidth: 0.5))
                    .help("Record cuttings you are rooting in the house, the shed or a seedling habitat")

                    Button { draft.indoors = true; draft.startKind = .seed; draft.spot = nil; if draft.quantity == 1 { draft.quantity = 6 }; if draft.habitatID == nil { draft.habitatID = habitats.first?.persistentModelID }; draft.step = .crop } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "house.fill").font(.title).foregroundStyle(Color.accentColor).frame(width: 36).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Start Seeds Inside").font(.headline)
                                Text("In trays or pots in the house or the shed. Garden OS tracks the seedlings and tells you when to plant them out.")
                                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Theme.shape)
                    }
                    .buttonStyle(.plain)
                    .background(.fill.quaternary, in: Theme.shape)
                    .overlay(Theme.shape.strokeBorder(.separator.opacity(0.35), lineWidth: 0.5))
                    .help("Record seeds you are starting in trays or pots under cover")
                }

                if draft.trayID == nil {
                    Button { app.startTransplant() } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "arrow.triangle.swap").font(.title).foregroundStyle(Color.accentColor).frame(width: 36).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Transplant a Plant You Already Have").font(.headline)
                                Text("Move something that is already growing to another bed. Garden OS says whether it is worth it and where it would do best.")
                                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Theme.shape)
                    }
                    .buttonStyle(.plain)
                    .background(.fill.quaternary, in: Theme.shape)
                    .overlay(Theme.shape.strokeBorder(.separator.opacity(0.35), lineWidth: 0.5))
                    .help("Move a planted crop to another bed")
                }

                Text("Or choose a bed").font(.headline)
                if beds.isEmpty {
                    Text("No beds yet. Pick a spot in the yard, and Garden OS makes a bed there when you plant.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(beds) { bed in
                    Button { draft.spot = .bed(bed.persistentModelID); draft.step = draft.cropID == nil ? .crop : .advice } label: { bedRow(bed) }
                        .buttonStyle(.plain)
                        .background(.fill.quaternary, in: Theme.shape)
                        .overlay(Theme.shape.strokeBorder(.separator.opacity(0.35), lineWidth: 0.5))
                        .help("Plant in \(bed.name)")
                }

                if draft.trayID == nil { plantNow(draft, proxy) }
            }
            .padding(20)
        }
        }
        .task {
            guard ideas == nil else { return }
            // Let the window draw before the beds are judged.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            ideas = PlantNow.ideas(beds: beds, seeds: seeds, trays: trays, casters: casters, forecast: weather.forecast)
        }
    }

    /// What is worth planting today, each with the bed it suits best. Two clicks: the bed, then Plant.
    @ViewBuilder private func plantNow(_ draft: PlantDraft, _ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Good to plant now").font(.headline)
            Text("Your own seedlings that are ready, and plants worth picking up at the store this month. Each is matched to the bed where it would do best. Choose its bed, then press Plant.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 6)
        .id("plantNow")
        if let ideas {
            if ideas.isEmpty {
                Text(beds.isEmpty ? "Add a bed first, and suggestions appear here."
                                  : "Nothing to suggest right now: no seedlings are ready, and no bed has both the room and the sun for what is in season.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(ideas) { idea in
                PlantNowRow(idea: idea) { bed in pick(idea, bed, draft) }
            }
            if !ideas.isEmpty {
                Text("Store plants are what garden centers here usually carry this month, not today's shelf. Prices are rough.")
                    .font(.caption).foregroundStyle(.secondary)
                #if DEBUG
                    .onAppear { if UserDefaults.standard.bool(forKey: "uiPlantNow") { proxy.scrollTo("plantNow", anchor: .top) } }
                #endif
            }
        } else {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Checking the sun and room in each bed…").font(.callout).foregroundStyle(.secondary) }
        }
    }

    /// First click of the two: the crop and its home are set, and the window goes straight to the last screen.
    private func pick(_ idea: PlantNow.Idea, _ bed: GardenBed?, _ draft: PlantDraft) {
        draft.indoors = false
        draft.cropID = idea.crop.id
        if let t = idea.tray {
            draft.trayID = t.persistentModelID
            draft.variety = t.variety
            draft.quantity = max(1, t.count)
        }
        if let bed {
            draft.spot = .bed(bed.persistentModelID)
            draft.step = .record
        } else {
            app.pickSpotInYard()
        }
    }

    private func bedRow(_ bed: GardenBed) -> some View {
        let growing = Array(Set(bed.activePlantings.compactMap { $0.crop?.name })).sorted()
        let sunText: String
        if let z = bed.sunZone {
            sunText = "“\(z.name)”: \(z.sunThisMonth())"
        } else {
            let h = SunExposure.monthlyModelHours(bed, month: month, frame: frame, casters: casters)
            sunText = "\(SunExposure.label(hours: h)), about \(h.oneDecimal) h a day this month (estimated)"
        }
        let size = "\(bed.widthFt.formatted()) × \(bed.lengthFt.formatted()) ft"
        return HStack(spacing: 14) {
            Image(systemName: "square.dashed.inset.filled").font(.title2).foregroundStyle(.secondary).frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(bed.name).font(.headline)
                Text(sunText).font(.callout).foregroundStyle(.secondary)
                Text(growing.isEmpty ? "Nothing growing · \(size)" : "Growing: \(growing.formatted(.list(type: .and))) · \(size)")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Theme.shape)
    }

    // MARK: Step 2, what

    private func cropStep(_ draft: PlantDraft) -> some View {
        let terms = filter.trimmingCharacters(in: .whitespaces).lowercased()
        let matches: (Crop) -> Bool = { c in terms.isEmpty || c.name.lowercased().contains(terms) || c.id.contains(terms) || PlantTraits.of(c).tags.contains { $0.rawValue.lowercased().hasPrefix(terms) } }
        let inVault = Set(seeds.filter { $0.quantity > 0 }.map(\.cropID))
        let vaultCrops = CropDatabase.sorted.filter { inVault.contains($0.id) && matches($0) }
        let others = CropDatabase.sorted.filter { !inVault.contains($0.id) && matches($0) }
        return VStack(spacing: 0) {
            FilterField(prompt: "Find a crop, or type edible, medicinal or good neighbor", text: $filter).padding(.horizontal, 20).padding(.vertical, 10)
            HStack(spacing: 14) {
                ForEach(PlantTraits.Tag.allCases) { tag in
                    Label(tag.rawValue, systemImage: tag.symbol).font(.caption).foregroundStyle(tag.tint)
                }
                Spacer()
                Text("Hover over a tag for more").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 22).padding(.bottom, 8)
            List {
                if !vaultCrops.isEmpty {
                    Section("In your seed vault") { ForEach(vaultCrops) { cropRow($0, draft) } }
                }
                Section(vaultCrops.isEmpty ? "Crops" : "Everything else") { ForEach(others) { cropRow($0, draft) } }
                if vaultCrops.isEmpty && others.isEmpty {
                    Text("Nothing matches “\(filter)”.").foregroundStyle(.secondary)
                }
            }
        }
    }

    private func cropRow(_ crop: Crop, _ draft: PlantDraft) -> some View {
        Button { draft.cropID = crop.id; draft.step = .advice } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(crop.name)
                    Text("\(crop.method.rawValue) · \(crop.season.rawValue.lowercased())").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                TraitTags(traits: .of(crop), compact: true)
                seasonBadge(crop)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(draft.indoors ? "See whether now is a good time to start \(crop.name.lowercased()) inside" : "See how \(crop.name.lowercased()) would do \(placeWords(withZone: false))")
    }

    private func seasonBadge(_ crop: Crop) -> some View {
        if crop.isPlantable(month: month) { return Badge(text: "In season", color: .green) }
        if let next = RecommendationEngine.nextPlantingMonth(crop) {
            return Badge(text: "Opens \(Calendar.current.shortMonthSymbols[next - 1])", color: .orange)
        }
        return Badge(text: "Out of season", color: .gray)
    }

    // MARK: Step 3, how it would do

    private func adviceStep(_ draft: PlantDraft) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let facts, let crop = draft.crop, let a = advice(draft) {
                        verdict(a)
                        ForEach(a.tips) { tipRow($0) }
                        if !a.cautions.isEmpty {
                            Card("Weather in the next two weeks", symbol: "cloud.sun.rain.fill", tint: .orange) { bullets(a.cautions) }
                        }
                        Card("Uses and neighbors", symbol: "person.2.fill", tint: .blue) {
                            TraitLines(traits: .of(crop), growingHere: Set(facts.bed?.activePlantings.map(\.cropID) ?? []), bedName: facts.bed?.name)
                        }
                        storeLine(for: crop)
                        if a.fit != .good { alternatives(for: crop, at: facts, draft) }
                    } else {
                        ProgressView("Working out the sun at this spot…").frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(20)
            }
            #if DEBUG
            // `-uiPlantScroll YES` photographs the bottom of the advice instead of the top.
            .task(id: facts == nil) {
                guard facts != nil, UserDefaults.standard.bool(forKey: "uiPlantScroll") else { return }
                try? await Task.sleep(for: .milliseconds(600))
                proxy.scrollTo("end", anchor: .bottom)
            }
            #endif
        }
    }

    private func verdict(_ a: PlantAdvice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(a.headline).font(.headline)
            } icon: {
                Image(systemName: a.fit.symbol).foregroundStyle(a.fit.tint).accessibilityHidden(true)
            }
            if !a.problems.isEmpty { bullets(a.problems).padding(.leading, 26) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(a.fit.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func bullets(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•").accessibilityHidden(true)
                    Text(item).fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout)
            }
        }
    }

    private func tipRow(_ tip: PlantTip) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: tip.symbol).foregroundStyle(Color.accentColor).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(tip.topic).font(.subheadline.weight(.semibold))
                Text(tip.text).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func storeLine(for crop: Crop) -> some View {
        if PlantingAdvisor.gardenCenterCrops.contains(crop.id) {
            HStack(spacing: 10) {
                Text("Find \(PlantingAdvisor.shortName(crop).lowercased()) plants:").font(.callout).foregroundStyle(.secondary)
                ForEach(PlantingAdvisor.storeLinks(for: crop)) { link in
                    Button(link.name) { openURL(link.url) }.buttonStyle(.link).font(.callout)
                        .help("Search \(link.name)'s website. Garden OS can't see what's in stock.")
                }
            }
        }
    }

    @ViewBuilder private func alternatives(for crop: Crop, at facts: PlaceFacts, _ draft: PlantDraft) -> some View {
        let alts = PlantingAdvisor.alternatives(at: facts, date: .now, seeds: seeds, insteadOf: crop)
        let vault = Array(alts.filter { !$0.seeds.isEmpty }.prefix(5))
        let store = Array(alts.filter { $0.seeds.isEmpty && $0.atGardenCenters }.prefix(5))
        Divider().padding(.vertical, 4)
        Text("Better bets for \(facts.name) right now").font(.headline)
        if vault.isEmpty && store.isEmpty {
            Text("Nothing else Garden OS knows suits this spot this month.").font(.callout).foregroundStyle(.secondary)
        }
        if !vault.isEmpty {
            Card("From your seed vault", symbol: "archivebox") {
                ForEach(vault) { altRow($0, draft) }
            }
        }
        if !store.isEmpty {
            Card("From a garden center (Lowe's, Home Depot, Ace)", symbol: "cart") {
                Text("Sold as starter plants most years at this time. Garden OS can't see what's on the shelf today.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(store) { altRow($0, draft) }
            }
        }
    }

    private func altRow(_ alt: PlantAlternative, _ draft: PlantDraft) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack { Text(alt.crop.name).font(.subheadline.weight(.semibold)); TraitTags(traits: .of(alt.crop), compact: true) }
                Text(alt.why).font(.caption).foregroundStyle(.secondary)
                if !alt.seeds.isEmpty {
                    Text(alt.seeds.map { "\($0.variety.isEmpty ? $0.displayName : $0.variety) (\(String($0.packedForYear)))" }.joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if alt.atGardenCenters {
                Menu("Find It") {
                    ForEach(PlantingAdvisor.storeLinks(for: alt.crop)) { link in Button(link.name) { openURL(link.url) } }
                }
                .fixedSize()
                .help("Search a store's website for \(alt.crop.name.lowercased()) plants")
            }
            Button("Plant This Instead") { draft.cropID = alt.crop.id }
                .help("Switch to \(alt.crop.name.lowercased()) and see how it would do here")
        }
        .padding(.vertical, 4)
    }

    // MARK: Step 4, write it down

    private func recordStep(_ draft: PlantDraft) -> some View {
        @Bindable var draft = draft
        return Form {
            if let crop = draft.crop {
                Section {
                    if facts?.bed == nil {
                        TextField("New bed name", text: $draft.newBedName, prompt: Text("Bed \(beds.count + 1)"))
                    }
                    LabeledContent("Crop") { HStack { TraitTags(traits: .of(crop), compact: true); Text(crop.name) } }
                    TextField("Variety", text: $draft.variety, prompt: Text("Optional"))
                    DatePicker("Date planted", selection: $draft.date, in: ...Date.now, displayedComponents: .date)
                    HStack {
                        NumberField("Plants or Row-Feet", count: $draft.quantity, in: 1...10_000)
                        Stepper("Plants or row-feet", value: $draft.quantity, in: 1...10_000).labelsHidden()
                    }
                } header: {
                    Text(facts?.bed.map { "New planting in \($0.name)" } ?? "New planting at the spot you picked")
                } footer: {
                    if facts?.bed == nil {
                        Text("Garden OS adds a 4 × 8 ft bed at that spot. Rename, resize or move it later on the Beds screen or in the 3D Yard.")
                    }
                }
                let matching = seeds.filter { $0.cropID == crop.id }
                if !matching.isEmpty {
                    Section("Seed vault") {
                        Picker("Take seed from", selection: $draft.seedPacketID) {
                            Text("Don't deduct").tag(PersistentIdentifier?.none)
                            ForEach(matching) { s in
                                Text("\(s.variety.isEmpty ? s.displayName : s.variety) (\(String(s.packedForYear)))").tag(Optional(s.persistentModelID))
                            }
                        }
                        if let s = matching.first(where: { $0.persistentModelID == draft.seedPacketID }) {
                            NumberField("Amount Used (\(s.unit.label))", optional: $draft.seedsUsed, in: 0...max(s.quantity, 0), prompt: "of \(s.quantity.formatted())")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Starting seeds inside

    private func indoorAdviceStep(_ draft: PlantDraft) -> some View {
        @Bindable var draft = draft
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let crop = draft.crop {
                    let a = SeedStartAdvisor.indoorAdvice(for: crop, place: draft.indoorPlace)
                    if draft.startKind != .seed {
                        Picker("Started from", selection: $draft.startKind) {
                            ForEach(StartKind.allCases.filter { $0 != .seed && $0 != .potted }) { Text($0.label).tag($0) }
                        }
                        Card("Rooting \(crop.name.lowercased())", symbol: "scissors", tint: .green) {
                            Text(CuttingNotes.note(for: crop.id, kind: draft.startKind)).fixedSize(horizontal: false, vertical: true)
                            Text("Cuttings have no roots to drink with, so they want bright light without direct sun, still air and steady damp. Under a grow light, keep them at the edge of the shelf, not right under the lamp, until they root.")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Label { Text(a.headline).font(.headline) } icon: {
                            Image(systemName: a.fit.symbol).foregroundStyle(a.fit.tint).accessibilityHidden(true)
                        }
                        Text(a.detail).font(.callout).fixedSize(horizontal: false, vertical: true).padding(.leading, 26)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(a.fit.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    Picker(draft.startKind == .seed ? "Where are you starting them?" : "Where are they rooting?", selection: $draft.indoorPlace) {
                        ForEach(StartPlace.allCases) { Text($0.label).tag($0) }
                    }
                    habitatPicker(draft)
                    if let h = habitats.first(where: { $0.persistentModelID == draft.habitatID }) {
                        Label(h.savedScheduleText.map { "Its grow light runs \($0)." } ?? "Its grow light has no schedule yet. After saving, set one in the 3D Yard: select \(h.name).",
                              systemImage: "lightbulb.fill").font(.callout).foregroundStyle(h.lightScheduleOn == nil ? .orange : .green)
                    }
                    if draft.startKind == .seed { ForEach(a.tips) { tipRow($0) } }
                    if !PlantTraits.of(crop).tags.isEmpty {
                        Card("Uses and neighbors", symbol: "person.2.fill", tint: .blue) { TraitLines(traits: .of(crop)) }
                    }
                    if let t = trays.first(where: { $0.isGrowing && $0.cropID == crop.id }) {
                        Text("You already have \(t.count) \(crop.name.lowercased()) started \(t.place.short), sown \(t.dateSown.formatted(date: .abbreviated, time: .omitted)).")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)
        }
    }

    private func indoorRecordStep(_ draft: PlantDraft) -> some View {
        @Bindable var draft = draft
        return Form {
            if let crop = draft.crop {
                Section(draft.startKind == .seed ? "Seeds started \(draft.indoorPlace.short)" : "Cuttings rooting \(draft.indoorPlace.short)") {
                    if draft.startKind != .seed {
                        Picker("Started from", selection: $draft.startKind) { ForEach(StartKind.allCases.filter { $0 != .seed && $0 != .potted }) { Text($0.label).tag($0) } }
                    }
                    LabeledContent("Crop") { HStack { TraitTags(traits: .of(crop), compact: true); Text(crop.name) } }
                    TextField("Variety", text: $draft.variety, prompt: Text("Optional"))
                    Picker("Where", selection: $draft.indoorPlace) { ForEach(StartPlace.allCases) { Text($0.label).tag($0) } }
                    habitatPicker(draft)
                    DatePicker(draft.startKind == .seed ? "Date sown" : "Date taken", selection: $draft.date, in: ...Date.now, displayedComponents: .date)
                    HStack {
                        NumberField(draft.startKind == .seed ? "Cells or Pots" : "Cuttings", count: $draft.quantity, in: 1...10_000)
                        Stepper("How many", value: $draft.quantity, in: 1...10_000).labelsHidden()
                    }
                }
                let matching = draft.startKind == .seed ? seeds.filter { $0.cropID == crop.id } : []
                if !matching.isEmpty {
                    Section("Seed vault") {
                        Picker("Take seed from", selection: $draft.seedPacketID) {
                            Text("Don't deduct").tag(PersistentIdentifier?.none)
                            ForEach(matching) { s in
                                Text("\(s.variety.isEmpty ? s.displayName : s.variety) (\(String(s.packedForYear)))").tag(Optional(s.persistentModelID))
                            }
                        }
                        if let s = matching.first(where: { $0.persistentModelID == draft.seedPacketID }) {
                            NumberField("Amount Used (\(s.unit.label))", optional: $draft.seedsUsed, in: 0...max(s.quantity, 0), prompt: "of \(s.quantity.formatted())")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private func habitatPicker(_ draft: PlantDraft) -> some View {
        @Bindable var draft = draft
        if !habitats.isEmpty {
            Picker("Seedling habitat", selection: $draft.habitatID) {
                Text("None").tag(PersistentIdentifier?.none)
                ForEach(habitats) { Text($0.name).tag(Optional($0.persistentModelID)) }
            }
            .help("The shelf with a grow light these seedlings sit on")
        }
    }

    private func saveTray(_ draft: PlantDraft) {
        guard let crop = draft.crop else { return }
        let packet = seeds.first { $0.persistentModelID == draft.seedPacketID }
        let t = SeedTray(cropID: crop.id, variety: draft.variety.isEmpty ? (packet?.variety ?? "") : draft.variety,
                         dateSown: draft.date, count: draft.quantity, place: draft.indoorPlace)
        context.insert(t)
        if draft.startKind != .seed { t.startKindRaw = draft.startKind.rawValue }
        t.habitat = habitats.first { $0.persistentModelID == draft.habitatID }
        if let s = packet, let used = draft.seedsUsed, used > 0 { s.quantity = max(0, s.quantity - used) }
        try? context.save()
        app.finishPlanting()
        // Beds & Plantings selects whatever id it is handed, and the seedlings are listed there.
        app.open(.bed(t.persistentModelID))
    }

    // MARK: Work

    private func loadFacts(_ draft: PlantDraft) async {
        facts = nil
        guard let spot = draft.spot else { return }
        // Let the window draw before the sun numbers are worked out.
        try? await Task.sleep(for: .milliseconds(50))
        guard !Task.isCancelled else { return }
        facts = PlantingAdvisor.facts(for: spot, beds: beds, zones: zones, soils: soils, frame: frame, casters: casters)
    }

    private func save(_ draft: PlantDraft) {
        guard let crop = draft.crop, let facts else { return }
        let bed: GardenBed
        if let b = facts.bed {
            bed = b
        } else {
            // Open ground: make a bed there so the planting has a home (same as "Add Bed" in the 3D Yard).
            let c = frame.toCoord(facts.point)
            let name = draft.newBedName.trimmingCharacters(in: .whitespaces)
            let b = GardenBed(name: name.isEmpty ? "Bed \(beds.count + 1)" : name, latitude: c.latitude, longitude: c.longitude)
            b.soil = soils.first
            b.rotationDeg = houseDeg.truncatingRemainder(dividingBy: 180)
            context.insert(b)
            ZonePlacement.assign(b, zones: zones, frame: frame)
            bed = b
        }
        let packet = seeds.first { $0.persistentModelID == draft.seedPacketID }
        let p = Planting(cropID: crop.id, variety: draft.variety.isEmpty ? (packet?.variety ?? "") : draft.variety,
                         datePlanted: draft.date, quantity: draft.quantity, bed: bed)
        context.insert(p)
        if bed.isTower { p.slot = bed.freeSlots.first }
        if let s = packet, let used = draft.seedsUsed, used > 0 { s.quantity = max(0, s.quantity - used) }
        if let tray = trays.first(where: { $0.persistentModelID == draft.trayID }) {
            tray.statusRaw = "plantedOut"
            tray.endedAt = draft.date
            p.notes = "Started from seed \(tray.place.short) on \(tray.dateSown.formatted(date: .abbreviated, time: .omitted))."
        }
        try? context.save()
        app.finishPlanting()
        app.open(.bed(bed.persistentModelID))
    }

    #if DEBUG
    /// `-uiPlant advice -uiPlantCrop kale`: jump to a step using the first bed, for screen captures.
    /// `-uiPlantSpot "12,-6"` uses a spot on the ground instead (meters east, north of the house).
    private func debugJump(_ draft: PlantDraft) {
        guard let s = draft.debugStep else { return }
        draft.debugStep = nil
        if s != "place", draft.spot == nil {
            let parts = UserDefaults.standard.string(forKey: "uiPlantSpot")?.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if let p = parts, p.count == 2 { draft.spot = .ground(SIMD2(p[0], p[1])) }
            else if let b = beds.first { draft.spot = .bed(b.persistentModelID) }
        }
        if UserDefaults.standard.bool(forKey: "uiPlantInside") { draft.indoors = true; draft.spot = nil }
        if s == "advice" || s == "record", draft.cropID == nil {
            draft.cropID = UserDefaults.standard.string(forKey: "uiPlantCrop") ?? "tomato"
        }
        draft.step = switch s { case "crop": .crop; case "advice": .advice; case "record": .record; default: .place }
    }
    #endif
}
