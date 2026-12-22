import Foundation
import Observation

/// App-wide UI state: lets any screen open guided setup at a given step.
@Observable
@MainActor
final class AppState {
    var showOnboarding = false
    var onboardingStep = 0

    func openSetup(at step: Int) {
        onboardingStep = step
        showOnboarding = true
    }
}

enum OnboardingStep: Int, CaseIterable {
    case welcome, location, house, panels, beds, soil, water, seeds, goals, spending, trees, claude, done

    var title: String {
        switch self {
        case .welcome: "How Garden OS works"
        case .location: "Confirm your garden location"
        case .house: "House & fence dimensions"
        case .panels: "Solar panels & measured sun"
        case .beds: "Your beds"
        case .soil: "Your soil"
        case .water: "How you water"
        case .seeds: "Seeds you have"
        case .goals: "Your goals & favorite crops"
        case .spending: "What you've spent so far"
        case .trees: "Trace trees on the Sun Map"
        case .claude: "Connect Claude on your phone"
        case .done: "You're set up"
        }
    }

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
    static func steps(_ i: ActionInputs) -> [SetupStep] {
        let p = GardenProfile.current
        let trees = i.obstructions.filter { !$0.kind.isRectangular }.count
        let panelZones = i.zones.filter(\.panelShadeRisk)
        return [
            .init(step: .location, done: p.locationConfirmed, detail: "Weather, sun angles, and the satellite map all use these coordinates."),
            .init(step: .house, done: p.houseTraced || i.obstructions.contains { $0.kind == .building },
                  detail: "The house is the biggest shade source for the side yard."),
            .init(step: .panels, done: p.panelLowerEdgeFt != nil || p.panelHeightUnknown || panelZones.allSatisfy { $0.maxPlantHeightFt != nil },
                  detail: "The panel height limit keeps tall crops from shading your solar panels."),
            .init(step: .beds, done: !i.beds.isEmpty, detail: i.beds.isEmpty ? "No beds yet." : "\(i.beds.count) bed(s), \(i.beds.filter { $0.sunZone != nil }.count) linked to measured sun."),
            .init(step: .soil, done: p.soilAnswered || i.soils.contains(where: \.labTested), detail: "pH, organic matter, and texture drive the water math and crop fit."),
            .init(step: .water, done: p.waterQuestionsAnswered, detail: "\(p.irrigation.label), \(p.mulched ? "mulched" : "no mulch")."),
            .init(step: .seeds, done: p.seedsAnswered || !i.seeds.isEmpty, detail: "\(i.seeds.count) seed lot(s) in the vault."),
            .init(step: .goals, done: p.goalsAnswered, detail: "Goal: \(p.goal.label). \(p.favoriteCrops.count) favorite crop(s)."),
            .init(step: .spending, done: p.spendingAnswered || !i.expenses.isEmpty, detail: "\(i.expenses.count) expense(s) logged."),
            .init(step: .trees, done: trees > 0, detail: trees > 0 ? "\(trees) tree(s) traced." : "Done on the Sun Map, since it needs the satellite image."),
            .init(step: .claude, done: p.claudeAnswered, detail: "Lets you run Garden OS by messaging Claude from your phone."),
        ]
    }
}
