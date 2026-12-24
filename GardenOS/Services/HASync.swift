import Foundation
import Observation
import Security
import SwiftData

/// Keeps the Mac app and the Garden OS Home Assistant integration in sync over HA's WebSocket API.
/// Home Assistant is the source of truth; the Mac keeps a full local copy for offline use.
@Observable
@MainActor
final class HASync {
    enum State: Equatable {
        case off, connecting, connected, needsUpload, error(String)
        var label: String {
            switch self {
            case .off: "Off. The garden is kept on this Mac only."
            case .connecting: "Connecting…"
            case .connected: "Connected to Home Assistant"
            case .needsUpload: "Connected. Home Assistant has no garden yet."
            case .error(let e): e
            }
        }
    }

    private(set) var state: State = .off
    private(set) var lastSync: Date?
    private(set) var revision = 0
    private(set) var pushedChanges = 0
    var url: String { didSet { UserDefaults.standard.set(url, forKey: "haURL") } }
    var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "haSyncEnabled"); enabled ? connect() : disconnect() } }

    private var container: ModelContainer?
    private var socket: URLSessionWebSocketTask?
    private var nextID = 1
    private var pending: [Int: CheckedContinuation<[String: Any], Error>] = [:]
    /// Commands whose answer isn't a dictionary (lists of states, say).
    private var pendingRaw: [Int: CheckedContinuation<Any, Error>] = [:]
    private var subscriptionID: Int?
    private var lastFingerprint: [String: String] = [:]
    private var applyingRemote = false
    private var pushTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var reconnectDelay: Double = 2
    private var retryDelay: Double = 5
    /// One sync job runs at a time. These remember what was asked for while one was running.
    private var syncing = false
    private var wantsPull = false
    private var wantsPush = false

    static let defaultURL = ""
    private static let gardenCollections = ["beds", "plantings", "seeds", "expenses", "harvests"]
    private static let commandTimeout: Double = 60
    private static let backupsToKeep = 20

    init() {
        let d = UserDefaults.standard
        url = d.string(forKey: "haURL") ?? Self.defaultURL
        enabled = d.bool(forKey: "haSyncEnabled")
    }

    func attach(_ container: ModelContainer) {
        self.container = container
        // Garden records are saved through SwiftData. Profile answers, Almanac notes and prices live in preferences.
        for name in [ModelContext.didSave, UserDefaults.didChangeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.localChanged() }
            })
        }
        if enabled { connect() }
    }

    // MARK: Token (Keychain item created with: security add-generic-password -a garden-os -s home-assistant -w)

    nonisolated static func token() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: "garden-os",
                                kSecAttrService as String: "home-assistant", kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func saveToken(_ t: String) -> Bool {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: "garden-os", kSecAttrService as String: "home-assistant"]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(t.utf8)
        add[kSecAttrLabel as String] = "Garden OS Home Assistant token"
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    // MARK: Connection

    /// Turns what was typed in Settings into the WebSocket address. "homeassistant.local:8123" works without "http://".
    static func socketURL(from text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if !t.contains("://") {
            let local = t.contains(":") || t.hasSuffix(".local") || t.allSatisfy { $0.isNumber || $0 == "." }
            t = (local ? "http://" : "https://") + t
        }
        guard var comps = URLComponents(string: t), comps.host?.isEmpty == false else { return nil }
        comps.scheme = ["http", "ws"].contains(comps.scheme?.lowercased() ?? "") ? "ws" : "wss"
        comps.path = "/api/websocket"
        comps.query = nil
        return comps.url
    }

    func connect() {
        guard socket == nil, !openingSocket else { return }
        guard let wsURL = Self.socketURL(from: url) else {
            state = .error(url.trimmingCharacters(in: .whitespaces).isEmpty ? "Enter your Home Assistant address in Settings → Home Assistant." : "That Home Assistant address isn't a valid web address.")
            return
        }
        state = .connecting
        openingSocket = true
        Task {
            // Reading the Keychain can sit behind a macOS permission dialog. Never hold up the app's launch for it:
            // the window opens, and the Home Assistant link waits until the dialog is answered.
            let token = await Task.detached(priority: .userInitiated) { Self.token() }.value
            openingSocket = false
            guard socket == nil, enabled else { return }   // switched off or restarted meanwhile
            guard let token else { state = .error("No Home Assistant token is saved. Paste one in Settings → Home Assistant."); return }
            let task = URLSession.shared.webSocketTask(with: wsURL)
            task.maximumMessageSize = 64 << 20
            socket = task
            task.resume()
            do {
                try await authenticate(token, on: task)
                try await start()
                reconnectDelay = 2
            } catch {
                // If sync was switched off (or restarted) while connecting, this failure belongs to the old connection.
                if socket === task { fail(error.localizedDescription) }
            }
        }
    }
    private var openingSocket = false

    func disconnect() {
        closeSocket(throwing: URLError(.cancelled))
        state = .off
    }

    /// Starts over with the address and token as they are now. Does nothing while sync is switched off.
    func reconnect() {
        guard enabled else { return }
        disconnect()
        connect()
    }

    private func closeSocket(throwing error: Error) {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        let waiting = pending
        pending = [:]
        waiting.values.forEach { $0.resume(throwing: error) }
        subscriptionID = nil
        pushTask?.cancel()
        retryTask?.cancel()
        wantsPull = false
        wantsPush = false
    }

    private func fail(_ message: String) {
        closeSocket(throwing: URLError(.networkConnectionLost))
        state = .error(message)
        guard enabled else { return }
        let delay = reconnectDelay
        reconnectDelay = min(reconnectDelay * 2, 300)
        Task { try? await Task.sleep(for: .seconds(delay)); if self.enabled && self.socket == nil { self.connect() } }
    }

    private func receiveRaw(from s: URLSessionWebSocketTask) async throws -> [String: Any] {
        let msg = try await s.receive()
        let data: Data = switch msg { case .data(let d): d; case .string(let t): Data(t.utf8); @unknown default: Data() }
        return (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func sendRaw(_ obj: [String: Any]) async throws {
        guard let socket else { throw SyncError("Not connected to Home Assistant.") }
        // A number that isn't finite (a failed calculation) can't be written as JSON and would crash the encoder.
        guard JSONSerialization.isValidJSONObject(obj) else { throw SyncError("A garden record holds a value that can't be sent. Nothing was changed.") }
        let d = try JSONSerialization.data(withJSONObject: obj)
        try await socket.send(.string(String(decoding: d, as: UTF8.self)))
    }

    private func authenticate(_ token: String, on task: URLSessionWebSocketTask) async throws {
        let hello = try await receiveRaw(from: task)
        guard hello["type"] as? String == "auth_required" else { throw SyncError("Unexpected greeting from Home Assistant") }
        try await sendRaw(["type": "auth", "access_token": token])
        let res = try await receiveRaw(from: task)
        guard res["type"] as? String == "auth_ok" else { throw SyncError("Home Assistant rejected the token (\(res["message"] as? String ?? "auth_invalid"))") }
        Task { await self.readLoop(task) }
    }

    private func readLoop(_ task: URLSessionWebSocketTask) async {
        while socket === task {
            do {
                let m = try await receiveRaw(from: task)
                if socket === task { handle(m) }
            } catch {
                if socket === task { fail("Connection lost: \(error.localizedDescription)") }
                return
            }
        }
    }

    private func handle(_ m: [String: Any]) {
        guard let id = m["id"] as? Int else { return }
        if m["type"] as? String == "event", id == subscriptionID {
            let rev = (m["event"] as? [String: Any])?["revision"] as? Int ?? 0
            if rev > revision { requestSync(pull: true) }
            return
        }
        let failure: SyncError? = m["success"] as? Bool == true ? nil
            : SyncError((m["error"] as? [String: Any])?["message"] as? String ?? "Request failed", code: (m["error"] as? [String: Any])?["code"] as? String)
        if let raw = pendingRaw.removeValue(forKey: id) {
            if let failure { raw.resume(throwing: failure) } else { raw.resume(returning: m["result"] ?? NSNull()) }
            return
        }
        guard let cont = pending.removeValue(forKey: id) else { return }
        if let failure { cont.resume(throwing: failure) } else { cont.resume(returning: m["result"] as? [String: Any] ?? [:]) }
    }

    /// Like `command`, for answers that aren't dictionaries.
    private func commandRaw(_ type: String, _ fields: [String: Any] = [:]) async throws -> Any {
        guard socket != nil else { throw SyncError("Not connected to Home Assistant.") }
        let id = nextID; nextID += 1
        var msg = fields; msg["id"] = id; msg["type"] = type
        return try await withCheckedThrowingContinuation { cont in
            pendingRaw[id] = cont
            Task {
                do { try await sendRaw(msg) } catch { giveUp(on: id, error); return }
                try? await Task.sleep(for: .seconds(Self.commandTimeout))
                giveUp(on: id, SyncError("Home Assistant didn't answer in time."))
            }
        }
    }

    /// For other files of this class: a command whose answer is a list.
    func rawCommand(_ type: String, _ fields: [String: Any] = [:]) async throws -> Any { try await commandRaw(type, fields) }

    // MARK: Watering valves

    struct ValveInfo: Identifiable, Hashable {
        let id: String
        let name: String
        let isOn: Bool
    }

    /// Switches and valves in Home Assistant that look like they water something, misters first.
    func irrigationValves() async throws -> [ValveInfo] {
        let states = try await commandRaw("get_states") as? [[String: Any]] ?? []
        let words = ["mist", "irrig", "valve", "sprink", "drip", "hose", "zone", "garden", "water"]
        let skip = ["heater", "pump", "pool", "softener", "leak", "camera", "notification", "motion", "recording", "spotlight", "audio", "stream", "power"]
        return states.compactMap { s -> ValveInfo? in
            guard let id = s["entity_id"] as? String, ["switch", "valve", "input_boolean"].contains(id.split(separator: ".").first.map(String.init) ?? "") else { return nil }
            let name = ((s["attributes"] as? [String: Any])?["friendly_name"] as? String) ?? id
            let hay = (id + " " + name).lowercased()
            guard words.contains(where: hay.contains), !skip.contains(where: hay.contains) else { return nil }
            let state = (s["state"] as? String) ?? ""
            return ValveInfo(id: id, name: name, isOn: state == "on" || state == "open")
        }
        .sorted { a, b in
            let am = a.id.contains("mist"), bm = b.id.contains("mist")
            return am != bm ? am : a.name < b.name
        }
    }

    /// Turns a valve or switch on or off.
    func setValve(_ entity: String, on: Bool) async throws {
        let domain = String(entity.split(separator: ".").first ?? "switch")
        let service = domain == "valve" ? (on ? "open_valve" : "close_valve") : (on ? "turn_on" : "turn_off")
        _ = try await command("call_service", ["domain": domain, "service": service, "service_data": ["entity_id": entity]])
    }

    @discardableResult
    func command(_ type: String, _ fields: [String: Any] = [:]) async throws -> [String: Any] {
        guard socket != nil else { throw SyncError("Not connected to Home Assistant.") }
        let id = nextID; nextID += 1
        var msg = fields; msg["id"] = id; msg["type"] = type
        return try await withCheckedThrowingContinuation { cont in
            pending[id] = cont
            Task {
                do { try await sendRaw(msg) } catch { giveUp(on: id, error); return }
                try? await Task.sleep(for: .seconds(Self.commandTimeout))
                giveUp(on: id, SyncError("Home Assistant didn't answer in time."))
            }
        }
    }

    private func giveUp(on id: Int, _ error: Error) {
        pending.removeValue(forKey: id)?.resume(throwing: error)
        pendingRaw.removeValue(forKey: id)?.resume(throwing: error)
    }

    // MARK: Sync

    private static func hasGarden(_ data: [String: Any]) -> Bool {
        gardenCollections.contains { !((data[$0] as? [String: Any]) ?? [:]).isEmpty }
    }

    /// The garden inside a reply from Home Assistant. A reply with collections missing is refused,
    /// because applying it would delete everything it leaves out.
    private static func gardenData(in snap: [String: Any]) throws -> [String: Any] {
        guard var data = snap["data"] as? [String: Any], HASyncCodec.core.allSatisfy({ data[$0] is [String: Any] }) else {
            throw SyncError("Home Assistant sent an incomplete copy of the garden, so nothing was changed on this Mac.")
        }
        // Newer versions of the integration say which kinds of record they keep. An older one keeps only the core
        // kinds, so plants, the care log and water lines are neither sent to it nor taken from it.
        let named = Set(snap["collections"] as? [String] ?? [])
        let kept = Set(HASyncCodec.core).union(HASyncCodec.extra.filter { named.contains($0) && data[$0] is [String: Any] })
        HASyncCodec.remoteCollections = kept
        for c in HASyncCodec.extra where !kept.contains(c) { data[c] = nil }
        return data
    }

    /// True when the connected Home Assistant is too old to keep trees and shrubs, the care log and water lines.
    var needsIntegrationUpdate: Bool {
        guard state == .connected || state == .needsUpload else { return false }
        return !HASyncCodec.extra.allSatisfy(HASyncCodec.remoteCollections.contains)
    }

    /// The garden as it is sent to Home Assistant: only the kinds of record that Home Assistant keeps.
    private static func sendable(_ local: [String: Any]) -> [String: Any] {
        local.filter { !HASyncCodec.extra.contains($0.key) || HASyncCodec.remoteCollections.contains($0.key) }
    }

    private func start() async throws {
        guard let ctx = container?.mainContext else { return }
        syncing = true
        defer { syncing = false; runQueuedSync() }
        let id = nextID
        subscriptionID = id
        try await command("garden_os/subscribe")
        let snap = try await command("garden_os/export")
        let remote = try Self.gardenData(in: snap)
        revision = snap["revision"] as? Int ?? 0
        let local = HASyncCodec.export(ctx)
        if !Self.hasGarden(remote) && Self.hasGarden(local) {
            state = .needsUpload
            return
        }
        state = .connected
        retryDelay = 5
        if let saved = Self.loadFingerprint(), !saved.isEmpty {
            // Offline edits: anything that changed locally since the last successful sync goes up first.
            lastFingerprint = saved
            await pull()
        } else {
            // First time this Mac meets a Home Assistant that already has a garden: Home Assistant's copy wins.
            backupLocal(local)
            applyRemote(remote)
        }
    }

    private static var stateURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ha-sync-state.json")
    }
    static func loadFingerprint() -> [String: String]? {
        guard let d = try? Data(contentsOf: stateURL) else { return nil }
        return try? JSONDecoder().decode([String: String].self, from: d)
    }
    private func saveFingerprint() {
        if let d = try? JSONEncoder().encode(lastFingerprint) { try? d.write(to: Self.stateURL, options: .atomic) }
    }

    /// One-time migration: copy everything on this Mac into Home Assistant.
    func uploadThisMac(replace: Bool = false) async {
        guard let ctx = container?.mainContext, !syncing else { return }
        syncing = true
        defer { syncing = false; runQueuedSync() }
        let local = HASyncCodec.export(ctx)
        backupLocal(local)
        do {
            let r = try await command("garden_os/import", ["data": Self.sendable(local), "replace": replace])
            revision = r["revision"] as? Int ?? revision
            // Home Assistant now holds exactly what this Mac had, so nothing here counts as "not sent yet".
            lastFingerprint = HASyncCodec.fingerprint(local)
            saveFingerprint()
            state = .connected
            retryDelay = 5
            await pull()
        } catch {
            if socket != nil { state = .error("Upload failed: \(error.localizedDescription)") }
        }
    }

    /// Asks for a sync. If one is already running, this one runs right after it.
    private func requestSync(pull: Bool) {
        if pull { wantsPull = true } else { wantsPush = true }
        runQueuedSync()
    }

    private func runQueuedSync() {
        guard !syncing, wantsPull || wantsPush else { return }
        syncing = true
        Task {
            while (wantsPull || wantsPush) && state == .connected && socket != nil {
                if wantsPull {
                    wantsPull = false; wantsPush = false
                    await pull()
                } else {
                    wantsPush = false
                    await push()
                }
            }
            syncing = false
        }
    }

    private func hasUnsentChanges() -> Bool {
        guard let ctx = container?.mainContext else { return false }
        return HASyncCodec.fingerprint(HASyncCodec.export(ctx)) != lastFingerprint
    }

    /// Makes this Mac match Home Assistant. Changes made here that haven't been sent yet go up first,
    /// so fetching Home Assistant's copy never throws away something just entered on this Mac.
    private func pull() async {
        do {
            for _ in 0..<3 {
                guard await push() else { return }
                let snap = try await command("garden_os/export")
                let data = try Self.gardenData(in: snap)
                // Something was edited while waiting for the reply. Send it and ask again.
                if hasUnsentChanges() { continue }
                revision = snap["revision"] as? Int ?? revision
                applyRemote(data)
                return
            }
            wantsPull = true
        } catch {
            retryLater("Sync failed: \(error.localizedDescription)")
        }
    }

    private func applyRemote(_ data: [String: Any]) {
        guard let ctx = container?.mainContext else { return }
        let local = HASyncCodec.export(ctx)
        // An empty Home Assistant must never wipe a garden that exists here. Ask before uploading instead.
        if Self.hasGarden(local) && !Self.hasGarden(data) {
            state = .needsUpload
            return
        }
        // Keep a copy whenever applying would remove something from this Mac.
        let removes = HASyncCodec.collections.contains { c in
            let theirs = data[c] as? [String: Any] ?? [:]
            return (local[c] as? [String: Any] ?? [:]).keys.contains { theirs[$0] == nil }
        }
        if removes { backupLocal(local) }
        applyingRemote = true
        HASyncCodec.apply(data, to: ctx)
        lastFingerprint = HASyncCodec.fingerprint(HASyncCodec.export(ctx))
        saveFingerprint()
        applyingRemote = false
        lastSync = .now
    }

    private func localChanged() {
        guard state == .connected, !applyingRemote else { return }
        pushTask?.cancel()
        pushTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            requestSync(pull: false)
        }
    }

    /// Sends local changes to Home Assistant. Returns false if they could not be sent, in which case they are kept and retried.
    @discardableResult
    private func push() async -> Bool {
        guard let ctx = container?.mainContext, socket != nil else { return false }
        let local = HASyncCodec.export(ctx)
        let fp = HASyncCodec.fingerprint(local)
        var changes: [[String: Any]] = []
        for (key, value) in fp where !key.hasPrefix("section/") && lastFingerprint[key] != value {
            let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
            let rec = (local[parts[0]] as? [String: Any])?[parts[1]] ?? NSNull()
            changes.append(["collection": parts[0], "id": parts[1], "record": rec])
        }
        for key in lastFingerprint.keys where !key.hasPrefix("section/") && fp[key] == nil {
            let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2, HASyncCodec.collections.contains(parts[0]) else { continue }
            changes.append(["collection": parts[0], "id": parts[1], "record": NSNull()])
        }
        var sections: [String: Any] = [:]
        for k in ["profile", "settings", "completions"] where fp["section/\(k)"] != lastFingerprint["section/\(k)"] {
            sections[k] = local[k]
        }
        guard !changes.isEmpty || !sections.isEmpty else { return true }
        do {
            let r = try await command("garden_os/apply", ["changes": changes, "sections": sections])
            revision = r["revision"] as? Int ?? revision
            // Only what was sent is marked as sent. Edits made while waiting stay pending for the next round.
            for c in changes {
                guard let col = c["collection"] as? String, let id = c["id"] as? String else { continue }
                lastFingerprint["\(col)/\(id)"] = fp["\(col)/\(id)"]
            }
            for k in sections.keys { lastFingerprint["section/\(k)"] = fp["section/\(k)"] }
            saveFingerprint()
            pushedChanges += changes.count + sections.count
            lastSync = .now
            retryDelay = 5
            return true
        } catch {
            retryLater("Couldn't send changes: \(error.localizedDescription)")
            return false
        }
    }

    /// Shows the problem and tries the whole sync again after a pause. Local changes are kept in the meantime.
    private func retryLater(_ message: String) {
        // A dropped connection is handled by `fail`, which reconnects and then sends anything waiting.
        guard socket != nil else { return }
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, 300)
        state = .error("\(message) Trying again in \(Int(delay)) seconds. Your changes on this Mac are safe.")
        retryTask?.cancel()
        retryTask = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, socket != nil, case .error = state else { return }
            state = .connected
            requestSync(pull: true)
        }
    }

    /// Run any Garden OS command on Home Assistant (used by Settings → Test).
    func call(_ action: String, _ params: [String: Any] = [:]) async throws -> Any {
        let r = try await command("garden_os/call", ["action": action, "params": params])
        return r["result"] ?? NSNull()
    }

    private func backupLocal(_ data: [String: Any]) {
        let dir = Self.backupsFolder
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmmss"
        guard JSONSerialization.isValidJSONObject(data),
              let d = try? JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? d.write(to: dir.appendingPathComponent("garden-\(f.string(from: .now)).json"))
        // File names sort by date, so everything past the newest few can go.
        let old = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("garden-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .dropFirst(Self.backupsToKeep)
        old.forEach { try? fm.removeItem(at: $0) }
    }

    static var backupsFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Backups", isDirectory: true)
    }
}

struct SyncError: LocalizedError {
    let message: String
    var code: String?
    init(_ m: String, code: String? = nil) { message = m; self.code = code }
    var errorDescription: String? { message }
}
