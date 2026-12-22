import Foundation
import CoreLocation

enum IrrigationMethod: String, Codable, CaseIterable, Identifiable {
    case hand, drip, soaker, sprinkler
    var id: String { rawValue }
    var label: String {
        switch self {
        case .hand: "Hand watering (hose / can)"
        case .drip: "Drip lines / emitters"
        case .soaker: "Soaker hose"
        case .sprinkler: "Sprinkler / overhead"
        }
    }
    /// Share of applied water that reaches the root zone.
    var efficiency: Double {
        switch self {
        case .drip: 0.9
        case .soaker: 0.85
        case .hand: 0.75
        case .sprinkler: 0.65
        }
    }
}

enum GardenGoal: String, Codable, CaseIterable, Identifiable {
    case maxValue, maxPounds, favorites, balanced
    var id: String { rawValue }
    var label: String {
        switch self {
        case .maxValue: "Most grocery value per square foot"
        case .maxPounds: "Most pounds of food"
        case .favorites: "Crops my household loves most"
        case .balanced: "A balanced mix"
        }
    }
}

enum BedLocation: String, Codable, CaseIterable, Identifiable {
    case sideWall, sideMiddle, sideFence, sideSEEnd, backYard, frontYard, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .sideWall: "NE side yard: beside house wall"
        case .sideMiddle: "NE side yard: middle"
        case .sideFence: "NE side yard: in front of fence panels"
        case .sideSEEnd: "NE side yard: SE end of fence"
        case .backYard: "Back yard (SE side)"
        case .frontYard: "Front yard (NW side)"
        case .other: "Somewhere else"
        }
    }
    /// Matching seeded sun-zone name, if any.
    var zoneName: String? {
        switch self {
        case .sideWall: "Beside house wall"
        case .sideMiddle: "Middle of yard"
        case .sideFence: "Fence panels (NW end & middle)"
        case .sideSEEnd: "Fence SE end"
        default: nil
        }
    }
}

/// Answers from guided setup. Stored as one JSON blob and read by the water, recommendation, and action engines.
struct GardenProfile: Codable, Equatable {
    var onboardingCompleted = false
    var lastStep = 0
    var locationConfirmed = false

    // House & fence (feet). Walls face 50°/140°/230°/320°, per the NE side-yard sun profile.
    var houseFrontageFt = 50.0
    var houseDepthFt = 40.0
    var houseHeightFt = 16.0
    var houseRotationDeg = 50.0
    var sideYardWidthFt = 12.0
    var fenceHeightFt = 8.0
    var houseTraced = false

    var panelLowerEdgeFt: Double?
    var panelHeightUnknown = false

    var irrigation: IrrigationMethod = .hand
    var mulched = false
    var hasRainGauge = false
    var waterQuestionsAnswered = false

    var goal: GardenGoal = .balanced
    var favoriteCrops: [String] = []
    var avoidCrops: [String] = []
    var goalsAnswered = false

    var soilAnswered = false
    var seedsAnswered = false
    var spendingAnswered = false
    var claudeAnswered = false

    // MARK: Persistence

    private static let key = "gardenProfile.v1"

    static var current: GardenProfile {
        get {
            guard let d = UserDefaults.standard.data(forKey: key), let p = try? JSONDecoder().decode(GardenProfile.self, from: d) else { return GardenProfile() }
            return p
        }
        set {
            if let d = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(d, forKey: key) }
        }
    }

    // MARK: Yard geometry

    /// Point offset from home by a compass bearing and distance in feet.
    static func offset(_ from: CLLocationCoordinate2D, bearing: Double, feet: Double) -> CLLocationCoordinate2D {
        let f = LocalFrame(origin: from)
        let r = bearing * .pi / 180, m = feet * 0.3048
        return f.toCoord(SIMD2(sin(r) * m, cos(r) * m))
    }

    var neBearing: Double { houseRotationDeg }
    var seBearing: Double { (houseRotationDeg + 90).truncatingRemainder(dividingBy: 360) }
    var nwBearing: Double { (houseRotationDeg + 270).truncatingRemainder(dividingBy: 360) }

    /// Suggested bed center and rotation for a location, from the house dimensions.
    func placement(for loc: BedLocation, index: Int) -> (CLLocationCoordinate2D, rotation: Double) {
        let home = Home.coordinate
        let toNEWall = houseFrontageFt / 2
        let along = Double(index) * 10 - 10 // stagger beds along the wall
        func side(_ d: Double, shiftSE: Double = 0) -> (CLLocationCoordinate2D, Double) {
            let p = GardenProfile.offset(home, bearing: neBearing, feet: d)
            return (GardenProfile.offset(p, bearing: seBearing, feet: along + shiftSE), seBearing)
        }
        switch loc {
        case .sideWall: return side(toNEWall + 2.5)
        case .sideMiddle: return side(toNEWall + sideYardWidthFt / 2)
        case .sideFence: return side(toNEWall + sideYardWidthFt - 3, shiftSE: -houseDepthFt / 4)
        case .sideSEEnd: return side(toNEWall + sideYardWidthFt - 3, shiftSE: houseDepthFt / 2 - 4 - along)
        case .backYard, .other:
            let p = GardenProfile.offset(home, bearing: seBearing, feet: houseDepthFt / 2 + 15 + (loc == .other ? 15 : 0))
            return (GardenProfile.offset(p, bearing: neBearing, feet: along * 1.2), neBearing)
        case .frontYard:
            let p = GardenProfile.offset(home, bearing: nwBearing, feet: houseDepthFt / 2 + 12)
            return (GardenProfile.offset(p, bearing: neBearing, feet: along * 1.2), neBearing)
        }
    }
}
