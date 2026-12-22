import SwiftUI
import SwiftData

struct PestView: View {
    @Query private var plantings: [Planting]
    @State private var tab = 0
    @State private var selectedPest: String?
    @State private var onlyMine = false

    private var month: Int { Calendar.current.component(.month, from: .now) }
    private var growing: Set<String> { Set(plantings.filter(\.isActive).map(\.cropID)) }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("Insects & disease").tag(0)
                Text("Rodents & wildlife").tag(1)
                Text("Spray safety").tag(2)
            }
            .pickerStyle(.segmented).frame(width: 460).padding()
            switch tab {
            case 0: pests
            case 1: critters
            default: safety
            }
        }
        .navigationTitle("Pests & Rodents")
    }

    private var pests: some View {
        let list = PestDatabase.all
            .filter { !onlyMine || $0.crops.contains { growing.contains($0.id) } }
            .sorted { ($0.peakMonths.contains(month) ? 0 : 1, $0.name) < ($1.peakMonths.contains(month) ? 0 : 1, $1.name) }
        return HSplitView {
            List(selection: $selectedPest) {
                Toggle("Only pests of crops I'm growing", isOn: $onlyMine)
                ForEach(list) { p in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(p.name)
                            Text(p.kind.rawValue).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if p.peakMonths.contains(month) { Badge(text: "Peak now", color: .red) }
                    }
                    .tag(p.id)
                }
            }
            .frame(minWidth: 260, maxWidth: 340)
            Group {
                if let id = selectedPest, let p = PestDatabase.pest(id) { PestDetail(pest: p) }
                else { EmptyHint(title: "Integrated pest management", symbol: "ant", message: "Start with prevention and mechanical controls, then biological ones, and spray only as a last resort. Pests at peak this month are listed first.") }
            }
            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var critters: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), alignment: .top)], spacing: 14) {
                ForEach(PestDatabase.critters) { c in
                    Card(c.name, symbol: "pawprint.fill") {
                        Text("**Goes after:** \(c.targets)").font(.callout)
                        Text("**Signs:** \(c.signs)").font(.callout).foregroundStyle(.secondary)
                        group("Exclude", c.exclusion, "shield.fill")
                        group("Habitat", c.habitat, "leaf")
                        group("Control", c.control, "scope")
                        group("Avoid", c.avoid, "xmark.octagon.fill").foregroundStyle(.red)
                    }
                }
            }
            .padding()
        }
    }

    private var safety: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Card("Before any spray", symbol: "exclamationmark.shield.fill") { Bullets(items: PestDatabase.sprayRules) }
                Card("Decision ladder", symbol: "stairs") {
                    Bullets(items: [
                        "1. Identify the pest. Many insects are beneficial. Photograph it and ask UF/IFAS Orange County Extension (407-254-9200) or a Master Gardener.",
                        "2. Set a threshold. A few holes don't cut yield. Act when damage threatens the harvest.",
                        "3. Use cultural and mechanical controls first: row cover, hand-picking, water sprays, sanitation.",
                        "4. Then biological controls: encourage or buy predators, Bt for caterpillars.",
                        "5. Then the least-toxic sprays: soap, oil, kaolin, spinosad, copper.",
                        "6. Conventional pesticides last, spot-treating, with the label in hand.",
                    ])
                }
                Card("A Florida pest-prevention calendar", symbol: "calendar") {
                    Bullets(items: [
                        "June–August: solarize empty beds (clear plastic, 6 weeks) against nematodes, weeds, and soil disease. Or plant a sunn hemp cover crop.",
                        "August–September: row-cover new brassica transplants right away against loopers and diamondback moth.",
                        "October–March: scout aphids and whiteflies weekly on leaf undersides.",
                        "February–March: get cucurbits in early to beat pickleworm. Plant a sunflower trap row for stink bugs.",
                        "Year-round: two-step fire ant baiting in spring and fall, and pick up fallen fruit to deny roof rats food.",
                    ])
                }
            }
            .padding()
        }
    }

    private func group(_ title: String, _ items: [String], _ symbol: String) -> some View {
        Group {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Label(title, systemImage: symbol).font(.subheadline.bold())
                    Bullets(items: items).font(.callout)
                }
            }
        }
    }
}

struct PestDetail: View {
    let pest: Pest

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(pest.name).font(.title.bold())
                HStack {
                    Badge(text: pest.kind.rawValue)
                    Text("Peak in Central FL: \(CropDatabase.monthRangesText(pest.peakMonths))").foregroundStyle(.secondary)
                }
                Text("**Affects:** \(pest.crops.map(\.name).joined(separator: ", "))")
                Card("Signs", symbol: "eye") { Text(pest.signs) }
                ladder("1 · Prevention", pest.prevention, "shield")
                ladder("2 · Mechanical", pest.mechanical, "hand.raised")
                ladder("3 · Biological", pest.biological, "ladybug")
                if !pest.organic.isEmpty {
                    Card("4 · Least-toxic sprays (mostly OMRI-listed)", symbol: "drop") {
                        ForEach(pest.organic, id: \.self) { s in Text("**\(s.product)**: \(s.note)").font(.callout) }
                    }
                }
                if !pest.conventional.isEmpty {
                    Card("5 · Conventional (last resort)", symbol: "exclamationmark.triangle") {
                        ForEach(pest.conventional, id: \.self) { s in Text("**\(s.product)**: \(s.note)").font(.callout) }
                        Text("Read the label for crop, rate, and pre-harvest interval. Spray at dusk, away from blooms.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
        }
    }

    private func ladder(_ title: String, _ items: [String], _ symbol: String) -> some View {
        Group {
            if !items.isEmpty { Card(title, symbol: symbol) { Bullets(items: items).font(.callout) } }
        }
    }
}
