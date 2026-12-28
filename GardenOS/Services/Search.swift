import Foundation
import SwiftData

/// A place in the app a search result (or a link) can open: a whole screen, or one thing on a screen.
enum Destination: Hashable {
    case screen(AppSection)
    case pest(String)
    case critter(String)
    /// A lesson in Learn, by its id. A crop's lesson is "crop-" plus the crop's id.
    case lesson(String)
    case glossary(String)
    case seed(PersistentIdentifier)
    case bed(PersistentIdentifier)
    /// A tree, shrub or hedge on record, opened in Beds & Plantings.
    case plant(PersistentIdentifier)
    /// The same plant, shown where it stands in the 3D Yard.
    case plantInYard(PersistentIdentifier)
    case zone(PersistentIdentifier)
    case todo(String)
    case expense(PersistentIdentifier)
    case settings

    var section: AppSection? {
        switch self {
        case .screen(let s): s
        case .pest: .pests
        case .critter: .critters
        case .lesson, .glossary: .learn
        case .seed: .seeds
        case .bed, .plant: .beds
        case .plantInYard: .yard3D
        case .zone: .zones
        case .todo: .next
        case .expense: .expenses
        case .settings: nil
        }
    }
}

/// One thing search can find.
struct SearchItem: Identifiable {
    enum Kind: Int, CaseIterable {
        case pest, critter, crop, seed, planting, bed, plant, zone, todo, lesson, glossary, soil, expense, screen

        var title: String {
            switch self {
            case .pest: "Pests and diseases"
            case .critter: "Wildlife"
            case .crop: "Crop guides"
            case .seed: "Your seeds"
            case .planting: "Growing now"
            case .bed: "Your beds"
            case .plant: "Your trees and shrubs"
            case .zone: "Your sun zones"
            case .todo: "To-dos"
            case .lesson: "Lessons"
            case .glossary: "Glossary"
            case .soil: "Soil and compost"
            case .expense: "Expenses"
            case .screen: "Screens"
            }
        }
    }

    let id: String
    let kind: Kind
    let title: String
    /// One line under the title saying what opening it shows.
    let subtitle: String
    let symbol: String
    let destination: Destination
    /// The full text behind the item, shown as a snippet when the match is in here and not in the title.
    let body: String
    fileprivate let titleKey: String
    fileprivate let wordsKey: String
    fileprivate let bodyKey: String

    /// `words` are extra terms the item should be found by; `body` is its longer text.
    init(id: String, kind: Kind, title: String, subtitle: String, symbol: String, destination: Destination, words: String = "", body: String = "") {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.destination = destination
        self.body = body.replacingOccurrences(of: "**", with: "")
        titleKey = Search.fold(title)
        wordsKey = Search.fold(words)
        bodyKey = Search.fold(self.body)
    }
}

struct SearchHit: Identifiable {
    let item: SearchItem
    let score: Int
    /// The line shown under the title: the item's own subtitle, or the passage that matched.
    let detail: String
    var id: String { item.id }
}

struct SearchGroup: Identifiable {
    let kind: SearchItem.Kind
    let hits: [SearchHit]
    /// How many more matched than are listed.
    let more: Int
    var id: Int { kind.rawValue }
}

/// Finds things across the whole app: the built-in guides plus whatever is in the garden.
enum Search {
    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }

    /// The words of a query, each with the spellings to try ("aphids" also tries "aphid").
    static func terms(_ query: String) -> [[String]] {
        fold(query).split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 2 }.map { w in
            var forms = [w]
            if w.count > 4, w.hasSuffix("ies") { forms.append(String(w.dropLast(3)) + "y") }
            if w.count > 4, w.hasSuffix("oes") { forms.append(String(w.dropLast(2))) }
            if w.count > 3, w.hasSuffix("s"), !w.hasSuffix("ss") { forms.append(String(w.dropLast())) }
            return forms
        }
    }

    /// How a word turns up in a piece of text: as a whole word, at the start of a word, or only inside one.
    private enum Found: Int { case no, inside, wordStart, wholeWord }

    private static func find(_ needle: String, in hay: String) -> Found {
        var best = Found.no
        var from = hay.startIndex
        while let r = hay.range(of: needle, range: from..<hay.endIndex) {
            let startsWord = r.lowerBound == hay.startIndex || !(hay[hay.index(before: r.lowerBound)].isLetter || hay[hay.index(before: r.lowerBound)].isNumber)
            let endsWord = r.upperBound == hay.endIndex || !(hay[r.upperBound].isLetter || hay[r.upperBound].isNumber)
            let found: Found = startsWord ? (endsWord ? .wholeWord : .wordStart) : .inside
            if found.rawValue > best.rawValue { best = found }
            if best == .wholeWord { break }
            from = r.upperBound
        }
        return best
    }

    /// Points for one query word against one item, and whether it was only found in the long text.
    private static func score(_ forms: [String], _ item: SearchItem) -> (points: Int, bodyOnly: String?) {
        var best = 0
        var inBody: String?
        for f in forms {
            switch find(f, in: item.titleKey) {
            case .wholeWord: best = max(best, 100)
            case .wordStart: best = max(best, 90)
            case .inside: if f.count >= 3 { best = max(best, 60) }
            case .no: break
            }
            switch find(f, in: item.wordsKey) {
            case .wholeWord, .wordStart: best = max(best, 45)
            case .inside: if f.count >= 4 { best = max(best, 30) }
            case .no: break
            }
            if best < 20 {
                switch find(f, in: item.bodyKey) {
                case .wholeWord, .wordStart: best = 20; inBody = f
                case .inside: if f.count >= 4, best < 10 { best = 10; inBody = f }
                case .no: break
                }
            }
        }
        return (best, best <= 20 ? inBody : nil)
    }

    /// A short passage around where a word appears.
    private static func snippet(_ word: String, in text: String) -> String? {
        guard let r = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) else { return nil }
        var start = text.index(r.lowerBound, offsetBy: -40, limitedBy: text.startIndex) ?? text.startIndex
        // Back up to the start of a word so the passage doesn't open mid-word.
        while start > text.startIndex, !text[text.index(before: start)].isWhitespace { start = text.index(before: start) }
        let end = text.index(start, offsetBy: 130, limitedBy: text.endIndex) ?? text.endIndex
        let passage = text[start..<end].replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return (start > text.startIndex ? "…" : "") + passage + (end < text.endIndex ? "…" : "")
    }

    /// Everything matching every word of the query, grouped by kind with the closest group first.
    static func results(_ query: String, in items: [SearchItem]) -> [SearchGroup] {
        let terms = terms(query)
        guard !terms.isEmpty else { return [] }
        var hits: [SearchHit] = []
        for item in items {
            var total = 0
            var passage: String?
            var matchedAll = true
            for forms in terms {
                let s = score(forms, item)
                if s.points == 0 { matchedAll = false; break }
                total += s.points
                if passage == nil, let w = s.bodyOnly { passage = snippet(w, in: item.body) }
            }
            guard matchedAll else { continue }
            hits.append(SearchHit(item: item, score: total, detail: passage ?? item.subtitle))
        }
        let byKind = Dictionary(grouping: hits, by: \.item.kind)
        let limit = byKind.count == 1 ? 10 : 4
        return byKind.map { kind, found -> SearchGroup in
            let sorted = found.sorted { ($1.score, $0.item.title) < ($0.score, $1.item.title) }
            return SearchGroup(kind: kind, hits: Array(sorted.prefix(limit)), more: max(0, sorted.count - limit))
        }
        .sorted { (($1.hits.first?.score ?? 0), $0.kind.rawValue) < (($0.hits.first?.score ?? 0), $1.kind.rawValue) }
    }

    // MARK: What's built in

    /// The guides that ship with Garden OS: pests, wildlife, crops, lessons, the glossary and every screen.
    static let builtIn: [SearchItem] = {
        var out: [SearchItem] = []
        for p in PestDatabase.all {
            let sprays = (p.organic + p.conventional).map { "\($0.product): \($0.note)" }
            out.append(SearchItem(id: "pest-\(p.id)", kind: .pest, title: p.name, subtitle: "\(p.kind.rawValue) · what to look for and what to do about it",
                                  symbol: p.kind == .disease ? "allergens" : "ant.fill", destination: .pest(p.id),
                                  words: ([p.kind.rawValue, "pest", "bug"] + p.crops.map(\.name)).joined(separator: " "),
                                  body: ([p.signs] + p.prevention + p.mechanical + p.biological + sprays).joined(separator: ". ")))
        }
        for c in PestDatabase.critters {
            out.append(SearchItem(id: "critter-\(c.id)", kind: .critter, title: c.name, subtitle: "Wildlife · the signs, and how to keep it out",
                                  symbol: "pawprint.fill", destination: .critter(c.id), words: "wildlife animal rodent",
                                  body: ([c.targets, c.signs] + c.exclusion + c.habitat + c.control + c.avoid).joined(separator: ". ")))
        }
        for c in CropDatabase.sorted {
            out.append(SearchItem(id: "crop-\(c.id)", kind: .crop, title: c.name, subtitle: "Crop guide · plant \(c.plantMonthsText)",
                                  symbol: "leaf.fill", destination: .lesson("crop-\(c.id)"),
                                  words: "\(c.family.rawValue) \(c.season.rawValue) crop vegetable", body: c.tip))
        }
        for a in Education.guide + Education.fundamentals {
            out.append(SearchItem(id: "lesson-\(a.id)", kind: .lesson, title: a.title, subtitle: "Lesson · \(a.summary)", symbol: a.symbol,
                                  destination: .lesson(a.id), words: a.summary, body: a.searchText))
        }
        for g in Education.glossary {
            out.append(SearchItem(id: "glossary-\(g.term)", kind: .glossary, title: g.term, subtitle: g.meaning, symbol: "character.book.closed",
                                  destination: .glossary(g.term), body: g.meaning))
        }
        for s in AppSection.allCases {
            let place = s.tab.sections.count > 1 ? "\(s.tab.rawValue) → \(s.tabTitle)" : s.tab.rawValue
            out.append(SearchItem(id: "screen-\(s.rawValue)", kind: .screen, title: s.rawValue, subtitle: "\(place) · \(s.searchSummary)",
                                  symbol: s.symbol, destination: .screen(s), words: "\(s.tabTitle) \(s.searchWords)",
                                  body: s == .sprays ? PestDatabase.sprayRules.joined(separator: " ") : ""))
        }
        out.append(SearchItem(id: "settings", kind: .screen, title: "Settings", subtitle: "Your address, and the connections to Claude and Home Assistant",
                              symbol: "gearshape", destination: .settings, words: "preferences address location claude phone home assistant connection"))
        return out
    }()

    // MARK: What's in the garden

    /// The user's own records. To-dos are passed in already worked out, with finished ones left off.
    @MainActor static func garden(beds: [GardenBed], seeds: [SeedPacket], zones: [SunZone], soils: [SoilProfile], compost: [CompostBatch],
                                  expenses: [Expense], todos: [ActionItem], plants: [YardPlant] = []) -> [SearchItem] {
        var out: [SearchItem] = []
        let day = Date.FormatStyle(date: .abbreviated, time: .omitted)
        for (n, s) in seeds.enumerated() {
            out.append(SearchItem(id: "seed-\(n)", kind: .seed, title: s.variety.isEmpty ? s.displayName : "\(s.displayName): \(s.variety)",
                                  subtitle: "In your Seed Vault · \(s.unit.amount(s.quantity)), packed \(String(s.packedForYear)) · \(s.viability.rawValue)",
                                  symbol: "archivebox.fill", destination: .seed(s.persistentModelID),
                                  words: "seed packet \(s.source) \(s.storageLocation)", body: s.notes))
        }
        for (n, b) in beds.enumerated() {
            let growing = b.activePlantings.compactMap { $0.crop?.name }
            let zone = b.sunZone.map { " · in “\($0.name)”" } ?? ""
            out.append(SearchItem(id: "bed-\(n)", kind: .bed, title: b.name,
                                  subtitle: "Bed · \(Int(b.widthFt)) × \(Int(b.lengthFt)) ft\(zone) · " + (growing.isEmpty ? "nothing growing" : growing.joined(separator: ", ")),
                                  symbol: "square.grid.2x2.fill", destination: .bed(b.persistentModelID), words: "bed \(b.sunZone?.name ?? "")", body: b.notes))
            for (k, p) in b.activePlantings.enumerated() {
                let name = p.crop?.name ?? p.cropID
                out.append(SearchItem(id: "planting-\(n)-\(k)", kind: .planting, title: "\(name) in \(b.name)",
                                      subtitle: "Growing now · planted \(p.datePlanted.formatted(day))" + (p.variety.isEmpty ? "" : " · \(p.variety)"),
                                      symbol: "leaf.fill", destination: .bed(b.persistentModelID), words: "planting growing \(p.variety)", body: p.notes))
            }
        }
        for (n, p) in plants.enumerated() {
            let listed = p.catalog.map { $0.name == p.name ? "" : " · \($0.name)" } ?? ""
            let size = "\(p.heightFt.formatted(.number.precision(.fractionLength(0...1)))) ft tall"
            let last = p.careEvents.map(\.date).max().map { " · last update \($0.formatted(day))" } ?? ""
            out.append(SearchItem(id: "plant-\(n)", kind: .plant, title: p.displayName,
                                  subtitle: "\(p.kind.shortLabel)\(listed) · \(size)" + (p.isActive ? last : " · removed"),
                                  symbol: p.kind.symbol, destination: .plant(p.persistentModelID),
                                  words: "plant tree shrub hedge bush landscape \(p.kind.label) \(p.catalog?.name ?? "") \(p.catalog?.aka ?? "") \(p.catalog?.group.rawValue ?? "") \(p.variety)",
                                  body: ([p.notes, p.catalog?.tip ?? ""] + p.careEvents.map(\.summary)).joined(separator: ". ")))
        }
        for (n, z) in zones.enumerated() {
            out.append(SearchItem(id: "zone-\(n)", kind: .zone, title: z.name, subtitle: "Sun zone · \(z.area) · \(z.sunThisMonth())",
                                  symbol: "sun.max.fill", destination: .zone(z.persistentModelID), words: "sun zone measured \(z.area)", body: z.notes))
        }
        for t in todos {
            out.append(SearchItem(id: "todo-\(t.id)", kind: .todo, title: t.title, subtitle: "To-do · \(t.detail)", symbol: "checklist",
                                  destination: .todo(t.id), words: "to-do todo task \(t.due ?? "")", body: t.detail))
        }
        for (n, s) in soils.enumerated() {
            out.append(SearchItem(id: "soil-\(n)", kind: .soil, title: s.name,
                                  subtitle: "Soil · pH \(s.pH.oneDecimal) · \(s.organicMatterPct.oneDecimal)% organic matter",
                                  symbol: "mountain.2.fill", destination: .screen(.soil), words: "soil \(s.supplier)", body: s.notes))
        }
        for (n, c) in compost.enumerated() {
            out.append(SearchItem(id: "compost-\(n)", kind: .soil, title: c.name, subtitle: "Compost · \(c.status.label) · \(c.method.label)",
                                  symbol: "arrow.3.trianglepath", destination: .screen(.compost), words: "compost pile \(c.ingredients)", body: c.notes))
        }
        for (n, e) in expenses.enumerated() {
            let cost = e.amount.formatted(.currency(code: "USD"))
            out.append(SearchItem(id: "expense-\(n)", kind: .expense, title: e.item.isEmpty ? e.category.label : e.item,
                                  subtitle: "Expense · \(cost) · \(e.date.formatted(day))" + (e.vendor.isEmpty ? "" : " · \(e.vendor)"),
                                  symbol: "list.bullet.rectangle", destination: .expense(e.persistentModelID),
                                  words: "expense bought \(e.vendor) \(e.category.label)", body: e.notes))
        }
        return out
    }
}

extension AppSection {
    /// What the screen is for, in a few words, for the search results.
    var searchSummary: String {
        switch self {
        case .setup: "the walk-through that asks what Garden OS needs to know"
        case .dashboard: "today's weather, alerts and what needs doing"
        case .next: "everything to do, in the order to do it"
        case .yard3D: "your scanned yard: drag beds and sun zones into place"
        case .map: "the satellite map with shade from the house, fences and trees"
        case .zones: "spots where you measured the hours of sun"
        case .beds: "each bed with its plantings and harvests, and your trees and shrubs"
        case .planner: "crops in their planting window, best fits first"
        case .calendar: "the months each crop can be planted"
        case .water: "rain against what each bed needs"
        case .seeds: "the seed you own and whether it will still sprout"
        case .seedlings: "seeds you have sown in pots: when they will sprout, watering, and when they need bigger pots"
        case .soil: "soil tests and what to add"
        case .compost: "your compost piles and how they're doing"
        case .pests: "what to look for and what to do, gentlest fix first"
        case .critters: "rats, squirrels, rabbits and other animals"
        case .sprays: "the rules to follow before any spray"
        case .almanac: "Moon phases, frost dates and the Almanac's forecasts"
        case .finance: "what the garden cost and what it gave back"
        case .expenses: "everything you've bought for the garden"
        case .cropValues: "what each crop is worth per pound"
        case .learn: "guides for your crops and for Garden OS"
        }
    }

    /// Other words someone might type when looking for this screen.
    var searchWords: String {
        switch self {
        case .setup: "onboarding guided setup walk-through questions getting started"
        case .dashboard: "overview summary weather forecast alerts home dashboard"
        case .next: "to-do todo tasks actions checklist next steps"
        case .yard3D: "3d yard scan lidar model arrange drag move bed"
        case .map: "sun map satellite shade shadow trees house fence trace best spots"
        case .zones: "sun zones measured hours light shade side yard"
        case .beds: "beds plantings harvest rotation raised bed trees shrubs hedges plants"
        case .planner: "what to plant now recommendations suggestions sow"
        case .calendar: "planting calendar months windows schedule when"
        case .water: "water watering irrigation rain rainfall gauge sprinkler drip mist hose"
        case .seeds: "seed vault seeds packets sprout germination storage"
        case .seedlings: "seedlings sprout sprouting germination countdown starter pots cells trays seed starting potting up water"
        case .soil: "soil test ph sand organic matter fertilizer nutrients nitrogen lime amendment"
        case .compost: "compost pile bin browns greens turning mulch"
        case .pests: "pests disease insects bugs fungus"
        case .critters: "rodents wildlife rats mice squirrels rabbits animals raccoon armadillo"
        case .sprays: "spray safety pesticide insecticide fungicide label bees organic chemical"
        case .almanac: "almanac moon phases frost dates farmer's forecast"
        case .finance: "finances money cost return spent savings harvest value budget"
        case .expenses: "expenses receipts purchases spending bought"
        case .cropValues: "crop values prices per pound worth"
        case .learn: "education guides lessons help glossary learn how to"
        }
    }
}
