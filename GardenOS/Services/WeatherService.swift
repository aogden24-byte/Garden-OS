import Foundation
import Observation

struct DailyWeather: Codable, Identifiable, Hashable {
    var id: Date { date }
    let date: Date
    let rainIn: Double
    let et0In: Double
    let highF: Double
    let lowF: Double
    let rainChance: Double?
    let code: Int?

    var isForecast: Bool { date > Calendar.current.startOfDay(for: .now) }

    var conditionSymbol: String {
        switch code ?? 0 {
        case 0: "sun.max.fill"
        case 1, 2: "cloud.sun.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67, 80...82: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.sun.fill"
        }
    }
}

@Observable
@MainActor
final class WeatherService {
    var days: [DailyWeather] = []
    var lastUpdated: Date?
    var error: String?
    var isLoading = false

    private let cacheKey = "weatherCache.v1"

    /// The Home Assistant link, when the app has one. Weather then comes from the Garden OS integration there, which
    /// uses your own weather station's readings for past days, and the internet is only asked when Home Assistant
    /// can't be reached.
    weak var haSync: HASync?

    /// Where the current numbers came from, in plain words.
    private(set) var sourceNote: String = UserDefaults.standard.string(forKey: "weatherSource") ?? WeatherService.internetNote {
        didSet { UserDefaults.standard.set(sourceNote, forKey: "weatherSource") }
    }
    var fromStation: Bool { sourceNote.hasPrefix("Your weather station") }
    private static let internetNote = "Open-Meteo, a free weather service, for this exact spot"

    init() { loadCache() }

    var past: [DailyWeather] { days.filter { !$0.isForecast } }
    var forecast: [DailyWeather] { days.filter { $0.isForecast } }
    var today: DailyWeather? { days.first { Calendar.current.isDateInToday($0.date) } }

    func rain(lastDays n: Int) -> Double {
        past.suffix(n).reduce(0) { $0 + $1.rainIn }
    }

    /// Fetches again only if the last successful fetch is older than `maxAge` seconds. Used by the hourly timer
    /// and before answering Claude, so advice given while the window is closed isn't based on yesterday's weather.
    func refreshIfStale(maxAge: TimeInterval = 3600) async {
        if let t = lastUpdated, Date.now.timeIntervalSince(t) < maxAge { return }
        guard !isLoading else { return }
        await refresh(latitude: Home.latitude, longitude: Home.longitude)
    }

    func refresh(latitude: Double, longitude: Double) async {
        isLoading = true
        defer { isLoading = false }
        if let ha = haSync, ha.state == .connected || ha.state == .needsUpload {
            do {
                let got = try Self.parseHomeAssistant(try await ha.call("weather"))
                guard !got.days.isEmpty else { throw URLError(.cannotParseResponse) }
                days = got.days
                sourceNote = got.station ? "Your weather station, through Home Assistant (forecast days from Open-Meteo)"
                                         : "Open-Meteo, through Home Assistant (no station readings yet)"
                lastUpdated = .now
                error = nil
                saveCache()
                return
            } catch {
                // Ask the internet directly instead.
                NSLog("Weather from Home Assistant failed: %@", error.localizedDescription)
            }
        }
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(latitude)),
            .init(name: "longitude", value: String(longitude)),
            .init(name: "daily", value: "precipitation_sum,et0_fao_evapotranspiration,temperature_2m_max,temperature_2m_min,precipitation_probability_max,weather_code"),
            .init(name: "temperature_unit", value: "fahrenheit"),
            .init(name: "precipitation_unit", value: "inch"),
            .init(name: "timezone", value: "America/New_York"),
            .init(name: "past_days", value: "21"),
            .init(name: "forecast_days", value: "10"),
        ]
        do {
            let (data, resp) = try await URLSession.shared.data(from: c.url!)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            days = try Self.parse(data)
            sourceNote = Self.internetNote
            lastUpdated = .now
            error = nil
            saveCache()
        } catch {
            self.error = "Weather unavailable (\(error.localizedDescription)). Showing cached data."
        }
    }

    /// The integration's `weather` action: one entry per day with rain, water loss (ET0), highs and lows, and where
    /// each came from ("station" for your own readings).
    static func parseHomeAssistant(_ raw: Any) throws -> (days: [DailyWeather], station: Bool) {
        // `{"past": [...], "forecast": [...], "sources": {...}}`, or a plain list of days.
        let dict = raw as? [String: Any]
        let rows = (dict.map { ($0["past"] as? [[String: Any]] ?? []) + ($0["forecast"] as? [[String: Any]] ?? []) }) ?? (raw as? [[String: Any]])
        guard let rows, !rows.isEmpty else { throw URLError(.cannotParseResponse) }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "America/New_York")
        let sources = dict?["sources"] as? [String: Any]
        var station = (sources?["et0"] as? String)?.contains("station") == true || (sources?["rain"] as? String)?.hasPrefix("sensor.") == true
        let days: [DailyWeather] = rows.compactMap { r in
            guard let s = r["date"] as? String, let date = f.date(from: s),
                  let high = (r["high_f"] as? NSNumber)?.doubleValue, let low = (r["low_f"] as? NSNumber)?.doubleValue else { return nil }
            let rain = (r["rain_in"] as? NSNumber)?.doubleValue ?? 0
            if r["rain_source"] as? String == "station" || r["et0_source"] as? String == "station" { station = true }
            let chance = (r["rain_chance_pct"] as? NSNumber)?.doubleValue
            // The integration doesn't send a sky condition; show rain where it rained or is likely.
            let code: Int? = rain >= 0.5 ? 63 : rain >= 0.05 ? 61 : (chance ?? 0) >= 50 ? 80 : nil
            return DailyWeather(date: date, rainIn: rain, et0In: (r["et0_in"] as? NSNumber)?.doubleValue ?? 0,
                                highF: high, lowF: low, rainChance: chance, code: code)
        }
        return (days.sorted { $0.date < $1.date }, station)
    }

    private struct Response: Decodable {
        struct Daily: Decodable {
            let time: [String]
            let precipitation_sum: [Double?]
            let et0_fao_evapotranspiration: [Double?]
            let temperature_2m_max: [Double?]
            let temperature_2m_min: [Double?]
            let precipitation_probability_max: [Double?]?
            let weather_code: [Int?]?
        }
        let daily: Daily
        let daily_units: [String: String]?
    }

    static func parse(_ data: Data) throws -> [DailyWeather] {
        let r = try JSONDecoder().decode(Response.self, from: data)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "America/New_York")
        // ET0 may be reported in mm even when precipitation is in inches.
        let et0Unit = r.daily_units?["et0_fao_evapotranspiration"] ?? "mm"
        let et0Factor = et0Unit.contains("mm") ? 1 / 25.4 : 1
        return r.daily.time.indices.compactMap { i in
            let d = r.daily
            // A day with no temperatures is left out. Treating a missing reading as 0°F would raise a false frost warning.
            guard let date = f.date(from: d.time[i]), i < d.temperature_2m_max.count, i < d.temperature_2m_min.count,
                  i < d.precipitation_sum.count, i < d.et0_fao_evapotranspiration.count,
                  let high = d.temperature_2m_max[i], let low = d.temperature_2m_min[i] else { return nil }
            return DailyWeather(
                date: date,
                rainIn: r.daily.precipitation_sum[i] ?? 0,
                et0In: (r.daily.et0_fao_evapotranspiration[i] ?? 0) * et0Factor,
                highF: high,
                lowF: low,
                rainChance: d.precipitation_probability_max.flatMap { i < $0.count ? $0[i] : nil },
                code: d.weather_code.flatMap { i < $0.count ? $0[i] : nil })
        }
    }

    private func saveCache() {
        if let d = try? JSONEncoder().encode(days) { UserDefaults.standard.set(d, forKey: cacheKey) }
    }
    private func loadCache() {
        guard let d = UserDefaults.standard.data(forKey: cacheKey),
              let v = try? JSONDecoder().decode([DailyWeather].self, from: d) else { return }
        days = v
    }

    // MARK: Alerts

    var alerts: [String] {
        var out: [String] = []
        let next = forecast.prefix(7)
        if let cold = next.min(by: { $0.lowF < $1.lowF }), cold.lowF <= 36 {
            out.append("Frost risk \(cold.date.formatted(.dateTime.weekday(.wide).month().day())): low of \(Int(cold.lowF))°F. Cover tender crops with frost cloth and water beds the day before, because moist soil holds heat.")
        } else if let cool = next.min(by: { $0.lowF < $1.lowF }), cool.lowF <= 45 {
            out.append("Cold night ahead (\(Int(cool.lowF))°F \(cool.date.formatted(.dateTime.weekday(.abbreviated)))). Tomatoes and peppers stall below 50°F.")
        }
        if let hot = next.max(by: { $0.highF < $1.highF }), hot.highF >= 92 {
            out.append("Heat \(Int(hot.highF))°F expected. Watch cool-season crops for bolting and water early in the morning.")
        }
        let bigRain = next.filter { $0.rainIn >= 1 }
        if let r = bigRain.first {
            out.append("Heavy rain (\(String(format: "%.1f", r.rainIn))\") \(r.date.formatted(.dateTime.weekday(.wide))). Hold off fertilizing (it will leach through the sand) and check drainage.")
        }
        return out
    }
}
