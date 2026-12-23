import Foundation

enum Viability: String {
    case good = "Good", declining = "Declining", test = "Test first", poor = "Likely poor"

    var color: String {
        switch self { case .good: "green"; case .declining: "yellow"; case .test: "orange"; case .poor: "red" }
    }
}

extension SeedPacket {
    /// Estimated germination: about 90% within the crop's longevity, then dropping about 20 points a year.
    var estimatedGermination: Double {
        if let g = germTestPercent { return g / 100 }
        let life = Double(crop?.seedLongevity ?? 3)
        let over = Double(ageYears) - life
        return over <= 0 ? 0.9 : max(0.05, 0.9 - 0.2 * over)
    }

    var viability: Viability {
        let g = estimatedGermination
        switch g {
        case 0.75...: return .good
        case 0.5..<0.75: return .declining
        case 0.25..<0.5: return .test
        default: return .poor
        }
    }

    var sowingAdvice: String {
        switch viability {
        case .good: "Sow at the normal rate."
        case .declining: "Sow 1.5–2× thicker and thin later. Use these first."
        case .test: "Do a paper-towel test with 10 seeds before relying on them."
        case .poor: "Likely mostly dead. Test it, and order fresh seed as a backup."
        }
    }
}

struct BedFit: Identifiable {
    var id: String { bedName }
    let bedName: String
    let sunHours: Double
    let score: Double
    let reasons: [String]
}

struct PlantingRecommendation: Identifiable {
    var id: String { crop.id }
    let crop: Crop
    let ufInWindow: Bool
    let almanacWindowText: String?
    let almanacInWindow: Bool
    /// Which Almanac action is open today ("Start indoors", "Transplant", "Direct sow").
    let almanacOpenAction: String?
    /// True when it's time to put this crop in the ground, not only to start seed indoors.
    var canPlantOutNow: Bool { ufInWindow || (almanacOpenAction != nil && almanacOpenAction != "Start indoors") }
    let almanacUpcoming: String?
    let seeds: [SeedPacket]
    let bestBeds: [BedFit]
    let moonDates: [ClosedRange<Date>]
    let cautions: [String]

    var priority: Double {
        var p = 0.0
        if ufInWindow { p += 2 }
        if almanacInWindow { p += 1.5 }
        if !seeds.isEmpty { p += 2 }
        if let s = seeds.first, s.viability == .declining { p += 0.5 } // use aging seed first
        if let b = bestBeds.first { p += b.score / 10 }
        let profile = GardenProfile.current
        if profile.favoriteCrops.contains(crop.id) { p += profile.goal == .favorites ? 4 : 2 }
        switch profile.goal {
        case .maxValue: p += min(Finance.valueDensity(crop).perSqFtMonth / 2, 3)
        case .maxPounds:
            let spacing = max(Double(crop.spacingIn) / 12, 0.33)
            p += min((Finance.yieldPerPlantLbs[crop.id] ?? 1) / (spacing * spacing) / 2, 3)
        case .favorites, .balanced: break
        }
        return p
    }
}

@MainActor
enum RecommendationEngine {
    static func nextPlantingMonth(_ crop: Crop, from date: Date = .now) -> Int? {
        let m = Calendar.current.component(.month, from: date)
        return (0..<12).map { (m - 1 + $0) % 12 + 1 }.first { crop.plantMonths.contains($0) }
    }

    static func rankBeds(for crop: Crop, beds: [GardenBed], frame: LocalFrame, casters: [ShadeCaster], month: Int) -> [BedFit] {
        return beds.map { bed in
            let eff = SunExposure.effective(for: crop, in: bed, plantMonth: month, frame: frame, casters: casters)
            let sun = eff.average
            var score = 0.0
            var reasons: [String] = []
            let tag = eff.measured ? "measured" : "estimated"
            // Sun fit, judged across the months the crop is in the ground.
            if sun >= crop.idealSunHours {
                score += 5; reasons.append("\(sun.oneDecimal) h sun, \(tag) (ideal ≥ \(Int(crop.idealSunHours)) h)")
            } else if sun >= crop.minSunHours {
                score += 3.5; reasons.append("\(sun.oneDecimal) h sun, \(tag) (meets the \(Int(crop.minSunHours)) h minimum)")
            } else {
                score -= 3 * (crop.minSunHours - sun); reasons.append("Only \(sun.oneDecimal) h sun, \(tag) (needs \(Int(crop.minSunHours)) h)")
            }
            if eff.lowest < crop.minSunHours && sun >= crop.minSunHours {
                score -= 1; reasons.append("Dips to \(eff.lowest.oneDecimal) h in \(Calendar.current.shortMonthSymbols[eff.lowestMonth - 1])")
            }
            if let w = eff.window { reasons.append("Sun \(w)") }
            // Solar-panel clearance for beds between the house and the panels.
            if let zone = bed.sunZone, zone.panelShadeRisk {
                let h = CropDatabase.matureHeightFt[crop.id] ?? 2
                if let limit = zone.maxPlantHeightFt {
                    if h > limit { score -= 4; reasons.append("Grows ~\(h.oneDecimal) ft, which would shade the panels (limit \(limit.oneDecimal) ft)") }
                } else if h >= 3 {
                    score -= 1; reasons.append("Grows ~\(h.oneDecimal) ft. Check panel clearance")
                }
            }
            // Heat-sensitive greens planted late benefit from afternoon shade.
            if crop.season == .cool && [2, 3, 9].contains(month) && sun > crop.idealSunHours + 2 {
                score -= 1; reasons.append("Hot spot. Expect early bolting this late in the season")
            }
            // Soil pH fit
            if let soil = bed.soil {
                if crop.pH.contains(soil.pH) { score += 2; reasons.append("pH \(String(format: "%.1f", soil.pH)) fits") }
                else { score -= 1.5; reasons.append("pH \(String(format: "%.1f", soil.pH)) is outside \(String(format: "%.1f–%.1f", crop.pH.lowerBound, crop.pH.upperBound))") }
                if soil.organicMatterPct >= 4 { score += 1 }
            }
            // Crop rotation: avoid the same family as the last planting in this bed.
            let recent = bed.plantings.sorted { $0.datePlanted > $1.datePlanted }.prefix(3).compactMap { $0.crop }
            if recent.contains(where: { $0.family == crop.family }) {
                score -= 2; reasons.append("Rotate: \(crop.family.rawValue.components(separatedBy: " (").first ?? "") grew here recently")
            } else if recent.contains(where: { $0.family == .legume }) && crop.family != .legume {
                score += 1; reasons.append("Follows legumes (bonus nitrogen)")
            }
            // Free space
            let used = bed.activePlantings.reduce(0.0) { acc, p in
                let s = Double(p.crop?.spacingIn ?? 12) / 12
                return acc + Double(p.quantity) * s * s
            }
            let free = bed.areaSqFt - used
            if free <= 0 { score -= 4; reasons.append("Bed is full") }
            else { reasons.append("\(Int(free)) sq ft free") }
            return BedFit(bedName: bed.name, sunHours: sun, score: score, reasons: reasons)
        }
        .sorted { $0.score > $1.score }
    }

    static func cautions(for crop: Crop, weather: WeatherService, date: Date) -> [String] {
        var out: [String] = []
        let next7 = weather.forecast.prefix(7)
        if crop.frostTender, let low = next7.map(\.lowF).min(), low <= 38 {
            out.append("Forecast low \(Int(low))°F. Wait, or be ready with frost cloth.")
        }
        if crop.season == .cool, let high = next7.map(\.highF).max(), high >= 88 {
            out.append("Highs near \(Int(high))°F slow germination and cause bolting. Shade-cloth the seedbed.")
        }
        for f in AlmanacData.forecast where f.end >= date && f.start <= Calendar.current.date(byAdding: .day, value: 14, to: date)! {
            if f.cold && crop.frostTender { out.append("Almanac: \(f.summary) (\(f.start.formatted(.dateTime.month().day()))–\(f.end.formatted(.dateTime.month().day())))") }
            if f.wet && [.cucurbit, .nightshade].contains(crop.family) { out.append("Almanac wet spell \(f.start.formatted(.dateTime.month().day())). Use preventive fungicide and good airflow.") }
        }
        // Warm-season transplants before the Almanac's average last frost (Feb 4).
        let lastFrost = AlmanacData.lastSpringFrost.date(inYear: Calendar.current.component(.year, from: date))
        if crop.frostTender && date < lastFrost {
            out.append("Before the Almanac's average last frost (\(AlmanacData.lastSpringFrost.text)). Protect early plantings.")
        }
        return Array(NSOrderedSet(array: out)) as? [String] ?? out
    }

    static func recommendations(date: Date, beds: [GardenBed], seeds: [SeedPacket], frame: LocalFrame,
                                casters: [ShadeCaster], weather: WeatherService, horizonDays: Int = 21) -> [PlantingRecommendation] {
        let month = Calendar.current.component(.month, from: date)
        let horizon = Calendar.current.date(byAdding: .day, value: horizonDays, to: date)!
        return CropDatabase.all.compactMap { crop in
            let uf = crop.isPlantable(month: month)
            let windows = AlmanacData.springWindows[crop.id]
            let all = [windows?.startIndoors.map { ("Start indoors", $0) }, windows?.transplant.map { ("Transplant", $0) }, windows?.directSow.map { ("Direct sow", $0) }].compactMap { $0 }
            let inNow = all.first { $0.1.contains(date) }
            let upcoming = all.filter { !$0.1.contains(date) }.map { ($0.0, $0.1, $0.1.nextStart(after: date)) }.filter { $0.2 <= horizon }.min { $0.2 < $1.2 }
            guard uf || inNow != nil || upcoming != nil else { return nil }
            if GardenProfile.current.avoidCrops.contains(crop.id) { return nil }
            let mySeeds = seeds.filter { $0.cropID == crop.id && $0.quantity > 0 }.sorted { $0.packedForYear < $1.packedForYear }
            return PlantingRecommendation(
                crop: crop, ufInWindow: uf,
                almanacWindowText: all.isEmpty ? nil : all.map { "\($0.0): \($0.1.text)" }.joined(separator: " · "),
                almanacInWindow: inNow != nil,
                almanacOpenAction: inNow?.0,
                almanacUpcoming: upcoming.map { "\($0.0) window opens \($0.2.formatted(.dateTime.month().day()))" } ?? inNow.map { "Now: \($0.0.lowercased()) (\($0.1.text))" },
                seeds: mySeeds,
                bestBeds: Array(rankBeds(for: crop, beds: beds, frame: frame, casters: casters, month: month).prefix(3)),
                moonDates: Array(MoonCalculator.favorableRanges(.forGroup(crop.moonGroup), from: date, days: 45).prefix(3)),
                cautions: cautions(for: crop, weather: weather, date: date))
        }
        .sorted { $0.priority > $1.priority }
    }
}
