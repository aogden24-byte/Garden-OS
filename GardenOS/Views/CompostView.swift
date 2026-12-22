import SwiftUI
import SwiftData

struct CompostView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CompostBatch.startDate, order: .reverse) private var batches: [CompostBatch]
    @State private var selected: CompostBatch?

    var body: some View {
        HSplitView {
            List(selection: $selected) {
                ForEach(batches) { b in
                    VStack(alignment: .leading) {
                        HStack { Text(b.name).bold(); Spacer(); Badge(text: b.status.label, color: statusColor(b.status)) }
                        Text("\(b.method.label) · started \(b.startDate.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(b)
                }
            }
            .frame(minWidth: 240, maxWidth: 320)
            .overlay { if batches.isEmpty { EmptyHint(title: "No compost yet", symbol: "arrow.3.trianglepath", message: "Track each pile, bin or bag: ingredients, green/brown ratio, temperature and readiness.") } }

            Group {
                if let b = selected { CompostEditor(batch: b) { context.delete(b); selected = nil } }
                else { totals }
            }
            .frame(minWidth: 500, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Compost")
        .toolbar {
            Button {
                let b = CompostBatch(name: "Pile \(batches.count + 1)")
                context.insert(b); selected = b
            } label: { Label("New batch", systemImage: "plus") }
        }
    }

    private var totals: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Card("Compost on hand", symbol: "shippingbox") {
                    ForEach(CompostStatus.allCases) { s in
                        let v = batches.filter { $0.status == s }.reduce(0) { $0 + $1.volumeCuFt }
                        LabeledContent(s.label, value: "\(Int(v)) cu ft")
                    }
                    let ready = batches.filter { $0.status == .finished }.reduce(0) { $0 + $1.volumeCuFt }
                    Text("Finished compost covers about \(Int(ready / 27 * 324 / 2)) sq ft at 2\" deep.").font(.callout)
                }
                Card("Greens & browns (Florida sources)", symbol: "leaf") {
                    Text("**Greens (nitrogen):** grass clippings, kitchen scraps, coffee grounds (Starbucks gives them away), spent crops, seaweed (rinsed), chicken or rabbit manure.")
                    Text("**Browns (carbon):** live-oak leaves (they fall in spring), pine straw, shredded cardboard and paper, wood chips (free from tree crews through ChipDrop), sawdust from untreated wood.")
                    Text("**Avoid:** meat, dairy, oils (they draw roof rats and raccoons), diseased or nematode-galled plants, weeds gone to seed, dog or cat waste.")
                }
                .font(.callout)
            }
            .padding()
        }
    }

    private func statusColor(_ s: CompostStatus) -> Color {
        switch s { case .building: .gray; case .active: .orange; case .curing: .yellow; case .finished: .green; case .used: .secondary }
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
                TextField("Volume (cu ft)", value: $batch.volumeCuFt, format: .number)
            }
            Section("Composition") {
                Stepper("Greens: \(batch.greensParts.formatted()) parts", value: $batch.greensParts, in: 0...20, step: 0.5)
                Stepper("Browns: \(batch.brownsParts.formatted()) parts", value: $batch.brownsParts, in: 0...20, step: 0.5)
                LabeledContent("Estimated C:N", value: "\(Int(SoilAnalysis.compostCN(greens: batch.greensParts, browns: batch.brownsParts))):1 (target 25–35)")
                TextField("Ingredients", text: $batch.ingredients, axis: .vertical).lineLimit(2...5)
                Picker("Moisture", selection: $batch.moisture) {
                    ForEach(["Dry", "Wrung-out sponge", "Soggy"], id: \.self) { Text($0) }
                }
            }
            Section("Monitoring") {
                HStack {
                    Slider(value: $temp, in: 50...180, step: 1) { Text("Core temp \(Int(temp))°F") }
                    Button("Log") { batch.lastTempF = temp }
                }
                if let t = batch.lastTempF { LabeledContent("Last reading", value: "\(Int(t))°F") }
                HStack {
                    LabeledContent("Last turned", value: batch.lastTurned?.formatted(date: .abbreviated, time: .omitted) ?? "Never")
                    Button("Turned today") { batch.lastTurned = .now }
                }
            }
            Section("Advice") { Bullets(items: SoilAnalysis.compostAdvice(batch)) }
            Section("Notes") { TextEditor(text: $batch.notes).frame(minHeight: 60) }
            Button("Delete batch", role: .destructive, action: onDelete)
        }
        .formStyle(.grouped)
        .onAppear { temp = batch.lastTempF ?? 120 }
    }
}
