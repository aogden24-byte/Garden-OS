import CoreLocation
// Dumps the Swift knowledge bases to JSON so the Home Assistant integration uses identical data.
// Run: tools/dump_data.sh
import Foundation

func md(_ m: AlmanacData.MonthDay) -> [String: Int] { ["month": m.month, "day": m.day] }
func win(_ w: AlmanacData.Window?) -> Any { w.map { ["start": md($0.start), "end": md($0.end)] } ?? NSNull() }
let iso = ISO8601DateFormatter()

let crops: [[String: Any]] = CropDatabase.all.map { c in
    let t = PlantTraits.of(c)
    return ["id": c.id, "name": c.name, "family": c.family.rawValue, "season": c.season.rawValue, "plant_months": c.plantMonths,
     "method": c.method.rawValue, "days_to_maturity": [c.daysToMaturity.lowerBound, c.daysToMaturity.upperBound],
     "spacing_in": c.spacingIn, "min_sun_hours": c.minSunHours, "ideal_sun_hours": c.idealSunHours,
     "ph": [c.pH.lowerBound, c.pH.upperBound], "kc": [c.kc.initial, c.kc.mid, c.kc.late], "root_depth_in": c.rootDepthIn,
     "seed_longevity": c.seedLongevity, "moon_group": c.moonGroup == .aboveGround ? "above" : "below",
     "frost_tender": c.frostTender, "pests": c.pests, "tip": c.tip,
     "mature_height_ft": CropDatabase.matureHeightFt[c.id] ?? 2,
     "price_per_lb": Finance.defaultPricePerLb[c.id] ?? 3, "yield_per_plant_lbs": Finance.yieldPerPlantLbs[c.id] ?? 1,
     "harvest_signs": Education.harvestSigns[c.id] ?? "",
     "edible": t.edible ?? "", "medicinal": t.medicinal ?? "", "good_with": t.goodWith, "keep_from": t.keepFrom,
     "neighbor_note": t.neighborNote ?? "", "caution": t.caution ?? "", "pets": t.pets.map { ($0.safe ? "Pet safe: " : "Toxic to pets: ") + $0.note } ?? "", "tags": t.tags.map(\.rawValue)]
}
let pests: [[String: Any]] = PestDatabase.all.map { p in
    ["id": p.id, "name": p.name, "kind": p.kind.rawValue, "peak_months": p.peakMonths, "signs": p.signs,
     "prevention": p.prevention, "mechanical": p.mechanical, "biological": p.biological,
     "organic": p.organic.map { ["product": $0.product, "note": $0.note] },
     "conventional": p.conventional.map { ["product": $0.product, "note": $0.note] }]
}
let critters: [[String: Any]] = PestDatabase.critters.map { c in
    ["id": c.id, "name": c.name, "targets": c.targets, "signs": c.signs, "exclusion": c.exclusion,
     "habitat": c.habitat, "control": c.control, "avoid": c.avoid]
}
let spring: [String: Any] = AlmanacData.springWindows.mapValues { w in
    ["start_indoors": win(w.startIndoors), "transplant": win(w.transplant), "direct_sow": win(w.directSow)]
}
let zones: [[String: Any]] = SunZoneSeed.zones().map { z in
    ["name": z.name, "area": z.area, "monthly_hours": z.monthlyHours, "sun_windows": z.sunWindows,
     "measured_months": z.measuredMonths, "source": z.source, "panel_shade_risk": z.panelShadeRisk,
     "notes": z.notes, "sort_order": z.sortOrder]
}
let out: [String: Any] = [
    "generated": iso.string(from: .now),
    "crops": crops, "pests": pests, "critters": critters, "spray_rules": PestDatabase.sprayRules,
    "almanac": [
        "retrieved": AlmanacData.retrieved, "station": AlmanacData.station,
        "last_spring_frost": md(AlmanacData.lastSpringFrost), "first_fall_frost": md(AlmanacData.firstFallFrost),
        "growing_season_days": AlmanacData.growingSeasonDays, "spring_windows": spring,
        "forecast": AlmanacData.forecast.map { ["source": $0.source, "start": iso.string(from: $0.start), "end": iso.string(from: $0.end), "summary": $0.summary, "cold": $0.cold, "wet": $0.wet] },
        "monthly": AlmanacData.monthlyOutlook.map { ["month": $0.month, "text": $0.text] },
        "seasonal": AlmanacData.seasonalSummary, "implications": AlmanacData.gardenImplications,
    ],
    "default_zones": zones,
    "water_rate_per_kgal": Finance.defaultWaterRatePerKgal,
]
let data = try JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys])
try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("wrote \(crops.count) crops, \(pests.count) pests, \(critters.count) critters")
