import SwiftUI
import SwiftData

/// "Good to plant now": seedlings that are ready to go out and starter plants worth buying, each matched to the bed that suits it best.
@MainActor
enum PlantNow {
    struct Place: Identifiable {
        let bed: GardenBed
        let verdict: AutoPlanner.Verdict
        var id: PersistentIdentifier { bed.persistentModelID }
    }

    struct Idea: Identifiable {
        let crop: Crop
        /// Seedlings or rooted cuttings of your own that are ready; nil means a plant from the store.
        let tray: SeedTray?
        /// Beds with room for it, best first. The first is the one suggested.
        let places: [Place]
        var id: String { crop.id + (tray.map { "\($0.persistentModelID.hashValue)" } ?? "") }
        var best: Place? { places.first }

        /// Why now, and why there, in short plain lines.
        var reasons: [String] {
            var out = ["In season: \(crop.name.components(separatedBy: " (").first ?? crop.name) is planted here in \(crop.plantMonthsText)"]
            if let v = best?.verdict {
                out += v.good.filter { !$0.hasPrefix("You ") }
                out += v.warn
            }
            return out
        }
    }

    private static func hasRoom(_ bed: GardenBed, for crop: Crop, site: AutoPlanner.Site) -> Bool {
        if bed.isTower { return !bed.freeSlots.isEmpty && crop.spacingIn <= 18 }
        return site.freeSqFt >= pow(Double(crop.spacingIn) / 12, 2)
    }

    /// Your own ready seedlings first, then up to `storeCount` plants worth buying.
    static func ideas(beds: [GardenBed], seeds: [SeedPacket], trays: [SeedTray], casters: [ShadeCaster],
                      forecast: [DailyWeather], date: Date = .now, storeCount: Int = 5) -> [Idea] {
        let month = Calendar.current.component(.month, from: date)
        let sites = beds.map { AutoPlanner.Site(bed: $0, seeds: seeds, casters: casters, trays: trays, forecast: forecast, date: date) }
        func places(for crop: Crop) -> [Place] {
            var out: [Place] = []
            for site in sites where hasRoom(site.bed, for: crop, site: site) {
                let v = AutoPlanner.judge(crop, at: site)
                if v.fitsSun && !v.warn.contains(where: { $0.hasPrefix("Keep apart") }) { out.append(Place(bed: site.bed, verdict: v)) }
            }
            out.sort { a, b in a.verdict.score != b.verdict.score ? a.verdict.score > b.verdict.score : a.bed.name < b.bed.name }
            return out
        }
        let ready = trays.filter { $0.isGrowing && $0.readyToHarden }.sorted { $0.dateSown < $1.dateSown }
        var out: [Idea] = ready.compactMap { t in t.crop.map { Idea(crop: $0, tray: t, places: places(for: $0)) } }
        let mine = Set(ready.map(\.cropID))
        var store: [Idea] = []
        for c in CropDatabase.sorted where PlantingAdvisor.gardenCenterCrops.contains(c.id) && c.isPlantable(month: month) && !mine.contains(c.id) {
            let idea = Idea(crop: c, tray: nil, places: places(for: c))
            if idea.best != nil { store.append(idea) }
        }
        store.sort { a, b in
            let x: Double = a.best?.verdict.score ?? 0, y: Double = b.best?.verdict.score ?? 0
            return x != y ? x > y : a.crop.name < b.crop.name
        }
        out += store.prefix(storeCount)
        return out
    }
}

/// One suggestion: what, from where, why, and the bed it should live in. One click chooses the bed; "Plant" on the next screen finishes.
struct PlantNowRow: View {
    let idea: PlantNow.Idea
    /// Called with the bed to plant in, or nil to pick a spot in the 3D Yard.
    let choose: (GardenBed?) -> Void
    @Environment(\.openURL) private var openURL

    private var source: String {
        if let t = idea.tray {
            let what = t.isPotted ? (t.count == 1 ? "potted plant" : "potted plants") : t.isCutting ? (t.count == 1 ? "rooted cutting" : "rooted cuttings") : (t.count == 1 ? "seedling" : "seedlings")
            if t.isPotted { return "Your own: \(t.count) \(what) from the store, ready to plant" }
            return "Your own: \(t.count) \(what) started \(t.place.short), \(t.daysOld) days old\(t.readyToPlantOut ? ", ready to plant out" : ", nearly ready (start toughening them up outside)")"
        }
        return "From the store: a starter plant, about $5"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: idea.tray == nil ? "cart" : "leaf.fill").foregroundStyle(idea.tray == nil ? Color.orange : Color.green).accessibilityHidden(true)
                Text(idea.crop.name).font(.headline)
                TraitTags(traits: .of(idea.crop), compact: true)
                Spacer()
            }
            HStack(spacing: 6) {
                Text(source).font(.callout)
                if idea.tray == nil {
                    ForEach(PlantingAdvisor.storeLinks(for: idea.crop)) { link in
                        Button(link.name) { openURL(link.url) }.buttonStyle(.link).font(.callout)
                            .help("Search \(link.name) for \(idea.crop.name.lowercased()) plants. Garden OS can't see what is in stock.")
                    }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Why now").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(idea.reasons, id: \.self) { r in
                    Text("• \(r)").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let best = idea.best {
                Text("Best place: \(best.bed.name)\(best.bed.isTower ? " (planter tower)" : "")").font(.callout.weight(.semibold))
            } else {
                Text("None of your beds has both the room and the sun for it right now. Pick a spot in the 3D Yard and Garden OS judges it.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                if let best = idea.best {
                    Button("Plant in \(best.bed.name)") { choose(best.bed) }
                        .buttonStyle(.borderedProminent)
                        .help("Choose \(best.bed.name) as its home. The next screen has the Plant button.")
                    if idea.places.count > 1 {
                        Menu("Somewhere Else") {
                            ForEach(idea.places.dropFirst()) { p in
                                Button("\(p.bed.name)\(p.verdict.warn.isEmpty ? "" : " (\(p.verdict.warn[0].lowercased()))")") { choose(p.bed) }
                            }
                            Divider()
                            Button("Pick a Spot in the 3D Yard…") { choose(nil) }
                        }
                        .fixedSize()
                        .help("Other beds with the room and the sun for it, next best first")
                    } else {
                        Button("Pick a Spot in the 3D Yard…") { choose(nil) }
                    }
                } else {
                    Button("Pick a Spot in the 3D Yard…") { choose(nil) }
                }
                Spacer()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: Theme.shape)
        .overlay(Theme.shape.strokeBorder(.separator.opacity(0.35), lineWidth: 0.5))
    }
}
