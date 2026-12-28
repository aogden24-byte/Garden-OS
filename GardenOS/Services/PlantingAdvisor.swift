import Foundation
import SwiftData

/// Where something is about to be planted: one of the beds, or a spot in the yard (meters east and north of the house).
enum PlantSpot: Hashable {
    case bed(PersistentIdentifier)
    case ground(SIMD2<Double>)
}

/// How well a crop suits a place at this time of year.
enum PlantFit {
    case good, fair, poor
}

struct PlantTip: Identifiable {
    let topic: String
    let symbol: String
    let text: String
    var id: String { topic + text }
}

struct PlantAdvice {
    let crop: Crop
    let fit: PlantFit
    let headline: String
    /// What's against it, worst first. Empty when the fit is good.
    let problems: [String]
    let tips: [PlantTip]
    /// Weather in the next two weeks that matters, from the forecast and the Almanac.
    let cautions: [String]
    let sun: EffectiveSun
    /// The month the advice is judged for: now, or the next planting window when now is out of season.
    let judgedMonth: Int
}

struct PlantAlternative: Identifiable {
    var id: String { crop.id }
    let crop: Crop
    let sunHours: Double
    /// Packets in the Seed Vault with seed left, oldest first.
    let seeds: [SeedPacket]
    /// Usually sold as starter plants at Lowe's, Home Depot and Ace in season.
    let atGardenCenters: Bool
    let why: String
    let score: Double
}

struct StoreLink: Identifiable {
    let name: String
    let url: URL
    var id: String { name }
}

/// What Garden OS knows about a place before judging a crop against it. Built once per spot, because the sun numbers are the slow part.
struct PlaceFacts {
    let spot: PlantSpot
    let bed: GardenBed?
    let point: SIMD2<Double>
    let zone: SunZone?
    let soil: SoilProfile?
    /// Direct sun per day for each month (index month − 1): the measured zone's numbers where it has them, the estimate elsewhere.
    let monthlyHours: [Double]
    let measuredMonths: Set<Int>

    /// "Bed 1", or "this spot" for open ground.
    var name: String { bed?.name ?? "this spot" }

    /// Sun a crop would get here across its growing months, starting from `plantMonth`.
    func sun(for crop: Crop, plantMonth: Int) -> EffectiveSun {
        let months = CropDatabase.growthMonths(crop, plantMonth: plantMonth)
        let values = months.map { ($0, monthlyHours[$0 - 1]) }
        let low = values.min { $0.1 < $1.1 } ?? (plantMonth, 0)
        return EffectiveSun(average: values.map(\.1).reduce(0, +) / Double(max(values.count, 1)),
                            lowest: low.1, lowestMonth: low.0,
                            measured: values.contains { measuredMonths.contains($0.0) },
                            window: zone?.window(month: plantMonth))
    }
}

/// Judges one crop against one place: the sun it would get, the soil, the space, the time of year and the weather ahead.
/// Also suggests what would do better there, from the Seed Vault and from what garden centers usually carry.
@MainActor
enum PlantingAdvisor {
    /// Crops that Lowe's, Home Depot and Ace in Central Florida usually sell as starter plants in season.
    /// A typical list, not today's shelf: the window says so.
    static let gardenCenterCrops: Set<String> = [
        "tomato", "pepper", "eggplant", "cucumber", "squash", "watermelon", "cantaloupe", "okra", "basil", "strawberry", "blackberry",
        "broccoli", "cabbage", "cauliflower", "collards", "kale", "mustard", "lettuce", "chard", "spinach", "onion", "greenonion",
        "cilantro", "dill", "parsley", "chives", "mint", "rosemary", "thyme", "sage", "lavender", "lemongrass", "echinacea", "yarrow",
    ]

    /// Typical daily water loss from a well-watered lawn in Orlando, inches per day by month. Used when there's no forecast to go on.
    private static let typicalLawnWaterInPerDay: [Double] = [0.08, 0.10, 0.14, 0.17, 0.19, 0.18, 0.18, 0.17, 0.15, 0.12, 0.09, 0.08]

    /// "Pepper (sweet & hot)" → "Pepper", "Summer squash / zucchini" → "Summer squash".
    static func shortName(_ crop: Crop) -> String {
        crop.name.components(separatedBy: CharacterSet(charactersIn: "(/")).first?.trimmingCharacters(in: .whitespaces) ?? crop.name
    }

    /// Store searches for a crop's plants. Garden OS can't see stock, so these open each store's own search.
    static func storeLinks(for crop: Crop) -> [StoreLink] {
        let q = "\(shortName(crop)) plants"
        let enc = q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? q
        return [("Lowe's", "https://www.lowes.com/search?searchTerm=\(enc)"),
                ("Home Depot", "https://www.homedepot.com/s/\(enc)"),
                ("Ace Hardware", "https://www.acehardware.com/search?query=\(enc)")]
            .compactMap { name, s in URL(string: s).map { StoreLink(name: name, url: $0) } }
    }

    // MARK: The place

    static func facts(for spot: PlantSpot, beds: [GardenBed], zones: [SunZone], soils: [SoilProfile],
                      frame: LocalFrame, casters: [ShadeCaster]) -> PlaceFacts? {
        var measured = Set<Int>()
        switch spot {
        case .bed(let id):
            guard let bed = beds.first(where: { $0.persistentModelID == id }) else { return nil }
            let hours = (1...12).map { m -> Double in
                if let h = bed.sunZone?.hours(month: m) { measured.insert(m); return h }
                return SunExposure.monthlyModelHours(bed, month: m, frame: frame, casters: casters)
            }
            return PlaceFacts(spot: spot, bed: bed, point: frame.toXY(bed.coordinate), zone: bed.sunZone, soil: bed.soil ?? soils.first,
                              monthlyHours: hours, measuredMonths: measured)
        case .ground(let p):
            let zone = ZonePlacement.zone(at: p, zones: zones, frame: frame)
            let hours = (1...12).map { m -> Double in
                if let h = zone?.hours(month: m) { measured.insert(m); return h }
                return SunExposure.monthlyModelHours(at: p, month: m, latitude: Home.latitude, longitude: Home.longitude, casters: casters)
            }
            return PlaceFacts(spot: spot, bed: nil, point: p, zone: zone, soil: soils.first, monthlyHours: hours, measuredMonths: measured)
        }
    }

    // MARK: The verdict

    static func advice(for crop: Crop, at place: PlaceFacts, date: Date, weather: WeatherService) -> PlantAdvice {
        let cal = Calendar.current
        let month = cal.component(.month, from: date)
        var problems: [(text: String, fit: PlantFit)] = []
        var tips: [PlantTip] = []

        // When. Out of season, the rest is judged for the next window so the sun numbers mean something.
        let windows = AlmanacData.springWindows[crop.id]
        let openNow = [windows?.transplant, windows?.directSow].compactMap { $0 }.first { $0.contains(date) }
        let plantableNow = crop.isPlantable(month: month) || openNow != nil
        let next = RecommendationEngine.nextPlantingMonth(crop, from: date) ?? month
        let judged = plantableNow ? month : next
        let monthName = cal.monthSymbols[month - 1]
        if plantableNow {
            var t = "\(monthName) is inside the Central Florida planting window (\(crop.plantMonthsText))."
            if !crop.isPlantable(month: month % 12 + 1) && openNow == nil { t += " It's the last month of the window, so get it in soon." }
            if let w = openNow { t += " The Almanac's \(w == windows?.transplant ? "transplant" : "sowing") dates are \(w.text)." }
            tips.append(PlantTip(topic: "When", symbol: "calendar", text: t))
        } else {
            let away = (next - month + 12) % 12
            let nextName = cal.monthSymbols[next - 1]
            var t = "It's \(monthName), and \(crop.name) goes in the ground here \(crop.plantMonthsText). The next window opens in \(nextName)"
            t += away <= 1 ? ", so hold off a few weeks." : "."
            let indoors = windows?.startIndoors?.contains(date) == true
            if indoors, let w = windows?.transplant { t += " You can start seed indoors now and set the plants out \(w.text)." }
            problems.append((t, away <= 1 || indoors ? .fair : .poor))
        }

        // How to start
        var how = switch crop.method {
        case .transplant: "Start from starter plants (transplants) rather than seed in the ground."
        case .direct: "Sow seed straight into the ground."
        case .either: "Seed in the ground or starter plants both work."
        case .vegetative: "Planted from slips, sets or cloves, not seed."
        }
        if gardenCenterCrops.contains(crop.id), crop.method != .direct {
            how += " Lowe's, Home Depot and Ace usually have \(shortName(crop).lowercased()) plants in season."
        }
        tips.append(PlantTip(topic: "How to start", symbol: "leaf", text: how))

        // Sun, judged across the months the crop would be in the ground.
        let sun = place.sun(for: crop, plantMonth: judged)
        let tag = sun.measured ? "measured" : "estimated"
        let when = judged == month ? "while it grows" : "over its growing months from \(cal.monthSymbols[judged - 1])"
        let h = sun.average
        if h >= crop.idealSunHours {
            tips.append(PlantTip(topic: "Sun", symbol: "sun.max.fill",
                                 text: "About \(h.oneDecimal) h of direct sun a day \(when), \(tag). Plenty: \(crop.name) does best with \(Int(crop.idealSunHours)) h or more."))
        } else if h >= crop.minSunHours {
            tips.append(PlantTip(topic: "Sun", symbol: "sun.max",
                                 text: "About \(h.oneDecimal) h of direct sun a day \(when), \(tag). Enough (it needs \(Int(crop.minSunHours)) h), though more sun would mean a bigger harvest."))
        } else {
            let short = crop.minSunHours - h
            problems.append(("Only about \(h.oneDecimal) h of direct sun a day \(when), \(tag). \(crop.name) needs at least \(Int(crop.minSunHours)) h, so "
                             + (short > 1.5 ? "it would grow leggy and give very little." : "expect a smaller harvest."),
                             short > 1.5 ? .poor : .fair))
        }
        if sun.lowest < crop.minSunHours, h >= crop.minSunHours {
            tips.append(PlantTip(topic: "Sun", symbol: "sun.min",
                                 text: "Dips to \(sun.lowest.oneDecimal) h in \(cal.monthSymbols[sun.lowestMonth - 1]) as the sun sits lower. Growth slows then."))
        }
        if let w = sun.window {
            tips.append(PlantTip(topic: "Sun", symbol: "clock", text: "Direct sun here runs \(w) in \(cal.monthSymbols[judged - 1])."))
        }
        if crop.season == .cool, [2, 3, 9].contains(judged), h > crop.idealSunHours + 2 {
            tips.append(PlantTip(topic: "Sun", symbol: "thermometer.sun",
                                 text: "A hot, bright spot for a cool-season crop this late in its season: expect it to bolt (go to seed) early. Afternoon shade cloth helps."))
        }

        // Solar-panel clearance for places between the house and the panels.
        let height = CropDatabase.matureHeightFt[crop.id] ?? 2
        if let zone = place.zone, zone.panelShadeRisk {
            if let limit = zone.maxPlantHeightFt {
                if height > limit {
                    problems.append(("Grows about \(height.formatted()) ft tall. Anything over \(limit.formatted()) ft here would shade the solar panels.", .poor))
                }
            } else if height >= 3 {
                tips.append(PlantTip(topic: "Solar panels", symbol: "sun.horizon",
                                     text: "Grows about \(height.formatted()) ft tall. Check that it won't shade the solar panels from here."))
            }
        }

        // Soil
        if let soil = place.soil {
            let texture = SoilAnalysis.textureClass(sand: soil.sandPct, silt: soil.siltPct, clay: soil.clayPct)
            let pHText = String(format: "%.1f", soil.pH)
            let likes = String(format: "%.1f–%.1f", crop.pH.lowerBound, crop.pH.upperBound)
            if crop.pH.contains(soil.pH) {
                tips.append(PlantTip(topic: "Soil", symbol: "testtube.2", text: "Soil pH \(pHText) suits it (it likes \(likes))."))
            } else if soil.pH < crop.pH.lowerBound {
                let t = "Soil pH \(pHText) is more acidic than \(crop.name) likes (\(likes)). Mix in garden lime a few weeks before planting, plus plenty of compost."
                if crop.pH.lowerBound - soil.pH > 0.5 { problems.append((t, .fair)) } else { tips.append(PlantTip(topic: "Soil", symbol: "testtube.2", text: t)) }
            } else {
                let t = "Soil pH \(pHText) is more alkaline than \(crop.name) likes (\(likes)). Work in compost or peat; elemental sulfur is the slower, lasting fix."
                if soil.pH - crop.pH.upperBound > 0.5 { problems.append((t, .fair)) } else { tips.append(PlantTip(topic: "Soil", symbol: "testtube.2", text: t)) }
            }
            switch texture {
            case .sand, .loamySand:
                tips.append(PlantTip(topic: "Soil", symbol: "square.stack.3d.down.right",
                                     text: "Sandy soil drains fast and holds little food. Mix 2–3 in of compost into the top 6–8 in before planting and keep 2–3 in of mulch on top."))
            case .clay, .clayLoam:
                tips.append(PlantTip(topic: "Soil", symbol: "square.stack.3d.down.right",
                                     text: "Heavy soil holds water. Go easy on watering and add compost to loosen it."))
            default:
                if soil.organicMatterPct < 2 {
                    tips.append(PlantTip(topic: "Soil", symbol: "square.stack.3d.down.right",
                                         text: "Low in organic matter (\(soil.organicMatterPct.oneDecimal)%). Compost helps it hold water and feed the plant."))
                }
            }
            if !soil.labTested {
                tips.append(PlantTip(topic: "Soil", symbol: "questionmark.circle",
                                     text: "These soil numbers aren't from a lab test (“\(soil.name)”). A mail-in soil test would make this advice sharper."))
            }
        } else {
            tips.append(PlantTip(topic: "Soil", symbol: "testtube.2", text: "No soil profile for this spot yet. Add one under Care → Soil to get pH and texture advice."))
        }

        // Water: the crop's share of what a lawn would lose, from the forecast when planting now.
        let months = CropDatabase.growthMonths(crop, plantMonth: judged)
        let forecast = weather.forecast.map(\.et0In)
        let lawnPerDay = judged == month && !forecast.isEmpty
            ? forecast.reduce(0, +) / Double(forecast.count)
            : months.map { typicalLawnWaterInPerDay[$0 - 1] }.reduce(0, +) / Double(months.count)
        let weekly = crop.kc.mid * lawnPerDay * 7
        let sandy = WaterBalance.awc(for: place.soil) <= 0.08
        var water = "Once it's established, about \(weekly.oneDecimal) in of water a week, rain included, "
        water += sandy ? "split into 2–3 waterings because sandy soil drains fast." : "in 1–2 deep waterings."
        water += " For the first 2 weeks keep the top inch damp with a light watering every day or two."
        if place.bed?.isRaised == true { water += " Raised beds dry out faster than the ground." }
        water += " Roots reach about \(Int(crop.rootDepthIn)) in down."
        tips.append(PlantTip(topic: "Water", symbol: "drop.fill", text: water))

        // Space and what grew there before (beds only).
        if let bed = place.bed {
            let used = bed.activePlantings.reduce(0.0) { acc, p in
                let s = Double(p.crop?.spacingIn ?? 12) / 12
                return acc + Double(p.quantity) * s * s
            }
            let free = bed.areaSqFt - used
            let each = pow(max(Double(crop.spacingIn) / 12, 0.33), 2)
            if free <= 0 {
                let growing = Array(Set(bed.activePlantings.compactMap { $0.crop?.name })).sorted()
                problems.append(("\(bed.name) is full" + (growing.isEmpty ? "." : ": \(growing.formatted(.list(type: .and))) take up the space.")
                                 + " Finish something first, or pick another bed.", .fair))
            } else {
                tips.append(PlantTip(topic: "Spacing", symbol: "ruler",
                                     text: "Space plants \(crop.spacingIn) in apart. About \(max(Int(free / each), 1)) fit in the \(Int(free)) sq ft still free in \(bed.name)."))
            }
            let ended = bed.plantings.filter { !$0.isActive }.sorted { $0.datePlanted > $1.datePlanted }.prefix(3).compactMap(\.crop)
            if let same = ended.first(where: { $0.family == crop.family }) {
                let family = (crop.family.rawValue.components(separatedBy: " (").first ?? crop.family.rawValue).lowercased()
                problems.append(("\(same.name) grew in \(bed.name) recently, and it's in the same family as \(crop.name) (\(family)). "
                                 + "Pests and diseases that family gets build up in the soil, so a different bed is better.", .fair))
            } else if ended.contains(where: { $0.family == .legume }), crop.family != .legume {
                tips.append(PlantTip(topic: "Rotation", symbol: "arrow.triangle.2.circlepath",
                                     text: "Follows beans or peas, which leave extra nitrogen in the soil. A good spot for it."))
            }
        } else {
            tips.append(PlantTip(topic: "Spacing", symbol: "ruler", text: "Space plants \(crop.spacingIn) in apart. Grows about \(height.formatted()) ft tall."))
        }

        // Pests and the crop's own tip
        let pests = crop.pests.compactMap(PestDatabase.pest).map(\.name)
        let watch = (pests.isEmpty ? "" : "\(pests.prefix(4).formatted(.list(type: .and))) are the usual trouble. ") + crop.tip
        tips.append(PlantTip(topic: "Watch for", symbol: "ladybug", text: watch))

        let cautions = judged == month ? RecommendationEngine.cautions(for: crop, weather: weather, date: date) : []
        let fit: PlantFit = problems.contains { $0.fit == .poor } ? .poor : problems.isEmpty ? .good : .fair
        let headline = switch fit {
        case .good: "Good match. \(crop.name) should do well in \(place.name) now."
        case .fair: "Workable with a little care."
        case .poor: "Not a good match right now."
        }
        return PlantAdvice(crop: crop, fit: fit, headline: headline,
                           problems: problems.filter { $0.fit == .poor }.map(\.text) + problems.filter { $0.fit == .fair }.map(\.text),
                           tips: tips, cautions: cautions, sun: sun, judgedMonth: judged)
    }

    // MARK: What would do better

    /// Crops in season now that get enough sun here and fit under any panel limit, where there's seed in the vault
    /// or a garden center usually sells the plants. Best first.
    static func alternatives(at place: PlaceFacts, date: Date, seeds: [SeedPacket], insteadOf crop: Crop) -> [PlantAlternative] {
        let month = Calendar.current.component(.month, from: date)
        let profile = GardenProfile.current
        let ended = place.bed?.plantings.filter { !$0.isActive }.sorted { $0.datePlanted > $1.datePlanted }.prefix(3).compactMap(\.crop) ?? []
        return CropDatabase.all.compactMap { c in
            guard c.id != crop.id, !profile.avoidCrops.contains(c.id) else { return nil }
            let windows = AlmanacData.springWindows[c.id]
            let openNow = [windows?.transplant, windows?.directSow].compactMap { $0 }.contains { $0.contains(date) }
            guard c.isPlantable(month: month) || openNow else { return nil }
            let sun = place.sun(for: c, plantMonth: month)
            guard sun.average >= c.minSunHours else { return nil }
            if let z = place.zone, z.panelShadeRisk, let limit = z.maxPlantHeightFt, (CropDatabase.matureHeightFt[c.id] ?? 2) > limit { return nil }
            let mine = seeds.filter { $0.cropID == c.id && $0.quantity > 0 }.sorted { $0.packedForYear < $1.packedForYear }
            let store = gardenCenterCrops.contains(c.id)
            guard !mine.isEmpty || store else { return nil }
            var score = 0.0
            var why = sun.average >= c.idealSunHours ? "Plenty of sun (\(sun.average.oneDecimal) h)" : "Enough sun (\(sun.average.oneDecimal) h)"
            if sun.average >= c.idealSunHours { score += 1 }
            why += " · plant \(c.plantMonthsText)"
            if !mine.isEmpty { score += 2 }
            if profile.favoriteCrops.contains(c.id) { score += 1.5; why += " · a favorite" }
            if ended.contains(where: { $0.family == c.family }) { score -= 1.5; why += " · same family grew here recently" }
            if !c.isPlantable(month: month % 12 + 1) { score -= 0.5; why += " · last month to plant" }
            return PlantAlternative(crop: c, sunHours: sun.average, seeds: mine, atGardenCenters: store, why: why, score: score)
        }
        .sorted { $0.score > $1.score || ($0.score == $1.score && $0.crop.name < $1.crop.name) }
    }
}
