import SwiftUI
import SwiftData

/// The list of results that drops down under the search box in the toolbar. Opening a result leaves the
/// words in the box, so clicking the box again brings the same list back.
struct SearchPanel: View {
    @Environment(AppState.self) private var app
    @Environment(WeatherService.self) private var weather
    @Environment(\.openSettings) private var openSettings
    private var q = ActionQueries()
    /// The user's own records, gathered once each time the list opens.
    @State private var mine: [SearchItem] = []
    @State private var highlighted = 0
    @State private var keyMonitor: Any?

    init() {}

    private var groups: [SearchGroup] { Search.results(app.searchText, in: Search.builtIn + mine) }

    var body: some View {
        let groups = groups
        let rows = groups.flatMap(\.hits)
        let numbers = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1.id, $0) })
        VStack(alignment: .leading, spacing: 0) {
            if rows.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nothing found for “\(app.searchText.trimmingCharacters(in: .whitespaces))”").font(.headline)
                    Text("Try one word, such as a pest, a crop, a bed or a screen: “aphid”, “tomato”, “water”.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(groups) { group in
                                Text(group.kind.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 2)
                                    .accessibilityAddTraits(.isHeader)
                                ForEach(group.hits) { hit in row(hit, number: numbers[hit.id] ?? 0) }
                                if group.more > 0 {
                                    Text("and \(group.more) more. Add a word to narrow it down.")
                                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.bottom, 2)
                                }
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 470)
                    .onChange(of: highlighted) { _, n in if rows.indices.contains(n) { proxy.scrollTo(rows[n].id) } }
                }
                Divider()
                Text("↑ ↓ to move · Return to open · Esc to close. Your search stays in the box.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14).padding(.vertical, 7)
            }
        }
        .frame(width: 460, alignment: .leading)
        // As tall as its results, up to the limit above; then it scrolls.
        .fixedSize(horizontal: false, vertical: true)
        .floatingPanel()
        .onAppear {
            mine = Search.garden(beds: q.beds, seeds: q.seeds, zones: q.zones, soils: q.soils, compost: q.compost, expenses: q.expenses,
                                 todos: ActionPlanner.plan(q.inputs, weather: weather).filter { !q.doneKeys.contains($0.id) },
                                 plants: q.inputs.yardPlants.sorted { $0.name < $1.name })
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { key($0) }
            #if DEBUG
            // `-uiSearchPick 2` opens the third result, for checking where results lead.
            if let n = UserDefaults.standard.string(forKey: "uiSearchPick").flatMap({ Int($0) }), !app.searchPicked {
                app.searchPicked = true
                Task {
                    try? await Task.sleep(for: .milliseconds(1500))
                    let rows = self.groups.flatMap(\.hits)
                    if rows.indices.contains(n) { choose(rows[n].item) }
                }
            }
            #endif
        }
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
        .onChange(of: app.searchText) { highlighted = 0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search results")
    }

    private func row(_ hit: SearchHit, number: Int) -> some View {
        Button { choose(hit.item) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: hit.item.symbol).frame(width: 20).foregroundStyle(number == highlighted ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(hit.item.title).fontWeight(.medium).lineLimit(1)
                        if app.searchOpened.contains(hit.id) {
                            Image(systemName: "checkmark").font(.caption2.weight(.bold)).help("You already opened this one")
                                .accessibilityLabel("Already opened")
                        }
                    }
                    Text(hit.detail).font(.caption).lineLimit(2).multilineTextAlignment(.leading)
                        .foregroundStyle(number == highlighted ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .foregroundStyle(number == highlighted ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(number == highlighted ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { highlighted = number } }
        .id(hit.id)
    }

    /// Opens a result. The words stay in the search box; only the list goes away.
    private func choose(_ item: SearchItem) {
        app.searchOpened.insert(item.id)
        app.searchOpen = false
        if case .settings = item.destination { openSettings() } else { app.open(item.destination) }
        // Let go of the search box, so clicking it again brings the list back.
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    /// Arrow keys, Return and Esc while the list is showing.
    private func key(_ event: NSEvent) -> NSEvent? {
        guard app.searchOpen, event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return event }
        let rows = groups.flatMap(\.hits)
        switch event.keyCode {
        case 125:
            guard !rows.isEmpty else { return event }
            highlighted = min(highlighted + 1, rows.count - 1)
        case 126:
            guard !rows.isEmpty else { return event }
            highlighted = max(highlighted - 1, 0)
        case 36, 76:
            guard rows.indices.contains(highlighted) else { return event }
            choose(rows[highlighted].item)
        case 53:
            app.searchOpen = false
        default:
            return event
        }
        return nil
    }
}

/// A small box above a list that narrows that one list. The search box in the toolbar is the one that looks everywhere.
struct FilterField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt, text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Show the whole list again").accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}
