import SwiftUI
import SwiftData

struct EducationView: View {
    @Binding var selection: AppSection?
    @Query private var seeds: [SeedPacket]
    @Query private var plantings: [Planting]
    @State private var selectedID: String? = "start"
    @State private var search = ""
    @State private var showAllCrops = false

    private var myCropIDs: Set<String> { Set(seeds.map(\.cropID) + plantings.map(\.cropID)) }

    private var cropArticles: [Article] {
        CropDatabase.sorted.filter { showAllCrops || myCropIDs.contains($0.id) }
            .map { Education.cropArticle($0, seeds: seeds, plantings: plantings) }
    }

    private var allArticles: [Article] { Education.guide + Education.fundamentals + cropArticles }

    private func matches(_ a: Article) -> Bool { search.isEmpty || a.searchText.localizedCaseInsensitiveContains(search) }

    var body: some View {
        HSplitView {
            List(selection: $selectedID) {
                Section("Using Garden OS") { rows(Education.guide) }
                Section("Central Florida gardening") { rows(Education.fundamentals) }
                Section {
                    if cropArticles.isEmpty {
                        Text("Add seeds or plantings, or show all crops").font(.caption).foregroundStyle(.secondary)
                    }
                    rows(cropArticles)
                } header: {
                    HStack {
                        Text(showAllCrops ? "All crops" : "My crops")
                        Spacer()
                        Button(showAllCrops ? "Mine" : "All") { showAllCrops.toggle() }.buttonStyle(.link).font(.caption)
                    }
                }
                Section("Reference") {
                    Label("Glossary", systemImage: "character.book.closed").tag("glossary")
                }
            }
            .frame(minWidth: 240, maxWidth: 320)

            Group {
                if selectedID == "glossary" { glossary }
                else if let id = selectedID, let a = allArticles.first(where: { $0.id == id }) { ArticleView(article: a, selection: $selection) }
                else { EmptyHint(title: "Learn", symbol: "graduationcap", message: "Pick a topic.") }
            }
            .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
        }
        .searchable(text: $search, prompt: "Search lessons")
        .navigationTitle("Education")
    }

    @ViewBuilder private func rows(_ items: [Article]) -> some View {
        ForEach(items.filter(matches)) { a in
            VStack(alignment: .leading, spacing: 1) {
                Label(a.title, systemImage: a.symbol)
                Text(a.summary).font(.caption).foregroundStyle(.secondary).padding(.leading, 26)
            }
            .tag(a.id)
        }
    }

    private var glossary: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Glossary").font(.largeTitle.bold())
                ForEach(Education.glossary.filter { search.isEmpty || "\($0.term) \($0.meaning)".localizedCaseInsensitiveContains(search) }, id: \.term) { g in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.term).font(.headline)
                        Text(g.meaning).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
        }
    }
}

struct ArticleView: View {
    let article: Article
    @Binding var selection: AppSection?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Label(article.title, systemImage: article.symbol).font(.largeTitle.bold())
                Text(article.summary).font(.title3).foregroundStyle(.secondary)
                Divider()
                ForEach(Array(article.blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .heading(let s):
                        Text(s).font(.title2.bold()).padding(.top, 6)
                    case .text(let s):
                        Text(LocalizedStringKey(s)).fixedSize(horizontal: false, vertical: true)
                    case .bullets(let items):
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(items, id: \.self) { i in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text("•").foregroundStyle(.secondary)
                                    Text(LocalizedStringKey(i)).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    case .tip(let s):
                        Label { Text(LocalizedStringKey(s)) } icon: { Image(systemName: "lightbulb.fill").foregroundStyle(.yellow) }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    case .open(let label, let section):
                        Button(label) { selection = section }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
        }
    }
}
