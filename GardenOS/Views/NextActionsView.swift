import SwiftUI
import SwiftData

/// Gathers every query the planner needs. Shared by the full view and the dashboard card.
struct ActionQueries: DynamicProperty {
    @Query(sort: \GardenBed.name) var beds: [GardenBed]
    @Query var seeds: [SeedPacket]
    @Query private var trays: [SeedTray]
    @Query var soils: [SoilProfile]
    @Query var obstructions: [Obstruction]
    @Query(sort: \SunZone.sortOrder) var zones: [SunZone]
    @Query var compost: [CompostBatch]
    @Query var plantings: [Planting]
    @Query var gauge: [RainGaugeReading]
    @Query var completions: [ActionCompletion]
    @Query var expenses: [Expense]
    @Query var care: [CareEvent]
    @Query var plants: [YardPlant]
    @Query var waterLines: [WaterLine]

    /// For a watering to-do: the line that waters that bed and how long to run it, when there is one.
    func runPlan(for item: ActionItem) -> (line: WaterLine, minutes: Int)? {
        guard case .logWater(let bedID, let inches) = item.effect, inches > 0,
              let bed = beds.first(where: { $0.persistentModelID == bedID }), let valve = bed.waterSwitch,
              let line = waterLines.first(where: { $0.valveEntity == valve }) else { return nil }
        return (line, max(1, Int((inches / max(line.ratePerHour, 0.05) * 60).rounded())))
    }

    var inputs: ActionInputs {
        ActionInputs(beds: beds, seeds: seeds, soils: soils, obstructions: obstructions, zones: zones,
                     compost: compost, plantings: plantings, gauge: gauge, expenses: expenses, care: care, yardPlants: plants, trays: trays)
    }
    var doneKeys: Set<String> { Set(completions.map(\.key)) }
}

enum ActionCompleter {
    static func toggle(_ item: ActionItem, done: Bool, completions: [ActionCompletion], beds: [GardenBed], plants: [YardPlant] = [], context: ModelContext) {
        // Ticking a watering or care task also records it. The note carries the task's id so that
        // un-ticking takes that same entry back out, and ticking again can't record it twice.
        let note = "From the To-Do List (\(item.id))"
        if done {
            completions.filter { $0.key == item.id }.forEach(context.delete)
            if case .logWater(let bedID, _) = item.effect, let bed = beds.first(where: { $0.persistentModelID == bedID }) {
                bed.waterLogs.filter { $0.note == note }.forEach(context.delete)
            }
            if case .logCare = item.effect, let events = try? context.fetch(FetchDescriptor<CareEvent>()) {
                events.filter { $0.note == note }.forEach(context.delete)
            }
        } else {
            context.insert(ActionCompletion(key: item.id))
            if case .logWater(let bedID, let inches) = item.effect, let bed = beds.first(where: { $0.persistentModelID == bedID }), inches > 0,
               !bed.waterLogs.contains(where: { $0.note == note }) {
                context.insert(WaterLog(inches: inches, note: note, bed: bed))
            }
            if case .logCare(let kind, let bedID, let plantingID, let plantID, let pestID) = item.effect {
                let bed = beds.first { $0.persistentModelID == bedID }
                let planting = beds.flatMap(\.plantings).first { $0.persistentModelID == plantingID }
                let plant = plants.first { $0.persistentModelID == plantID }
                context.insert(CareEvent(kind: kind, note: note, pestID: pestID, bed: bed ?? planting?.bed, planting: planting, plant: plant))
            }
        }
        try? context.save()
    }
}

struct NextActionsView: View {
    @Binding var selection: AppSection?
    @Environment(\.modelContext) private var context
    @Environment(WeatherService.self) private var weather
    @Environment(AppState.self) private var app
    private var q = ActionQueries()
    @State private var showDone = false
    /// The to-do a search result pointed at, outlined so it stands out.
    @State private var shown: String?

    init(selection: Binding<AppSection?>) { _selection = selection }

    var body: some View {
        let items = ActionPlanner.plan(q.inputs, weather: weather)
        let done = q.doneKeys
        let open = items.filter { !done.contains($0.id) }
        ScrollViewReader { proxy in
        Page {
            PageHeader(open.isEmpty ? "All caught up" : "\(open.count) to-do\(open.count == 1 ? "" : "s"), in order",
                       subtitle: "Work top to bottom. The list rebuilds from your weather, beds, soil, seeds, sun zones and the calendar whenever something changes.") {
                Toggle("Show Completed", isOn: $showDone).toggleStyle(.switch).controlSize(.small)
            }
            let numbers = Dictionary(open.enumerated().map { ($1.id, $0 + 1) }, uniquingKeysWith: { first, _ in first })
            ForEach(ActionPhase.allCases) { phase in
                let phaseItems = items.filter { $0.phase == phase && (showDone || !done.contains($0.id)) }
                if !phaseItems.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(phase.title, systemImage: phase.symbol).font(.title3.weight(.semibold)).padding(.top, 6)
                            .accessibilityAddTraits(.isHeader)
                        Text(phase.why).font(.callout).foregroundStyle(.secondary)
                        ForEach(phaseItems) { item in
                            let isDone = done.contains(item.id)
                            let plan = isDone ? nil : q.runPlan(for: item)
                            ActionRow(item: item, number: numbers[item.id] ?? 0, isDone: isDone,
                                      onToggle: { ActionCompleter.toggle(item, done: isDone, completions: q.completions, beds: q.beds, plants: q.plants, context: context) },
                                      onOpen: { selection = item.section },
                                      runTitle: plan.map { "Run \($0.line.name) \($0.minutes) min" },
                                      onRun: plan.map { p in {
                                          WaterRunner.shared.noteRun(p.line, minutes: p.minutes, beds: q.beds, context: context)
                                          // The run writes the watering down when it finishes; only tick the task here.
                                          context.insert(ActionCompletion(key: item.id))
                                          try? context.save()
                                      } })
                                .overlay { if shown == item.id { Theme.shape.strokeBorder(Color.accentColor, lineWidth: 2) } }
                                .id(item.id)
                        }
                    }
                }
            }
            if open.isEmpty {
                EmptyHint(title: "Nothing to do right now", symbol: "checkmark.seal.fill", message: "New to-dos appear as the weather, calendar and your garden change.")
            }
        }
        .onAppear { showTarget(proxy) }
        .onChange(of: app.target) { showTarget(proxy) }
        }
    }

    /// Scrolls to the to-do a search result asked for.
    private func showTarget(_ proxy: ScrollViewProxy) {
        guard case .todo(let id)? = app.target else { return }
        app.target = nil
        shown = id
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation { proxy.scrollTo(id, anchor: .center) }
        }
    }
}

struct ActionRow: View {
    let item: ActionItem
    let number: Int
    let isDone: Bool
    let onToggle: () -> Void
    let onOpen: () -> Void
    /// For watering to-dos with a valve: runs it through Home Assistant and ticks the task.
    var runTitle: String? = nil
    var onRun: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onToggle) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(isDone ? Color.green : Color.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isDone ? "Mark as not done" : "Mark as done")
            .accessibilityLabel(isDone ? "Mark \(item.title) as not done" : "Mark \(item.title) as done")
            if !isDone {
                Text("\(number)")
                    .font(.headline.monospacedDigit()).frame(minWidth: 22, alignment: .trailing).foregroundStyle(.secondary)
                    .accessibilityLabel("Step \(number)")
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title).font(.headline).strikethrough(isDone)
                    if let d = item.due { Badge(text: d, color: .orange) }
                }
                Text(item.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if let onRun, let runTitle {
                Button(action: onRun) { Label(runTitle, systemImage: "play.fill") }
                    .disabled(!WaterRunner.shared.canRun)
                    .help(WaterRunner.shared.canRun ? "Turn the valve on through Home Assistant for that long, then log the water and tick this off"
                                                    : "Connect to Home Assistant in Settings to run valves from here")
                    .fixedSize()
            }
            if let s = item.section {
                LinkButton("Open \(s.linkTitle)", action: onOpen).font(.callout).fixedSize()
            }
        }
        .padding(14)
        .background(.fill.quaternary, in: Theme.shape)
        .opacity(isDone ? 0.6 : 1)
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
        Card("To-Do List", symbol: "list.number") {
            if open.isEmpty { Text("All caught up.").foregroundStyle(.secondary) }
            ForEach(Array(open.prefix(5).enumerated()), id: \.element.id) { n, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Button { ActionCompleter.toggle(item, done: false, completions: q.completions, beds: q.beds, plants: q.plants, context: context) } label: {
                        Image(systemName: "circle").foregroundStyle(.secondary).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Mark as done")
                    .accessibilityLabel("Mark \(item.title) as done")
                    Text("\(n + 1).").monospacedDigit().foregroundStyle(.secondary)
                    Text(item.title).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if let d = item.due { Text(d).font(.caption).foregroundStyle(.orange).lineLimit(1) }
                }
                .font(.callout)
            }
            LinkButton(open.count > 5 ? "See All \(open.count) To-Dos" : "Open To-Do List") { selection = .next }
        }
    }
}
