import Foundation

/// What to expect from a tree, shrub or potted plant on record: when it should next fruit, and when it will next need water.
enum PlantOutlook {
    // MARK: Fruit

    struct Fruit {
        /// Months it is picked in Central Florida.
        let months: [Int]
        /// Years from planting a nursery plant to the first real crop.
        let firstYears: ClosedRange<Int>
        var note: String = ""
    }

    static let fruit: [String: Fruit] = [
        "tangelo": Fruit(months: [11, 12, 1, 2], firstYears: 2...3),
        "orange": Fruit(months: [11, 12, 1, 2, 3], firstYears: 2...3, note: "Navels ripen from November; Valencias hang until spring."),
        "grapefruit": Fruit(months: [11, 12, 1, 2, 3, 4], firstYears: 3...4),
        "lemon": Fruit(months: [8, 9, 10, 11, 12], firstYears: 2...3),
        "meyerlemon": Fruit(months: [11, 12, 1, 2], firstYears: 1...2),
        "ponderosalemon": Fruit(months: [8, 9, 10, 11, 12], firstYears: 2...3),
        "calamondin": Fruit(months: [11, 12, 1, 2, 3], firstYears: 1...2, note: "It often carries some fruit most of the year."),
        "lime": Fruit(months: [6, 7, 8, 9, 10], firstYears: 2...3),
        "kumquat": Fruit(months: [11, 12, 1, 2, 3], firstYears: 2...3),
        "mandarin": Fruit(months: [10, 11, 12, 1], firstYears: 2...3),
        "mango": Fruit(months: [6, 7, 8], firstYears: 3...5),
        "avocado": Fruit(months: [7, 8, 9, 10, 11], firstYears: 3...4),
        "banana": Fruit(months: [7, 8, 9, 10, 11], firstYears: 1...2, note: "Each stalk fruits once, 10 to 15 months after it comes up, then dies and is replaced by its pups. A frost sets it back a season."),
        "papaya": Fruit(months: [6, 7, 8, 9, 10, 11, 12], firstYears: 1...1, note: "Fast: fruit comes 9 to 12 months from a young plant."),
        "fig": Fruit(months: [6, 7, 8], firstYears: 1...2),
        "mulberry": Fruit(months: [3, 4, 5], firstYears: 1...2),
        "loquat": Fruit(months: [2, 3, 4], firstYears: 2...3),
        "peach": Fruit(months: [4, 5], firstYears: 2...3),
        "persimmon": Fruit(months: [9, 10, 11], firstYears: 2...3),
        "pomegranate": Fruit(months: [8, 9, 10], firstYears: 2...3),
        "starfruit": Fruit(months: [8, 9, 10, 12, 1, 2], firstYears: 2...3, note: "It usually gives two crops: late summer and midwinter."),
        "lychee": Fruit(months: [5, 6], firstYears: 3...5),
        "guava": Fruit(months: [8, 9, 10], firstYears: 2...3),
        "olive": Fruit(months: [9, 10], firstYears: 3...5, note: "Crops are light and unreliable in Central Florida: olives want more cold nights than Orlando gets. Many trees here never fruit."),
        "dragonfruit": Fruit(months: [6, 7, 8, 9, 10], firstYears: 1...2),
        "barbadoscherry": Fruit(months: [4, 5, 6, 7, 8, 9, 10], firstYears: 1...2),
        "jaboticaba": Fruit(months: [3, 4, 9, 10], firstYears: 6...8, note: "Famously slow to start."),
        "sugarapple": Fruit(months: [7, 8, 9], firstYears: 2...3),
        "sugarcane": Fruit(months: [10, 11, 12], firstYears: 1...1, note: "Cut the canes in late fall, before a frost."),
        "coffee": Fruit(months: [11, 12, 1], firstYears: 3...4),
        "blueberry": Fruit(months: [4, 5], firstYears: 1...2),
        "blackberry": Fruit(months: [5, 6], firstYears: 1...2,
                            note: "Canes fruit in their second year, then die. A potted plant from the store usually comes with year-old canes, so a small first picking the first spring is likely, and a full crop the spring after."),
        "muscadine": Fruit(months: [8, 9], firstYears: 2...3),
        "passionfruit": Fruit(months: [6, 7, 8, 9, 10, 11], firstYears: 1...1),
        "pineapple": Fruit(months: [5, 6, 7, 8], firstYears: 2...2, note: "One fruit per plant, 18 to 24 months after planting."),
    ]

    struct FruitForecast {
        let headline: String
        let detail: String
        let inSeason: Bool
    }

    /// When this plant should next have fruit to pick, or nil when it isn't grown for fruit.
    static func fruitForecast(for plant: YardPlant, now: Date = .now) -> FruitForecast? {
        guard plant.isActive, let f = fruit[plant.catalogID], !f.months.isEmpty else { return nil }
        let cal = Calendar.current
        let names = cal.monthSymbols
        // The first month of each run of picking months ("Nov" for Nov–Feb).
        let starts = f.months.filter { m in !f.months.contains(m == 1 ? 12 : m - 1) }
        func season(from m: Int) -> String {
            var last = m
            while f.months.contains(last == 12 ? 1 : last + 1), (last == 12 ? 1 : last + 1) != m { last = last == 12 ? 1 : last + 1 }
            return last == m ? names[m - 1] : "\(names[m - 1]) to \(names[last - 1])"
        }
        // A plant with a known planting date may be too young for a real crop.
        let earliest = plant.plantedAt.flatMap { cal.date(byAdding: .year, value: f.firstYears.lowerBound - 1, to: $0) } ?? .distantPast
        let age = f.firstYears.lowerBound == f.firstYears.upperBound ? "about \(f.firstYears.lowerBound) year\(f.firstYears.lowerBound == 1 ? "" : "s")"
            : "\(f.firstYears.lowerBound) to \(f.firstYears.upperBound) years"
        let young = plant.plantedAt.map { "First real crop usually comes \(age) after planting; this one went in \($0.formatted(.dateTime.month(.wide).year()))." }
        let month = cal.component(.month, from: now)
        if f.months.contains(month), now >= earliest {
            let start = starts.last { $0 <= month } ?? starts.last ?? month
            return FruitForecast(headline: "In season now", detail: ["Picking season here is \(season(from: start)).", f.note, young ?? ""].filter { !$0.isEmpty }.joined(separator: " "), inSeason: true)
        }
        // The next season start on or after today, and old enough.
        var best: Date?
        for offset in 0..<120 {
            guard let d = cal.date(byAdding: .month, value: offset, to: cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now) else { continue }
            if starts.contains(cal.component(.month, from: d)), d >= cal.startOfDay(for: now), d >= earliest { best = d; break }
        }
        guard let next = best else { return nil }
        let months = max(0, cal.dateComponents([.month], from: now, to: next).month ?? 0)
        let weeks = max(1, Int(next.timeIntervalSince(now) / (7 * 86_400)))
        let away = months >= 24 ? "about \(months / 12) years away" : months >= 3 ? "about \(months) months away" : "about \(weeks) week\(weeks == 1 ? "" : "s") away"
        let m = cal.component(.month, from: next)
        return FruitForecast(headline: "\(season(from: m)) \(cal.component(.year, from: next)), \(away)",
                             detail: [f.note, young ?? "", "Fruit also depends on enough sun, feeding and a mild winter."].filter { !$0.isEmpty }.joined(separator: " "), inSeason: false)
    }

    // MARK: Water

    struct Watering {
        /// The day it should next be watered. Today when it is already due.
        let date: Date
        let dueNow: Bool
        let headline: String
        let detail: String
    }

    /// Typical daily water loss in Orlando by month (inches), for days the forecast doesn't reach.
    private static let typicalLoss: [Double] = [0.07, 0.09, 0.12, 0.16, 0.18, 0.18, 0.18, 0.16, 0.14, 0.11, 0.08, 0.07]
    private static let leafless: Set<Int> = [12, 1, 2]

    /// When this plant will next need watering, from the rain that has fallen, the forecast, and how fast the air is drying things.
    /// A pot is treated as a small store of water that empties fast; a plant in the ground has a bigger one.
    static func watering(for plant: YardPlant, weather: [DailyWeather], gauge: [RainGaugeReading], now: Date = .now) -> Watering {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let planted = plant.plantedAt.map { cal.startOfDay(for: $0) }
        let isNew = planted.map { now.timeIntervalSince($0) < 90 * 86_400 } ?? false
        let tough = plant.catalog.map { $0.group == .succulent || $0.group == .native } ?? false
        // How much water it can draw on between drinks (inches), and how hard it pulls compared with a lawn.
        let holds: Double = plant.inPot ? (tough ? 0.8 : 0.4) : isNew ? 0.5 : tough ? 3.0 : 1.5
        var pull: Double = plant.inPot ? 1.0 : isNew ? 0.8 : 0.6
        if tough { pull *= 0.5 }
        let dormant = LandscapePlants.deciduous.contains(plant.catalogID) && leafless.contains(cal.component(.month, from: now))
        if dormant { pull *= 0.5 }
        // Rain reaches a pot less well: the leaves shed it past the rim.
        let catches = plant.inPot ? 0.7 : 1.0
        let watered = plant.lastWateredAt.map { cal.startOfDay(for: $0) }

        var dry = holds * 0.5   // unknown at the start of the record: assume half used
        var weekRain = 0.0
        let past = weather.filter { $0.date <= today }.sorted { $0.date < $1.date }
        for w in past {
            let rain = gauge.first { cal.isDate($0.date, inSameDayAs: w.date) }?.inches ?? w.rainIn
            if w.date >= (cal.date(byAdding: .day, value: -6, to: today) ?? today) { weekRain += rain }
            dry = min(holds * 1.5, max(0, dry + w.et0In * pull - rain * catches))
            if let d = watered, cal.isDate(d, inSameDayAs: w.date) { dry = 0 }
            if let d = planted, cal.isDate(d, inSameDayAs: w.date), watered == nil { dry = 0 }   // watered in at planting
        }
        let lossNow = (past.last?.et0In ?? typicalLoss[cal.component(.month, from: now) - 1]) * pull
        let rainText = weekRain < 0.05 ? "No rain to speak of in the past week" : "\(weekRain.inches) of rain in the past week"
        let why = "\(rainText), and the air is drying it by about \(String(format: "%.2f", lossNow))\" a day\(dormant ? " (less than usual: it is leafless for winter)" : "")."
        let kind = plant.inPot ? "A pot holds little water, so it empties in days."
            : isNew ? "Newly planted: its roots have not spread yet, so it needs water often for the first three months."
            : tough ? "This kind stores water and usually lives on rain alone." : "Established in the ground, it can go a good while between drinks."
        let how = plant.inPot ? "Water until it runs out of the bottom." : "Give it a slow, deep soak at the base."
        if dry >= holds {
            return Watering(date: today, dueNow: true, headline: "Water it today", detail: "\(why) \(kind) \(how)")
        }
        // Carry forward: the forecast first, then typical weather for the month.
        let forecast = Dictionary(weather.filter { $0.date > today }.map { (cal.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { a, _ in a })
        var comingRain = 0.0
        for offset in 1...60 {
            guard let day = cal.date(byAdding: .day, value: offset, to: today) else { continue }
            if let w = forecast[day] {
                let rain = (w.rainChance ?? 100) >= 50 && w.rainIn >= 0.1 ? w.rainIn * 0.9 : 0
                comingRain += rain
                dry = max(0, dry + w.et0In * pull - rain * catches)
            } else {
                dry += typicalLoss[cal.component(.month, from: day) - 1] * pull
            }
            if dry >= holds {
                let days = offset == 1 ? "tomorrow" : "in \(offset) days"
                let rainNote = comingRain >= 0.1 ? " That allows for the \(comingRain.inches) of rain in the forecast." : ""
                let far = forecast[day] == nil ? " Past the forecast this is an estimate from typical weather, so look again after any rain." : ""
                return Watering(date: day, dueNow: false,
                                headline: "\(day.formatted(.dateTime.weekday(.wide).month().day())), \(days)",
                                detail: "\(why)\(rainNote) \(kind) \(how)\(far)")
            }
        }
        let later = cal.date(byAdding: .day, value: 60, to: today) ?? today
        return Watering(date: later, dueNow: false, headline: "Not for at least two months", detail: "\(why) \(kind) Water only in a long dry spell.")
    }
}
