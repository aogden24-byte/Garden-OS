import Foundation

/// Money math for the garden. Every price and yield here is an editable estimate, not a quote.
enum Finance {
    // MARK: Reference data

    /// Approximate 2026 US grocery retail, $/lb, for conventional produce at a Central Florida supermarket.
    /// Herbs are priced per lb of fresh leaf (clamshell prices scaled up). Plants grown for flowers or pollinators count as $0.
    static let defaultPricePerLb: [String: Double] = [
        "tomato": 3.0, "pepper": 3.5, "eggplant": 2.5, "okra": 4.0, "cucumber": 1.8, "squash": 2.2, "pumpkin": 1.2,
        "watermelon": 0.7, "cantaloupe": 1.3, "corn": 2.0, "snapbean": 3.5, "limabean": 5.0, "southernpea": 5.0,
        "sweetpotato": 1.6, "malabar": 6.0, "roselle": 10.0, "sunflower": 4.0, "basil": 20.0, "strawberry": 4.5, "blackberry": 8.0,
        "broccoli": 2.8, "cabbage": 1.1, "cauliflower": 2.8, "collards": 2.8, "kale": 4.0, "mustard": 3.0,
        "lettuce": 3.5, "spinach": 6.0, "chard": 4.0, "peas": 6.0, "beet": 2.0, "carrot": 1.4, "radish": 3.0,
        "turnip": 1.8, "onion": 1.4, "greenonion": 4.0, "garlic": 7.0, "potato": 1.1, "cilantro": 10.0,
        "dill": 15.0, "parsley": 10.0,
        "celery": 2.0, "chives": 20.0, "mint": 20.0, "pennyroyal": 0, "lemonmint": 0, "anise": 12.0, "yarrow": 0,
        "rosemary": 20.0, "thyme": 25.0, "sage": 25.0, "lavender": 0, "lemongrass": 6.0, "borage": 0, "calendula": 0,
        "echinacea": 0, "brusselssprouts": 3.5, "leek": 3.0, "butterflyweed": 0, "cleome": 0, "englishdaisy": 0,
    ]

    /// Typical home-garden season yield per plant (lb) with good care in Central Florida.
    static let yieldPerPlantLbs: [String: Double] = [
        "tomato": 8, "pepper": 3, "eggplant": 5, "okra": 2, "cucumber": 5, "squash": 5, "pumpkin": 8,
        "watermelon": 15, "cantaloupe": 5, "corn": 0.75, "snapbean": 0.4, "limabean": 0.3, "southernpea": 0.3,
        "sweetpotato": 2, "malabar": 3, "roselle": 2, "sunflower": 0.5, "basil": 1, "strawberry": 1, "blackberry": 4,
        "broccoli": 1.5, "cabbage": 3, "cauliflower": 2, "collards": 3, "kale": 2, "mustard": 0.75,
        "lettuce": 0.6, "spinach": 0.3, "chard": 2, "peas": 0.25, "beet": 0.3, "carrot": 0.15, "radish": 0.08,
        "turnip": 0.4, "onion": 0.5, "greenonion": 0.1, "garlic": 0.12, "potato": 1.5, "cilantro": 0.3,
        "dill": 0.3, "parsley": 0.5,
        "celery": 1.5, "chives": 0.25, "mint": 0.75, "pennyroyal": 0, "lemonmint": 0, "anise": 0.1, "yarrow": 0,
        "rosemary": 0.5, "thyme": 0.2, "sage": 0.4, "lavender": 0, "lemongrass": 2, "borage": 0, "calendula": 0,
        "echinacea": 0, "brusselssprouts": 0.75, "leek": 0.35, "butterflyweed": 0, "cleome": 0, "englishdaisy": 0,
    ]

    /// Orlando-area residential water and sewer is roughly $4–8 per 1,000 gal combined. Editable in Finances.
    static let defaultWaterRatePerKgal = 6.0
    static let gallonsPerInchSqFt = 0.623

    // MARK: User overrides (per-viewer prefs, so UserDefaults is fine)

    private static let overridesKey = "cropPriceOverrides"

    static var priceOverrides: [String: Double] {
        get { (UserDefaults.standard.dictionary(forKey: overridesKey) as? [String: Double]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: overridesKey) }
    }

    static func price(_ cropID: String) -> Double {
        priceOverrides[cropID] ?? defaultPricePerLb[cropID] ?? 3
    }

    static var waterRatePerKgal: Double {
        let v = UserDefaults.standard.double(forKey: "waterRatePerKgal")
        return v > 0 ? v : defaultWaterRatePerKgal
    }

    // MARK: Values

    static func value(of p: Planting) -> Double { p.yieldLbs * price(p.cropID) }

    static func expectedLbs(_ p: Planting) -> Double { Double(p.quantity) * (yieldPerPlantLbs[p.cropID] ?? 1) }

    /// Value still to come from an active planting, at typical yield.
    static func projectedRemainingValue(_ p: Planting) -> Double {
        guard p.isActive else { return 0 }
        return max(0, expectedLbs(p) - p.yieldLbs) * price(p.cropID)
    }

    /// Crop value per square foot per season, and per square foot per month in the ground.
    /// This is the key number for getting maximum output from limited sunny space.
    static func valueDensity(_ c: Crop) -> (perSqFt: Double, perSqFtMonth: Double) {
        let spacingFt = Double(c.spacingIn) / 12
        let area = max(spacingFt * spacingFt, 0.11) // closely spaced crops: about 9 per sq ft max
        let perSqFt = (yieldPerPlantLbs[c.id] ?? 1) * price(c.id) / area
        let months = Double(c.daysToMaturity.upperBound) / 30
        return (perSqFt, perSqFt / max(months, 1))
    }

    static func waterCost(_ logs: [WaterLog]) -> Double {
        logs.reduce(0) { acc, l in
            acc + l.inches * (l.bed?.areaSqFt ?? 0) * gallonsPerInchSqFt / 1000 * waterRatePerKgal
        }
    }

    /// Dated harvest events. Older yield entered before dated logs existed lands on the expected harvest date.
    static func harvestEvents(_ plantings: [Planting]) -> [(date: Date, value: Double, cropID: String)] {
        plantings.flatMap { p -> [(Date, Double, String)] in
            let logged = p.harvests.reduce(0) { $0 + $1.lbs }
            var events = p.harvests.map { ($0.date, $0.lbs * price(p.cropID), p.cropID) }
            let legacy = p.yieldLbs - logged
            if legacy > 0.01 { events.append((p.harvestEnded ?? min(p.expectedHarvest ?? .now, .now), legacy * price(p.cropID), p.cropID)) }
            return events
        }
        .sorted { $0.0 < $1.0 }
    }

    /// Portion of an expense charged to a calendar year when spread evenly over its lifespan.
    static func amortized(_ e: Expense, year: Int) -> Double {
        let start = Calendar.current.component(.year, from: e.date)
        let life = max(e.lifespanYears, 1)
        return (start..<(start + life)).contains(year) ? e.amount / Double(life) : 0
    }

    struct Summary {
        let invested: Double
        let waterCost: Double
        let harvestValue: Double
        let projectedValue: Double
        let yearCost: Double
        let yearValue: Double
        var totalCost: Double { invested + waterCost }
        var net: Double { harvestValue - totalCost }
        var roi: Double? { totalCost > 0 ? net / totalCost : nil }
        var projectedROI: Double? { totalCost > 0 ? (harvestValue + projectedValue - totalCost) / totalCost : nil }
        var yearROI: Double? { yearCost > 0 ? (yearValue - yearCost) / yearCost : nil }
    }

    static func summary(expenses: [Expense], plantings: [Planting], waterLogs: [WaterLog], year: Int) -> Summary {
        let cal = Calendar.current
        let events = harvestEvents(plantings)
        let yearWater = waterCost(waterLogs.filter { cal.component(.year, from: $0.date) == year })
        return Summary(
            invested: expenses.reduce(0) { $0 + $1.amount },
            waterCost: waterCost(waterLogs),
            harvestValue: events.reduce(0) { $0 + $1.value },
            projectedValue: plantings.reduce(0) { $0 + projectedRemainingValue($1) },
            yearCost: expenses.reduce(0) { $0 + amortized($1, year: year) } + yearWater,
            yearValue: events.filter { cal.component(.year, from: $0.date) == year }.reduce(0) { $0 + $1.value })
    }

    /// Running totals for the cost vs. value chart.
    static func cumulative(expenses: [Expense], plantings: [Planting]) -> [(date: Date, series: String, total: Double)] {
        var out: [(Date, String, Double)] = []
        var c = 0.0
        for e in expenses.sorted(by: { $0.date < $1.date }) { c += e.amount; out.append((e.date, "Invested", c)) }
        var v = 0.0
        for h in harvestEvents(plantings) { v += h.value; out.append((h.date, "Harvest value", v)) }
        return out
    }
}

extension Double {
    var currency: String { formatted(.currency(code: "USD").precision(.fractionLength(self.magnitude >= 100 ? 0 : 2))) }
    var percent: String { formatted(.percent.precision(.fractionLength(0))) }
}
