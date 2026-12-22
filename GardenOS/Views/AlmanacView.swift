import SwiftUI

struct AlmanacView: View {
    @AppStorage("almanacNotes") private var notes = ""
    @State private var activity: AlmanacActivity = .aboveGround

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), alignment: .top)], spacing: 16) {
                    Card("Frost dates · Orlando", symbol: "snowflake") {
                        LabeledContent("Average last spring frost", value: AlmanacData.lastSpringFrost.text)
                        LabeledContent("Average first fall frost", value: AlmanacData.firstFallFrost.text)
                        LabeledContent("Growing season", value: "\(AlmanacData.growingSeasonDays)+ days")
                        Text("Old Farmer's Almanac, \(AlmanacData.station), 30% probability. Many Orlando winters see no frost at all, but a hard freeze every few years kills tender crops.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Card("Winter 2026–27 outlook", symbol: "cloud.sun.rain.fill") {
                        Bullets(items: AlmanacData.seasonalSummary).font(.callout)
                        ForEach(AlmanacData.monthlyOutlook, id: \.month) { m in
                            Text("**\(m.month):** \(m.text)").font(.callout)
                        }
                    }
                    Card("What it means for the garden", symbol: "lightbulb.fill") {
                        Bullets(items: AlmanacData.gardenImplications).font(.callout)
                    }
                    Card("Forecast periods", symbol: "calendar") {
                        ForEach(AlmanacData.forecast) { f in
                            HStack(alignment: .top) {
                                Image(systemName: f.cold ? "thermometer.snowflake" : f.wet ? "cloud.rain" : "sun.max")
                                    .foregroundStyle(f.cold ? .blue : f.wet ? .teal : .orange).frame(width: 18)
                                VStack(alignment: .leading) {
                                    Text("\(f.start.formatted(.dateTime.month().day()))–\(f.end.formatted(.dateTime.month().day())): \(f.summary)")
                                    Text(f.source).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .font(.callout)
                            .opacity(f.end < Calendar.current.startOfDay(for: .now) ? 0.4 : 1)
                        }
                    }
                }

                Card("Planting by the Moon", symbol: "moon.stars.fill") {
                    Text("Almanac tradition: sow crops that bear above ground while the Moon is waxing, and root crops while it wanes, ideally when the Moon is in a fruitful water or earth sign. These dates are computed for your location.")
                        .font(.callout).foregroundStyle(.secondary)
                    Picker("Activity", selection: $activity) {
                        ForEach(AlmanacActivity.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text("Rule: \(activity.rule)").font(.caption.bold())
                    MoonCalendar(activity: activity)
                }

                Card("My Almanac notes", symbol: "square.and.pencil") {
                    Text("This app ships the Almanac data that was public on \(AlmanacData.retrieved). Paste in the Feb–Nov 2027 forecast from your print edition or almanac.com subscription to keep it with your plans.")
                        .font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $notes).frame(minHeight: 120).font(.callout)
                }
            }
            .padding(20)
        }
        .navigationTitle("Almanac")
    }
}

struct MoonCalendar: View {
    let activity: AlmanacActivity
    private let days = MoonCalculator.days(from: .now, count: 42)

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(days, id: \.date) { m in
                let good = activity.isFavorable(m)
                VStack(spacing: 2) {
                    Text(m.date.formatted(.dateTime.month(.abbreviated).day())).font(.caption2.bold())
                    Image(systemName: m.symbol).font(.title3)
                    Text("\(m.sign.symbol) \(m.sign.name)").font(.caption2)
                }
                .frame(maxWidth: .infinity, minHeight: 58)
                .background(good ? Color.green.opacity(0.25) : Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Calendar.current.isDateInToday(m.date) ? Color.accentColor : .clear, lineWidth: 2))
                .help("\(m.phaseName), \(m.sign.name) (\(m.sign.fertility.rawValue))")
            }
        }
    }
}
