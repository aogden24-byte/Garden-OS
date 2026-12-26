import Foundation
import SwiftData
import CoreLocation

// MARK: - Garden beds & plantings

@Model
final class GardenBed {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var name: String
    var latitude: Double
    var longitude: Double
    var widthFt: Double
    var lengthFt: Double
    var rotationDeg: Double
    var isRaised: Bool
    var notes: String
    var createdAt: Date
    var soil: SoilProfile?
    /// Measured sun profile for this spot; when set, it overrides the geometric shade model.
    var sunZone: SunZone?
    /// Home Assistant switch/valve that waters this bed, and how fast it applies water.
    var waterSwitch: String?
    var applicationRateInPerHr: Double?
    /// Set when this "bed" is a planter tower: how many tiers it has and how many pockets each tier holds.
    var towerTiers: Int?
    var towerPockets: Int?
    @Relationship(deleteRule: .cascade, inverse: \Planting.bed) var plantings: [Planting] = []
    @Relationship(deleteRule: .cascade, inverse: \WaterLog.bed) var waterLogs: [WaterLog] = []
    /// Updates logged about the bed as a whole (feeding, notes, pests on no one crop in particular).
    @Relationship(deleteRule: .cascade, inverse: \CareEvent.bed) var careEvents: [CareEvent] = []

    init(name: String, latitude: Double, longitude: Double, widthFt: Double = 4, lengthFt: Double = 8,
         rotationDeg: Double = 0, isRaised: Bool = true, notes: String = "") {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.widthFt = widthFt
        self.lengthFt = lengthFt
        self.rotationDeg = rotationDeg
        self.isRaised = isRaised
        self.notes = notes
        self.createdAt = .now
    }

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    var areaSqFt: Double { widthFt * lengthFt }
    var activePlantings: [Planting] { plantings.filter { $0.isActive } }
}

@Model
final class Planting {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var cropID: String
    var variety: String
    var datePlanted: Date
    var quantity: Int
    var isActive: Bool
    var harvestEnded: Date?
    var yieldLbs: Double
    var notes: String
    var bed: GardenBed?
    /// Which pocket of a planter tower this is in (0 is the top tier's first pocket). Nil in an ordinary bed.
    var slot: Int?
    @Relationship(deleteRule: .cascade, inverse: \HarvestLog.planting) var harvests: [HarvestLog] = []
    @Relationship(deleteRule: .cascade, inverse: \CareEvent.planting) var careEvents: [CareEvent] = []

    init(cropID: String, variety: String = "", datePlanted: Date = .now, quantity: Int = 1, bed: GardenBed? = nil) {
        self.cropID = cropID
        self.variety = variety
        self.datePlanted = datePlanted
        self.quantity = quantity
        self.isActive = true
        self.yieldLbs = 0
        self.notes = ""
        self.bed = bed
    }

    var crop: Crop? { CropDatabase.crop(cropID) }
    var daysSincePlanting: Int { max(0, Calendar.current.dateComponents([.day], from: datePlanted, to: .now).day ?? 0) }
    var expectedHarvest: Date? {
        guard let c = crop else { return nil }
        return Calendar.current.date(byAdding: .day, value: c.daysToMaturity.lowerBound, to: datePlanted)
    }
}

// MARK: - Shade-casting obstructions (trees, house, fences)

enum ObstructionKind: String, CaseIterable, Identifiable, Codable {
    case building, fence, evergreenTree, deciduousTree, palm, solarPanel, boundary, habitat
    var id: String { rawValue }
    var label: String {
        switch self {
        case .building: "Building"
        case .fence: "Fence / wall"
        case .evergreenTree: "Evergreen tree (live oak, pine)"
        case .deciduousTree: "Deciduous tree"
        case .palm: "Palm"
        case .solarPanel: "Solar panels"
        case .boundary: "Property line"
        case .habitat: "Seedling habitat (shelf with a grow light)"
        }
    }
    var isRectangular: Bool { self == .building || self == .fence || self == .solarPanel || self == .boundary || self == .habitat }
    /// A property line is only an outline on the ground, and a seedling habitat sits under cover. Everything else blocks sun.
    var castsShade: Bool { self != .boundary && self != .habitat }
    /// A word or two for lists and titles.
    var shortLabel: String {
        switch self {
        case .building: "Building"
        case .fence: "Fence or wall"
        case .evergreenTree: "Evergreen tree"
        case .deciduousTree: "Deciduous tree"
        case .palm: "Palm"
        case .solarPanel: "Solar panels"
        case .boundary: "Property line"
        case .habitat: "Seedling habitat"
        }
    }
    /// Fraction of direct light blocked when the sun is behind it.
    func opacity(month: Int) -> Double {
        switch self {
        case .building, .fence, .solarPanel: 1.0
        case .evergreenTree: 0.85
        case .deciduousTree: (month == 12 || month <= 2) ? 0.3 : 0.85
        case .palm: 0.5
        case .boundary, .habitat: 0
        }
    }
    var symbol: String {
        switch self {
        case .building: "house.fill"
        case .fence: "rectangle.split.3x1"
        case .evergreenTree, .deciduousTree: "tree.fill"
        case .palm: "leaf.fill"
        case .solarPanel: "rectangle.grid.3x2.fill"
        case .boundary: "square.dashed"
        case .habitat: "lightbulb.fill"
        }
    }
}

@Model
final class Obstruction {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var name: String
    var kindRaw: String
    var latitude: Double
    var longitude: Double
    var heightFt: Double
    /// Canopy radius for trees; half-width for rectangles is derived from widthFt.
    var radiusFt: Double
    var widthFt: Double
    var lengthFt: Double
    var rotationDeg: Double
    // A seedling habitat's grow light. All empty for every other kind of shape.
    /// The switch in Home Assistant that turns the grow light on.
    var lightEntity: String?
    /// The schedule being edited: minutes after midnight the light comes on, and hours it stays on.
    var lightOnMinute: Int?
    var lightHours: Double?
    /// The schedule last saved into Home Assistant. Empty when none is set there.
    var lightScheduleOn: Int?
    var lightScheduleHours: Double?
    var habitatKey: String?
    @Relationship(deleteRule: .nullify, inverse: \SeedTray.habitat) var trays: [SeedTray] = []

    init(name: String, kind: ObstructionKind, latitude: Double, longitude: Double, heightFt: Double,
         radiusFt: Double = 10, widthFt: Double = 40, lengthFt: Double = 50, rotationDeg: Double = 0) {
        self.name = name
        self.kindRaw = kind.rawValue
        self.latitude = latitude
        self.longitude = longitude
        self.heightFt = heightFt
        self.radiusFt = radiusFt
        self.widthFt = widthFt
        self.lengthFt = lengthFt
        self.rotationDeg = rotationDeg
    }

    var kind: ObstructionKind {
        get { ObstructionKind(rawValue: kindRaw) ?? .evergreenTree }
        set { kindRaw = newValue.rawValue }
    }
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

// MARK: - Soil

enum SoilSource: String, CaseIterable, Identifiable, Codable {
    case native, importedTopsoil, raisedBedMix, potting, amendment
    var id: String { rawValue }
    var label: String {
        switch self {
        case .native: "Native yard soil"
        case .importedTopsoil: "Imported topsoil"
        case .raisedBedMix: "Raised-bed / garden mix"
        case .potting: "Potting mix"
        case .amendment: "Amendment (sand, peat, perlite…)"
        }
    }
}

@Model
final class SoilProfile {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var name: String
    var sourceRaw: String
    var supplier: String
    var dateAdded: Date
    var volumeCuYd: Double
    var sandPct: Double
    var siltPct: Double
    var clayPct: Double
    var organicMatterPct: Double
    var pH: Double
    var nitrogenPPM: Double?
    var phosphorusPPM: Double?
    var potassiumPPM: Double?
    var calciumPPM: Double?
    var magnesiumPPM: Double?
    var labTested: Bool
    var notes: String
    @Relationship(deleteRule: .nullify, inverse: \GardenBed.soil) var beds: [GardenBed] = []

    init(name: String, source: SoilSource = .native, sandPct: Double = 92, siltPct: Double = 4, clayPct: Double = 4,
         organicMatterPct: Double = 1.0, pH: Double = 6.0) {
        self.name = name
        self.sourceRaw = source.rawValue
        self.supplier = ""
        self.dateAdded = .now
        self.volumeCuYd = 0
        self.sandPct = sandPct
        self.siltPct = siltPct
        self.clayPct = clayPct
        self.organicMatterPct = organicMatterPct
        self.pH = pH
        self.labTested = false
        self.notes = ""
    }

    var source: SoilSource {
        get { SoilSource(rawValue: sourceRaw) ?? .native }
        set { sourceRaw = newValue.rawValue }
    }
}

// MARK: - Compost

enum CompostMethod: String, CaseIterable, Identifiable, Codable {
    case hotPile, coldPile, tumbler, vermicompost, leafMold, bokashi, purchased
    var id: String { rawValue }
    var label: String {
        switch self {
        case .hotPile: "Hot pile"
        case .coldPile: "Cold / passive pile"
        case .tumbler: "Tumbler"
        case .vermicompost: "Worm bin"
        case .leafMold: "Leaf mold"
        case .bokashi: "Bokashi"
        case .purchased: "Purchased / bagged"
        }
    }
}

enum CompostStatus: String, CaseIterable, Identifiable, Codable {
    case building, active, curing, finished, used
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

@Model
final class CompostBatch {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var name: String
    var methodRaw: String
    var statusRaw: String
    var startDate: Date
    var lastTurned: Date?
    var greensParts: Double
    var brownsParts: Double
    var ingredients: String
    var lastTempF: Double?
    var moisture: String
    var volumeCuFt: Double
    var notes: String

    init(name: String, method: CompostMethod = .hotPile) {
        self.name = name
        self.methodRaw = method.rawValue
        self.statusRaw = CompostStatus.building.rawValue
        self.startDate = .now
        self.greensParts = 1
        self.brownsParts = 2
        self.ingredients = ""
        self.moisture = "Wrung-out sponge"
        self.volumeCuFt = 27
        self.notes = ""
    }

    var method: CompostMethod {
        get { CompostMethod(rawValue: methodRaw) ?? .hotPile }
        set { methodRaw = newValue.rawValue }
    }
    var status: CompostStatus {
        get { CompostStatus(rawValue: statusRaw) ?? .building }
        set { statusRaw = newValue.rawValue }
    }
}

// MARK: - Water

@Model
final class WaterLog {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var date: Date
    var inches: Double
    var note: String
    var bed: GardenBed?

    init(date: Date = .now, inches: Double, note: String = "", bed: GardenBed? = nil) {
        self.date = date
        self.inches = inches
        self.note = note
        self.bed = bed
    }
}

/// Your own rain-gauge reading; overrides the weather service's estimate for that day.
@Model
final class RainGaugeReading {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var date: Date
    var inches: Double

    init(date: Date, inches: Double) {
        self.date = Calendar.current.startOfDay(for: date)
        self.inches = inches
    }
}

// MARK: - Seed vault

enum SeedUnit: String, CaseIterable, Identifiable, Codable {
    case seeds, packets, grams, ounces, slipsOrSets
    var id: String { rawValue }
    var label: String {
        switch self {
        case .seeds: "seeds"
        case .packets: "packets"
        case .grams: "grams"
        case .ounces: "oz"
        case .slipsOrSets: "slips / sets / cloves"
        }
    }

    /// An amount in words: "1 packet", "250 seeds".
    func amount(_ quantity: Double) -> String {
        let one = quantity == 1
        let word = switch self {
        case .seeds: one ? "seed" : "seeds"
        case .packets: one ? "packet" : "packets"
        case .grams: one ? "gram" : "grams"
        default: label
        }
        return "\(quantity.formatted()) \(word)"
    }
}

@Model
final class SeedPacket {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var cropID: String
    var customName: String
    var variety: String
    var quantity: Double
    var unitRaw: String
    var packedForYear: Int
    var source: String
    var storageLocation: String
    var germTestPercent: Double?
    var isOpenPollinated: Bool
    var savedMyself: Bool
    var notes: String
    var dateAdded: Date

    init(cropID: String, variety: String = "", quantity: Double = 1, unit: SeedUnit = .packets,
         packedForYear: Int = Calendar.current.component(.year, from: .now)) {
        self.cropID = cropID
        self.customName = ""
        self.variety = variety
        self.quantity = quantity
        self.unitRaw = unit.rawValue
        self.packedForYear = packedForYear
        self.source = ""
        self.storageLocation = ""
        self.isOpenPollinated = false
        self.savedMyself = false
        self.notes = ""
        self.dateAdded = .now
    }

    var unit: SeedUnit {
        get { SeedUnit(rawValue: unitRaw) ?? .packets }
        set { unitRaw = newValue.rawValue }
    }
    var crop: Crop? { CropDatabase.crop(cropID) }
    var displayName: String { crop?.name ?? (customName.isEmpty ? cropID : customName) }
    var ageYears: Int { max(0, Calendar.current.component(.year, from: .now) - packedForYear) }
}

// MARK: - Measured sun zones

/// Direct-sun hours measured on site (e.g. from solar-panel output), by month.
/// A value of -1 means "unknown for that month", which falls back to the shade model.
@Model
final class SunZone {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var name: String
    var area: String
    var monthlyHours: [Double]
    var sunWindows: [String]
    /// Months backed by real measurements; others are modeled or estimated.
    var measuredMonths: [Int]
    var source: String
    /// Plants between the house and the solar panels must stay below this height.
    var panelShadeRisk: Bool
    var maxPlantHeightFt: Double?
    var notes: String
    var sortOrder: Int
    /// Where the zone sits in the yard, described like a bed. Nil until the zone has been placed.
    /// A bed moved into this rectangle is linked to the zone.
    var latitude: Double?
    var longitude: Double?
    var widthFt: Double?
    var lengthFt: Double?
    var rotationDeg: Double?
    @Relationship(deleteRule: .nullify, inverse: \GardenBed.sunZone) var beds: [GardenBed] = []

    init(name: String, area: String, monthlyHours: [Double], sunWindows: [String], measuredMonths: [Int] = [],
         source: String = "", panelShadeRisk: Bool = false, notes: String = "", sortOrder: Int = 0) {
        self.name = name
        self.area = area
        self.monthlyHours = monthlyHours
        self.sunWindows = sunWindows
        self.measuredMonths = measuredMonths
        self.source = source
        self.panelShadeRisk = panelShadeRisk
        self.notes = notes
        self.sortOrder = sortOrder
    }

    func hours(month: Int) -> Double? {
        guard monthlyHours.indices.contains(month - 1) else { return nil }
        let v = monthlyHours[month - 1]
        return v < 0 ? nil : v
    }
    func window(month: Int) -> String? {
        guard sunWindows.indices.contains(month - 1), !sunWindows[month - 1].isEmpty else { return nil }
        return sunWindows[month - 1]
    }
    func confidence(month: Int) -> String {
        if hours(month: month) == nil { return "Unknown" }
        return measuredMonths.contains(month) ? "Measured" : "Modeled / estimated"
    }
}

// MARK: - Action plan

/// Marks one instance of a "What to do next" action as done. Keys embed the period (day, week, month)
/// so recurring actions come back when the next period starts.
@Model
final class ActionCompletion {
    @Attribute(.unique) var key: String
    var completedAt: Date

    init(key: String) {
        self.key = key
        self.completedAt = .now
    }
}

// MARK: - Harvest & money

@Model
final class HarvestLog {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var date: Date
    var lbs: Double
    var planting: Planting?

    init(date: Date = .now, lbs: Double, planting: Planting? = nil) {
        self.date = date
        self.lbs = lbs
        self.planting = planting
    }
}

enum ExpenseCategory: String, CaseIterable, Identifiable, Codable {
    case infrastructure, irrigation, tools, soil, compost, seeds, transplants, fertilizer, pestControl, water, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .infrastructure: "Beds, fencing & structures"
        case .irrigation: "Irrigation"
        case .tools: "Tools & equipment"
        case .soil: "Soil & amendments"
        case .compost: "Compost & mulch"
        case .seeds: "Seeds"
        case .transplants: "Transplants & plants"
        case .fertilizer: "Fertilizer"
        case .pestControl: "Pest & rodent control"
        case .water: "Water bill (garden share)"
        case .other: "Other"
        }
    }
    var symbol: String {
        switch self {
        case .infrastructure: "square.stack.3d.up.fill"
        case .irrigation: "drop.fill"
        case .tools: "wrench.and.screwdriver.fill"
        case .soil: "mountain.2.fill"
        case .compost: "arrow.3.trianglepath"
        case .seeds: "archivebox.fill"
        case .transplants: "leaf.fill"
        case .fertilizer: "flask.fill"
        case .pestControl: "ant.fill"
        case .water: "spigot.fill"
        case .other: "ellipsis.circle.fill"
        }
    }
    /// Years a purchase keeps paying off; costs are spread over this for the annual (amortized) view.
    var defaultLifespanYears: Int {
        switch self {
        case .infrastructure: 10
        case .irrigation: 5
        case .tools: 5
        default: 1
        }
    }
}

@Model
final class Expense {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var date: Date
    var categoryRaw: String
    var item: String
    var vendor: String
    var amount: Double
    var lifespanYears: Int
    var notes: String

    init(date: Date = .now, category: ExpenseCategory = .other, item: String = "", amount: Double = 0) {
        self.date = date
        self.categoryRaw = category.rawValue
        self.item = item
        self.vendor = ""
        self.amount = amount
        self.lifespanYears = category.defaultLifespanYears
        self.notes = ""
    }

    var category: ExpenseCategory {
        get { ExpenseCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }
}

enum ModelSchema {
    static let all: [any PersistentModel.Type] = [
        GardenBed.self, Planting.self, Obstruction.self, SoilProfile.self, CompostBatch.self,
        WaterLog.self, RainGaugeReading.self, SeedPacket.self, SunZone.self, ActionCompletion.self, HarvestLog.self, Expense.self,
        YardPlant.self, CareEvent.self, WaterLine.self, SeedTray.self,
    ]
}
