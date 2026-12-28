import Foundation
import SwiftData

enum ActionPhase: Int, CaseIterable, Identifiable {
    case today, foundation, plant, upkeep, ahead
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .today: "Do today"
        case .foundation: "Set up the foundation"
        case .plant: "Plant in this window"
        case .upkeep: "This week's upkeep"
        case .ahead: "Plan ahead"
        }
    }

    var why: String {
        switch self {
        case .today: "Time-critical. Skipping these costs plants or yield today."
        case .foundation: "Do these in order. Each one makes the advice after it more accurate: sun map, then beds, soil, soil improvements and seeds."
        case .plant: "Ordered by how soon the window closes and whether you already have seed."
        case .upkeep: "Recurring care that keeps plants producing at full output."
        case .ahead: "Prepare now so the next window doesn't slip by."
        }
    }

    var symbol: String {
        switch self {
        case .today: "exclamationmark.circle.fill"
        case .foundation: "hammer.fill"
        case .plant: "leaf.fill"
        case .upkeep: "arrow.triangle.2.circlepath"
        case .ahead: "calendar"
        }
    }
}

enum ActionEffect {
    case none
    case logWater(bed: PersistentIdentifier, inches: Double)
    /// Ticking it off writes a care entry: a feeding, or a treatment for a pest.
    case logCare(kind: CareKind, bed: PersistentIdentifier?, planting: PersistentIdentifier?, plant: PersistentIdentifier?, pestID: String?)
}

struct ActionItem: Identifiable {
    /// Completion key. It embeds the period so recurring tasks come back.
    let id: String
    let phase: ActionPhase
    let title: String
    let detail: String
    var section: AppSection? = nil
    var due: String? = nil
    var effect: ActionEffect = .none
}

struct ActionInputs {
    let beds: [GardenBed]
    let seeds: [SeedPacket]
    let soils: [SoilProfile]
    let obstructions: [Obstruction]
    let zones: [SunZone]
    let compost: [CompostBatch]
    let plantings: [Planting]
    let gauge: [RainGaugeReading]
    var expenses: [Expense] = []
    /// What you've logged about beds, crops and plants, and the trees and shrubs on record.
    var care: [CareEvent] = []
    var yardPlants: [YardPlant] = []
    /// Seedlings started under cover.
    var trays: [SeedTray] = []
}

@MainActor
enum ActionPlanner {
    /// Date stamps used inside action ids. They use the garden's time zone and ISO week numbers,
    /// the same as the Home Assistant planner, so a task ticked off in one place is ticked off in the other.
    nonisolated static func stamp(_ format: String, _ d: Date = .now) -> String {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = SolarCalculator.tz
        let f = DateFormatter()
        f.calendar = cal; f.timeZone = cal.timeZone; f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f.string(from: d)
    }
    private static var day: String { stamp("yyyy-MM-dd") }
    private static var week: String { stamp("YYYY-'W'ww") }
    private static var month: String { stamp("yyyy-MM") }

    static let heavyFeeders: Set<String> = ["corn", "broccoli", "cabbage", "cauliflower", "tomato", "pepper", "eggplant", "collards", "kale", "squash", "cucumber"]
    static let successionCrops: Set<String> = ["radish", "lettuce", "mustard", "cilantro", "snapbean", "greenonion", "turnip"]

    static func plan(_ i: ActionInputs, weather: WeatherService, now: Date = .now) -> [ActionItem] {
        let all = today(i, weather, now) + foundation(i, now) + planting(i, weather, now) + upkeep(i, now) + CareAdvisor.actions(i, now: now) + ahead(i, now)
        // Each action needs its own id: the list, the check marks and the bridge all look actions up by it.
        var seen = Set<String>()
        return all.filter { seen.insert($0.id).inserted }
    }

    // MARK: 1. Today

    private static func today(_ i: ActionInputs, _ w: WeatherService, _ now: Date) -> [ActionItem] {
        var out: [ActionItem] = []
        let active = i.plantings.filter(\.isActive)
        if let cold = w.forecast.prefix(3).min(by: { $0.lowF < $1.lowF }), cold.lowF <= 36, !active.isEmpty {
            let tender = active.filter { $0.crop?.frostTender == true }.compactMap { $0.crop?.name }
            // A day's low comes just before sunrise, so the covers go on the evening before.
            let evening = Calendar.current.date(byAdding: .day, value: -1, to: cold.date) ?? cold.date
            let when = Calendar.current.isDate(evening, inSameDayAs: now) ? "tonight" : "\(evening.formatted(.dateTime.weekday(.wide))) night"
            out.append(.init(id: "frost-\(stamp("yyyy-MM-dd", cold.date))", phase: .today,
                             title: "Protect plants \(when) (low of \(Int(cold.lowF))°F by \(cold.date.formatted(.dateTime.weekday(.wide))) morning)",
                             detail: "Water beds during the day, because moist soil releases heat overnight. Cover \(tender.isEmpty ? "tender plants" : Set(tender).sorted().joined(separator: ", ")) with frost cloth reaching the ground by sunset, and uncover them by mid-morning.",
                             section: .dashboard, due: "Before sunset"))
        }
        for bed in i.beds where !bed.isTower {
            let s = WaterBalance.status(for: bed, weather: w.days, gaugeReadings: i.gauge, today: now)
            if s.action == .waterNow {
                out.append(.init(id: "water-\(bed.name)-\(day)", phase: .today,
                                 title: "Water \(bed.name): about \(s.applyIn.inches) (\(s.gallonsText))",
                                 detail: "The soil is \(Int((1 - s.percentFull) * 100))% depleted for \(s.cropNames.joined(separator: ", ")). Water at the base before 10 a.m. Checking this off logs the watering.",
                                 section: .water, due: "Before 10 a.m.",
                                 effect: .logWater(bed: bed.persistentModelID, inches: (s.applyIn * 100).rounded() / 100)))
            }
        }
        for p in active {
            guard let h = p.expectedHarvest, h <= now, let c = p.crop else { continue }
            out.append(.init(id: "harvest-\(p.stableKey(noBed: "the garden"))-\(week)", phase: .today,
                             title: "Harvest \(c.name) in \(p.bed?.name ?? "the garden")",
                             detail: "Day \(p.daysSincePlanting) of \(c.daysToMaturity.lowerBound)–\(c.daysToMaturity.upperBound). Regular picking keeps plants producing. Log the pounds under Yard → Beds.",
                             section: .beds))
        }
        if let r = w.forecast.prefix(2).first(where: { $0.rainIn >= 1 }) {
            out.append(.init(id: "rain-\(stamp("yyyy-MM-dd", r.date))", phase: .today,
                             title: "Heavy rain \(r.date.formatted(.dateTime.weekday(.wide))) (\(r.rainIn.inches)): hold fertilizer",
                             detail: "Nitrogen washes through Florida sand in heavy rain. Fertilize after the storm instead, and clear drainage paths around beds.",
                             section: .water))
        }
        return out
    }

    // MARK: 2. Foundation (one-time, dependency order)

    private static func foundation(_ i: ActionInputs, _ now: Date) -> [ActionItem] {
        var out: [ActionItem] = []
        let progress = SetupProgress.steps(i)
        let remaining = progress.filter { !$0.done }
        if !remaining.isEmpty {
            out.append(.init(id: "setup-\(remaining.count)", phase: .foundation,
                             title: "Finish guided setup (\(progress.count - remaining.count) of \(progress.count) done)",
                             detail: "Next up: \(remaining.prefix(3).map(\.title).joined(separator: ", ")). Your answers feed the water, sun, and planting calculations.",
                             section: .setup))
        }
        if i.obstructions.isEmpty {
            out.append(.init(id: "map-shade", phase: .foundation,
                             title: "Trace the house, fences and trees on the Sun Map",
                             detail: "Include every fence, neighboring house and large tree that could shade the garden, and give each a height. Every sun-hour number in Garden OS depends on this.",
                             section: .map))
        }
        if !i.zones.isEmpty && !i.beds.contains(where: { $0.sunZone != nil }) {
            out.append(.init(id: "link-zones", phase: .foundation,
                             title: "Link your beds to the sun zones you measured",
                             detail: "The hours you measured are more accurate than the app's own shade estimate. In the 3D Yard, drag each side-yard bed onto the blue patch it sits in. The bed takes on that zone's hours and planting suggestions use the real light.",
                             section: .yard3D))
        }
        if i.zones.contains(where: { !$0.beds.isEmpty }) && !i.obstructions.isEmpty {
            out.append(.init(id: "calibrate-model", phase: .foundation,
                             title: "Check the shade estimate against your measurements",
                             detail: "Yard → Sun Zones shows estimated and measured hours side by side. On the Sun Map, adjust the heights of the fence, houses and trees until the two agree to within about half an hour. Then the map is trustworthy for parts of the yard you haven't measured.",
                             section: .zones))
        }
        if i.zones.contains(where: { $0.panelShadeRisk && $0.maxPlantHeightFt == nil }) {
            out.append(.init(id: "panel-height", phase: .foundation,
                             title: "Measure the solar panels' lower edge and enter it as the height limit",
                             detail: "Plants between the house and the panels can shade them. Once you enter the limit under Yard → Sun Zones, tall crops (tomato, okra, corn, trellised cucumbers) are kept out of those beds.",
                             section: .zones))
        }
        if !i.soils.contains(where: \.labTested) {
            out.append(.init(id: "soil-test", phase: .foundation,
                             title: "Get a soil test for each growing area",
                             detail: "The University of Florida runs low-cost soil tests through county extension offices. For Orlando, pick up a kit at Orange County Extension (6021 S Conway Rd). Test your own ground and any soil you brought in separately. The results decide what to add to each bed.",
                             section: .soil))
        }
        if i.beds.isEmpty {
            let shady = i.zones.filter { z in [10, 11, 12, 1, 2].allSatisfy { (z.hours(month: $0) ?? 9) < 4 } }
            let winterShort = !shady.isEmpty
            let shadyNames = ListFormatter.localizedString(byJoining: shady.map(\.name))
            out.append(.init(id: "add-beds", phase: .foundation,
                             title: "Lay out beds in the sunniest spots",
                             detail: winterShort
                                 ? "Your measurements show \(shadyNames) getting under 4 hours of sun from October to February, less than most winter vegetables need. Put the main cool-season beds wherever the Sun Map shows 6 hours or more in winter, and keep the shadier spots for spring and summer crops."
                                 : "Turn on Sun Hours on the Sun Map. Cool-season crops need 6 hours or more from October to March, and fruiting crops 8.",
                             section: .map))
        }
        let noSoil = i.beds.filter { $0.soil == nil }
        if !noSoil.isEmpty {
            out.append(.init(id: "beds-soil-\(noSoil.count)", phase: .foundation,
                             title: "Choose the soil for \(ListFormatter.localizedString(byJoining: noSoil.map(\.name)))",
                             detail: "How much water a bed holds and which crops suit it both come from its soil. Pick it under Yard → Beds.",
                             section: .beds))
        }
        for bed in i.beds {
            guard let s = bed.soil else { continue }
            var fixes: [String] = []
            if s.pH < 5.8 { fixes.append("raise pH from \(s.pH.oneDecimal) with dolomitic lime") }
            if s.pH > 7.2 { fixes.append("lower pH from \(s.pH.oneDecimal) with elemental sulfur") }
            if s.organicMatterPct < 3 { fixes.append("work in 3–4\" of compost (organic matter is only \(s.organicMatterPct.oneDecimal)%)") }
            if !fixes.isEmpty {
                out.append(.init(id: "amend-\(bed.name)-\(s.pH)-\(s.organicMatterPct)", phase: .foundation,
                                 title: "Amend \(bed.name): \(fixes.joined(separator: "; "))",
                                 detail: "Do this 2–4 weeks before planting so lime and compost can settle in.",
                                 section: .soil))
            }
        }
        if i.seeds.isEmpty {
            out.append(.init(id: "seed-inventory", phase: .foundation,
                             title: "Inventory your stored seed in the Seed Vault",
                             detail: "Enter quantity and packed-for year. Recommendations then plan around what you own and use aging seed first.",
                             section: .seeds))
        }
        let horizon = Calendar.current.component(.month, from: Calendar.current.date(byAdding: .day, value: 45, to: now)!)
        let thisMonth = Calendar.current.component(.month, from: now)
        for s in i.seeds where s.germTestPercent == nil && (s.viability == .test || s.viability == .poor) {
            guard let c = s.crop, c.isPlantable(month: thisMonth) || c.isPlantable(month: horizon) else { continue }
            out.append(.init(id: "germ-\(s.cropID)-\(s.variety)-\(s.packedForYear)", phase: .foundation,
                             title: "Germination-test \(s.displayName)\(s.variety.isEmpty ? "" : " '\(s.variety)'") (\(s.ageYears) yr old)",
                             detail: "Its planting window is open or close. Put 10 seeds in a damp paper towel and count sprouts. Log the percentage so sowing rates adjust.",
                             section: .seeds))
        }
        let profile = GardenProfile.current
        if i.gauge.isEmpty && profile.hasRainGauge {
            out.append(.init(id: "rain-gauge-first-\(week)", phase: .foundation,
                             title: "Log your rain gauge after the next storm",
                             detail: "You said you have a gauge. Its readings override the weather service's estimate for your yard.",
                             section: .water))
        } else if i.gauge.isEmpty {
            out.append(.init(id: "rain-gauge", phase: .foundation,
                             title: "Install a rain gauge and log readings after storms",
                             detail: "Florida storms are hyper-local. Your own readings override the weather service and sharpen the watering advice.",
                             section: .water))
        }
        if profile.irrigation == .hand || profile.irrigation == .sprinkler || !profile.mulched {
            let parts = [profile.irrigation == .hand || profile.irrigation == .sprinkler ? "drip or soaker lines" : nil, profile.mulched ? nil : "2–3\" of mulch"].compactMap { $0 }
            out.append(.init(id: "drip-mulch-\(profile.irrigation.rawValue)-\(profile.mulched)", phase: .foundation,
                             title: "Set up \(parts.joined(separator: " and "))",
                             detail: "\(profile.irrigation.label) gets about \(Int(profile.irrigation.efficiency * 100))% of the water to the roots, and drip gets about 90%. Mulch cuts evaporation. Update your answers under Today → Setup when it's done.",
                             section: .setup))
        }
        out.append(.init(id: "rodent-proof", phase: .foundation,
                         title: "Rodent-proof the beds and compost",
                         detail: "Use ¼\" hardware cloth under raised beds (against pocket gophers and armadillos), a closed compost bin with a mesh floor, and trimmed palm fronds and limbs (roof rats).",
                         section: .pests))
        if i.expenses.isEmpty {
            out.append(.init(id: "log-expenses", phase: .foundation,
                             title: "Log what you've spent on the garden so far",
                             detail: "Include beds, soil, irrigation, seeds, transplants and tools. With harvest weights logged, the Money tab shows what the garden has paid back and which crops earn their space.",
                             section: .finance))
        }
        if i.compost.isEmpty {
            out.append(.init(id: "compost-start", phase: .foundation,
                             title: "Start a compost system",
                             detail: "Florida sand burns through organic matter, so you'll need compost every season. A 3×3×3 ft hot pile is ready in about 8 weeks in Florida heat.",
                             section: .compost))
        }
        return out
    }

    // MARK: 3. Planting

    private static func planting(_ i: ActionInputs, _ w: WeatherService, _ now: Date) -> [ActionItem] {
        let frame = Home.frame
        let casters = i.obstructions.map { ShadeCaster($0, frame: frame) }
        let recs = RecommendationEngine.recommendations(date: now, beds: i.beds, seeds: i.seeds, frame: frame, casters: casters, weather: w)
        var out: [ActionItem] = []
        // Almanac start-indoors windows open now or within 2 weeks come first: they are the shortest.
        // Open windows first, then by start date.
        let year = Calendar.current.component(.year, from: now)
        let indoor = AlmanacData.springWindows.compactMap { id, wins -> (Crop, AlmanacData.SpringWindows, AlmanacData.Window, Bool, Date)? in
            guard let win = wins.startIndoors, let crop = CropDatabase.crop(id) else { return nil }
            let open = win.contains(now)
            let start = win.nextStart(after: now)
            guard open || start.timeIntervalSince(now) < 14 * 86400 else { return nil }
            return (crop, wins, win, open, start)
        }
        .sorted { ($0.3 ? 0 : 1, $0.4, $0.0.name) < ($1.3 ? 0 : 1, $1.4, $1.0.name) }
        var covered = Set<String>()
        // Seedlings already started inside: when to toughen them up and plant them out.
        for t in i.trays where t.isGrowing {
            let stamp = "\(t.cropID)-\(Int(t.dateSown.timeIntervalSince1970 / 86_400))"
            let range = "\(t.setOutFrom.formatted(.dateTime.month().day()))–\(t.setOutBy.formatted(.dateTime.month().day()))"
            if t.isCutting {
                if t.readyToPlantOut {
                    out.append(.init(id: "trayout-\(stamp)", phase: t.overdueToPlantOut ? .today : .plant,
                                     title: t.isPotted ? "Plant your potted \(t.displayName)" : "Plant out your rooted \(t.displayName) \(t.startKind.plural)",
                                     detail: "\(t.stageAdvice) Open them in Beds & Plantings and press Plant Them Out.", section: .beds, due: range))
                } else if !t.hasRoots, t.daysOld >= 10 {
                    out.append(.init(id: "trayroots-\(stamp)-\(t.daysOld / 7)", phase: .upkeep,
                                     title: "Check your \(t.displayName) \(t.startKind.plural) for roots",
                                     detail: "\(t.stageAdvice) \(CuttingNotes.note(for: t.cropID, kind: t.startKind))", section: .beds, due: nil))
                }
            } else if t.daysOld >= 28 {
                out.append(.init(id: "trayout-\(stamp)", phase: t.daysOld > 42 ? .today : .plant,
                                 title: "Plant out your \(t.displayName) seedlings",
                                 detail: "Sown \(t.daysOld) days ago \(t.place.short). \(t.stageAdvice) Open them in Beds & Plantings and press Plant Them Out.",
                                 section: .beds, due: range))
            } else if t.daysOld >= 21 {
                out.append(.init(id: "trayharden-\(stamp)", phase: .plant,
                                 title: "Start toughening up your \(t.displayName) seedlings",
                                 detail: t.stageAdvice, section: .beds, due: range))
            }
        }
        // Seedling habitats: is the grow light set up for what's growing under it?
        for h in i.obstructions where h.kind == .habitat {
            let advice = GrowLightAdvisor.advice(for: h.trays)
            let key = h.habitatKey ?? h.name
            if advice.hours > 0 {
                if (h.lightEntity ?? "").isEmpty {
                    out.append(.init(id: "growlight-switch-\(key)", phase: .today, title: "Choose the grow light's switch for \(h.name)",
                                     detail: "Seedlings are growing there, but Garden OS doesn't know which switch runs the light. In the 3D Yard, select \(h.name) and pick the smart plug.",
                                     section: .yard3D))
                } else if h.lightScheduleOn == nil {
                    out.append(.init(id: "growlight-set-\(key)", phase: .today, title: "Set the grow-light schedule for \(h.name)",
                                     detail: "\(advice.headline). \(advice.why) In the 3D Yard, select \(h.name) and press Set This Schedule.",
                                     section: .yard3D))
                } else if let have = h.lightScheduleHours, have < advice.hours - 1 || have > 16 {
                    out.append(.init(id: "growlight-change-\(key)-\(Int(advice.hours))", phase: .today, title: "Change the grow light at \(h.name) to \(Int(advice.hours)) hours a day",
                                     detail: "It is set to \(have.formatted()) hours. \(advice.why) In the 3D Yard, select \(h.name) and press Change the Schedule.",
                                     section: .yard3D))
                }
            } else if h.lightScheduleOn != nil {
                out.append(.init(id: "growlight-off-\(key)", phase: .upkeep, title: "Remove the grow-light schedule at \(h.name)",
                                 detail: "Nothing is growing there now, so the light is running for nothing. In the 3D Yard, select \(h.name) and press Remove the Schedule.",
                                 section: .yard3D))
            }
        }
        let started = Set(i.trays.filter(\.isGrowing).map(\.cropID))
        for (crop, wins, win, open, _) in indoor where !started.contains(crop.id) {
            let have = i.seeds.contains { $0.cropID == crop.id && $0.quantity > 0 }
            covered.insert(crop.id)
            out.append(.init(id: "indoor-\(crop.id)-\(year)", phase: .plant,
                             title: "\(open ? "Start" : "Get ready to start") \(crop.name) seeds indoors (\(win.text))",
                             detail: "Old Farmer's Almanac window for Orlando, timed for a \(wins.transplant?.text ?? "spring") transplant. \(have ? "You have seed in the vault." : "No seed in the vault, so order it now.")",
                             section: .planner, due: win.text))
        }
        let ready = recs.filter(\.canPlantOutNow)
        for r in ready.filter({ !$0.seeds.isEmpty }).prefix(8) {
            let s = r.seeds[0]
            let moon = r.moonDates.first.map { MoonCalculator.format($0) }
            let bed = r.bestBeds.first
            var detail = "\(r.crop.method.rawValue). "
            if let b = bed { detail += b.reasons.prefix(3).joined(separator: " · ") + ". " }
            detail += s.sowingAdvice
            if !r.cautions.isEmpty { detail += " ⚠︎ " + r.cautions.joined(separator: " ") }
            out.append(.init(id: "plant-\(r.crop.id)-\(month)", phase: .plant,
                             title: "Plant \(r.crop.name)\(bed.map { " in \($0.bedName)" } ?? "")\(moon.map { " on \($0) (moon)" } ?? "")",
                             detail: detail, section: .planner, due: moon))
        }
        let toBuy = ready.filter { $0.seeds.isEmpty && !covered.contains($0.crop.id) }.prefix(8).map(\.crop)
        if !toBuy.isEmpty {
            out.append(.init(id: "buy-\(month)-\(toBuy.map(\.id).joined(separator: ","))", phase: .plant,
                             title: "Get seed or transplants: \(toBuy.map(\.name).joined(separator: ", "))",
                             detail: "These are in their planting window now but not in your vault, listed best-fit first. Add them to the Seed Vault when you buy them, and they'll get bed and moon-date picks.",
                             section: .seeds))
        }
        return out
    }

    // MARK: 4. Upkeep

    private static func upkeep(_ i: ActionInputs, _ now: Date) -> [ActionItem] {
        var out: [ActionItem] = []
        let active = i.plantings.filter(\.isActive)
        let monthNum = Calendar.current.component(.month, from: now)
        let growing = Set(active.map(\.cropID))
        if !active.isEmpty {
            let pests = PestDatabase.active(month: monthNum).filter { $0.kind != .beneficial && $0.crops.contains { growing.contains($0.id) } }
            let pestDay = MoonCalculator.favorableRanges(.weedAndPest, from: now, days: 10).first.map(MoonCalculator.format)
            out.append(.init(id: "scout-\(week)", phase: .upkeep,
                             title: "Scout leaf undersides for \(pests.prefix(4).map(\.name).joined(separator: ", ").ifEmpty("pests"))",
                             detail: "Catching pests early means hand-picking instead of spraying.\(pestDay.map { " Almanac weed and pest-control days: \($0)." } ?? "")",
                             section: .pests, due: pestDay))
        }
        // Feeding reminders come from CareAdvisor, which knows when each crop was last fed.
        // One reminder per crop, counted from the most recent sowing.
        let latestSowing = Dictionary(grouping: active.filter { successionCrops.contains($0.cropID) }, by: \.cropID)
            .compactMap { $0.value.max { $0.datePlanted < $1.datePlanted } }
            .sorted { $0.cropID < $1.cropID }
        for p in latestSowing where p.daysSincePlanting >= 21 {
            guard let c = p.crop, c.isPlantable(month: monthNum) else { continue }
            out.append(.init(id: "succ-\(c.id)-\(week)", phase: .upkeep,
                             title: "Succession-sow another round of \(c.name)",
                             detail: "The last sowing was \(p.daysSincePlanting) days ago. Small sowings every 2–3 weeks give a steady harvest.",
                             section: .beds))
        }
        for b in i.compost where (b.method == .hotPile || b.method == .tumbler) && b.status == .active {
            let days = b.lastTurned.map { Calendar.current.dateComponents([.day], from: $0, to: now).day ?? 0 } ?? 99
            if days >= 5 {
                out.append(.init(id: "turn-\(b.name)-\(week)", phase: .upkeep,
                                 title: "Turn \(b.name) and check its temperature",
                                 detail: "\(days == 99 ? "No turn logged yet." : "Last turned \(days) days ago.") Aim for 131–160°F, with moisture like a wrung-out sponge.",
                                 section: .compost))
            }
        }
        if active.contains(where: { $0.yieldLbs == 0 && $0.expectedHarvest.map { $0 < now } == true }) {
            out.append(.init(id: "log-yield-\(week)", phase: .upkeep,
                             title: "Log harvest weights",
                             detail: "Yield per bed shows which spots and varieties produce the most, so next season you can put the best ones in the best light.",
                             section: .beds))
        }
        return out
    }

    // MARK: 5. Ahead

    private static func ahead(_ i: ActionInputs, _ now: Date) -> [ActionItem] {
        var out: [ActionItem] = []
        let cal = Calendar.current
        let m = cal.component(.month, from: now)
        let next = m % 12 + 1
        let opening = CropDatabase.sorted.filter { $0.isPlantable(month: next) && !$0.isPlantable(month: m) }
        if !opening.isEmpty {
            out.append(.init(id: "ahead-\(month)", phase: .ahead,
                             title: "\(cal.monthSymbols[next - 1]) windows open: \(opening.map(\.name).joined(separator: ", "))",
                             detail: "Order seed or reserve transplants now and decide which beds they'll go in. Warm-season crops need your sunniest spring locations.",
                             section: .planner))
        }
        if let last = AlmanacData.forecast.map(\.end).max(), last < cal.date(byAdding: .day, value: 21, to: now)! {
            out.append(.init(id: "almanac-update-\(cal.component(.year, from: last) + 1)", phase: .ahead,
                             title: "Get the next Almanac forecast (the built-in one ends \(last.formatted(.dateTime.month().day().year())))",
                             detail: "Copy the print edition's Florida months into Plant → Almanac → My Almanac Notes so they're on hand, and ask Claude to add them to the app's built-in forecast so the planting advice uses them.",
                             section: .almanac))
        }
        if (4...6).contains(m) {
            out.append(.init(id: "solarize-\(cal.component(.year, from: now))", phase: .ahead,
                             title: "Plan summer soil solarization or a cover crop",
                             detail: "Six weeks of clear plastic over moist, bare beds in June–August kills root-knot nematodes, weeds and soil disease, which is the most useful prep for the fall season. Sunn hemp is a nitrogen-fixing alternative.",
                             section: .pests))
        }
        if (5...7).contains(m) {
            out.append(.init(id: "fall-plan-\(cal.component(.year, from: now))", phase: .ahead,
                             title: "Plan the fall garden (Florida's main season)",
                             detail: "Transplants for broccoli, cabbage and collards go out Aug–Oct. Start seed indoors 6 weeks ahead and line up compost for bed prep.",
                             section: .planner))
        }
        if i.zones.contains(where: { $0.hours(month: 6) == nil }) && (5...8).contains(m) {
            out.append(.init(id: "measure-se-end-\(cal.component(.year, from: now))", phase: .ahead,
                             title: "Record summer sun at the side yard's SE end",
                             detail: "It has only December data, because the panels there moved. Log the sun hours on a clear day to fill in the zone.",
                             section: .zones))
        }
        return out
    }
}

extension Planting {
    /// Crop, planting day and bed. Stable across launches and across a sync, and the same key Home Assistant builds.
    func stableKey(noBed: String) -> String { "\(cropID)-\(ActionPlanner.stamp("yyyy-MM-dd", datePlanted))-\(bed?.name ?? noBed)" }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
