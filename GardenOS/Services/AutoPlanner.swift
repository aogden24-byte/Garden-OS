import SwiftUI
import SwiftData

/// "Auto Create": picks the crops that suit a bed or planter tower right now, for you to adjust before anything is planted.
enum AutoPlanner {
    /// One suggested planting. In a tower it is one pocket; in a bed it is a block of plants.
    struct Pick: Identifiable {
        let id = UUID()
        var cropID: String        // "" = leave this pocket empty
        var quantity: Int = 1
        var slot: Int? = nil
        var crop: Crop? { CropDatabase.crop(cropID) }
    }

    struct Verdict {
        var score: Double
        var good: [String] = []
        var warn: [String] = []
        var fitsSun = true
    }

    struct Site {
        let bed: GardenBed
        let month: Int
        let seeds: [SeedPacket]
        let casters: [ShadeCaster]
        let growing: [Crop]
        let recentFamilies: Set<String>
        let freeSqFt: Double
        /// Seedlings already started inside and still growing.
        let trays: [SeedTray]
        /// The coldest night in the forecast, if there is one.
        let coldestF: Double?

        @MainActor init(bed: GardenBed, seeds: [SeedPacket], casters: [ShadeCaster], trays: [SeedTray] = [], forecast: [DailyWeather] = [], date: Date = .now) {
            self.bed = bed; self.seeds = seeds; self.casters = casters
            self.trays = trays.filter(\.isGrowing)
            coldestF = forecast.map(\.lowF).min()
            month = Calendar.current.component(.month, from: date)
            growing = bed.activePlantings.compactMap(\.crop)
            let twoYears = date.addingTimeInterval(-730 * 86400)
            recentFamilies = Set(bed.plantings.filter { !$0.isActive && ($0.harvestEnded ?? $0.datePlanted) > twoYears }.compactMap { $0.crop?.family.rawValue })
            let used = bed.activePlantings.reduce(0.0) { acc, p in let s = Double(p.crop?.spacingIn ?? 12) / 12; return acc + Double(p.quantity) * s * s }
            freeSqFt = max(0, bed.areaSqFt - used)
        }

        func sun(_ crop: Crop) -> Double {
            SunExposure.effective(for: crop, in: bed, plantMonth: month, frame: Home.frame, casters: casters).average
        }
    }

    /// How well a crop suits this spot, with the reasons in plain words. `mates` are the other crops in the plan.
    @MainActor static func judge(_ crop: Crop, at site: Site, mates: [Crop] = []) -> Verdict {
        var v = Verdict(score: 0)
        let h = site.sun(crop), traits = PlantTraits.of(crop)
        let hours = h.formatted(.number.precision(.fractionLength(1)))
        if h >= crop.minSunHours {
            v.score += h >= crop.idealSunHours - 0.5 ? 3 : 2
            v.good.append("Gets \(hours) h of sun here and needs \(crop.minSunHours.formatted())")
        } else {
            v.fitsSun = false
            v.score -= (crop.minSunHours - h) * 3
            v.warn.append("Too little sun: gets \(hours) h, needs \(crop.minSunHours.formatted())")
        }
        if crop.isPlantable(month: site.month) { v.score += 1 } else {
            v.score -= 6
            v.warn.append("Out of season: plant in \(crop.plantMonthsText)")
        }
        if let t = site.trays.first(where: { $0.cropID == crop.id }) {
            v.score += 3
            v.good.append(t.isPotted ? "You have \(t.count) in \(t.count == 1 ? "a pot" : "pots"), ready to plant" : "You have \(t.count) seedling\(t.count == 1 ? "" : "s") started \(t.place.short), \(t.daysOld) days old")
        } else if site.seeds.contains(where: { $0.cropID == crop.id && $0.quantity > 0 }) {
            v.score += 2; v.good.append("You have the seed")
        } else {
            v.good.append("You would need to buy it")
        }
        if let pH = site.bed.soil?.pH, !site.bed.isTower {
            if crop.pH.contains(pH) { v.score += 0.5 } else {
                v.score -= 1
                v.warn.append("Soil pH here is \(pH.formatted()); it likes \(crop.pH.lowerBound.formatted())–\(crop.pH.upperBound.formatted())")
            }
        }
        if crop.frostTender, let low = site.coldestF, low <= 40 {
            v.score -= 2
            v.warn.append("Cold night ahead (\(Int(low))°F): cover it or wait a few days")
        }
        if site.recentFamilies.contains(crop.family.rawValue) {
            v.score -= 2
            v.warn.append("The same plant family grew here in the last two years")
        }
        let around = site.growing + mates.filter { $0.id != crop.id }
        let friends = around.filter { traits.goodWith.contains($0.id) || PlantTraits.of($0).goodWith.contains(crop.id) }
        let foes = around.filter { traits.keepFrom.contains($0.id) || PlantTraits.of($0).keepFrom.contains(crop.id) }
        if !friends.isEmpty {
            v.score += min(1.5, 0.75 * Double(Set(friends.map(\.id)).count))
            v.good.append("Grows well with \(Set(friends.map { $0.name.lowercased() }).sorted().formatted(.list(type: .and)))")
        }
        if !foes.isEmpty {
            v.score -= 4
            v.warn.append("Keep apart from \(Set(foes.map { $0.name.lowercased() }).sorted().formatted(.list(type: .and)))")
        }
        if site.bed.isTower {
            if crop.spacingIn > 18 { v.score -= 5; v.warn.append("Grows too big for a pocket") } else if crop.spacingIn <= 12 { v.score += 0.5 }
            if crop.rootDepthIn > 24 { v.score -= 1 }
        }
        return v
    }

    /// The crops worth planting here now, best first, each compatible with the ones chosen before it.
    @MainActor static func shortlist(at site: Site, count: Int) -> [Crop] {
        let pool = CropDatabase.sorted.filter { $0.isPlantable(month: site.month) && (!site.bed.isTower || $0.spacingIn <= 18) }
        var chosen: [Crop] = []
        var left = pool
        // First the ones this spot's light suits; only if there are too few, the best of the rest.
        for needSun in [true, false] {
            while chosen.count < count {
                var ranked: [(Crop, Verdict)] = []
                for c in left {
                    let v = judge(c, at: site, mates: chosen)
                    let clash = v.warn.contains { $0.hasPrefix("Keep apart") }
                    if v.fitsSun == needSun && !clash { ranked.append((c, v)) }
                }
                ranked.sort { a, b in a.1.score != b.1.score ? a.1.score > b.1.score : a.0.name < b.0.name }
                guard let best = ranked.first else { break }
                chosen.append(best.0)
                left.removeAll { $0.id == best.0.id }
            }
            if chosen.count >= min(count, 2) { break }
        }
        return chosen
    }

    @MainActor static func propose(for site: Site) -> [Pick] {
        let bed = site.bed
        if bed.isTower {
            let free = bed.freeSlots
            let tiersWithRoom = Array(Set(free.map { $0 / bed.pockets })).sorted()
            guard !tiersWithRoom.isEmpty else { return [] }
            // One crop to a tier. The least thirsty go at the top, the thirstiest at the bottom, where the water collects.
            let crops = shortlist(at: site, count: tiersWithRoom.count).sorted { $0.kc.mid < $1.kc.mid }
            guard !crops.isEmpty else { return free.map { Pick(cropID: "", slot: $0) } }
            return free.map { s in
                let place = tiersWithRoom.firstIndex(of: s / bed.pockets) ?? 0
                let c = crops[min(crops.count - 1, place * crops.count / tiersWithRoom.count)]
                return Pick(cropID: c.id, slot: s)
            }
        }
        let room = site.freeSqFt
        guard room >= 1 else { return [] }
        let kinds = room >= 24 ? 4 : room >= 12 ? 3 : room >= 6 ? 2 : 1
        let crops = shortlist(at: site, count: kinds)
        guard !crops.isEmpty else { return [] }
        let share = room / Double(crops.count)
        return crops.map { c in
            var n = plants(of: c, in: share)
            // With seedlings but no spare seed, there are only as many plants as were started.
            let started = site.trays.filter { $0.cropID == c.id }.reduce(0) { $0 + $1.count }
            if started > 0, !site.seeds.contains(where: { $0.cropID == c.id && $0.quantity > 0 }) { n = min(n, started) }
            return Pick(cropID: c.id, quantity: n)
        }
    }

    /// What it takes to get a crop you don't have: what to buy, roughly what it costs, and where to look.
    struct Purchase: Identifiable {
        let crop: Crop
        let what: String
        let each: Double
        let count: Int
        var id: String { crop.id }
        var total: Double { each * Double(count) }
        var links: [(String, URL)] {
            let words = "\(crop.name.components(separatedBy: " (").first ?? crop.name) \(isPlants ? "plant" : "seeds")"
            let q = words.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? words
            return [("Lowe's", "https://www.lowes.com/search?searchTerm=\(q)"), ("Home Depot", "https://www.homedepot.com/s/\(q)"),
                    ("Amazon", "https://www.amazon.com/s?k=\(q)")].compactMap { n, u in URL(string: u).map { (n, $0) } }
        }
        let isPlants: Bool
    }

    /// Rough prices: a seed packet at a garden center runs about $2.75, a starter plant about $5, slips or sets about $6 a bundle.
    static func purchase(for crop: Crop, plants: Int) -> Purchase {
        switch crop.method {
        case .transplant:
            // A packet is far cheaper than plants, but only if there is time to raise them; offer the packet.
            return Purchase(crop: crop, what: "seed packet (or starter plants at about $5 each)", each: 2.75, count: 1, isPlants: false)
        case .vegetative:
            return Purchase(crop: crop, what: "bundle of slips, sets or cloves", each: 6, count: max(1, Int((Double(plants) / 25).rounded(.up))), isPlants: true)
        case .direct, .either:
            return Purchase(crop: crop, what: "seed packet", each: 2.75, count: 1, isPlants: false)
        }
    }

    static func plants(of crop: Crop, in sqFt: Double) -> Int {
        let each = pow(Double(crop.spacingIn) / 12, 2)
        return max(1, Int(sqFt / each))
    }
}

/// The plan Auto Create came up with, for you to change before it is planted.
struct AutoPlanSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let bed: GardenBed
    let seeds: [SeedPacket]
    let casters: [ShadeCaster]
    @State private var picks: [AutoPlanner.Pick] = []
    @State private var date = Date()
    @State private var ready = false
    @Query private var trays: [SeedTray]
    @Environment(WeatherService.self) private var weather

    private var site: AutoPlanner.Site { AutoPlanner.Site(bed: bed, seeds: seeds, casters: casters, trays: trays, forecast: weather.forecast, date: date) }
    private func count(of c: Crop) -> Int { chosen.filter { $0.cropID == c.id }.reduce(0) { $0 + $1.quantity } }
    private var haveSeedlings: [Crop] { planCrops.filter { c in trays.contains { $0.isGrowing && $0.cropID == c.id } } }
    private var haveSeed: [Crop] { planCrops.filter { c in !haveSeedlings.contains(c) && seeds.contains { $0.cropID == c.id && $0.quantity > 0 } } }
    private var toBuy: [AutoPlanner.Purchase] {
        planCrops.filter { !haveSeedlings.contains($0) && !haveSeed.contains($0) }.map { AutoPlanner.purchase(for: $0, plants: count(of: $0)) }
    }
    private var chosen: [AutoPlanner.Pick] { picks.filter { $0.crop != nil } }
    private var planCrops: [Crop] { var seen = Set<String>(); return chosen.compactMap(\.crop).filter { seen.insert($0.id).inserted } }
    private var month: Int { Calendar.current.component(.month, from: date) }
    private var cropChoices: [Crop] {
        CropDatabase.sorted.sorted { a, b in
            let pa = a.isPlantable(month: month), pb = b.isPlantable(month: month)
            return pa != pb ? pa : a.name < b.name
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Text(summary).font(.callout).fixedSize(horizontal: false, vertical: true)
                    if !chosen.isEmpty, chosen.allSatisfy({ p in p.crop.map { !AutoPlanner.judge($0, at: site).fitsSun } ?? true }) {
                        Label("Nothing that can be planted this month gets enough sun in this spot. These are the closest fits and will grow slowly. Moving \(bed.isTower ? "the tower" : "the bed") somewhere brighter, or waiting for longer days, would do more than any choice of crop.",
                              systemImage: "sun.min").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    }
                    DatePicker("Date planted", selection: $date, in: ...Date.now, displayedComponents: .date)
                } header: {
                    Text(bed.isTower ? "Auto Create Tower: \(bed.name)" : "Auto Create Bed: \(bed.name)")
                }
                if picks.isEmpty && ready {
                    Section { Text(bed.isTower ? "Every pocket is already planted." : "There is no free room in this bed. Mark a planting finished to make space.").foregroundStyle(.secondary) }
                } else if bed.isTower {
                    towerRows
                } else {
                    bedRows
                }
                if !planCrops.isEmpty { sourcing }
                if !planCrops.isEmpty {
                    Section("What you will be planting") {
                        ForEach(planCrops) { c in
                            let n = chosen.filter { $0.cropID == c.id }.reduce(0) { $0 + $1.quantity }
                            HStack {
                                Text("\(c.name) × \(n)").fontWeight(.medium)
                                TraitTags(traits: .of(c), compact: true)
                                Spacer()
                                Text("\(c.method.rawValue) · \(c.spacingIn)\" apart · \(c.daysToMaturity.lowerBound)–\(c.daysToMaturity.upperBound) days").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .safeAreaInset(edge: .bottom, spacing: 0) { EmptyView() }
            Divider()
            HStack {
                Button("Suggest Again") { picks = AutoPlanner.propose(for: site) }
                    .help("Throw away your changes and go back to Garden OS's picks")
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(chosen.isEmpty ? "Plant These" : "Plant These (\(chosen.reduce(0) { $0 + $1.quantity }))", action: plant)
                    .keyboardShortcut(.defaultAction).disabled(chosen.isEmpty)
                    .help("Record these as planted in \(bed.name)")
            }
            .padding(14)
        }
        .frame(minWidth: 640, idealWidth: 720, minHeight: 560, idealHeight: 720)
        .onAppear { if !ready { picks = AutoPlanner.propose(for: site); ready = true } }
    }

    private var summary: String {
        let m = Calendar.current.component(.month, from: date)
        let h = bed.sunZone?.hours(month: m) ?? SunExposure.monthlyModelHours(bed, month: m, frame: Home.frame, casters: casters)
        let sun = "\(h.formatted(.number.precision(.fractionLength(1)))) hours of sun a day this month"
        let room = bed.isTower ? "\(bed.freeSlots.count) empty pocket\(bed.freeSlots.count == 1 ? "" : "s")" : "about \(Int(site.freeSqFt)) sq ft free"
        return "This spot gets \(sun) and has \(room). Garden OS picked from everything it knows: what can be planted this month, the light here, the soil, the forecast, what grew here before, which neighbors get along, and above all the seedlings and seed you already have. Anything you would have to buy is listed with a rough price. Nothing is planted until you press Plant These: change any crop first."
    }

    /// Where each crop in the plan comes from: seedlings you started, seed in the vault, or the shop.
    @ViewBuilder private var sourcing: some View {
        Section {
            if !haveSeedlings.isEmpty {
                Label("From seedlings you started: \(haveSeedlings.map(\.name).formatted(.list(type: .and)))", systemImage: "leaf.fill").foregroundStyle(.green)
            }
            if !haveSeed.isEmpty {
                let names = haveSeed.map { c in
                    let v = seeds.first { $0.cropID == c.id && $0.quantity > 0 }?.variety ?? ""
                    return v.isEmpty ? c.name : "\(c.name) (\(v))"
                }
                Label("From your Seed Vault: \(names.formatted(.list(type: .and)))", systemImage: "archivebox.fill").foregroundStyle(.green)
            }
            if toBuy.isEmpty {
                Label("Nothing to buy. You have everything in this plan.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                ForEach(toBuy) { b in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Label("Buy: \(b.crop.name)", systemImage: "cart").fontWeight(.medium)
                            Spacer()
                            Text("about \(b.total.currency)").monospacedDigit()
                        }
                        Text("\(b.count) \(b.what), for \(count(of: b.crop)) plant\(count(of: b.crop) == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Text("Look for it at:").font(.caption).foregroundStyle(.secondary)
                            ForEach(b.links, id: \.0) { name, url in Link(name, destination: url).font(.caption) }
                        }
                    }
                }
                LabeledContent("To buy, in all") { Text("about \(toBuy.reduce(0) { $0 + $1.total }.currency)").monospacedDigit().fontWeight(.semibold) }
            }
        } header: {
            Text("What you have and what to buy")
        } footer: {
            if !toBuy.isEmpty {
                Text("Prices are rough guesses for a garden-center seed packet or bundle, not looked up today. The links open each shop's search for that crop.")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var towerRows: some View {
        ForEach(0..<bed.tiers, id: \.self) { tier in
            let rows = picks.indices.filter { (picks[$0].slot ?? -1) / bed.pockets == tier && picks[$0].slot != nil }
            if !rows.isEmpty {
                Section {
                    ForEach(rows, id: \.self) { i in
                        cropPicker("Pocket \((picks[i].slot ?? 0) % bed.pockets + 1)", i, allowEmpty: true)
                        reasons(i)
                    }
                } header: {
                    HStack {
                        Text(tier == 0 ? "Tier 1 (top)" : tier == bed.tiers - 1 ? "Tier \(tier + 1) (bottom)" : "Tier \(tier + 1)")
                        Spacer()
                        if rows.count > 1, let first = rows.first {
                            Button("Same on the Whole Tier") { for i in rows { picks[i].cropID = picks[first].cropID } }
                                .buttonStyle(.link).font(.caption).help("Use pocket \((picks[first].slot ?? 0) % bed.pockets + 1)'s crop for every empty pocket on this tier")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var bedRows: some View {
        Section {
            ForEach(picks.indices, id: \.self) { i in
                HStack {
                    cropPicker("Crop", i, allowEmpty: false).labelsHidden()
                    Stepper("\(picks[i].quantity) plant\(picks[i].quantity == 1 ? "" : "s")", value: $picks[i].quantity, in: 1...500).fixedSize()
                    Button { picks.remove(at: i) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Take this crop out of the plan").accessibilityLabel("Remove")
                }
                reasons(i)
            }
            Button { addCrop() } label: { Label("Add Another Crop", systemImage: "plus") }
        } header: {
            Text("Crops")
        } footer: {
            let used = chosen.reduce(0.0) { $0 + Double($1.quantity) * pow(Double($1.crop?.spacingIn ?? 12) / 12, 2) }
            Text("This plan uses about \(Int(used.rounded())) of the \(Int(site.freeSqFt)) sq ft that are free.\(used > site.freeSqFt + 0.5 ? " That is more than fits: lower a count or remove a crop." : "")")
                .foregroundStyle(used > site.freeSqFt + 0.5 ? .orange : .secondary)
        }
    }

    private func cropPicker(_ title: String, _ i: Int, allowEmpty: Bool) -> some View {
        Picker(title, selection: $picks[i].cropID) {
            if allowEmpty { Text("Leave empty").tag("") }
            ForEach(cropChoices) { c in
                Text(c.isPlantable(month: month) ? c.name : "\(c.name) (out of season)").tag(c.id)
            }
        }
    }

    @ViewBuilder private func reasons(_ i: Int) -> some View {
        if let c = picks[i].crop {
            let v = AutoPlanner.judge(c, at: site, mates: planCrops)
            VStack(alignment: .leading, spacing: 2) {
                if !v.good.isEmpty { Text(v.good.joined(separator: ". ") + ".").font(.caption).foregroundStyle(.secondary) }
                ForEach(v.warn, id: \.self) { Label($0, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func addCrop() {
        let s = site
        let next = CropDatabase.sorted.filter { c in c.isPlantable(month: s.month) && !planCrops.contains(c) }
            .map { ($0, AutoPlanner.judge($0, at: s, mates: planCrops)) }.sorted { $0.1.score > $1.1.score }.first?.0
        if let c = next ?? CropDatabase.sorted.first { picks.append(.init(cropID: c.id, quantity: AutoPlanner.plants(of: c, in: 4))) }
    }

    private func plant() {
        for pick in chosen {
            guard let c = pick.crop else { continue }
            let lot = seeds.first { $0.cropID == c.id && $0.quantity > 0 }
            let p = Planting(cropID: c.id, variety: lot?.variety ?? "", datePlanted: date, quantity: bed.isTower ? 1 : pick.quantity, bed: bed)
            context.insert(p)
            if bed.isTower { p.slot = pick.slot.flatMap { bed.planting(inSlot: $0) == nil ? $0 : nil } ?? bed.freeSlots.first }
            p.notes = "Suggested by Auto Create."
        }
        try? context.save()
        dismiss()
    }
}
