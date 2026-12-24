import Foundation

/// Sorts the seed in the vault into what to start inside now, what to sow outside now, and what comes next.
/// Timing is Central Florida's: the UF/IFAS planting months for each crop, plus the Almanac's start-indoors windows.
@MainActor
enum SeedStartAdvisor {
    enum Place: String { case inside, outside }

    struct Item: Identifiable {
        var id: String { crop.id }
        let crop: Crop
        /// Oldest first, so aging seed gets used first.
        let lots: [SeedPacket]
        let place: Place
        let why: String
        /// For things that are not due yet: the day to start.
        var startOn: Date?
    }

    struct Plan {
        var inside: [Item] = []
        var outside: [Item] = []
        /// Due within the next 8 weeks.
        var soon: [Item] = []
        var later: [Item] = []
        /// Seed whose crop Garden OS has no timing for.
        var unknown: [SeedPacket] = []
    }

    /// Seedlings go out at 4 to 6 weeks old.
    private static let weeksInTray = [4, 6]

    private static func month(_ d: Date) -> Int { Calendar.current.component(.month, from: d) }
    private static func plus(_ d: Date, weeks: Int) -> Date { Calendar.current.date(byAdding: .day, value: weeks * 7, to: d) ?? d }

    /// "early February", "mid March", "late January".
    static func roughly(_ d: Date) -> String {
        let day = Calendar.current.component(.day, from: d)
        return "\(day <= 10 ? "early" : day <= 20 ? "mid" : "late") \(Calendar.current.monthSymbols[month(d) - 1])"
    }

    /// The last month of the planting run that `m` is in.
    private static func runEnd(_ crop: Crop, from m: Int) -> Int {
        var e = m
        for _ in 0..<11 { let n = e % 12 + 1; if crop.plantMonths.contains(n) { e = n } else { break } }
        return e
    }

    /// What to do with this crop's seed on a given day, if anything.
    static func place(for crop: Crop, on date: Date) -> Place? {
        let now = crop.isPlantable(month: month(date))
        switch crop.method {
        case .direct, .vegetative:
            return now ? .outside : nil
        case .either:
            if now { return .outside }
            return startsInsideNow(crop, date) ? .inside : nil
        case .transplant:
            return startsInsideNow(crop, date) ? .inside : nil
        }
    }

    private static func startsInsideNow(_ crop: Crop, _ date: Date) -> Bool {
        if AlmanacData.springWindows[crop.id]?.startIndoors?.contains(date) == true { return true }
        return weeksInTray.contains { crop.isPlantable(month: month(plus(date, weeks: $0))) }
    }

    private static func why(_ crop: Crop, _ place: Place, _ date: Date, lots: [SeedPacket]) -> String {
        var s: String
        let cold = [12, 1, 2]
        switch place {
        case .inside:
            let out = weeksInTray.map { plus(date, weeks: $0) }.first { crop.isPlantable(month: month($0)) } ?? plus(date, weeks: 6)
            s = "Sow in cell trays or small pots now. Set the seedlings out around \(roughly(out)), at 4 to 6 weeks old."
            if let w = AlmanacData.springWindows[crop.id]?.startIndoors, w.contains(date) { s += " The Almanac's start-indoors window is \(w.text)." }
            if crop.frostTender, cold.contains(month(out)) { s += " Hold them in if frost is forecast." }
        case .outside:
            let end = Calendar.current.monthSymbols[runEnd(crop, from: month(date)) - 1]
            switch crop.method {
            case .vegetative: s = "Plant the slips, sets or cloves straight in the bed. Good through \(end)."
            case .either: s = "Sow straight in the bed, or in cell trays for a head start. Good through \(end)."
            default: s = "Sow straight in the bed; it doesn't like being moved. Good through \(end)."
            }
            if crop.frostTender, cold.contains(month(date)) { s += " Cover it if frost is forecast." }
        }
        if let old = lots.first, old.viability != .good { s += " " + old.sowingAdvice }
        return s
    }

    struct IndoorAdvice {
        let fit: PlantFit
        let headline: String
        let detail: String
        let tips: [PlantTip]
    }

    /// Whether today is a good day to start this crop in trays, and how to go about it.
    static func indoorAdvice(for crop: Crop, place: StartPlace, date: Date = .now) -> IndoorAdvice {
        let today = Calendar.current.startOfDay(for: date)
        let out = weeksInTray.map { plus(today, weeks: $0) }.first { crop.isPlantable(month: month($0)) }
        let name = crop.name
        var fit = PlantFit.good, headline: String, detail: String
        switch (crop.method, out) {
        case (.vegetative, _):
            fit = .poor
            headline = "\(name) isn't grown from seed in trays"
            detail = "It goes in the bed as slips, sets or cloves. Its planting months here are \(crop.plantMonthsText)."
        case (.direct, .some(let d)):
            fit = .fair
            headline = "\(name) does better sown straight in the bed"
            detail = "It doesn't like its roots disturbed. If you start it inside anyway, use deep pots or paper pots you can plant whole, and set them out young, at 2 to 3 weeks (by \(roughly(d)))."
        case (_, .some(let d)):
            headline = "Good time to start \(name) inside"
            detail = "Sown today, the seedlings are ready to plant out around \(roughly(d)), which is inside \(name.lowercased())'s planting months here (\(crop.plantMonthsText))."
            if crop.frostTender, [12, 1, 2].contains(month(d)) { detail += " Hold them in if frost is forecast that week." }
        case (_, nil):
            fit = crop.method == .direct ? .poor : .fair
            let next = (1...365).lazy.compactMap { n -> Date? in
                guard let d = Calendar.current.date(byAdding: .day, value: n, to: today) else { return nil }
                return weeksInTray.contains { crop.isPlantable(month: month(plus(d, weeks: $0))) } ? d : nil
            }.first
            headline = "It's the wrong time to start \(name)"
            detail = "Seedlings sown today would be ready in 4 to 6 weeks, outside its planting months here (\(crop.plantMonthsText))."
            if let next { detail += " Better to start it around \(roughly(next))." }
        }
        let depth = crop.rootDepthIn >= 18 ? "Use cells at least 2 inches deep, or 3 to 4 inch pots." : "Standard cell trays are fine."
        let tips = [
            PlantTip(topic: "Sowing", symbol: "square.grid.3x3.fill", text: "Fill with seed-starting mix, not garden soil. Sow 2 seeds per cell about twice as deep as the seed is wide; press fine seed like lettuce, celery and most herbs onto the surface and barely cover it. \(depth)"),
            PlantTip(topic: place.label, symbol: "lightbulb.fill", text: place.tip),
            PlantTip(topic: "Water", symbol: "drop.fill", text: "Keep the mix damp like a wrung-out sponge. Water from below by standing the tray in a dish for a few minutes; wet leaves and soggy mix rot seedlings at the soil line."),
            PlantTip(topic: "Before planting out", symbol: "sun.max.fill", text: "Spend the last week toughening them up outside: shade first, then morning sun, a little longer each day."),
            PlantTip(topic: name, symbol: "leaf.fill", text: crop.tip),
        ]
        return IndoorAdvice(fit: fit, headline: headline, detail: detail, tips: tips)
    }

    static func plan(seeds: [SeedPacket], date: Date = .now) -> Plan {
        var plan = Plan()
        let have = seeds.filter { $0.quantity > 0 }
        plan.unknown = have.filter { $0.crop == nil }
        let byCrop = Dictionary(grouping: have.filter { $0.crop != nil }, by: \.cropID)
        let today = Calendar.current.startOfDay(for: date)
        for (id, lots) in byCrop {
            guard let crop = CropDatabase.crop(id) else { continue }
            let lots = lots.sorted { $0.packedForYear < $1.packedForYear }
            if let p = place(for: crop, on: today) {
                let item = Item(crop: crop, lots: lots, place: p, why: why(crop, p, today, lots: lots))
                if p == .inside { plan.inside.append(item) } else { plan.outside.append(item) }
                continue
            }
            // Not due today: find the first day it is.
            for n in 1...365 {
                guard let d = Calendar.current.date(byAdding: .day, value: n, to: today), let p = place(for: crop, on: d) else { continue }
                var note = p == .inside ? "Start inside around \(roughly(d))." : "Sow outside from \(roughly(d))."
                if crop.method == .transplant, crop.isPlantable(month: month(today)) {
                    note += " Too late to raise it from seed for this round, but garden-center seedlings can still go in this month."
                }
                let item = Item(crop: crop, lots: lots, place: p, why: note, startOn: d)
                if n <= 56 { plan.soon.append(item) } else { plan.later.append(item) }
                break
            }
        }
        // Aging seed first, then by name.
        func order(_ a: Item, _ b: Item) -> Bool {
            let ag = a.lots.first?.estimatedGermination ?? 1, bg = b.lots.first?.estimatedGermination ?? 1
            let aOld = ag < 0.75, bOld = bg < 0.75
            return aOld != bOld ? aOld : a.crop.name < b.crop.name
        }
        plan.inside.sort(by: order)
        plan.outside.sort(by: order)
        plan.soon.sort { ($0.startOn ?? .distantFuture, $0.crop.name) < ($1.startOn ?? .distantFuture, $1.crop.name) }
        plan.later.sort { ($0.startOn ?? .distantFuture, $0.crop.name) < ($1.startOn ?? .distantFuture, $1.crop.name) }
        return plan
    }
}
