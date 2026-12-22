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
    @State private var app = AppState()
    // Plain references (not view state): the Claude bridge must run from launch, even with no window open.
    private let weather: WeatherService
    private let bridge: ClaudeBridge
    private let haSync: HASync
    let container: ModelContainer

    init() {
        do { container = try ModelContainer(for: Schema(ModelSchema.all)) }
        catch { fatalError("Could not open the Garden OS database: \(error)") }
        weather = WeatherService()
        bridge = ClaudeBridge()
        bridge.attach(container: container, weather: weather)
        haSync = HASync()
        haSync.attach(container)
        let w = weather
        Task { await w.refresh(latitude: Home.latitude, longitude: Home.longitude) }
    }

    var body: some Scene {
        WindowGroup("Garden OS") {
            ContentView()
                .environment(weather)
                .environment(app)
                .environment(bridge)
                .environment(haSync)
                .frame(minWidth: 1100, minHeight: 720)
        }
        .modelContainer(container)
        .commands {
            SidebarCommands()
            CommandGroup(after: .appInfo) {
                Button("Guided Setup…") { app.openSetup(at: 0) }
            }
        }

        Settings {
            TabView {
                SettingsView().environment(weather).tabItem { Label("Location", systemImage: "mappin") }
                ScrollView { ClaudeConnectView().padding() }.frame(width: 620, height: 640)
                    .environment(bridge).tabItem { Label("Claude", systemImage: "iphone.radiowaves.left.and.right") }
                HomeAssistantView().frame(width: 620, height: 560)
                    .environment(haSync).tabItem { Label("Home Assistant", systemImage: "house.and.flag") }
            }
        }
        .modelContainer(container)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Keep running (and serving Claude) after the last window closes; quit explicitly with ⌘Q.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
