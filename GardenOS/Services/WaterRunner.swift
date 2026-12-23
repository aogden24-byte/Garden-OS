import Foundation
import SwiftData
import Observation

/// Runs a water line's valve through Home Assistant for a set time, then turns it off and writes down the watering
/// for every bed on it.
@Observable
@MainActor
final class WaterRunner {
    static let shared = WaterRunner()
    weak var haSync: HASync?
    /// Valves running now: entity id → when they switch off.
    private(set) var running: [String: Date] = [:]
    private(set) var lastError: String?
    private var timers: [String: Task<Void, Never>] = [:]

    var canRun: Bool { haSync?.state == .connected || haSync?.state == .needsUpload }

    func endTime(for entity: String) -> Date? { running[entity] }

    /// Opens the valve for `minutes`, then closes it and logs the water the beds on it received.
    func run(_ line: WaterLine, minutes: Int, beds: [GardenBed], context: ModelContext) {
        guard let ha = haSync else { lastError = "Home Assistant isn't set up."; return }
        let entity = line.valveEntity, name = line.name, rate = line.ratePerHour
        let onBeds = beds.filter { $0.waterSwitch == entity }
        lastError = nil
        timers[entity]?.cancel()
        let ends = Date.now.addingTimeInterval(Double(minutes) * 60)
        running[entity] = ends
        timers[entity] = Task { [weak self] in
            do {
                try await ha.setValve(entity, on: true)
                try await Task.sleep(for: .seconds(Double(minutes) * 60))
                try await ha.setValve(entity, on: false)
                let inches = rate * Double(minutes) / 60
                for b in onBeds { context.insert(WaterLog(inches: inches, note: "Ran \(name) for \(minutes) min", bed: b)) }
                line.lastRunAt = .now; line.lastRunMinutes = Double(minutes)
                try? context.save()
            } catch is CancellationError {
                // Stopped early: `stop` logs what ran.
            } catch {
                self?.lastError = "Couldn't run \(name): \(error.localizedDescription)"
            }
            if self?.running[entity] == ends { self?.running[entity] = nil }
        }
    }

    /// Closes the valve now and logs the minutes it did run.
    func stop(_ line: WaterLine, beds: [GardenBed], context: ModelContext) {
        guard let ha = haSync else { return }
        let entity = line.valveEntity
        let started = running[entity].map { $0.timeIntervalSinceNow } // seconds left
        timers[entity]?.cancel()
        timers[entity] = nil
        running[entity] = nil
        Task {
            do { try await ha.setValve(entity, on: false) } catch { lastError = "Couldn't turn off \(line.name): \(error.localizedDescription)" }
        }
        // Minutes run so far = planned − left; only known while a run was in progress.
        if let left = started, let planned = plannedMinutes[entity], planned * 60 - left > 30 {
            let minutes = max(1, Int(((planned * 60 - left) / 60).rounded()))
            let inches = line.ratePerHour * Double(minutes) / 60
            for b in beds where b.waterSwitch == entity { context.insert(WaterLog(inches: inches, note: "Ran \(line.name) for \(minutes) min (stopped early)", bed: b)) }
            line.lastRunAt = .now; line.lastRunMinutes = Double(minutes)
            try? context.save()
        }
        plannedMinutes[entity] = nil
    }

    private var plannedMinutes: [String: Double] = [:]

    /// Remembers how long a run was meant to be, so an early stop can log the right amount.
    func noteRun(_ line: WaterLine, minutes: Int, beds: [GardenBed], context: ModelContext) {
        plannedMinutes[line.valveEntity] = Double(minutes)
        run(line, minutes: minutes, beds: beds, context: context)
    }
}
