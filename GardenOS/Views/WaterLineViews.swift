import SwiftUI
import SwiftData
import simd

/// A freshly drawn line waiting to be saved.
struct DraftLine: Identifiable {
    let id = UUID()
    let points: [SIMD2<Double>]
}

/// Picks the valve in Home Assistant that runs a line: the ones that look like irrigation, misters first, or any entity id typed in.
struct ValvePicker: View {
    @Environment(HASync.self) private var haSync
    @Binding var entity: String
    @State private var valves: [HASync.ValveInfo] = []
    @State private var loading = false
    @State private var problem: String?

    var body: some View {
        if !valves.isEmpty {
            Picker("Valve in Home Assistant", selection: $entity) {
                ForEach(valves) { v in Text("\(v.name) (\(v.id))").tag(v.id) }
                if !entity.isEmpty, !valves.contains(where: { $0.id == entity }) { Text(entity).tag(entity) }
            }
        }
        TextField("Entity id", text: $entity, prompt: Text("switch.mist_control"))
            .help("The switch or valve that turns this line on, as Home Assistant names it")
        HStack {
            Button(loading ? "Looking…" : "Find Valves in Home Assistant") { Task { await load() } }
                .disabled(loading || !(haSync.state == .connected || haSync.state == .needsUpload))
            if let problem { Text(problem).font(.caption).foregroundStyle(.orange) }
        }
        .task { if valves.isEmpty { await load() } }
    }

    private func load() async {
        guard haSync.state == .connected || haSync.state == .needsUpload else { problem = "Home Assistant isn't connected right now."; return }
        loading = true
        defer { loading = false }
        do {
            valves = try await haSync.irrigationValves()
            problem = valves.isEmpty ? "Nothing in Home Assistant looks like a valve. Type the entity id instead." : nil
            if entity.isEmpty, let first = valves.first { entity = first.id }
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// Name a drawn line, choose its valve and what it waters.
struct WaterLineSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query(sort: \YardPlant.name) private var plants: [YardPlant]
    let points: [SIMD2<Double>]
    let onSaved: (WaterLine) -> Void

    @State private var name = ""
    @State private var kind = WaterKind.mister
    @State private var entity = ""
    @State private var rate = WaterKind.mister.typicalRatePerHour
    @State private var bedIDs: Set<PersistentIdentifier> = []
    @State private var plantIDs: Set<PersistentIdentifier> = []

    private var frame: LocalFrame { Home.frame }
    private var lengthFt: Double { zip(points, points.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } / 0.3048 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("New water line").font(.title2.weight(.semibold))
                    Text("About \(lengthFt.formatted(.number.precision(.fractionLength(0)))) ft long. Say which valve runs it and what it waters; Garden OS can then run it for you and count the water.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            Divider()
            Form {
                Section {
                    TextField("Name", text: $name, prompt: Text("Misters along the side yard"))
                    Picker("Kind", selection: $kind) { ForEach(WaterKind.allCases) { Text($0.label).tag($0) } }
                    TextField("Water put down per hour, in inches", value: $rate, format: .number.precision(.fractionLength(0...2)))
                } footer: {
                    Text("The rate turns minutes into inches of water. \(kind.label) usually put down about \(kind.typicalRatePerHour.formatted()) in an hour; check it with a cup or a rain gauge under the line.")
                }
                Section("Valve") { ValvePicker(entity: $entity) }
                Section {
                    if beds.isEmpty && plants.isEmpty { Text("No beds or plants on record yet.").foregroundStyle(.secondary) }
                    ForEach(beds) { b in
                        Toggle(b.name, isOn: Binding(get: { bedIDs.contains(b.persistentModelID) }, set: { on in if on { bedIDs.insert(b.persistentModelID) } else { bedIDs.remove(b.persistentModelID) } }))
                    }
                    ForEach(plants.filter(\.isActive)) { p in
                        Toggle(p.displayName, isOn: Binding(get: { plantIDs.contains(p.persistentModelID) }, set: { on in if on { plantIDs.insert(p.persistentModelID) } else { plantIDs.remove(p.persistentModelID) } }))
                    }
                } header: {
                    Text("What it waters")
                } footer: {
                    Text("Beds and plants within about 5 ft of the line are ticked already.")
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save Line") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || entity.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
        }
        .frame(width: 560, height: 620)
        .onAppear { preselect() }
        .onChange(of: kind) { rate = kind.typicalRatePerHour }
    }

    private func preselect() {
        let probe = WaterLine(name: "", kind: kind, valveEntity: "", points: points.map { frame.toCoord($0) }, ratePerHour: 1)
        for b in beds where probe.distance(to: frame.toXY(b.coordinate), frame: frame) < max(1.5, max(b.widthFt, b.lengthFt) * 0.3048 / 2 + 0.5) { bedIDs.insert(b.persistentModelID) }
        for p in plants where p.isActive && probe.distance(to: frame.toXY(p.coordinate), frame: frame) < max(1.5, p.spreadFt * 0.3048 / 2 + 0.5) { plantIDs.insert(p.persistentModelID) }
        if name.isEmpty { name = kind == .mister ? "Misters" : kind.label }
    }

    private func save() {
        let line = WaterLine(name: name.trimmingCharacters(in: .whitespaces), kind: kind, valveEntity: entity.trimmingCharacters(in: .whitespaces),
                             points: points.map { frame.toCoord($0) }, ratePerHour: max(0.05, rate))
        context.insert(line)
        for b in beds where bedIDs.contains(b.persistentModelID) { b.waterSwitch = line.valveEntity; b.applicationRateInPerHr = line.ratePerHour }
        for p in plants where plantIDs.contains(p.persistentModelID) { p.waterSwitch = line.valveEntity }
        try? context.save()
        onSaved(line)
        dismiss()
    }
}

/// The side panel for a water line: its valve, what it waters, and the switch to run it.
struct WaterLineInspector: View {
    @Environment(\.modelContext) private var context
    @Bindable var line: WaterLine
    let beds: [GardenBed]
    let plants: [YardPlant]
    let onDone: () -> Void
    let onDelete: () -> Void
    @State private var minutes = 10
    private var runner: WaterRunner { WaterRunner.shared }

    var body: some View {
        Form {
            InspectorHeader(title: line.kind.label, onDone: onDone)
            Section {
                let ends = runner.endTime(for: line.valveEntity)
                if let ends {
                    Label("Running until \(ends.formatted(date: .omitted, time: .shortened))", systemImage: "drop.fill").foregroundStyle(.cyan)
                    Button("Stop Now") { runner.stop(line, beds: beds, context: context) }
                } else {
                    Stepper("Run for \(minutes) min (about \((line.ratePerHour * Double(minutes) / 60).formatted(.number.precision(.fractionLength(2)))) in)", value: $minutes, in: 1...90)
                    Button { runner.noteRun(line, minutes: minutes, beds: beds, context: context) } label: { Label("Run \(line.name) Now", systemImage: "play.fill") }
                        .disabled(!runner.canRun || line.valveEntity.isEmpty)
                        .help(runner.canRun ? "Turns \(line.valveEntity) on through Home Assistant, then off again after \(minutes) minutes, and logs the water"
                                            : "Connect to Home Assistant in Settings to run valves from here")
                }
                if let e = runner.lastError { Text(e).font(.caption).foregroundStyle(.orange) }
            } header: {
                Text("Run it")
            } footer: {
                Text("Each run writes a watering entry for the beds on this line, so the water advice stays right.")
            }
            Section("Line") {
                TextField("Name", text: $line.name)
                Picker("Kind", selection: $line.kind) { ForEach(WaterKind.allCases) { Text($0.label).tag($0) } }
                TextField("Water put down per hour, in inches", value: $line.ratePerHour, format: .number.precision(.fractionLength(0...2)))
            }
            Section("Valve") { ValvePicker(entity: $line.valveEntity) }
            Section {
                ForEach(beds) { b in
                    Toggle(b.name, isOn: Binding(get: { b.waterSwitch == line.valveEntity && !line.valveEntity.isEmpty },
                                                 set: { on in
                        if on { b.waterSwitch = line.valveEntity; b.applicationRateInPerHr = line.ratePerHour }
                        else if b.waterSwitch == line.valveEntity { b.waterSwitch = nil }
                    }))
                }
                ForEach(plants.filter(\.isActive)) { p in
                    Toggle(p.displayName, isOn: Binding(get: { p.waterSwitch == line.valveEntity && !line.valveEntity.isEmpty },
                                                        set: { on in if on { p.waterSwitch = line.valveEntity } else if p.waterSwitch == line.valveEntity { p.waterSwitch = nil } }))
                }
            } header: {
                Text("What it waters")
            }
            Section { Button("Delete Water Line…", role: .destructive, action: onDelete) }
        }
        .formStyle(.grouped)
    }
}
