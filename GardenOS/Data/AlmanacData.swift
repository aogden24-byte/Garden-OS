import Foundation

/// Almanac reference data for 4341 Benedictine Cir, Orlando FL 32812.
/// Retrieved 2026-12-22 from almanac.com (Old Farmer's Almanac, Pine Castle / ORLANDO INTL AP station)
/// and farmersalmanac.com (Farmers' Almanac 2026–27 winter outlook).
enum AlmanacData {
    static let retrieved = "Dec 22, 2026"
    static let station = "ORLANDO INTL AP (elev. 88 ft), NOAA 1991–2020 normals"

    // Frost dates (Old Farmer's Almanac, 30% probability threshold).
    static let lastSpringFrost = MonthDay(month: 2, day: 4)
    static let firstFallFrost = MonthDay(month: 1, day: 1)
    static let growingSeasonDays = 332

    struct MonthDay: Hashable {
        let month: Int
        let day: Int
        func date(inYear y: Int) -> Date {
            Calendar.current.date(from: DateComponents(year: y, month: month, day: day)) ?? .now
        }
        var text: String { "\(Calendar.current.shortMonthSymbols[month - 1]) \(day)" }
    }

    struct Window: Hashable {
        let start: MonthDay
        let end: MonthDay
        var text: String { start == end ? start.text : "\(start.text)–\(end.text)" }
        func contains(_ date: Date) -> Bool {
            let c = Calendar.current.dateComponents([.month, .day], from: date)
            let v = (c.month ?? 1) * 100 + (c.day ?? 1)
            let a = start.month * 100 + start.day, b = end.month * 100 + end.day
            return a <= b ? (v >= a && v <= b) : (v >= a || v <= b)
        }
        func nextStart(after date: Date) -> Date {
            let y = Calendar.current.component(.year, from: date)
            let d = start.date(inYear: y)
            return d >= Calendar.current.startOfDay(for: date) ? d : start.date(inYear: y + 1)
        }
    }

    struct SpringWindows: Hashable {
        var startIndoors: Window?
        var transplant: Window?
        var directSow: Window?
    }

    private static func w(_ m1: Int, _ d1: Int, _ m2: Int, _ d2: Int) -> Window {
        Window(start: MonthDay(month: m1, day: d1), end: MonthDay(month: m2, day: d2))
    }

    /// Old Farmer's Almanac frost-based spring windows for Pine Castle, FL.
    static let springWindows: [String: SpringWindows] = [
        "tomato": .init(startIndoors: w(1, 4, 1, 18), transplant: w(3, 15, 3, 22)),
        "pepper": .init(startIndoors: w(12, 21, 1, 4), transplant: w(3, 15, 3, 22)),
        "eggplant": .init(startIndoors: w(1, 4, 1, 18), transplant: w(3, 15, 3, 22)),
        "okra": .init(startIndoors: w(2, 1, 2, 15), transplant: w(3, 15, 3, 22), directSow: w(3, 15, 3, 29)),
        "cucumber": .init(startIndoors: w(2, 8, 2, 15), transplant: w(3, 8, 3, 22), directSow: w(3, 15, 3, 22)),
        "squash": .init(startIndoors: w(2, 8, 2, 15), transplant: w(3, 8, 3, 22), directSow: w(3, 15, 3, 22)),
        "pumpkin": .init(startIndoors: w(2, 8, 2, 22), transplant: w(3, 15, 3, 22), directSow: w(3, 15, 3, 22)),
        "watermelon": .init(startIndoors: w(2, 8, 2, 22), transplant: w(3, 15, 3, 22), directSow: w(3, 8, 3, 15)),
        "cantaloupe": .init(startIndoors: w(1, 18, 2, 1), transplant: w(3, 15, 3, 22), directSow: w(3, 15, 3, 22)),
        "corn": .init(directSow: w(3, 15, 3, 29)),
        "snapbean": .init(directSow: w(3, 8, 3, 29)),
        "sweetpotato": .init(transplant: w(3, 22, 3, 29)),
        "basil": .init(startIndoors: w(1, 18, 2, 1), transplant: w(3, 15, 3, 29), directSow: w(3, 15, 3, 29)),
        "broccoli": .init(startIndoors: w(1, 18, 2, 1), transplant: w(2, 15, 3, 1)),
        "cabbage": .init(startIndoors: w(1, 4, 1, 18), transplant: w(2, 8, 2, 15)),
        "cauliflower": .init(startIndoors: w(1, 18, 2, 1), transplant: w(2, 22, 3, 8)),
        "collards": .init(startIndoors: w(1, 4, 1, 18), transplant: w(2, 1, 2, 8)),
        "kale": .init(startIndoors: w(1, 4, 1, 18), transplant: w(2, 15, 3, 1), directSow: w(2, 1, 2, 8)),
        "mustard": .init(startIndoors: w(1, 18, 2, 1), transplant: w(2, 8, 2, 15), directSow: w(2, 8, 2, 15)),
        "lettuce": .init(startIndoors: w(1, 4, 1, 18), transplant: w(2, 1, 2, 8), directSow: w(2, 1, 2, 15)),
        "spinach": .init(startIndoors: w(1, 18, 2, 1), transplant: w(2, 8, 2, 15), directSow: w(2, 1, 2, 8)),
        "chard": .init(startIndoors: w(1, 18, 2, 1), transplant: w(2, 15, 3, 1), directSow: w(2, 8, 3, 1)),
        "peas": .init(directSow: w(2, 1, 2, 8)),
        "beet": .init(transplant: w(3, 1, 3, 1), directSow: w(2, 1, 2, 15)),
        "carrot": .init(directSow: w(2, 1, 2, 15)),
        "radish": .init(directSow: w(2, 1, 2, 8)),
        "turnip": .init(directSow: w(2, 1, 2, 8)),
        "onion": .init(startIndoors: w(12, 21, 1, 4), transplant: w(2, 1, 2, 15), directSow: w(2, 1, 2, 15)),
        "potato": .init(directSow: w(2, 1, 2, 15)),
        "cilantro": .init(directSow: w(3, 1, 3, 15)),
        "dill": .init(directSow: w(2, 22, 3, 15)),
        "parsley": .init(startIndoors: w(12, 21, 1, 4), transplant: w(3, 8, 3, 22), directSow: w(2, 1, 3, 8)),
    ]

    // MARK: - Long-range forecast

    struct ForecastPeriod: Identifiable, Hashable {
        let id = UUID()
        let source: String
        let start: Date
        let end: Date
        let summary: String
        let cold: Bool
        let wet: Bool
    }

    private static func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: day)) ?? .now
    }

    static let ofa = "Old Farmer's Almanac (FL region 5)"
    static let fa = "Farmers' Almanac (Southeast)"

    static let forecast: [ForecastPeriod] = [
        .init(source: fa, start: d(2026, 12, 20), end: d(2026, 12, 23), summary: "Cold; frosts possible down into Florida.", cold: true, wet: false),
        .init(source: ofa, start: d(2026, 12, 18), end: d(2026, 12, 24), summary: "Rainy north, sunny south; warm.", cold: false, wet: true),
        .init(source: fa, start: d(2026, 12, 24), end: d(2026, 12, 27), summary: "Cool and wet Christmas in most areas.", cold: false, wet: true),
        .init(source: ofa, start: d(2026, 12, 25), end: d(2026, 12, 31), summary: "Sunny, warm.", cold: false, wet: false),
        .init(source: fa, start: d(2026, 12, 28), end: d(2026, 12, 31), summary: "Fair but cool.", cold: false, wet: false),
        .init(source: ofa, start: d(2027, 1, 1), end: d(2027, 1, 8), summary: "Sunny, then rainy; very cold.", cold: true, wet: true),
        .init(source: ofa, start: d(2027, 1, 9), end: d(2027, 1, 16), summary: "Sunny; cold, then turning warm.", cold: true, wet: false),
        .init(source: ofa, start: d(2027, 1, 17), end: d(2027, 1, 19), summary: "Showers, cooler.", cold: false, wet: true),
        .init(source: ofa, start: d(2027, 1, 20), end: d(2027, 1, 25), summary: "Sunny, turning warm.", cold: false, wet: false),
        .init(source: ofa, start: d(2027, 1, 26), end: d(2027, 1, 31), summary: "Showers, warm.", cold: false, wet: true),
    ]

    /// The season the built-in outlook covers. Update together with `forecast`.
    static let outlookSeason = "Winter 2026–27"
    /// The last day the built-in forecast covers.
    static var forecastEnd: Date { forecast.map(\.end).max() ?? .distantPast }
    static var forecastHasEnded: Bool { forecastEnd < Calendar.current.startOfDay(for: .now) }

    static let monthlyOutlook: [(month: String, text: String)] = [
        ("December 2026", "Old Farmer's Almanac: average 66°F (1° above normal). 2.5\" rain (1\" above normal north FL, 1\" below south)."),
        ("January 2027", "Old Farmer's Almanac: average 62°F (1° above normal). 0.5\" rain (about normal). Coldest stretch Jan 1–16."),
    ]

    static let seasonalSummary = [
        "Farmers' Almanac (updated Dec 11, 2026): El Niño should stay an important influence through mid-winter. Expect an active southern storm track along the Gulf Coast and Southeast, wetter than normal, with occasional cold-air surges.",
        "Old Farmer's Almanac: Florida runs slightly warmer than normal for Dec–Jan, but expect very cold snaps Dec 10–17 and Jan 1–16.",
        "The Almanacs' forecasts for February 2027 onward are only in the printed editions or behind a subscription. Paste them into My Almanac Notes at the bottom of this screen.",
    ]

    /// Practical adjustments derived from the forecast, applied in recommendations.
    static let gardenImplications = [
        "Wet El Niño winter: favor raised beds and mounded rows, because Florida sand drains but low spots puddle. Expect more downy mildew and blight, so start preventive copper or Bacillus sprays before stormy spells and skip irrigation after storms.",
        "Cold snaps (Jan 1–16): keep frost cloth ready for tender crops. Hold tomato, pepper, and eggplant transplants until the Feb 4 average last frost, and use the Almanac's Mar 15–22 window for the main crop.",
        "Warmer-than-normal overall: cool-season crops may bolt early in March, so harvest brassicas, lettuce, and cilantro promptly and get warm-season transplants in on time.",
    ]
}
