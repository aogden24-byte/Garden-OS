import Foundation
import SwiftData

typealias JSON = [String: Any]

struct APIError: Error { let message: String }

/// Every action Claude (or any local client) can run against Garden OS. Runs on the app's main context,
/// so changes appear in the open UI immediately.
@MainActor
final class GardenAPI {
    let container: ModelContainer
    let weather: WeatherService
    var context: ModelContext { container.mainContext }

    init(container: ModelContainer, weather: WeatherService) {
        self.container = container
        self.weather = weather
    }

    /// Catalog served to the MCP bridge: name → (description, parameters).
    static let catalog: [(name: String, description: String, params: [String: String], required: [String])] = [
        ("status", "Today's dashboard: weather, alerts, per-bed water needs, top actions, moon, Almanac, setup progress. Start here.", [:], []),
        ("actions", "The full ordered 'What to Do Next' list with ids.", ["include_done": "boolean"], []),
        ("complete_action", "Mark a What-to-Do-Next action done by id (watering actions also log the water).", ["id": "string"], ["id"]),
        ("uncomplete_action", "Un-mark an action.", ["id": "string"], ["id"]),
        ("recommendations", "What to plant now (or on a date), ranked, with best bed, moon dates, seed on hand, cautions.", ["date": "string YYYY-MM-DD", "limit": "integer"], []),
        ("weather", "Past 21 days and 10-day forecast: rain, ET0, highs/lows.", [:], []),
        ("water_status", "Per-bed soil-water balance and watering advice.", [:], []),
        ("log_water", "Record irrigation applied to a bed (inches).", ["bed": "string", "inches": "number", "date": "string YYYY-MM-DD"], ["bed", "inches"]),
        ("log_rain", "Record a rain-gauge reading (inches) — overrides the weather service for that day.", ["inches": "number", "date": "string YYYY-MM-DD"], ["inches"]),
        ("beds", "All beds with size, soil, sun zone, sun hours this month, active plantings, free space.", [:], []),
        ("add_bed", "Create a bed. location: sideWall|sideMiddle|sideFence|sideSEEnd|backYard|frontYard|other (placed automatically from house dimensions).", ["name": "string", "location": "string", "width_ft": "number", "length_ft": "number", "raised": "boolean"], ["name"]),
        ("delete_bed", "Permanently delete a bed with its plantings, harvest and water logs. Requires confirm=true; ask the user first.", ["bed": "string", "confirm": "boolean"], ["bed", "confirm"]),
        ("update_bed", "Change a bed's soil, sun zone, size, raised flag, or notes.", ["bed": "string", "soil": "string", "zone": "string", "width_ft": "number", "length_ft": "number", "raised": "boolean", "notes": "string"], ["bed"]),
        ("plantings", "Plantings with day count, expected harvest, yield.", ["active_only": "boolean"], []),
        ("add_planting", "Plant a crop in a bed. Optionally deduct seed from the vault.", ["crop": "string", "bed": "string", "variety": "string", "quantity": "integer", "date": "string YYYY-MM-DD", "seed_used": "number"], ["crop", "bed"]),
        ("log_harvest", "Record harvest weight (lb) for a crop (and bed if more than one planting).", ["crop": "string", "bed": "string", "lbs": "number", "date": "string YYYY-MM-DD"], ["crop", "lbs"]),
        ("end_planting", "Mark a planting finished (pulled / done producing).", ["crop": "string", "bed": "string"], ["crop"]),
        ("seeds", "Seed vault with age, viability, next planting window.", [:], []),
        ("add_seed", "Add seed to the vault. unit: seeds|packets|grams|ounces|slipsOrSets.", ["crop": "string", "variety": "string", "quantity": "number", "unit": "string", "year": "integer", "source": "string", "storage": "string", "notes": "string"], ["crop"]),
        ("update_seed", "Change quantity or log a germination test (%) for a seed lot.", ["crop": "string", "variety": "string", "quantity": "number", "germ_test_percent": "number"], ["crop"]),
        ("crop_guide", "Full growing guide for a crop: timing, Almanac windows, sun, spacing, pH, water, harvest signs, pests, value.", ["crop": "string"], ["crop"]),
        ("crops", "All crops in the database with ids and Central Florida planting months.", [:], []),
        ("pests", "Pests at peak this month (or a given month / crop), with IPM steps.", ["month": "integer", "crop": "string"], []),
        ("pest_guide", "Full IPM ladder for one pest or disease.", ["pest": "string"], ["pest"]),
        ("critters", "Rodent & wildlife defenses for Orange County, FL.", [:], []),
        ("soils", "Soil profiles with texture, pH, OM, nutrients and advice.", [:], []),
        ("update_soil", "Update or create a soil profile (e.g. after a soil test).", ["name": "string", "ph": "number", "organic_matter_pct": "number", "sand_pct": "number", "silt_pct": "number", "clay_pct": "number", "n_ppm": "number", "p_ppm": "number", "k_ppm": "number", "lab_tested": "boolean", "source": "string"], ["name"]),
        ("compost", "Compost batches with C:N and advice.", [:], []),
        ("update_compost", "Log a turn/temperature/status for a compost batch (creates it if new). status: building|active|curing|finished|used.", ["name": "string", "turned": "boolean", "temp_f": "number", "status": "string", "greens_parts": "number", "browns_parts": "number", "ingredients": "string"], ["name"]),
        ("add_expense", "Log money spent. category: infrastructure|irrigation|tools|soil|compost|seeds|transplants|fertilizer|pestControl|water|other.", ["category": "string", "item": "string", "amount": "number", "date": "string YYYY-MM-DD", "vendor": "string", "lifespan_years": "integer"], ["amount"]),
        ("finance", "Invested, harvest value, net, lifetime/annual/projected ROI, spend by category, top crops.", ["year": "integer"], []),
        ("crop_values", "Crops ranked by grocery value per sq ft per month (where to spend sunny space).", ["limit": "integer"], []),
        ("moon", "Moon phase/sign by day and favorable Almanac dates per activity.", ["days": "integer"], []),
        ("almanac", "Frost dates, long-range forecast periods, implications, and your Almanac notes.", [:], []),
        ("add_almanac_note", "Append text to My Almanac Notes (e.g. 2027 forecast from the print edition).", ["text": "string"], ["text"]),
        ("zones", "Measured sun zones (monthly hours, windows, panel height limit, linked beds).", [:], []),
        ("update_zone", "Set a zone's panel height limit or one month's measured hours/window.", ["zone": "string", "max_plant_height_ft": "number", "month": "integer", "hours": "number", "window": "string", "measured": "boolean"], ["zone"]),
        ("setup_progress", "Which onboarding/setup items are complete.", [:], []),
        ("profile", "Read the garden profile (irrigation, mulch, goals, favorites, house dimensions).", [:], []),
        ("update_profile", "Change profile answers. irrigation: hand|drip|soaker|sprinkler; goal: maxValue|maxPounds|favorites|balanced; favorites/avoid: comma-separated crop names.", ["irrigation": "string", "mulched": "boolean", "rain_gauge": "boolean", "goal": "string", "favorites": "string", "avoid": "string", "panel_lower_edge_ft": "number"], []),
    ]

    // MARK: Dispatch

    func handle(_ action: String, _ p: JSON) throws -> Any {
        defer { try? context.save() }
        switch action {
        case "status": return status()
        case "actions": return actions(includeDone: bool(p, "include_done") ?? false)
        case "complete_action", "uncomplete_action": return try setAction(try str(p, "id"), done: action == "complete_action")
        case "recommendations": return recommendations(date: date(p, "date") ?? .now, limit: int(p, "limit") ?? 10)
        case "weather": return weatherJSON()
        case "water_status": return fetch(GardenBed.self).map(waterJSON)
        case "log_water": return try logWater(p)
        case "log_rain": return try logRain(p)
        case "beds": return fetch(GardenBed.self).sorted { $0.name < $1.name }.map(bedJSON)
        case "add_bed": return try addBed(p)
        case "update_bed": return try updateBed(p)
        case "delete_bed":
            let b = try bed(try str(p, "bed"))
            guard bool(p, "confirm") == true else { throw APIError(message: "Not deleted. Pass confirm=true after the user agrees.") }
            let name = b.name
            context.delete(b)
            return ["ok": true, "deleted": name]
        case "plantings": return fetch(Planting.self).filter { !(bool(p, "active_only") ?? false) || $0.isActive }.sorted { $0.datePlanted > $1.datePlanted }.map(plantingJSON)
        case "add_planting": return try addPlanting(p)
        case "log_harvest": return try logHarvest(p)
        case "end_planting": return try endPlanting(p)
        case "seeds": return fetch(SeedPacket.self).sorted { $0.displayName < $1.displayName }.map(seedJSON)
        case "add_seed": return try addSeed(p)
        case "update_seed": return try updateSeed(p)
        case "crop_guide": return cropGuide(try crop(try str(p, "crop")))
        case "crops": return CropDatabase.sorted.map { ["id": $0.id, "name": $0.name, "plant_months": $0.plantMonthsText, "season": $0.season.rawValue] }
        case "pests": return pests(p)
        case "pest_guide": return pestJSON(try pest(try str(p, "pest")), full: true)
        case "critters": return PestDatabase.critters.map { ["name": $0.name, "targets": $0.targets, "signs": $0.signs, "exclude": $0.exclusion, "habitat": $0.habitat, "control": $0.control, "avoid": $0.avoid] }
        case "soils": return fetch(SoilProfile.self).map(soilJSON)
        case "update_soil": return try updateSoil(p)
        case "compost": return fetch(CompostBatch.self).map(compostJSON)
        case "update_compost": return try updateCompost(p)
        case "add_expense": return try addExpense(p)
        case "finance": return finance(year: int(p, "year") ?? Calendar.current.component(.year, from: .now))
        case "crop_values": return cropValues(limit: int(p, "limit") ?? 15)
        case "moon": return moon(days: int(p, "days") ?? 14)
        case "almanac": return almanac()
        case "add_almanac_note": return addNote(try str(p, "text"))
        case "zones": return fetch(SunZone.self).sorted { $0.sortOrder < $1.sortOrder }.map(zoneJSON)
        case "update_zone": return try updateZone(p)
        case "setup_progress": return SetupProgress.steps(inputs()).map { ["step": $0.title, "done": $0.done, "detail": $0.detail] }
        case "profile": return profileJSON()
        case "update_profile": return try updateProfile(p)
        default: throw APIError(message: "Unknown action '\(action)'. Valid: \(Self.catalog.map(\.name).joined(separator: ", "))")
        }
    }

    // MARK: Lookup helpers

    private func fetch<T: PersistentModel>(_ t: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }

    private func str(_ p: JSON, _ k: String) throws -> String {
        guard let v = p[k] as? String, !v.trimmingCharacters(in: .whitespaces).isEmpty else { throw APIError(message: "Missing '\(k)'") }
        return v
    }
    private func optStr(_ p: JSON, _ k: String) -> String? { (p[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    private func dbl(_ p: JSON, _ k: String) -> Double? { (p[k] as? NSNumber)?.doubleValue ?? (p[k] as? String).flatMap(Double.init) }
    private func int(_ p: JSON, _ k: String) -> Int? { dbl(p, k).map { Int($0) } }
    private func bool(_ p: JSON, _ k: String) -> Bool? {
        if let b = p[k] as? Bool { return b }
        if let s = p[k] as? String { return ["true", "yes", "1"].contains(s.lowercased()) }
        return nil
    }
    private func date(_ p: JSON, _ k: String) -> Date? {
        guard let s = p[k] as? String else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }
    private func day(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d) }
    private func r(_ v: Double, _ places: Int = 2) -> Double { (v * pow(10, Double(places))).rounded() / pow(10, Double(places)) }

    private func match<T>(_ items: [T], _ query: String, _ names: (T) -> [String], kind: String) throws -> T {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        if let exact = items.first(where: { names($0).contains { $0.lowercased() == q } }) { return exact }
        let partial = items.filter { names($0).contains { $0.lowercased().contains(q) || q.contains($0.lowercased()) } }
        if partial.count == 1 { return partial[0] }
        if partial.count > 1 { throw APIError(message: "'\(query)' matches several \(kind)s: \(partial.map { names($0)[0] }.joined(separator: ", ")). Be more specific.") }
        throw APIError(message: "No \(kind) matches '\(query)'. Options: \(items.map { names($0)[0] }.prefix(40).joined(separator: ", "))")
    }

    func crop(_ q: String) throws -> Crop {
        try match(CropDatabase.all, q, { [$0.name, $0.id] + $0.name.components(separatedBy: CharacterSet(charactersIn: " /()")).filter { $0.count > 3 } }, kind: "crop")
    }
    private func bed(_ q: String) throws -> GardenBed { try match(fetch(GardenBed.self), q, { [$0.name] }, kind: "bed") }
    private func pest(_ q: String) throws -> Pest { try match(PestDatabase.all, q, { [$0.name, $0.id] }, kind: "pest") }

    private func planting(crop q: String, bed b: String?) throws -> Planting {
        let c = try crop(q)
        var ps = fetch(Planting.self).filter { $0.cropID == c.id }
        if let b { let bd = try bed(b); ps = ps.filter { $0.bed == bd } }
        let active = ps.filter(\.isActive)
        if active.count == 1 { return active[0] }
        if active.count > 1 { throw APIError(message: "\(c.name) is planted in several beds (\(active.compactMap { $0.bed?.name }.joined(separator: ", "))). Say which bed.") }
        if let latest = ps.max(by: { $0.datePlanted < $1.datePlanted }) { return latest }
        throw APIError(message: "No \(c.name) planting found\(b.map { " in \($0)" } ?? "").")
    }

    func inputs() -> ActionInputs {
        ActionInputs(beds: fetch(GardenBed.self), seeds: fetch(SeedPacket.self), soils: fetch(SoilProfile.self),
                     obstructions: fetch(Obstruction.self), zones: fetch(SunZone.self), compost: fetch(CompostBatch.self),
                     plantings: fetch(Planting.self), gauge: fetch(RainGaugeReading.self), expenses: fetch(Expense.self))
    }

    private var casters: [ShadeCaster] { fetch(Obstruction.self).map { ShadeCaster($0, frame: Home.frame) } }

    // MARK: Read views

    private func status() -> JSON {
        let moon = MoonCalculator.state(at: .now)
        let i = inputs()
        let done = Set(fetch(ActionCompletion.self).map(\.key))
        let acts = ActionPlanner.plan(i, weather: weather).filter { !done.contains($0.id) }
        let steps = SetupProgress.steps(i)
        return [
            "date": day(.now),
            "location": UserDefaults.standard.string(forKey: "homeAddress") ?? Home.defaultAddress,
            "today": weather.today.map(dayJSON) as Any,
            "next_3_days": weather.forecast.prefix(3).map(dayJSON),
            "alerts": weather.alerts,
            "water": i.beds.map(waterJSON).filter { ($0["action"] as? String) != "noCrops" },
            "top_actions": acts.prefix(10).map(actionJSON),
            "open_action_count": acts.count,
            "moon": ["phase": moon.phaseName, "sign": moon.sign.name, "fertility": moon.sign.fertility.rawValue, "illumination_pct": Int(moon.illumination * 100),
                     "favorable_today": AlmanacActivity.allCases.filter { $0.isFavorable(moon) }.map(\.rawValue)],
            "almanac_upcoming": AlmanacData.forecast.filter { $0.end >= Calendar.current.startOfDay(for: .now) }.prefix(3).map { "\(day($0.start))–\(day($0.end)): \($0.summary) (\($0.source))" },
            "setup": "\(steps.filter(\.done).count)/\(steps.count) complete",
            "weather_updated": weather.lastUpdated.map { $0.formatted() } as Any,
        ]
    }

    private func actionJSON(_ a: ActionItem) -> JSON {
        ["id": a.id, "phase": a.phase.title, "title": a.title, "detail": a.detail, "due": a.due as Any]
    }

    private func actions(includeDone: Bool) -> [JSON] {
        let done = Set(fetch(ActionCompletion.self).map(\.key))
        var n = 0
        return ActionPlanner.plan(inputs(), weather: weather).compactMap { a in
            let isDone = done.contains(a.id)
            if isDone && !includeDone { return nil }
            var j = actionJSON(a); j["done"] = isDone
            if !isDone { n += 1; j["order"] = n }
            return j
        }
    }

    private func setAction(_ id: String, done: Bool) throws -> JSON {
        let items = ActionPlanner.plan(inputs(), weather: weather)
        guard let item = items.first(where: { $0.id == id }) else { throw APIError(message: "No current action with id '\(id)'. Call 'actions' for ids.") }
        let completions = fetch(ActionCompletion.self)
        ActionCompleter.toggle(item, done: !done, completions: completions, beds: fetch(GardenBed.self), context: context)
        return ["ok": true, "action": item.title, "done": done]
    }

    private func recommendations(date: Date, limit: Int) -> [JSON] {
        let i = inputs()
        return RecommendationEngine.recommendations(date: date, beds: i.beds, seeds: i.seeds, frame: Home.frame, casters: casters, weather: weather)
            .prefix(limit).map { r in
                ["crop": r.crop.name, "crop_id": r.crop.id, "method": r.crop.method.rawValue, "plant_out_now": r.canPlantOutNow,
                 "uf_ifas_window": r.ufInWindow, "almanac": r.almanacWindowText as Any, "almanac_now_or_next": r.almanacUpcoming as Any,
                 "moon_dates": r.moonDates.map(MoonCalculator.format),
                 "seeds_on_hand": r.seeds.map { "\($0.variety.isEmpty ? $0.displayName : $0.variety) (\($0.packedForYear), \($0.viability.rawValue))" },
                 "best_beds": r.bestBeds.map { ["bed": $0.bedName, "score": r2($0.score), "why": $0.reasons] },
                 "cautions": r.cautions, "tip": r.crop.tip]
            }
    }
    private func r2(_ v: Double) -> Double { r(v, 1) }

    private func dayJSON(_ d: DailyWeather) -> JSON {
        ["date": day(d.date), "high_f": Int(d.highF), "low_f": Int(d.lowF), "rain_in": r(d.rainIn), "et0_in": r(d.et0In, 3), "rain_chance_pct": d.rainChance as Any]
    }

    private func weatherJSON() -> JSON {
        ["past": weather.past.map(dayJSON), "forecast": weather.forecast.map(dayJSON), "rain_last_7_days_in": r(weather.rain(lastDays: 7)), "alerts": weather.alerts]
    }

    private func waterJSON(_ b: GardenBed) -> JSON {
        let s = WaterBalance.status(for: b, weather: weather.days, gaugeReadings: fetch(RainGaugeReading.self))
        let action: String = switch s.action { case .waterNow: "waterNow"; case .waterSoon: "waterSoon"; case .rainExpected: "rainExpected"; case .ok: "ok"; case .noCrops: "noCrops" }
        return ["bed": b.name, "action": action, "advice": s.recommendation, "apply_in": r(s.applyIn), "soil_water_pct": Int(s.percentFull * 100),
                "crop_need_7d_in": r(s.last7NeedIn), "rain_7d_in": r(s.last7RainIn), "irrigation_7d_in": r(s.last7IrrigationIn), "crops": s.cropNames]
    }

    private func bedJSON(_ b: GardenBed) -> JSON {
        let m = Calendar.current.component(.month, from: .now)
        let model = SunExposure.monthlyModelHours(b, month: m, frame: Home.frame, casters: casters)
        let used = b.activePlantings.reduce(0.0) { acc, p in let s = Double(p.crop?.spacingIn ?? 12) / 12; return acc + Double(p.quantity) * s * s }
        return ["name": b.name, "size_ft": "\(b.widthFt.formatted())×\(b.lengthFt.formatted())", "raised": b.isRaised,
                "soil": b.soil?.name as Any, "sun_zone": b.sunZone.map { "\($0.area): \($0.name)" } as Any,
                "sun_hours_this_month": r(b.sunZone?.hours(month: m) ?? model, 1), "sun_source": b.sunZone?.hours(month: m) != nil ? "measured" : "modeled",
                "sun_window": b.sunZone?.window(month: m) as Any,
                "active": b.activePlantings.map { "\($0.crop?.name ?? $0.cropID) ×\($0.quantity) (day \($0.daysSincePlanting))" },
                "free_sq_ft": Int(max(0, b.areaSqFt - used)), "notes": b.notes]
    }

    private func plantingJSON(_ p: Planting) -> JSON {
        ["crop": p.crop?.name ?? p.cropID, "variety": p.variety, "bed": p.bed?.name as Any, "planted": day(p.datePlanted), "day": p.daysSincePlanting,
         "quantity": p.quantity, "active": p.isActive, "expected_first_harvest": p.expectedHarvest.map(day) as Any,
         "yield_lbs": r(p.yieldLbs), "value_usd": r(Finance.value(of: p)), "harvest_signs": Education.harvestSigns[p.cropID] as Any]
    }

    private func seedJSON(_ s: SeedPacket) -> JSON {
        let next = s.crop.flatMap { RecommendationEngine.nextPlantingMonth($0) }.map { Calendar.current.monthSymbols[$0 - 1] }
        return ["crop": s.displayName, "variety": s.variety, "quantity": s.quantity, "unit": s.unit.label, "year": s.packedForYear, "age_years": s.ageYears,
                "viability": s.viability.rawValue, "est_germination_pct": Int(s.estimatedGermination * 100), "advice": s.sowingAdvice,
                "next_window": next as Any, "storage": s.storageLocation]
    }

    private func cropGuide(_ c: Crop) -> JSON {
        let a = Education.cropArticle(c, seeds: fetch(SeedPacket.self), plantings: fetch(Planting.self))
        let text = a.blocks.map { b -> String in
            switch b {
            case .heading(let s): "\n## \(s)"
            case .text(let s): s
            case .bullets(let items): items.map { "- \($0)" }.joined(separator: "\n")
            case .tip(let s): "Tip: \(s)"
            case .open: ""
            }
        }.joined(separator: "\n")
        let i = inputs()
        let m = Calendar.current.component(.month, from: .now)
        let beds = RecommendationEngine.rankBeds(for: c, beds: i.beds, frame: Home.frame, casters: casters, month: RecommendationEngine.nextPlantingMonth(c) ?? m)
        return ["crop": c.name, "guide": text, "best_beds_next_window": beds.prefix(3).map { ["bed": $0.bedName, "why": $0.reasons] }]
    }

    private func pestJSON(_ p: Pest, full: Bool) -> JSON {
        var j: JSON = ["name": p.name, "kind": p.kind.rawValue, "peak": CropDatabase.monthRangesText(p.peakMonths), "signs": p.signs,
                       "crops": p.crops.map(\.name)]
        if full {
            j["prevention"] = p.prevention; j["mechanical"] = p.mechanical; j["biological"] = p.biological
            j["least_toxic_sprays"] = p.organic.map { "\($0.product): \($0.note)" }
            j["conventional_last_resort"] = p.conventional.map { "\($0.product): \($0.note)" }
            j["spray_rules"] = PestDatabase.sprayRules
        } else {
            j["first_steps"] = Array((p.prevention + p.mechanical).prefix(3))
        }
        return j
    }

    private func pests(_ p: JSON) -> [JSON] {
        let month = int(p, "month") ?? Calendar.current.component(.month, from: .now)
        var list = PestDatabase.active(month: month).filter { $0.kind != .beneficial }
        if let q = optStr(p, "crop"), let c = try? crop(q) { list = list.filter { $0.crops.contains(c) } }
        else {
            let growing = Set(fetch(Planting.self).filter(\.isActive).map(\.cropID))
            if !growing.isEmpty { list = list.filter { $0.crops.contains { growing.contains($0.id) } } }
        }
        return list.map { pestJSON($0, full: false) }
    }

    private func soilJSON(_ s: SoilProfile) -> JSON {
        ["name": s.name, "source": s.source.label, "texture": SoilAnalysis.textureClass(sand: s.sandPct, silt: s.siltPct, clay: s.clayPct).rawValue,
         "sand_silt_clay": "\(Int(s.sandPct))/\(Int(s.siltPct))/\(Int(s.clayPct))", "ph": s.pH, "organic_matter_pct": s.organicMatterPct,
         "n_p_k_ppm": [s.nitrogenPPM as Any, s.phosphorusPPM as Any, s.potassiumPPM as Any], "lab_tested": s.labTested,
         "beds": s.beds.map(\.name), "advice": SoilAnalysis.advice(for: s)]
    }

    private func compostJSON(_ b: CompostBatch) -> JSON {
        ["name": b.name, "method": b.method.label, "status": b.status.rawValue, "started": day(b.startDate), "last_turned": b.lastTurned.map(day) as Any,
         "last_temp_f": b.lastTempF as Any, "cn_estimate": Int(SoilAnalysis.compostCN(greens: b.greensParts, browns: b.brownsParts)),
         "volume_cu_ft": b.volumeCuFt, "advice": SoilAnalysis.compostAdvice(b)]
    }

    private func finance(year: Int) -> JSON {
        let ex = fetch(Expense.self), pl = fetch(Planting.self)
        let s = Finance.summary(expenses: ex, plantings: pl, waterLogs: fetch(WaterLog.self), year: year)
        let byCat = Dictionary(grouping: ex, by: \.category).mapValues { r($0.reduce(0) { $0 + $1.amount }) }
        let byCrop = Dictionary(grouping: Finance.harvestEvents(pl), by: \.cropID).mapValues { r($0.reduce(0) { $0 + $1.value }) }
        return ["total_invested_usd": r(s.totalCost), "purchases_usd": r(s.invested), "est_water_usd": r(s.waterCost),
                "harvest_value_usd": r(s.harvestValue), "net_usd": r(s.net), "lifetime_roi": s.roi.map { r($0 * 100, 0) } as Any,
                "projected_roi": s.projectedROI.map { r($0 * 100, 0) } as Any, "projected_remaining_value_usd": r(s.projectedValue),
                "year": year, "year_amortized_cost_usd": r(s.yearCost), "year_harvest_value_usd": r(s.yearValue),
                "year_roi": s.yearROI.map { r($0 * 100, 0) } as Any,
                "spend_by_category": Dictionary(uniqueKeysWithValues: byCat.map { ($0.key.label, $0.value) }),
                "value_by_crop": Dictionary(uniqueKeysWithValues: byCrop.map { (CropDatabase.crop($0.key)?.name ?? $0.key, $0.value) }),
                "note": "ROI values are percentages. Harvest value uses editable grocery-price estimates."]
    }

    private func cropValues(limit: Int) -> [JSON] {
        CropDatabase.all.map { c -> (Crop, (perSqFt: Double, perSqFtMonth: Double)) in (c, Finance.valueDensity(c)) }
            .sorted { $0.1.perSqFtMonth > $1.1.perSqFtMonth }.prefix(limit)
            .map { ["crop": $0.0.name, "usd_per_sqft_month": r($0.1.perSqFtMonth), "usd_per_sqft_season": r($0.1.perSqFt), "price_per_lb": Finance.price($0.0.id)] }
    }

    private func moon(days: Int) -> JSON {
        ["days": MoonCalculator.days(from: .now, count: min(days, 60)).map { m in ["date": day(m.date), "phase": m.phaseName, "sign": m.sign.name, "fertility": m.sign.fertility.rawValue,
                                                                         "good_for": AlmanacActivity.allCases.filter { $0.isFavorable(m) }.map(\.rawValue)] },
         "rules": Dictionary(uniqueKeysWithValues: AlmanacActivity.allCases.map { ($0.rawValue, $0.rule) })]
    }

    private func almanac() -> JSON {
        ["last_spring_frost": AlmanacData.lastSpringFrost.text, "first_fall_frost": AlmanacData.firstFallFrost.text, "station": AlmanacData.station,
         "forecast_periods": AlmanacData.forecast.map { ["from": day($0.start), "to": day($0.end), "summary": $0.summary, "source": $0.source] },
         "monthly": AlmanacData.monthlyOutlook.map { "\($0.month): \($0.text)" }, "seasonal": AlmanacData.seasonalSummary,
         "implications": AlmanacData.gardenImplications, "my_notes": UserDefaults.standard.string(forKey: "almanacNotes") ?? ""]
    }

    private func zoneJSON(_ z: SunZone) -> JSON {
        ["name": z.name, "area": z.area, "panel_shade_risk": z.panelShadeRisk, "max_plant_height_ft": z.maxPlantHeightFt as Any,
         "months": (1...12).map { m in ["month": Calendar.current.shortMonthSymbols[m - 1], "hours": z.hours(month: m) as Any, "window": z.window(month: m) as Any, "basis": z.confidence(month: m)] },
         "beds": z.beds.map(\.name), "notes": z.notes]
    }

    private func profileJSON() -> JSON {
        let p = GardenProfile.current
        return ["irrigation": p.irrigation.rawValue, "irrigation_efficiency": p.irrigation.efficiency, "mulched": p.mulched, "rain_gauge": p.hasRainGauge,
                "goal": p.goal.rawValue, "favorites": p.favoriteCrops.compactMap { CropDatabase.crop($0)?.name }, "avoid": p.avoidCrops.compactMap { CropDatabase.crop($0)?.name },
                "house_ft": ["frontage": p.houseFrontageFt, "depth": p.houseDepthFt, "height": p.houseHeightFt, "side_yard_width": p.sideYardWidthFt, "fence_height": p.fenceHeightFt],
                "panel_lower_edge_ft": p.panelLowerEdgeFt as Any, "water_rate_per_kgal": Finance.waterRatePerKgal]
    }

    // MARK: Writes

    private func logWater(_ p: JSON) throws -> JSON {
        let b = try bed(try str(p, "bed"))
        guard let inches = dbl(p, "inches"), inches > 0, inches < 6 else { throw APIError(message: "'inches' must be between 0 and 6") }
        context.insert(WaterLog(date: date(p, "date") ?? .now, inches: inches, note: "Logged via Claude", bed: b))
        return ["ok": true, "bed": b.name, "inches": inches, "now": waterJSON(b)]
    }

    private func logRain(_ p: JSON) throws -> JSON {
        guard let inches = dbl(p, "inches"), inches >= 0, inches < 20 else { throw APIError(message: "'inches' must be 0–20") }
        let d = date(p, "date") ?? .now
        fetch(RainGaugeReading.self).filter { Calendar.current.isDate($0.date, inSameDayAs: d) }.forEach(context.delete)
        context.insert(RainGaugeReading(date: d, inches: inches))
        return ["ok": true, "date": day(d), "inches": inches]
    }

    private func addBed(_ p: JSON) throws -> JSON {
        let name = try str(p, "name")
        if fetch(GardenBed.self).contains(where: { $0.name.lowercased() == name.lowercased() }) { throw APIError(message: "A bed named '\(name)' already exists.") }
        let loc = optStr(p, "location").flatMap { s in BedLocation.allCases.first { $0.rawValue.lowercased() == s.lowercased() || $0.label.lowercased().contains(s.lowercased()) } } ?? .backYard
        let idx = fetch(GardenBed.self).filter { $0.notes.contains(loc.label) }.count
        let (c, rot) = GardenProfile.current.placement(for: loc, index: idx)
        let raised = bool(p, "raised") ?? true
        let b = GardenBed(name: name, latitude: c.latitude, longitude: c.longitude, widthFt: dbl(p, "width_ft") ?? 4, lengthFt: dbl(p, "length_ft") ?? 8,
                          rotationDeg: rot, isRaised: raised, notes: "Added via Claude (\(loc.label)). Adjust position on the Sun Map.")
        let soils = fetch(SoilProfile.self)
        b.soil = raised ? (soils.first { $0.source == .raisedBedMix } ?? soils.first { $0.source == .native }) : soils.first { $0.source == .native }
        if let zn = loc.zoneName { b.sunZone = fetch(SunZone.self).first { $0.name == zn } }
        context.insert(b)
        return ["ok": true, "bed": bedJSON(b)]
    }

    private func updateBed(_ p: JSON) throws -> JSON {
        let b = try bed(try str(p, "bed"))
        if let s = optStr(p, "soil") { b.soil = try match(fetch(SoilProfile.self), s, { [$0.name] }, kind: "soil profile") }
        if let z = optStr(p, "zone") { b.sunZone = z.lowercased() == "none" ? nil : try match(fetch(SunZone.self), z, { [$0.name] }, kind: "sun zone") }
        if let w = dbl(p, "width_ft") { b.widthFt = w }
        if let l = dbl(p, "length_ft") { b.lengthFt = l }
        if let r = bool(p, "raised") { b.isRaised = r }
        if let n = optStr(p, "notes") { b.notes = n }
        return ["ok": true, "bed": bedJSON(b)]
    }

    private func addPlanting(_ p: JSON) throws -> JSON {
        let c = try crop(try str(p, "crop")), b = try bed(try str(p, "bed"))
        let when = date(p, "date") ?? .now
        let pl = Planting(cropID: c.id, variety: optStr(p, "variety") ?? "", datePlanted: when, quantity: int(p, "quantity") ?? 1, bed: b)
        context.insert(pl)
        var notes: [String] = []
        if let used = dbl(p, "seed_used"), used > 0 {
            let lots = fetch(SeedPacket.self).filter { $0.cropID == c.id && $0.quantity > 0 }.sorted { $0.packedForYear < $1.packedForYear }
            if let lot = lots.first(where: { pl.variety.isEmpty || $0.variety.lowercased() == pl.variety.lowercased() }) ?? lots.first {
                lot.quantity = max(0, lot.quantity - used)
                if pl.variety.isEmpty { pl.variety = lot.variety }
                notes.append("Deducted \(used.formatted()) \(lot.unit.label) from \(lot.variety.isEmpty ? c.name : lot.variety) (\(lot.packedForYear)); \(lot.quantity.formatted()) left.")
            }
        }
        if !c.isPlantable(month: Calendar.current.component(.month, from: when)) { notes.append("Note: outside the Central FL window (\(c.plantMonthsText)).") }
        return ["ok": true, "planting": plantingJSON(pl), "notes": notes]
    }

    private func logHarvest(_ p: JSON) throws -> JSON {
        let pl = try planting(crop: try str(p, "crop"), bed: optStr(p, "bed"))
        guard let lbs = dbl(p, "lbs"), lbs > 0, lbs < 500 else { throw APIError(message: "'lbs' must be between 0 and 500") }
        pl.yieldLbs += lbs
        context.insert(HarvestLog(date: date(p, "date") ?? .now, lbs: lbs, planting: pl))
        return ["ok": true, "logged_lbs": lbs, "value_usd": r(lbs * Finance.price(pl.cropID)), "planting": plantingJSON(pl)]
    }

    private func endPlanting(_ p: JSON) throws -> JSON {
        let pl = try planting(crop: try str(p, "crop"), bed: optStr(p, "bed"))
        pl.isActive = false
        pl.harvestEnded = .now
        return ["ok": true, "planting": plantingJSON(pl)]
    }

    private func addSeed(_ p: JSON) throws -> JSON {
        let q = try str(p, "crop")
        let c = try? crop(q)
        let s = SeedPacket(cropID: c?.id ?? "custom", variety: optStr(p, "variety") ?? "", quantity: dbl(p, "quantity") ?? 1,
                           unit: optStr(p, "unit").flatMap { SeedUnit(rawValue: $0) } ?? .packets,
                           packedForYear: int(p, "year") ?? Calendar.current.component(.year, from: .now))
        if c == nil { s.customName = q }
        s.source = optStr(p, "source") ?? ""
        s.storageLocation = optStr(p, "storage") ?? ""
        s.notes = optStr(p, "notes") ?? ""
        context.insert(s)
        return ["ok": true, "seed": seedJSON(s)]
    }

    private func updateSeed(_ p: JSON) throws -> JSON {
        let c = try crop(try str(p, "crop"))
        var lots = fetch(SeedPacket.self).filter { $0.cropID == c.id }
        if let v = optStr(p, "variety") { lots = lots.filter { $0.variety.lowercased().contains(v.lowercased()) } }
        guard lots.count == 1, let s = lots.first else {
            throw APIError(message: lots.isEmpty ? "No \(c.name) seed in the vault." : "Several \(c.name) lots: \(lots.map { "\($0.variety) \($0.packedForYear)" }.joined(separator: ", ")). Give 'variety'.")
        }
        if let q = dbl(p, "quantity") { s.quantity = q }
        if let g = dbl(p, "germ_test_percent") { s.germTestPercent = g }
        return ["ok": true, "seed": seedJSON(s)]
    }

    private func updateSoil(_ p: JSON) throws -> JSON {
        let name = try str(p, "name")
        let s = fetch(SoilProfile.self).first { $0.name.lowercased().contains(name.lowercased()) } ?? {
            let n = SoilProfile(name: name, source: optStr(p, "source").flatMap { SoilSource(rawValue: $0) } ?? .native)
            context.insert(n); return n
        }()
        if let v = dbl(p, "ph") { s.pH = v }
        if let v = dbl(p, "organic_matter_pct") { s.organicMatterPct = v }
        if let v = dbl(p, "sand_pct") { s.sandPct = v }
        if let v = dbl(p, "silt_pct") { s.siltPct = v }
        if let v = dbl(p, "clay_pct") { s.clayPct = v }
        if let v = dbl(p, "n_ppm") { s.nitrogenPPM = v }
        if let v = dbl(p, "p_ppm") { s.phosphorusPPM = v }
        if let v = dbl(p, "k_ppm") { s.potassiumPPM = v }
        if let v = bool(p, "lab_tested") { s.labTested = v }
        return ["ok": true, "soil": soilJSON(s)]
    }

    private func updateCompost(_ p: JSON) throws -> JSON {
        let name = try str(p, "name")
        let b = fetch(CompostBatch.self).first { $0.name.lowercased() == name.lowercased() } ?? {
            let n = CompostBatch(name: name); context.insert(n); return n
        }()
        if bool(p, "turned") == true { b.lastTurned = .now }
        if let t = dbl(p, "temp_f") { b.lastTempF = t }
        if let s = optStr(p, "status"), let st = CompostStatus(rawValue: s.lowercased()) { b.status = st }
        if let g = dbl(p, "greens_parts") { b.greensParts = g }
        if let br = dbl(p, "browns_parts") { b.brownsParts = br }
        if let i = optStr(p, "ingredients") { b.ingredients = i }
        return ["ok": true, "compost": compostJSON(b)]
    }

    private func addExpense(_ p: JSON) throws -> JSON {
        guard let amt = dbl(p, "amount"), amt > 0 else { throw APIError(message: "'amount' must be > 0") }
        let cat = optStr(p, "category").flatMap { s in ExpenseCategory.allCases.first { $0.rawValue.lowercased() == s.lowercased() || $0.label.lowercased().contains(s.lowercased()) } } ?? .other
        let e = Expense(date: date(p, "date") ?? .now, category: cat, item: optStr(p, "item") ?? cat.label, amount: amt)
        e.vendor = optStr(p, "vendor") ?? ""
        if let l = int(p, "lifespan_years") { e.lifespanYears = max(1, l) }
        e.notes = "Logged via Claude"
        context.insert(e)
        return ["ok": true, "expense": ["category": cat.label, "item": e.item, "amount": amt, "lifespan_years": e.lifespanYears, "date": day(e.date)]]
    }

    private func addNote(_ text: String) -> JSON {
        let old = UserDefaults.standard.string(forKey: "almanacNotes") ?? ""
        let stamp = Date.now.formatted(date: .abbreviated, time: .omitted)
        UserDefaults.standard.set((old.isEmpty ? "" : old + "\n\n") + "[\(stamp)] " + text, forKey: "almanacNotes")
        return ["ok": true]
    }

    private func updateZone(_ p: JSON) throws -> JSON {
        let z = try match(fetch(SunZone.self), try str(p, "zone"), { [$0.name, "\($0.area) \($0.name)"] }, kind: "sun zone")
        if let h = dbl(p, "max_plant_height_ft") { z.maxPlantHeightFt = h > 0 ? h : nil }
        if let m = int(p, "month"), (1...12).contains(m) {
            var hrs = z.monthlyHours, win = z.sunWindows
            while hrs.count < 12 { hrs.append(-1) }
            while win.count < 12 { win.append("") }
            if let h = dbl(p, "hours") { hrs[m - 1] = h }
            if let w = optStr(p, "window") { win[m - 1] = w }
            z.monthlyHours = hrs; z.sunWindows = win
            if bool(p, "measured") ?? true { z.measuredMonths = Array(Set(z.measuredMonths + [m])).sorted() }
        }
        return ["ok": true, "zone": zoneJSON(z)]
    }

    private func updateProfile(_ p: JSON) throws -> JSON {
        var prof = GardenProfile.current
        if let s = optStr(p, "irrigation") { guard let v = IrrigationMethod(rawValue: s) else { throw APIError(message: "irrigation: hand|drip|soaker|sprinkler") }; prof.irrigation = v; prof.waterQuestionsAnswered = true }
        if let b = bool(p, "mulched") { prof.mulched = b; prof.waterQuestionsAnswered = true }
        if let b = bool(p, "rain_gauge") { prof.hasRainGauge = b }
        if let s = optStr(p, "goal") { guard let g = GardenGoal(rawValue: s) else { throw APIError(message: "goal: maxValue|maxPounds|favorites|balanced") }; prof.goal = g; prof.goalsAnswered = true }
        func ids(_ s: String) throws -> [String] { try s.split(separator: ",").map { try crop(String($0)).id } }
        if let f = optStr(p, "favorites") { prof.favoriteCrops = try ids(f); prof.goalsAnswered = true }
        if let a = optStr(p, "avoid") { prof.avoidCrops = try ids(a) }
        if let h = dbl(p, "panel_lower_edge_ft") {
            prof.panelLowerEdgeFt = h; prof.panelHeightUnknown = false
            for z in fetch(SunZone.self) where z.panelShadeRisk { z.maxPlantHeightFt = h }
        }
        GardenProfile.current = prof
        return ["ok": true, "profile": profileJSON()]
    }
}
