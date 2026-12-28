import SwiftUI
import SwiftData

/// The top-level tabs in the window toolbar.
enum AppTab: String, CaseIterable, Identifiable {
    case yard = "Yard"
    case today = "Today"
    case plant = "Plant"
    case care = "Care"
    case money = "Money"
    case learn = "Learn"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .yard: "map"
        case .today: "sun.horizon"
        case .plant: "leaf"
        case .care: "drop"
        case .money: "dollarsign.circle"
        case .learn: "graduationcap"
        }
    }
    /// The screens inside this tab, in the order the second row of tabs shows them.
    var sections: [AppSection] {
        switch self {
        case .yard: [.yard3D, .map, .beds, .zones]
        case .today: [.dashboard, .next, .setup]
        case .plant: [.planner, .calendar, .seedlings, .seeds, .almanac]
        case .care: [.water, .soil, .compost, .pests, .critters, .sprays]
        case .money: [.finance, .expenses, .cropValues]
        case .learn: [.learn]
        }
    }
    var helpText: String {
        switch self {
        case .yard: "Your yard in 3D, the sun map, beds and measured sun zones"
        case .today: "Today's summary, the ordered to-do list and setup"
        case .plant: "What to plant, the planting calendar, seedlings, seeds and the Almanac"
        case .care: "Water, soil, compost, pests and wildlife"
        case .money: "What the garden cost and what it has returned"
        case .learn: "Guides for your crops and for Garden OS"
        }
    }
}

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case setup = "Setup Progress"
    case dashboard = "Today"
    case next = "What to Do Next"
    case yard3D = "3D Yard"
    case map = "Sun Map"
    case zones = "Sun Zones"
    case beds = "Beds & Plantings"
    case planner = "What to Plant"
    case calendar = "Planting Calendar"
    case water = "Water"
    case seeds = "Seed Vault"
    case seedlings = "Seedlings"
    case soil = "Soil"
    case compost = "Compost"
    case pests = "Pests & Disease"
    case critters = "Rodents & Wildlife"
    case sprays = "Spray Safety"
    case almanac = "Almanac"
    case finance = "Finances"
    case expenses = "Expenses"
    case cropValues = "Crop Values"
    case learn = "Education"

    var id: String { rawValue }
    var tab: AppTab { AppTab.allCases.first { $0.sections.contains(self) } ?? .today }
    /// Short name for the second row of tabs.
    var tabTitle: String {
        switch self {
        case .dashboard, .finance: "Overview"
        case .next: "To-Do List"
        case .setup: "Setup"
        case .beds: "Beds"
        case .calendar: "Calendar"
        case .pests: "Pests"
        case .critters: "Wildlife"
        default: rawValue
        }
    }
    /// Name used in "Open …" links from other screens.
    var linkTitle: String {
        switch self {
        case .dashboard: "Today"
        case .finance: "Money"
        default: tabTitle
        }
    }
    var symbol: String {
        switch self {
        case .setup: "checklist"
        case .dashboard: "sun.horizon.fill"
        case .next: "list.number"
        case .yard3D: "view.3d"
        case .map: "map.fill"
        case .zones: "sun.max.fill"
        case .beds: "square.grid.2x2.fill"
        case .planner: "calendar.badge.plus"
        case .calendar: "calendar"
        case .water: "drop.fill"
        case .seeds: "archivebox.fill"
        case .seedlings: "leaf.circle.fill"
        case .soil: "mountain.2.fill"
        case .compost: "arrow.3.trianglepath"
        case .pests: "ant.fill"
        case .critters: "pawprint.fill"
        case .sprays: "exclamationmark.shield.fill"
        case .almanac: "moon.stars.fill"
        case .finance: "dollarsign.circle.fill"
        case .expenses: "list.bullet.rectangle"
        case .cropValues: "chart.bar.fill"
        case .learn: "graduationcap.fill"
        }
    }
}

struct ContentView: View {
    @Environment(WeatherService.self) private var weather
    @Environment(AppState.self) private var app
    @Environment(ScanStore.self) private var scans
    @Environment(HASync.self) private var haSync
    @Environment(\.modelContext) private var context
    @Query private var soils: [SoilProfile]
    @State private var showStorageProblem = false
    @FocusState private var searchFocused: Bool

    /// Screens set this to jump elsewhere ("Open Water", "All 12 actions").
    private var selection: Binding<AppSection?> {
        Binding(get: { app.section }, set: { if let s = $0 { app.section = s } })
    }

    var body: some View {
        @Bindable var app = app
        // The second row of tabs sits above the screen in a plain stack: tables, split views and the map
        // don't make room for a bar attached as a safe-area inset, and it ends up covering their top edge.
        VStack(spacing: 0) {
            if app.tab.sections.count > 1 {
                ScopeBar(items: app.tab.sections, selection: $app.section, title: \.tabTitle)
            }
            screen
                // Sun hours everywhere depend on the scan's shade; start screens afresh when it changes.
                // The 3D yard is left alone: it is where the scan gets lined up.
                .id(app.section == .yard3D ? 0 : scans.shadeVersion)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
            .overlay {
                if app.searchOpen {
                    ZStack(alignment: .topTrailing) {
                        // A click anywhere else puts the results away, as with a menu.
                        Color.clear.contentShape(Rectangle()).onTapGesture { app.searchOpen = false }
                            .accessibilityHidden(true)
                        SearchPanel().padding(.top, 6).padding(.trailing, 12)
                    }
                }
            }
            .searchable(text: $app.searchText, placement: .toolbar, prompt: "Search Garden OS")
            .searchFocused($searchFocused)
            .onSubmit(of: .search) { app.searchOpen = hasSearch }
            .onChange(of: app.searchText) { app.searchOpen = hasSearch }
            // Clicking back into the box brings the same results back.
            .onChange(of: searchFocused) { _, on in if on, hasSearch { app.searchOpen = true } }
            .onChange(of: app.searchFocusRequests) { searchFocused = true }
            .onChange(of: app.section) { app.searchOpen = false }
            // Once Home Assistant is on the line, take the weather from your station there instead of the internet.
            .onChange(of: haSync.state) { _, s in
                if s == .connected { Task { await weather.refresh(latitude: Home.latitude, longitude: Home.longitude) } }
            }
            .navigationTitle("Garden OS")
            .navigationSubtitle(app.tab.sections.count > 1 ? "\(app.tab.rawValue) – \(app.section.tabTitle)" : app.tab.rawValue)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button { app.startPlanting() } label: {
                        Label("Plant", systemImage: "leaf.fill").labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Plant something: choose a bed or a spot in the yard, pick a crop, and see how to help it grow there (⌘N)")
                    .disabled(app.pickingSpot)
                }
                ToolbarItem(placement: .principal) {
                    Picker("Area", selection: $app.tab) {
                        ForEach(AppTab.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .help("Switch area (⌘1 to ⌘\(AppTab.allCases.count))")
                }
            }
            .sheet(isPresented: $app.showOnboarding) { OnboardingView() }
            // The planting window hides itself (not finishes) while a spot is being clicked in the 3D Yard.
            .sheet(isPresented: $app.showPlantSheet, onDismiss: { if !app.pickingSpot { app.finishPlanting() } }) { PlantSheet() }
            .sheet(isPresented: $app.showTransplant, onDismiss: { app.transplantID = nil }) { TransplantSheet() }
            .alert("Garden OS couldn't open your saved garden", isPresented: $showStorageProblem) {
                Button("Quit Garden OS") { NSApplication.shared.terminate(nil) }
                Button("Look Around Anyway", role: .cancel) {}
            } message: {
                Text("Your saved garden is still on this Mac and hasn't been changed, but Garden OS can't read it right now. What you see is an empty stand-in: anything you enter now will be lost when you quit, and Claude and Home Assistant are switched off until this is fixed.\n\nQuitting and reopening often clears it. If it keeps happening, send Claude this detail: \(app.storageProblem ?? "")")
            }
            .onChange(of: app.showOnboarding) { _, open in
                // "Open Sun Map after setup" in the trees step closes the sheet; land on the map.
                if !open && app.onboardingStep == OnboardingStep.trees.rawValue { app.section = .map }
            }
            .task(id: scans.status) {
                // The side-yard sun zones get their place in the yard once the scan can show where the house wall is.
                if app.storageProblem == nil, scans.status != .loading { ZonePlacement.placeSeededZones(context) }
            }
            .task {
                if app.storageProblem != nil { showStorageProblem = true; return }
                if !GardenProfile.current.onboardingCompleted && GardenProfile.current.lastStep == 0 { app.openSetup(at: 0) }
                seedDefaultsIfNeeded()
                await weather.refresh(latitude: Home.latitude, longitude: Home.longitude)
                #if DEBUG
                if UISnapshots.requested { UISnapshots.syncCheck(context); UISnapshots.transplantCheck(context); await UISnapshots.run(app) }
                #endif
            }
    }

    private var hasSearch: Bool { !Search.terms(app.searchText).isEmpty }

    @ViewBuilder private var screen: some View {
        switch app.section {
        case .dashboard: DashboardView(selection: selection)
        case .setup: SetupProgressView()
        case .next: NextActionsView(selection: selection)
        case .yard3D: Yard3DView(selection: selection)
        case .map: GardenMapView(selection: selection)
        case .zones: SunZonesView()
        case .beds: BedsView()
        case .planner: PlannerView()
        case .calendar: PlantingCalendarView()
        case .water: WaterView()
        case .seeds: SeedVaultView()
        case .seedlings: SeedlingsView()
        case .soil: SoilView()
        case .compost: CompostView()
        case .pests: PestView(mode: .pests)
        case .critters: PestView(mode: .critters)
        case .sprays: PestView(mode: .sprays)
        case .almanac: AlmanacView()
        case .finance: FinanceView(mode: .overview)
        case .expenses: FinanceView(mode: .expenses)
        case .cropValues: FinanceView(mode: .cropValues)
        case .learn: EducationView(selection: selection)
        }
    }

    /// First launch: a starting profile for typical Orlando native sand so water math has something to work with.
    private func seedDefaultsIfNeeded() {
        SunZoneSeed.insertIfNeeded(context)
        guard soils.isEmpty, !UserDefaults.standard.bool(forKey: "didSeed") else { return }
        let native = SoilProfile(name: "Native yard sand (estimate)", source: .native, sandPct: 94, siltPct: 3, clayPct: 3, organicMatterPct: 1.0, pH: 6.0)
        native.notes = "Typical Orlando ridge sand (Candler/Tavares series). Replace these numbers with your soil test."
        context.insert(native)
        UserDefaults.standard.set(true, forKey: "didSeed")
    }
}
