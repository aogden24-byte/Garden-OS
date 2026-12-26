import SwiftUI
import SwiftData

struct DashboardView: View {
    @Binding var selection: AppSection?
    @Environment(WeatherService.self) private var weather
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var seeds: [SeedPacket]
    @Query private var obstructions: [Obstruction]
    @Query private var plants: [YardPlant]
    @Query private var gauge: [RainGaugeReading]
    @Query private var plantings: [Planting]
    @AppStorage("homeAddress") private var address = Home.defaultAddress
    @AppStorage("almanacNotes") private var almanacNotes = ""

    private var month: Int { Calendar.current.component(.month, from: .now) }
    private var moon: MoonState { MoonCalculator.state(at: .now) }

    private var waterStatuses: [BedWaterStatus] {
        beds.filter { !$0.isTower }.map { WaterBalance.status(for: $0, weather: weather.days, gaugeReadings: gauge) }.filter { $0.action != .noCrops }
    }

    var body: some View {
        let statuses = waterStatuses
        Page {
            header
            SetupBanner(selection: $selection)
            if !weather.alerts.isEmpty {
                Card("Alerts", symbol: "exclamationmark.triangle.fill", tint: .orange) {
                    Bullets(items: weather.alerts)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12)], spacing: 12) { tiles(statuses) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: Theme.gap, alignment: .top)], spacing: Theme.gap) {
                NextActionsCard(selection: $selection)
                weatherCard
                waterCard(statuses)
                plantNowCard
                moonCard
                almanacCard
                pestsCard
                seasonCard
            }
        }
        .toolbar {
            Button {
                Task { await weather.refresh(latitude: Home.latitude, longitude: Home.longitude) }
            } label: { Label("Refresh Weather", systemImage: "arrow.clockwise") }
                .help("Refresh weather (⌘R)")
                .disabled(weather.isLoading)
        }
    }

    private var header: some View {
        let s = SolarCalculator.summary(date: .now, latitude: Home.latitude, longitude: Home.longitude)
        return VStack(alignment: .leading, spacing: 6) {
            PageHeader(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
            HStack(spacing: 16) {
                Label(address, systemImage: "mappin.and.ellipse")
                Label("Central Florida planting calendar", systemImage: "calendar")
                if let r = s.sunrise, let st = s.sunset {
                    Label("\(r.formatted(date: .omitted, time: .shortened)) – \(st.formatted(date: .omitted, time: .shortened))", systemImage: "sunrise")
                }
            }
            .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            if let e = weather.error { Label(e, systemImage: "wifi.exclamationmark").font(.caption).foregroundStyle(.orange) }
        }
    }

    @ViewBuilder private func tiles(_ statuses: [BedWaterStatus]) -> some View {
        let s = SolarCalculator.summary(date: .now, latitude: Home.latitude, longitude: Home.longitude)
        if let t = weather.today {
            StatTile(title: "Today", value: "\(Int(t.highF.rounded()))° / \(Int(t.lowF.rounded()))°",
                     caption: t.rainIn > 0.01 ? "\(t.rainIn.inches) of rain" : (t.rainChance.map { "\(Int($0))% chance of rain" } ?? "No rain"),
                     symbol: t.conditionSymbol)
        } else {
            StatTile(title: "Today", value: "—", caption: weather.isLoading ? "Loading weather…" : "No weather data yet", symbol: "cloud.sun")
        }
        StatTile(title: "Rain, last 7 days", value: weather.rain(lastDays: 7).inches,
                 caption: "\(weather.rain(lastDays: 21).inches) over 21 days", symbol: "cloud.rain")
        let thirsty = statuses.filter { $0.action == .waterNow || $0.action == .waterSoon }.count
        StatTile(title: "Watering", value: statuses.isEmpty ? "—" : thirsty == 0 ? "All good" : "\(thirsty) bed\(thirsty == 1 ? "" : "s")",
                 caption: statuses.isEmpty ? "Add beds and plantings" : thirsty == 0 ? "No bed needs water today" : "need\(thirsty == 1 ? "s" : "") water",
                 symbol: "drop", tint: statuses.isEmpty ? .primary : thirsty == 0 ? .green : .orange)
        StatTile(title: "Daylight", value: "\(s.daylightHours.oneDecimal) h", caption: "Sun peaks \(Int(s.maxElevation))° above the horizon", symbol: "sun.max")
        StatTile(title: "Moon", value: moon.phaseName, caption: "In \(moon.sign.name), a \(moon.sign.fertility.rawValue.lowercased()) sign", symbol: moon.symbol)
    }

    private var weatherCard: some View {
        Card("Forecast", symbol: "cloud.sun.fill", tint: .blue) {
            let today = Calendar.current.startOfDay(for: .now)
            let upcoming = weather.days.filter { $0.date >= today }.prefix(5)
            if upcoming.isEmpty {
                Text(weather.isLoading ? "Loading…" : "No weather data yet.").foregroundStyle(.secondary)
            } else {
                HStack(spacing: 0) {
                    ForEach(upcoming) { d in
                        VStack(spacing: 5) {
                            Text(Calendar.current.isDateInToday(d.date) ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated)))
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            WeatherIcon(symbol: d.conditionSymbol).font(.title2).frame(height: 26)
                            Text("\(Int(d.highF.rounded()))°").font(.callout.weight(.medium)).monospacedDigit()
                            Text("\(Int(d.lowF.rounded()))°").font(.callout).monospacedDigit().foregroundStyle(.secondary)
                            Text(d.rainIn > 0.01 ? d.rainIn.inches : " ").font(.caption2).foregroundStyle(.blue)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
                if let u = weather.lastUpdated {
                    Text("Updated \(u.formatted(date: .omitted, time: .shortened)) · \(weather.fromStation ? "your weather station" : "Open-Meteo")")
                        .font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func waterCard(_ statuses: [BedWaterStatus]) -> some View {
        Card("Watering", symbol: "drop.fill", tint: .blue) {
            if statuses.isEmpty {
                Text("Add beds and what's planted in them to get watering advice for each bed.").foregroundStyle(.secondary)
            } else {
                ForEach(statuses) { s in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: s.action.symbol).foregroundStyle(s.action.color).frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.bedName).fontWeight(.medium)
                            Text(s.recommendation).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Text("\(Int(s.percentFull * 100))%").font(.callout).monospacedDigit().foregroundStyle(.secondary)
                            .help("How full the soil's water reserve is")
                    }
                }
            }
            LinkButton("Open Water") { selection = .water }
        }
    }

    private var plantNowCard: some View {
        Card("Plant now", symbol: "leaf.fill", tint: .green) {
            let recs = RecommendationEngine.recommendations(date: .now, beds: beds, seeds: seeds, frame: Home.frame,
                                                            casters: ShadeCaster.all(obstructions, plants, frame: Home.frame), weather: weather)
            if recs.isEmpty { Text("Nothing is in its planting window today.").foregroundStyle(.secondary) }
            ForEach(recs.prefix(7)) { r in
                HStack {
                    Text(r.crop.name).fontWeight(.medium)
                    if !r.seeds.isEmpty { Badge(text: "Have seed", color: .green) }
                    if r.almanacInWindow { Badge(text: "Almanac", color: .purple) }
                    TraitTags(traits: .of(r.crop), compact: true)
                    Spacer()
                    if let b = r.bestBeds.first { Text(b.bedName).foregroundStyle(.secondary).lineLimit(1) }
                }
                .font(.callout)
            }
            LinkButton("Open What to Plant") { selection = .planner }
        }
    }

    private var moonCard: some View {
        Card("Moon timing", symbol: "moon.stars.fill", tint: .indigo) {
            HStack(spacing: 14) {
                Image(systemName: moon.symbol).font(.system(size: 38)).foregroundStyle(.secondary)
                VStack(alignment: .leading) {
                    Text(moon.phaseName).font(.title3.weight(.semibold))
                    Text("Moon in \(moon.sign.name), \(moon.sign.fertility.rawValue.lowercased()) sign · \(Int(moon.illumination * 100))% lit")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Divider()
            ForEach(AlmanacActivity.allCases) { a in
                let today = a.isFavorable(moon)
                let next = MoonCalculator.favorableRanges(a, days: 30).first
                HStack {
                    Image(systemName: a.symbol).frame(width: 18).foregroundStyle(.secondary)
                    Text(a.rawValue)
                    Spacer()
                    if today {
                        Label("Today", systemImage: "checkmark").foregroundStyle(.green).fontWeight(.medium)
                    } else {
                        Text(next.map { MoonCalculator.format($0) } ?? "—").foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
            }
            LinkButton("Open Almanac") { selection = .almanac }
        }
    }

    private var almanacCard: some View {
        Card("Almanac forecast", symbol: "book.closed.fill", tint: .brown) {
            let upcoming = AlmanacData.forecast.filter { $0.end >= Calendar.current.startOfDay(for: .now) }.prefix(4)
            if upcoming.isEmpty {
                if almanacNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("The built-in Almanac forecast has run out. Paste the new one under Plant → Almanac → My Almanac Notes and it will show here.").foregroundStyle(.secondary)
                } else {
                    Text("From your Almanac notes").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(almanacNotes).font(.callout).lineLimit(8).fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(Array(upcoming)) { f in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(f.start.formatted(.dateTime.month().day()))–\(f.end.formatted(.dateTime.month().day()))").font(.callout.weight(.medium))
                    Text(f.summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            LabeledContent("Average last spring frost", value: AlmanacData.lastSpringFrost.text).font(.callout)
            LabeledContent("Average first fall frost", value: AlmanacData.firstFallFrost.text).font(.callout)
        }
    }

    private var pestsCard: some View {
        Card("Pest pressure this month", symbol: "ant.fill", tint: .red) {
            let active = PestDatabase.active(month: month).filter { $0.kind != .beneficial }
            let growing = Set(plantings.filter(\.isActive).map(\.cropID))
            let relevant = active.filter { p in growing.isEmpty || p.crops.contains { growing.contains($0.id) } }
            Text((relevant.isEmpty ? active : relevant).prefix(8).map(\.name).joined(separator: " · ")).font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Text("Rats and squirrels are worst as fruit ripens, so keep netting and traps ready all year.").font(.caption).foregroundStyle(.secondary)
            LinkButton("Open Pests") { selection = .pests }
        }
    }

    private var seasonCard: some View {
        Card("Season output", symbol: "chart.bar.fill", tint: .green) {
            let year = Calendar.current.component(.year, from: .now)
            let thisYear = plantings.filter { Calendar.current.component(.year, from: $0.datePlanted) >= year - 1 }
            let total = thisYear.reduce(0) { $0 + $1.yieldLbs }
            LabeledContent("Active plantings", value: "\(plantings.filter(\.isActive).count)").font(.callout)
            LabeledContent("Harvested since last year", value: "\(total.oneDecimal) lb ≈ \(thisYear.reduce(0) { $0 + Finance.value(of: $1) }.currency)").font(.callout)
            let upcoming = plantings.filter(\.isActive).compactMap { p in p.expectedHarvest.map { (p, $0) } }
                .filter { $0.1 > .now }.sorted { $0.1 < $1.1 }.prefix(3)
            if !upcoming.isEmpty { Divider() }
            ForEach(Array(upcoming), id: \.0.persistentModelID) { p, d in
                LabeledContent("\(p.crop?.name ?? p.cropID) (\(p.bed?.name ?? "no bed"))", value: "first harvest ≈ \(d.formatted(.dateTime.month().day()))").font(.callout)
            }
            LinkButton("Open Money") { selection = .finance }
        }
    }
}

struct SetupBanner: View {
    @Binding var selection: AppSection?
    @Environment(AppState.self) private var app
    private var q = ActionQueries()

    init(selection: Binding<AppSection?>) { _selection = selection }

    var body: some View {
        let steps = SetupProgress.steps(q.inputs)
        let done = steps.filter(\.done).count
        if done < steps.count {
            HStack(spacing: 14) {
                Gauge(value: Double(done), in: 0...Double(steps.count)) { EmptyView() }
                    .gaugeStyle(.accessoryCircularCapacity).tint(.accentColor).scaleEffect(0.8).frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Setup: \(done) of \(steps.count) steps done").font(.headline)
                    Text("Next: \(steps.first { !$0.done }?.title ?? ""). Your answers make the advice specific to your yard.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("See All Steps") { selection = .setup }
                Button("Continue Setup") { app.openSetup(at: steps.first { !$0.done }?.step.rawValue ?? 0) }.buttonStyle(.borderedProminent)
            }
            .padding(14)
            .background(Color.accentColor.opacity(0.10), in: Theme.shape)
            .overlay(Theme.shape.strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 0.5))
        }
    }
}
