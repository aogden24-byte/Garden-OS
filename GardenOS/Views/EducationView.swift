import SwiftUI
import SwiftData

/// The Learn tab: guides to Garden OS, Central Florida gardening and each crop.
struct EducationView: View {
    @Binding var selection: AppSection?
    @Environment(AppState.self) private var app
    @Query private var seeds: [SeedPacket]
    @Query private var plantings: [Planting]
    @State private var selectedID: String? = "start"
    /// The glossary word a search result pointed at.
    @State private var glossaryTerm: String?
    @State private var search = ""
    @AppStorage("learnShowAllCrops") private var showAllCrops = false

    private var searching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }
    private var myCropIDs: Set<String> { Set(seeds.map(\.cropID) + plantings.map(\.cropID)) }

    /// While searching, every crop is searched, not only the ones you grow.
    private var cropArticles: [Article] {
        CropDatabase.sorted.filter { showAllCrops || searching || myCropIDs.contains($0.id) }
            .map { Education.cropArticle($0, seeds: seeds, plantings: plantings) }
    }

    private func matches(_ a: Article) -> Bool { !searching || a.searchText.localizedCaseInsensitiveContains(search) }
    private var glossaryMatches: [(term: String, meaning: String)] {
        Education.glossary.filter { !searching || "\($0.term) \($0.meaning)".localizedCaseInsensitiveContains(search) }
            .map { (term: $0.term, meaning: $0.meaning) }
    }

    var body: some View {
        let guide = Education.guide.filter(matches), basics = Education.fundamentals.filter(matches), crops = cropArticles.filter(matches)
        let glossaryHits = glossaryMatches
        let nothingFound = searching && guide.isEmpty && basics.isEmpty && crops.isEmpty && glossaryHits.isEmpty
        SplitPage {
            ScrollViewReader { proxy in
            List(selection: $selectedID) {
                if !guide.isEmpty { Section("Using Garden OS") { rows(guide) } }
                if !basics.isEmpty { Section("Central Florida Gardening") { rows(basics) } }
                if !searching || !crops.isEmpty {
                    Section {
                        if crops.isEmpty {
                            Text("Lessons appear here for crops in your Seed Vault or beds. Choose All Crops to browse everything.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        rows(crops)
                    } header: {
                        HStack {
                            Text(searching ? "Crops" : showAllCrops ? "All Crops" : "My Crops")
                            Spacer()
                            if !searching {
                                Picker("Crops to list", selection: $showAllCrops) {
                                    Text("My Crops").tag(false)
                                    Text("All Crops").tag(true)
                                }
                                .labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
                            }
                        }
                    }
                }
                if !glossaryHits.isEmpty {
                    Section("Reference") {
                        Label("Glossary", systemImage: "character.book.closed").tag("glossary")
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { FilterField(prompt: "Filter lessons", text: $search) }
            .overlay { if nothingFound { ContentUnavailableView.search(text: search) } }
            .onAppear { show(proxy) }
            .onChange(of: app.target) { show(proxy) }
            }
        } detail: {
            Group {
                if selectedID == "glossary" {
                    glossary(glossaryHits)
                } else if let id = selectedID, let a = (Education.guide + Education.fundamentals + cropArticles).first(where: { $0.id == id })
                            ?? CropDatabase.sorted.first(where: { Education.cropArticle($0, seeds: seeds, plantings: plantings).id == id })
                                .map({ Education.cropArticle($0, seeds: seeds, plantings: plantings) }) {
                    ArticleView(article: a, selection: $selection)
                } else {
                    EmptyHint(title: "Choose a lesson", symbol: "graduationcap", message: "Pick a topic from the list, or type a word such as “mulch” or “tomato” in the box above it.")
                }
            }
            // A fresh page for each lesson, so the new one starts at the top.
            .id(selectedID)
        }
    }

    /// Opens the lesson or glossary word a search result asked for.
    private func show(_ proxy: ScrollViewProxy) {
        switch app.target {
        case .lesson(let id)?:
            glossaryTerm = nil
            selectedID = id
            Task { proxy.scrollTo(id, anchor: .center) }
        case .glossary(let term)?:
            glossaryTerm = term
            selectedID = "glossary"
        default:
            return
        }
        // The list goes back to showing everything, so the lesson's row is there to be highlighted.
        search = ""
        app.target = nil
    }

    /// The crop a lesson is about, when it is a crop lesson.
    static func crop(for a: Article) -> Crop? {
        guard a.id.hasPrefix("crop-") else { return nil }
        return CropDatabase.crop(String(a.id.dropFirst(5)))
    }

    @ViewBuilder private func rows(_ items: [Article]) -> some View {
        ForEach(items) { a in
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(a.title)
                        if let c = Self.crop(for: a) { TraitTags(traits: .of(c), compact: true) }
                    }
                    Text(a.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            } icon: {
                Image(systemName: a.symbol)
            }
            .padding(.vertical, 2)
            .tag(a.id)
        }
    }

    private func glossary(_ items: [(term: String, meaning: String)]) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Glossary").font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
                Text("Gardening words used around Garden OS, in plain language.").font(.title3).foregroundStyle(.secondary)
                Divider()
                ForEach(items, id: \.term) { g in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.term).font(.headline)
                        Text(g.meaning).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(g.term == glossaryTerm ? AnyShapeStyle(Color.accentColor.opacity(0.14)) : AnyShapeStyle(.clear),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(-8)
                    .id(g.term)
                }
            }
            .textSelection(.enabled)
            .padding(Theme.pagePadding)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .task(id: glossaryTerm) {
            guard let term = glossaryTerm else { return }
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation { proxy.scrollTo(term, anchor: .center) }
        }
        }
    }
}

struct ArticleView: View {
    let article: Article
    @Binding var selection: AppSection?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Label(article.title, systemImage: article.symbol).font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
                Text(article.summary).font(.title3).foregroundStyle(.secondary)
                if article.id.hasPrefix("crop-"), let c = CropDatabase.crop(String(article.id.dropFirst(5))) {
                    TraitTags(traits: .of(c))
                }
                Divider()
                ForEach(Array(article.blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .heading(let s):
                        Text(s).font(.title2.weight(.semibold)).padding(.top, 8).accessibilityAddTraits(.isHeader)
                    case .text(let s):
                        Text(LocalizedStringKey(s)).fixedSize(horizontal: false, vertical: true)
                    case .bullets(let items):
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(items, id: \.self) { i in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    // Numbered steps ("**1. Yard → Sun Map:** …") carry their own marker.
                                    if !(i.hasPrefix("**") && i.dropFirst(2).first?.isNumber == true) {
                                        Image(systemName: "circle.fill").font(.system(size: 5)).foregroundStyle(.secondary).accessibilityHidden(true)
                                    }
                                    Text(LocalizedStringKey(i)).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    case .tip(let s):
                        Callout(s, symbol: "lightbulb.fill", tint: .orange)
                    case .open(let label, let section):
                        Button { selection = section } label: {
                            Label(label, systemImage: "arrow.right.circle")
                        }
                    }
                }
            }
            .lineSpacing(2)
            .textSelection(.enabled)
            .padding(Theme.pagePadding)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}
