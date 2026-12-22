import SwiftUI
import SwiftData

struct BedsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var soils: [SoilProfile]
    @Query private var obstructions: [Obstruction]
    @State private var selected: GardenBed?

    var body: some View {
        HSplitView {
            List(selection: $selected) {
                ForEach(beds) { bed in
                    VStack(alignment: .leading) {
                        Text(bed.name).bold()
                        Text("\(Int(bed.widthFt))×\(Int(bed.lengthFt)) ft · \(bed.activePlantings.count) active").font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(bed)
                }
                .onDelete { idx in idx.map { beds[$0] }.forEach(context.delete) }
            }
            .frame(minWidth: 220, maxWidth: 300)
            .overlay { if beds.isEmpty { EmptyHint(title: "No beds", symbol: "square.dashed", message: "Add beds on the Sun Map so sun hours are computed for them, or use + here.") } }

            Group {
                if let bed = selected { BedDetail(bed: bed, soils: soils, casters: obstructions.map { ShadeCaster($0, frame: Home.frame) }) }
                else { EmptyHint(title: "Select a bed", symbol: "square.grid.2x2", message: "Pick a bed to log plantings, harvests and yield.") }
            }
            .frame(minWidth: 500, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Beds & Plantings")
        .toolbar {
            Button {
                // Place near home, offset so new beds don't stack exactly.
                let c = Home.frame.toCoord(SIMD2(Double(beds.count) * 3, -10))
                let b = GardenBed(name: "Bed \(beds.count + 1)", latitude: c.latitude, longitude: c.longitude)
                b.soil = soils.first
                context.insert(b)
                selected = b
            } label: { Label("Add bed", systemImage: "plus") }
        }
    }
}

struct BedDetail: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SunZone.sortOrder) private var zones: [SunZone]
    @Bindable var bed: GardenBed
    let soils: [SoilProfile]
    let casters: [ShadeCaster]
    @Query private var seeds: [SeedPacket]
    @State private var adding = false

    var body: some View {
        Form {
            Section("Bed") {
                TextField("Name", text: $bed.name)
                HStack {
                    Stepper("Width \(Int(bed.widthFt)) ft", value: $bed.widthFt, in: 1...50)
                    Stepper("Length \(Int(bed.lengthFt)) ft", value: $bed.lengthFt, in: 1...100)
                }
                Toggle("Raised bed", isOn: $bed.isRaised)
                Picker("Soil", selection: $bed.soil) {
                    Text("Unspecified").tag(SoilProfile?.none)
                    ForEach(soils) { Text($0.name).tag(Optional($0)) }
                }
                Picker("Measured sun zone", selection: $bed.sunZone) {
                    Text("None (use shade model)").tag(SunZone?.none)
                    ForEach(zones) { Text("\($0.area): \($0.name)").tag(Optional($0)) }
                }
                let cool = SunExposure.bedSunHours(bed, frame: Home.frame, period: .coolSeason, casters: casters)
                let spring = SunExposure.bedSunHours(bed, frame: Home.frame, period: .springSeason, casters: casters)
                LabeledContent("Modeled sun: cool / spring season", value: "\(cool.oneDecimal) h / \(spring.oneDecimal) h")
                if let z = bed.sunZone {
                    let m = Calendar.current.component(.month, from: .now)
                    LabeledContent("Measured this month (\(z.name))", value: z.hours(month: m).map { "\($0.oneDecimal) h · \(z.window(month: m) ?? "")" } ?? "Unknown")
                }
            }
            Section {
                ForEach(bed.plantings.sorted { $0.datePlanted > $1.datePlanted }) { p in PlantingRow(p: p) }
                if bed.plantings.isEmpty { Text("Nothing planted yet").foregroundStyle(.secondary) }
            } header: {
                HStack {
                    Text("Plantings")
                    Spacer()
                    Button("Add planting") { adding = true }
                }
            }
            Section("Rotation history") {
                let families = bed.plantings.sorted { $0.datePlanted > $1.datePlanted }.compactMap { p in p.crop.map { "\(p.datePlanted.formatted(.dateTime.month().year())): \($0.family.rawValue)" } }
                Text(families.isEmpty ? "—" : families.prefix(6).joined(separator: "\n")).font(.callout)
                Text("Don't follow a crop with one from the same family for 2–3 seasons. That breaks pest and disease cycles, which is especially important for nematodes in Florida sand.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Notes") { TextEditor(text: $bed.notes).frame(minHeight: 60) }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $adding) { AddPlantingSheet(bed: bed, seeds: seeds) }
    }
}

struct PlantingRow: View {
    @Bindable var p: Planting
    @State private var harvestLbs = 0.0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(p.crop?.name ?? p.cropID).bold()
                if !p.variety.isEmpty { Text(p.variety).foregroundStyle(.secondary) }
                Spacer()
                Toggle("Active", isOn: $p.isActive).toggleStyle(.switch).controlSize(.small)
            }
            HStack(spacing: 14) {
                Text("Planted \(p.datePlanted.formatted(date: .abbreviated, time: .omitted)) · day \(p.daysSincePlanting)")
                if let h = p.expectedHarvest { Text("Harvest ≈ \(h.formatted(.dateTime.month().day()))") }
                Text("Qty \(p.quantity)")
                Text("Yield \(p.yieldLbs.oneDecimal) lb ≈ \(Finance.value(of: p).currency)").foregroundStyle(.green)
            }
            .font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField("lb", value: $harvestLbs, format: .number).frame(width: 60)
                Button("Log harvest") { p.yieldLbs += harvestLbs; p.modelContext?.insert(HarvestLog(lbs: harvestLbs, planting: p)); harvestLbs = 0 }.disabled(harvestLbs <= 0)
                if p.isActive { Button("Finished") { p.isActive = false; p.harvestEnded = .now } }
            }
            .controlSize(.small)
        }
    }
}

struct AddPlantingSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let bed: GardenBed
    let seeds: [SeedPacket]
    @State private var cropID = CropDatabase.sorted.first!.id
    @State private var variety = ""
    @State private var date = Date()
    @State private var qty = 1
    @State private var seedPacket: SeedPacket?
    @State private var seedsUsed = 0.0

    var body: some View {
        Form {
            Picker("Crop", selection: $cropID) { ForEach(CropDatabase.sorted) { Text($0.name).tag($0.id) } }
            TextField("Variety", text: $variety)
            DatePicker("Date planted", selection: $date, displayedComponents: .date)
            Stepper("Plants / row-feet: \(qty)", value: $qty, in: 1...500)
            let matching = seeds.filter { $0.cropID == cropID }
            if !matching.isEmpty {
                Picker("From seed vault", selection: $seedPacket) {
                    Text("Don't deduct").tag(SeedPacket?.none)
                    ForEach(matching) { s in Text("\(s.variety.isEmpty ? s.displayName : s.variety) (\(s.packedForYear))").tag(Optional(s)) }
                }
                if let s = seedPacket {
                    TextField("Amount used (\(s.unit.label))", value: $seedsUsed, format: .number)
                }
            }
            if let c = CropDatabase.crop(cropID) {
                let m = Calendar.current.component(.month, from: date)
                if !c.isPlantable(month: m) {
                    Label("Outside the Central Florida window (\(c.plantMonthsText))", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                Text(c.tip).font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    let p = Planting(cropID: cropID, variety: variety.isEmpty ? (seedPacket?.variety ?? "") : variety, datePlanted: date, quantity: qty, bed: bed)
                    context.insert(p)
                    if let s = seedPacket { s.quantity = max(0, s.quantity - seedsUsed) }
                    dismiss()
                }
            }
        }
    }
}
