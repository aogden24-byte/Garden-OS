import Foundation
import SwiftData

/// FAO-56 style soil-water bucket per bed: depletion grows with Kc × ET0 and shrinks with rain and irrigation.
struct BedWaterStatus: Identifiable {
    let id: PersistentIdentifierWrapper
    let bedName: String
    let cropNames: [String]
    let kc: Double
    let rootDepthIn: Double
    let availableWaterIn: Double   // total available water in root zone
    let depletionIn: Double        // current deficit below field capacity
    let last7NeedIn: Double
    let last7RainIn: Double
    let last7IrrigationIn: Double
    let forecastRain48hIn: Double
    let forecastChance48h: Double

    var allowableDepletionIn: Double { availableWaterIn * 0.5 }
    var percentFull: Double { max(0, 1 - depletionIn / max(availableWaterIn, 0.01)) }

    enum Action { case waterNow, waterSoon, rainExpected, ok, noCrops }

    var action: Action {
        if cropNames.isEmpty { return .noCrops }
        if depletionIn >= allowableDepletionIn {
            return (forecastRain48hIn >= depletionIn * 0.8 && forecastChance48h >= 60) ? .rainExpected : .waterNow
        }
        if depletionIn >= allowableDepletionIn * 0.7 { return forecastRain48hIn > 0.25 ? .rainExpected : .waterSoon }
        return .ok
    }

    var recommendation: String {
        switch action {
        case .noCrops: return "No active plantings."
        case .waterNow: return "Water today: apply about \(String(format: "%.2f", applyIn))\" (≈ \(gallonsText)) by \(GardenProfile.current.irrigation.label.lowercased())."
        case .waterSoon: return "Water within 1–2 days if no rain."
        case .rainExpected: return "Hold off. \(String(format: "%.2f", forecastRain48hIn))\" of rain forecast within 48 h."
        case .ok: return "Soil moisture is adequate."
        }
    }

    var bedAreaSqFt: Double = 0
    /// Water to apply, grossed up for your irrigation method's losses.
    var applyIn: Double { depletionIn / GardenProfile.current.irrigation.efficiency }
    /// 1 inch over 1 sq ft ≈ 0.623 gal
    var gallonsText: String { "\(Int((applyIn * bedAreaSqFt * 0.623).rounded())) gal" }
}

/// Lets the view diff statuses without exposing SwiftData identifiers to non-main contexts.
struct PersistentIdentifierWrapper: Hashable { let raw: String }

enum WaterBalance {
    /// Available water capacity (inches of water per inch of soil) from texture, boosted by organic matter.
    static func awc(for soil: SoilProfile?) -> Double {
        guard let s = soil else { return 0.06 } // default: Florida fine sand
        let base: Double
        switch SoilAnalysis.textureClass(sand: s.sandPct, silt: s.siltPct, clay: s.clayPct) {
        case .sand: base = 0.05
        case .loamySand: base = 0.08
        case .sandyLoam: base = 0.12
        case .loam, .siltLoam: base = 0.17
        case .sandyClayLoam, .clayLoam: base = 0.16
        case .clay: base = 0.15
        }
        // Each 1% OM adds about 0.01 in/in in sandy soils (cap the gain).
        return base + min(s.organicMatterPct, 10) * 0.01
    }

    static func status(for bed: GardenBed, weather: [DailyWeather], gaugeReadings: [RainGaugeReading], today: Date = .now) -> BedWaterStatus {
        let cal = Calendar.current
        let active = bed.activePlantings
        let crops = active.compactMap { $0.crop }
        let kc = active.compactMap { p in p.crop.map { $0.kc(daysSincePlanting: p.daysSincePlanting) } }.max() ?? 0
        let root = min(crops.map(\.rootDepthIn).max() ?? 12, bed.isRaised ? 12 : 24)
        let taw = awc(for: bed.soil) * root
        let gauge = Dictionary(gaugeReadings.map { (cal.startOfDay(for: $0.date), $0.inches) }, uniquingKeysWith: { a, _ in a })
        let past = weather.filter { $0.date <= cal.startOfDay(for: today) }.sorted { $0.date < $1.date }

        let profile = GardenProfile.current
        var depletion = 0.0 // assume field capacity at the start of the record
        var need7 = 0.0, rain7 = 0.0, irr7 = 0.0
        let weekAgo = cal.date(byAdding: .day, value: -7, to: today)!
        for day in past {
            let rain = gauge[cal.startOfDay(for: day.date)] ?? day.rainIn
            // Light showers under 0.1" mostly evaporate off mulch and leaves.
            let effectiveRain = rain < 0.1 ? 0 : rain * 0.9
            // Logged amounts are what you applied; only the efficient share reaches the roots.
            let irrigation = bed.waterLogs.filter { cal.isDate($0.date, inSameDayAs: day.date) }.reduce(0) { $0 + $1.inches } * profile.irrigation.efficiency
            // Mulch cuts soil evaporation by about 10% of crop water use.
            let etc = kc * day.et0In * (profile.mulched ? 0.9 : 1)
            depletion = min(taw, max(0, depletion + etc - effectiveRain - irrigation))
            if day.date >= weekAgo {
                need7 += etc; rain7 += rain; irr7 += irrigation
            }
        }
        let next48 = weather.filter { $0.date > cal.startOfDay(for: today) }.sorted { $0.date < $1.date }.prefix(2)
        var s = BedWaterStatus(
            id: .init(raw: "\(bed.persistentModelID)"),
            bedName: bed.name, cropNames: crops.map(\.name), kc: kc, rootDepthIn: root,
            availableWaterIn: taw, depletionIn: depletion, last7NeedIn: need7, last7RainIn: rain7,
            last7IrrigationIn: irr7,
            forecastRain48hIn: next48.reduce(0) { $0 + $1.rainIn },
            forecastChance48h: next48.compactMap(\.rainChance).max() ?? 0)
        s.bedAreaSqFt = bed.areaSqFt
        return s
    }
}
