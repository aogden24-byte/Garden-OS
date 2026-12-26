import Foundation
import Observation
import SwiftData

/// App-wide UI state: lets any screen open guided setup at a given step.
@Observable
@MainActor
final class AppState {
    var showOnboarding = false
    var onboardingStep = 0
    /// The screen the main window is showing. Remembered between launches.
    var section: AppSection {
        didSet {
            lastInTab[section.tab] = section
            UserDefaults.standard.set(section.rawValue, forKey: "lastSection")
        }
    }
    /// The last screen visited in each tab, so switching tabs returns you where you were.
    private var lastInTab: [AppTab: AppSection] = [:]

    // MARK: Search

    /// What's typed in the search box. It stays put while you move around, so opening a result doesn't lose the search.
    var searchText = "" {
        didSet { if searchText != oldValue { searchOpened = [] } }
    }
    /// Whether the list of results is showing under the search box.
    var searchOpen = false
    /// Results already opened from the current search, so the list can mark them.
    var searchOpened: Set<String> = []
    /// Goes up by one to put the cursor in the search box (⌘F).
    var searchFocusRequests = 0
    /// The one thing the next screen should show: a pest, a seed, a bed. The screen takes it and clears it.
    var target: Destination?
    #if DEBUG
    var searchPicked = false
    #endif

    /// Goes to a screen, or to one thing on it.
    func open(_ destination: Destination) {
        guard let s = destination.section else { return }
        if case .screen = destination { target = nil } else { target = destination }
        section = s
    }

    /// Set when the saved garden couldn't be opened at launch. The window explains it instead of quietly showing an empty garden.
    let storageProblem: String?

    init(storageProblem: String? = nil) {
        self.storageProblem = storageProblem
        let saved = UserDefaults.standard.string(forKey: "lastSection").flatMap(AppSection.init(rawValue:))
        // The 3D yard is the home screen. Open on it once after it first arrives, then remember as usual.
        let seen3D = UserDefaults.standard.bool(forKey: "didOpen3DYard")
        UserDefaults.standard.set(true, forKey: "didOpen3DYard")
        section = seen3D ? saved ?? .yard3D : .yard3D
        lastInTab[section.tab] = section
    }

    var tab: AppTab {
        get { section.tab }
        set { if newValue != section.tab { section = lastInTab[newValue] ?? newValue.sections[0] } }
    }

    func openSetup(at step: Int) {
        onboardingStep = step
        showOnboarding = true
    }

    // MARK: Planting

    /// The guided "Plant…" flow, while it's open or waiting for a spot to be clicked in the 3D Yard.
    var planting: PlantDraft?
    /// Whether the planting window is showing. It steps aside while a spot is picked in the yard.
    var showPlantSheet = false
    /// True while the 3D Yard is waiting for a click that says where to plant.
    var pickingSpot = false

    /// Opens the planting flow, optionally already pointed at a bed.
    func startPlanting(in bed: PersistentIdentifier? = nil) {
        let draft = planting ?? PlantDraft()
        if let bed { draft.spot = .bed(bed); draft.step = draft.cropID == nil ? .crop : .advice }
        planting = draft
        pickingSpot = false
        showPlantSheet = true
    }

    /// Opens the planting flow for seedlings that were started inside, with the crop already chosen.
    func plantOut(_ tray: SeedTray) {
        let draft = PlantDraft()
        draft.cropID = tray.cropID
        draft.variety = tray.variety
        draft.quantity = max(1, tray.count)
        draft.trayID = tray.persistentModelID
        planting = draft
        pickingSpot = false
        showPlantSheet = true
    }

    /// Hides the planting window and sends the 3D Yard into pick mode. The yard answers with `pickedSpot`.
    func pickSpotInYard() {
        pickingSpot = true
        showPlantSheet = false
        section = .yard3D
    }

    func pickedSpot(_ spot: PlantSpot) {
        let draft = planting ?? PlantDraft()
        draft.spot = spot
        draft.step = draft.cropID == nil ? .crop : .advice
        planting = draft
        pickingSpot = false
        showPlantSheet = true
    }

    /// Cancel in the yard: back to the planting window where it was.
    func cancelPickingSpot() {
        pickingSpot = false
        showPlantSheet = planting != nil
    }

    /// The Transplant window, optionally already pointed at one planting.
    var showTransplant = false
    var transplantID: PersistentIdentifier?
    func startTransplant(_ planting: PersistentIdentifier? = nil) {
        finishPlanting()
        transplantID = planting
        showTransplant = true
    }
    func finishTransplant() { showTransplant = false; transplantID = nil }

    func finishPlanting() {
        showPlantSheet = false
        pickingSpot = false
        planting = nil
    }
}

/// What's been chosen so far in the guided "Plant…" flow. It lives on `AppState` so it survives the window
/// stepping aside while a spot is clicked in the 3D Yard.
@Observable
@MainActor
final class PlantDraft {
    enum Step: Int { case place, crop, advice, record }
    var step = Step.place
    var spot: PlantSpot?
    var cropID: String?
    var variety = ""
    var date = Date.now
    var quantity = 1
    var seedPacketID: PersistentIdentifier?
    var seedsUsed: Double?
    /// Name for the bed Garden OS makes when the spot is open ground.
    var newBedName = ""
    /// True when the seeds are being started in trays under cover instead of planted in the garden.
    var indoors = false
    var indoorPlace = StartPlace.house
    /// Seed, or a cutting or division taken from a living plant.
    var startKind = StartKind.seed
    /// The seedling habitat (shelf with a grow light) the tray goes in, if any.
    var habitatID: PersistentIdentifier?
    /// Set when this planting is a tray of seedlings going out into the garden.
    var trayID: PersistentIdentifier?
    #if DEBUG
    /// `-uiPlant advice`: the step to jump to once the window has beds to work with.
    var debugStep: String?
    #endif

    var crop: Crop? { cropID.flatMap(CropDatabase.crop) }
}

enum OnboardingStep: Int, CaseIterable {
    case welcome, location, house, panels, beds, soil, water, seeds, goals, spending, trees, claude, done

    var title: String {
        switch self {
        case .welcome: "How Garden OS works"
        case .location: "Where your garden is"
        case .house: "House and fence sizes"
        case .panels: "Solar panels and measured sun"
        case .beds: "Your beds"
        case .soil: "Your soil"
        case .water: "How you water"
        case .seeds: "Seeds you have"
        case .goals: "Your goals and favorite crops"
        case .spending: "What you've spent so far"
        case .trees: "Trace trees on the Sun Map"
        case .claude: "Connect Claude on your phone"
        case .done: "You're set up"
        }
    }

    /// Name used in the list of steps down the side of guided setup.
    var shortTitle: String {
        switch self {
        case .welcome: "Welcome"
        case .location: "Location"
        case .house: "House & Fence"
        case .panels: "Solar Panels"
        case .beds: "Beds"
        case .soil: "Soil"
        case .water: "Watering"
        case .seeds: "Seeds"
        case .goals: "Goals"
        case .spending: "Spending"
        case .trees: "Trees"
        case .claude: "Claude"
        case .done: "Finish"
        }
    }

    /// Steps with answers to save. The others only explain something.
    var asksQuestions: Bool { ![.welcome, .trees, .done].contains(self) }

    var symbol: String {
        switch self {
        case .welcome: "sparkles"
        case .location: "mappin.and.ellipse"
        case .house: "house.fill"
        case .panels: "sun.max.fill"
        case .beds: "square.grid.2x2.fill"
        case .soil: "mountain.2.fill"
        case .water: "drop.fill"
        case .seeds: "archivebox.fill"
        case .goals: "target"
        case .spending: "dollarsign.circle.fill"
        case .trees: "tree.fill"
        case .claude: "iphone.radiowaves.left.and.right"
        case .done: "checkmark.seal.fill"
        }
    }
}

struct SetupStep: Identifiable {
    let step: OnboardingStep
    let done: Bool
    let detail: String
    var id: Int { step.rawValue }
    var title: String { step.title }
}

@MainActor
enum SetupProgress {
    /// "1 bed", "3 beds".
    private static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : (noun.hasSuffix("s") ? "es" : "s"))" }

    static func steps(_ i: ActionInputs) -> [SetupStep] {
        let p = GardenProfile.current
        let trees = i.obstructions.filter { !$0.kind.isRectangular }.count
        let panelZones = i.zones.filter(\.panelShadeRisk)
        return [
            .init(step: .location, done: p.locationConfirmed, detail: "Weather, sun angles and the satellite map all use this spot."),
            .init(step: .house, done: p.houseTraced || i.obstructions.contains { $0.kind == .building },
                  detail: "The house casts the most shade on the side yard."),
            .init(step: .panels, done: p.panelLowerEdgeFt != nil || p.panelHeightUnknown || panelZones.allSatisfy { $0.maxPlantHeightFt != nil },
                  detail: "The panel height limit keeps tall crops from shading your solar panels."),
            .init(step: .beds, done: !i.beds.isEmpty, detail: i.beds.isEmpty ? "No beds yet." : "\(count(i.beds.count, "bed")), \(i.beds.filter { $0.sunZone != nil }.count) linked to measured sun."),
            .init(step: .soil, done: p.soilAnswered || i.soils.contains(where: \.labTested), detail: "Acidity, organic matter and how sandy the soil is decide how much water beds hold and which crops fit."),
            .init(step: .water, done: p.waterQuestionsAnswered, detail: "\(p.irrigation.label), \(p.mulched ? "mulched" : "no mulch")."),
            .init(step: .seeds, done: p.seedsAnswered || !i.seeds.isEmpty, detail: "\(count(i.seeds.count, "seed packet")) in the Seed Vault."),
            .init(step: .goals, done: p.goalsAnswered, detail: "Goal: \(p.goal.label). \(count(p.favoriteCrops.count, "favorite crop"))."),
            .init(step: .spending, done: p.spendingAnswered || !i.expenses.isEmpty, detail: "\(count(i.expenses.count, "expense")) recorded."),
            .init(step: .trees, done: trees > 0, detail: trees > 0 ? "\(count(trees, "tree")) on the Sun Map." : "Done on the Sun Map, where you can see the trees in the satellite photo."),
            .init(step: .claude, done: p.claudeAnswered, detail: "Lets you use Garden OS by messaging Claude from your phone."),
        ]
    }
}
