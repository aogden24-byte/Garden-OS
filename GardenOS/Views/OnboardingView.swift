import SwiftUI
import SwiftData
import MapKit

/// Guided setup. Each step writes its answers straight into the system (profile, obstructions, zones, beds,
/// soil, seeds, expenses) when you press Next.
struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var app
    @Environment(WeatherService.self) private var weather
    @Query(sort: \SunZone.sortOrder) private var zones: [SunZone]
    @Query private var soils: [SoilProfile]
    @Query private var obstructions: [Obstruction]
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var seeds: [SeedPacket]

    @State private var profile = GardenProfile.current
    @AppStorage("homeAddress") private var address = Home.defaultAddress
    @AppStorage("homeLat") private var lat = Home.defaultLat
    @AppStorage("homeLon") private var lon = Home.defaultLon
    @AppStorage("waterRatePerKgal") private var waterRate = Finance.defaultWaterRatePerKgal

    // Step-local drafts
    @State private var bedDrafts: [BedDraft] = []
    @State private var hasSoilTest = false
    @State private var nativePH = 6.0
    @State private var nativeOM = 1.0
    @State private var nativeSand = 94.0
    @State private var importedSoil = false
    @State private var importedName = "Imported raised-bed mix"
    @State private var importedSupplier = ""
    @State private var importedYards = 1.0
    @State private var importedPH = 6.5
    @State private var importedOM = 15.0
    @State private var seedPicks: Set<String> = []
    @State private var seedYear = Calendar.current.component(.year, from: .now) - 1
    @State private var spend: [ExpenseCategory: Double] = [:]
    @State private var panelHeight = 3.0

    private var step: OnboardingStep { OnboardingStep(rawValue: app.onboardingStep) ?? .welcome }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { content }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            footer
        }
        .frame(width: 760, height: 640)
        .onAppear(perform: loadDrafts)
    }

    // MARK: Chrome

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(step.title, systemImage: step.symbol).font(.title2.bold())
                Spacer()
                Text("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count)").foregroundStyle(.secondary)
            }
            ProgressView(value: Double(step.rawValue), total: Double(OnboardingStep.allCases.count - 1))
        }
        .padding(20)
    }

    private var footer: some View {
        HStack {
            Button("Close") { save(); dismiss() }
            Spacer()
            if step != .welcome { Button("Back") { go(-1) } }
            if step != .done && step != .welcome { Button("Skip") { go(1) } }
            Button(step == .done ? "Finish" : step == .welcome ? "Start" : "Save & Next") {
                apply(step)
                if step == .done { profile.onboardingCompleted = true; save(); dismiss() } else { go(1) }
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
    }

    private func go(_ d: Int) {
        let n = min(max(step.rawValue + d, 0), OnboardingStep.allCases.count - 1)
        app.onboardingStep = n
        profile.lastStep = n
        save()
    }

    private func save() { GardenProfile.current = profile }

    // MARK: Steps

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: welcome
        case .location: location
        case .house: house
        case .panels: panels
        case .beds: bedsStep
        case .soil: soilStep
        case .water: waterStep
        case .seeds: seedsStep
        case .goals: goalsStep
        case .spending: spendingStep
        case .trees: treesStep
        case .claude: ClaudeConnectView(compact: true)
        case .done: doneStep
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Garden OS turns your yard, soil, weather, seeds and the Almanac into one daily plan. Here's the loop:")
            ForEach([
                ("sun.max.fill", "Light", "The Sun Map and your measured sun zones show how many hours of direct sun each spot gets, month by month."),
                ("mountain.2.fill", "Soil & water", "Soil texture and organic matter set how much water each bed holds. Daily rain and evapotranspiration say when to water and how much."),
                ("calendar", "Timing", "UF/IFAS Central Florida windows, Old Farmer's Almanac dates and moon signs say what to plant when."),
                ("archivebox.fill", "Inventory", "Your seed vault and goals decide which crops get the best spots."),
                ("list.number", "Action", "What to Do Next turns all of it into an ordered to-do list every day."),
                ("dollarsign.circle.fill", "Return", "Harvest weights and expenses show whether the garden pays off."),
            ], id: \.1) { icon, title, text in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: icon).font(.title2).frame(width: 34).foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading) { Text(title).bold(); Text(text).foregroundStyle(.secondary) }
                }
            }
            Text("The next steps ask what the system needs to know, about 10 minutes in all. Every answer is saved as you go, you can skip anything, and you can come back from **Setup Progress** at any time.")
                .padding(12).background(.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private var location: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Is this your garden? Weather, sun position and the satellite map use these coordinates.")
            Form {
                TextField("Address", text: $address)
                TextField("Latitude", value: $lat, format: .number.precision(.fractionLength(6)))
                TextField("Longitude", value: $lon, format: .number.precision(.fractionLength(6)))
            }
            .formStyle(.grouped).frame(height: 170)
            Map(initialPosition: .camera(.init(centerCoordinate: .init(latitude: lat, longitude: lon), distance: 250))) {
                Marker("Home", coordinate: .init(latitude: lat, longitude: lon))
            }
            .mapStyle(.imagery)
            .frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private var house: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rough numbers are fine. This creates the house and the 8 ft NE fence as shade sources on the Sun Map, centered on your address pin. You can drag-adjust them on the map later.")
            Form {
                Stepper("Front of house (street side) width: \(Int(profile.houseFrontageFt)) ft", value: $profile.houseFrontageFt, in: 20...150)
                Stepper("Depth, front to back: \(Int(profile.houseDepthFt)) ft", value: $profile.houseDepthFt, in: 20...120)
                Stepper("Roof peak height: \(Int(profile.houseHeightFt)) ft", value: $profile.houseHeightFt, in: 8...45)
                Text("One story: about 15–18 ft at the peak. Two story: about 25–28 ft.").font(.caption).foregroundStyle(.secondary)
                Stepper("NE side-yard width, house to fence: \(Int(profile.sideYardWidthFt)) ft", value: $profile.sideYardWidthFt, in: 3...60)
                Stepper("NE fence height: \(Int(profile.fenceHeightFt)) ft", value: $profile.fenceHeightFt, in: 3...12)
                LabeledContent("Wall orientation", value: "Faces \(Int(profile.neBearing))° / \(Int(profile.seBearing))° / 230° / 320° (from your sun profile)")
            }
            .formStyle(.grouped)
        }
    }

    private var panels: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your NE side-yard measurements from the Home Assistant panels are loaded as four sun zones. Plants between the house and the fence panels can shade the panels, so the system needs the height of the panels' **lower edge** to keep tall crops out.")
            Form {
                Toggle("I don't know yet (I'll check with Andrew)", isOn: $profile.panelHeightUnknown)
                if !profile.panelHeightUnknown {
                    Stepper("Panel lower edge: \(panelHeight.oneDecimal) ft above ground", value: $panelHeight, in: 0.5...10, step: 0.5)
                }
            }
            .formStyle(.grouped).frame(height: 110)
            Card("What your measurements mean", symbol: "sun.max.fill") {
                ZoneChart(zones: zones)
                Bullets(items: [
                    "Oct–Feb: 1–3.5 h of direct sun, so the side yard can't be the main winter vegetable garden.",
                    "Apr–Aug: 6–7 h at the fence, good for heat-loving summer crops.",
                    "Fence SE end: the best winter light in the side yard (3.5 h).",
                ]).font(.callout)
            }
        }
    }

    private var bedsStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("List your existing or planned beds. Beds in the NE side yard are linked to your measured sun zone and placed between the house and fence from the dimensions you gave. Other beds are placed in that part of the yard. Fine-tune positions on the Sun Map.")
            if !beds.isEmpty {
                Text("Already in the system: \(beds.map(\.name).joined(separator: ", "))").font(.callout).foregroundStyle(.secondary)
            }
            ForEach($bedDrafts) { $d in
                HStack {
                    TextField("Name", text: $d.name).frame(width: 130)
                    Picker("", selection: $d.location) { ForEach(BedLocation.allCases) { Text($0.label).tag($0) } }.labelsHidden().frame(width: 250)
                    TextField("W", value: $d.width, format: .number).frame(width: 40)
                    Text("×")
                    TextField("L", value: $d.length, format: .number).frame(width: 40)
                    Text("ft")
                    Toggle("Raised", isOn: $d.raised).toggleStyle(.checkbox)
                    Button { bedDrafts.removeAll { $0.id == d.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                }
            }
            Button { bedDrafts.append(BedDraft(name: "Bed \(beds.count + bedDrafts.count + 1)")) } label: { Label("Add a bed", systemImage: "plus") }
            Text("Beds are created when you press Save & Next.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var soilStep: some View {
        Form {
            Section("Native yard soil") {
                Toggle("I have a soil test (UF/IFAS or other lab)", isOn: $hasSoilTest)
                if hasSoilTest {
                    HStack { Text("pH"); Slider(value: $nativePH, in: 4...9, step: 0.1); Text(nativePH.oneDecimal).frame(width: 34) }
                    HStack { Text("Organic matter"); Slider(value: $nativeOM, in: 0...15, step: 0.5); Text("\(nativeOM.oneDecimal)%").frame(width: 44) }
                    HStack { Text("Sand"); Slider(value: $nativeSand, in: 40...100, step: 1); Text("\(Int(nativeSand))%").frame(width: 44) }
                } else {
                    Text("Keeping the Orlando sand estimate: 94% sand, 1% organic matter, pH 6.0. What to Do Next will remind you to get a test (kits at Orange County Extension, 6021 S Conway Rd).")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section("Soil you've brought in") {
                Toggle("I've imported topsoil or a bed mix", isOn: $importedSoil)
                if importedSoil {
                    TextField("Name", text: $importedName)
                    TextField("Supplier", text: $importedSupplier)
                    Stepper("Volume: \(importedYards.oneDecimal) cu yd", value: $importedYards, in: 0.25...50, step: 0.25)
                    HStack { Text("pH (bag or supplier)"); Slider(value: $importedPH, in: 4...9, step: 0.1); Text(importedPH.oneDecimal).frame(width: 34) }
                    HStack { Text("Organic matter"); Slider(value: $importedOM, in: 0...60, step: 1); Text("\(Int(importedOM))%").frame(width: 44) }
                    Text("Raised beds will be assigned this mix, and in-ground beds the native soil.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var waterStep: some View {
        Form {
            Picker("How do you water?", selection: $profile.irrigation) {
                ForEach(IrrigationMethod.allCases) { Text("\($0.label): about \(Int($0.efficiency * 100))% reaches roots").tag($0) }
            }
            .pickerStyle(.radioGroup)
            Toggle("Beds are mulched (2–3\" pine straw, leaves, chips)", isOn: $profile.mulched)
            Toggle("I have a rain gauge", isOn: $profile.hasRainGauge)
            HStack {
                Text("Water + sewer rate")
                TextField("", value: $waterRate, format: .number).frame(width: 60)
                Text("$ per 1,000 gal (see your utility bill; about $6 is typical in Orlando)").foregroundStyle(.secondary)
            }
            Text("Used in the math: recommended amounts are grossed up for your method's losses, logged watering counts only the share that reaches the roots, mulch lowers daily water use, and your rate prices irrigation in Finances.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private var seedsStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Check the crops you have seed for. Each check adds one packet to the vault, and you can fill in varieties and amounts in Seed Vault later.")
            Stepper("Packed for / saved in: \(String(seedYear))", value: $seedYear, in: 2010...2100)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 6) {
                ForEach(CropDatabase.sorted) { c in
                    let have = seeds.contains { $0.cropID == c.id }
                    Toggle(isOn: Binding(get: { seedPicks.contains(c.id) || have }, set: { on in
                        if on { seedPicks.insert(c.id) } else { seedPicks.remove(c.id) }
                    })) { Text(c.name + (have ? " ✓" : "")) }
                    .toggleStyle(.checkbox)
                    .disabled(have)
                }
            }
        }
    }

    private var goalsStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Main goal", selection: $profile.goal) { ForEach(GardenGoal.allCases) { Text($0.label).tag($0) } }
                .pickerStyle(.radioGroup)
            Text("Favorites are boosted in recommendations, and crops to avoid are hidden. Click to cycle: none → ★ favorite → ✕ avoid.")
                .font(.callout).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 6) {
                ForEach(CropDatabase.sorted) { c in
                    let fav = profile.favoriteCrops.contains(c.id), avoid = profile.avoidCrops.contains(c.id)
                    Button {
                        if fav { profile.favoriteCrops.removeAll { $0 == c.id }; profile.avoidCrops.append(c.id) }
                        else if avoid { profile.avoidCrops.removeAll { $0 == c.id } }
                        else { profile.favoriteCrops.append(c.id) }
                    } label: {
                        Text("\(fav ? "★ " : avoid ? "✕ " : "")\(c.name)")
                            .foregroundStyle(fav ? Color.orange : avoid ? Color.secondary : Color.primary)
                            .strikethrough(avoid)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var spendingStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Rough totals for what you've already put into the garden. These become starting expenses for the ROI math, and you can itemize later in Finances.")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(ExpenseCategory.allCases) { c in
                    GridRow {
                        Label(c.label, systemImage: c.symbol)
                        TextField("$0", value: Binding(get: { spend[c] }, set: { spend[c] = $0 }), format: .number).frame(width: 90)
                        Text(c.defaultLifespanYears > 1 ? "spread over \(c.defaultLifespanYears) yr" : "one season").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var treesStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Trees can't be entered from a form, because you need to see them. After setup, open **Sun Map**, choose **Add tree**, and click each canopy you see on the satellite image, including the neighbor's large trees beyond the NE fence. Match the circle to the canopy and enter a rough height.")
            Bullets(items: [
                "Live oak: 40–60 ft. Slash or longleaf pine: 50–80 ft. Sabal palm: 30–50 ft.",
                "Then check Sun Zones → Calibrate. If the model shows more sun than your panels measured, raise the tree heights.",
            ])
            Button("Open Sun Map after setup") { app.showOnboarding = false }
        }
    }

    private var doneStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            let i = ActionInputs(beds: beds, seeds: seeds, soils: soils, obstructions: obstructions, zones: zones, compost: [], plantings: [], gauge: [])
            let steps = SetupProgress.steps(i)
            Text("\(steps.filter(\.done).count) of \(steps.count) setup items complete.").font(.title3.bold())
            ForEach(steps) { s in
                Label(s.title, systemImage: s.done ? "checkmark.circle.fill" : "circle").foregroundStyle(s.done ? .green : .secondary)
            }
            Text("From here, open **What to Do Next** each day and work top to bottom. The **Education** section has a full guide to every screen.")
        }
    }

    // MARK: Apply answers

    private func loadDrafts() {
        if bedDrafts.isEmpty && beds.isEmpty {
            bedDrafts = [BedDraft(name: "Side bed 1", location: .sideFence, width: 3, length: 8, raised: true),
                         BedDraft(name: "Back bed 1", location: .backYard, width: 4, length: 8, raised: true)]
        }
        if let h = profile.panelLowerEdgeFt { panelHeight = h }
        if let native = soils.first(where: { $0.source == .native }) {
            nativePH = native.pH; nativeOM = native.organicMatterPct; nativeSand = native.sandPct; hasSoilTest = native.labTested
        }
    }

    private func apply(_ s: OnboardingStep) {
        switch s {
        case .welcome, .trees, .done: break
        case .location:
            profile.locationConfirmed = true
            Task { await weather.refresh(latitude: lat, longitude: lon) }
        case .house: applyHouse()
        case .panels:
            profile.panelLowerEdgeFt = profile.panelHeightUnknown ? nil : panelHeight
            for z in zones where z.panelShadeRisk { z.maxPlantHeightFt = profile.panelLowerEdgeFt }
        case .beds: applyBeds()
        case .soil: applySoil()
        case .water: profile.waterQuestionsAnswered = true
        case .seeds:
            for id in seedPicks where !seeds.contains(where: { $0.cropID == id }) {
                let p = SeedPacket(cropID: id, quantity: 1, unit: .packets, packedForYear: seedYear)
                p.notes = "Added during setup"
                context.insert(p)
            }
            seedPicks = []
            profile.seedsAnswered = true
        case .goals: profile.goalsAnswered = true
        case .spending:
            for (c, amt) in spend where amt > 0 {
                let e = Expense(category: c, item: "\(c.label) to date (setup estimate)", amount: amt)
                e.notes = "Entered during guided setup"
                context.insert(e)
            }
            spend = [:]
            profile.spendingAnswered = true
        case .claude: profile.claudeAnswered = true
        }
        try? context.save()
        save()
    }

    private func applyHouse() {
        let home = Home.coordinate
        let houseObs = obstructions.first { $0.name == "House (setup)" } ?? {
            let o = Obstruction(name: "House (setup)", kind: .building, latitude: home.latitude, longitude: home.longitude, heightFt: 16)
            context.insert(o); return o
        }()
        // Rectangle length runs along the rotation bearing (toward the NE wall), so length = frontage.
        houseObs.latitude = home.latitude; houseObs.longitude = home.longitude
        houseObs.heightFt = profile.houseHeightFt
        houseObs.lengthFt = profile.houseFrontageFt
        houseObs.widthFt = profile.houseDepthFt
        houseObs.rotationDeg = profile.houseRotationDeg

        let fc = GardenProfile.offset(home, bearing: profile.neBearing, feet: profile.houseFrontageFt / 2 + profile.sideYardWidthFt)
        let fence = obstructions.first { $0.name == "NE fence (setup)" } ?? {
            let o = Obstruction(name: "NE fence (setup)", kind: .fence, latitude: fc.latitude, longitude: fc.longitude, heightFt: 8)
            context.insert(o); return o
        }()
        fence.latitude = fc.latitude; fence.longitude = fc.longitude
        fence.heightFt = profile.fenceHeightFt
        fence.lengthFt = 0.5
        fence.widthFt = profile.houseDepthFt + 20
        fence.rotationDeg = profile.houseRotationDeg
        profile.houseTraced = true
    }

    private func applyBeds() {
        var counts: [BedLocation: Int] = [:]
        let native = soils.first { $0.source == .native }
        let mix = soils.first { $0.source == .raisedBedMix || $0.source == .importedTopsoil }
        for d in bedDrafts where !d.name.trimmingCharacters(in: .whitespaces).isEmpty {
            let idx = counts[d.location, default: 0]
            counts[d.location] = idx + 1
            let (c, rot) = profile.placement(for: d.location, index: idx)
            let b = GardenBed(name: d.name, latitude: c.latitude, longitude: c.longitude, widthFt: d.width, lengthFt: d.length,
                              rotationDeg: rot, isRaised: d.raised, notes: "Placed by guided setup (\(d.location.label)). Adjust on the Sun Map.")
            b.soil = d.raised ? (mix ?? native) : native
            if let zn = d.location.zoneName { b.sunZone = zones.first { $0.name == zn } }
            context.insert(b)
        }
        bedDrafts = []
    }

    private func applySoil() {
        if let native = soils.first(where: { $0.source == .native }) {
            if hasSoilTest {
                native.pH = nativePH; native.organicMatterPct = nativeOM
                native.sandPct = nativeSand
                let rest = max(0, 100 - nativeSand)
                native.siltPct = rest / 2; native.clayPct = rest / 2
                native.labTested = true
                native.name = "Native yard soil (tested)"
            }
        }
        if importedSoil {
            let s = SoilProfile(name: importedName, source: .raisedBedMix, sandPct: 60, siltPct: 25, clayPct: 15, organicMatterPct: importedOM, pH: importedPH)
            s.supplier = importedSupplier
            s.volumeCuYd = importedYards
            context.insert(s)
            for b in beds where b.isRaised && (b.soil == nil || b.soil?.source == .native) { b.soil = s }
            importedSoil = false
        }
        profile.soilAnswered = true
    }
}

struct BedDraft: Identifiable {
    let id = UUID()
    var name: String
    var location: BedLocation = .backYard
    var width = 4.0
    var length = 8.0
    var raised = true
}

// MARK: - Setup Progress screen

struct SetupProgressView: View {
    @Environment(AppState.self) private var app
    private var q = ActionQueries()

    var body: some View {
        let steps = SetupProgress.steps(q.inputs)
        let done = steps.filter(\.done).count
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 20) {
                    Gauge(value: Double(done), in: 0...Double(steps.count)) {
                        Text("Setup")
                    } currentValueLabel: { Text("\(Int(Double(done) / Double(steps.count) * 100))%") }
                    .gaugeStyle(.accessoryCircularCapacity).scaleEffect(1.6).frame(width: 80, height: 80)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(done) of \(steps.count) setup items complete").font(.title.bold())
                        Text("Each answer feeds a calculation: sun hours, water amounts, crop fit, priorities, and ROI.").foregroundStyle(.secondary)
                        HStack {
                            Button(done == 0 ? "Start guided setup" : "Resume guided setup") {
                                app.openSetup(at: steps.first { !$0.done }?.step.rawValue ?? 0)
                            }
                            .buttonStyle(.borderedProminent)
                            Button("Watch the walkthrough") { app.openSetup(at: 0) }
                        }
                    }
                }
                ForEach(steps) { s in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: s.done ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(s.done ? .green : .secondary)
                        Image(systemName: s.step.symbol).frame(width: 22).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title).font(.headline)
                            Text(s.detail).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(s.done ? "Edit" : "Answer") { app.openSetup(at: s.step.rawValue) }
                    }
                    .padding(12)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(20)
        }
        .navigationTitle("Setup Progress")
    }
}
