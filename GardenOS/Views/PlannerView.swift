import SwiftUI
import SwiftData

struct PlannerView: View {
    @Environment(WeatherService.self) private var weather
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var seeds: [SeedPacket]
    @Query private var obstructions: [Obstruction]
    @State private var tab = 0
    @State private var planDate = Date()
    @State private var onlyMySeeds = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("Recommendations").tag(0)
                Text("12-month calendar").tag(1)
            }
            .pickerStyle(.segmented).frame(width: 340).padding()
            if tab == 0 { recommendations } else { YearCalendar(seeds: seeds) }
        }
        .navigationTitle("What to Plant")
    }

    private var recommendations: some View {
        let recs = RecommendationEngine.recommendations(date: planDate, beds: beds, seeds: seeds, frame: Home.frame,
                                                        casters: obstructions.map { ShadeCaster($0, frame: Home.frame) }, weather: weather)
            .filter { !onlyMySeeds || !$0.seeds.isEmpty }
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    DatePicker("Planning for", selection: $planDate, displayedComponents: .date).frame(width: 240)
                    Toggle("Only seeds I have", isOn: $onlyMySeeds)
                    Spacer()
                    Text("Sources: UF/IFAS Central FL calendar · Old Farmer's Almanac (Orlando) · Almanac moon signs")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if beds.isEmpty {
                    Text("Tip: add beds on the Sun Map to get a best-location pick for each crop.").foregroundStyle(.orange)
                }
                ForEach(recs) { r in RecommendationRow(rec: r) }
                if recs.isEmpty { EmptyHint(title: "Nothing in window", symbol: "calendar", message: "Try another date.") }
            }
            .padding()
        }
    }
}

struct RecommendationRow: View {
    let rec: PlantingRecommendation

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(rec.crop.name).font(.title3.bold())
                Text(rec.crop.method.rawValue).foregroundStyle(.secondary)
                if rec.ufInWindow { Badge(text: "UF/IFAS window", color: .blue) }
                if rec.almanacInWindow { Badge(text: "Almanac window", color: .purple) }
                Spacer()
                Text("\(rec.crop.daysToMaturity.lowerBound)–\(rec.crop.daysToMaturity.upperBound) days · \(rec.crop.spacingIn)\" spacing")
                    .foregroundStyle(.secondary)
            }
            Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 6) {
                GridRow {
                    Text("Central FL months").foregroundStyle(.secondary)
                    Text(rec.crop.plantMonthsText)
                }
                if let a = rec.almanacWindowText {
                    GridRow {
                        Text("Almanac spring").foregroundStyle(.secondary)
                        VStack(alignment: .leading) {
                            Text(a)
                            if let u = rec.almanacUpcoming { Text(u).font(.caption).foregroundStyle(.purple) }
                        }
                    }
                }
                GridRow {
                    Text("Moon dates").foregroundStyle(.secondary)
                    Text(rec.moonDates.isEmpty ? "—" : rec.moonDates.map(MoonCalculator.format).joined(separator: ", ") + "  (\(rec.crop.moonGroup.rawValue.lowercased()))")
                }
                GridRow {
                    Text("Your seed").foregroundStyle(.secondary)
                    if rec.seeds.isEmpty {
                        Text("None in vault").foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading) {
                            ForEach(rec.seeds) { s in
                                HStack {
                                    Text("\(s.variety.isEmpty ? s.displayName : s.variety): \(s.quantity.formatted()) \(s.unit.label), \(s.packedForYear)")
                                    Badge(text: s.viability.rawValue, color: s.viability.swiftColor)
                                }
                            }
                        }
                    }
                }
                GridRow {
                    Text("Best location").foregroundStyle(.secondary)
                    if rec.bestBeds.isEmpty {
                        Text("Needs \(Int(rec.crop.minSunHours))+ h direct sun (ideal \(Int(rec.crop.idealSunHours)) h). Use Sun Map → Best spots.")
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(rec.bestBeds) { b in
                                Text("**\(b.bedName)**: \(b.reasons.joined(separator: " · "))").font(.callout)
                            }
                        }
                    }
                }
            }
            if !rec.cautions.isEmpty {
                Bullets(items: rec.cautions, symbol: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
            }
            Text(rec.crop.tip).font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct YearCalendar: View {
    let seeds: [SeedPacket]
    private let months = Calendar.current.veryShortMonthSymbols
    private var current: Int { Calendar.current.component(.month, from: .now) }

    var body: some View {
        ScrollView {
            Grid(alignment: .leading, horizontalSpacing: 2, verticalSpacing: 2) {
                GridRow {
                    Text("Crop").bold().frame(width: 200, alignment: .leading)
                    ForEach(1...12, id: \.self) { m in
                        Text(months[m - 1]).bold().frame(width: 34)
                            .foregroundStyle(m == current ? Color.accentColor : .primary)
                    }
                    Text("Almanac spring dates").bold()
                }
                ForEach(CropDatabase.sorted) { c in
                    GridRow {
                        HStack {
                            Text(c.name)
                            if seeds.contains(where: { $0.cropID == c.id && $0.quantity > 0 }) {
                                Image(systemName: "archivebox.fill").foregroundStyle(.green).help("In your seed vault")
                            }
                        }
                        .frame(width: 200, alignment: .leading)
                        ForEach(1...12, id: \.self) { m in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(c.plantMonths.contains(m) ? seasonColor(c.season) : Color.gray.opacity(0.12))
                                .overlay(m == current ? RoundedRectangle(cornerRadius: 3).stroke(Color.accentColor, lineWidth: 2) : nil)
                                .frame(width: 34, height: 18)
                        }
                        Text(almanacText(c)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
            HStack(spacing: 16) {
                Label("Cool season", systemImage: "square.fill").foregroundStyle(seasonColor(.cool))
                Label("Warm season", systemImage: "square.fill").foregroundStyle(seasonColor(.warm))
                Label("Summer / tropical", systemImage: "square.fill").foregroundStyle(seasonColor(.hot))
            }
            .font(.caption).padding(.bottom)
        }
    }

    private func seasonColor(_ s: CropSeason) -> Color {
        switch s { case .cool: .teal; case .warm: .orange; case .hot: .red }
    }

    private func almanacText(_ c: Crop) -> String {
        guard let w = AlmanacData.springWindows[c.id] else { return "" }
        return [w.startIndoors.map { "Indoors \($0.text)" }, w.transplant.map { "Transplant \($0.text)" }, w.directSow.map { "Sow \($0.text)" }]
            .compactMap { $0 }.joined(separator: " · ")
    }
}
