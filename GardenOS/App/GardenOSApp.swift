import SwiftUI
import SwiftData
import CoreLocation

enum Home {
    static let defaultAddress = "4341 Benedictine Cir, Orlando, FL 32812"
    static let defaultLat = 28.5114651
    static let defaultLon = -81.3314455

    static var latitude: Double {
        let v = UserDefaults.standard.double(forKey: "homeLat"); return v == 0 ? defaultLat : v
    }
    static var longitude: Double {
        let v = UserDefaults.standard.double(forKey: "homeLon"); return v == 0 ? defaultLon : v
    }
    static var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    static var frame: LocalFrame { LocalFrame(origin: coordinate) }
}

@main
struct GardenOSApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app: AppState
    // Plain references (not view state): the Claude bridge must run from launch, even with no window open.
    private let weather: WeatherService
    private let bridge: ClaudeBridge
    private let haSync: HASync
    private let scans: ScanStore
    let container: ModelContainer

    init() {
        let schema = Schema(ModelSchema.all)
        var storageProblem: String?
        var connect = true
        do {
            #if DEBUG
            // `-uiSnapshots` works on a throwaway copy of the garden with Claude and Home Assistant left off.
            connect = !UISnapshots.requested
            container = try UISnapshots.requested ? UISnapshots.container(schema) : ModelContainer(for: schema)
            #else
            container = try ModelContainer(for: schema)
            #endif
        } catch {
            // The saved garden couldn't be opened. Run on a temporary, empty copy so the app can explain
            // what happened, and leave the file on disk alone.
            storageProblem = error.localizedDescription
            NSLog("Garden OS could not open the saved garden: %@", String(describing: error))
            do { container = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true)) }
            catch { fatalError("Could not open the Garden OS database: \(error)") }
        }
        weather = WeatherService()
        bridge = ClaudeBridge()
        haSync = HASync()
        scans = ScanStore()
        _app = State(initialValue: AppState(storageProblem: storageProblem))
        if storageProblem == nil && connect {
            // Claude and Home Assistant are only connected to the real garden, never to the temporary copy.
            HASyncCodec.assignIDs(container.mainContext)
            bridge.attach(container: container, weather: weather)
            haSync.attach(container)
            weather.haSync = haSync
            WaterRunner.shared.haSync = haSync
        }
        let w = weather
        Task {
            // Keeps the weather current while the app sits in the background serving Claude.
            while !Task.isCancelled {
                await w.refreshIfStale()
                try? await Task.sleep(for: .seconds(1800))
            }
        }
    }

    var body: some Scene {
        WindowGroup("Garden OS") {
            ContentView()
                .environment(weather)
                .environment(app)
                .environment(bridge)
                .environment(haSync)
                .environment(scans)
                .frame(minWidth: 1040, minHeight: 680)
        }
        .modelContainer(container)
        .defaultSize(width: 1320, height: 860)
        .windowToolbarStyle(.unified)
        .commands {
            // One garden, one window: "New" plants something instead of opening another window.
            CommandGroup(replacing: .newItem) {
                Button("Plant…") { app.startPlanting() }
                    .keyboardShortcut("n", modifiers: .command)
            }
            CommandGroup(after: .appInfo) {
                Button("Guided Setup…") { app.openSetup(at: 0) }
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Search Garden OS") { app.searchFocusRequests += 1 }
                    .keyboardShortcut("f", modifiers: .command)
            }
            CommandGroup(before: .toolbar) {
                ForEach(Array(AppTab.allCases.enumerated()), id: \.element) { i, tab in
                    Button(tab.rawValue) { app.tab = tab }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
                Divider()
                Button("Refresh Weather") {
                    let w = weather
                    Task { await w.refresh(latitude: Home.latitude, longitude: Home.longitude) }
                }
                .keyboardShortcut("r", modifiers: .command)
                Divider()
            }
            CommandGroup(replacing: .help) {
                Button("Garden OS Guide") { app.section = .learn }
                Button("To-Do List") { app.section = .next }
            }
        }

        Settings {
            TabView {
                SettingsView().environment(weather).tabItem { Label("Location", systemImage: "mappin.and.ellipse") }
                ScrollView { ClaudeConnectView().padding(20) }
                    .environment(bridge).tabItem { Label("Claude", systemImage: "iphone.radiowaves.left.and.right") }
                HomeAssistantView()
                    .environment(haSync).tabItem { Label("Home Assistant", systemImage: "house") }
            }
            .frame(width: 640, height: 620)
        }
        .modelContainer(container)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Keep running (and serving Claude) after the last window closes; quit explicitly with ⌘Q.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
