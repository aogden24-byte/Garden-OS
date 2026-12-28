import Foundation
import SwiftData
import CoreLocation

/// A tree, shrub, hedge or other plant that lives in the yard rather than in a bed: the tangelo in the front yard,
/// the podocarpus along the garage. It is drawn in the 3D Yard, casts shade like a traced tree, and is kept with
/// the garden's other records.
@Model
final class YardPlant {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    /// What you call it: "Tangelo", "Podocarpus (garage, east wall)".
    var name: String
    /// Entry in the landscape plant list, or "other".
    var catalogID: String
    var kindRaw: String
    /// Where it stands: the trunk for a tree, the middle of the run for a hedge.
    var latitude: Double
    var longitude: Double
    /// Size as it is now (or will be, once grown in), in feet. Shade and the 3D shape use these.
    var heightFt: Double
    /// Canopy width for a tree or shrub; thickness for a hedge.
    var spreadFt: Double
    /// Length of the run for a hedge. Equal to the spread for anything round.
    var lengthFt: Double
    /// Direction a hedge runs, degrees clockwise from north.
    var rotationDeg: Double
    /// When it went in. Nil means it was already here when Garden OS started.
    var plantedAt: Date?
    var variety: String
    var notes: String
    /// False once it has been removed; the record stays for the history.
    var isActive: Bool
    var createdAt: Date
    /// The Home Assistant switch or valve that waters it, when it's on a water line.
    var waterSwitch: String?
    /// True when it grows in a pot or planter rather than in the ground: it can be moved, and it dries out faster.
    var inPot: Bool = false
    /// The last time you watered it by hand.
    var lastWateredAt: Date?
    @Relationship(deleteRule: .cascade, inverse: \CareEvent.plant) var careEvents: [CareEvent] = []

    init(name: String, catalogID: String, kind: PlantKind, latitude: Double, longitude: Double, heightFt: Double, spreadFt: Double,
         lengthFt: Double? = nil, rotationDeg: Double = 0, plantedAt: Date? = nil, variety: String = "", notes: String = "") {
        self.name = name
        self.catalogID = catalogID
        self.kindRaw = kind.rawValue
        self.latitude = latitude
        self.longitude = longitude
        self.heightFt = heightFt
        self.spreadFt = spreadFt
        self.lengthFt = lengthFt ?? spreadFt
        self.rotationDeg = rotationDeg
        self.plantedAt = plantedAt
        self.variety = variety
        self.notes = notes
        self.isActive = true
        self.createdAt = .now
    }

    var kind: PlantKind {
        get { PlantKind(rawValue: kindRaw) ?? .shrub }
        set { kindRaw = newValue.rawValue }
    }
    var catalog: LandscapePlant? { LandscapePlants.plant(catalogID) }
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    /// A hedge, or anything clearly longer than it is wide, is drawn as a run rather than a ball.
    var isRun: Bool { kind == .hedge || lengthFt > spreadFt * 1.6 }
    var displayName: String { variety.isEmpty ? name : "\(name) (\(variety))" }
    /// "Already here", or how long since planting.
    var ageText: String {
        guard let d = plantedAt else { return "Already here when Garden OS started" }
        let months = Calendar.current.dateComponents([.month], from: d, to: .now).month ?? 0
        return months < 1 ? "Planted \(d.formatted(date: .abbreviated, time: .omitted))"
             : months < 24 ? "Planted \(months) month\(months == 1 ? "" : "s") ago" : "Planted \(months / 12) years ago"
    }
}

extension ShadeCaster {
    /// A yard plant blocks sun like a traced tree: a round canopy, or a long box for a hedge.
    init(_ p: YardPlant, frame: LocalFrame) {
        center = frame.toXY(p.coordinate)
        height = p.heightFt * 0.3048
        kind = switch p.kind {
        case .palm: .palm
        case .tree: LandscapePlants.deciduous.contains(p.catalogID) ? .deciduousTree : .evergreenTree
        case .shrub, .hedge, .vine, .groundcover: .evergreenTree
        }
        if p.isRun {
            shape = .rect(halfW: p.spreadFt * 0.3048 / 2, halfL: p.lengthFt * 0.3048 / 2, rotation: p.rotationDeg * .pi / 180)
        } else {
            shape = .circle(radius: p.spreadFt * 0.3048 / 2)
        }
    }

    /// Everything in the yard that casts shade: traced trees and buildings, plus the plants on record.
    static func all(_ obstructions: [Obstruction], _ plants: [YardPlant], frame: LocalFrame) -> [ShadeCaster] {
        obstructions.filter(\.kind.castsShade).map { ShadeCaster($0, frame: frame) } + plants.filter(\.isActive).map { ShadeCaster($0, frame: frame) }
    }
}

extension LandscapePlants {
    /// Trees that drop their leaves in winter and let more sun through then.
    static let deciduous: Set<String> = ["peach", "persimmon", "mulberry", "fig", "pomegranate", "crapemyrtle", "baldcypress", "redmaple", "blackberry", "muscadine", "plumeria", "tabebuia", "jacaranda", "sugarapple", "sweetgum"]
}
