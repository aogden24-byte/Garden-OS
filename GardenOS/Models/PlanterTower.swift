import SwiftUI
import SwiftData

// A planter tower is a bed that stands upright: tiers stacked on each other, each with a few pockets to plant in.
// It is stored as a `GardenBed` (so harvests, the care log, search and Home Assistant all treat it like any bed)
// with `towerTiers` and `towerPockets` set, and each planting remembers which pocket it is in (`Planting.slot`).

extension GardenBed {
    var isTower: Bool { (towerTiers ?? 0) > 0 }
    var tiers: Int { max(1, towerTiers ?? 1) }
    var pockets: Int { max(1, towerPockets ?? 1) }
    var slotCount: Int { isTower ? tiers * pockets : 0 }

    /// The planting growing in a pocket, if any. Pockets count from 0 at the top tier, left to right.
    func planting(inSlot s: Int) -> Planting? { activePlantings.first { $0.slot == s } }
    var freeSlots: [Int] { (0..<slotCount).filter { planting(inSlot: $0) == nil } }
    var filledSlots: Int { slotCount - freeSlots.count }

    /// "Tier 2, pocket 3". Tier 1 is the top.
    func slotName(_ s: Int) -> String { "Tier \(s / pockets + 1), pocket \(s % pockets + 1)" }

    /// Gives every growing plant a pocket of its own, for plantings recorded somewhere that didn't ask which pocket.
    func seatUnplaced() {
        guard isTower else { return }
        var seen = Set<Int>()
        for p in activePlantings.sorted(by: { $0.datePlanted < $1.datePlanted }) {
            if let s = p.slot, s >= 0, s < slotCount, !seen.contains(s) { seen.insert(s); continue }
            if let free = (0..<slotCount).first(where: { !seen.contains($0) }) { p.slot = free; seen.insert(free) } else { p.slot = nil }
        }
    }

    var sizeLine: String {
        isTower ? "\(tiers) tiers × \(pockets) pockets · \(filledSlots) of \(slotCount) planted"
                : "\(Int(widthFt)) × \(Int(lengthFt)) ft · \(activePlantings.count) growing"
    }
}

/// How often and how much to water a tower, averaged over everything growing in it.
struct TowerWaterPlan {
    struct Day: Identifiable {
        let date: Date
        let times: Int          // 0 = skip (rain), 1, 2; -1 = every other day, not today
        let gallonsEach: Double
        let note: String
        var id: Date { date }
    }
    let planted: Int
    let headline: String
    let detail: String
    let days: [Day]
    let notes: [String]
    /// The plain rule for an ordinary day this week, e.g. "Once a day, in the morning".
    let usual: String

    static func plan(for bed: GardenBed, weather: [DailyWeather], today: Date = .now) -> TowerWaterPlan {
        let cal = Calendar.current
        let grows = bed.activePlantings.compactMap { p in p.crop.map { (p, $0) } }
        guard !grows.isEmpty else {
            return .init(planted: 0, headline: "Nothing planted yet", detail: "Fill a pocket and the watering schedule appears here.", days: [], notes: [], usual: "")
        }
        // Each plant's thirst right now, compared with a lawn (1.0). The tower gets the average.
        let thirst = grows.map { ($0.1, $0.1.kc(daysSincePlanting: $0.0.daysSincePlanting)) }
        let avg = thirst.reduce(0) { $0 + $1.1 } / Double(thirst.count)
        let start = cal.startOfDay(for: today)
        var week = weather.filter { $0.date >= start }.sorted { $0.date < $1.date }.prefix(7).map { $0 }
        if week.isEmpty {
            // No forecast: plan on a typical day for the month.
            let warm = (4...10).contains(cal.component(.month, from: today))
            week = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
                .map { DailyWeather(date: $0, rainIn: 0, et0In: warm ? 0.2 : 0.11, highF: warm ? 90 : 74, lowF: warm ? 72 : 55, rainChance: nil, code: nil) }
        }
        // A pocket's plant covers about a square foot. One inch of water over a square foot is 0.62 gallons.
        // A quarter more is added because some always runs out of the bottom.
        func gallons(_ d: DailyWeather) -> Double { avg * d.et0In * Double(grows.count) * 0.623 * 1.25 }
        func times(_ d: DailyWeather) -> Int {
            let need = avg * d.et0In
            if d.rainIn >= 0.3 && (d.rainChance ?? 100) >= 60 { return 0 }
            if need >= 0.15 || d.highF >= 90 { return 2 }
            if need >= 0.06 { return 1 }
            return -1
        }
        var alternate = true
        let days: [Day] = week.map { d in
            var t = times(d)
            var note = ""
            let g = gallons(d)
            switch t {
            case 0: note = "Rain likely (\(d.rainIn.inches)). Check the top tier before watering."
            case 2: note = "Morning and mid-afternoon"
            case 1: note = "Morning"
            default:
                // Cool, mild days: every other day is enough.
                if alternate { t = 1; note = "Morning (every other day is enough this week)" } else { note = "Rest day. Water only if the top tier feels dry" }
                alternate.toggle()
            }
            let each = t > 0 ? max(0.1, (t == 1 && times(d) == -1 ? g * 2 : g) / Double(t)) : 0
            return Day(date: d.date, times: max(t, 0), gallonsEach: each, note: note)
        }
        let typical = Dictionary(grouping: week.map(times), by: { $0 }).max { $0.value.count < $1.value.count }?.key ?? 1
        let usual = switch typical {
        case 2: "Twice a day, morning and mid-afternoon"
        case 1: "Once a day, in the morning"
        case 0: "Mostly rain this week. Water only when the top tier is dry"
        default: "Every other day, in the morning"
        }
        let wet = days.filter { $0.times > 0 }
        let avgGal = wet.isEmpty ? 0 : wet.reduce(0) { $0 + $1.gallonsEach } / Double(wet.count)
        let cups = avgGal * 16 / Double(grows.count)
        let detail = wet.isEmpty ? "Rain should cover it. Push a finger into a top pocket: water if it is dry an inch down."
            : "About \(avgGal.formatted(.number.precision(.fractionLength(1)))) gallons each time, poured slowly into the top (roughly \(cups.formatted(.number.precision(.fractionLength(cups < 2 ? 1 : 0)))) cups for each of the \(grows.count) planted pockets). Stop when water drips steadily from the bottom tier."
        var notes = ["This is an average for the \(grows.count) plant\(grows.count == 1 ? "" : "s") in the tower, worked out from how thirsty each one is at its age and this week's sun, wind and rain."]
        if let most = thirst.max(by: { $0.1 < $1.1 }), let least = thirst.min(by: { $0.1 < $1.1 }), most.1 - least.1 >= 0.2, most.0.id != least.0.id {
            notes.append("\(most.0.name) drinks the most and \(least.0.name) the least. Water runs downward, so the bottom tiers stay wetter: keep thirsty plants low and ones that like it drier near the top.")
        }
        notes.append("Pockets hold little soil and dry out much faster than a bed. On a hot or windy day, check the top tier in the afternoon even if you watered that morning.")
        return .init(planted: grows.count, headline: usual, detail: detail, days: days, notes: notes, usual: usual)
    }
}

/// The watering schedule as a card: the usual rule, how much, and the next seven days.
struct TowerWaterCard: View {
    let bed: GardenBed
    let weather: [DailyWeather]
    var titled = true

    var body: some View {
        let plan = TowerWaterPlan.plan(for: bed, weather: weather)
        VStack(alignment: .leading, spacing: 8) {
            if titled { Text(bed.name).font(.headline) }
            Label(plan.headline, systemImage: "drop.fill").font(.callout.weight(.semibold)).foregroundStyle(plan.planted == 0 ? Color.secondary : Color.blue)
            Text(plan.detail).font(.callout).fixedSize(horizontal: false, vertical: true)
            if !plan.days.isEmpty {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                    ForEach(plan.days) { d in
                        GridRow {
                            Text(d.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).monospacedDigit()
                            Text(d.times == 0 ? "No watering" : d.times == 1 ? "Once" : "Twice").fontWeight(.medium)
                            Text(d.times == 0 ? "" : "\(d.gallonsEach.formatted(.number.precision(.fractionLength(1)))) gal each").monospacedDigit().foregroundStyle(.secondary)
                            Text(d.note).foregroundStyle(.secondary)
                        }
                    }
                }
                .font(.caption)
            }
            ForEach(plan.notes, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The tower drawn as its tiers and pockets. Click an empty pocket to plant it, a full one for what you can do with it.
struct TowerSlotsGrid: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Bindable var bed: GardenBed
    let plant: (Int) -> Void
    let log: (Planting) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(0..<bed.tiers, id: \.self) { tier in
                HStack(spacing: 6) {
                    Text(tier == 0 ? "Tier 1 (top)" : tier == bed.tiers - 1 ? "Tier \(tier + 1) (bottom)" : "Tier \(tier + 1)")
                        .font(.caption).foregroundStyle(.secondary).frame(width: 92, alignment: .leading)
                    ForEach(0..<bed.pockets, id: \.self) { pocket in
                        slot(tier * bed.pockets + pocket)
                    }
                }
            }
            Text("\(bed.filledSlots) of \(bed.slotCount) pockets planted. Click an empty pocket to plant it, or a planted one to harvest, move or finish it.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { bed.seatUnplaced(); try? context.save() }
    }

    @ViewBuilder private func slot(_ s: Int) -> some View {
        if let p = bed.planting(inSlot: s) {
            Menu {
                Section("\(p.crop?.name ?? p.cropID)\(p.variety.isEmpty ? "" : " (\(p.variety))") · day \(p.daysSincePlanting)") {
                    Button("Log an Update…") { log(p) }
                    Menu("Move To") {
                        ForEach(bed.freeSlots, id: \.self) { f in Button(bed.slotName(f)) { p.slot = f; try? context.save() } }
                        if bed.freeSlots.isEmpty { Text("No empty pockets") }
                    }
                    Button("Transplant to Another Bed…") { app.startTransplant(p.persistentModelID) }
                    Button("Mark Finished") { p.isActive = false; p.harvestEnded = .now; try? context.save() }
                }
            } label: {
                VStack(spacing: 2) {
                    Text(p.crop?.name ?? p.cropID).font(.caption.weight(.semibold)).lineLimit(1)
                    HStack(spacing: 3) {
                        if let c = p.crop { TraitTags(traits: .of(c), compact: true) } else { Text("day \(p.daysSincePlanting)").font(.caption2) }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 40)
            }
            .menuStyle(.button).buttonStyle(.bordered).tint(.green).frame(maxWidth: .infinity)
            .help("\(bed.slotName(s)): \(p.crop?.name ?? p.cropID), planted \(p.datePlanted.formatted(date: .abbreviated, time: .omitted))")
            .accessibilityLabel("\(bed.slotName(s)): \(p.crop?.name ?? p.cropID)")
        } else {
            Button { plant(s) } label: {
                Label("Empty", systemImage: "plus").font(.caption).labelStyle(.titleAndIcon).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.bordered).frame(maxWidth: .infinity)
            .help("Plant something in \(bed.slotName(s).lowercased())")
            .accessibilityLabel("\(bed.slotName(s)): empty. Plant here")
        }
    }
}

#if DEBUG
extension GardenBed {
    /// A sample tower with a few pockets planted, for screen pictures on the throwaway copy.
    @MainActor static func sampleTower(in context: ModelContext, at c: (lat: Double, lon: Double)) -> GardenBed {
        let t = GardenBed(name: "Planter tower", latitude: c.lat, longitude: c.lon, widthFt: 2, lengthFt: 2)
        t.towerTiers = 7; t.towerPockets = 3
        context.insert(t)
        for (n, id) in ["lettuce", "basil", "strawberry", "tomato", "parsley"].enumerated() {
            let p = Planting(cropID: id, datePlanted: .now.addingTimeInterval(-Double(20 + n * 6) * 86400), quantity: 1, bed: t)
            context.insert(p); p.slot = [0, 1, 4, 18, 9][n]
        }
        try? context.save()
        return t
    }
}
#endif

/// How the tower will do in the light where it stands.
struct TowerSunReport {
    enum Level { case full, good, part, shade }
    let hoursNow: Double
    let measured: Bool
    let low: (month: String, hours: Double)
    let high: (month: String, hours: Double)
    let level: Level
    let verdict: String
    let struggling: [String]     // planted here, and getting less than the least they need
    let belowBest: [String]      // planted here, getting by but short of their best
    let suited: [String]         // good choices for this light that can be planted this month
    let tips: [String]

    static func report(for bed: GardenBed, casters: [ShadeCaster], today: Date = .now) -> TowerSunReport {
        let cal = Calendar.current, m = cal.component(.month, from: today)
        func hours(_ month: Int) -> Double {
            bed.sunZone?.hours(month: month) ?? SunExposure.monthlyModelHours(bed, month: month, frame: Home.frame, casters: casters)
        }
        let now = hours(m)
        let year = (1...12).map { ($0, hours($0)) }
        let lo = year.min { $0.1 < $1.1 }!, hi = year.max { $0.1 < $1.1 }!
        let level: Level = now >= 8 ? .full : now >= 6 ? .good : now >= 4 ? .part : .shade
        let verdict = switch level {
        case .full: "Full sun. Tomatoes, peppers and other fruiting crops will do well here."
        case .good: "Good sun. Nearly everything will grow well here; the hungriest fruiting crops will bear a little less than in all-day sun."
        case .part: "Part sun. Leafy greens, herbs and root crops will do well. Tomatoes, peppers and squash will grow but bear thinly."
        case .shade: "Mostly shade. Very little will crop well on this much light; even lettuce and parsley want about 4 hours. Move the tower somewhere brighter if you can."
        }
        let grows = bed.activePlantings.compactMap(\.crop)
        var seen = Set<String>()
        let unique = grows.filter { seen.insert($0.id).inserted }
        let struggling = unique.filter { now < $0.minSunHours }.map { "\($0.name) (needs \($0.minSunHours.formatted()) h)" }
        let belowBest = unique.filter { now >= $0.minSunHours && now < $0.idealSunHours - 0.5 }.map { "\($0.name) (best at \($0.idealSunHours.formatted()) h)" }
        // Small plants suit a pocket; big vines and corn don't.
        let suited = CropDatabase.sorted.filter { $0.isPlantable(month: m) && $0.minSunHours <= now && $0.spacingIn <= 18 }
            .sorted { abs($0.idealSunHours - now) < abs($1.idealSunHours - now) }.prefix(8).map(\.name)
        var tips = ["A round tower always has a side facing away from the sun, and pockets there get roughly half the hours. If it can turn, give it a quarter turn each week. If it can't, put sun lovers on the south side and lettuce, parsley or mint on the north side."]
        if hi.1 - lo.1 >= 2 {
            tips.append("This spot gets \(lo.1.formatted(.number.precision(.fractionLength(1)))) h a day in \(cal.monthSymbols[lo.0 - 1]) and \(hi.1.formatted(.number.precision(.fractionLength(1)))) h in \(cal.monthSymbols[hi.0 - 1]). A tower is light enough to move with the seasons if one end of that range doesn't suit what you grow.")
        }
        if level == .full {
            tips.append("In full summer sun the small pockets heat up and dry out fast. From May to September, afternoon shade helps more than extra sun.")
        } else {
            tips.append("With the sun low in winter, a tower shades its own lower tiers less than in summer, when the upper tiers hang over the lower ones around midday. Leafy plants cope best in the bottom tiers.")
        }
        return .init(hoursNow: now, measured: bed.sunZone?.hours(month: m) != nil,
                     low: (cal.monthSymbols[lo.0 - 1], lo.1), high: (cal.monthSymbols[hi.0 - 1], hi.1),
                     level: level, verdict: verdict, struggling: struggling, belowBest: belowBest, suited: Array(suited), tips: tips)
    }
}

struct TowerSunCard: View {
    let bed: GardenBed
    let casters: [ShadeCaster]

    var body: some View {
        let r = TowerSunReport.report(for: bed, casters: casters)
        let tint: Color = switch r.level { case .full, .good: .orange; case .part: .yellow; case .shade: .secondary }
        VStack(alignment: .leading, spacing: 8) {
            Label("\(r.hoursNow.formatted(.number.precision(.fractionLength(1)))) hours of direct sun a day this month (\(r.measured ? "measured" : "estimated from the buildings, fences and trees on your map"))",
                  systemImage: "sun.max.fill").font(.callout.weight(.semibold)).foregroundStyle(tint)
            Text(r.verdict).font(.callout).fixedSize(horizontal: false, vertical: true)
            if !r.struggling.isEmpty {
                Label("Too little light here for: \(r.struggling.formatted(.list(type: .and)))", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if !r.belowBest.isEmpty {
                Text("Getting by, but short of their best: \(r.belowBest.formatted(.list(type: .and))).").font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if r.struggling.isEmpty && r.belowBest.isEmpty && !bed.activePlantings.isEmpty {
                Label("Everything planted in the tower gets the light it needs.", systemImage: "checkmark.circle.fill").font(.callout).foregroundStyle(.green)
            }
            if !r.suited.isEmpty {
                Text("Good choices for this light that can go in this month: \(r.suited.formatted(.list(type: .and))).").font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(r.tips, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
