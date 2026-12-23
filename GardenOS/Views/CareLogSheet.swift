import SwiftUI
import SwiftData
import simd

/// What an update is about.
enum CareTarget {
    case bed(GardenBed)
    case plant(YardPlant)
}

/// "Log an Update…": how it's growing, a pest you spotted (with what to do about it), a feeding, a treatment, a
/// pruning or a note. Garden OS turns these into the next steps and keeps them as history.
struct CareLogSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var app
    let target: CareTarget

    @State private var kind = CareKind.growth
    @State private var planting: Planting?
    @State private var pestFilter = ""
    @State private var pest: Pest?
    @State private var note = ""
    @State private var date = Date.now
    @State private var heightFt = 0.0
    @State private var updateSize = true

    private var bed: GardenBed? { if case .bed(let b) = target { return b } else { return nil } }
    private var plant: YardPlant? { if case .plant(let p) = target { return p } else { return nil } }
    private var activePlantings: [Planting] { bed?.activePlantings.sorted { $0.datePlanted > $1.datePlanted } ?? [] }
    private var aboutName: String {
        if let plant { return plant.displayName }
        if let planting { return "the \(planting.crop?.name.lowercased() ?? planting.cropID) in \(bed?.name ?? "the bed")" }
        return bed?.name ?? "the garden"
    }
    /// Pests worth listing: the crop's own first, then everything that isn't a helper.
    private var pestChoices: [Pest] {
        let crop = planting?.crop
        let terms = pestFilter.lowercased().trimmingCharacters(in: .whitespaces)
        return PestDatabase.all
            .filter { $0.kind != .beneficial && (terms.isEmpty || $0.name.lowercased().contains(terms) || $0.signs.lowercased().contains(terms)) }
            .sorted { a, b in
                let ao = crop.map { $0.pests.contains(a.id) } ?? false, bo = crop.map { $0.pests.contains(b.id) } ?? false
                return ao != bo ? ao : a.name < b.name
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Log an update about \(aboutName)").font(.title2.weight(.semibold))
                    Text("Garden OS uses what you write here: feedings set the next reminder, a pest report brings up what to do and a check-up a few days later.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            Divider()
            Form {
                if activePlantings.count > 0 {
                    Section {
                        Picker("About", selection: $planting) {
                            Text("The whole bed").tag(Planting?.none)
                            ForEach(activePlantings) { p in Text(p.crop?.name ?? p.cropID).tag(Optional(p)) }
                        }
                    }
                }
                Section("What happened") {
                    Picker("What happened", selection: $kind) {
                        ForEach(CareKind.allCases) { k in Label(k.label, systemImage: k.symbol).tag(k) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                if kind == .pest || kind == .treated {
                    Section(kind == .pest ? "Which pest or disease" : "Which pest or disease you treated") {
                        FilterField(prompt: "Find by name or by what you see", text: $pestFilter)
                        List(selection: Binding(get: { pest?.id }, set: { id in pest = id.flatMap(PestDatabase.pest) })) {
                            ForEach(pestChoices) { p in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.name)
                                    Text(p.signs).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                                .tag(p.id)
                            }
                        }
                        .frame(height: 170)
                    }
                    if let p = pest, kind == .pest { advice(p) }
                }
                if kind == .growth, plant != nil {
                    Section("Size now") {
                        TextField("Height, in feet", value: $heightFt, format: .number.precision(.fractionLength(0...1)))
                        Toggle("Update its size on the map", isOn: $updateSize)
                    }
                }
                Section {
                    TextEditor(text: $note).frame(minHeight: 70).accessibilityLabel("Note")
                    DatePicker("When", selection: $date, in: ...Date.now, displayedComponents: .date)
                } header: {
                    Text("Note")
                } footer: {
                    Text(kind.prompt)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save Update") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(((kind == .pest || kind == .treated) && pest == nil) || (kind == .note && note.trimmingCharacters(in: .whitespaces).isEmpty))
            }
            .padding(16)
        }
        .frame(width: 600, height: 640)
        .onAppear {
            prefill()
            #if DEBUG
            // `-uiCareKind pest -uiCarePest aphid`: open on a kind, with a pest picked, for screen captures.
            if let k = UserDefaults.standard.string(forKey: "uiCareKind").flatMap(CareKind.init(rawValue:)) {
                kind = k
                pest = UserDefaults.standard.string(forKey: "uiCarePest").flatMap(PestDatabase.pest)
            }
            #endif
        }
        .onChange(of: kind) { prefill() }
        .onChange(of: planting) { prefill() }
    }

    /// What to do about the pest, right where you report it.
    private func advice(_ p: Pest) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                if !p.mechanical.isEmpty { adviceBlock("Do first", p.mechanical) }
                if !p.biological.isEmpty { adviceBlock("Helpers on your side", p.biological) }
                if !p.organic.isEmpty { adviceBlock("If that isn't enough", p.organic.map { "\($0.product): \($0.note)" }) }
                Button("Save and Open the Full Guide") {
                    save()
                    app.open(.pest(p.id))
                }
                .buttonStyle(.link)
            }
        } header: {
            Text("What to do about \(p.name.lowercased())")
        } footer: {
            Text("Saving adds a to-do to deal with it, and a reminder to look again a few days after you treat it.")
        }
    }

    private func adviceBlock(_ title: String, _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline.weight(.semibold))
            ForEach(items, id: \.self) { s in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•").accessibilityHidden(true)
                    Text(s).fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout)
            }
        }
    }

    /// Starting values that save typing: the plant's current height, the fertilizer it wants.
    private func prefill() {
        if let plant, heightFt == 0 { heightFt = plant.heightFt }
        if kind == .fed, note.isEmpty {
            if let plant, let f = CareAdvisor.feeding(for: plant) { note = f.what.prefix(1).uppercased() + f.what.dropFirst() }
            else if let c = planting?.crop, let f = CareAdvisor.feeding(for: c) { note = f.what }
        }
    }

    private func save() {
        let e = CareEvent(kind: kind, date: date, note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                          pestID: (kind == .pest || kind == .treated) ? pest?.id : nil,
                          heightFt: kind == .growth && plant != nil && heightFt > 0 ? heightFt : nil,
                          bed: bed, planting: planting, plant: plant)
        context.insert(e)
        if let plant, kind == .growth, updateSize, heightFt > 0 { plant.heightFt = heightFt }
        try? context.save()
        dismiss()
    }
}

/// The last few things logged about a bed or plant, newest first, with waterings mixed in.
struct CareHistorySection: View {
    let events: [CareEvent]
    var waterLogs: [WaterLog] = []

    private struct Row: Identifiable {
        let id: String
        let date: Date
        let symbol: String
        let text: String
    }

    private var rows: [Row] {
        let care = events.map { Row(id: "c-\($0.createdAt.timeIntervalSince1970)-\($0.date.timeIntervalSince1970)", date: $0.date, symbol: $0.kind.symbol, text: $0.summary) }
        let water = waterLogs.map { Row(id: "w-\($0.date.timeIntervalSince1970)-\($0.inches)", date: $0.date, symbol: "drop.fill", text: "Watered \($0.inches.formatted(.number.precision(.fractionLength(0...2)))) in" + ($0.note.hasPrefix("From the To-Do") || $0.note.isEmpty ? "" : ": \($0.note)")) }
        return (care + water).sorted { $0.date > $1.date }
    }

    var body: some View {
        Section("History") {
            if rows.isEmpty {
                Text("Nothing logged yet. Use Log an Update to note growth, pests, feedings and pruning.").foregroundStyle(.secondary)
            }
            ForEach(rows.prefix(12)) { r in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: r.symbol).foregroundStyle(Color.accentColor).frame(width: 18).accessibilityHidden(true)
                    Text(r.text).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Text(r.date.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary).font(.callout)
                }
            }
        }
    }
}
