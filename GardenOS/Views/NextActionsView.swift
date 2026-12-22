import SwiftUI
import SwiftData

/// Gathers every query the planner needs. Shared by the full view and the dashboard card.
struct ActionQueries: DynamicProperty {
    @Query(sort: \GardenBed.name) var beds: [GardenBed]
    @Query var seeds: [SeedPacket]
    @Query var soils: [SoilProfile]
    @Query var obstructions: [Obstruction]
    @Query(sort: \SunZone.sortOrder) var zones: [SunZone]
    @Query var compost: [CompostBatch]
    @Query var plantings: [Planting]
    @Query var gauge: [RainGaugeReading]
    @Query var completions: [ActionCompletion]
    @Query var expenses: [Expense]

    var inputs: ActionInputs {
        ActionInputs(beds: beds, seeds: seeds, soils: soils, obstructions: obstructions, zones: zones,
                     compost: compost, plantings: plantings, gauge: gauge, expenses: expenses)
    }
    var doneKeys: Set<String> { Set(completions.map(\.key)) }
}

enum ActionCompleter {
    static func toggle(_ item: ActionItem, done: Bool, completions: [ActionCompletion], beds: [GardenBed], context: ModelContext) {
        if done {
            completions.filter { $0.key == item.id }.forEach(context.delete)
            return
        }
        context.insert(ActionCompletion(key: item.id))
        if case .logWater(let bedID, let inches) = item.effect, let bed = beds.first(where: { $0.persistentModelID == bedID }), inches > 0 {
            context.insert(WaterLog(inches: inches, note: "From What to Do Next", bed: bed))
        }
        try? context.save()
    }
}

struct NextActionsView: View {
    @Binding var selection: AppSection?
    @Environment(\.modelContext) private var context
    @Environment(WeatherService.self) private var weather
    private var q = ActionQueries()
    @State private var showDone = false

    init(selection: Binding<AppSection?>) { _selection = selection }

    var body: some View {
        let items = ActionPlanner.plan(q.inputs, weather: weather)
        let done = q.doneKeys
        let open = items.filter { !done.contains($0.id) }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(open.count) actions, in order").font(.title.bold())
                        Text("Work top to bottom. The list rebuilds from your weather, beds, soil, seeds, sun zones and calendar every time something changes.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Show completed", isOn: $showDone)
                }
                let numbers = Dictionary(uniqueKeysWithValues: open.enumerated().map { ($1.id, $0 + 1) })
                ForEach(ActionPhase.allCases) { phase in
                    let phaseItems = items.filter { $0.phase == phase && (showDone || !done.contains($0.id)) }
                    if !phaseItems.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(phase.title, systemImage: phase.symbol).font(.title3.bold())
                            Text(phase.why).font(.callout).foregroundStyle(.secondary)
                            ForEach(phaseItems) { item in
                                let isDone = done.contains(item.id)
                                ActionRow(item: item, number: numbers[item.id] ?? 0, isDone: isDone,
                                          onToggle: { ActionCompleter.toggle(item, done: isDone, completions: q.completions, beds: q.beds, context: context) },
                                          onOpen: { selection = item.section })
                            }
                        }
                    }
                }
                if open.isEmpty {
                    EmptyHint(title: "All caught up", symbol: "checkmark.seal.fill", message: "New actions appear as the weather, calendar and your garden change.")
                }
            }
            .padding(20)
        }
        .navigationTitle("What to Do Next")
    }
}

struct ActionRow: View {
    let item: ActionItem
    let number: Int
    let isDone: Bool
    let onToggle: () -> Void
    let onOpen: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onToggle) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(isDone ? .green : .secondary)
            }
            .buttonStyle(.plain)
            .help(isDone ? "Mark not done" : "Mark done")
            Text(isDone ? "✓" : "\(number)")
                .font(.headline.monospacedDigit()).frame(width: 26, alignment: .trailing).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(item.title).font(.headline).strikethrough(isDone)
                    if let d = item.due { Badge(text: d, color: .orange) }
                }
                Text(item.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let s = item.section {
                Button("Open \(s.rawValue)", action: onOpen).buttonStyle(.link).font(.callout)
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .opacity(isDone ? 0.55 : 1)
    }
}

/// Compact version for the Today dashboard.
struct NextActionsCard: View {
    @Binding var selection: AppSection?
    @Environment(\.modelContext) private var context
    @Environment(WeatherService.self) private var weather
    private var q = ActionQueries()

    init(selection: Binding<AppSection?>) { _selection = selection }

    var body: some View {
        let done = q.doneKeys
        let open = ActionPlanner.plan(q.inputs, weather: weather).filter { !done.contains($0.id) }
        Card("What to do next", symbol: "list.number") {
            ForEach(Array(open.prefix(5).enumerated()), id: \.element.id) { n, item in
                HStack(alignment: .firstTextBaseline) {
                    Button { ActionCompleter.toggle(item, done: false, completions: q.completions, beds: q.beds, context: context) } label: {
                        Image(systemName: "circle")
                    }
                    .buttonStyle(.plain)
                    Text("\(n + 1).").monospacedDigit().foregroundStyle(.secondary)
                    Text(item.title).font(.callout)
                }
            }
            Button("All \(open.count) actions →") { selection = .next }.buttonStyle(.link)
        }
    }
}
