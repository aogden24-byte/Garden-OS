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
            case .off: "Off (this Mac only)"
            case .connecting: "Connecting…"
            case .connected: "Connected to Home Assistant"
            case .needsUpload: "Connected. Home Assistant has no garden data yet"
            case .error(let e): "Error: \(e)"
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
    private var subscriptionID: Int?
    private var lastFingerprint: [String: String] = [:]
    private var applyingRemote = false
    private var pushTask: Task<Void, Never>?
    private var saveObserver: NSObjectProtocol?
    private var reconnectDelay: Double = 2

    static let defaultURL = ""

    init() {
        let d = UserDefaults.standard
        url = d.string(forKey: "haURL") ?? Self.defaultURL
        enabled = d.bool(forKey: "haSyncEnabled")
    }

    func attach(_ container: ModelContainer) {
        self.container = container
        saveObserver = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.localChanged() }
        }
        if enabled { connect() }
    }

    // MARK: Token (Keychain item created with: security add-generic-password -a garden-os -s home-assistant -w)

    static func token() -> String? {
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

    func connect() {
        guard socket == nil else { return }
        guard let token = Self.token() else { state = .error("No Home Assistant token in the Keychain. Paste it in Settings → Home Assistant."); return }
        guard var comps = URLComponents(string: url.trimmingCharacters(in: .whitespaces)) else { state = .error("Bad URL"); return }
        comps.scheme = comps.scheme == "http" ? "ws" : "wss"
        comps.path = "/api/websocket"
        guard let wsURL = comps.url else { state = .error("Bad URL"); return }
        state = .connecting
        let task = URLSession.shared.webSocketTask(with: wsURL)
        task.maximumMessageSize = 64 << 20
        socket = task
        task.resume()
        Task {
            do {
                try await authenticate(token)
                try await start()
                reconnectDelay = 2
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    func disconnect() {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        pending.values.forEach { $0.resume(throwing: URLError(.cancelled)) }
        pending = [:]
        subscriptionID = nil
        state = .off
    }

    private func fail(_ message: String) {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        pending.values.forEach { $0.resume(throwing: URLError(.networkConnectionLost)) }
        pending = [:]
        state = .error(message)
        guard enabled else { return }
        let delay = reconnectDelay
        reconnectDelay = min(reconnectDelay * 2, 300)
        Task { try? await Task.sleep(for: .seconds(delay)); if self.enabled && self.socket == nil { self.connect() } }
    }

    private func receiveRaw() async throws -> [String: Any] {
        guard let s = socket else { throw URLError(.notConnectedToInternet) }
        let msg = try await s.receive()
        let data: Data = switch msg { case .data(let d): d; case .string(let t): Data(t.utf8); @unknown default: Data() }
        return (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func sendRaw(_ obj: [String: Any]) async throws {
        let d = try JSONSerialization.data(withJSONObject: obj)
        try await socket?.send(.string(String(decoding: d, as: UTF8.self)))
    }

    private func authenticate(_ token: String) async throws {
        let hello = try await receiveRaw()
        guard hello["type"] as? String == "auth_required" else { throw SyncError("Unexpected greeting from Home Assistant") }
        try await sendRaw(["type": "auth", "access_token": token])
        let res = try await receiveRaw()
        guard res["type"] as? String == "auth_ok" else { throw SyncError("Home Assistant rejected the token (\(res["message"] as? String ?? "auth_invalid"))") }
        Task { await self.readLoop() }
    }

    private func readLoop() async {
        while socket != nil {
            do {
                let m = try await receiveRaw()
                handle(m)
            } catch {
                if socket != nil { fail("Connection lost: \(error.localizedDescription)") }
                return
            }
        }
    }

    private func handle(_ m: [String: Any]) {
        guard let id = m["id"] as? Int else { return }
        if m["type"] as? String == "event", id == subscriptionID {
            let rev = (m["event"] as? [String: Any])?["revision"] as? Int ?? 0
            if rev > revision { Task { await self.pull() } }
            return
        }
        guard let cont = pending.removeValue(forKey: id) else { return }
        if m["success"] as? Bool == true {
            cont.resume(returning: m["result"] as? [String: Any] ?? [:])
        } else {
            let e = m["error"] as? [String: Any]
            cont.resume(throwing: SyncError(e?["message"] as? String ?? "Request failed", code: e?["code"] as? String))
        }
    }

    @discardableResult
    func command(_ type: String, _ fields: [String: Any] = [:]) async throws -> [String: Any] {
        let id = nextID; nextID += 1
        var msg = fields; msg["id"] = id; msg["type"] = type
        return try await withCheckedThrowingContinuation { cont in
            pending[id] = cont
            Task {
                do { try await sendRaw(msg) } catch {
                    if let c = pending.removeValue(forKey: id) { c.resume(throwing: error) }
                }
            }
        }
    }

    // MARK: Sync

    private func start() async throws {
        guard let ctx = container?.mainContext else { return }
        let id = nextID
        subscriptionID = id
        let sub = try await command("garden_os/subscribe")
        _ = sub
        let snap = try await command("garden_os/export")
        let remote = snap["data"] as? [String: Any] ?? [:]
        revision = snap["revision"] as? Int ?? 0
        let remoteHasGarden = ["beds", "plantings", "seeds", "expenses", "harvests"].contains { !((remote[$0] as? [String: Any]) ?? [:]).isEmpty }
        let local = HASyncCodec.export(ctx)
        let localHasGarden = ["beds", "plantings", "seeds", "expenses", "harvests"].contains { !((local[$0] as? [String: Any]) ?? [:]).isEmpty }
        if !remoteHasGarden && localHasGarden {
            state = .needsUpload
            return
        }
        backupLocal(local)
        // Offline edits: anything that changed locally since the last successful sync goes up first.
        if let saved = Self.loadFingerprint(), !saved.isEmpty {
            lastFingerprint = saved
            state = .connected
            await push()
            await pull()
        } else {
            applyRemote(remote)
        }
        state = .connected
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
        guard let ctx = container?.mainContext else { return }
        let local = HASyncCodec.export(ctx)
        backupLocal(local)
        do {
            let r = try await command("garden_os/import", ["data": local, "replace": replace])
            revision = r["revision"] as? Int ?? revision
            await pull()
            state = .connected
        } catch {
            state = .error("Upload failed: \(error.localizedDescription)")
        }
    }

    private func pull() async {
        do {
            let snap = try await command("garden_os/export")
            revision = snap["revision"] as? Int ?? revision
            applyRemote(snap["data"] as? [String: Any] ?? [:])
        } catch {
            state = .error("Sync failed: \(error.localizedDescription)")
        }
    }

    private func applyRemote(_ data: [String: Any]) {
        guard let ctx = container?.mainContext else { return }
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
            await push()
        }
    }

    private func push() async {
        guard let ctx = container?.mainContext, state == .connected else { return }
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
            changes.append(["collection": parts[0], "id": parts[1], "record": NSNull()])
        }
        var sections: [String: Any] = [:]
        for k in ["profile", "settings", "completions"] where fp["section/\(k)"] != lastFingerprint["section/\(k)"] {
            sections[k] = local[k]
        }
        guard !changes.isEmpty || !sections.isEmpty else { return }
        do {
            let r = try await command("garden_os/apply", ["changes": changes, "sections": sections])
            revision = r["revision"] as? Int ?? revision
            lastFingerprint = fp
            saveFingerprint()
            pushedChanges += changes.count + sections.count
            lastSync = .now
        } catch {
            state = .error("Couldn't send changes: \(error.localizedDescription)")
        }
    }

    /// Run any Garden OS command on Home Assistant (used by Settings → Test).
    func call(_ action: String, _ params: [String: Any] = [:]) async throws -> Any {
        let r = try await command("garden_os/call", ["action": action, "params": params])
        return r["result"] ?? NSNull()
    }

    private func backupLocal(_ data: [String: Any]) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmmss"
        if let d = try? JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: dir.appendingPathComponent("garden-\(f.string(from: .now)).json"))
        }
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
