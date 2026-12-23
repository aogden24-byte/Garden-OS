import SwiftUI

struct AlmanacView: View {
    @AppStorage("almanacNotes") private var notes = ""
    @State private var activity: AlmanacActivity = .aboveGround

    var body: some View {
        Page {
                PageHeader("Almanac", subtitle: "Frost dates, the Old Farmer's Almanac long-range outlook, and planting by the Moon, all worked out for Orlando.")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: Theme.gap, alignment: .top)], spacing: Theme.gap) {
                    Card("Frost dates · Orlando", symbol: "snowflake", tint: .cyan) {
                        LabeledContent("Average last spring frost", value: AlmanacData.lastSpringFrost.text)
                        LabeledContent("Average first fall frost", value: AlmanacData.firstFallFrost.text)
                        LabeledContent("Growing season", value: "\(AlmanacData.growingSeasonDays)+ days")
                        Text("From the Old Farmer's Almanac, using 30 years of records at Orlando International Airport. There is still about a 1-in-3 chance of frost after the spring date or before the fall date. Many Orlando winters see no frost at all, but a hard freeze every few years kills tender crops.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Card("\(AlmanacData.outlookSeason) outlook", symbol: "cloud.sun.rain.fill", tint: .blue) {
                        if AlmanacData.forecastHasEnded {
                            Callout("This outlook ended \(AlmanacData.forecastEnd.formatted(date: .abbreviated, time: .omitted)). It's kept here for reference. Paste the newer forecast into My Almanac Notes below.", symbol: "clock.arrow.circlepath", tint: .orange)
                        }
                        Bullets(items: AlmanacData.seasonalSummary).font(.callout)
                        ForEach(AlmanacData.monthlyOutlook, id: \.month) { m in
                            Text("**\(m.month):** \(m.text)").font(.callout)
                        }
                    }
                    Card("What it means for the garden", symbol: "lightbulb.fill", tint: .orange) {
                        Bullets(items: AlmanacData.gardenImplications).font(.callout)
                    }
                    Card("Forecast periods", symbol: "calendar") {
                        ForEach(AlmanacData.forecast) { f in
                            HStack(alignment: .top) {
                                Image(systemName: f.cold ? "thermometer.snowflake" : f.wet ? "cloud.rain" : "sun.max")
                                    .foregroundStyle(f.cold ? .blue : f.wet ? .teal : .orange).frame(width: 18)
                                    .accessibilityLabel(f.cold ? "Cold" : f.wet ? "Wet" : "Fair")
                                VStack(alignment: .leading) {
                                    Text("\(f.start.formatted(.dateTime.month().day()))–\(f.end.formatted(.dateTime.month().day())): \(f.summary)")
                                    Text(f.source).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .font(.callout)
                            .foregroundStyle(f.end < Calendar.current.startOfDay(for: .now) ? .secondary : .primary)
                        }
                    }
                }

                Card("Planting by the Moon", symbol: "moon.stars.fill", tint: .indigo) {
                    Text("Almanac tradition: sow crops that bear above ground while the Moon is waxing, and root crops while it wanes, ideally when the Moon is in a fruitful water or earth sign. These dates are computed for your location.")
                        .font(.callout).foregroundStyle(.secondary)
                    Picker("Activity", selection: $activity) {
                        ForEach(AlmanacActivity.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    Text("Rule: \(activity.rule)").font(.callout.weight(.medium))
                    HStack(spacing: 14) {
                        Label("Good day", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Label("Not ideal", systemImage: "circle").foregroundStyle(.secondary)
                        Text("Today is outlined.").foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    MoonCalendar(activity: activity)
                }

                Card("My Almanac notes", symbol: "square.and.pencil") {
                    Text("Garden OS came with the Almanac forecast that was public on \(AlmanacData.retrieved), which runs through \(AlmanacData.forecastEnd.formatted(date: .abbreviated, time: .omitted)). Paste later forecasts here from your printed Almanac or almanac.com. Your notes show on the Today overview once the built-in forecast runs out.")
                        .font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $notes).frame(minHeight: 120).font(.body)
                        .scrollContentBackground(.hidden).padding(6)
                        .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator))
                        .accessibilityLabel("My Almanac notes")
                }
        }
    }
}

struct MoonCalendar: View {
    let activity: AlmanacActivity
    /// Six whole weeks starting with the week that holds today, so each column is one day of the week.
    private let days: [MoonState] = {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let back = (cal.component(.weekday, from: today) - cal.firstWeekday + 7) % 7
        return MoonCalculator.days(from: cal.date(byAdding: .day, value: -back, to: today) ?? today, count: 42)
    }()

    private var weekdays: [String] {
        let s = Calendar.current.shortWeekdaySymbols, first = Calendar.current.firstWeekday - 1
        return Array(s[first...] + s[..<first])
    }

    var body: some View {
        let today = Calendar.current.startOfDay(for: .now)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(weekdays, id: \.self) { Text($0).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
            ForEach(days, id: \.date) { m in
                let good = activity.isFavorable(m)
                VStack(spacing: 2) {
                    HStack(spacing: 3) {
                        Text(m.date.formatted(.dateTime.month(.abbreviated).day())).font(.caption2.weight(.semibold))
                        if good { Image(systemName: "checkmark.circle.fill").font(.caption2).foregroundStyle(.green) }
                    }
                    Image(systemName: m.symbol).font(.title3)
                    Text("\(m.sign.symbol) \(m.sign.name)").font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(good ? Color.green.opacity(0.18) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Calendar.current.isDateInToday(m.date) ? Color.accentColor : .clear, lineWidth: 2))
                .help("\(m.phaseName), Moon in \(m.sign.name) (\(m.sign.fertility.rawValue))")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(m.date.formatted(.dateTime.weekday(.wide).month().day())), \(m.phaseName), Moon in \(m.sign.name), \(good ? "good day" : "not ideal")")
                .opacity(m.date < today ? 0.4 : 1)
            }
        }
    }
}
