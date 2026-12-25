import SwiftUI
import SwiftData

/// One lot of seedlings started under cover: how old they are, what to do now, and the button that plants them out.
struct SeedTrayDetail: View {
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Bindable var tray: SeedTray
    @Query private var obstructions: [Obstruction]
    private var habitats: [Obstruction] { obstructions.filter { $0.kind == .habitat }.sorted { $0.name < $1.name } }
    let onDelete: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tray.displayName).font(.title2.bold())
                        Text("Seedlings started \(tray.place.short)").foregroundStyle(.secondary)
                        if let c = tray.crop { TraitTags(traits: .of(c)) }
                    }
                    Spacer()
                    if tray.isGrowing {
                        Button("Plant Them Out…") { app.plantOut(tray) }
                            .buttonStyle(.borderedProminent)
                            .help("Choose a bed or a spot for these seedlings")
                    }
                }
                Card("What to do now", symbol: "checklist", tint: .green) {
                    Text(tray.stageAdvice).fixedSize(horizontal: false, vertical: true)
                    if tray.isGrowing { Text(tray.place.tip).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                Card("Details", symbol: "square.grid.3x3.fill", tint: .brown) {
                    DatePicker("Date sown", selection: $tray.dateSown, in: ...Date.now, displayedComponents: .date)
                    LabeledContent("Age", value: tray.daysOld == 1 ? "1 day" : "\(tray.daysOld) days")
                    Stepper("Cells or pots: \(tray.count)", value: $tray.count, in: 1...10_000)
                    Picker("Where", selection: Binding(get: { tray.place }, set: { tray.placeRaw = $0.rawValue })) {
                        ForEach(StartPlace.allCases) { Text($0.label).tag($0) }
                    }
                    if !habitats.isEmpty {
                        Picker("Seedling habitat", selection: $tray.habitat) {
                            Text("None").tag(Obstruction?.none)
                            ForEach(habitats) { Text($0.name).tag(Optional($0)) }
                        }
                        if let h = tray.habitat {
                            Label(h.savedScheduleText.map { "Grow light: \($0)." } ?? "The grow light has no schedule yet. Set one in the 3D Yard: select \(h.name).",
                                  systemImage: "lightbulb.fill").font(.callout).foregroundStyle(h.lightScheduleOn == nil ? .orange : .green)
                        }
                    }
                    LabeledContent("Plant out", value: "\(tray.setOutFrom.formatted(.dateTime.month().day())) to \(tray.setOutBy.formatted(.dateTime.month().day()))")
                    TextField("Notes", text: $tray.notes, prompt: Text("Sprouted on…, how many came up…"), axis: .vertical).lineLimit(2...5)
                }
                if let tip = tray.crop?.tip {
                    Card(tray.crop?.name ?? "Crop", symbol: "leaf.fill", tint: .green) { Text(tip).fixedSize(horizontal: false, vertical: true) }
                }
                HStack {
                    if tray.isGrowing {
                        Button("They Didn't Make It") { tray.statusRaw = "lost"; tray.endedAt = .now; try? context.save() }
                            .help("Keep the record, but stop the reminders")
                    } else {
                        Button("Mark as Still Growing") { tray.statusRaw = "growing"; tray.endedAt = nil; try? context.save() }
                    }
                    Spacer()
                    Button("Delete…", role: .destructive, action: onDelete)
                }
            }
            .padding(Theme.gap)
            .frame(maxWidth: 720, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
