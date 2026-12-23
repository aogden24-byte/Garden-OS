import SwiftUI
import SwiftData

struct SoilView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SoilProfile.dateAdded) private var soils: [SoilProfile]
    @State private var selectedID: PersistentIdentifier?
    @State private var showBlend = false
    @State private var confirmingDelete = false

    private var selected: SoilProfile? { soils.first { $0.persistentModelID == selectedID } }

    var body: some View {
        SplitPage {
            List(selection: $selectedID) {
                ForEach(SoilSource.allCases) { src in
                    let items = soils.filter { $0.source == src }
                    if !items.isEmpty {
                        Section(src.label) {
                            ForEach(items) { s in
                                ListRow(s.name, subtitle: "\(SoilAnalysis.textureClass(sand: s.sandPct, silt: s.siltPct, clay: s.clayPct).rawValue) · pH \(s.pH.oneDecimal) · \(s.organicMatterPct.oneDecimal)% organic matter")
                                    .tag(s.persistentModelID)
                                    .contextMenu { Button("Delete…", role: .destructive) { selectedID = s.persistentModelID; showBlend = false; confirmingDelete = true } }
                            }
                        }
                    }
                }
            }
            .onDeleteCommand { if selected != nil, !showBlend { confirmingDelete = true } }
            .onChange(of: selectedID) { if selectedID != nil { showBlend = false } }
            .overlay {
                if soils.isEmpty { EmptyHint(title: "No soil logged", symbol: "mountain.2", message: "Add your native yard soil and each load of topsoil or bed mix with the + button.") }
            }
        } detail: {
            if showBlend {
                BlendCalculator(soils: soils)
            } else if let s = selected {
                SoilEditor(soil: s) { confirmingDelete = true }.id(s.persistentModelID)
            } else {
                EmptyHint(title: "Soil profiles", symbol: "mountain.2", message: "Log your native yard soil, each load of imported topsoil or bed mix, and amendments. Assign them to beds for water and pH advice.")
            }
        }
        .toolbar {
            Toggle(isOn: $showBlend) { Label("Mix Calculator", systemImage: "slider.horizontal.3") }
                .help("Estimate the result of blending soils")
            Menu {
                ForEach(SoilSource.allCases) { src in
                    Button(src.label) {
                        let s = SoilProfile(name: "New \(src.label.lowercased())", source: src)
                        switch src {
                        case .importedTopsoil: s.sandPct = 75; s.siltPct = 15; s.clayPct = 10; s.organicMatterPct = 3
                        case .raisedBedMix: s.sandPct = 60; s.siltPct = 25; s.clayPct = 15; s.organicMatterPct = 15; s.pH = 6.5
                        case .potting: s.sandPct = 30; s.siltPct = 60; s.clayPct = 10; s.organicMatterPct = 40; s.pH = 6.2
                        default: break
                        }
                        context.insert(s)
                        try? context.save()
                        showBlend = false
                        selectedID = s.persistentModelID
                    }
                }
            } label: { Label("Add Soil", systemImage: "plus") }
                .help("Add a soil profile")
        }
        .confirmDelete("Delete \(selected?.name ?? "this soil profile")?", message: deleteMessage, isPresented: $confirmingDelete) {
            if let s = selected { selectedID = nil; context.delete(s); try? context.save() }
        }
    }

    private var deleteMessage: String {
        let n = selected?.beds.count ?? 0
        return n == 0 ? "This can't be undone." : "\(n) bed\(n == 1 ? " uses" : "s use") it and will go back to unspecified soil. This can't be undone."
    }
}

struct SoilEditor: View {
    @Bindable var soil: SoilProfile
    let onDelete: () -> Void

    var body: some View {
        Form {
            Section("Source") {
                TextField("Name", text: $soil.name)
                Picker("Type", selection: Binding(get: { soil.source }, set: { soil.source = $0 })) {
                    ForEach(SoilSource.allCases) { Text($0.label).tag($0) }
                }
                TextField("Supplier / origin", text: $soil.supplier)
                DatePicker("Added", selection: $soil.dateAdded, displayedComponents: .date)
                if soil.source != .native {
                    NumberField("Amount (cubic yards)", value: $soil.volumeCuYd, in: 0...1000)
                }
            }
            Section("Composition (texture)") {
                slider("Sand", $soil.sandPct)
                slider("Silt", $soil.siltPct)
                slider("Clay", $soil.clayPct)
                let total = soil.sandPct + soil.siltPct + soil.clayPct
                HStack {
                    Text("Texture: **\(SoilAnalysis.textureClass(sand: soil.sandPct, silt: soil.siltPct, clay: soil.clayPct).rawValue)**")
                    Spacer()
                    if abs(total - 100) > 1 {
                        Button("Scale to 100% (now \(Int(total))%)") {
                            let f = 100 / max(total, 1)
                            soil.sandPct = (soil.sandPct * f).rounded()
                            soil.siltPct = min((soil.siltPct * f).rounded(), 100 - soil.sandPct)
                            soil.clayPct = 100 - soil.sandPct - soil.siltPct
                        }
                    }
                }
                Text("Jar test: shake soil with water in a jar, then measure the layers. Sand settles in 1 min, silt in 2 h, clay in 1–2 days.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Chemistry") {
                HStack { Slider(value: $soil.pH, in: 4...9, step: 0.1) { Text("pH") }; Text(soil.pH.oneDecimal).monospacedDigit().frame(width: 50, alignment: .trailing) }
                HStack { Slider(value: $soil.organicMatterPct, in: 0...100, step: 0.5) { Text("Organic matter") }; Text("\(soil.organicMatterPct.oneDecimal)%").monospacedDigit().frame(width: 50, alignment: .trailing) }
                Toggle("From a lab test", isOn: $soil.labTested)
                optionalField("Nitrogen (ppm)", $soil.nitrogenPPM)
                optionalField("Phosphorus (ppm)", $soil.phosphorusPPM)
                optionalField("Potassium (ppm)", $soil.potassiumPPM)
                optionalField("Calcium (ppm)", $soil.calciumPPM)
                optionalField("Magnesium (ppm)", $soil.magnesiumPPM)
            }
            Section("Recommendations") {
                Bullets(items: SoilAnalysis.advice(for: soil))
                LabeledContent("Water-holding capacity", value: "\(String(format: "%.2f", WaterBalance.awc(for: soil)))\" per inch of soil")
                let crops = CropDatabase.sorted.filter { $0.pH.contains(soil.pH) }
                Text("Crops suited to pH \(soil.pH.oneDecimal): \(crops.map(\.name).joined(separator: ", "))").font(.callout)
            }
            Section("Used in beds") {
                Text(soil.beds.isEmpty ? "Not assigned to any bed" : soil.beds.map(\.name).joined(separator: ", "))
            }
            Section("Notes") { TextEditor(text: $soil.notes).frame(minHeight: 60).accessibilityLabel("Notes") }
            Section { Button("Delete Soil Profile…", role: .destructive, action: onDelete) }
        }
        .detailForm()
    }

    private func slider(_ label: String, _ v: Binding<Double>) -> some View {
        HStack { Slider(value: v, in: 0...100, step: 1) { Text(label) }; Text("\(Int(v.wrappedValue))%").monospacedDigit().frame(width: 50, alignment: .trailing) }
    }

    private func optionalField(_ label: String, _ v: Binding<Double?>) -> some View {
        NumberField(label, optional: v, in: 0...100_000, decimals: 1, prompt: "Not tested")
    }
}

struct BlendCalculator: View {
    let soils: [SoilProfile]
    @State private var parts: [PersistentIdentifier: Double] = [:]

    private var components: [BlendComponent] {
        soils.compactMap { s in (parts[s.persistentModelID] ?? 0) > 0 ? BlendComponent(profile: s, parts: parts[s.persistentModelID]!) : nil }
    }

    var body: some View {
        Form {
            Section("Mix by volume (parts)") {
                Text("Example: 2 parts native sand + 1 part imported topsoil + 1 part compost.").font(.caption).foregroundStyle(.secondary)
                if soils.isEmpty { Text("Add at least one soil profile first.").foregroundStyle(.secondary) }
                ForEach(soils) { s in
                    let n = Int(parts[s.persistentModelID] ?? 0)
                    Stepper(value: Binding(get: { parts[s.persistentModelID] ?? 0 }, set: { parts[s.persistentModelID] = $0 }), in: 0...20) {
                        LabeledContent(s.name, value: "\(n) part\(n == 1 ? "" : "s")")
                    }
                }
                Text("To blend in compost, add it as an Amendment soil profile (about 40–60% organic matter, pH ~7).").font(.caption).foregroundStyle(.secondary)
            }
            if let r = SoilAnalysis.blend(components) {
                Section("Estimated result") {
                    LabeledContent("Texture", value: r.texture.rawValue)
                    LabeledContent("Sand / silt / clay", value: "\(Int(r.sand))% / \(Int(r.silt))% / \(Int(r.clay))%")
                    LabeledContent("Organic matter", value: "\(r.om.oneDecimal)%")
                    LabeledContent("pH (approx.)", value: r.pH.oneDecimal)
                    Bullets(items: SoilAnalysis.advice(sand: r.sand, silt: r.silt, clay: r.clay, om: r.om, pH: r.pH))
                }
            } else if !soils.isEmpty {
                Section { Text("Give at least one soil a part to see the blend.").foregroundStyle(.secondary) }
            }
            if !components.isEmpty {
                Section("Fill volume") {
                    Text("4×8 ft bed at 12\" deep ≈ 1.2 cu yd · 4×8 ft at 18\" ≈ 1.8 cu yd · 1 cu yd = 27 cu ft").font(.callout)
                }
            }
        }
        .detailForm()
    }
}
