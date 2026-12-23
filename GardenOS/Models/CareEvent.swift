import Foundation
import SwiftData

/// The kinds of update you can log about a bed, a crop in it, or a tree or shrub.
enum CareKind: String, CaseIterable, Identifiable, Codable {
    case growth, pest, fed, treated, pruned, note
    var id: String { rawValue }
    var label: String {
        switch self {
        case .growth: "How it's growing"
        case .pest: "Pest or disease spotted"
        case .fed: "Fed it"
        case .treated: "Treated a pest or disease"
        case .pruned: "Pruned or trimmed"
        case .note: "Other note"
        }
    }
    var symbol: String {
        switch self {
        case .growth: "chart.line.uptrend.xyaxis"
        case .pest: "ladybug.fill"
        case .fed: "drop.triangle.fill"
        case .treated: "cross.case.fill"
        case .pruned: "scissors"
        case .note: "note.text"
        }
    }
    var prompt: String {
        switch self {
        case .growth: "How does it look? Height, new leaves, flowers, fruit set, anything yellowing or wilting."
        case .pest: "Where you saw it and how bad: a few leaves, or the whole plant?"
        case .fed: "What you used and how much."
        case .treated: "What you did or sprayed."
        case .pruned: "What you took off and why."
        case .note: "Anything worth remembering."
        }
    }
}

/// One update you logged: growth, a pest, a feeding, a treatment, a pruning or a note. Garden OS turns these into
/// the next steps (feed again in a month, check that pest again in five days) and keeps them as the plant's history.
@Model
final class CareEvent {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var date: Date
    var kindRaw: String
    var note: String
    /// Entry in the pest list, for pest reports and treatments.
    var pestID: String?
    /// Height you measured, in feet, for growth updates on trees and shrubs.
    var heightFt: Double?
    var bed: GardenBed?
    /// The crop in the bed it's about, when it isn't the whole bed.
    var planting: Planting?
    var plant: YardPlant?
    var createdAt: Date

    init(kind: CareKind, date: Date = .now, note: String = "", pestID: String? = nil, heightFt: Double? = nil,
         bed: GardenBed? = nil, planting: Planting? = nil, plant: YardPlant? = nil) {
        self.kindRaw = kind.rawValue
        self.date = date
        self.note = note
        self.pestID = pestID
        self.heightFt = heightFt
        self.bed = bed
        self.planting = planting
        self.plant = plant
        self.createdAt = .now
    }

    var kind: CareKind {
        get { CareKind(rawValue: kindRaw) ?? .note }
        set { kindRaw = newValue.rawValue }
    }
    var pest: Pest? { pestID.flatMap(PestDatabase.pest) }

    /// "the kale in Bed 1", "Bed 2", "the Tangelo".
    var targetName: String {
        if let plant { return "the \(plant.displayName)" }
        if let planting { return "the \(planting.crop?.name.lowercased() ?? planting.cropID) in \(planting.bed?.name ?? bed?.name ?? "a bed")" }
        return bed?.name ?? "the garden"
    }
    /// A string that stays the same for the same bed, crop or plant, for to-do ids.
    var targetKey: String {
        if let plant { return plant.syncID.map { "plant-\($0)" } ?? "plant-\(plant.name)-\(plant.createdAt.timeIntervalSince1970)" }
        if let planting { return planting.stableKey(noBed: bed?.name ?? "bed") }
        return "bed-\(bed?.name ?? "garden")"
    }

    /// One line for history lists.
    var summary: String {
        switch kind {
        case .pest: "Spotted \(pest?.name.lowercased() ?? "a pest")" + (note.isEmpty ? "" : ": \(note)")
        case .treated: "Treated \(pest?.name.lowercased() ?? "a pest")" + (note.isEmpty ? "" : ": \(note)")
        case .growth: (heightFt.map { "\($0.formatted()) ft tall. " } ?? "") + note
        case .fed: "Fed" + (note.isEmpty ? "" : ": \(note)")
        case .pruned: "Pruned" + (note.isEmpty ? "" : ": \(note)")
        case .note: note
        }
    }
}
