import Foundation
import SwiftData
import CoreLocation

/// Converts between the Mac's SwiftData records and the Garden OS Home Assistant data format
/// (custom_components/garden_os/engine/api.py). Field names are the HA (snake_case) ones.
@MainActor
enum HASyncCodec {
    /// The kinds of record every version of the Home Assistant integration keeps.
    static let core = ["beds", "plantings", "harvests", "water_logs", "rain_readings", "seeds", "soils", "compost",
                       "expenses", "zones", "obstructions"]
    /// Trees and shrubs outside beds, the care log and water lines. Integration 1.1 and later keeps these too.
    static let extra = ["yard_plants", "care_events", "water_lines"]
    /// What the connected Home Assistant said it keeps. Until it says otherwise, only the core kinds are sent,
    /// and the rest stay safely on this Mac.
    static var remoteCollections: Set<String> = Set(core)
    /// The kinds of record that are synced with the Home Assistant connected right now.
    static var collections: [String] { (core + extra).filter(remoteCollections.contains) }

    // MARK: Dates

    private static let dayFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "America/New_York"); return f
    }()
    private static let iso = ISO8601DateFormatter()
    static func day(_ d: Date?) -> Any { d.map { dayFmt.string(from: $0) } ?? NSNull() }
    static func ts(_ d: Date?) -> Any { d.map { iso.string(from: $0) } ?? NSNull() }
    static func date(_ v: Any?) -> Date? {
        guard let s = v as? String, !s.isEmpty else { return nil }
        if s.count <= 10 { return dayFmt.date(from: s) }
        return iso.date(from: s) ?? dayFmt.date(from: String(s.prefix(10)))
    }
    private static func n(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
    /// Whole number from a JSON value. Anything that isn't a sensible whole number is treated as missing.
    private static func whole(_ v: Any?) -> Int? { n(v).flatMap { Int(exactly: $0.rounded()) } }
    private static func opt(_ v: Double?) -> Any { v ?? NSNull() }
    private static func opt(_ v: String?) -> Any { v ?? NSNull() }
    private static func opt(_ v: Int?) -> Any { v ?? NSNull() }

    /// Assigns sync ids to anything that doesn't have one yet. Returns true if any were assigned.
    @discardableResult
    static func assignIDs(_ ctx: ModelContext) -> Bool {
        var changed = false
        func fix<T: PersistentModel>(_ t: T.Type, _ get: (T) -> String?, _ set: (T, String) -> Void) {
            for m in (try? ctx.fetch(FetchDescriptor<T>())) ?? [] where get(m) == nil {
                set(m, UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()); changed = true
            }
        }
        fix(GardenBed.self, { $0.syncID }, { $0.syncID = $1 })
        fix(Planting.self, { $0.syncID }, { $0.syncID = $1 })
        fix(HarvestLog.self, { $0.syncID }, { $0.syncID = $1 })
        fix(WaterLog.self, { $0.syncID }, { $0.syncID = $1 })
        fix(RainGaugeReading.self, { $0.syncID }, { $0.syncID = $1 })
        fix(SeedPacket.self, { $0.syncID }, { $0.syncID = $1 })
        fix(SoilProfile.self, { $0.syncID }, { $0.syncID = $1 })
        fix(CompostBatch.self, { $0.syncID }, { $0.syncID = $1 })
        fix(Expense.self, { $0.syncID }, { $0.syncID = $1 })
        fix(SunZone.self, { $0.syncID }, { $0.syncID = $1 })
        fix(Obstruction.self, { $0.syncID }, { $0.syncID = $1 })
        fix(YardPlant.self, { $0.syncID }, { $0.syncID = $1 })
        fix(CareEvent.self, { $0.syncID }, { $0.syncID = $1 })
        fix(WaterLine.self, { $0.syncID }, { $0.syncID = $1 })
        if changed { try? ctx.save() }
        return changed
    }

    // MARK: Export (Mac → HA)

    static func export(_ ctx: ModelContext) -> [String: Any] {
        assignIDs(ctx)
        func all<T: PersistentModel>(_ t: T.Type) -> [T] { (try? ctx.fetch(FetchDescriptor<T>())) ?? [] }
        func keyed<T>(_ items: [T], _ id: (T) -> String?, _ rec: (T) -> [String: Any]) -> [String: Any] {
            Dictionary(items.compactMap { m in id(m).map { ($0, rec(m).merging(["id": $0]) { a, _ in a }) } }, uniquingKeysWith: { a, _ in a })
        }
        var d: [String: Any] = [:]
        d["beds"] = keyed(all(GardenBed.self), { $0.syncID }) { b in
            ["name": b.name, "latitude": b.latitude, "longitude": b.longitude, "width_ft": b.widthFt, "length_ft": b.lengthFt,
             "rotation_deg": b.rotationDeg, "is_raised": b.isRaised, "notes": b.notes, "created": ts(b.createdAt),
             "soil_id": opt(b.soil?.syncID), "zone_id": opt(b.sunZone?.syncID), "water_switch": opt(b.waterSwitch),
             "application_rate_in_per_hr": opt(b.applicationRateInPerHr), "tower_tiers": opt(b.towerTiers), "tower_pockets": opt(b.towerPockets)]
        }
        d["plantings"] = keyed(all(Planting.self), { $0.syncID }) { p in
            ["crop_id": p.cropID, "variety": p.variety, "date_planted": day(p.datePlanted), "quantity": p.quantity, "is_active": p.isActive,
             "harvest_ended": day(p.harvestEnded), "yield_lbs": p.yieldLbs, "notes": p.notes, "bed_id": opt(p.bed?.syncID), "slot": opt(p.slot)]
        }
        d["harvests"] = keyed(all(HarvestLog.self), { $0.syncID }) { h in
            ["date": day(h.date), "lbs": h.lbs, "planting_id": opt(h.planting?.syncID)]
        }
        d["water_logs"] = keyed(all(WaterLog.self), { $0.syncID }) { w in
            ["date": day(w.date), "inches": w.inches, "note": w.note, "bed_id": opt(w.bed?.syncID)]
        }
        d["rain_readings"] = keyed(all(RainGaugeReading.self), { $0.syncID }) { r in ["date": day(r.date), "inches": r.inches] }
        d["seeds"] = keyed(all(SeedPacket.self), { $0.syncID }) { s in
            ["crop_id": s.cropID, "custom_name": s.customName, "variety": s.variety, "quantity": s.quantity, "unit": s.unitRaw,
             "packed_for_year": s.packedForYear, "source": s.source, "storage_location": s.storageLocation, "germ_test_percent": opt(s.germTestPercent),
             "is_open_pollinated": s.isOpenPollinated, "saved_myself": s.savedMyself, "notes": s.notes, "date_added": ts(s.dateAdded)]
        }
        d["soils"] = keyed(all(SoilProfile.self), { $0.syncID }) { s in
            ["name": s.name, "source": s.sourceRaw, "supplier": s.supplier, "date_added": ts(s.dateAdded), "volume_cu_yd": s.volumeCuYd,
             "sand_pct": s.sandPct, "silt_pct": s.siltPct, "clay_pct": s.clayPct, "organic_matter_pct": s.organicMatterPct, "ph": s.pH,
             "nitrogen_ppm": opt(s.nitrogenPPM), "phosphorus_ppm": opt(s.phosphorusPPM), "potassium_ppm": opt(s.potassiumPPM),
             "calcium_ppm": opt(s.calciumPPM), "magnesium_ppm": opt(s.magnesiumPPM), "lab_tested": s.labTested, "notes": s.notes]
        }
        d["compost"] = keyed(all(CompostBatch.self), { $0.syncID }) { b in
            ["name": b.name, "method": b.methodRaw, "status": b.statusRaw, "start_date": day(b.startDate), "last_turned": day(b.lastTurned),
             "greens_parts": b.greensParts, "browns_parts": b.brownsParts, "ingredients": b.ingredients, "last_temp_f": opt(b.lastTempF),
             "moisture": b.moisture, "volume_cu_ft": b.volumeCuFt, "notes": b.notes]
        }
        d["expenses"] = keyed(all(Expense.self), { $0.syncID }) { e in
            ["date": day(e.date), "category": e.categoryRaw, "item": e.item, "vendor": e.vendor, "amount": e.amount,
             "lifespan_years": e.lifespanYears, "notes": e.notes]
        }
        d["zones"] = keyed(all(SunZone.self), { $0.syncID }) { z in
            ["name": z.name, "area": z.area, "monthly_hours": z.monthlyHours, "sun_windows": z.sunWindows, "measured_months": z.measuredMonths,
             "source": z.source, "panel_shade_risk": z.panelShadeRisk, "max_plant_height_ft": opt(z.maxPlantHeightFt), "notes": z.notes,
             "sort_order": z.sortOrder, "latitude": opt(z.latitude), "longitude": opt(z.longitude), "width_ft": opt(z.widthFt),
             "length_ft": opt(z.lengthFt), "rotation_deg": opt(z.rotationDeg)]
        }
        d["obstructions"] = keyed(all(Obstruction.self), { $0.syncID }) { o in
            ["name": o.name, "kind": o.kindRaw, "latitude": o.latitude, "longitude": o.longitude, "height_ft": o.heightFt,
             "radius_ft": o.radiusFt, "width_ft": o.widthFt, "length_ft": o.lengthFt, "rotation_deg": o.rotationDeg]
        }
        d["yard_plants"] = keyed(all(YardPlant.self), { $0.syncID }) { p in
            // "catalog_name", "group" and "deciduous" are looked up from the plant list so Home Assistant can give
            // feeding and shade advice without carrying the whole list. They are not read back.
            ["name": p.name, "catalog_id": p.catalogID, "catalog_name": p.catalog?.name ?? "", "group": p.catalog?.group.rawValue ?? "",
             "deciduous": LandscapePlants.deciduous.contains(p.catalogID), "kind": p.kindRaw, "latitude": p.latitude, "longitude": p.longitude,
             "height_ft": p.heightFt, "spread_ft": p.spreadFt, "length_ft": p.lengthFt, "rotation_deg": p.rotationDeg,
             "planted": day(p.plantedAt), "variety": p.variety, "notes": p.notes, "is_active": p.isActive, "created": ts(p.createdAt),
             "water_switch": opt(p.waterSwitch), "in_pot": p.inPot]
        }
        d["care_events"] = keyed(all(CareEvent.self), { $0.syncID }) { e in
            ["date": ts(e.date), "kind": e.kindRaw, "note": e.note, "pest_id": opt(e.pestID), "height_ft": opt(e.heightFt),
             "bed_id": opt(e.bed?.syncID), "planting_id": opt(e.planting?.syncID), "plant_id": opt(e.plant?.syncID), "created": ts(e.createdAt)]
        }
        d["water_lines"] = keyed(all(WaterLine.self), { $0.syncID }) { l in
            ["name": l.name, "valve_entity": l.valveEntity, "kind": l.kindRaw, "points": l.points.map { [$0.latitude, $0.longitude] },
             "rate_in_per_hr": l.ratePerHour, "created": ts(l.createdAt), "last_run": ts(l.lastRunAt), "last_run_minutes": opt(l.lastRunMinutes)]
        }
        d["completions"] = Dictionary(all(ActionCompletion.self).map { ($0.key, iso.string(from: $0.completedAt)) }, uniquingKeysWith: { a, _ in a })
        d["profile"] = profileToHA(GardenProfile.current)
        let ud = UserDefaults.standard
        d["settings"] = [
            "home": ["latitude": Home.latitude, "longitude": Home.longitude, "address": ud.string(forKey: "homeAddress") ?? Home.defaultAddress],
            "almanac_notes": ud.string(forKey: "almanacNotes") ?? "",
            "price_overrides": Finance.priceOverrides,
            "water_rate_per_kgal": Finance.waterRatePerKgal,
        ] as [String: Any]
        return d
    }

    static func profileToHA(_ p: GardenProfile) -> [String: Any] {
        ["onboarding_completed": p.onboardingCompleted, "location_confirmed": p.locationConfirmed,
         "house_frontage_ft": p.houseFrontageFt, "house_depth_ft": p.houseDepthFt, "house_height_ft": p.houseHeightFt,
         "house_rotation_deg": p.houseRotationDeg, "side_yard_width_ft": p.sideYardWidthFt, "fence_height_ft": p.fenceHeightFt,
         "house_traced": p.houseTraced, "panel_lower_edge_ft": opt(p.panelLowerEdgeFt), "panel_height_unknown": p.panelHeightUnknown,
         "irrigation": p.irrigation.rawValue, "mulched": p.mulched, "has_rain_gauge": p.hasRainGauge,
         "water_questions_answered": p.waterQuestionsAnswered, "goal": p.goal.rawValue, "favorite_crops": p.favoriteCrops,
         "avoid_crops": p.avoidCrops, "goals_answered": p.goalsAnswered, "soil_answered": p.soilAnswered, "seeds_answered": p.seedsAnswered,
         "spending_answered": p.spendingAnswered, "claude_answered": p.claudeAnswered]
    }

    static func profileFromHA(_ j: [String: Any], base: GardenProfile) -> GardenProfile {
        var p = base
        func b(_ k: String) -> Bool? { j[k] as? Bool }
        func d(_ k: String) -> Double? { n(j[k]) }
        p.onboardingCompleted = b("onboarding_completed") ?? p.onboardingCompleted
        p.locationConfirmed = b("location_confirmed") ?? p.locationConfirmed
        p.houseFrontageFt = d("house_frontage_ft") ?? p.houseFrontageFt
        p.houseDepthFt = d("house_depth_ft") ?? p.houseDepthFt
        p.houseHeightFt = d("house_height_ft") ?? p.houseHeightFt
        p.houseRotationDeg = d("house_rotation_deg") ?? p.houseRotationDeg
        p.sideYardWidthFt = d("side_yard_width_ft") ?? p.sideYardWidthFt
        p.fenceHeightFt = d("fence_height_ft") ?? p.fenceHeightFt
        p.houseTraced = b("house_traced") ?? p.houseTraced
        p.panelLowerEdgeFt = j["panel_lower_edge_ft"] is NSNull ? nil : (d("panel_lower_edge_ft") ?? p.panelLowerEdgeFt)
        p.panelHeightUnknown = b("panel_height_unknown") ?? p.panelHeightUnknown
        p.irrigation = (j["irrigation"] as? String).flatMap(IrrigationMethod.init) ?? p.irrigation
        p.mulched = b("mulched") ?? p.mulched
        p.hasRainGauge = b("has_rain_gauge") ?? p.hasRainGauge
        p.waterQuestionsAnswered = b("water_questions_answered") ?? p.waterQuestionsAnswered
        p.goal = (j["goal"] as? String).flatMap(GardenGoal.init) ?? p.goal
        p.favoriteCrops = j["favorite_crops"] as? [String] ?? p.favoriteCrops
        p.avoidCrops = j["avoid_crops"] as? [String] ?? p.avoidCrops
        p.goalsAnswered = b("goals_answered") ?? p.goalsAnswered
        p.soilAnswered = b("soil_answered") ?? p.soilAnswered
        p.seedsAnswered = b("seeds_answered") ?? p.seedsAnswered
        p.spendingAnswered = b("spending_answered") ?? p.spendingAnswered
        p.claudeAnswered = b("claude_answered") ?? p.claudeAnswered
        return p
    }

    // MARK: Apply (HA → Mac)

    /// Makes local SwiftData match the HA snapshot: upserts by sync id, deletes records HA no longer has.
    static func apply(_ data: [String: Any], to ctx: ModelContext) {
        func recs(_ c: String) -> [String: [String: Any]] {
            (data[c] as? [String: Any] ?? [:]).compactMapValues { $0 as? [String: Any] }
        }
        func sync<T: PersistentModel>(_ c: String, _ t: T.Type, id: (T) -> String?, make: () -> T, fill: (T, [String: Any]) -> Void) -> [String: T] {
            let existing = (try? ctx.fetch(FetchDescriptor<T>())) ?? []
            var byID: [String: T] = [:]
            for m in existing { if let i = id(m) { byID[i] = m } }
            // A Home Assistant that doesn't keep this kind of record has nothing to say about it: leave this Mac's as they are.
            guard data[c] is [String: Any] else { return byID }
            let remote = recs(c)
            // Anything HA no longer has is removed: HA is the source of truth here. A record with no sync id
            // was created on this Mac a moment ago and hasn't been sent yet, so it is kept.
            for m in existing where id(m).map({ remote[$0] == nil }) ?? false { ctx.delete(m) }
            var out: [String: T] = [:]
            for (rid, r) in remote {
                let m = byID[rid] ?? { let x = make(); ctx.insert(x); return x }()
                fill(m, r)
                out[rid] = m
            }
            return out
        }
        let s = { (r: [String: Any], k: String) -> String in r[k] as? String ?? "" }
        let soils = sync("soils", SoilProfile.self, id: { $0.syncID }, make: { SoilProfile(name: "") }) { m, r in
            m.syncID = r["id"] as? String; m.name = s(r, "name"); m.sourceRaw = r["source"] as? String ?? "native"; m.supplier = s(r, "supplier")
            m.dateAdded = date(r["date_added"]) ?? m.dateAdded; m.volumeCuYd = n(r["volume_cu_yd"]) ?? 0
            m.sandPct = n(r["sand_pct"]) ?? 94; m.siltPct = n(r["silt_pct"]) ?? 3; m.clayPct = n(r["clay_pct"]) ?? 3
            m.organicMatterPct = n(r["organic_matter_pct"]) ?? 1; m.pH = n(r["ph"]) ?? 6
            m.nitrogenPPM = n(r["nitrogen_ppm"]); m.phosphorusPPM = n(r["phosphorus_ppm"]); m.potassiumPPM = n(r["potassium_ppm"])
            m.calciumPPM = n(r["calcium_ppm"]); m.magnesiumPPM = n(r["magnesium_ppm"]); m.labTested = r["lab_tested"] as? Bool ?? false; m.notes = s(r, "notes")
        }
        let zones = sync("zones", SunZone.self, id: { $0.syncID }, make: { SunZone(name: "", area: "", monthlyHours: [], sunWindows: []) }) { m, r in
            m.syncID = r["id"] as? String; m.name = s(r, "name"); m.area = s(r, "area")
            m.monthlyHours = (r["monthly_hours"] as? [Any] ?? []).map { n($0) ?? -1 }; m.sunWindows = r["sun_windows"] as? [String] ?? []
            m.measuredMonths = (r["measured_months"] as? [Any] ?? []).compactMap { whole($0) }; m.source = s(r, "source")
            m.panelShadeRisk = r["panel_shade_risk"] as? Bool ?? false; m.maxPlantHeightFt = n(r["max_plant_height_ft"]); m.notes = s(r, "notes")
            m.sortOrder = whole(r["sort_order"]) ?? 0
            // Records saved before zones had a place in the yard don't mention one; keep what this Mac has.
            if let lat = n(r["latitude"]), let lon = n(r["longitude"]) {
                m.latitude = lat; m.longitude = lon; m.widthFt = n(r["width_ft"])
                m.lengthFt = n(r["length_ft"]); m.rotationDeg = n(r["rotation_deg"])
            }
        }
        let beds = sync("beds", GardenBed.self, id: { $0.syncID }, make: { GardenBed(name: "", latitude: 0, longitude: 0) }) { m, r in
            m.syncID = r["id"] as? String; m.name = s(r, "name"); m.latitude = n(r["latitude"]) ?? Home.latitude; m.longitude = n(r["longitude"]) ?? Home.longitude
            m.widthFt = n(r["width_ft"]) ?? 4; m.lengthFt = n(r["length_ft"]) ?? 8; m.rotationDeg = n(r["rotation_deg"]) ?? 0
            m.isRaised = r["is_raised"] as? Bool ?? true; m.notes = s(r, "notes"); m.createdAt = date(r["created"]) ?? m.createdAt
            m.soil = (r["soil_id"] as? String).flatMap { soils[$0] }; m.sunZone = (r["zone_id"] as? String).flatMap { zones[$0] }
            m.waterSwitch = r["water_switch"] as? String; m.applicationRateInPerHr = n(r["application_rate_in_per_hr"])
            // An older Home Assistant copy doesn't know about planter towers; keep what this Mac has then.
            if r.keys.contains("tower_tiers") { m.towerTiers = whole(r["tower_tiers"]); m.towerPockets = whole(r["tower_pockets"]) }
        }
        let plantings = sync("plantings", Planting.self, id: { $0.syncID }, make: { Planting(cropID: "") }) { m, r in
            m.syncID = r["id"] as? String; m.cropID = s(r, "crop_id"); m.variety = s(r, "variety"); m.datePlanted = date(r["date_planted"]) ?? .now
            m.quantity = whole(r["quantity"]) ?? 1; m.isActive = r["is_active"] as? Bool ?? true; m.harvestEnded = date(r["harvest_ended"])
            m.yieldLbs = n(r["yield_lbs"]) ?? 0; m.notes = s(r, "notes"); m.bed = (r["bed_id"] as? String).flatMap { beds[$0] }
            if r.keys.contains("slot") { m.slot = whole(r["slot"]) }
        }
        _ = sync("harvests", HarvestLog.self, id: { $0.syncID }, make: { HarvestLog(lbs: 0) }) { m, r in
            m.syncID = r["id"] as? String; m.date = date(r["date"]) ?? .now; m.lbs = n(r["lbs"]) ?? 0
            m.planting = (r["planting_id"] as? String).flatMap { plantings[$0] }
        }
        _ = sync("water_logs", WaterLog.self, id: { $0.syncID }, make: { WaterLog(inches: 0) }) { m, r in
            m.syncID = r["id"] as? String; m.date = date(r["date"]) ?? .now; m.inches = n(r["inches"]) ?? 0; m.note = s(r, "note")
            m.bed = (r["bed_id"] as? String).flatMap { beds[$0] }
        }
        _ = sync("rain_readings", RainGaugeReading.self, id: { $0.syncID }, make: { RainGaugeReading(date: .now, inches: 0) }) { m, r in
            m.syncID = r["id"] as? String; m.date = date(r["date"]) ?? .now; m.inches = n(r["inches"]) ?? 0
        }
        _ = sync("seeds", SeedPacket.self, id: { $0.syncID }, make: { SeedPacket(cropID: "") }) { m, r in
            m.syncID = r["id"] as? String; m.cropID = s(r, "crop_id"); m.customName = s(r, "custom_name"); m.variety = s(r, "variety")
            m.quantity = n(r["quantity"]) ?? 0; m.unitRaw = r["unit"] as? String ?? "packets"; m.packedForYear = whole(r["packed_for_year"]) ?? Calendar.current.component(.year, from: .now)
            m.source = s(r, "source"); m.storageLocation = s(r, "storage_location"); m.germTestPercent = n(r["germ_test_percent"])
            m.isOpenPollinated = r["is_open_pollinated"] as? Bool ?? false; m.savedMyself = r["saved_myself"] as? Bool ?? false; m.notes = s(r, "notes")
            m.dateAdded = date(r["date_added"]) ?? m.dateAdded
        }
        _ = sync("compost", CompostBatch.self, id: { $0.syncID }, make: { CompostBatch(name: "") }) { m, r in
            m.syncID = r["id"] as? String; m.name = s(r, "name"); m.methodRaw = r["method"] as? String ?? "hotPile"; m.statusRaw = r["status"] as? String ?? "building"
            m.startDate = date(r["start_date"]) ?? m.startDate; m.lastTurned = date(r["last_turned"]); m.greensParts = n(r["greens_parts"]) ?? 1
            m.brownsParts = n(r["browns_parts"]) ?? 2; m.ingredients = s(r, "ingredients"); m.lastTempF = n(r["last_temp_f"])
            m.moisture = r["moisture"] as? String ?? m.moisture; m.volumeCuFt = n(r["volume_cu_ft"]) ?? 27; m.notes = s(r, "notes")
        }
        _ = sync("expenses", Expense.self, id: { $0.syncID }, make: { Expense() }) { m, r in
            m.syncID = r["id"] as? String; m.date = date(r["date"]) ?? .now; m.categoryRaw = r["category"] as? String ?? "other"; m.item = s(r, "item")
            m.vendor = s(r, "vendor"); m.amount = n(r["amount"]) ?? 0; m.lifespanYears = whole(r["lifespan_years"]) ?? 1; m.notes = s(r, "notes")
        }
        _ = sync("obstructions", Obstruction.self, id: { $0.syncID }, make: { Obstruction(name: "", kind: .evergreenTree, latitude: 0, longitude: 0, heightFt: 0) }) { m, r in
            m.syncID = r["id"] as? String; m.name = s(r, "name"); m.kindRaw = r["kind"] as? String ?? "evergreenTree"
            m.latitude = n(r["latitude"]) ?? 0; m.longitude = n(r["longitude"]) ?? 0; m.heightFt = n(r["height_ft"]) ?? 0
            m.radiusFt = n(r["radius_ft"]) ?? 10; m.widthFt = n(r["width_ft"]) ?? 40; m.lengthFt = n(r["length_ft"]) ?? 50; m.rotationDeg = n(r["rotation_deg"]) ?? 0
        }
        let plants = sync("yard_plants", YardPlant.self, id: { $0.syncID },
                          make: { YardPlant(name: "", catalogID: "other", kind: .shrub, latitude: 0, longitude: 0, heightFt: 0, spreadFt: 0) }) { m, r in
            m.syncID = r["id"] as? String; m.name = s(r, "name"); m.catalogID = r["catalog_id"] as? String ?? "other"; m.kindRaw = r["kind"] as? String ?? "shrub"
            m.latitude = n(r["latitude"]) ?? Home.latitude; m.longitude = n(r["longitude"]) ?? Home.longitude
            m.heightFt = n(r["height_ft"]) ?? 6; m.spreadFt = n(r["spread_ft"]) ?? 4; m.lengthFt = n(r["length_ft"]) ?? m.spreadFt
            m.rotationDeg = n(r["rotation_deg"]) ?? 0; m.plantedAt = date(r["planted"]); m.variety = s(r, "variety"); m.notes = s(r, "notes")
            m.isActive = r["is_active"] as? Bool ?? true; m.createdAt = date(r["created"]) ?? m.createdAt; m.waterSwitch = r["water_switch"] as? String
            // An older Home Assistant add-on doesn't keep this, so a missing value leaves it as it is.
            if let pot = r["in_pot"] as? Bool { m.inPot = pot }
        }
        _ = sync("care_events", CareEvent.self, id: { $0.syncID }, make: { CareEvent(kind: .note) }) { m, r in
            m.syncID = r["id"] as? String; m.date = date(r["date"]) ?? m.date; m.kindRaw = r["kind"] as? String ?? "note"; m.note = s(r, "note")
            m.pestID = r["pest_id"] as? String; m.heightFt = n(r["height_ft"]); m.createdAt = date(r["created"]) ?? m.createdAt
            m.bed = (r["bed_id"] as? String).flatMap { beds[$0] }; m.planting = (r["planting_id"] as? String).flatMap { plantings[$0] }
            m.plant = (r["plant_id"] as? String).flatMap { plants[$0] }
        }
        _ = sync("water_lines", WaterLine.self, id: { $0.syncID }, make: { WaterLine(name: "", kind: .drip, valveEntity: "", points: [], ratePerHour: 0) }) { m, r in
            m.syncID = r["id"] as? String; m.name = s(r, "name"); m.valveEntity = s(r, "valve_entity"); m.kindRaw = r["kind"] as? String ?? "drip"
            let pts = (r["points"] as? [[Any]] ?? []).compactMap { p -> CLLocationCoordinate2D? in
                guard p.count == 2, let lat = n(p[0]), let lon = n(p[1]) else { return nil }
                return CLLocationCoordinate2D(latitude: lat, longitude: lon)
            }
            // Re-writing identical points would only churn the saved text; keep what's here when nothing moved.
            if pts.map({ [$0.latitude, $0.longitude] }) != m.points.map({ [$0.latitude, $0.longitude] }) { m.points = pts }
            m.ratePerHour = n(r["rate_in_per_hr"]) ?? m.ratePerHour; m.createdAt = date(r["created"]) ?? m.createdAt
            m.lastRunAt = date(r["last_run"]); m.lastRunMinutes = n(r["last_run_minutes"])
        }
        // Completions
        let comps = data["completions"] as? [String: Any] ?? [:]
        let existing = (try? ctx.fetch(FetchDescriptor<ActionCompletion>())) ?? []
        for c in existing where comps[c.key] == nil { ctx.delete(c) }
        let have = Set(existing.map(\.key))
        for (k, v) in comps where !have.contains(k) {
            let c = ActionCompletion(key: k); c.completedAt = date(v) ?? .now; ctx.insert(c)
        }
        // Profile & settings
        if let pj = data["profile"] as? [String: Any] { GardenProfile.current = profileFromHA(pj, base: GardenProfile.current) }
        if let st = data["settings"] as? [String: Any] {
            let ud = UserDefaults.standard
            if let notes = st["almanac_notes"] as? String { ud.set(notes, forKey: "almanacNotes") }
            if let po = st["price_overrides"] as? [String: Any] { Finance.priceOverrides = po.compactMapValues { n($0) } }
            if let wr = n(st["water_rate_per_kgal"]) { ud.set(wr, forKey: "waterRatePerKgal") }
        }
        try? ctx.save()
    }

    // MARK: Diff

    /// Canonical JSON per record, for change detection.
    static func fingerprint(_ data: [String: Any]) -> [String: String] {
        var out: [String: String] = [:]
        for c in collections {
            for (id, rec) in data[c] as? [String: Any] ?? [:] {
                out["\(c)/\(id)"] = canonical(rec)
            }
        }
        for k in ["profile", "settings", "completions"] { out["section/\(k)"] = canonical(data[k] ?? [:]) }
        return out
    }

    static func canonical(_ v: Any) -> String {
        guard JSONSerialization.isValidJSONObject(["v": v]),
              let d = try? JSONSerialization.data(withJSONObject: ["v": v], options: [.sortedKeys]) else { return "\(v)" }
        return String(decoding: d, as: UTF8.self)
    }
}
