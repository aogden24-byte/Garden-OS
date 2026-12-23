import Foundation
import Network
import Observation
import SwiftData

/// Local-only HTTP endpoint that lets Claude Code (through the bundled MCP server) read and write Garden OS.
/// Listens on 127.0.0.1, requires a per-install token, and rejects browser-originated requests.
@Observable
@MainActor
final class ClaudeBridge {
    static let defaultPort: UInt16 = 48_721

    private(set) var isRunning = false
    private(set) var lastError: String?
    private(set) var requestCount = 0
    private(set) var lastRequest: String?
    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "claudeBridgeEnabled"); enabled ? start() : stop() }
    }

    let port: UInt16
    private(set) var token: String
    private var listener: NWListener?
    private var api: GardenAPI?

    /// Read by the MCP server (which runs outside the sandbox) to find the port and token.
    static var configURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("claude-bridge.json")
    }

    init() {
        let d = UserDefaults.standard
        port = Self.defaultPort
        let saved = d.string(forKey: "claudeBridgeToken")
        let t = (saved?.count ?? 0) >= 32 ? saved! : Self.newToken()
        d.set(t, forKey: "claudeBridgeToken")
        token = t
        enabled = d.object(forKey: "claudeBridgeEnabled") as? Bool ?? true
    }

    func attach(container: ModelContainer, weather: WeatherService) {
        api = GardenAPI(container: container, weather: weather)
        if enabled { start() }
    }

    private static func newToken() -> String {
        (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }

    func regenerateToken() {
        token = Self.newToken()
        UserDefaults.standard.set(token, forKey: "claudeBridgeToken")
        writeConfig()
    }

    private func writeConfig() {
        let cfg: [String: Any] = ["port": Int(port), "token": token, "app": "Garden OS", "pid": ProcessInfo.processInfo.processIdentifier]
        try? FileManager.default.createDirectory(at: Self.configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: cfg, options: .prettyPrinted) {
            try? d.write(to: Self.configURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.configURL.path)
        }
    }

    func start() {
        guard listener == nil, api != nil else { return }
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] conn in
                Task { @MainActor in self?.serve(conn) }
            }
            l.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    switch state {
                    case .ready: self?.isRunning = true; self?.lastError = nil
                    case .failed(let e): self?.isRunning = false; self?.lastError = e.localizedDescription; self?.listener = nil
                    case .cancelled: self?.isRunning = false
                    default: break
                    }
                }
            }
            l.start(queue: .main)
            listener = l
            writeConfig()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
    }

    // MARK: HTTP

    private func serve(_ conn: NWConnection) {
        conn.start(queue: .main)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, error in
            Task { @MainActor in
                guard let self else { return }
                var buf = buffer
                if let data { buf.append(data) }
                if let req = HTTPRequest(buf) {
                    self.respond(conn, to: req)
                } else if done || error != nil || buf.count > 4 << 20 {
                    conn.cancel()
                } else {
                    self.receive(conn, buffer: buf)
                }
            }
        }
    }

    private func respond(_ conn: NWConnection, to req: HTTPRequest) {
        var status = 200
        var body: Any
        if req.headers["origin"] != nil || req.headers["sec-fetch-mode"] != nil {
            status = 403; body = ["ok": false, "error": "Browser requests are not allowed"]
        } else if req.headers["x-gardenos-token"] != token {
            status = 401; body = ["ok": false, "error": "Missing or wrong X-GardenOS-Token"]
        } else if req.path == "/health" {
            body = ["ok": true, "app": "Garden OS", "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"]
        } else if req.path == "/catalog" {
            body = ["ok": true, "tools": GardenAPI.catalog.map { t in
                ["name": t.name, "description": t.description, "required": t.required,
                 "params": t.params] as [String: Any]
            }]
        } else if req.method == "POST", req.path.hasPrefix("/api/") {
            let action = String(req.path.dropFirst(5))
            let params = (try? JSONSerialization.jsonObject(with: req.body)) as? JSON ?? [:]
            requestCount += 1
            lastRequest = "\(Date.now.formatted(date: .omitted, time: .shortened)) · \(action)"
            do {
                guard let api else { throw APIError(message: "Garden OS is still starting. Try again in a moment.") }
                body = ["ok": true, "result": try api.handle(action, params)]
            } catch let e as APIError {
                status = 400; body = ["ok": false, "error": e.message]
            } catch {
                status = 500; body = ["ok": false, "error": error.localizedDescription]
            }
        } else {
            status = 404; body = ["ok": false, "error": "Use POST /api/<action>, GET /catalog, GET /health"]
        }
        let data = (try? JSONSerialization.data(withJSONObject: Self.sanitize(body), options: [.sortedKeys])) ?? Data("{}".utf8)
        let head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\nContent-Type: application/json\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + data, completion: .contentProcessed { _ in conn.cancel() })
    }

    /// JSONSerialization rejects Optional-wrapped values and NaN; normalize everything to JSON-safe types.
    static func sanitize(_ v: Any) -> Any {
        let m = Mirror(reflecting: v)
        if m.displayStyle == .optional {
            guard let inner = m.children.first?.value else { return NSNull() }
            return sanitize(inner)
        }
        switch v {
        case let d as [String: Any]: return d.mapValues(sanitize)
        case let a as [Any]: return a.map(sanitize)
        case let x as Double: return x.isFinite ? x : NSNull()
        case is String, is Int, is Bool, is NSNull, is NSNumber: return v
        default: return String(describing: v)
        }
    }
}

struct HTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data

    /// Returns nil until the full request (headers + Content-Length body) has arrived.
    init?(_ data: Data) {
        guard let sep = data.range(of: Data("\r\n\r\n".utf8)),
              let head = String(data: data[..<sep.lowerBound], encoding: .utf8) else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ") ?? []
        guard parts.count >= 2 else { return nil }
        var h: [String: String] = [:]
        for line in lines.dropFirst() {
            if let i = line.firstIndex(of: ":") {
                h[line[..<i].lowercased().trimmingCharacters(in: .whitespaces)] = line[line.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        // A negative or absurd length would otherwise crash the slice below, before the token is even checked.
        let len = min(max(Int(h["content-length"] ?? "0") ?? 0, 0), 4 << 20)
        let bodyStart = sep.upperBound
        guard data.count - bodyStart >= len else { return nil }
        method = String(parts[0])
        path = String(parts[1]).components(separatedBy: "?")[0]
        headers = h
        body = data[bodyStart..<(bodyStart + len)]
    }
}
