import SwiftUI
import SwiftData
import Charts

struct WaterView: View {
    @Environment(\.modelContext) private var context
    @Environment(WeatherService.self) private var weather
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query(sort: \RainGaugeReading.date, order: .reverse) private var gauge: [RainGaugeReading]
    @Query(sort: \WaterLine.name) private var lines: [WaterLine]
    @Query private var plants: [YardPlant]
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

                WaterScheduleCard(plans: WaterSchedule.plan(lines: lines, beds: beds, plants: plants, weather: weather.days, gauge: gauge), beds: beds)

                if beds.contains(where: \.isTower) {
                    Text("Planter towers").font(.title2.weight(.semibold)).padding(.top, 4).accessibilityAddTraits(.isHeader)
                    ForEach(beds.filter(\.isTower)) { bed in Card { TowerWaterCard(bed: bed, weather: weather.days) } }
                }
                Text("Beds").font(.title2.weight(.semibold)).padding(.top, 4).accessibilityAddTraits(.isHeader)
                if beds.isEmpty {
                    Text("Add a bed under Yard → Beds to track its water.").foregroundStyle(.secondary)
                }
                ForEach(beds.filter { !$0.isTower }) { bed in BedWaterCard(bed: bed, status: WaterBalance.status(for: bed, weather: weather.days, gaugeReadings: gauge)) }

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
        #if DEBUG
        .task {
            // `-uiSeedSchedule YES` lays a sample mister line over the beds, a kale planting and the first tree or shrub, so the
            // schedule has something to work out. Only ever on the throwaway copy that `-uiSnapshots` works on.
            // `-uiTower YES` adds a sample planter tower (throwaway copy only).
            if UserDefaults.standard.bool(forKey: "uiTower"), UISnapshots.requested, !beds.contains(where: \.isTower) {
                let c = Home.frame.toCoord(SIMD2(14, -9))
                _ = GardenBed.sampleTower(in: context, at: (c.latitude, c.longitude))
            }
            guard UserDefaults.standard.bool(forKey: "uiSeedSchedule"), UISnapshots.requested, lines.isEmpty else { return }
            let l = WaterLine(name: "Side-yard misters", kind: .mister, valveEntity: "switch.mist_control",
                              points: [Home.frame.toCoord(SIMD2(9.5, 1)), Home.frame.toCoord(SIMD2(12.5, 13))], ratePerHour: 0.3)
            context.insert(l)
            for b in beds.prefix(2) { b.waterSwitch = l.valveEntity; b.applicationRateInPerHr = l.ratePerHour }
            if let b = beds.first { context.insert(Planting(cropID: "kale", datePlanted: .now.addingTimeInterval(-40 * 86400), quantity: 6, bed: b)) }
            plants.first { $0.isActive }?.waterSwitch = l.valveEntity
            try? context.save()
        }
        #endif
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

/// The coming week's proposed runs for every water line, with a button to start the one that's due today.
struct WaterScheduleCard: View {
    @Environment(\.modelContext) private var context
    let plans: [WaterSchedule.LinePlan]
    let beds: [GardenBed]
    private var runner: WaterRunner { WaterRunner.shared }

    var body: some View {
        Card("Watering schedule", symbol: "calendar.badge.clock", tint: .cyan) {
            if plans.isEmpty {
                Text("No water lines yet. In the 3D Yard, choose Draw Water Line, click along your misters or drip line, then pick its valve and tick the beds and plants it waters. Garden OS will then work out when to run it and for how long.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Proposed runs for the next \(WaterSchedule.days) days, from how dry each bed is, the forecast, and how fast each line waters. Nothing runs by itself: press Run Now, or run it from the To-Do List.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(plans) { plan in
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(plan.line.name).font(.callout.weight(.semibold))
                        Text("\(plan.line.kind.label) · puts down \(plan.line.ratePerHour.inches) an hour").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if let ends = runner.endTime(for: plan.line.valveEntity) {
                            Label("Running until \(ends.formatted(date: .omitted, time: .shortened))", systemImage: "drop.fill").font(.callout).foregroundStyle(.cyan)
                            Button("Stop Now") { runner.stop(plan.line, beds: beds, context: context) }.controlSize(.small)
                        }
                    }
                    let waters = plan.bedNames + plan.plantNames
                    if !waters.isEmpty {
                        Text("Waters \(waters.formatted(.list(type: .and)))").font(.caption).foregroundStyle(.secondary)
                    }
                    if let last = plan.line.lastRunAt {
                        Text("Last run \(last.formatted(.relative(presentation: .named)))" + (plan.line.lastRunMinutes.map { " for \(Int($0)) min" } ?? "")).font(.caption).foregroundStyle(.secondary)
                    }
                    if let note = plan.note {
                        Label(note, systemImage: plan.runs.isEmpty && !waters.isEmpty && !plan.line.valveEntity.isEmpty ? "checkmark.circle" : "info.circle")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(plan.runs) { run in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: run.isToday ? "drop.fill" : "drop").foregroundStyle(run.isToday ? Color.cyan : Color.secondary).frame(width: 18)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(run.whenText).fontWeight(run.isToday ? .semibold : .regular)
                                    Text(run.amountText).monospacedDigit().foregroundStyle(.secondary)
                                }
                                Text(run.why).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            if run.isToday, runner.endTime(for: plan.line.valveEntity) == nil {
                                Button { runner.noteRun(plan.line, minutes: run.minutes, beds: beds, context: context) } label: { Label("Run Now", systemImage: "play.fill") }
                                    .controlSize(.small)
                                    .disabled(!runner.canRun)
                                    .help(runner.canRun ? "Turns \(plan.line.valveEntity) on through Home Assistant, off again after \(run.minutes) minutes, and logs the water"
                                                        : "Connect to Home Assistant in Settings to run valves from here")
                            }
                        }
                        .font(.callout)
                    }
                }
            }
            if let e = runner.lastError { Text(e).font(.caption).foregroundStyle(.orange) }
        }
    }
}
