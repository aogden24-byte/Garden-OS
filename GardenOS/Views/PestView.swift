import SwiftUI
import SwiftData

struct PestView: View {
    enum Mode { case pests, critters, sprays }
    let mode: Mode
    @Environment(AppState.self) private var app
    @Query private var plantings: [Planting]
    @State private var selectedPest: String?
    /// The animal a search result pointed at, outlined so it stands out among the others.
    @State private var shownCritter: String?
    @State private var onlyMine = false

    private var month: Int { Calendar.current.component(.month, from: .now) }
    private var growing: Set<String> { Set(plantings.filter(\.isActive).map(\.cropID)) }

    var body: some View {
        switch mode {
        case .pests: pests
        case .critters: critters
        case .sprays: safety
        }
    }

    private var list: [Pest] {
        PestDatabase.all
            .filter { !onlyMine || $0.crops.contains { growing.contains($0.id) } }
            .sorted { ($0.peakMonths.contains(month) ? 0 : 1, $0.name) < ($1.peakMonths.contains(month) ? 0 : 1, $1.name) }
    }

    private var pests: some View {
        let list = list
        let now = list.filter { $0.peakMonths.contains(month) }, later = list.filter { !$0.peakMonths.contains(month) }
        return SplitPage {
            ScrollViewReader { proxy in
            List(selection: $selectedPest) {
                if !now.isEmpty {
                    Section("At their worst this month") { ForEach(now) { row($0) } }
                }
                if !later.isEmpty {
                    Section(now.isEmpty ? "All pests and diseases" : "Other times of year") { ForEach(later) { row($0) } }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                Toggle("Only for Crops I'm Growing", isOn: $onlyMine)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.bar)
                    .help("Hide pests that don't bother anything planted in your beds right now")
            }
            .overlay {
                if list.isEmpty {
                    EmptyHint(title: "Nothing to show", symbol: "ant", message: "No pest in this list bothers what you're growing right now. Turn off the filter above to see all of them.")
                }
            }
            // A pest that the filter has hidden shouldn't stay open on the right.
            .onChange(of: onlyMine) { if let id = selectedPest, !self.list.contains(where: { $0.id == id }) { selectedPest = nil } }
            .onAppear { showPest(proxy) }
            .onChange(of: app.target) { showPest(proxy) }
            }
        } detail: {
            if let p = list.first(where: { $0.id == selectedPest }) {
                PestDetail(pest: p).id(p.id)
            } else {
                EmptyHint(title: "Choose a pest or disease", symbol: "ant", message: "Each one lists what to look for and what to do, gentlest fix first. Spraying is the last step, not the first.")
            }
        }
    }

    private func row(_ p: Pest) -> some View {
        ListRow(p.name, subtitle: p.kind.rawValue).tag(p.id)
    }

    /// Opens the pest a search result asked for.
    private func showPest(_ proxy: ScrollViewProxy) {
        #if DEBUG
        // `-uiPest leafminer` opens one pest for a picture.
        if UISnapshots.requested, selectedPest == nil, let id = UserDefaults.standard.string(forKey: "uiPest") { selectedPest = id }
        #endif
        guard case .pest(let id)? = app.target else { return }
        app.target = nil
        // Don't let the "only my crops" filter hide what was asked for.
        if onlyMine, !list.contains(where: { $0.id == id }) { onlyMine = false }
        selectedPest = id
        Task { proxy.scrollTo(id, anchor: .center) }
    }

    private func showCritter(_ proxy: ScrollViewProxy) {
        guard case .critter(let id)? = app.target else { return }
        app.target = nil
        shownCritter = id
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation { proxy.scrollTo(id, anchor: .top) }
        }
    }

    private var critters: some View {
        ScrollViewReader { proxy in
        Page {
            PageHeader("Wildlife", subtitle: "Rats, squirrels, rabbits and other animals. Keep them out first: fencing, netting and tidiness beat traps and poisons.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: Theme.gap, alignment: .top)], spacing: Theme.gap) {
                ForEach(PestDatabase.critters) { c in
                    Card(c.name, symbol: "pawprint.fill") {
                        ReferencePicture(id: c.id, maxHeight: 280)
                        Text("**Goes after:** \(c.targets)").font(.callout)
                        Text("**Signs:** \(c.signs)").font(.callout).foregroundStyle(.secondary)
                        group("Keep them out", c.exclusion, "shield.fill")
                        group("Make the yard less inviting", c.habitat, "leaf")
                        group("If they're already here", c.control, "scope")
                        group("Don't do this", c.avoid, "xmark.octagon.fill", tint: .red)
                    }
                    .overlay { if shownCritter == c.id { Theme.shape.strokeBorder(Color.accentColor, lineWidth: 2) } }
                    .id(c.id)
                }
            }
        }
        .onAppear { showCritter(proxy) }
        .onChange(of: app.target) { showCritter(proxy) }
        }
    }

    private var safety: some View {
        Page {
            PageHeader("Spray Safety", subtitle: "Sprays are the last step, not the first. Read the label every time.")
            Group {
                Card("Before any spray", symbol: "exclamationmark.shield.fill", tint: .orange) { Bullets(items: PestDatabase.sprayRules) }
                Card("What to try, in order", symbol: "stairs") {
                    Bullets(items: [
                        "1. Find out what it is. Many insects are helpful. Take a photo and ask your county's University of Florida extension office (Orange County: 407-254-9200).",
                        "2. Decide whether it matters. A few holes in the leaves don't reduce the harvest. Act when the damage does.",
                        "3. Start with your hands: cover the row with fabric, pick pests off, hose them off, clear away dead plants.",
                        "4. Then let nature help: encourage or buy insects that eat the pest, or use Bt (a natural bacteria that kills only caterpillars).",
                        "5. Then the gentlest sprays: insecticidal soap, oil, kaolin clay, spinosad, copper.",
                        "6. Stronger chemical pesticides last, only on the affected plants, following the label.",
                    ])
                }
                Card("A Florida prevention calendar", symbol: "calendar") {
                    Bullets(items: [
                        "June–August: cover empty, damp beds with clear plastic for 6 weeks. The heat kills root-knot nematodes (tiny worms that ruin roots), weed seeds and soil disease. Or plant sunn hemp to rest the bed.",
                        "August–September: cover new broccoli, cabbage and kale plants with row fabric straight away to keep caterpillar moths off.",
                        "October–March: once a week, check under the leaves for aphids and whiteflies.",
                        "February–March: plant cucumbers and squash early to beat pickleworm. A row of sunflowers draws stink bugs away from the crop.",
                        "All year: bait fire ants in spring and fall, and pick up fallen fruit so roof rats have nothing to eat.",
                    ])
                }
            }
        }
    }

    private func group(_ title: String, _ items: [String], _ symbol: String, tint: Color = .primary) -> some View {
        Group {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Label(title, systemImage: symbol).font(.subheadline.bold()).foregroundStyle(tint)
                    Bullets(items: items).font(.callout)
                }
            }
        }
    }
}

struct PestDetail: View {
    let pest: Pest

    var body: some View {
        Page {
            PageHeader(pest.name, subtitle: "\(pest.kind.rawValue). At its worst in Central Florida: \(CropDatabase.monthRangesText(pest.peakMonths)).")
            if !pest.crops.isEmpty {
                LabeledContent("Goes after", value: pest.crops.map(\.name).joined(separator: ", ")).font(.callout)
            }
            ReferencePicture(id: pest.id)
            Card("What to look for", symbol: "eye") { Text(pest.signs).textSelection(.enabled) }
            ladder("1. Prevent it", pest.prevention, "shield")
            ladder("2. Remove it by hand", pest.mechanical, "hand.raised")
            ladder("3. Let nature help", pest.biological, "ladybug")
            if !pest.organic.isEmpty {
                Card("4. Gentlest sprays", symbol: "drop") {
                    ForEach(pest.organic, id: \.self) { s in Text("**\(s.product)**: \(s.note)").font(.callout) }
                    Text("Most of these are approved for organic growing. Look for “OMRI Listed” on the label.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !pest.conventional.isEmpty {
                Card("5. Stronger pesticides, as a last resort", symbol: "exclamationmark.triangle", tint: .orange) {
                    ForEach(pest.conventional, id: \.self) { s in Text("**\(s.product)**: \(s.note)").font(.callout) }
                    Text("The label says which crops it's for, how much to use, and how many days to wait before picking. Spray at dusk and keep it off flowers, to spare the bees.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func ladder(_ title: String, _ items: [String], _ symbol: String) -> some View {
        Group {
            if !items.isEmpty { Card(title, symbol: symbol) { Bullets(items: items).font(.callout) } }
        }
    }
}
