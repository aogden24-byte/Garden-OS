import Foundation
import SwiftData

/// NE side-yard sun profile, from Home Assistant solar-panel output (Jun–Dec 2026) plus house orientation.
/// Clear-day direct sun, ±30 min. Jan–May are mirrored from the matching later sun path (Jan←Nov, Feb←Oct,
/// Mar←Sep, Apr←Aug, May←Jul).
enum SunZoneSeed {
    static let area = "NE side yard"
    static let source = "Home Assistant solar-panel data, Jun–Dec 2026, plus house orientation (walls at 50°/140°/230°/320°)"

    static func insertIfNeeded(_ context: ModelContext) {
        let key = "didSeedNESideYardZones"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        for z in zones() { context.insert(z) }
        UserDefaults.standard.set(true, forKey: key)
    }

    static func zones() -> [SunZone] {
        [
            SunZone(name: "Beside house wall", area: area,
                    monthlyHours: [1, 2, 2.5, 3, 4, 4, 3.5, 3, 2.5, 2, 1, 1.5],
                    sunWindows: ["9:20–10:35", "9:30–11:15", "10:20–12:40", "10:00–13:10", "9:55–13:40", "10:05–14:00",
                                 "10:10–13:50", "10:10–13:20", "10:00–12:30", "10:00–11:45", "9:00–10:15", "8:45–10:10"],
                    measuredMonths: [], source: source + ". Modeled, partly checked against the NE-facing array.",
                    panelShadeRisk: true,
                    notes: "Shade in winter, part shade in summer. Summer sun lands at late morning through midday, the strongest light of the day.",
                    sortOrder: 0),
            SunZone(name: "Middle of yard", area: area,
                    monthlyHours: [2.5, 3, 4, 5, 5.5, 6, 5.5, 5, 4, 3, 2.5, 2.5],
                    sunWindows: ["9:20–11:45", "9:30–12:35", "10:20–14:15", "10:00–14:55", "9:55–15:30", "10:05–15:55",
                                 "10:10–15:45", "10:10–15:00", "10:00–14:00", "10:00–13:05", "9:00–11:25", "8:45–11:15"],
                    measuredMonths: [], source: source + ". Modeled, partly checked against the NE-facing array.",
                    panelShadeRisk: true,
                    notes: "Shade to part shade in winter, part sun in summer. Good for leafy crops in the cooler months if they get at least 4 h.",
                    sortOrder: 1),
            SunZone(name: "Fence panels (NW end & middle)", area: area,
                    monthlyHours: [2.5, 3.5, 5, 6, 6.5, 7, 6.5, 6, 5, 4, 3, 2.5],
                    sunWindows: ["10:10–12:50", "10:00–13:40", "10:30–15:25", "10:15–16:05", "10:15–16:45", "10:15–17:10",
                                 "10:25–16:45", "10:20–16:15", "10:15–15:10", "10:25–14:15", "9:45–12:30", "9:45–12:20"],
                    measuredMonths: [6, 7, 8, 9, 10, 11, 12], source: source + ". Best supported: matches the Aferiy panels' loss of sun Jun–Dec.",
                    panelShadeRisk: false,
                    notes: "Full sun about Apr–Aug. Weak for winter fruiting crops. Dec measured: NW end 9:45–12:00, middle 10:30–12:45.",
                    sortOrder: 2),
            SunZone(name: "Fence SE end", area: area,
                    monthlyHours: [-1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, 3.5],
                    sunWindows: ["", "", "", "", "", "", "", "", "", "", "", "11:15–14:45"],
                    measuredMonths: [12], source: source + ". DatouBoss PV2. Summer unknown because the panels were moved.",
                    panelShadeRisk: false,
                    notes: "The best winter sun in the side yard, but still under 6 h. First choice for anything that needs winter light.",
                    sortOrder: 3),
        ]
    }
}

extension SunZoneSeed {
    /// Where the four side-yard zones sit: three strips running along the house's north-east wall (beside the wall,
    /// the middle, and along the fence), with the fence strip split into its north-west two-thirds and south-east end.
    /// Worked out from the traced house if there is one, otherwise from the house size given in setup.
    static func footprints(house: Obstruction?, profile p: GardenProfile, wallFt: Double? = nil) -> [String: ZoneFootprint] {
        let center = house?.coordinate ?? Home.coordinate
        let toWall = wallFt ?? (house?.lengthFt ?? p.houseFrontageFt) / 2
        let depth = house?.widthFt ?? p.houseDepthFt
        let ne = house?.rotationDeg ?? p.neBearing
        let se = (ne + 90).truncatingRemainder(dividingBy: 360)
        let strip = p.sideYardWidthFt / 3
        func spot(_ row: Double, along: Double, length: Double) -> ZoneFootprint {
            let out = GardenProfile.offset(center, bearing: ne, feet: toWall + strip * (row + 0.5))
            let c = GardenProfile.offset(out, bearing: se, feet: along)
            return ZoneFootprint(latitude: c.latitude, longitude: c.longitude, widthFt: strip, lengthFt: length, rotationDeg: se)
        }
        return [
            "Beside house wall": spot(0, along: 0, length: depth),
            "Middle of yard": spot(1, along: 0, length: depth),
            "Fence panels (NW end & middle)": spot(2, along: -depth / 6, length: depth * 2 / 3),
            "Fence SE end": spot(2, along: depth / 3, length: depth / 3),
        ]
    }
}

extension CropDatabase {
    /// Typical mature height in feet (staked or trellised where that's normal), for solar-panel clearance checks.
    static let matureHeightFt: [String: Double] = [
        "tomato": 6, "pepper": 3, "eggplant": 3.5, "okra": 6, "cucumber": 6, "squash": 2.5, "pumpkin": 2,
        "watermelon": 1.5, "cantaloupe": 1.5, "corn": 7, "snapbean": 2, "limabean": 2, "southernpea": 2.5,
        "sweetpotato": 1.5, "malabar": 6, "roselle": 6, "sunflower": 8, "basil": 2, "strawberry": 1, "blackberry": 5,
        "broccoli": 2.5, "cabbage": 1.5, "cauliflower": 2, "collards": 3, "kale": 2.5, "mustard": 1.5,
        "lettuce": 1, "spinach": 1, "chard": 2, "peas": 4, "beet": 1, "carrot": 1, "radish": 0.7, "turnip": 1,
        "onion": 1.5, "greenonion": 1.5, "garlic": 2, "potato": 2, "cilantro": 2, "dill": 3, "parsley": 1,
        "celery": 2, "chives": 1, "mint": 2, "pennyroyal": 1, "lemonmint": 2.5, "anise": 2, "yarrow": 2.5, "rosemary": 4,
        "thyme": 1, "sage": 2, "lavender": 2, "lemongrass": 4, "borage": 2.5, "calendula": 1.5, "echinacea": 2.5,
        "brusselssprouts": 3, "leek": 2, "butterflyweed": 2.5, "cleome": 4.5, "englishdaisy": 0.5,
    ]

    /// Months a crop occupies the ground, starting with the planting month.
    static func growthMonths(_ crop: Crop, plantMonth: Int) -> [Int] {
        let n = max(1, Int((Double(crop.daysToMaturity.upperBound) / 30).rounded(.up)))
        return (0..<n).map { (plantMonth - 1 + $0) % 12 + 1 }
    }
}

struct EffectiveSun {
    let average: Double
    let lowest: Double
    let lowestMonth: Int
    let measured: Bool
    let window: String?
}

extension SunExposure {
    /// Modeled direct sun for one month (15th), averaged over the bed's center and corners.
    static func monthlyModelHours(_ bed: GardenBed, month: Int, frame: LocalFrame, casters: [ShadeCaster]) -> Double {
        bedSunHours(bed, frame: frame, period: .month(month), casters: casters)
    }

    static func monthlyModelHours(at p: SIMD2<Double>, month: Int, latitude: Double, longitude: Double, casters: [ShadeCaster]) -> Double {
        averageSunHours(at: p, period: .month(month), latitude: latitude, longitude: longitude, casters: casters)
    }

    /// Sun a crop actually gets in this bed across its growing months. Measured zone data wins; the model fills gaps.
    static func effective(for crop: Crop, in bed: GardenBed, plantMonth: Int, frame: LocalFrame, casters: [ShadeCaster]) -> EffectiveSun {
        let months = CropDatabase.growthMonths(crop, plantMonth: plantMonth)
        var usedMeasured = false
        let values: [(Int, Double)] = months.map { m in
            if let h = bed.sunZone?.hours(month: m) { usedMeasured = true; return (m, h) }
            return (m, monthlyModelHours(bed, month: m, frame: frame, casters: casters))
        }
        let low = values.min { $0.1 < $1.1 } ?? (plantMonth, 0)
        return EffectiveSun(average: values.map(\.1).reduce(0, +) / Double(max(values.count, 1)),
                            lowest: low.1, lowestMonth: low.0, measured: usedMeasured,
                            window: bed.sunZone?.window(month: plantMonth))
    }
}
