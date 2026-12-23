import SwiftUI
import SwiftData
import Charts

struct WaterView: View {
    @Environment(\.modelContext) private var context
    @Environment(WeatherService.self) private var weather
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query(sort: \RainGaugeReading.date, order: .reverse) private var gauge: [RainGaugeReading]
    @State private var gaugeDate = Date()
    @State private var gaugeInches: Double?

    var body: some View {
        Page {
                PageHeader("Water", subtitle: "Each bed's soil is tracked like a bucket: rain and your watering fill it, and the crops and the weather drain it.")
                Card("Rain and evaporation", symbol: "cloud.rain.fill", tint: .blue) {
                    if weather.days.isEmpty {
                        Text(weather.isLoading ? "Loading weather…" : "No weather data yet. Use Refresh Weather in the toolbar.").foregroundStyle(.secondary)
                    }
                    Chart {
                        ForEach(weather.days) { d in
                            BarMark(x: .value("Day", d.date, unit: .day), y: .value("Inches", d.rainIn))
                                .foregroundStyle(by: .value("Series", "Rain"))
                                .opacity(d.isForecast ? 0.45 : 1)
                            LineMark(x: .value("Day", d.date, unit: .day), y: .value("Inches", d.et0In))
                                .foregroundStyle(by: .value("Series", "Water lost to sun and wind"))
                        }
                        RuleMark(x: .value("Today", Calendar.current.startOfDay(for: .now), unit: .day))
                            .foregroundStyle(.secondary).annotation(position: .top) { Text("Today").font(.caption2) }
                    }
                    .chartForegroundStyleScale(["Rain": Color.blue, "Water lost to sun and wind": Color.orange])
                    .chartYAxisLabel("inches per day")
                    .frame(height: 200)
                    Text("The orange line is how much water a well-watered lawn loses in a day to sun, heat and wind. Each crop uses a share of that, small as a seedling and largest at full size. Faded bars are the forecast.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 28) {
                        LabeledContent("Rain, last 7 days", value: weather.rain(lastDays: 7).inches)
                        LabeledContent("Lost to sun and wind, last 7 days", value: weather.past.suffix(7).reduce(0) { $0 + $1.et0In }.inches)
                        if let u = weather.lastUpdated { LabeledContent("Updated", value: u.formatted(.relative(presentation: .named))) }
                    }
                    .font(.callout).fixedSize()
                }

                Text("Beds").font(.title2.weight(.semibold)).padding(.top, 4).accessibilityAddTraits(.isHeader)
                if beds.isEmpty {
                    Text("Add a bed under Yard → Beds to track its water.").foregroundStyle(.secondary)
                }
                ForEach(beds) { bed in BedWaterCard(bed: bed, status: WaterBalance.status(for: bed, weather: weather.days, gaugeReadings: gauge)) }

                Card("My rain gauge", symbol: "gauge.with.dots.needle.33percent", tint: .teal) {
                    Text("Rain from the weather service is an estimate for the whole neighborhood. Florida thunderstorms can soak one street and miss the next, so a reading from your own gauge overrides it for that day.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        DatePicker("Date", selection: $gaugeDate, in: ...Date.now, displayedComponents: .date).fixedSize()
                        NumberField("Inches", optional: $gaugeInches, in: 0...30, prompt: "inches").frame(width: 80)
                            .labelsHidden().accessibilityLabel("Inches of rain")
                            .onSubmit(recordGauge)
                        Button("Record", action: recordGauge).disabled(gaugeInches == nil || (gaugeInches ?? 0) < 0)
                            .help("Replaces any reading already saved for that day")
                    }
                    if gauge.isEmpty { Text("No readings yet.").font(.callout).foregroundStyle(.secondary) }
                    ForEach(gauge.prefix(7)) { g in
                        HStack {
                            Text(g.date.formatted(date: .abbreviated, time: .omitted))
                            Spacer()
                            Text(g.inches.inches).monospacedDigit()
                            Button(role: .destructive) { context.delete(g); try? context.save() } label: { Label("Delete reading", systemImage: "trash") }
                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                                .help("Delete this reading")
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
        .toolbar {
            Button { Task { await weather.refresh(latitude: Home.latitude, longitude: Home.longitude) } } label: {
                Label("Refresh Weather", systemImage: "arrow.clockwise")
            }
            .help("Refresh weather")
            .disabled(weather.isLoading)
        }
    }

    private func recordGauge() {
        guard let inches = gaugeInches, inches >= 0 else { return }
        gauge.filter { Calendar.current.isDate($0.date, inSameDayAs: gaugeDate) }.forEach(context.delete)
        context.insert(RainGaugeReading(date: gaugeDate, inches: inches))
        try? context.save()
        gaugeInches = nil
    }
}

struct BedWaterCard: View {
    @Environment(\.modelContext) private var context
    let bed: GardenBed
    let status: BedWaterStatus
    @State private var custom: Double?

    var body: some View {
        Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(bed.name).font(.headline)
                    Text(status.cropNames.isEmpty ? "No active crops" : status.cropNames.joined(separator: ", ")).font(.callout).foregroundStyle(.secondary)
                    Label(status.recommendation, systemImage: status.action.symbol).font(.callout.weight(.semibold)).foregroundStyle(status.action.color)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Gauge(value: status.percentFull) {
                        Text("Soil water")
                    } currentValueLabel: {
                        Text("\(Int(status.percentFull * 100))%")
                    }
                    .gaugeStyle(.accessoryCircularCapacity).tint(status.action.color)
                    .accessibilityValue("\(Int(status.percentFull * 100)) percent full")
                    Text("Roots reach \(Int(status.rootDepthIn))\" · soil holds \(status.availableWaterIn.inches)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            if !status.cropNames.isEmpty {
                HStack(spacing: 20) {
                    LabeledContent("Crops used", value: status.last7NeedIn.inches)
                    LabeledContent("Rain", value: status.last7RainIn.inches)
                    LabeledContent("You watered", value: status.last7IrrigationIn.inches)
                    LabeledContent("Share of a lawn's thirst", value: "\(Int((status.kc * 100).rounded()))%")
                        .help("How much water these crops use compared with a well-watered lawn. It grows as the plants do.")
                    Text("last 7 days").foregroundStyle(.tertiary)
                }
                .font(.caption).fixedSize()
            }
            HStack {
                Text("Log watering").font(.callout)
                ForEach([0.25, 0.5, 0.75, 1.0], id: \.self) { v in
                    Button(v.inches) { log(v) }.help("Log \(v.inches) of water on \(bed.name)")
                }
                NumberField("Other amount", optional: $custom, in: 0...10, prompt: "other").frame(width: 64)
                    .labelsHidden().accessibilityLabel("Other amount in inches")
                    .onSubmit { if let c = custom, c > 0 { log(c); custom = nil } }
                Button("Add") { if let c = custom { log(c); custom = nil } }.disabled((custom ?? 0) <= 0)
                Spacer()
                Text("1\" on this bed ≈ \(Int(bed.areaSqFt * 0.623)) gal").font(.caption).foregroundStyle(.secondary)
            }
            .controlSize(.small)
        }
    }

    private func log(_ inches: Double) {
        context.insert(WaterLog(inches: inches, bed: bed))
        try? context.save()
    }
}
