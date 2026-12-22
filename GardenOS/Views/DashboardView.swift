import SwiftUI
import SwiftData

struct DashboardView: View {
    @Binding var selection: AppSection?
    @Environment(WeatherService.self) private var weather
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var seeds: [SeedPacket]
    @Query private var obstructions: [Obstruction]
    @Query private var gauge: [RainGaugeReading]
    @Query private var plantings: [Planting]

    private var month: Int { Calendar.current.component(.month, from: .now) }
    private var moon: MoonState { MoonCalculator.state(at: .now) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                SetupBanner(selection: $selection)
                if !weather.alerts.isEmpty {
                    Card("Alerts", symbol: "exclamationmark.triangle.fill") {
                        Bullets(items: weather.alerts)
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 16, alignment: .top)], spacing: 16) {
                    NextActionsCard(selection: $selection)
                    weatherCard
                    waterCard
                    plantNowCard
                    moonCard
                    almanacCard
                    pestsCard
                    seasonCard
                }
            }
            .padding(20)
        }
        .navigationTitle("Today")
        .toolbar {
            Button {
                Task { await weather.refresh(latitude: Home.latitude, longitude: Home.longitude) }
            } label: { Label("Refresh weather", systemImage: "arrow.clockwise") }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Date.now.formatted(date: .complete, time: .omitted)).font(.largeTitle.bold())
            let s = SolarCalculator.summary(date: .now, latitude: Home.latitude, longitude: Home.longitude)
            HStack(spacing: 14) {
                Label(UserDefaults.standard.string(forKey: "homeAddress") ?? Home.defaultAddress, systemImage: "mappin.and.ellipse")
                if let r = s.sunrise, let st = s.sunset {
                    Label("\(r.formatted(date: .omitted, time: .shortened)) – \(st.formatted(date: .omitted, time: .shortened)) (\(s.daylightHours.oneDecimal) h)", systemImage: "sunrise.fill")
                }
                Label("USDA zone 9b–10a · Central Florida", systemImage: "thermometer.sun")
            }
            .foregroundStyle(.secondary)
            if let e = weather.error { Text(e).font(.caption).foregroundStyle(.orange) }
        }
    }

    private var weatherCard: some View {
        Card("Weather", symbol: "cloud.sun.fill") {
            if weather.days.isEmpty {
                Text(weather.isLoading ? "Loading…" : "No weather data yet.").foregroundStyle(.secondary)
            } else {
                HStack(spacing: 18) {
                    ForEach(weather.forecast.prefix(5)) { d in
                        VStack(spacing: 4) {
                            Text(d.date.formatted(.dateTime.weekday(.abbreviated))).font(.caption.bold())
                            Image(systemName: d.conditionSymbol).symbolRenderingMode(.multicolor).font(.title2)
                            Text("\(Int(d.highF))°/\(Int(d.lowF))°").font(.caption).monospacedDigit()
                            Text(d.rainIn > 0.01 ? d.rainIn.inches : "—").font(.caption2).foregroundStyle(.blue)
                        }
                    }
                }
                Divider()
                HStack {
                    LabeledContent("Rain, last 7 days", value: weather.rain(lastDays: 7).inches)
                    Spacer()
                    LabeledContent("Rain, last 21 days", value: weather.rain(lastDays: 21).inches)
                }
                .font(.callout)
            }
        }
    }

    private var waterCard: some View {
        Card("Water needs", symbol: "drop.fill") {
            let statuses = beds.map { WaterBalance.status(for: $0, weather: weather.days, gaugeReadings: gauge) }.filter { $0.action != .noCrops }
            if statuses.isEmpty {
                Text("Add beds and plantings to get per-bed watering advice.").foregroundStyle(.secondary)
            } else {
                ForEach(statuses) { s in
                    HStack(alignment: .top) {
                        Image(systemName: icon(s.action)).foregroundStyle(color(s.action))
                        VStack(alignment: .leading) {
                            Text(s.bedName).bold()
                            Text(s.recommendation).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Gauge(value: s.percentFull) { EmptyView() }
                            .gaugeStyle(.accessoryCircularCapacity).tint(color(s.action)).scaleEffect(0.6).frame(width: 34, height: 34)
                    }
                }
            }
            Button("Open water planner →") { selection = .water }.buttonStyle(.link)
        }
    }

    private var plantNowCard: some View {
        Card("Plant now", symbol: "leaf.fill") {
            let recs = RecommendationEngine.recommendations(date: .now, beds: beds, seeds: seeds, frame: Home.frame,
                                                            casters: obstructions.map { ShadeCaster($0, frame: Home.frame) }, weather: weather)
            ForEach(recs.prefix(7)) { r in
                HStack {
                    Text(r.crop.name).bold()
                    if !r.seeds.isEmpty { Badge(text: "In vault", color: .green) }
                    if r.almanacInWindow { Badge(text: "Almanac window", color: .purple) }
                    Spacer()
                    if let b = r.bestBeds.first { Text("→ \(b.bedName)").foregroundStyle(.secondary) }
                }
                .font(.callout)
            }
            Button("Full planting plan →") { selection = .planner }.buttonStyle(.link)
        }
    }

    private var moonCard: some View {
        Card("Moon & Almanac timing", symbol: "moon.stars.fill") {
            HStack(spacing: 14) {
                Image(systemName: moon.symbol).font(.system(size: 40))
                VStack(alignment: .leading) {
                    Text(moon.phaseName).font(.title3.bold())
                    Text("Moon in \(moon.sign.name) \(moon.sign.symbol), \(moon.sign.fertility.rawValue.lowercased()) sign · \(Int(moon.illumination * 100))% lit")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(AlmanacActivity.allCases) { a in
                let today = a.isFavorable(moon)
                let next = MoonCalculator.favorableRanges(a, days: 30).first
                HStack {
                    Image(systemName: a.symbol).frame(width: 18)
                    Text(a.rawValue)
                    Spacer()
                    Text(today ? "Today ✓" : next.map { MoonCalculator.format($0) } ?? "—")
                        .foregroundStyle(today ? .green : .secondary)
                }
                .font(.callout)
            }
        }
    }

    private var almanacCard: some View {
        Card("Almanac forecast", symbol: "book.closed.fill") {
            let upcoming = AlmanacData.forecast.filter { $0.end >= Calendar.current.startOfDay(for: .now) }.prefix(4)
            if upcoming.isEmpty {
                Text("The forecast data has expired. Update it in Almanac → My Almanac Notes.").foregroundStyle(.secondary)
            }
            ForEach(Array(upcoming)) { f in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(f.start.formatted(.dateTime.month().day()))–\(f.end.formatted(.dateTime.month().day())): \(f.summary)")
                    Text(f.source).font(.caption).foregroundStyle(.secondary)
                }
                .font(.callout)
            }
            LabeledContent("Avg last spring frost", value: AlmanacData.lastSpringFrost.text)
            LabeledContent("Avg first fall frost", value: AlmanacData.firstFallFrost.text)
        }
    }

    private var pestsCard: some View {
        Card("Pest pressure this month", symbol: "ant.fill") {
            let active = PestDatabase.active(month: month).filter { $0.kind != .beneficial }
            let growing = Set(plantings.filter(\.isActive).map(\.cropID))
            let relevant = active.filter { p in growing.isEmpty || p.crops.contains { growing.contains($0.id) } }
            Text((relevant.isEmpty ? active : relevant).prefix(8).map(\.name).joined(separator: " · ")).font(.callout)
            Text("Always rodent-proof: roof rats and squirrels peak as fruit ripens.").font(.caption).foregroundStyle(.secondary)
            Button("Scouting guide →") { selection = .pests }.buttonStyle(.link)
        }
    }

    private var seasonCard: some View {
        Card("Season output", symbol: "chart.bar.fill") {
            let year = Calendar.current.component(.year, from: .now)
            let thisYear = plantings.filter { Calendar.current.component(.year, from: $0.datePlanted) >= year - 1 }
            let total = thisYear.reduce(0) { $0 + $1.yieldLbs }
            LabeledContent("Active plantings", value: "\(plantings.filter(\.isActive).count)")
            LabeledContent("Harvested (since last year)", value: "\(total.oneDecimal) lb ≈ \(thisYear.reduce(0) { $0 + Finance.value(of: $1) }.currency)")
            let upcoming = plantings.filter(\.isActive).compactMap { p in p.expectedHarvest.map { (p, $0) } }
                .filter { $0.1 > .now }.sorted { $0.1 < $1.1 }.prefix(3)
            Button("Finances & ROI →") { selection = .finance }.buttonStyle(.link)
            ForEach(Array(upcoming), id: \.0.persistentModelID) { p, d in
                Text("\(p.crop?.name ?? p.cropID) (\(p.bed?.name ?? "—")): first harvest ≈ \(d.formatted(.dateTime.month().day()))").font(.callout)
            }
        }
    }

    private func icon(_ a: BedWaterStatus.Action) -> String {
        switch a {
        case .waterNow: "drop.fill"
        case .waterSoon: "drop.halffull"
        case .rainExpected: "cloud.rain.fill"
        case .ok: "checkmark.circle.fill"
        case .noCrops: "circle"
        }
    }

    private func color(_ a: BedWaterStatus.Action) -> Color {
        switch a {
        case .waterNow: .red
        case .waterSoon: .orange
        case .rainExpected: .blue
        case .ok: .green
        case .noCrops: .gray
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
                    .gaugeStyle(.accessoryCircularCapacity).frame(width: 44, height: 44)
                VStack(alignment: .leading) {
                    Text("Setup \(done) of \(steps.count) complete").bold()
                    Text("Next: \(steps.first { !$0.done }?.title ?? ""). Answers make the advice specific to your yard.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Continue setup") { app.openSetup(at: steps.first { !$0.done }?.step.rawValue ?? 0) }.buttonStyle(.borderedProminent)
                Button("Details") { selection = .setup }
            }
            .padding(12)
            .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}
