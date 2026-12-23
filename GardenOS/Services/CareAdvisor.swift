import Foundation
import SwiftData

/// Turns what you've logged into the next steps: when each crop and tree wants feeding, and what to do about a pest
/// you reported and when to look again.
@MainActor
enum CareAdvisor {
    struct Feeding {
        let firstDays: Int
        let everyDays: Int
        let what: String
    }

    /// How often a crop in a bed wants feeding in Florida sand, and with what. Nil means it doesn't need any.
    static func feeding(for crop: Crop) -> Feeding? {
        if crop.family == .legume { return nil }   // beans and peas feed themselves
        if ActionPlanner.heavyFeeders.contains(crop.id) {
            return Feeding(firstDays: 21, everyDays: 28,
                           what: "Heavy feeder in sandy soil: scratch a band of balanced organic fertilizer (5-5-5 or so, about 1 cup per 10 ft of row) or blood or feather meal beside the plants, then water it in.")
        }
        switch crop.family {
        case .umbellifer, .amaranth, .allium, .brassica:
            return Feeding(firstDays: 28, everyDays: 35, what: "A light side-dressing of balanced organic fertilizer (about ½ cup per 10 ft of row), watered in.")
        case .mint, .aster, .other:
            return Feeding(firstDays: 35, everyDays: 60, what: "Herbs and flowers want little: a handful of compost or a weak fish-emulsion drink is plenty.")
        default:
            return Feeding(firstDays: 28, everyDays: 42, what: "A light side-dressing of balanced organic fertilizer, watered in.")
        }
    }

    struct PlantFeeding {
        let months: [Int]
        let what: String
    }

    /// Which months a tree or shrub gets fed, and what with. Nil means leave it alone.
    static func feeding(for plant: YardPlant) -> PlantFeeding? {
        guard let c = plant.catalog, c.id != "other" else {
            return PlantFeeding(months: [3, 6, 9], what: "a slow-release shrub and tree fertilizer, spread to the drip line and watered in")
        }
        switch c.group {
        case .citrus:
            return PlantFeeding(months: [2, 5, 8], what: "citrus fertilizer (8-3-9 with minors), about 1 lb per inch of trunk width, spread from a foot off the trunk out to the drip line and watered in")
        case .fruit:
            return PlantFeeding(months: [2, 6, 10], what: "a fruit-tree fertilizer with minors, spread to the drip line and watered in")
        case .berry:
            return c.id == "blueberry"
                ? PlantFeeding(months: [2, 4, 6, 8], what: "an acid (azalea and camellia) fertilizer, a small handful at a time; blueberries burn easily")
                : PlantFeeding(months: [3, 6], what: "a balanced organic fertilizer along the row, watered in")
        case .palm:
            return PlantFeeding(months: [3, 6, 9, 11], what: "palm fertilizer (8-2-12 with magnesium and manganese) under the whole canopy; it stops the frizzled yellow fronds")
        case .hedge, .flowering:
            return PlantFeeding(months: [3, 6, 9], what: "a slow-release shrub fertilizer along the planting, watered in")
        case .tropical:
            return PlantFeeding(months: [3, 6, 9], what: "a slow-release palm or tropical fertilizer (8-2-12 with magnesium), a light handful around each clump, watered in")
        case .fern:
            return PlantFeeding(months: [4, 8], what: "a light sprinkle of slow-release fertilizer or a weak fish-emulsion drink; ferns burn easily")
        case .ground:
            return PlantFeeding(months: [3, 9], what: "a light sprinkle of slow-release fertilizer over the planting, watered in")
        case .succulent:
            return plant.kind == .groundcover || plant.kind == .shrub
                ? PlantFeeding(months: [4], what: "a light sprinkle of slow-release fertilizer once a year; too much makes it soft and floppy")
                : PlantFeeding(months: [3, 6, 9], what: "palm fertilizer (8-2-12 with magnesium and manganese), a light handful, watered in")
        case .shade:
            return PlantFeeding(months: [3], what: "a slow-release tree fertilizer while it's young; established shade trees need none")
        case .native:
            return nil
        }
    }

    /// A string that stays the same for the same plant, for to-do ids.
    /// Uses the id shared with Home Assistant when there is one, so a to-do ticked on the phone is ticked here too.
    static func key(_ plant: YardPlant) -> String { plant.syncID.map { "plant-\($0)" } ?? "plant-\(plant.name)-\(plant.createdAt.timeIntervalSince1970)" }

    static func daysAgo(_ d: Date, _ now: Date) -> String {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: d), to: Calendar.current.startOfDay(for: now)).day ?? 0
        return days <= 0 ? "today" : days == 1 ? "yesterday" : "\(days) days ago"
    }

    private static func sameTarget(_ a: CareEvent, _ b: CareEvent) -> Bool {
        a.plant?.persistentModelID == b.plant?.persistentModelID && a.bed?.persistentModelID == b.bed?.persistentModelID
            && a.planting?.persistentModelID == b.planting?.persistentModelID
    }

    /// The to-dos that come out of the care log: feedings due and pests to deal with.
    static func actions(_ i: ActionInputs, now: Date) -> [ActionItem] {
        var out: [ActionItem] = []
        let cal = Calendar.current
        let fed = i.care.filter { $0.kind == .fed }

        // Crops in beds: first feed a few weeks after planting, then on a cycle. A feeding logged for the whole bed counts.
        for p in i.plantings where p.isActive {
            guard let crop = p.crop, let bed = p.bed, let f = feeding(for: crop) else { continue }
            let last = fed.filter { $0.planting?.persistentModelID == p.persistentModelID || ($0.planting == nil && $0.bed?.persistentModelID == bed.persistentModelID) }
                .map(\.date).max()
            guard let due = cal.date(byAdding: .day, value: last == nil ? f.firstDays : f.everyDays, to: last ?? p.datePlanted), now >= due else { continue }
            // Not worth feeding in its last two weeks.
            if last != nil, let end = p.expectedHarvest, let lastFeedDay = cal.date(byAdding: .day, value: -14, to: end), now > lastFeedDay { continue }
            out.append(.init(id: "feed-\(p.stableKey(noBed: "bed"))-\(ActionPlanner.stamp("yyyy-MM-dd", due))", phase: .upkeep,
                             title: "Feed the \(crop.name.lowercased()) in \(bed.name)",
                             detail: f.what + (last.map { " Last fed \(daysAgo($0, now))." } ?? " Day \(p.daysSincePlanting) since planting: its first feed."),
                             section: .beds, effect: .logCare(kind: .fed, bed: bed.persistentModelID, planting: p.persistentModelID, plant: nil, pestID: nil)))
        }

        // Trees and shrubs: feeding months by kind, once per month.
        let month = cal.component(.month, from: now)
        let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
        for plant in i.yardPlants where plant.isActive {
            guard let f = feeding(for: plant), f.months.contains(month) else { continue }
            if fed.contains(where: { $0.plant?.persistentModelID == plant.persistentModelID && $0.date >= monthStart }) { continue }
            out.append(.init(id: "feed-\(key(plant))-\(ActionPlanner.stamp("yyyy-MM", now))", phase: .upkeep,
                             title: "Feed the \(plant.displayName)",
                             detail: "\(cal.monthSymbols[month - 1]) is a feeding month for it: \(f.what).",
                             section: .yard3D, effect: .logCare(kind: .fed, bed: nil, planting: nil, plant: plant.persistentModelID, pestID: nil)))
        }

        // Pests you reported: what to do, then a look back a few days later.
        for e in i.care where e.kind == .pest && now.timeIntervalSince(e.date) < 21 * 86400 {
            guard let pest = e.pest else { continue }
            let later = i.care.filter { $0.date > e.date && sameTarget($0, e) }
            let treated = later.first { $0.kind == .treated && $0.pestID == pest.id }
            let stamp = ActionPlanner.stamp("yyyy-MM-dd", e.date)
            let days = cal.dateComponents([.day], from: e.date, to: now).day ?? 0
            if treated == nil {
                let sentence: (String) -> String = { $0.hasSuffix(".") ? $0 : $0 + "." }
                let steps = (Array(pest.mechanical.prefix(2)) + pest.biological.prefix(1).map { "Helpers: \($0)" }).map(sentence).joined(separator: " ")
                let spray = pest.organic.first.map { " If that isn't enough: \($0.product), \($0.note.lowercased())." } ?? ""
                out.append(.init(id: "treat-\(pest.id)-\(e.targetKey)-\(stamp)", phase: days <= 3 ? .today : .upkeep,
                                 title: "Deal with \(pest.name.lowercased()) on \(e.targetName)",
                                 detail: "You spotted it \(daysAgo(e.date, now)). \(steps)\(spray)",
                                 section: .pests, effect: .logCare(kind: .treated, bed: e.bed?.persistentModelID, planting: e.planting?.persistentModelID,
                                                                   plant: e.plant?.persistentModelID, pestID: pest.id)))
            } else if let t = treated, (cal.dateComponents([.day], from: t.date, to: now).day ?? 0) >= 5,
                      !later.contains(where: { $0.date > t.date && ($0.kind == .pest || $0.kind == .growth) }) {
                out.append(.init(id: "recheck-\(pest.id)-\(e.targetKey)-\(stamp)", phase: .upkeep,
                                 title: "Check \(e.targetName) again for \(pest.name.lowercased())",
                                 detail: "Treated \(daysAgo(t.date, now)). Look under the leaves and log what you find, so Garden OS knows whether it worked.",
                                 section: .beds))
            }
        }
        return out
    }
}
