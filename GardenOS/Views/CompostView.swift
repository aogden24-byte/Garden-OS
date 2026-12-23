import SwiftUI
import SwiftData

struct CompostView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CompostBatch.startDate, order: .reverse) private var batches: [CompostBatch]
    @State private var selectedID: PersistentIdentifier?
    @State private var confirmingDelete = false

    private var selected: CompostBatch? { batches.first { $0.persistentModelID == selectedID } }

    var body: some View {
        SplitPage {
            List(selection: $selectedID) {
                ForEach(batches) { b in
                    ListRow(b.name, subtitle: "\(b.method.label) · started \(b.startDate.formatted(date: .abbreviated, time: .omitted))") {
                        Badge(text: b.status.label, color: statusColor(b.status))
                    }
                    .tag(b.persistentModelID)
                    .contextMenu { Button("Delete…", role: .destructive) { selectedID = b.persistentModelID; confirmingDelete = true } }
                }
            }
            .onDeleteCommand { if selected != nil { confirmingDelete = true } }
            .overlay {
                if batches.isEmpty { EmptyHint(title: "No compost yet", symbol: "arrow.3.trianglepath", message: "Track each pile, bin or bag with the + button.") }
            }
        } detail: {
            if let b = selected {
                CompostEditor(batch: b) { confirmingDelete = true }.id(b.persistentModelID)
            } else {
                totals
            }
        }
        .toolbar {
            Button { selectedID = nil } label: { Label("Compost Summary", systemImage: "chart.bar") }
                .help("Show totals and what to compost")
                .disabled(selectedID == nil)
            Button {
                let b = CompostBatch(name: "Pile \(batches.count + 1)")
                context.insert(b)
                try? context.save()
                selectedID = b.persistentModelID
            } label: { Label("New Batch", systemImage: "plus") }
                .help("Start tracking a pile, bin or bag")
        }
        .confirmDelete("Delete \(selected?.name ?? "this batch")?", message: "This can't be undone.", isPresented: $confirmingDelete) {
            if let b = selected { selectedID = nil; context.delete(b); try? context.save() }
        }
    }

    private var totals: some View {
        Page {
                PageHeader("Compost", subtitle: "Track each pile from first scraps to finished compost, with advice on the green-to-brown mix, moisture and turning.")
                Card("Compost on hand", symbol: "shippingbox.fill", tint: .brown) {
                    ForEach(CompostStatus.allCases) { s in
                        let v = batches.filter { $0.status == s }.reduce(0) { $0 + $1.volumeCuFt }
                        LabeledContent(s.label, value: "\(Int(v)) cu ft")
                    }
                    let ready = batches.filter { $0.status == .finished }.reduce(0) { $0 + $1.volumeCuFt }
                    Text("Finished compost covers about \(Int(ready / 27 * 324 / 2)) sq ft at 2\" deep.").font(.callout)
                }
                Card("Greens and browns (Florida sources)", symbol: "leaf.fill", tint: .green) {
                    Text("**Greens (nitrogen):** grass clippings, kitchen scraps, coffee grounds (Starbucks gives them away), spent crops, seaweed (rinsed), chicken or rabbit manure.")
                    Text("**Browns (carbon):** live-oak leaves (they fall in spring), pine straw, shredded cardboard and paper, wood chips (free from tree crews through ChipDrop), sawdust from untreated wood.")
                    Text("**Avoid:** meat, dairy, oils (they draw roof rats and raccoons), diseased or nematode-galled plants, weeds gone to seed, dog or cat waste.")
                }
                .font(.callout)
        }
    }

    private func statusColor(_ s: CompostStatus) -> Color {
        switch s { case .building: .gray; case .active: .orange; case .curing: .amber; case .finished: .green; case .used: .secondary }
    }
}

struct CompostEditor: View {
    @Bindable var batch: CompostBatch
    let onDelete: () -> Void
    @State private var temp = 120.0

    var body: some View {
        Form {
            Section("Batch") {
                TextField("Name", text: $batch.name)
                Picker("Method", selection: Binding(get: { batch.method }, set: { batch.method = $0 })) {
                    ForEach(CompostMethod.allCases) { Text($0.label).tag($0) }
                }
                Picker("Status", selection: Binding(get: { batch.status }, set: { batch.status = $0 })) {
                    ForEach(CompostStatus.allCases) { Text($0.label).tag($0) }
                }
                DatePicker("Started", selection: $batch.startDate, displayedComponents: .date)
                NumberField("Size (cubic feet)", value: $batch.volumeCuFt, in: 0...5000, decimals: 1)
            }
            Section("Composition") {
                Stepper("Greens: \(batch.greensParts.formatted()) parts", value: $batch.greensParts, in: 0...20, step: 0.5)
                Stepper("Browns: \(batch.brownsParts.formatted()) parts", value: $batch.brownsParts, in: 0...20, step: 0.5)
                LabeledContent("Carbon to nitrogen (C:N)", value: "\(Int(SoilAnalysis.compostCN(greens: batch.greensParts, browns: batch.brownsParts))):1 · aim for 25–35")
                TextField("Ingredients", text: $batch.ingredients, axis: .vertical).lineLimit(2...5)
                Picker("Moisture", selection: $batch.moisture) {
                    ForEach(["Dry", "Wrung-out sponge", "Soggy"], id: \.self) { Text($0) }
                }
            }
            Section("Monitoring") {
                HStack {
                    Slider(value: $temp, in: 50...180, step: 1) { Text("Core temperature: \(Int(temp))°F") }
                    Button("Log Reading") { batch.lastTempF = temp }
                }
                if let t = batch.lastTempF { LabeledContent("Last reading", value: "\(Int(t))°F") }
                HStack {
                    LabeledContent("Last turned", value: batch.lastTurned?.formatted(date: .abbreviated, time: .omitted) ?? "Never")
                    Button("Turned Today") { batch.lastTurned = .now }
                }
            }
            Section("Advice") { Bullets(items: SoilAnalysis.compostAdvice(batch)) }
            Section("Notes") { TextEditor(text: $batch.notes).frame(minHeight: 60).accessibilityLabel("Notes") }
            Section { Button("Delete Batch…", role: .destructive, action: onDelete) }
        }
        .detailForm()
        .onAppear { temp = batch.lastTempF ?? 120 }
    }
}
