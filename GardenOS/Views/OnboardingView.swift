import SwiftUI
import SwiftData
import MapKit

/// Guided setup. Answers stay in a draft until you press Save & Continue; only then are they written into
/// the garden (profile, house and fence, sun zones, beds, soil, seeds, expenses). Leaving a step with unsaved
/// answers asks first, and a step you didn't change is never written again.
struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var app
    @Environment(WeatherService.self) private var weather
    private var q = ActionQueries()

    @State private var draft = SetupDraft()
    /// The answers as they were when this step opened. A difference means there is something to save.
    @State private var baseline = SetupDraft()
    @State private var pendingMove: Move?
    @State private var askToSave = false

    private enum Move { case to(Int), close }

    private var step: OnboardingStep { OnboardingStep(rawValue: app.onboardingStep) ?? .welcome }
    private var changed: Bool { draft != baseline }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                header
                Divider()
                content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                Divider()
                footer
            }
        }
        .frame(minWidth: 860, idealWidth: 900, maxWidth: 1100, minHeight: 600, idealHeight: 680, maxHeight: 900)
        .onAppear(perform: reload)
        .confirmationDialog("Save your changes to this step?", isPresented: $askToSave, presenting: pendingMove) { move in
            Button("Save") { apply(step); perform(move) }
            Button("Don't Save", role: .destructive) { perform(move) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You changed answers under “\(step.title)” that haven't been saved yet.")
        }
    }

    // MARK: Chrome

    private var sidebar: some View {
        let done = Dictionary(SetupProgress.steps(q.inputs).map { ($0.step, $0.done) }, uniquingKeysWith: { a, _ in a })
        return ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                Text("Guided Setup").font(.headline).padding(.horizontal, 10).padding(.bottom, 8)
                ForEach(OnboardingStep.allCases, id: \.self) { s in
                    Button { request(.to(s.rawValue)) } label: {
                        HStack(spacing: 8) {
                            Group {
                                if let isDone = done[s] {
                                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(isDone ? Color.green : Color.secondary)
                                        .accessibilityLabel(isDone ? "Answered" : "Not answered yet")
                                } else {
                                    Image(systemName: s.symbol).foregroundStyle(.secondary).accessibilityHidden(true)
                                }
                            }
                            .frame(width: 18)
                            Text(s.shortTitle).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 5).padding(.horizontal, 10)
                        .background(s == step ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(s == step ? .isSelected : [])
                }
            }
            .padding(12)
        }
        .frame(width: 204)
        .background(.fill.quinary)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(step.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Spacer()
            // The welcome and finish pages aren't questions, so the count matches "11 steps" everywhere else.
            if step != .welcome && step != .done {
                Text("Step \(step.rawValue) of \(OnboardingStep.allCases.count - 2)").foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
    }

    private var footer: some View {
        HStack {
            Button("Close") { request(.close) }.keyboardShortcut(.cancelAction)
            Spacer()
            if step != .welcome { Button("Back") { request(.to(step.rawValue - 1)) } }
            if step.asksQuestions {
                Button("Skip") { request(.to(step.rawValue + 1)) }
                    .help("Move on without saving anything on this step")
            }
            Button(step == .done ? "Finish" : step == .welcome ? "Get Started" : step.asksQuestions ? "Save & Continue" : "Continue") {
                if changed || !answered(step) { apply(step) }
                if step == .done {
                    var p = GardenProfile.current; p.onboardingCompleted = true; GardenProfile.current = p
                    dismiss()
                } else {
                    perform(.to(step.rawValue + 1))
                }
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }

    /// Leaves the step, asking first when there are unsaved answers.
    private func request(_ move: Move) {
        if changed { pendingMove = move; askToSave = true } else { perform(move) }
    }

    private func perform(_ move: Move) {
        switch move {
        case .close: dismiss()
        case .to(let raw):
            let n = min(max(raw, 0), OnboardingStep.allCases.count - 1)
            app.onboardingStep = n
            var p = GardenProfile.current; p.lastStep = n; GardenProfile.current = p
            reload()
        }
    }

    /// Fills the draft from what is saved now, which also throws away anything unsaved.
    private func reload() {
        var d = SetupDraft()
        d.profile = GardenProfile.current
        let defaults = UserDefaults.standard
        d.address = defaults.string(forKey: "homeAddress") ?? Home.defaultAddress
        d.latitude = Home.latitude; d.longitude = Home.longitude
        d.waterRate = defaults.object(forKey: "waterRatePerKgal") as? Double ?? Finance.defaultWaterRatePerKgal
        d.panelKnown = d.profile.panelLowerEdgeFt != nil
        d.panelHeight = d.profile.panelLowerEdgeFt ?? 3
        if let native = q.soils.first(where: { $0.source == .native }) {
            d.nativePH = native.pH; d.nativeOM = native.organicMatterPct; d.nativeSand = native.sandPct; d.hasSoilTest = native.labTested
        }
        for e in q.expenses where e.notes == SetupDraft.expenseNote { d.spend[e.category, default: 0] += e.amount }
        draft = d
        baseline = d
    }

    private func answered(_ s: OnboardingStep) -> Bool {
        let p = baseline.profile
        switch s {
        case .welcome, .trees, .done, .beds: return true
        case .location: return p.locationConfirmed
        case .house: return p.houseTraced
        case .panels: return p.panelLowerEdgeFt != nil || p.panelHeightUnknown
        case .soil: return p.soilAnswered
        case .water: return p.waterQuestionsAnswered
        case .seeds: return p.seedsAnswered
        case .goals: return p.goalsAnswered
        case .spending: return p.spendingAnswered
        case .claude: return p.claudeAnswered
        }
    }

    // MARK: Steps

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: scrolling { welcome }
        case .location: location
        case .house: house
        case .panels: panels
        case .beds: scrolling { bedsStep }
        case .soil: soilStep
        case .water: waterStep
        case .seeds: scrolling { seedsStep }
        case .goals: scrolling { goalsStep }
        case .spending: scrolling { spendingStep }
        case .trees: scrolling { treesStep }
        case .claude: scrolling { ClaudeConnectView(compact: true) }
        case .done: scrolling { doneStep }
        }
    }

    private func scrolling<V: View>(@ViewBuilder _ inner: () -> V) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { inner() }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Garden OS turns your yard, soil, weather, seeds and the Old Farmer's Almanac into one daily plan. This is how the pieces fit together:")
            ForEach([
                ("sun.max.fill", "Light", "The Sun Map and your measured sun zones show how many hours of direct sun each spot gets, month by month."),
                ("mountain.2.fill", "Soil and water", "Your soil decides how much water each bed can hold. Daily rain and heat decide when to water and how much."),
                ("calendar", "Timing", "University of Florida planting dates for Central Florida, Almanac frost dates and moon signs say what to plant when."),
                ("archivebox.fill", "Seeds and goals", "The seed you own and what you want from the garden decide which crops get the best spots."),
                ("list.number", "Action", "The To-Do List turns all of it into an ordered list of jobs every day."),
                ("dollarsign.circle.fill", "Payback", "Harvest weights and expenses show whether the garden is paying for itself."),
            ], id: \.1) { icon, title, text in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: icon).font(.title2).frame(width: 34).foregroundStyle(Color.accentColor).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) { Text(title).font(.headline); Text(text).foregroundStyle(.secondary) }
                }
            }
            Callout("The next steps ask what Garden OS needs to know, about 10 minutes in all. Nothing is saved until you press Save & Continue, you can skip any step, and you can come back from Today → Setup at any time.")
        }
    }

    private var location: some View {
        Form {
            LocationFields(address: $draft.address, latitude: $draft.latitude, longitude: $draft.longitude)
        }
        .formStyle(.grouped)
    }

    private var house: some View {
        Form {
            Section {
                feetRow("Width of the house along the street", $draft.profile.houseFrontageFt, 20...150)
                feetRow("Depth, front to back", $draft.profile.houseDepthFt, 20...120)
                feetRow("Height at the roof peak", $draft.profile.houseHeightFt, 8...45)
            } header: {
                Text("House")
            } footer: {
                Text("Rough numbers are fine. A one-story roof peaks at about 15–18 ft, a two-story at about 25–28 ft.")
            }
            Section {
                feetRow("Side-yard width, house wall to fence", $draft.profile.sideYardWidthFt, 3...60)
                feetRow("Fence height", $draft.profile.fenceHeightFt, 3...12)
            } header: {
                Text("Northeast Side Yard")
            } footer: {
                Text(baseline.profile.houseTraced
                     ? "Saving changes the size of the house and fence already on the Sun Map. It leaves them where you put them."
                     : "Saving draws the house and the side-yard fence on the Sun Map, centered on your address pin, so their shadows are counted. You can move and resize them there afterward.")
            }
        }
        .formStyle(.grouped)
    }

    private func feetRow(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        Stepper(value: value, in: range, step: 1) {
            LabeledContent(title, value: "\(Int(value.wrappedValue)) ft")
        }
    }

    private var panels: some View {
        let risky = q.zones.filter(\.panelShadeRisk)
        return Form {
            Section {
                Picker("Height of the panels' lower edge", selection: $draft.panelKnown) {
                    Text("I know it").tag(true)
                    Text("I don't know yet").tag(false)
                }
                .pickerStyle(.radioGroup)
                if draft.panelKnown {
                    Stepper(value: $draft.panelHeight, in: 0.5...10, step: 0.5) {
                        LabeledContent("Lower edge above the ground", value: "\(draft.panelHeight.oneDecimal) ft")
                    }
                }
            } header: {
                Text("Solar Panels on the Fence")
            } footer: {
                Text(draft.panelKnown
                     ? "Plants growing in front of the panels can shade them. Garden OS will keep crops taller than this out of \(risky.isEmpty ? "the beds in front of the panels" : risky.map(\.name).joined(separator: " and "))."
                     : "That's fine. The To-Do List will remind you to measure it, and until then tall crops are flagged in front of the panels.")
            }
            Section("Your Measured Sun") {
                if q.zones.isEmpty {
                    Text("No measured sun zones yet. Add them under Yard → Sun Zones.").foregroundStyle(.secondary)
                } else {
                    ZoneChart(zones: q.zones)
                    ForEach(q.zones) { z in
                        LabeledContent(z.name, value: SetupDraft.sunSummary(z))
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var bedsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("List the beds you have or plan to build. Each one is placed on the Sun Map from the house measurements you gave, and beds in the side yard are linked to the sun measured there. You can move them on the map afterward.")
            if !q.beds.isEmpty {
                Callout("Already set up: \(q.beds.map(\.name).joined(separator: ", ")). Add only beds that aren't in this list.", symbol: "checkmark.circle.fill", tint: .green)
            }
            if draft.beds.isEmpty {
                Text(q.beds.isEmpty ? "No beds yet." : "No new beds to add.").foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                    GridRow {
                        Text("Name"); Text("Where"); Text("Width (ft)"); Text("Length (ft)"); Text("Raised"); Text("")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    ForEach($draft.beds) { $d in
                        GridRow {
                            TextField("Bed name", text: $d.name).labelsHidden().frame(minWidth: 120)
                            Picker("Where the bed is", selection: $d.location) {
                                ForEach(BedLocation.allCases) { Text($0.label).tag($0) }
                            }
                            .labelsHidden().frame(minWidth: 220)
                            NumberField("Width in feet", value: $d.width, in: 0.5...200, decimals: 1).labelsHidden().frame(width: 62)
                            NumberField("Length in feet", value: $d.length, in: 0.5...200, decimals: 1).labelsHidden().frame(width: 62)
                            Toggle("Raised bed", isOn: $d.raised).toggleStyle(.checkbox).labelsHidden()
                            Button { draft.beds.removeAll { $0.id == d.id } } label: {
                                Label("Remove \(d.name)", systemImage: "minus.circle").labelStyle(.iconOnly)
                            }
                            .buttonStyle(.borderless).help("Remove this bed from the list")
                        }
                    }
                }
                .textFieldStyle(.roundedBorder)
            }
            Button { draft.beds.append(BedDraft(name: nextBedName())) } label: { Label("Add a Bed", systemImage: "plus") }
        }
    }

    private func nextBedName() -> String {
        let taken = Set(q.beds.map(\.name) + draft.beds.map(\.name))
        var n = taken.count + 1
        while taken.contains("Bed \(n)") { n += 1 }
        return "Bed \(n)"
    }

    private var soilStep: some View {
        Form {
            Section {
                Toggle("I have a soil test from a lab", isOn: $draft.hasSoilTest)
                if draft.hasSoilTest {
                    sliderRow("pH (acidity)", $draft.nativePH, 4...9, 0.1, draft.nativePH.oneDecimal)
                    sliderRow("Organic matter", $draft.nativeOM, 0...15, 0.5, "\(draft.nativeOM.oneDecimal)%")
                    sliderRow("Sand", $draft.nativeSand, 40...100, 1, "\(Int(draft.nativeSand))%")
                }
            } header: {
                Text("The Soil Already in Your Yard")
            } footer: {
                Text(draft.hasSoilTest
                     ? "Copy these from the lab report. They replace the estimate Garden OS started with."
                     : "Garden OS will keep its estimate for Orlando's native sand (94% sand, 1% organic matter, pH 6.0). The To-Do List will remind you to get a test; kits are at Orange County Extension, 6021 S Conway Rd.")
            }
            Section {
                Toggle("I've brought in topsoil or a bed mix", isOn: $draft.importedSoil)
                if draft.importedSoil {
                    TextField("Name", text: $draft.importedName)
                    TextField("Supplier", text: $draft.importedSupplier, prompt: Text("Optional"))
                    Stepper(value: $draft.importedYards, in: 0.25...50, step: 0.25) {
                        LabeledContent("Amount", value: "\(draft.importedYards.formatted()) cubic yards")
                    }
                    sliderRow("pH (from the bag or supplier)", $draft.importedPH, 4...9, 0.1, draft.importedPH.oneDecimal)
                    sliderRow("Organic matter", $draft.importedOM, 0...60, 1, "\(Int(draft.importedOM))%")
                }
            } header: {
                Text("Soil You've Brought In")
            } footer: {
                if draft.importedSoil { Text("Raised beds will use this mix. In-ground beds keep the yard's own soil.") }
            }
        }
        .formStyle(.grouped)
    }

    private func sliderRow(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double, _ shown: String) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range, step: step).frame(minWidth: 180).accessibilityLabel(title).accessibilityValue(shown)
                Text(shown).monospacedDigit().frame(width: 48, alignment: .trailing)
            }
        }
    }

    private var waterStep: some View {
        Form {
            Section {
                Picker("How you water", selection: $draft.profile.irrigation) {
                    ForEach(IrrigationMethod.allCases) { Text("\($0.label) (about \(Int($0.efficiency * 100))% reaches the roots)").tag($0) }
                }
                .pickerStyle(.radioGroup)
                Toggle("Beds are mulched with 2–3 inches of pine straw, leaves or wood chips", isOn: $draft.profile.mulched)
                Toggle("I have a rain gauge", isOn: $draft.profile.hasRainGauge)
            } footer: {
                Text("Garden OS adds extra to each watering to cover what your method loses on the way to the roots, and counts mulch as slowing how fast beds dry out.")
            }
            Section {
                LabeledContent("Water and sewer price") {
                    HStack(spacing: 6) {
                        Text("$")
                        NumberField("Dollars per 1,000 gallons", value: $draft.waterRate, in: 0...100).labelsHidden().frame(width: 70)
                            .textFieldStyle(.roundedBorder)
                        Text("per 1,000 gallons")
                    }
                }
            } footer: {
                Text("It's on your utility bill; about $6 is typical in Orlando. The Money tab uses it to price the water the garden drinks.")
            }
        }
        .formStyle(.grouped)
    }

    private var seedsStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tick the crops you have seed for. Each tick adds one packet to the Seed Vault, where you can fill in the variety and amount later.")
            Stepper(value: $draft.seedYear, in: 2010...(Calendar.current.component(.year, from: .now) + 1)) {
                Text("Year on the packets (or the year you saved the seed): \(String(draft.seedYear))")
            }
            .fixedSize()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 6) {
                ForEach(CropDatabase.sorted) { c in
                    if q.seeds.contains(where: { $0.cropID == c.id }) {
                        Label(c.name, systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                            .help("Already in your Seed Vault")
                            .accessibilityLabel("\(c.name), already in your Seed Vault")
                    } else {
                        Toggle(c.name, isOn: Binding(get: { draft.seedPicks.contains(c.id) }, set: { on in
                            if on { draft.seedPicks.insert(c.id) } else { draft.seedPicks.remove(c.id) }
                        }))
                        .toggleStyle(.checkbox)
                    }
                }
            }
        }
    }

    private var goalsStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("What matters most", selection: $draft.profile.goal) { ForEach(GardenGoal.allCases) { Text($0.label).tag($0) } }
                .pickerStyle(.radioGroup)
            Divider()
            Text("Star the crops your household loves; they move up in recommendations. Hide the ones you never want suggested.")
                .foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18, alignment: .leading), count: 3), alignment: .leading, spacing: 4) {
                ForEach(CropDatabase.sorted) { c in
                    let fav = draft.profile.favoriteCrops.contains(c.id), avoid = draft.profile.avoidCrops.contains(c.id)
                    HStack(spacing: 4) {
                        Text(c.name).lineLimit(1).foregroundStyle(avoid ? .secondary : .primary).strikethrough(avoid)
                        Spacer(minLength: 2)
                        Toggle(isOn: Binding(get: { fav }, set: { setTaste(c.id, favorite: $0 ? true : nil) })) {
                            Label("Favorite \(c.name)", systemImage: fav ? "star.fill" : "star").labelStyle(.iconOnly)
                                .foregroundStyle(fav ? Color.orange : Color.secondary)
                        }
                        .help(fav ? "Remove from favorites" : "Mark as a favorite")
                        Toggle(isOn: Binding(get: { avoid }, set: { setTaste(c.id, favorite: $0 ? false : nil) })) {
                            Label("Never suggest \(c.name)", systemImage: avoid ? "eye.slash.fill" : "eye.slash").labelStyle(.iconOnly)
                                .foregroundStyle(avoid ? Color.primary : Color.secondary)
                        }
                        .help(avoid ? "Allow this crop in suggestions again" : "Never suggest this crop")
                    }
                    .toggleStyle(.button).buttonStyle(.borderless)
                }
            }
        }
    }

    /// `true` = favorite, `false` = never suggest, `nil` = neither.
    private func setTaste(_ id: String, favorite: Bool?) {
        draft.profile.favoriteCrops.removeAll { $0 == id }
        draft.profile.avoidCrops.removeAll { $0 == id }
        if favorite == true { draft.profile.favoriteCrops.append(id) }
        if favorite == false { draft.profile.avoidCrops.append(id) }
    }

    private var spendingStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rough totals for what you've already spent on the garden. They become the starting costs the Money tab weighs your harvests against. You can replace them with real receipts later under Money → Expenses.")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                ForEach(ExpenseCategory.allCases) { c in
                    GridRow {
                        Label(c.label, systemImage: c.symbol)
                        HStack(spacing: 4) {
                            Text("$")
                            NumberField("Dollars spent on \(c.label)", optional: Binding(get: { draft.spend[c] }, set: { draft.spend[c] = ($0 ?? 0) > 0 ? $0 : nil }),
                                        prompt: "0")
                                .labelsHidden().frame(width: 90).textFieldStyle(.roundedBorder)
                        }
                        Text(c.defaultLifespanYears > 1 ? "Cost is spread over \(c.defaultLifespanYears) years" : "Counted in the year you spent it")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if !baseline.spend.isEmpty {
                Text("These are the estimates you gave before. Changing a number updates that estimate; clearing it removes it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var treesStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Trees can't be typed into a form, because you need to see them. On the Sun Map, choose Add Tree and click each treetop you see in the satellite photo, including the neighbor's large trees beyond the fence. Size the circle to match the tree and enter a rough height.")
            Card("Typical Heights", symbol: "ruler") {
                Bullets(items: [
                    "Live oak: 40–60 ft. Slash or longleaf pine: 50–80 ft. Sabal palm: 30–50 ft.",
                    "Afterward, compare under Yard → Sun Zones. If the map shows more sun than your panels measured, the trees are taller than you guessed, so raise them.",
                ])
            }
            Button("Close Setup and Open the Sun Map") { request(.close) }
        }
    }

    private var doneStep: some View {
        let steps = SetupProgress.steps(q.inputs)
        return VStack(alignment: .leading, spacing: 12) {
            Text("\(steps.filter(\.done).count) of \(steps.count) setup steps answered").font(.title3.bold())
            ForEach(steps) { s in
                Label(s.title, systemImage: s.done ? "checkmark.circle.fill" : "circle").foregroundStyle(s.done ? Color.primary : Color.secondary)
                    .accessibilityLabel("\(s.title): \(s.done ? "answered" : "not answered yet")")
            }
            Callout("From here, open Today → To-Do List each day and work from the top. The Learn tab has a guide to every screen.", symbol: "lightbulb.fill", tint: .orange)
        }
    }

    // MARK: Apply answers

    private func apply(_ s: OnboardingStep) {
        var p = draft.profile
        switch s {
        case .welcome, .trees, .done: break
        case .location:
            let defaults = UserDefaults.standard
            defaults.set(draft.address, forKey: "homeAddress")
            defaults.set(draft.latitude, forKey: "homeLat")
            defaults.set(draft.longitude, forKey: "homeLon")
            p.locationConfirmed = true
            let (lat, lon, w) = (draft.latitude, draft.longitude, weather)
            Task { await w.refresh(latitude: lat, longitude: lon) }
        case .house: applyHouse(&p)
        case .panels:
            p.panelHeightUnknown = !draft.panelKnown
            p.panelLowerEdgeFt = draft.panelKnown ? draft.panelHeight : nil
            // "I don't know" never erases a height limit that is already set on a zone.
            if draft.panelKnown { for z in q.zones where z.panelShadeRisk { z.maxPlantHeightFt = draft.panelHeight } }
        case .beds: applyBeds(p)
        case .soil: applySoil(); p.soilAnswered = true
        case .water:
            UserDefaults.standard.set(draft.waterRate, forKey: "waterRatePerKgal")
            p.waterQuestionsAnswered = true
        case .seeds:
            for id in draft.seedPicks where !q.seeds.contains(where: { $0.cropID == id }) {
                let packet = SeedPacket(cropID: id, quantity: 1, unit: .packets, packedForYear: draft.seedYear)
                packet.notes = "Added during setup"
                context.insert(packet)
            }
            p.seedsAnswered = true
        case .goals: p.goalsAnswered = true
        case .spending: applySpending(); p.spendingAnswered = true
        case .claude: p.claudeAnswered = true
        }
        try? context.save()
        p.lastStep = GardenProfile.current.lastStep
        GardenProfile.current = p
        reload()
    }

    private func applyHouse(_ p: inout GardenProfile) {
        let home = Home.coordinate
        let before = baseline.profile
        // Find the shapes setup drew earlier, even if they were renamed on the map since.
        let house = q.obstructions.first { $0.name == SetupDraft.houseName } ?? (before.houseTraced ? q.obstructions.first { $0.kind == .building } : nil)
        if let house {
            // Rectangle length runs toward the side-yard wall, so length is the width along the street.
            house.heightFt = p.houseHeightFt; house.lengthFt = p.houseFrontageFt; house.widthFt = p.houseDepthFt
        } else {
            context.insert(Obstruction(name: SetupDraft.houseName, kind: .building, latitude: home.latitude, longitude: home.longitude,
                                       heightFt: p.houseHeightFt, widthFt: p.houseDepthFt, lengthFt: p.houseFrontageFt, rotationDeg: p.houseRotationDeg))
        }
        let spot = GardenProfile.offset(home, bearing: p.neBearing, feet: p.houseFrontageFt / 2 + p.sideYardWidthFt)
        let fence = q.obstructions.first { $0.name == SetupDraft.fenceName } ?? (before.houseTraced ? q.obstructions.first { $0.kind == .fence } : nil)
        if let fence {
            fence.heightFt = p.fenceHeightFt
            if before.houseFrontageFt != p.houseFrontageFt || before.sideYardWidthFt != p.sideYardWidthFt {
                fence.latitude = spot.latitude; fence.longitude = spot.longitude
            }
            if before.houseDepthFt != p.houseDepthFt { fence.widthFt = p.houseDepthFt + 20 }
        } else {
            context.insert(Obstruction(name: SetupDraft.fenceName, kind: .fence, latitude: spot.latitude, longitude: spot.longitude,
                                       heightFt: p.fenceHeightFt, widthFt: p.houseDepthFt + 20, lengthFt: 0.5, rotationDeg: p.houseRotationDeg))
        }
        p.houseTraced = true
    }

    private func applyBeds(_ p: GardenProfile) {
        var counts: [BedLocation: Int] = [:]
        var taken = Set(q.beds.map { $0.name.lowercased() })
        let native = q.soils.first { $0.source == .native }
        let mix = q.soils.first { $0.source == .raisedBedMix || $0.source == .importedTopsoil }
        for d in draft.beds {
            var name = d.name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            // Two beds with one name can't be told apart in the To-Do List or by Claude.
            if taken.contains(name.lowercased()) {
                var n = 2
                while taken.contains("\(name) \(n)".lowercased()) { n += 1 }
                name = "\(name) \(n)"
            }
            taken.insert(name.lowercased())
            let idx = counts[d.location, default: 0]
            counts[d.location] = idx + 1
            let (c, rot) = p.placement(for: d.location, index: idx)
            let b = GardenBed(name: name, latitude: c.latitude, longitude: c.longitude,
                              widthFt: min(max(d.width, 0.5), 200), lengthFt: min(max(d.length, 0.5), 200),
                              rotationDeg: rot, isRaised: d.raised, notes: "Placed by guided setup (\(d.location.label)). Adjust on the Sun Map.")
            b.soil = d.raised ? (mix ?? native) : native
            if let zn = d.location.zoneName { b.sunZone = q.zones.first { $0.name == zn } }
            context.insert(b)
        }
    }

    private func applySoil() {
        if draft.hasSoilTest, let native = q.soils.first(where: { $0.source == .native }) {
            native.pH = draft.nativePH; native.organicMatterPct = draft.nativeOM
            native.sandPct = draft.nativeSand
            let rest = max(0, 100 - draft.nativeSand)
            native.siltPct = rest / 2; native.clayPct = rest / 2
            native.labTested = true
            if native.name.contains("(estimate)") { native.name = "Native yard soil (tested)" }
        }
        if draft.importedSoil {
            let name = draft.importedName.trimmingCharacters(in: .whitespaces).isEmpty ? "Imported bed mix" : draft.importedName
            // Entering the same mix again updates it instead of adding a twin.
            let mix = q.soils.first { $0.source != .native && $0.name.lowercased() == name.lowercased() } ?? {
                let s = SoilProfile(name: name, source: .raisedBedMix, sandPct: 60, siltPct: 25, clayPct: 15, organicMatterPct: draft.importedOM, pH: draft.importedPH)
                context.insert(s); return s
            }()
            mix.organicMatterPct = draft.importedOM; mix.pH = draft.importedPH
            mix.supplier = draft.importedSupplier
            mix.volumeCuYd = draft.importedYards
            for b in q.beds where b.isRaised && (b.soil == nil || b.soil?.source == .native) { b.soil = mix }
        }
    }

    /// One "estimate" expense per category. Going through setup again changes it instead of adding another.
    private func applySpending() {
        for c in ExpenseCategory.allCases {
            let amount = draft.spend[c] ?? 0
            let existing = q.expenses.filter { $0.notes == SetupDraft.expenseNote && $0.category == c }
            if amount > 0 {
                if let first = existing.first {
                    first.amount = amount
                    existing.dropFirst().forEach(context.delete)
                } else {
                    let e = Expense(category: c, item: "\(c.label) to date (setup estimate)", amount: amount)
                    e.notes = SetupDraft.expenseNote
                    context.insert(e)
                }
            } else {
                existing.forEach(context.delete)
            }
        }
    }
}

/// Everything guided setup lets you edit, held apart from the saved garden until you press Save & Continue.
struct SetupDraft: Equatable {
    static let houseName = "House (setup)"
    static let fenceName = "NE fence (setup)"
    static let expenseNote = "Entered during guided setup"

    var profile = GardenProfile()
    var address = Home.defaultAddress
    var latitude = Home.defaultLat
    var longitude = Home.defaultLon
    var waterRate = Finance.defaultWaterRatePerKgal
    var panelKnown = false
    var panelHeight = 3.0
    var beds: [BedDraft] = []
    var hasSoilTest = false
    var nativePH = 6.0
    var nativeOM = 1.0
    var nativeSand = 94.0
    var importedSoil = false
    var importedName = "Imported raised-bed mix"
    var importedSupplier = ""
    var importedYards = 1.0
    var importedPH = 6.5
    var importedOM = 15.0
    var seedPicks: Set<String> = []
    var seedYear = Calendar.current.component(.year, from: .now) - 1
    var spend: [ExpenseCategory: Double] = [:]

    /// "Most sun in June (6.5 h), least in December (1 h)", from the zone's own numbers.
    @MainActor static func sunSummary(_ z: SunZone) -> String {
        let known = (1...12).compactMap { m in z.hours(month: m).map { (m, $0) } }
        guard let best = known.max(by: { $0.1 < $1.1 }), let worst = known.min(by: { $0.1 < $1.1 }) else { return "No hours entered yet" }
        let names = Calendar.current.monthSymbols
        return "Most sun in \(names[best.0 - 1]) (\(best.1.formatted()) h), least in \(names[worst.0 - 1]) (\(worst.1.formatted()) h)"
    }
}

struct BedDraft: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var location: BedLocation = .backYard
    var width = 4.0
    var length = 8.0
    var raised = true
}

// MARK: - Setup screen

struct SetupProgressView: View {
    @Environment(AppState.self) private var app
    private var q = ActionQueries()

    var body: some View {
        let steps = SetupProgress.steps(q.inputs)
        let done = steps.filter(\.done).count
        Page {
            PageHeader("\(done) of \(steps.count) setup steps answered",
                       subtitle: "Each answer sharpens something Garden OS works out for you: sun hours, how much to water, which crops fit, what to do first, and whether the garden is paying for itself.") {
                HStack {
                    Button("Review All Steps") { app.openSetup(at: 0) }
                        .help("Walk through every step from the start. Nothing changes unless you change an answer.")
                    if done < steps.count {
                        Button(done == 0 ? "Start Guided Setup" : "Continue Setup") {
                            app.openSetup(at: steps.first { !$0.done }?.step.rawValue ?? 0)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            ProgressView(value: Double(done), total: Double(max(steps.count, 1)))
                .accessibilityLabel("Setup progress").accessibilityValue("\(done) of \(steps.count) steps")
            Card {
                ForEach(Array(steps.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Divider() }
                    HStack(alignment: .center, spacing: 12) {
                        Image(systemName: s.done ? "checkmark.circle.fill" : "circle").font(.title2)
                            .foregroundStyle(s.done ? Color.green : Color.secondary)
                            .accessibilityLabel(s.done ? "Answered" : "Not answered yet")
                        Image(systemName: s.step.symbol).frame(width: 22).foregroundStyle(.secondary).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title).font(.headline)
                            Text(s.detail).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(s.done ? "Review" : "Answer") { app.openSetup(at: s.step.rawValue) }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }
}
