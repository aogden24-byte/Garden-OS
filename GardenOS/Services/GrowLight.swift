import Foundation
import SwiftData

/// What a seedling habitat's grow light should be doing, worked out from the seedlings growing under it.
@MainActor
enum GrowLightAdvisor {
    struct Advice {
        /// Hours of light a day. Zero when nothing is growing there.
        let hours: Double
        let headline: String
        let why: String
        let tips: [String]
    }

    static let defaultOnMinute = 6 * 60

    static func advice(for trays: [SeedTray]) -> Advice {
        let growing = trays.filter(\.isGrowing)
        guard !growing.isEmpty else {
            return Advice(hours: 0, headline: "Nothing is growing here, so the light can stay off",
                          why: "When you start seeds here (Plant → Start Seeds Inside), Garden OS works out how long the light should run.", tips: [])
        }
        // Fruiting, heat-loving crops want the long day; leafy crops and herbs do well on a little less.
        let hungry = growing.filter { t in
            guard let c = t.crop else { return false }
            return c.season != .cool || c.family == .nightshade || c.family == .cucurbit
        }
        let hours: Double = hungry.isEmpty ? 14 : 16
        let names = Array(Set((hungry.isEmpty ? growing : hungry).compactMap { $0.crop?.name.lowercased() })).sorted().formatted(.list(type: .and))
        var why = hungry.isEmpty
            ? "Leafy crops and herbs (\(names)) grow stocky on 14 hours of light a day."
            : "Fruiting, warm-season seedlings (\(names)) want 16 hours of light a day to stay short and stocky."
        why += " More than 16 does no good: seedlings need about 8 hours of dark to grow properly."
        var tips = [
            "Keep an LED shop light 2 to 4 inches above the tops of the seedlings. A stronger LED grow panel sits higher, usually 12 to 18 inches: follow its label. Raise the light as they grow.",
            "Tall, pale, leaning seedlings mean the light is too far away or on too few hours. Bleached or crisp leaf tips mean it is too close.",
        ]
        if growing.contains(where: { $0.isCutting && $0.rootedAt == nil && $0.startKind != .division }) {
            tips.insert("Cuttings that have not rooted yet want bright light but not the full glare: keep them at the edge of the shelf, or a few inches lower than the seedlings, until roots show.", at: 0)
        }
        if let youngest = growing.filter({ !$0.isCutting }).map(\.daysOld).min(), youngest < 5 {
            tips.insert("Seed sown in the last few days doesn't need light until it sprouts, but leave the schedule running so the light is already on the day it comes up.", at: 0)
        }
        if growing.contains(where: { $0.daysOld >= 21 }) {
            tips.append("Seedlings three weeks old or more should start spending part of each day outside to toughen up. The light still covers the hours they are inside.")
        }
        return Advice(hours: hours, headline: "Run the grow light \(Int(hours)) hours a day", why: why, tips: tips)
    }

    /// "6:00 AM"
    nonisolated static func clock(_ minute: Int) -> String {
        let m = ((minute % 1440) + 1440) % 1440
        let d = Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: .now) ?? .now
        return d.formatted(date: .omitted, time: .shortened)
    }

    /// "6:00 AM to 10:00 PM"
    nonisolated static func span(on: Int, hours: Double) -> String { "\(clock(on)) to \(clock(on + Int((hours * 60).rounded())))" }

    /// Whether the light should be on at this moment under a schedule.
    nonisolated static func shouldBeOn(on: Int, hours: Double, at date: Date = .now) -> Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let off = (on + Int((hours * 60).rounded())) % 1440
        return on <= off ? (now >= on && now < off) : (now >= on || now < off)
    }
}

extension Obstruction {
    /// Seedlings still growing in this habitat.
    var growingTrays: [SeedTray] { trays.filter(\.isGrowing) }
    /// The name Home Assistant files this habitat's light schedule under. Made once and kept.
    var scheduleID: String {
        if let k = habitatKey { return "gardenos_growlight_\(k)" }
        let k = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(12)
        habitatKey = String(k)
        return "gardenos_growlight_\(k)"
    }
    /// "6:00 AM to 10:00 PM, 16 hours a day" for the schedule saved in Home Assistant, if there is one.
    var savedScheduleText: String? {
        guard let on = lightScheduleOn, let h = lightScheduleHours else { return nil }
        return "\(GrowLightAdvisor.span(on: on, hours: h)), \(h.formatted()) hours a day"
    }
}

extension HASync {
    struct SwitchInfo: Identifiable, Hashable {
        let id: String
        let name: String
        let isOn: Bool
    }

    var isUp: Bool { state == .connected || state == .needsUpload }

    /// Switches, plugs and lights in Home Assistant, the ones that sound like a grow light first.
    func lightSwitches() async throws -> [SwitchInfo] {
        let states = try await rawCommand("get_states") as? [[String: Any]] ?? []
        let words = ["grow", "seed", "plant", "habitat", "nursery", "shed", "plug", "outlet", "lamp"]
        func likely(_ s: SwitchInfo) -> Bool { let hay = (s.id + " " + s.name).lowercased(); return words.contains(where: hay.contains) }
        return states.compactMap { s -> SwitchInfo? in
            guard let id = s["entity_id"] as? String, ["switch", "light", "input_boolean"].contains(id.split(separator: ".").first.map(String.init) ?? "") else { return nil }
            let name = ((s["attributes"] as? [String: Any])?["friendly_name"] as? String) ?? id
            return SwitchInfo(id: id, name: name, isOn: (s["state"] as? String) == "on")
        }
        .sorted { a, b in likely(a) != likely(b) ? likely(a) : a.name < b.name }
    }

    /// Whether a switch is on right now. Nil when Home Assistant doesn't know it.
    func isOn(_ entity: String) async throws -> Bool? {
        let states = try await rawCommand("get_states") as? [[String: Any]] ?? []
        guard let s = states.first(where: { $0["entity_id"] as? String == entity }), let v = s["state"] as? String, v == "on" || v == "off" else { return nil }
        return v == "on"
    }

    private func restRequest(_ path: String, method: String, body: [String: Any]? = nil) async throws -> (Int, Data) {
        guard let ws = Self.socketURL(from: url), var comps = URLComponents(url: ws, resolvingAgainstBaseURL: false) else { throw SyncError("The Home Assistant address in Settings isn't usable.") }
        comps.scheme = comps.scheme == "wss" ? "https" : "http"
        comps.path = path
        guard let u = comps.url else { throw SyncError("The Home Assistant address in Settings isn't usable.") }
        let token = await Task.detached(priority: .userInitiated) { Self.token() }.value
        guard let token else { throw SyncError("No Home Assistant token is saved. Paste one in Settings → Home Assistant.") }
        var req = URLRequest(url: u, timeoutInterval: 20)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    private static func hhmm(_ minute: Int) -> String {
        let m = ((minute % 1440) + 1440) % 1440
        return String(format: "%02d:%02d:00", m / 60, m % 60)
    }

    /// Saves a daily on/off schedule for a light as an automation inside Home Assistant, so it runs whether or not this Mac is awake.
    /// It also puts the light in the right state whenever Home Assistant restarts.
    func saveLightSchedule(id: String, name: String, entity: String, onMinute: Int, hours: Double) async throws {
        let on = Self.hhmm(onMinute), off = Self.hhmm(onMinute + Int((hours * 60).rounded()))
        let turnOn: [String: Any] = ["service": "homeassistant.turn_on", "target": ["entity_id": entity]]
        let turnOff: [String: Any] = ["service": "homeassistant.turn_off", "target": ["entity_id": entity]]
        func when(_ trigger: String, _ extra: [[String: Any]] = [], _ then: [String: Any]) -> [String: Any] {
            ["conditions": [["condition": "trigger", "id": trigger]] + extra, "sequence": [then]]
        }
        let config: [String: Any] = [
            "alias": "Garden OS: \(name) grow light",
            "description": "Made by Garden OS. On at \(on), off at \(off). Change the times in Garden OS (3D Yard, select the habitat), not here.",
            "mode": "single",
            "trigger": [["platform": "time", "at": on, "id": "on"], ["platform": "time", "at": off, "id": "off"],
                        ["platform": "homeassistant", "event": "start", "id": "start"]],
            "action": [["choose": [when("on", [], turnOn), when("off", [], turnOff),
                                   when("start", [["condition": "time", "after": on, "before": off]], turnOn),
                                   when("start", [], turnOff)]]],
        ]
        let (code, data) = try await restRequest("/api/config/automation/config/\(id)", method: "POST", body: config)
        guard (200..<300).contains(code) else { throw SyncError(Self.restProblem(code, data, doing: "save the schedule")) }
        // Read it back: only say it's set when Home Assistant really has it.
        let (check, _) = try await restRequest("/api/config/automation/config/\(id)", method: "GET")
        guard (200..<300).contains(check) else { throw SyncError("Home Assistant took the schedule but doesn't show it (code \(check)). Look under Settings → Automations in Home Assistant.") }
    }

    func removeLightSchedule(id: String) async throws {
        let (code, data) = try await restRequest("/api/config/automation/config/\(id)", method: "DELETE")
        // Already gone counts as removed.
        guard (200..<300).contains(code) || code == 404 || code == 400 else { throw SyncError(Self.restProblem(code, data, doing: "remove the schedule")) }
    }

    private static func restProblem(_ code: Int, _ data: Data, doing: String) -> String {
        let said = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["message"] as? String
        switch code {
        case 401, 403: return "Home Assistant wouldn't let Garden OS \(doing): the token needs to belong to an administrator."
        default: return "Home Assistant couldn't \(doing) (code \(code)\(said.map { ": \($0)" } ?? ""))."
        }
    }
}
