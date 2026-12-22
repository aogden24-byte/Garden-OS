import Foundation

enum ZodiacSign: Int, CaseIterable {
    case aries, taurus, gemini, cancer, leo, virgo, libra, scorpio, sagittarius, capricorn, aquarius, pisces

    var name: String { String(describing: self).capitalized }
    var symbol: String { ["♈︎", "♉︎", "♊︎", "♋︎", "♌︎", "♍︎", "♎︎", "♏︎", "♐︎", "♑︎", "♒︎", "♓︎"][rawValue] }

    /// Almanac tradition: water and earth signs are fruitful; fire and air signs are barren.
    var fertility: Fertility {
        switch self {
        case .cancer, .scorpio, .pisces: .fruitful
        case .taurus, .capricorn, .libra: .semiFruitful
        default: .barren
        }
    }

    enum Fertility: String { case fruitful = "Fruitful", semiFruitful = "Semi-fruitful", barren = "Barren" }
}

struct MoonState {
    let date: Date
    let age: Double          // days since new moon
    let illumination: Double // 0–1
    let sign: ZodiacSign

    static let synodicMonth = 29.530588853
    var isWaxing: Bool { age < MoonState.synodicMonth / 2 }

    var phaseName: String {
        switch age {
        case ..<1.85: "New Moon"
        case ..<5.54: "Waxing Crescent"
        case ..<9.23: "First Quarter"
        case ..<12.92: "Waxing Gibbous"
        case ..<16.61: "Full Moon"
        case ..<20.30: "Waning Gibbous"
        case ..<23.99: "Last Quarter"
        case ..<27.68: "Waning Crescent"
        default: "New Moon"
        }
    }

    var symbol: String {
        switch phaseName {
        case "New Moon": "moonphase.new.moon"
        case "Waxing Crescent": "moonphase.waxing.crescent"
        case "First Quarter": "moonphase.first.quarter"
        case "Waxing Gibbous": "moonphase.waxing.gibbous"
        case "Full Moon": "moonphase.full.moon"
        case "Waning Gibbous": "moonphase.waning.gibbous"
        case "Last Quarter": "moonphase.last.quarter"
        default: "moonphase.waning.crescent"
        }
    }
}

enum AlmanacActivity: String, CaseIterable, Identifiable {
    case aboveGround = "Plant above-ground crops"
    case belowGround = "Plant root crops"
    case transplant = "Transplant"
    case weedAndPest = "Weed & control pests"
    case harvest = "Harvest & store"
    var id: String { rawValue }

    var rule: String {
        switch self {
        case .aboveGround: "Waxing moon (new → full) in a fruitful sign"
        case .belowGround: "Waning moon (full → new) in a fruitful sign"
        case .transplant: "Fruitful sign, any phase (Cancer, Scorpio, Pisces best)"
        case .weedAndPest: "Waning moon in a barren sign"
        case .harvest: "Waning moon in a barren / dry sign (Aries, Leo, Sagittarius, Aquarius, Gemini)"
        }
    }

    var symbol: String {
        switch self {
        case .aboveGround: "leaf.fill"
        case .belowGround: "carrot.fill"
        case .transplant: "arrow.down.to.line"
        case .weedAndPest: "ant.fill"
        case .harvest: "basket.fill"
        }
    }

    func isFavorable(_ m: MoonState) -> Bool {
        let fertile = m.sign.fertility != .barren
        switch self {
        case .aboveGround: return m.isWaxing && fertile && m.phaseName != "Full Moon"
        case .belowGround: return !m.isWaxing && fertile && m.phaseName != "New Moon"
        case .transplant: return m.sign.fertility == .fruitful
        case .weedAndPest: return !m.isWaxing && m.sign.fertility == .barren
        case .harvest: return !m.isWaxing && [.aries, .leo, .sagittarius, .aquarius, .gemini].contains(m.sign)
        }
    }

    static func forGroup(_ g: MoonGroup) -> AlmanacActivity { g == .aboveGround ? .aboveGround : .belowGround }
}

enum MoonCalculator {
    /// Reference new moon: 2000-01-06 18:14 UTC.
    private static let refNewMoon = Date(timeIntervalSince1970: 947_182_440)

    static func state(at date: Date) -> MoonState {
        let days = date.timeIntervalSince(refNewMoon) / 86400
        var age = days.truncatingRemainder(dividingBy: MoonState.synodicMonth)
        if age < 0 { age += MoonState.synodicMonth }
        let illum = (1 - cos(2 * .pi * age / MoonState.synodicMonth)) / 2
        return MoonState(date: date, age: age, illumination: illum, sign: sign(at: date))
    }

    /// Moon's tropical ecliptic longitude (low-precision Meeus, about ±1°), mapped to a zodiac sign.
    static func sign(at date: Date) -> ZodiacSign {
        let d = (date.timeIntervalSince1970 / 86400 + 2440587.5) - 2451545.0
        let rad = Double.pi / 180
        let L = 218.316 + 13.176396 * d
        let M = 134.963 + 13.064993 * d
        let D = 297.850 + 12.190749 * d
        let F = 93.272 + 13.229350 * d
        let Ms = 357.529 + 0.98560028 * d
        var lon = L + 6.289 * sin(M * rad) - 1.274 * sin((M - 2 * D) * rad) + 0.658 * sin(2 * D * rad)
            + 0.214 * sin(2 * M * rad) - 0.186 * sin(Ms * rad) - 0.114 * sin(2 * F * rad)
        lon = lon.truncatingRemainder(dividingBy: 360)
        if lon < 0 { lon += 360 }
        return ZodiacSign(rawValue: Int(lon / 30) % 12) ?? .aries
    }

    /// Noon local time of each day starting at `from`.
    static func days(from: Date, count: Int) -> [MoonState] {
        let start = Calendar.current.startOfDay(for: from)
        return (0..<count).compactMap { i in
            Calendar.current.date(byAdding: DateComponents(day: i, hour: 12), to: start).map(state(at:))
        }
    }

    /// Contiguous favorable date ranges within the next `days`.
    static func favorableRanges(_ activity: AlmanacActivity, from: Date = .now, days: Int = 60) -> [ClosedRange<Date>] {
        var ranges: [ClosedRange<Date>] = []
        var runStart: Date?
        var last: Date?
        for m in self.days(from: from, count: days) {
            if activity.isFavorable(m) {
                if runStart == nil { runStart = m.date }
                last = m.date
            } else if let s = runStart, let l = last {
                ranges.append(s...l); runStart = nil
            }
        }
        if let s = runStart, let l = last { ranges.append(s...l) }
        return ranges
    }

    static func format(_ r: ClosedRange<Date>) -> String {
        let f = DateFormatter(); f.dateFormat = "MMM d"
        let a = f.string(from: r.lowerBound), b = f.string(from: r.upperBound)
        return a == b ? a : "\(a)–\(b)"
    }
}
