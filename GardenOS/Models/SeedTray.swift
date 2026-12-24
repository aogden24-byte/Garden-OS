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
    /// Seedlings go out at 4 to 6 weeks old.
    var setOutFrom: Date { Calendar.current.date(byAdding: .day, value: 28, to: dateSown) ?? dateSown }
    var setOutBy: Date { Calendar.current.date(byAdding: .day, value: 42, to: dateSown) ?? dateSown }

    /// What to do with it today, in a sentence or two.
    var stageAdvice: String {
        guard isGrowing else { return statusRaw == "plantedOut" ? "Planted out in the garden." : "Didn't make it." }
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
