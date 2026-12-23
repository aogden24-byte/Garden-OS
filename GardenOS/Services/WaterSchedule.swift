import Foundation
import SwiftData

/// Works out when each water line should run over the coming week, and for how long.
///
/// Beds: the same soil-water "bucket" the water advice uses is carried forward day by day with the forecast. On the
/// morning a bed on the line would be half dry, the line gets a run long enough to refill the driest bed, worked
/// out from the line's rate (inches put down per hour).
///
/// Trees and shrubs: they have no bucket, so a simple rule stands in. Established ones get a top-up to about ¾ inch
/// for the week when rain hasn't provided it; anything planted in the last three months gets a drink every third day.
@MainActor
enum WaterSchedule {
    struct Run: Identifiable {
        let id: String
        /// The morning it should start.
        let start: Date
        let minutes: Int
        let inches: Double
        /// Why then, in a sentence.
        let why: String
        /// True when the run is for today.
        let isToday: Bool
        /// True when the run was cut short by the longest time a line may run in one go.
        let capped: Bool
    }

    struct LinePlan: Identifiable {
        let id: PersistentIdentifier
        let line: WaterLine
        let bedNames: [String]
        let plantNames: [String]
        let runs: [Run]
        /// Said when there are no runs: why nothing is needed, or what's missing.
        let note: String?
    }

    /// How far ahead the schedule looks, today included.
    static let days = 7
    /// Runs start at this hour. Watering early gives leaves the day to dry, which keeps fungus down in Florida.
    static let startHour = 6, startMinute = 30
    /// The longest a line is asked to run in one go.
    static let longestRun = 90
    /// What an established tree or shrub should get in a week, from rain and the line together.
    static let weeklyInchesForPlants = 0.75
    private static let newPlantDays = 90

    static func plan(lines: [WaterLine], beds: [GardenBed], plants: [YardPlant], weather: [DailyWeather], gauge: [RainGaugeReading],
                     now: Date = .now) -> [LinePlan] {
        lines.sorted { $0.name < $1.name }.map { plan(for: $0, beds: beds, plants: plants, weather: weather, gauge: gauge, now: now) }
    }

    static func plan(for line: WaterLine, beds: [GardenBed], plants: [YardPlant], weather: [DailyWeather], gauge: [RainGaugeReading],
                     now: Date = .now) -> LinePlan {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let valve = line.valveEntity
        let onBeds = valve.isEmpty ? [] : beds.filter { $0.waterSwitch == valve }
        let onPlants = valve.isEmpty ? [] : plants.filter { $0.isActive && $0.waterSwitch == valve }
        let names = (onBeds.map(\.name), onPlants.map(\.displayName))
        func done(_ runs: [Run], _ note: String?) -> LinePlan {
            LinePlan(id: line.persistentModelID, line: line, bedNames: names.0, plantNames: names.1, runs: runs, note: note)
        }
        guard !valve.isEmpty else { return done([], "No valve is chosen for this line yet. Pick one in the 3D Yard by clicking the line.") }
        guard !onBeds.isEmpty || !onPlants.isEmpty else {
            return done([], "Nothing is marked as watered by this line. Click the line in the 3D Yard and tick its beds and plants.")
        }
        guard !weather.isEmpty else { return done([], "Waiting for the weather before working out a schedule.") }

        let profile = GardenProfile.current
        let efficiency = max(profile.irrigation.efficiency, 0.3)
        let rate = max(line.ratePerHour, 0.05)
        let forecast = Dictionary(weather.map { (cal.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { a, _ in a })

        // Each bed with crops: how dry it is this morning and how fast it dries.
        struct Bucket { let name: String; let crops: String; var depletion: Double; let holds: Double; let kc: Double }
        var buckets: [Bucket] = onBeds.compactMap { bed in
            let s = WaterBalance.status(for: bed, weather: weather, gaugeReadings: gauge, today: now)
            guard !s.cropNames.isEmpty, s.availableWaterIn > 0 else { return nil }
            return Bucket(name: bed.name, crops: s.cropNames.joined(separator: ", ").lowercased(), depletion: s.depletionIn, holds: s.availableWaterIn, kc: s.kc)
        }

        /// Rain the forecast is fairly sure of for a day: at least an even chance, and more than a sprinkle.
        func likelyRain(_ day: Date) -> Double {
            guard let w = forecast[day], day > today, (w.rainChance ?? 100) >= 50, w.rainIn >= 0.1 else { return 0 }
            return w.rainIn * 0.9
        }

        // Trees and shrubs on the line.
        /// Rain that has already fallen from a day up to today, your own gauge readings first.
        func rainMeasured(from first: Date) -> Double {
            weather.filter { $0.date <= today && $0.date >= first }.reduce(0) { sum, w in
                sum + (gauge.first { cal.isDate($0.date, inSameDayAs: w.date) }?.inches ?? w.rainIn)
            }
        }
        let newPlants = onPlants.filter { p in p.plantedAt.map { now.timeIntervalSince($0) < Double(newPlantDays) * 86400 } ?? false }
        var lastRun = line.lastRunAt.map { cal.startOfDay(for: $0) }

        var runs: [Run] = []
        var rainSoFar = 0.0   // likely rain on the forecast days already passed over
        for offset in 0..<days {
            guard let day = cal.date(byAdding: .day, value: offset, to: today) else { continue }
            let isToday = offset == 0
            let rainThatDay = likelyRain(day)
            var inches = 0.0
            var reasons: [String] = []

            // Beds: run when one is half dry, unless rain that day is likely to do the job.
            if let driest = buckets.filter({ $0.depletion >= $0.holds * 0.5 }).max(by: { $0.depletion < $1.depletion }) {
                let rainCovers = isToday
                    ? WaterBalance.status(for: onBeds.first { $0.name == driest.name } ?? onBeds[0], weather: weather, gaugeReadings: gauge, today: now).action == .rainExpected
                    : rainThatDay >= driest.depletion * 0.8
                if !rainCovers {
                    inches = driest.depletion / efficiency
                    let pct = Int((driest.depletion / driest.holds * 100).rounded())
                    reasons.append(isToday ? "\(driest.name)'s soil is \(pct)% dry for the \(driest.crops)"
                                           : "\(driest.name)'s soil will be about \(pct)% dry by then for the \(driest.crops)")
                }
            }

            // Trees and shrubs.
            if !onPlants.isEmpty {
                let sinceRun = lastRun.map { cal.dateComponents([.day], from: $0, to: day).day ?? 99 } ?? 99
                if !newPlants.isEmpty, sinceRun >= 3, rainThatDay < 0.25 {
                    inches = max(inches, 0.25)
                    reasons.append("\(list(newPlants.map(\.displayName))) \(newPlants.count == 1 ? "is" : "are") newly planted and want\(newPlants.count == 1 ? "s" : "") water every third day")
                } else if sinceRun >= 7 {
                    // Rain over the week ending that day: what has fallen already, plus what's likely before then.
                    let weekRain = rainMeasured(from: cal.date(byAdding: .day, value: -6, to: day) ?? day) + rainSoFar + rainThatDay
                    let short = weeklyInchesForPlants - weekRain
                    if short >= 0.2 {
                        inches = max(inches, short)
                        let got = weekRain < 0.05 ? "no rain to speak of" : "only \(weekRain.inches) of rain"
                        reasons.append("\(list(onPlants.map(\.displayName))) will have had \(got) that week")
                    }
                }
            }

            if inches > 0 {
                let wanted = Int((inches / rate * 60).rounded(.up))
                let minutes = min(max(wanted, 1), longestRun)
                let applied = rate * Double(minutes) / 60
                var start = cal.date(bySettingHour: startHour, minute: startMinute, second: 0, of: day) ?? day
                if isToday, start < now { start = now }
                var why = reasons.joined(separator: "; ") + "."
                if wanted > longestRun { why += " The full amount would take \(wanted) minutes, so this is the first part; the rest follows the next morning." }
                runs.append(Run(id: "\(line.persistentModelID)-\(offset)", start: start, minutes: minutes, inches: applied, why: why.prefix(1).uppercased() + why.dropFirst(),
                                isToday: isToday, capped: wanted > longestRun))
                for i in buckets.indices { buckets[i].depletion = max(0, buckets[i].depletion - applied * efficiency) }
                lastRun = day
            }

            // The day itself: crops and weather drain the beds, rain refills them. (Today's is already counted.)
            if !isToday, let w = forecast[day] {
                for i in buckets.indices {
                    let used = buckets[i].kc * w.et0In * (profile.mulched ? 0.9 : 1)
                    buckets[i].depletion = min(buckets[i].holds, max(0, buckets[i].depletion + used - rainThatDay))
                }
                rainSoFar += rainThatDay
            }
        }

        if runs.isEmpty {
            if buckets.isEmpty && onPlants.isEmpty {
                return done([], "The beds on this line have nothing growing, so there is nothing to water.")
            }
            return done([], "Nothing needed in the next \(days) days: the soil has enough, or rain is expected to cover it.")
        }
        return done(runs, nil)
    }

    private static func list(_ names: [String]) -> String {
        names.count <= 3 ? names.formatted(.list(type: .and)) : "\(names.prefix(2).joined(separator: ", ")) and \(names.count - 2) more"
    }
}

extension WaterSchedule.Run {
    /// "Today", "Tomorrow" or "Sat, Dec 26", then the time.
    var whenText: String {
        let cal = Calendar.current
        let time = start.formatted(date: .omitted, time: .shortened)
        if isToday { return start.timeIntervalSinceNow < 120 ? "Today, as soon as you can" : "Today, \(time)" }
        if cal.isDateInTomorrow(start) { return "Tomorrow, \(time)" }
        return "\(start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())), \(time)"
    }
    var amountText: String { "\(minutes) min · about \(inches.inches)" }
}
