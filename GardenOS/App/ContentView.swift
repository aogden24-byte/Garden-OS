import SwiftUI
import SwiftData

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case setup = "Setup Progress"
    case dashboard = "Today"
    case next = "What to Do Next"
    case map = "Sun Map"
    case zones = "Sun Zones"
    case beds = "Beds & Plantings"
    case planner = "What to Plant"
    case water = "Water"
    case seeds = "Seed Vault"
    case soil = "Soil"
    case compost = "Compost"
    case pests = "Pests & Rodents"
    case almanac = "Almanac"
    case finance = "Finances"
    case learn = "Education"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .setup: "checklist"
        case .dashboard: "sun.horizon.fill"
        case .next: "list.number"
        case .map: "map.fill"
        case .zones: "sun.max.fill"
        case .beds: "square.grid.2x2.fill"
        case .planner: "calendar.badge.plus"
        case .water: "drop.fill"
        case .seeds: "archivebox.fill"
        case .soil: "mountain.2.fill"
        case .compost: "arrow.3.trianglepath"
        case .pests: "ant.fill"
        case .almanac: "moon.stars.fill"
        case .finance: "dollarsign.circle.fill"
        case .learn: "graduationcap.fill"
        }
    }
    var group: String {
        switch self {
        case .setup, .dashboard, .next, .map, .zones, .beds, .planner: "Garden"
        case .water, .soil, .compost: "Resources"
        case .seeds, .finance: "Inventory"
        case .pests, .almanac, .learn: "Guides"
        }
    }
}

struct ContentView: View {
    @State private var selection: AppSection? = .dashboard
    @Environment(WeatherService.self) private var weather
    @Environment(AppState.self) private var app
    @Environment(\.modelContext) private var context
    @Query private var soils: [SoilProfile]

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(["Garden", "Resources", "Inventory", "Guides"], id: \.self) { g in
                    Section(g) {
                        ForEach(AppSection.allCases.filter { $0.group == g }) { s in
                            Label(s.rawValue, systemImage: s.symbol).tag(s)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            switch selection ?? .dashboard {
            case .dashboard: DashboardView(selection: $selection)
            case .setup: SetupProgressView()
            case .next: NextActionsView(selection: $selection)
            case .map: GardenMapView()
            case .zones: SunZonesView()
            case .beds: BedsView()
            case .planner: PlannerView()
            case .water: WaterView()
            case .seeds: SeedVaultView()
            case .soil: SoilView()
            case .compost: CompostView()
            case .pests: PestView()
            case .almanac: AlmanacView()
            case .finance: FinanceView()
            case .learn: EducationView(selection: $selection)
            }
        }
        .sheet(isPresented: Binding(get: { app.showOnboarding }, set: { app.showOnboarding = $0 })) {
            OnboardingView()
        }
        .onChange(of: app.showOnboarding) { _, open in
            // "Open Sun Map after setup" in the trees step closes the sheet; land on the map.
            if !open && app.onboardingStep == OnboardingStep.trees.rawValue { selection = .map }
        }
        .task {
            if !GardenProfile.current.onboardingCompleted && GardenProfile.current.lastStep == 0 { app.openSetup(at: 0) }
            seedDefaultsIfNeeded()
            await weather.refresh(latitude: Home.latitude, longitude: Home.longitude)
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
