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
        ("actions", "The full ordered To-Do List with ids.", ["include_done": "boolean"], []),
        ("log_care", "Log an update about a bed, a crop in it, or a tree/shrub: kind = growth|pest|fed|treated|pruned|note. A pest report needs 'pest' and returns what to do.",
         ["kind": "string", "bed": "string", "crop": "string", "plant": "string", "pest": "string", "note": "string", "height_ft": "number", "date": "string"], ["kind"]),
        ("care_log", "Recent updates you logged: growth, pests, feedings, treatments.", ["limit": "integer"], []),
        ("complete_action", "Mark a What-to-Do-Next action done by id (watering actions also log the water).", ["id": "string"], ["id"]),
        ("uncomplete_action", "Un-mark an action.", ["id": "string"], ["id"]),
        ("recommendations", "What to plant now (or on a date), ranked, with best bed, moon dates, seed on hand, cautions.", ["date": "string YYYY-MM-DD", "limit": "integer"], []),
        ("weather", "Past 21 days and 10-day forecast: rain, ET0, highs/lows, and where they came from. refresh=true fetches again first; ask again a few seconds later to see the new numbers.", ["refresh": "boolean"], []),
        ("water_status", "Per-bed soil-water balance and watering advice.", [:], []),
        ("water_schedule", "Proposed runs for each water line over the next 7 days: when, how many minutes, and why. Proposals only; nothing is switched on.", [:], []),
        ("log_water", "Record irrigation applied to a bed (inches).", ["bed": "string", "inches": "number", "date": "string YYYY-MM-DD"], ["bed", "inches"]),
        ("log_rain", "Record a rain-gauge reading (inches) — overrides the weather service for that day.", ["inches": "number", "date": "string YYYY-MM-DD"], ["inches"]),
        ("yard_plants", "Trees, shrubs, hedges and potted plants on record: size, whether each grows in a pot or in the ground. potted=true lists only the ones in pots.", ["potted": "boolean"], []),
        ("add_yard_plant", "Record a tree, shrub or potted plant standing at a spot in the yard. plant: a name from the landscape plant list. Give latitude and longitude. potted=true when it grows in a pot. from_waiting=true also marks a matching potted plant that was waiting for a spot as planted.",
         ["plant": "string", "latitude": "number", "longitude": "number", "height_ft": "number", "spread_ft": "number", "potted": "boolean", "date": "string YYYY-MM-DD", "notes": "string", "from_waiting": "boolean"], ["plant", "latitude", "longitude"]),
        ("plant_outlook", "For a tree, shrub or potted plant: when it should next fruit, the next watering date worked out from rain and the forecast, and when and what to feed it. watered=true records a watering today first.", ["plant": "string", "watered": "boolean"], ["plant"]),
        ("set_potted", "Mark a tree or shrub as growing in a pot (potted=true) or in the ground (false). all=true applies it to every plant with that name.", ["plant": "string", "potted": "boolean", "all": "boolean"], ["plant", "potted"]),
        ("beds", "All beds with size, soil, sun zone, sun hours this month, active plantings, free space.", [:], []),
        ("add_bed", "Create a bed. location: sideWall|sideMiddle|sideFence|sideSEEnd|backYard|frontYard|other (placed automatically from house dimensions).", ["name": "string", "location": "string", "width_ft": "number", "length_ft": "number", "raised": "boolean"], ["name"]),
        ("delete_bed", "Permanently delete a bed with its plantings, harvest and water logs. Requires confirm=true; ask the user first.", ["bed": "string", "confirm": "boolean"], ["bed", "confirm"]),
        ("update_bed", "Change a bed's soil, sun zone, size, raised flag, or notes.", ["bed": "string", "soil": "string", "zone": "string", "width_ft": "number", "length_ft": "number", "raised": "boolean", "notes": "string"], ["bed"]),
        ("plantings", "Plantings with day count, expected harvest, yield.", ["active_only": "boolean"], []),
        ("add_planting", "Plant a crop in a bed. Optionally deduct seed from the vault.", ["crop": "string", "bed": "string", "variety": "string", "quantity": "integer", "date": "string YYYY-MM-DD", "seed_used": "number"], ["crop", "bed"]),
        ("log_harvest", "Record harvest weight (lb) for a crop (and bed if more than one planting).", ["crop": "string", "bed": "string", "lbs": "number", "date": "string YYYY-MM-DD"], ["crop", "lbs"]),
        ("transplant_advice", "Whether a crop that is already planted should move, and which beds would suit it better, best first, with reasons.", ["crop": "string", "bed": "string"], ["crop"]),
        ("transplant", "Move a planted crop to another bed. quantity moves only some of the plants; the rest stay.", ["crop": "string", "from": "string", "to": "string", "quantity": "integer", "date": "string YYYY-MM-DD"], ["crop", "to"]),
        ("end_planting", "Mark a planting finished (pulled / done producing).", ["crop": "string", "bed": "string"], ["crop"]),
        ("seeds", "Seed vault with age, viability, next planting window.", [:], []),
        ("seed_starts", "From the seed in the vault: what to start inside now, what to sow outside now, and what comes up next, with reasons.", [:], []),
        ("seedlings", "Seeds and cuttings started inside (house, shed) that are not in the garden yet: age, where, when sprouts are expected, when to check the water, when to move to bigger pots, when to plant out, what to do now.", [:], []),
        ("sun_check", "Checks the sun estimates: for every bed and measured sun zone, the estimated hours for each month with all shade, with traced shade only, and under open sky, next to any measured hours. With bed (or zone) and month, lists what blocks the sun through that day.", ["bed": "string", "zone": "string", "month": "int"], []),
        ("light_switches", "Switches and lights Home Assistant knows, to choose a grow light from. Asks in the background: call twice.", ["query": "string"], []),
        ("set_grow_light", "Choose a seedling habitat's grow-light switch and save its daily schedule in Home Assistant. on_minute is minutes after midnight (360 = 6 AM). Check with light_result.",
         ["habitat": "string", "switch": "string entity id", "on_minute": "number", "hours": "number"], ["switch"]),
        ("light_result", "How the last set_grow_light went.", [:], []),
        ("update_seedlings", "Note that seedlings sprouted, were watered, or were moved to bigger pots. crop: a name, or 'all' with all=true for every tray. date defaults to today.",
         ["crop": "string", "variety": "string", "sprouted": "boolean", "watered": "boolean", "moved_to_bigger_pot": "boolean", "date": "string YYYY-MM-DD", "all": "boolean"], ["crop"]),
        ("add_seedlings", "Record seeds sown inside, cuttings being rooted, or a plant bought in a pot that still needs a spot (started_from: potted). started_from: seed|stem|leaf|division|potted. where: house|shed|porch|other. habitat: name of a seedling habitat.",
         ["crop": "string", "variety": "string", "count": "integer", "date": "string YYYY-MM-DD", "started_from": "string", "where": "string", "habitat": "string", "notes": "string"], ["crop"]),
        ("habitats", "Seedling habitats (shelves with a grow light): the seedlings in each, the light's switch, the advised hours, and the schedule saved in Home Assistant.", [:], []),
        ("grow_light", "Turn a seedling habitat's grow light on or off now, through Home Assistant. The daily schedule is set in the app.", ["habitat": "string", "on": "boolean"], ["on"]),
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

    static var switchCache: [[String: Any]] = []
    static var lightResult = "Nothing asked yet."

    func handle(_ action: String, _ p: JSON) throws -> Any {
        let result = try dispatch(action, p)
        // If the change can't be written to disk, say so instead of reporting success.
        do { try context.save() } catch { throw APIError(message: "Garden OS couldn't save that change (\(error.localizedDescription)). Nothing was recorded.") }
        return result
    }

    private func dispatch(_ action: String, _ p: JSON) throws -> Any {
        switch action {
        case "status": return status()
        case "actions": return actions(includeDone: bool(p, "include_done") ?? false)
        case "complete_action", "uncomplete_action": return try setAction(try str(p, "id"), done: action == "complete_action")
        case "recommendations": return recommendations(date: try date(p, "date") ?? .now, limit: try count(p, "limit", 1...100) ?? 10)
        case "weather":
            if p["refresh"] as? Bool == true {
                let w = weather
                Task { await w.refresh(latitude: Home.latitude, longitude: Home.longitude) }
            }
            return weatherJSON()
        case "water_status": return fetch(GardenBed.self).map(waterJSON)
        case "log_water": return try logWater(p)
        case "log_rain": return try logRain(p)
        case "yard_plants":
            let only = bool(p, "potted")
            return fetch(YardPlant.self).filter { $0.isActive && (only == nil || $0.inPot == only) }.sorted { $0.name < $1.name }.map {
                ["name": $0.displayName, "listed_as": $0.catalog?.name ?? "", "shape": $0.kind.shortLabel, "height_ft": $0.heightFt, "spread_ft": $0.spreadFt, "in_pot": $0.inPot] as JSON
            }
        case "add_yard_plant":
            let want = try str(p, "plant")
            guard let c = LandscapePlants.search(want).first else { throw APIError(message: "No plant called '\(want)' in the landscape plant list.") }
            guard let lat = dbl(p, "latitude"), let lon = dbl(p, "longitude"), abs(lat - Home.latitude) < 0.002, abs(lon - Home.longitude) < 0.002 else {
                throw APIError(message: "Give a latitude and longitude inside the yard.")
            }
            let y = YardPlant(name: c.name, catalogID: c.id, kind: c.kind, latitude: lat, longitude: lon,
                              heightFt: try num(p, "height_ft", 0.5...100) ?? 2, spreadFt: try num(p, "spread_ft", 0.5...100) ?? 2, plantedAt: try date(p, "date") ?? .now)
            y.inPot = bool(p, "potted") ?? false
            if let n = optStr(p, "notes") { y.notes = n }
            context.insert(y)
            var moved = false
            if bool(p, "from_waiting") == true,
               let t = fetch(SeedTray.self).first(where: { $0.isGrowing && $0.isPotted && ($0.crop?.name.lowercased() == c.name.lowercased() || $0.cropID == c.id) }) {
                t.statusRaw = "plantedOut"; t.endedAt = .now; moved = true
            }
            try context.save()
            return ["ok": true, "added": y.displayName, "in_pot": y.inPot, "height_ft": y.heightFt, "waiting_record_closed": moved]
        case "plant_outlook":
            let y = try yardPlant(try str(p, "plant"))
            if bool(p, "watered") == true { y.lastWateredAt = .now; try context.save() }
            let w = PlantOutlook.watering(for: y, weather: weather.days, gauge: fetch(RainGaugeReading.self))
            let f = PlantOutlook.fruitForecast(for: y)
            let feed = CareAdvisor.feeding(for: y)
            return ["plant": y.displayName, "in_pot": y.inPot,
                    "next_fruit": f?.headline ?? "Not grown for fruit.", "fruit_notes": f?.detail ?? "",
                    "next_watering": Self.dayText(w.date), "water_today": w.dueNow, "watering_summary": w.headline, "watering_why": w.detail,
                    "feed_months": feed?.months.map { Calendar.current.monthSymbols[$0 - 1] } ?? [], "feed_with": feed?.what ?? "Needs no feeding once it's settled in."]
        case "set_potted":
            let want = try str(p, "plant").lowercased()
            guard let pot = bool(p, "potted") else { throw APIError(message: "Say potted=true or potted=false.") }
            let hits: [YardPlant]
            if bool(p, "all") == true {
                hits = fetch(YardPlant.self).filter { $0.isActive && ($0.name.lowercased().contains(want) || ($0.catalog?.name.lowercased().contains(want) ?? false)) }
                if hits.isEmpty { throw APIError(message: "No plant on record matches '\(want)'.") }
            } else { hits = [try yardPlant(want)] }
            for h in hits { h.inPot = pot }
            try context.save()
            return ["ok": true, "changed": hits.count, "plants": hits.map(\.displayName), "in_pot": pot]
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
        case "transplant_advice":
            let pl = try planting(crop: try str(p, "crop"), bed: optStr(p, "bed"))
            guard let a = Transplanter.assess(pl, beds: fetch(GardenBed.self), seeds: fetch(SeedPacket.self), casters: casters, forecast: weather.forecast) else { throw APIError(message: "Garden OS doesn't know that crop.") }
            func j(_ x: Transplanter.Place) -> JSON { ["bed": x.bed.name, "good": x.good, "warnings": x.warn, "room_for": x.room] }
            return ["planting": plantingJSON(pl), "headline": a.headline, "detail": a.detail, "recommended_bed": a.recommended?.bed.name as Any,
                    "where_it_is_now": a.here.map(j) as Any, "other_beds_best_first": a.others.map(j), "how_to_move_it": a.tips]
        case "transplant":
            let pl = try planting(crop: try str(p, "crop"), bed: optStr(p, "from"))
            let to = try bed(try str(p, "to"))
            guard to.persistentModelID != pl.bed?.persistentModelID else { throw APIError(message: "It is already in \(to.name).") }
            let n = try count(p, "quantity", 1...10_000) ?? pl.quantity
            if to.isTower, to.freeSlots.isEmpty { throw APIError(message: "\(to.name) has no empty pockets.") }
            let moved = Transplanter.move(pl, to: to, count: n, date: try date(p, "date") ?? .now, context: context)
            return ["ok": true, "moved": moved.map(plantingJSON)]
        case "seeds": return fetch(SeedPacket.self).sorted { $0.displayName < $1.displayName }.map(seedJSON)
        case "add_seed": return try addSeed(p)
        case "update_seed": return try updateSeed(p)
        case "crop_guide": return cropGuide(try crop(try str(p, "crop")))
        case "crops": return CropDatabase.sorted.map { ["id": $0.id, "name": $0.name, "plant_months": $0.plantMonthsText, "season": $0.season.rawValue] }
        case "pests": return try pests(p)
        case "pest_guide": return pestJSON(try pest(try str(p, "pest")), full: true)
        case "critters": return PestDatabase.critters.map { ["name": $0.name, "targets": $0.targets, "signs": $0.signs, "exclude": $0.exclusion, "habitat": $0.habitat, "control": $0.control, "avoid": $0.avoid] }
        case "soils": return fetch(SoilProfile.self).map(soilJSON)
        case "update_soil": return try updateSoil(p)
        case "compost": return fetch(CompostBatch.self).map(compostJSON)
        case "update_compost": return try updateCompost(p)
        case "add_expense": return try addExpense(p)
        case "finance": return finance(year: try count(p, "year", 2000...2200) ?? Calendar.current.component(.year, from: .now))
        case "crop_values": return cropValues(limit: try count(p, "limit", 1...200) ?? 15)
        case "moon": return moon(days: try count(p, "days", 1...60) ?? 14)
        case "almanac": return almanac()
        case "add_almanac_note": return addNote(try str(p, "text"))
        case "water_schedule": return waterSchedule()
        case "seed_starts": return seedStarts()
        case "habitats": return habitats().map { h -> [String: Any] in
            let a = GrowLightAdvisor.advice(for: h.trays)
            return ["name": h.name, "light_switch": h.lightEntity ?? "", "seedlings": h.growingTrays.map { ["crop": $0.displayName, "count": $0.count, "days_old": $0.daysOld] },
                    "advised_hours": a.hours, "advice": a.headline + ". " + a.why, "tips": a.tips,
                    "schedule_in_home_assistant": h.savedScheduleText ?? "none set"] }
        case "sun_check":
            if p["bed"] != nil || p["zone"] != nil { return try sunDay(p) }
            return sunCheck()
        case "light_switches":
            // Asks Home Assistant in the background; the answer is ready on the next call.
            guard let ha = WaterRunner.shared.haSync, ha.isUp else { throw APIError(message: "Home Assistant isn't connected.") }
            Task { @MainActor in if let all = try? await ha.lightSwitches() { GardenAPI.switchCache = all.map { ["entity": $0.id, "name": $0.name, "on": $0.isOn] } } }
            let q = (p["query"] as? String ?? "").lowercased()
            let hits = GardenAPI.switchCache.filter { row in
                let hay = "\(row["entity"] ?? "") \(row["name"] ?? "")".lowercased()
                return q.isEmpty || q.split(separator: " ").allSatisfy { hay.contains($0) }
            }
            return ["switches": hits, "note": GardenAPI.switchCache.isEmpty ? "Asking Home Assistant. Call again in a few seconds." : "From the last look; call again to refresh."]
        case "set_grow_light":
            let hs = habitats(), want = (p["habitat"] as? String ?? "").lowercased()
            guard let h = hs.first(where: { want.isEmpty ? hs.count == 1 : $0.name.lowercased().contains(want) }) else {
                throw APIError(message: hs.isEmpty ? "There is no seedling habitat yet. Drag one into the 3D Yard." : "Which habitat? \(hs.map(\.name).joined(separator: ", "))")
            }
            guard let ha = WaterRunner.shared.haSync, ha.isUp else { throw APIError(message: "Home Assistant isn't connected, so the schedule can't be saved.") }
            let entity = try str(p, "switch")
            let onMinute = Int(try num(p, "on_minute", 0...1439) ?? Double(h.lightOnMinute ?? GrowLightAdvisor.defaultOnMinute))
            let hours = try num(p, "hours", 1...18) ?? h.lightHours ?? 14
            h.lightEntity = entity
            try context.save()
            GardenAPI.lightResult = "Saving…"
            let id = h.scheduleID, name = h.name
            Task { @MainActor in
                do {
                    try await ha.saveLightSchedule(id: id, name: name, entity: entity, onMinute: onMinute, hours: hours)
                    h.lightOnMinute = onMinute; h.lightHours = hours; h.lightScheduleOn = onMinute; h.lightScheduleHours = hours
                    try? self.context.save()
                    let on = GrowLightAdvisor.shouldBeOn(on: onMinute, hours: hours)
                    try? await ha.setValve(entity, on: on)
                    GardenAPI.lightResult = "Saved in Home Assistant and read back. The light was set \(on ? "on" : "off") to match the schedule."
                } catch { GardenAPI.lightResult = "Failed: \(error.localizedDescription)" }
            }
            return ["habitat": h.name, "switch": entity, "note": "Saving the schedule. Call light_result in a few seconds."]
        case "light_result": return ["result": GardenAPI.lightResult]
        case "grow_light":
            let hs = habitats(), want = (p["habitat"] as? String ?? "").lowercased()
            guard let h = hs.first(where: { want.isEmpty ? hs.count == 1 : $0.name.lowercased().contains(want) }) else {
                throw APIError(message: hs.isEmpty ? "There is no seedling habitat yet. Drag one into the 3D Yard." : "Which habitat? \(hs.map(\.name).joined(separator: ", "))")
            }
            guard let e = h.lightEntity, !e.isEmpty else { throw APIError(message: "\(h.name) has no grow-light switch chosen yet. Pick it in the 3D Yard.") }
            guard let ha = WaterRunner.shared.haSync, ha.isUp else { throw APIError(message: "Home Assistant isn't connected, so the light can't be switched.") }
            let on = p["on"] as? Bool ?? false
            Task { try? await ha.setValve(e, on: on) }
            return ["habitat": h.name, "switch": e, "asked_for": on ? "on" : "off"]
        case "seedlings": return fetch(SeedTray.self).sorted { $0.dateSown > $1.dateSown }.map { t -> [String: Any] in
            ["crop": t.crop?.name ?? t.cropID, "variety": t.variety, "count": t.count, "where": t.place.label, "status": t.statusRaw,
             "date_sown": t.dateSown.formatted(.iso8601.year().month().day()), "days_old": t.daysOld,
             "plant_out_from": t.setOutFrom.formatted(.iso8601.year().month().day()), "plant_out_by": t.setOutBy.formatted(.iso8601.year().month().day()),
             "started_from": t.startKind.label, "rooted": t.rootedAt.map { $0.formatted(.iso8601.year().month().day()) } as Any,
             "habitat": t.habitat?.name as Any, "advice": t.isCutting ? "\(t.stageAdvice) \(CuttingNotes.note(for: t.cropID, kind: t.startKind))" : t.stageAdvice,
             "sprout_expected_from": t.sproutFrom.map(Self.dayText) as Any, "sprout_expected_by": t.sproutBy.map(Self.dayText) as Any,
             "sprouted": t.sproutedAt.map(Self.dayText) as Any, "water_check_due": t.waterDue, "next_water_check": Self.dayText(t.nextWaterCheck),
             "how_to_water": t.waterHow, "bigger_pot_from": t.potUpFrom.map(Self.dayText) as Any, "bigger_pot_by": t.potUpBy.map(Self.dayText) as Any,
             "moved_to_bigger_pot": t.pottedUpAt.map(Self.dayText) as Any, "what_the_sprout_looks_like": t.sproutGuide?.looksLike as Any] }
        case "update_seedlings":
            let want = try str(p, "crop").lowercased(), variety = optStr(p, "variety")?.lowercased()
            let all = bool(p, "all") == true
            let hits = fetch(SeedTray.self).filter { t in
                t.isGrowing && !t.isPotted && (all && want == "all" || t.displayName.lowercased().contains(want)) && (variety == nil || t.variety.lowercased().contains(variety!))
            }
            if hits.isEmpty { throw APIError(message: "No seedlings on record match '\(want)'.") }
            if hits.count > 1 && !all { throw APIError(message: "More than one matches: \(hits.map(\.displayName).joined(separator: ", ")). Give the variety, or all=true.") }
            for t in hits {
                if let b = bool(p, "sprouted") { t.sproutedAt = b ? (try date(p, "date") ?? .now) : nil }
                if bool(p, "watered") == true { t.lastWateredAt = try date(p, "date") ?? .now }
                if let b = bool(p, "moved_to_bigger_pot") { t.pottedUpAt = b ? (try date(p, "date") ?? .now) : nil }
            }
            try context.save()
            return ["ok": true, "changed": hits.map(\.displayName)]
        case "add_seedlings":
            let c = try crop(try str(p, "crop"))
            let kind = StartKind(rawValue: (p["started_from"] as? String ?? "seed").lowercased()) ?? .seed
            let t = SeedTray(cropID: c.id, variety: optStr(p, "variety") ?? "", dateSown: try date(p, "date") ?? .now,
                             count: try count(p, "count", 1...10_000) ?? 1, place: StartPlace(rawValue: (p["where"] as? String ?? "house").lowercased()) ?? .house)
            context.insert(t)
            if kind != .seed { t.startKindRaw = kind.rawValue }
            if let want = optStr(p, "habitat") {
                let hs = habitats()
                t.habitat = hs.first { $0.name.lowercased().contains(want.lowercased()) } ?? (hs.count == 1 ? hs.first : nil)
            }
            if let n = optStr(p, "notes") { t.notes = n }
            try context.save()
            return ["ok": true, "added": t.displayName, "started_from": kind.label, "count": t.count, "habitat": t.habitat?.name as Any, "advice": t.stageAdvice]
        case "log_care": return try logCare(p)
        case "care_log": return careLogJSON(p)
        case "zones": return fetch(SunZone.self).sorted { $0.sortOrder < $1.sortOrder }.map(zoneJSON)
        case "update_zone": return try updateZone(p)
        case "setup_progress": return SetupProgress.steps(inputs()).map { ["step": $0.title, "done": $0.done, "detail": $0.detail] }
        case "profile": return profileJSON()
        case "update_profile": return try updateProfile(p)
        default: throw APIError(message: "Unknown action '\(action)'. Valid: \(Self.catalog.map(\.name).joined(separator: ", "))")
        }
    }

    private static func dayText(_ d: Date) -> String { d.formatted(.iso8601.year().month().day()) }

    private func habitats() -> [Obstruction] { fetch(Obstruction.self).filter { $0.kind == .habitat }.sorted { $0.name < $1.name } }

    private func seedStarts() -> Any {
        let plan = SeedStartAdvisor.plan(seeds: fetch(SeedPacket.self))
        func rows(_ items: [SeedStartAdvisor.Item]) -> [[String: Any]] {
            items.map { i in
                var r: [String: Any] = ["crop": i.crop.name, "varieties": i.lots.map(\.variety).filter { !$0.isEmpty }, "where": i.place.rawValue,
                                        "advice": i.why, "seed": i.lots.first?.viability.rawValue ?? ""]
                if let d = i.startOn { r["start_on"] = d.formatted(.iso8601.year().month().day()) }
                return r
            }
        }
        return ["start_inside_now": rows(plan.inside), "sow_outside_now": rows(plan.outside), "next_8_weeks": rows(plan.soon),
                "later": rows(plan.later), "no_timing_for": plan.unknown.map(\.displayName)]
    }

    // MARK: Lookup helpers

    private func fetch<T: PersistentModel>(_ t: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }

    private func str(_ p: JSON, _ k: String) throws -> String {
        guard let v = p[k] as? String, !v.trimmingCharacters(in: .whitespaces).isEmpty else { throw APIError(message: "Missing '\(k)'") }
        return v
    }
    private func optStr(_ p: JSON, _ k: String) -> String? { (p[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    /// A real, finite number. "nan" and "inf" are refused: stored in a record they would later crash saving and sync.
    private func dbl(_ p: JSON, _ k: String) -> Double? {
        let v = (p[k] as? NSNumber)?.doubleValue ?? (p[k] as? String).flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        return v.flatMap { $0.isFinite ? $0 : nil }
    }
    private func given(_ p: JSON, _ k: String) -> Bool { p[k] != nil && !(p[k] is NSNull) && (p[k] as? String) != "" }
    /// An optional number that, when given, must fall inside a sensible range.
    private func num(_ p: JSON, _ k: String, _ range: ClosedRange<Double>) throws -> Double? {
        guard given(p, k) else { return nil }
        guard let v = dbl(p, k), range.contains(v) else {
            throw APIError(message: "'\(k)' must be a number from \(range.lowerBound.formatted()) to \(range.upperBound.formatted()).")
        }
        return v
    }
    /// An optional whole number inside a range.
    private func count(_ p: JSON, _ k: String, _ range: ClosedRange<Int>) throws -> Int? {
        guard given(p, k) else { return nil }
        guard let v = dbl(p, k).flatMap({ Int(exactly: $0.rounded()) }), range.contains(v) else {
            throw APIError(message: "'\(k)' must be a whole number from \(range.lowerBound) to \(range.upperBound).")
        }
        return v
    }
    private func bool(_ p: JSON, _ k: String) -> Bool? {
        if let b = p[k] as? Bool { return b }
        if let s = p[k] as? String { return ["true", "yes", "1"].contains(s.lowercased()) }
        return nil
    }
    /// An optional date. A date that can't be read is an error, not "today": a harvest logged for
    /// "last Tuesday" must never be filed under the wrong day without anyone noticing.
    private func date(_ p: JSON, _ k: String) throws -> Date? {
        guard given(p, k) else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        guard let s = p[k] as? String, let d = f.date(from: String(s.trimmingCharacters(in: .whitespaces).prefix(10))) else {
            throw APIError(message: "'\(k)' must be a date written like \(day(.now)).")
        }
        return d
    }
    private func day(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d) }
    private func r(_ v: Double, _ places: Int = 2) -> Double { (v * pow(10, Double(places))).rounded() / pow(10, Double(places)) }

    /// Finds the item a loosely typed name refers to. `exact` is how many of the leading names count as the
    /// item's real name; the rest are single words that only count as a partial match. Without that split,
    /// "spinach" would settle on "Malabar spinach" just because it shares a word.
    private func match<T>(_ items: [T], _ query: String, _ names: (T) -> [String], exact: Int = .max, kind: String) throws -> T {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let singular = q.hasSuffix("es") ? String(q.dropLast(2)) : q.hasSuffix("s") ? String(q.dropLast()) : q
        for candidate in Set([q, singular, String(q.dropLast(q.hasSuffix("s") ? 1 : 0))]).sorted(by: { $0.count > $1.count }) {
            let hits = items.filter { names($0).prefix(exact).contains { $0.lowercased() == candidate } }
            if hits.count == 1 { return hits[0] }
        }
        let partial = items.filter { names($0).contains { $0.lowercased().contains(q) || q.contains($0.lowercased()) } }
        if partial.count == 1 { return partial[0] }
        if partial.count > 1 { throw APIError(message: "'\(query)' matches several \(kind)s: \(partial.map { names($0)[0] }.joined(separator: ", ")). Be more specific.") }
        throw APIError(message: "No \(kind) matches '\(query)'. Options: \(items.map { names($0)[0] }.prefix(40).joined(separator: ", "))")
    }

    func crop(_ q: String) throws -> Crop {
        try match(CropDatabase.all, q, { [$0.name, $0.id] + $0.name.components(separatedBy: CharacterSet(charactersIn: " /()")).filter { $0.count > 3 } }, exact: 2, kind: "crop")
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
                     plantings: fetch(Planting.self), gauge: fetch(RainGaugeReading.self), expenses: fetch(Expense.self),
                     care: fetch(CareEvent.self), yardPlants: fetch(YardPlant.self), trays: fetch(SeedTray.self))
    }

    // MARK: Care log

    private func yardPlant(_ q: String) throws -> YardPlant { try match(fetch(YardPlant.self), q, { [$0.name, $0.displayName] }, kind: "plant") }

    /// "I see aphids on the kale", "fed the tangelo", "the podocarpus is 7 ft now".
    private func logCare(_ p: JSON) throws -> JSON {
        guard let kind = CareKind(rawValue: (p["kind"] as? String) ?? "note") else {
            throw APIError(message: "'kind' must be one of \(CareKind.allCases.map(\.rawValue).joined(separator: ", "))")
        }
        var bed: GardenBed?, planting: Planting?, plant: YardPlant?
        if let q = p["plant"] as? String, !q.isEmpty {
            plant = try yardPlant(q)
        } else if let q = p["bed"] as? String, !q.isEmpty {
            bed = try self.bed(q)
            if let c = p["crop"] as? String, !c.isEmpty { planting = try self.planting(crop: c, bed: q) }
        } else if let c = p["crop"] as? String, !c.isEmpty {
            planting = try self.planting(crop: c, bed: nil)
        } else {
            throw APIError(message: "Say what it's about: 'bed' (with an optional 'crop'), 'crop', or 'plant'")
        }
        var pest: Pest?
        if let q = p["pest"] as? String, !q.isEmpty { pest = try self.pest(q) }
        if kind == .pest, pest == nil { throw APIError(message: "A pest report needs 'pest' (a name from the pest list)") }
        let e = CareEvent(kind: kind, date: try date(p, "date") ?? .now, note: (p["note"] as? String) ?? "", pestID: pest?.id,
                          heightFt: dbl(p, "height_ft"), bed: bed ?? planting?.bed, planting: planting, plant: plant)
        context.insert(e)
        if let plant, kind == .growth, let h = e.heightFt, h > 0 { plant.heightFt = h }
        var out: JSON = ["ok": true, "logged": e.summary, "about": e.targetName, "date": day(e.date)]
        if let pest, kind == .pest {
            out["advice"] = ["signs": pest.signs, "do_first": pest.mechanical, "helpers": pest.biological,
                             "if_needed": pest.organic.map { "\($0.product): \($0.note)" },
                             "next": "A to-do to deal with it is on the list now, and a reminder to check again follows the treatment."]
        }
        return out
    }

    private func waterSchedule() -> JSON {
        let plans = WaterSchedule.plan(lines: fetch(WaterLine.self), beds: fetch(GardenBed.self), plants: fetch(YardPlant.self),
                                       weather: weather.days, gauge: fetch(RainGaugeReading.self))
        if plans.isEmpty { return ["lines": [JSON](), "note": "No water lines are drawn yet. Draw one in the 3D Yard on the Mac (Draw Water Line)."] }
        return ["lines": plans.map { plan -> JSON in
            ["line": plan.line.name, "valve": plan.line.valveEntity, "inches_per_hour": plan.line.ratePerHour,
             "waters": plan.bedNames + plan.plantNames, "note": plan.note as Any,
             "last_run": plan.line.lastRunAt.map { day($0) } as Any,
             "runs": plan.runs.map { ["when": $0.whenText, "date": day($0.start), "minutes": $0.minutes, "inches": ($0.inches * 100).rounded() / 100, "why": $0.why] }]
        }]
    }

    private func careLogJSON(_ p: JSON) -> JSON {
        let events = fetch(CareEvent.self).sorted { $0.date > $1.date }.prefix(Int(dbl(p, "limit") ?? 30))
        return ["entries": events.map { ["date": day($0.date), "kind": $0.kind.rawValue, "about": $0.targetName, "summary": $0.summary, "pest": $0.pest?.name as Any] }]
    }

    private var casters: [ShadeCaster] { ShadeCaster.all(fetch(Obstruction.self), fetch(YardPlant.self), frame: Home.frame) }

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
        ActionCompleter.toggle(item, done: !done, completions: completions, beds: fetch(GardenBed.self), plants: fetch(YardPlant.self), context: context)
        return ["ok": true, "action": item.title, "done": done]
    }

    private func recommendations(date: Date, limit: Int) -> [JSON] {
        let i = inputs()
        return RecommendationEngine.recommendations(date: date, beds: i.beds, seeds: i.seeds, frame: Home.frame, casters: casters, weather: weather)
            .prefix(max(0, limit)).map { r in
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
        ["past": weather.past.map(dayJSON), "forecast": weather.forecast.map(dayJSON), "rain_last_7_days_in": r(weather.rain(lastDays: 7)),
         "alerts": weather.alerts, "source": weather.sourceNote, "home_assistant": weather.haSync?.state.label ?? "not set up",
         "updated": weather.lastUpdated.map { $0.formatted(date: .omitted, time: .shortened) } as Any]
    }

    private func waterJSON(_ b: GardenBed) -> JSON {
        if b.isTower {
            let t = TowerWaterPlan.plan(for: b, weather: weather.days)
            return ["bed": b.name, "kind": "planter tower", "action": t.planted == 0 ? "noCrops" : "schedule", "advice": "\(t.headline). \(t.detail)",
                    "next_days": t.days.map { ["date": day($0.date), "times": $0.times, "gallons_each": r($0.gallonsEach, 1), "note": $0.note] },
                    "crops": b.activePlantings.map { $0.crop?.name ?? $0.cropID }]
        }
        let s = WaterBalance.status(for: b, weather: weather.days, gaugeReadings: fetch(RainGaugeReading.self))
        let action: String = switch s.action { case .waterNow: "waterNow"; case .waterSoon: "waterSoon"; case .rainExpected: "rainExpected"; case .ok: "ok"; case .noCrops: "noCrops" }
        return ["bed": b.name, "action": action, "advice": s.recommendation, "apply_in": r(s.applyIn), "soil_water_pct": Int(s.percentFull * 100),
                "crop_need_7d_in": r(s.last7NeedIn), "rain_7d_in": r(s.last7RainIn), "irrigation_7d_in": r(s.last7IrrigationIn), "crops": s.cropNames]
    }

    /// One day (the 15th of a month) at a bed or zone: every half hour, whether the sun reaches it and what is in the way.
    private func sunDay(_ p: JSON) throws -> JSON {
        let frame = Home.frame
        let pt: SIMD2<Double>
        var own: YardRect?
        if let name = optStr(p, "bed") {
            let b = try match(fetch(GardenBed.self), name, { [$0.name] }, kind: "bed")
            pt = frame.toXY(b.coordinate); own = ZonePlacement.rect(b, frame: frame)
        }
        else {
            let z = try match(fetch(SunZone.self), try str(p, "zone"), { [$0.name] }, kind: "sun zone")
            guard let f = z.footprint else { throw APIError(message: "That zone has no place in the yard yet.") }
            pt = frame.toXY(.init(latitude: f.latitude, longitude: f.longitude))
        }
        let month = (p["month"] as? Int) ?? Calendar.current.component(.month, from: .now)
        let date = Calendar.current.date(from: DateComponents(year: Calendar.current.component(.year, from: .now), month: month, day: 15)) ?? .now
        let obstructions = fetch(Obstruction.self).filter(\.kind.castsShade), plants = fetch(YardPlant.self).filter(\.isActive)
        let named: [(String, ShadeCaster)] = obstructions.map { ($0.name, ShadeCaster($0, frame: frame)) } + plants.map { ($0.name, ShadeCaster($0, frame: frame)) }
        let f = DateFormatter(); f.timeZone = SolarCalculator.tz; f.dateFormat = "h:mm a"
        let rows: [String] = SolarCalculator.daySamples(date: date, latitude: Home.latitude, longitude: Home.longitude, stepMinutes: 30, minElevation: SunExposure.minUsefulElevation).map { t, sun in
            var why: [String] = named.filter { $0.1.shadeFraction(at: pt, sun: sun, month: month) > 0 }.map { "traced: \($0.0)" }
            let az = sun.azimuth * .pi / 180
            let start = own.map { $0.exitDistance(from: pt, dir: SIMD2(sin(az), cos(az))) + 0.2 } ?? 0.5
            if let h = ScanShade.current?.blocker(pt, sun: sun, from: start) {
                why.append("scan: something \(Int((h.height / 0.3048).rounded())) ft high, \(Int((h.distance / 0.3048).rounded())) ft away")
            }
            return "\(f.string(from: t))  sun \(Int(sun.elevation))° high toward \(Int(sun.azimuth))°  \(why.isEmpty ? "IN SUN" : why.joined(separator: "; "))"
        }
        return ["month": month, "day": rows]
    }

    /// The numbers behind the sun estimates, so they can be checked against what was measured.
    private func sunCheck() -> JSON {
        let frame = Home.frame, all = casters, zones = fetch(SunZone.self), scan = ScanShade.current
        func months(at p: SIMD2<Double>, _ c: [ShadeCaster]) -> [Double] {
            (1...12).map { r(SunExposure.monthlyModelHours(at: p, month: $0, latitude: Home.latitude, longitude: Home.longitude, casters: c), 1) }
        }
        func three(at p: SIMD2<Double>) -> JSON {
            let full = months(at: p, all)
            ScanShade.current = nil
            let traced = months(at: p, all), open = months(at: p, [])
            ScanShade.current = scan
            return ["estimate_all_shade": full, "estimate_traced_shade_only": traced, "open_sky": open,
                    "scan_ground_ft": scan?.groundHeight(at: p).map { r($0 / 0.3048, 1) } as Any]
        }
        func xy(_ p: SIMD2<Double>) -> String { "\(Int((p.x / 0.3048).rounded())) ft east, \(Int((p.y / 0.3048).rounded())) ft north of the home point" }
        let beds: [JSON] = fetch(GardenBed.self).sorted { $0.name < $1.name }.map { b in
            let p = frame.toXY(b.coordinate)
            var j = three(at: p)
            j["bed"] = b.name; j["where"] = xy(p)
            j["size_ft"] = "\(b.widthFt.formatted())×\(b.lengthFt.formatted())"
            j["linked_zone"] = b.sunZone?.name as Any
            j["sits_inside_zone"] = ZonePlacement.zone(at: p, zones: zones, frame: frame)?.name as Any
            j["whole_bed_estimate"] = (1...12).map { r(SunExposure.monthlyModelHours(b, month: $0, frame: frame, casters: all), 1) }
            return j
        }
        let zs: [JSON] = zones.sorted { $0.sortOrder < $1.sortOrder }.map { z in
            var j: JSON = ["zone": z.name, "recorded_hours": z.monthlyHours, "measured_months": z.measuredMonths, "placed": z.footprint != nil]
            if let f = z.footprint {
                let p = frame.toXY(.init(latitude: f.latitude, longitude: f.longitude))
                j.merge(three(at: p)) { a, _ in a }
                j["where"] = xy(p); j["size_ft"] = "\(Int(f.widthFt))×\(Int(f.lengthFt)), turned \(Int(f.rotationDeg))°"
            }
            return j
        }
        let things: [JSON] = fetch(Obstruction.self).filter(\.kind.castsShade).map { o in
            ["name": o.name, "kind": o.kind.rawValue, "height_ft": o.heightFt, "where": xy(frame.toXY(o.coordinate)),
             "size_ft": o.kind.isRectangular ? "\(Int(o.widthFt))×\(Int(o.lengthFt)), turned \(Int(o.rotationDeg))°" : "radius \(Int(o.radiusFt))"]
        } + fetch(YardPlant.self).filter(\.isActive).map { ["name": $0.name, "kind": "tree or shrub", "where": xy(frame.toXY($0.coordinate))] }
        return ["beds": beds, "zones": zs, "shade_casters": things,
                "scan": scan == nil ? "no lined-up 3D scan in use" : "3D scan in use",
                "home": ["latitude": r(Home.latitude, 3), "longitude": r(Home.longitude, 3)]]
    }

    private func bedJSON(_ b: GardenBed) -> JSON {
        let m = Calendar.current.component(.month, from: .now)
        let model = SunExposure.monthlyModelHours(b, month: m, frame: Home.frame, casters: casters)
        let used = b.activePlantings.reduce(0.0) { acc, p in let s = Double(p.crop?.spacingIn ?? 12) / 12; return acc + Double(p.quantity) * s * s }
        return ["name": b.name, "size_ft": "\(b.widthFt.formatted())×\(b.lengthFt.formatted())", "raised": b.isRaised,
                "planter_tower": b.isTower ? "\(b.tiers) tiers × \(b.pockets) pockets, \(b.filledSlots) of \(b.slotCount) planted" as Any : NSNull(),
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

    private func pests(_ p: JSON) throws -> [JSON] {
        let month = try count(p, "month", 1...12) ?? Calendar.current.component(.month, from: .now)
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
                "spend_by_category": Dictionary(byCat.map { ($0.key.label, $0.value) }, uniquingKeysWith: +),
                "value_by_crop": Dictionary(byCrop.map { (CropDatabase.crop($0.key)?.name ?? $0.key, $0.value) }, uniquingKeysWith: +),
                "note": "ROI values are percentages. Harvest value uses editable grocery-price estimates."]
    }

    private func cropValues(limit: Int) -> [JSON] {
        CropDatabase.all.map { c -> (Crop, (perSqFt: Double, perSqFtMonth: Double)) in (c, Finance.valueDensity(c)) }
            .sorted { $0.1.perSqFtMonth > $1.1.perSqFtMonth }.prefix(max(0, limit))
            .map { ["crop": $0.0.name, "usd_per_sqft_month": r($0.1.perSqFtMonth), "usd_per_sqft_season": r($0.1.perSqFt), "price_per_lb": Finance.price($0.0.id)] }
    }

    private func moon(days: Int) -> JSON {
        ["days": MoonCalculator.days(from: .now, count: max(1, min(days, 60))).map { m in ["date": day(m.date), "phase": m.phaseName, "sign": m.sign.name, "fertility": m.sign.fertility.rawValue,
                                                                         "good_for": AlmanacActivity.allCases.filter { $0.isFavorable(m) }.map(\.rawValue)] },
         "rules": Dictionary(AlmanacActivity.allCases.map { ($0.rawValue, $0.rule) }, uniquingKeysWith: { a, _ in a })]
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
         "beds": z.beds.map(\.name), "notes": z.notes, "placed_in_yard": z.footprint != nil]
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
        context.insert(WaterLog(date: try date(p, "date") ?? .now, inches: inches, note: "Logged via Claude", bed: b))
        return ["ok": true, "bed": b.name, "inches": inches, "now": waterJSON(b)]
    }

    private func logRain(_ p: JSON) throws -> JSON {
        guard let inches = dbl(p, "inches"), inches >= 0, inches < 20 else { throw APIError(message: "'inches' must be 0–20") }
        let d = try date(p, "date") ?? .now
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
        let b = GardenBed(name: name, latitude: c.latitude, longitude: c.longitude, widthFt: try num(p, "width_ft", 0.5...200) ?? 4, lengthFt: try num(p, "length_ft", 0.5...200) ?? 8,
                          rotationDeg: rot, isRaised: raised, notes: "Added via Claude (\(loc.label)). Adjust position on the Sun Map.")
        let soils = fetch(SoilProfile.self)
        b.soil = raised ? (soils.first { $0.source == .raisedBedMix } ?? soils.first { $0.source == .native }) : soils.first { $0.source == .native }
        if let zn = loc.zoneName { b.sunZone = fetch(SunZone.self).first { $0.name == zn } }
        context.insert(b)
        // Where the zones have a place in the yard, the spot the bed landed on decides its zone.
        if b.sunZone == nil { ZonePlacement.assign(b, zones: fetch(SunZone.self), frame: Home.frame) }
        return ["ok": true, "bed": bedJSON(b)]
    }

    private func updateBed(_ p: JSON) throws -> JSON {
        let b = try bed(try str(p, "bed"))
        if let s = optStr(p, "soil") { b.soil = try match(fetch(SoilProfile.self), s, { [$0.name] }, kind: "soil profile") }
        if let z = optStr(p, "zone") { b.sunZone = z.lowercased() == "none" ? nil : try match(fetch(SunZone.self), z, { [$0.name] }, kind: "sun zone") }
        if let w = try num(p, "width_ft", 0.5...200) { b.widthFt = w }
        if let l = try num(p, "length_ft", 0.5...200) { b.lengthFt = l }
        if let r = bool(p, "raised") { b.isRaised = r }
        if let n = optStr(p, "notes") { b.notes = n }
        return ["ok": true, "bed": bedJSON(b)]
    }

    private func addPlanting(_ p: JSON) throws -> JSON {
        let c = try crop(try str(p, "crop")), b = try bed(try str(p, "bed"))
        let when = try date(p, "date") ?? .now
        let quantity = try count(p, "quantity", 1...10_000) ?? 1
        let seedUsed = try num(p, "seed_used", 0...100_000)
        let pl = Planting(cropID: c.id, variety: optStr(p, "variety") ?? "", datePlanted: when, quantity: quantity, bed: b)
        context.insert(pl)
        if b.isTower { pl.slot = b.freeSlots.first }
        var notes: [String] = []
        if let used = seedUsed, used > 0 {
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
        let when = try date(p, "date") ?? .now
        pl.yieldLbs += lbs
        context.insert(HarvestLog(date: when, lbs: lbs, planting: pl))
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
        let thisYear = Calendar.current.component(.year, from: .now)
        let s = SeedPacket(cropID: c?.id ?? "custom", variety: optStr(p, "variety") ?? "", quantity: try num(p, "quantity", 0...1_000_000) ?? 1,
                           unit: optStr(p, "unit").flatMap { SeedUnit(rawValue: $0) } ?? .packets,
                           packedForYear: try count(p, "year", 1990...(thisYear + 1)) ?? thisYear)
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
        let quantity = try num(p, "quantity", 0...1_000_000), germ = try num(p, "germ_test_percent", 0...100)
        if let quantity { s.quantity = quantity }
        if let germ { s.germTestPercent = germ }
        return ["ok": true, "seed": seedJSON(s)]
    }

    private func updateSoil(_ p: JSON) throws -> JSON {
        let name = try str(p, "name")
        // Check every number before touching anything, so a bad value can't leave a half-updated soil test.
        let ph = try num(p, "ph", 3...10), om = try num(p, "organic_matter_pct", 0...100)
        let sand = try num(p, "sand_pct", 0...100), silt = try num(p, "silt_pct", 0...100), clay = try num(p, "clay_pct", 0...100)
        let nP = try num(p, "n_ppm", 0...100_000), pP = try num(p, "p_ppm", 0...100_000), kP = try num(p, "k_ppm", 0...100_000)
        let all = fetch(SoilProfile.self)
        let q = name.lowercased().trimmingCharacters(in: .whitespaces)
        let s: SoilProfile
        if let hit = all.first(where: { $0.name.lowercased() == q }) {
            s = hit
        } else {
            let partial = all.filter { $0.name.lowercased().contains(q) }
            if partial.count > 1 { throw APIError(message: "'\(name)' matches several soil profiles: \(partial.map(\.name).joined(separator: ", ")). Use the full name.") }
            s = partial.first ?? {
                let n = SoilProfile(name: name, source: optStr(p, "source").flatMap { SoilSource(rawValue: $0) } ?? .native)
                context.insert(n); return n
            }()
        }
        if let ph { s.pH = ph }
        if let om { s.organicMatterPct = om }
        if let sand { s.sandPct = sand }
        if let silt { s.siltPct = silt }
        if let clay { s.clayPct = clay }
        if let nP { s.nitrogenPPM = nP }
        if let pP { s.phosphorusPPM = pP }
        if let kP { s.potassiumPPM = kP }
        if let v = bool(p, "lab_tested") { s.labTested = v }
        return ["ok": true, "soil": soilJSON(s)]
    }

    private func updateCompost(_ p: JSON) throws -> JSON {
        let name = try str(p, "name")
        let temp = try num(p, "temp_f", 0...212), greens = try num(p, "greens_parts", 0...1000), browns = try num(p, "browns_parts", 0...1000)
        let b = fetch(CompostBatch.self).first { $0.name.lowercased() == name.lowercased() } ?? {
            let n = CompostBatch(name: name); context.insert(n); return n
        }()
        if bool(p, "turned") == true { b.lastTurned = .now }
        if let temp { b.lastTempF = temp }
        if let s = optStr(p, "status"), let st = CompostStatus(rawValue: s.lowercased()) { b.status = st }
        if let greens { b.greensParts = greens }
        if let browns { b.brownsParts = browns }
        if let i = optStr(p, "ingredients") { b.ingredients = i }
        return ["ok": true, "compost": compostJSON(b)]
    }

    private func addExpense(_ p: JSON) throws -> JSON {
        guard let amt = dbl(p, "amount"), amt > 0, amt <= 1_000_000 else { throw APIError(message: "'amount' must be more than 0 dollars") }
        let when = try date(p, "date") ?? .now, lifespan = try count(p, "lifespan_years", 1...100)
        let cat = optStr(p, "category").flatMap { s in ExpenseCategory.allCases.first { $0.rawValue.lowercased() == s.lowercased() || $0.label.lowercased().contains(s.lowercased()) } } ?? .other
        let e = Expense(date: when, category: cat, item: optStr(p, "item") ?? cat.label, amount: amt)
        e.vendor = optStr(p, "vendor") ?? ""
        if let lifespan { e.lifespanYears = lifespan }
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
        let height = try num(p, "max_plant_height_ft", 0...100), month = try count(p, "month", 1...12), hours = try num(p, "hours", 0...16)
        if let h = height { z.maxPlantHeightFt = h > 0 ? h : nil }
        if let m = month {
            var hrs = z.monthlyHours, win = z.sunWindows
            while hrs.count < 12 { hrs.append(-1) }
            while win.count < 12 { win.append("") }
            if let h = hours { hrs[m - 1] = h }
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
        if let h = try num(p, "panel_lower_edge_ft", 0...100) {
            prof.panelLowerEdgeFt = h; prof.panelHeightUnknown = false
            for z in fetch(SunZone.self) where z.panelShadeRisk { z.maxPlantHeightFt = h }
        }
        GardenProfile.current = prof
        return ["ok": true, "profile": profileJSON()]
    }
}
