import Foundation
import SwiftData

/// Where seeds are being started under cover.
enum StartPlace: String, CaseIterable, Identifiable {
    case house, shed, porch, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .house: "Inside the house"
        case .shed: "In the shed"
        case .porch: "On a porch or lanai"
        case .other: "Somewhere else under cover"
        }
    }
    var short: String {
        switch self {
        case .house: "in the house"
        case .shed: "in the shed"
        case .porch: "on the porch"
        case .other: "under cover"
        }
    }
    /// What to watch for in that place.
    var tip: String {
        switch self {
        case .house: "A sunny window is rarely enough: seedlings stretch thin and fall over. Put a shop light or grow light 2 to 4 inches above them for 14 to 16 hours a day."
        case .shed: "A shed has no light and swings hot and cold. Hang a shop light or grow light 2 to 4 inches above the trays for 14 to 16 hours a day, and check the temperature: below 55°F or above 90°F little will sprout."
        case .porch: "Bright shade is fine until they sprout, then give them morning sun. Bring the trays in when a night below 45°F is forecast, and keep them off the ground away from snails."
        case .other: "They need warmth to sprout and strong light as soon as they are up: a shop light 2 to 4 inches above the trays, or morning sun."
        }
    }
}

/// How a tray was started: from seed, or from a piece of a living plant.
enum StartKind: String, CaseIterable, Identifiable {
    case seed, stem, leaf, division, potted
    var id: String { rawValue }
    var label: String {
        switch self {
        case .seed: "Seed"
        case .stem: "Stem cutting"
        case .leaf: "Leaf cutting"
        case .division: "Division (a piece with roots)"
        case .potted: "Potted plant from the store"
        }
    }
    /// "stem cuttings", "divisions"…
    var plural: String {
        switch self {
        case .seed: "seedlings"
        case .stem: "stem cuttings"
        case .leaf: "leaf cuttings"
        case .division: "divisions"
        case .potted: "potted plants"
        }
    }
}

/// What is known about rooting each crop from a cutting.
enum CuttingNotes {
    static func note(for cropID: String, kind: StartKind) -> String {
        if kind == .potted { return "It already has a full set of roots, so it can go in the ground any day. Until then keep it in its pot in the sun it will get once planted, and water whenever the top inch of the mix is dry: a pot dries out much faster than the ground." }
        if kind == .division { return "A division already has roots, so it settles quickly. Keep it shaded and damp for the first week." }
        if let n = notes[cropID] { return n }
        if taproot.contains(cropID) {
            return "This crop grows from a single deep root and almost never roots from a cut stem or leaf. Give it three weeks; if nothing shows, start it from seed instead."
        }
        return "Take a 3 to 5 inch piece of soft new growth, strip the lower leaves, and stand it in water or damp potting mix. Most soft-stemmed plants root in 2 to 4 weeks."
    }
    static let taproot: Set<String> = ["cilantro", "dill", "carrot", "beet", "radish", "turnip", "anise", "fennel", "celery", "lettuce", "spinach"]
    static let notes: [String: String] = [
        "thyme": "Thyme roots well from 3 to 4 inch tips of soft green growth, not the woody base. It roots more reliably in damp, gritty mix than in water, in 2 to 4 weeks. Keep the mix barely damp: thyme rots if it stays wet.",
        "parsley": "Be ready for this one to fail. Parsley grows from a crown with a deep taproot and very rarely roots from a cut stem: the stem usually stays green in water for a week or two, then yellows. It only works if the piece has some of the crown or root attached. If nothing shows by week 3, sow seed (soak it overnight first).",
        "basil": "Basil is the easiest of all: a 4 inch tip cut just below a leaf pair roots in a glass of water in 7 to 14 days. Pinch off any flower buds.",
        "mint": "Mint roots in water in about a week from any 4 inch stem. Keep it in its own pot afterwards: it takes over a bed.",
        "pennyroyal": "Like other mints, it roots in water in about a week from any 4 inch stem. Keep it in its own pot.",
        "oregano": "Oregano roots from 3 to 4 inch soft tips in 2 to 3 weeks, in water or damp mix.",
        "rosemary": "Rosemary is slow: use 4 inch tips of new, bendy growth in damp gritty mix, and allow 4 to 8 weeks. Water alone often rots it.",
        "sage": "Sage roots from 3 to 4 inch soft tips in damp gritty mix in 3 to 4 weeks. Strip the lower leaves so none touch the mix.",
        "lavender": "Lavender is slow and prefers damp gritty mix to water: 3 inch soft tips, 3 to 6 weeks. Keep it on the dry side.",
        "lemongrass": "Lemongrass roots from a whole stalk with its base intact, stood in an inch of water. Roots show in 1 to 2 weeks.",
        "tomato": "Tomato roots very easily: a 6 inch side shoot stood in water or damp mix roots in 7 to 10 days.",
        "sweetpotato": "Sweet potato slips root in water in about a week. Plant them out once the roots are an inch or two long.",
        "lemonbalm": "Lemon balm roots in water in 1 to 2 weeks from a 4 inch stem, like mint.",
        "stevia": "Stevia roots from 4 inch soft tips in damp mix in 2 to 3 weeks.",
    ]
}

/// Seeds started in trays or pots under cover, before they have a place in the garden.
@Model
final class SeedTray {
    var cropID: String
    var variety: String
    var dateSown: Date
    /// Cells or pots sown.
    var count: Int
    var placeRaw: String
    var notes: String
    /// "growing", "plantedOut" or "lost".
    var statusRaw: String
    var endedAt: Date?
    /// The seedling habitat (shelf with a grow light) it is growing in, if any.
    var habitat: Obstruction?
    /// "seed" (or nil), "stem", "leaf" or "division": see `StartKind`.
    var startKindRaw: String?
    /// The day roots were first seen on a cutting.
    var rootedAt: Date?
    /// The day the first sprouts showed, for seed.
    var sproutedAt: Date?
    /// The last time you watered it.
    var lastWateredAt: Date?
    /// The day it was moved into bigger pots.
    var pottedUpAt: Date?

    init(cropID: String, variety: String = "", dateSown: Date = .now, count: Int = 6, place: StartPlace = .house) {
        self.cropID = cropID
        self.variety = variety
        self.dateSown = dateSown
        self.count = count
        self.placeRaw = place.rawValue
        self.notes = ""
        self.statusRaw = "growing"
    }

    var crop: Crop? { CropDatabase.crop(cropID) }
    var place: StartPlace { StartPlace(rawValue: placeRaw) ?? .other }
    var isGrowing: Bool { statusRaw == "growing" }
    var displayName: String { (crop?.name ?? cropID) + (variety.isEmpty ? "" : " (\(variety))") }
    var daysOld: Int { max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: dateSown), to: Calendar.current.startOfDay(for: .now)).day ?? 0) }
    var startKind: StartKind { StartKind(rawValue: startKindRaw ?? "seed") ?? .seed }
    var isCutting: Bool { startKind != .seed }
    /// A plant bought in a pot: nothing to root or toughen up, it only needs a place.
    var isPotted: Bool { startKind == .potted }
    /// True once there is nothing left to wait for below the soil.
    var hasRoots: Bool { rootedAt != nil || startKind == .division || startKind == .potted }
    /// "6 in the house · 3 days old" for seedlings, "2 stem cuttings in the house · 1 day old · rooting" for cuttings.
    var statusLine: String {
        let age = daysOld == 1 ? "1 day old" : "\(daysOld) days old"
        guard isCutting else { return "\(count) \(place.short) · \(age)" }
        if startKind == .potted { return "\(count) in \(count == 1 ? "a pot" : "pots") · bought \(daysOld == 0 ? "today" : daysOld == 1 ? "1 day ago" : "\(daysOld) days ago") · ready to plant" }
        let what = count == 1 ? String(startKind.plural.dropLast()) : startKind.plural
        return "\(count) \(what) \(place.short) · \(age) · \(hasRoots ? "rooted" : "rooting")"
    }
    // MARK: Sprouting, water and bigger pots

    var sproutGuide: SproutGuide? { startKind == .seed ? SproutGuides.guide(for: cropID) : nil }
    private var sownDay: Date { Calendar.current.startOfDay(for: dateSown) }
    /// The first and last day sprouts are expected.
    var sproutFrom: Date? { sproutGuide.map { plus($0.days.lowerBound, from: sownDay) } }
    var sproutBy: Date? { sproutGuide.map { plus($0.days.upperBound, from: sownDay) } }
    /// Past the last expected day with nothing showing.
    var sproutOverdue: Bool { sproutedAt == nil && (sproutBy.map { Date.now > plus(1, from: $0) } ?? false) }
    /// The first and last day it is usually ready for a bigger pot. Nil for crops that should not be potted on.
    var potUpFrom: Date? { sproutGuide?.potUpDays.map { plus($0.lowerBound, from: sownDay) } }
    var potUpBy: Date? { sproutGuide?.potUpDays.map { plus($0.upperBound, from: sownDay) } }
    /// How often to look at the water, in days: daily for seed lying on the surface and for sprouted seedlings in small pots, every other day under a lid.
    var waterEveryDays: Int {
        if isCutting { return 2 }
        if sproutedAt != nil { return 1 }
        return (sproutGuide?.needsLight ?? false) ? 1 : 2
    }
    /// When to look at the water next.
    var nextWaterCheck: Date { plus(waterEveryDays, from: Calendar.current.startOfDay(for: lastWateredAt ?? dateSown)) }
    var waterDue: Bool { isGrowing && !isPotted && Date.now >= nextWaterCheck }
    /// How to water it at this stage.
    var waterHow: String {
        if isCutting { return hasRoots ? "Water when the top half inch of the mix is dry." : "In water: change it every 2 to 3 days. In mix: keep it damp, not wet." }
        if sproutedAt != nil { return "Water from below when the surface looks pale or the pot feels light: stand it in half an inch of water for 20 minutes." }
        return (sproutGuide?.needsLight ?? false) ? "Mist the surface so it never dries. Don't pour: it washes the seed away."
            : "Mist if the surface looks pale and dry. Under a lid it may need nothing for days."
    }

    private func plus(_ days: Int, from d: Date) -> Date { Calendar.current.date(byAdding: .day, value: days, to: d) ?? d }
    /// Seedlings go out at 4 to 6 weeks old. A cutting goes out 2 to 4 weeks after it roots (rooting itself takes about 3 weeks).
    var setOutFrom: Date {
        switch startKind {
        case .seed: plus(28, from: dateSown)
        case .division: plus(14, from: dateSown)
        case .potted: dateSown
        case .stem, .leaf: rootedAt.map { plus(14, from: $0) } ?? plus(35, from: dateSown)
        }
    }
    var setOutBy: Date {
        switch startKind {
        case .seed: plus(42, from: dateSown)
        case .division: plus(28, from: dateSown)
        case .potted: plus(21, from: dateSown)
        case .stem, .leaf: rootedAt.map { plus(28, from: $0) } ?? plus(56, from: dateSown)
        }
    }
    /// Ready to toughen up / ready to go in the ground, whatever it was started from.
    var readyToHarden: Bool { isCutting ? Date.now >= plus(-7, from: setOutFrom) && hasRoots : daysOld >= 21 }
    var readyToPlantOut: Bool { isCutting ? Date.now >= setOutFrom && hasRoots : daysOld >= 28 }
    var overdueToPlantOut: Bool { Date.now > setOutBy && readyToPlantOut }

    private var cuttingAdvice: String {
        let range = "\(setOutFrom.formatted(.dateTime.month().day())) to \(setOutBy.formatted(.dateTime.month().day()))"
        if startKind == .potted {
            return overdueToPlantOut ? "It has been in its pot for over three weeks. Plant it this week, or move it to a bigger pot: the roots start circling and it dries out daily."
                : "Ready to plant as soon as you have a spot. Plant on a cloudy day or late afternoon and water it in well."
        }
        if startKind == .division {
            return daysOld < 7 ? "Keep it shaded and the mix damp while the roots settle. No feed yet."
                : readyToPlantOut ? "Settled and ready to plant out (\(range)). Plant on a cloudy day or late afternoon and water it in."
                : "New leaves mean the roots have taken. Give it morning sun, a little more each day. Plant out \(range)."
        }
        if let r = rootedAt {
            let since = max(0, Calendar.current.dateComponents([.day], from: r, to: .now).day ?? 0)
            switch since {
            case ..<7: return "Rooted. Move each one into a small pot of potting mix once its roots are an inch or two long, water it in, and keep it in bright light out of direct sun for a few days."
            case ..<14: return "Start toughening them up: a few hours outside in shade, then morning sun, a little longer each day. Begin a weak liquid feed. Plant out \(range)."
            default: return overdueToPlantOut ? "Overdue to plant out. Plant them or move them to bigger pots this week."
                : "Ready to plant out (\(range)). Plant on a cloudy day or late afternoon and water them in."
            }
        }
        switch daysOld {
        case ..<3: return "Keep only the top two or three pairs of leaves, with the bare stem in water or damp mix. Bright light but no direct sun, and no feed. Drooping for the first few days is normal."
        case ..<10: return "Change the water every 2 to 3 days, or keep the mix damp, not wet. Pull off any leaf that yellows or sits in the water. Nothing shows yet at this stage."
        case ..<28: return "Roots are due. In water, look for white roots; in mix, tug very gently: if it resists, it has rooted. When you see roots, press Mark as Rooted."
        case ..<43: return "Slow. If the stem is still firm and green, give it two more weeks. If it has gone black or soft at the base, it has failed: take a fresh cutting."
        default: return "After six weeks without roots this one is unlikely to take. Start again with a fresh cutting, or from seed."
        }
    }

    /// What to do with it today, in a sentence or two.
    var stageAdvice: String {
        guard isGrowing else { return statusRaw == "plantedOut" ? "Planted out in the garden." : "Didn't make it." }
        if isCutting { return cuttingAdvice }
        let range = "\(setOutFrom.formatted(.dateTime.month().day())) to \(setOutBy.formatted(.dateTime.month().day()))"
        switch daysOld {
        case ..<4: return "Keep the mix damp, not soggy, and warm (70 to 85°F). No light needed until the first sprout shows."
        case ..<15: return "Sprouts are due. Most crops are up in 5 to 14 days; peppers, celery, parsley, lavender and rosemary can take 3 weeks. Give strong light the day they show."
        case ..<21: return "Thin to one seedling per cell with scissors. Water from below, and start a weak liquid feed once the second pair of leaves opens. Set out \(range)."
        case ..<28: return "Start toughening them up: a week of a few hours outside in shade, then morning sun, a little longer each day. Set out \(range)."
        case ..<43: return "Ready to plant out (\(range)). Plant on a cloudy day or late afternoon and water them in."
        default: return "Overdue to plant out. They are getting root-bound: plant them or move them to bigger pots this week."
        }
    }
}
