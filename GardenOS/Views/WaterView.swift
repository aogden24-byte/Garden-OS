import SwiftUI
import SwiftData
import Charts

struct WaterView: View {
    @Environment(\.modelContext) private var context
    @Environment(WeatherService.self) private var weather
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query(sort: \RainGaugeReading.date, order: .reverse) private var gauge: [RainGaugeReading]
    @State private var gaugeDate = Date()
    @State private var gaugeInches = 0.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Card("Rainfall vs. evaporation", symbol: "cloud.rain.fill") {
                    Chart {
                        ForEach(weather.days) { d in
                            BarMark(x: .value("Day", d.date, unit: .day), y: .value("Inches", d.rainIn))
                                .foregroundStyle(by: .value("Series", "Rain"))
                                .opacity(d.isForecast ? 0.45 : 1)
                            LineMark(x: .value("Day", d.date, unit: .day), y: .value("Inches", d.et0In))
                                .foregroundStyle(by: .value("Series", "Evapotranspiration (ET₀)"))
                        }
                        RuleMark(x: .value("Today", Calendar.current.startOfDay(for: .now), unit: .day))
                            .foregroundStyle(.secondary).annotation(position: .top) { Text("Today").font(.caption2) }
                    }
                    .chartForegroundStyleScale(["Rain": Color.blue, "Evapotranspiration (ET₀)": Color.orange])
                    .frame(height: 200)
                    Text("ET₀ is how much water a reference crop loses per day. Each crop's need is ET₀ × its crop coefficient (Kc), which changes with growth stage. Faded bars are forecast.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 24) {
                        LabeledContent("Rain, 7 days", value: weather.rain(lastDays: 7).inches)
                        LabeledContent("ET₀, 7 days", value: weather.past.suffix(7).reduce(0) { $0 + $1.et0In }.inches)
                        if let u = weather.lastUpdated { LabeledContent("Updated", value: u.formatted(date: .omitted, time: .shortened)) }
                    }
                }

                Text("Beds").font(.title2.bold())
                if beds.isEmpty { Text("Add beds to track water.").foregroundStyle(.secondary) }
                ForEach(beds) { bed in BedWaterCard(bed: bed, status: WaterBalance.status(for: bed, weather: weather.days, gaugeReadings: gauge)) }

                Card("My rain gauge", symbol: "gauge.with.dots.needle.33percent") {
                    Text("Weather-service rain is a modeled grid estimate. Florida thunderstorms are hyper-local, so a reading from your own gauge overrides it for that day.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        DatePicker("Date", selection: $gaugeDate, displayedComponents: .date).frame(width: 200)
                        TextField("Inches", value: $gaugeInches, format: .number).frame(width: 70)
                        Button("Record") {
                            gauge.filter { Calendar.current.isDate($0.date, inSameDayAs: gaugeDate) }.forEach(context.delete)
                            context.insert(RainGaugeReading(date: gaugeDate, inches: gaugeInches))
                            gaugeInches = 0
                        }
                    }
                    ForEach(gauge.prefix(7)) { g in
                        HStack {
                            Text(g.date.formatted(date: .abbreviated, time: .omitted))
                            Spacer()
                            Text(g.inches.inches)
                            Button(role: .destructive) { context.delete(g) } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                        }
                        .font(.callout)
                    }
                }

                Card("Florida watering guidelines", symbol: "info.circle") {
                    Bullets(items: [
                        "Sandy soil holds only about 0.5–0.75\" of plant-available water per foot, so water more often, in smaller amounts.",
                        "Water before 10 a.m. Evening watering in Florida humidity breeds fungus.",
                        "Drip or soaker hoses put about 90% of the water at the roots. Sprinklers lose 30–50%.",
                        "A 2–3\" layer of mulch (pine straw, leaves, wood chips) cuts evaporation by about a third.",
                        "Orange County landscape watering rules limit sprinkler days for lawns. Vegetable gardens watered by hand or drip are generally exempt, but check current SJRWMD/county rules.",
                    ])
                }
            }
            .padding(20)
        }
        .navigationTitle("Water")
        .toolbar {
            Button { Task { await weather.refresh(latitude: Home.latitude, longitude: Home.longitude) } } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
    }
}

struct BedWaterCard: View {
    @Environment(\.modelContext) private var context
    let bed: GardenBed
    let status: BedWaterStatus
    @State private var custom = 0.0

    var body: some View {
        Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(bed.name).font(.headline)
                    Text(status.cropNames.isEmpty ? "No active crops" : status.cropNames.joined(separator: ", ")).font(.callout).foregroundStyle(.secondary)
                    Text(status.recommendation).font(.callout.bold()).foregroundStyle(actionColor)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Gauge(value: status.percentFull) {
                        Text("Soil water")
                    } currentValueLabel: {
                        Text("\(Int(status.percentFull * 100))%")
                    }
                    .gaugeStyle(.accessoryCircularCapacity).tint(actionColor)
                    Text("Root zone \(Int(status.rootDepthIn))\" · holds \(status.availableWaterIn.inches)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            if !status.cropNames.isEmpty {
                HStack(spacing: 20) {
                    LabeledContent("Crop need, 7 d", value: status.last7NeedIn.inches)
                    LabeledContent("Rain, 7 d", value: status.last7RainIn.inches)
                    LabeledContent("You watered, 7 d", value: status.last7IrrigationIn.inches)
                    LabeledContent("Kc now", value: String(format: "%.2f", status.kc))
                }
                .font(.caption)
            }
            HStack {
                Text("Log watering:").font(.callout)
                ForEach([0.25, 0.5, 0.75, 1.0], id: \.self) { v in
                    Button(v.inches) { context.insert(WaterLog(inches: v, bed: bed)) }
                }
                TextField("in", value: $custom, format: .number).frame(width: 50)
                Button("Add") { context.insert(WaterLog(inches: custom, bed: bed)); custom = 0 }.disabled(custom <= 0)
                Spacer()
                Text("1\" on this bed ≈ \(Int(bed.areaSqFt * 0.623)) gal").font(.caption).foregroundStyle(.secondary)
            }
            .controlSize(.small)
        }
    }

    private var actionColor: Color {
        switch status.action {
        case .waterNow: .red
        case .waterSoon: .orange
        case .rainExpected: .blue
        case .ok: .green
        case .noCrops: .secondary
        }
    }
}
