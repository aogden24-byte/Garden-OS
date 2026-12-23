import Foundation
import Observation

/// One 3D scan of the yard on disk.
struct ScanFile: Identifiable, Hashable, Sendable {
    let url: URL
    /// Scans that ship inside the app can't be removed; ones you add can.
    let builtIn: Bool
    let date: Date

    var id: String { url.lastPathComponent }
    var title: String { "Scanned \(date.formatted(date: .abbreviated, time: .omitted))" }

    /// The day a scan was taken, from a date in its file name ("2026-12-22" or "12_22_2026"), else the file's own date.
    static func date(for url: URL) -> Date {
        let name = url.deletingPathExtension().lastPathComponent
        let patterns: [(String, String)] = [(#"\d{4}-\d{2}-\d{2}"#, "yyyy-MM-dd"), (#"\d{1,2}_\d{1,2}_\d{4}"#, "M_d_yyyy"), (#"\d{4}_\d{2}_\d{2}"#, "yyyy_MM_dd")]
        for (pattern, format) in patterns {
            guard let r = name.range(of: pattern, options: .regularExpression) else { continue }
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = format
            if let d = f.date(from: String(name[r])) { return d }
        }
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return values?.creationDate ?? values?.contentModificationDate ?? .now
    }
}

/// A scan read into memory: its surfaces for the 3D view and its blocks for working out shade.
final class LoadedScan: @unchecked Sendable {
    let file: ScanFile
    let mesh: ScanMesh
    let grid: ScanShadeGrid

    init(file: ScanFile, mesh: ScanMesh) {
        self.file = file
        self.mesh = mesh
        grid = ScanShadeGrid(mesh: mesh)
    }
}

/// The yard scans Garden OS knows about, which one is in use, and where it sits on the map.
@Observable @MainActor
final class ScanStore {
    enum Status: Equatable { case empty, loading, ready, failed(String) }

    private(set) var scans: [ScanFile] = []
    private(set) var status: Status = .empty
    private(set) var loaded: LoadedScan?
    /// Where the scan in use sits on the map.
    private(set) var alignment = ScanAlignment()
    /// Changes when shade from the scan changes; screens showing sun hours rebuild themselves when it does.
    private(set) var shadeVersion = 0
    var selectedID: String? {
        didSet {
            guard selectedID != oldValue else { return }
            UserDefaults.standard.set(selectedID, forKey: "scan.selected")
            load()
        }
    }
    /// Whether sun hours take the scan into account.
    var useForShade: Bool = UserDefaults.standard.object(forKey: "scan.useForShade") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(useForShade, forKey: "scan.useForShade")
            publishShade()
        }
    }

    var selected: ScanFile? { scans.first { $0.id == selectedID } }

    private var loading: Task<Void, Never>?

    init() {
        refresh()
        let saved = UserDefaults.standard.string(forKey: "scan.selected")
        // A scan that arrives with an app update opens on its own the first time, as scans/README.md promises.
        // After that the choice sticks, so switching back to an older scan is remembered.
        let newestShipped = scans.first { $0.builtIn }?.id
        if let newestShipped, newestShipped != UserDefaults.standard.string(forKey: "scan.newestShipped") {
            UserDefaults.standard.set(newestShipped, forKey: "scan.newestShipped")
            UserDefaults.standard.set(newestShipped, forKey: "scan.selected")
            selectedID = newestShipped
        } else {
            selectedID = scans.contains { $0.id == saved } ? saved : scans.first?.id
        }
        // `didSet` doesn't run from an initializer.
        load()
    }

    // MARK: Library

    private static var userFolder: URL { URL.applicationSupportDirectory.appendingPathComponent("Scans", isDirectory: true) }
    private static var builtInFolder: URL? { Bundle.main.resourceURL?.appendingPathComponent("scans", isDirectory: true) }

    /// Newest first.
    private func refresh() {
        func files(in folder: URL?, builtIn: Bool) -> [ScanFile] {
            guard let folder, let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
            return urls.filter { $0.pathExtension.lowercased() == "glb" }.map { ScanFile(url: $0, builtIn: builtIn, date: ScanFile.date(for: $0)) }
        }
        let mine = files(in: Self.userFolder, builtIn: false)
        let shipped = files(in: Self.builtInFolder, builtIn: true).filter { s in !mine.contains { $0.id == s.id } }
        scans = (mine + shipped).sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }

    /// Copies a scan file into Garden OS and switches to it.
    func add(from source: URL) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        // Read it first, so a file Garden OS can't use is never kept.
        _ = try GLBReader.read(source)
        let fm = FileManager.default
        try fm.createDirectory(at: Self.userFolder, withIntermediateDirectories: true)
        var name = source.deletingPathExtension().lastPathComponent
        // A file name with no date in it gets today's, so the newest scan can be told apart.
        if name.range(of: #"\d{4}[-_]\d{2}[-_]\d{2}|\d{1,2}_\d{1,2}_\d{4}"#, options: .regularExpression) == nil {
            name += "-" + Date.now.formatted(.iso8601.year().month().day())
        }
        var target = Self.userFolder.appendingPathComponent(name + ".glb")
        var n = 2
        while fm.fileExists(atPath: target.path) || scans.contains(where: { $0.id == target.lastPathComponent }) {
            target = Self.userFolder.appendingPathComponent("\(name) (\(n)).glb"); n += 1
        }
        try fm.copyItem(at: source, to: target)
        refresh()
        selectedID = target.lastPathComponent
    }

    /// Removes a scan you added. Built-in scans stay.
    func remove(_ scan: ScanFile) {
        guard !scan.builtIn else { return }
        try? FileManager.default.removeItem(at: scan.url)
        UserDefaults.standard.removeObject(forKey: Self.alignmentKey(scan.id))
        refresh()
        if selectedID == scan.id { selectedID = scans.first?.id }
    }

    // MARK: Loading

    private func load() {
        loading?.cancel()
        loaded = nil
        guard let scan = selected else {
            status = .empty
            publishShade()
            return
        }
        status = .loading
        alignment = Self.savedAlignment(for: scan)
        loading = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<LoadedScan, Error> in
                Result { LoadedScan(file: scan, mesh: try GLBReader.read(scan.url)) }
            }.value
            guard let self, !Task.isCancelled, self.selectedID == scan.id else { return }
            switch result {
            case .success(let l):
                self.loaded = l
                self.status = .ready
            case .failure(let e):
                self.status = .failed(e.localizedDescription)
            }
            self.publishShade()
        }
    }

    // MARK: Position on the map

    private static func alignmentKey(_ id: String) -> String { "scan.alignment." + id }

    /// What you set, else what shipped beside a built-in scan, else not lined up.
    private static func savedAlignment(for scan: ScanFile) -> ScanAlignment {
        let decoder = JSONDecoder()
        if let d = UserDefaults.standard.data(forKey: alignmentKey(scan.id)), let a = try? decoder.decode(ScanAlignment.self, from: d) { return a }
        return shippedAlignment(for: scan) ?? ScanAlignment()
    }

    private static func shippedAlignment(for scan: ScanFile) -> ScanAlignment? {
        let side = scan.url.deletingPathExtension().appendingPathExtension("json")
        return (try? Data(contentsOf: side)).flatMap { try? JSONDecoder().decode(ScanAlignment.self, from: $0) }
    }

    /// Moves the scan while lining it up. Shade isn't recalculated until `commitAlignment`.
    func nudge(_ change: (inout ScanAlignment) -> Void) { change(&alignment) }

    func commitAlignment() {
        guard let scan = selected else { return }
        alignment.linedUp = true
        if let d = try? JSONEncoder().encode(alignment) { UserDefaults.standard.set(d, forKey: Self.alignmentKey(scan.id)) }
        publishShade()
    }

    func cancelAlignment() {
        if let scan = selected { alignment = Self.savedAlignment(for: scan) }
    }

    /// Back to the position the scan shipped with, or to nothing for one you added.
    func resetAlignment() {
        guard let scan = selected else { return }
        alignment = Self.shippedAlignment(for: scan) ?? ScanAlignment()
    }

    /// Hands the scan to the sun-hours math, or takes it away.
    private func publishShade() {
        let next: ScanShade? = if let l = loaded, useForShade, alignment.linedUp {
            ScanShade(grid: l.grid, alignment: alignment, id: "|scan:\(l.file.id):\(alignment.turnDeg):\(alignment.eastM):\(alignment.northM)")
        } else { nil }
        guard next?.id != ScanShade.current?.id else { return }
        ScanShade.current = next
        shadeVersion += 1
    }
}
