import SwiftUI
import SwiftData

struct PlannerView: View {
    @Environment(WeatherService.self) private var weather
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var seeds: [SeedPacket]
    @Query private var obstructions: [Obstruction]
    @Query private var plants: [YardPlant]
    @State private var planDate = Date()
    @State private var onlyMySeeds = false

    var body: some View { recommendations }

    private var recommendations: some View {
        let recs = RecommendationEngine.recommendations(date: planDate, beds: beds, seeds: seeds, frame: Home.frame,
                                                        casters: ShadeCaster.all(obstructions, plants, frame: Home.frame), weather: weather)
            .filter { !onlyMySeeds || !$0.seeds.isEmpty }
        return Page {
            PageHeader("What to Plant", subtitle: "Crops in their planting window, best fits first. Each one names the best bed for it.") {
                DatePicker("Planning for", selection: $planDate, displayedComponents: .date).fixedSize()
                    .help("See what could be planted on another date")
                Toggle("Only Seeds I Have", isOn: $onlyMySeeds).toggleStyle(.switch).controlSize(.small)
            }
            if beds.isEmpty {
                Label("Add your beds under Yard → Beds and each crop will name the best bed for it.", systemImage: "lightbulb")
                    .foregroundStyle(.secondary)
            }
            ForEach(recs) { r in RecommendationRow(rec: r) }
            if recs.isEmpty {
                EmptyHint(title: "Nothing to plant on this date", symbol: "calendar",
                          message: onlyMySeeds ? "None of the seeds you have can be planted on this date. Turn off Only Seeds I Have, or pick another date." : "Pick another date.")
            }
            Text("Sources: the University of Florida's planting calendar for Central Florida, the Old Farmer's Almanac for Orlando, and the Almanac's Moon tradition.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// The 12-month view of every crop's planting window.
struct PlantingCalendarView: View {
    @Query private var seeds: [SeedPacket]

    var body: some View {
        Page {
            PageHeader("Planting Calendar", subtitle: "The months each crop can be planted in Central Florida. A filled box is a planting month, and the outlined column is this month.")
            Card { ScrollView(.horizontal) { YearCalendar(seeds: seeds) } }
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
                if rec.ufInWindow { Badge(text: "Univ. of Florida window", color: .blue) }
                if rec.almanacInWindow { Badge(text: "Almanac window", color: .purple) }
                Spacer()
                Text("\(rec.crop.daysToMaturity.lowerBound)–\(rec.crop.daysToMaturity.upperBound) days · \(rec.crop.spacingIn)\" spacing")
                    .foregroundStyle(.secondary)
            }
            TraitTags(traits: .of(rec.crop))
            Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 6) {
                GridRow {
                    Text("Plant in Central Florida").foregroundStyle(.secondary)
                    Text(rec.crop.plantMonthsText)
                }
                if let a = rec.almanacWindowText {
                    GridRow {
                        Text("Almanac spring dates").foregroundStyle(.secondary)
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
                        Text("None in your Seed Vault").foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading) {
                            ForEach(rec.seeds) { s in
                                HStack {
                                    Text("\(s.variety.isEmpty ? s.displayName : s.variety): \(s.unit.amount(s.quantity)), packed \(String(s.packedForYear))")
                                    Badge(text: s.viability.rawValue, color: s.viability.swiftColor)
                                }
                            }
                        }
                    }
                }
                GridRow {
                    Text("Best bed").foregroundStyle(.secondary)
                    if rec.bestBeds.isEmpty {
                        Text("Needs at least \(Int(rec.crop.minSunHours)) hours of direct sun, and does best with \(Int(rec.crop.idealSunHours)). On the Sun Map, choose this crop under Best Spots to find a place for it.")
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
                Bullets(items: rec.cautions, symbol: "exclamationmark.triangle.fill", tint: .orange).font(.callout)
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
        VStack(alignment: .leading, spacing: 14) {
            Grid(alignment: .leading, horizontalSpacing: 2, verticalSpacing: 3) {
                GridRow {
                    Text("Crop").bold().frame(width: 200, alignment: .leading)
                    ForEach(1...12, id: \.self) { m in
                        Text(months[m - 1]).bold().frame(width: 34)
                            .foregroundStyle(m == current ? Color.accentColor : .primary)
                    }
                    Text("Almanac spring dates").bold().padding(.leading, 12)
                }
                ForEach(groups, id: \.title) { group in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3).fill(seasonColor(group.season)).frame(width: 14, height: 10).accessibilityHidden(true)
                        Text(group.title).font(.headline)
                    }
                    .padding(.top, 10).padding(.bottom, 2)
                    ForEach(group.crops) { c in
                        GridRow {
                            HStack {
                                Text(c.name)
                                if seeds.contains(where: { $0.cropID == c.id && $0.quantity > 0 }) {
                                    Image(systemName: "archivebox.fill").foregroundStyle(.green)
                                        .help("In your Seed Vault").accessibilityLabel("In your Seed Vault")
                                }
                                TraitTags(traits: .of(c), compact: true)
                            }
                            .frame(width: 200, alignment: .leading)
                            ForEach(1...12, id: \.self) { m in
                                let on = c.plantMonths.contains(m)
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(on ? seasonColor(c.season) : Color.primary.opacity(0.06))
                                    .overlay(m == current ? RoundedRectangle(cornerRadius: 3).stroke(Color.accentColor, lineWidth: 2) : nil)
                                    .frame(width: 34, height: 18)
                                    .help(on ? "Plant \(c.name) in \(fullMonths[m - 1])" : "\(fullMonths[m - 1]) is outside the planting window for \(c.name)")
                                    .accessibilityHidden(true)
                            }
                            Text(almanacText(c)).font(.caption).foregroundStyle(.secondary).padding(.leading, 12)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(c.name): plant in \(c.plantMonthsText)")
                    }
                }
            }
            Label("A box marks crops you have seed for.", systemImage: "archivebox.fill").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var fullMonths: [String] { Calendar.current.monthSymbols }

    private var groups: [(title: String, season: CropSeason, crops: [Crop])] {
        [("Cool season", CropSeason.cool), ("Warm season", .warm), ("Summer and tropical", .hot)]
            .map { title, season in (title, season, CropDatabase.sorted.filter { $0.season == season }) }
            .filter { !$0.2.isEmpty }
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
