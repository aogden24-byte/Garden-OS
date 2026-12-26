#if DEBUG
import SwiftUI
import SwiftData

/// Developer aid, Debug builds only. Running `Garden OS -uiSnapshots` (add `-uiDark` or `-uiLight` to force an appearance) opens a
/// throwaway copy of the saved garden, walks every screen, saves a picture of each and quits. Claude and
/// Home Assistant stay switched off and the real garden is never written to.
enum UISnapshots {
    static let requested = CommandLine.arguments.contains("-uiSnapshots")
    static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("ui-snapshots", isDirectory: true) }

    /// A container on a copy of the saved garden, or an empty in-memory one if there's nothing saved yet.
    static func container(_ schema: Schema) throws -> ModelContainer {
        let fm = FileManager.default
        let support = URL.applicationSupportDirectory
        let copyDir = fm.temporaryDirectory.appendingPathComponent("ui-snapshots-store", isDirectory: true)
        try? fm.removeItem(at: copyDir)
        try fm.createDirectory(at: copyDir, withIntermediateDirectories: true)
        guard fm.fileExists(atPath: support.appendingPathComponent("default.store").path) else {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        for name in ["default.store", "default.store-wal", "default.store-shm"] {
            try? fm.copyItem(at: support.appendingPathComponent(name), to: copyDir.appendingPathComponent(name))
        }
        return try ModelContainer(for: schema, configurations: ModelConfiguration(url: copyDir.appendingPathComponent("default.store")))
    }

    /// `-uiTransplantCheck YES`: on the throwaway copy, moves a sample crop between beds and into a tower and reports what happened.
    @MainActor static func transplantCheck(_ ctx: ModelContext) {
        guard requested, UserDefaults.standard.bool(forKey: "uiTransplantCheck") else { return }
        let beds = ((try? ctx.fetch(FetchDescriptor<GardenBed>())) ?? []).filter { !$0.isTower }.sorted { $0.name < $1.name }
        var lines: [String] = []
        defer { FileHandle.standardError.write(Data(lines.map { "TRANSPLANTCHECK \($0)\n" }.joined().utf8)) }
        guard beds.count >= 2 else { lines.append("needs two beds"); return }
        let a = beds[0], b = beds[1]
        let p = Planting(cropID: "lettuce", variety: "Check", datePlanted: .now.addingTimeInterval(-10 * 86400), quantity: 4, bed: a)
        ctx.insert(p)
        let part = Transplanter.move(p, to: b, count: 3, context: ctx)
        lines.append("part: stayed \(p.quantity) in \(p.bed?.name ?? "nil"); moved \(part.map { "\($0.quantity) in \($0.bed?.name ?? "nil"), day \($0.daysSincePlanting), note: \($0.notes)" })")
        let whole = Transplanter.move(p, to: b, count: 9, context: ctx)
        lines.append("whole: same entry \(whole.first === p), now \(p.quantity) in \(p.bed?.name ?? "nil"); left in \(a.name): \(a.activePlantings.filter { $0.variety == "Check" }.count)")
        let tower = GardenBed.sampleTower(in: ctx, at: (Home.latitude, Home.longitude))
        let free = tower.freeSlots.count
        guard let three = part.first else { return }
        let pockets = Transplanter.move(three, to: tower, count: 2, context: ctx)
        lines.append("tower: free before \(free), after \(tower.freeSlots.count); moved \(pockets.map { "\($0.quantity) in pocket \($0.slot.map(String.init) ?? "nil")" }); left behind \(three.quantity) in \(three.bed?.name ?? "nil") slot \(three.slot.map(String.init) ?? "nil")")
        let last = Transplanter.move(three, to: tower, count: 1, context: ctx)
        lines.append("tower last: same entry \(last.first === three), pocket \(three.slot.map(String.init) ?? "nil"), bed \(three.bed?.name ?? "nil")")
        let back = Transplanter.move(three, to: a, count: 1, context: ctx)
        lines.append("out of tower: \(back.first?.bed?.name ?? "nil"), pocket \(back.first?.slot.map(String.init) ?? "nil"), care notes \(three.careEvents.count)")
    }

    /// `-uiSyncCheck YES`: on the throwaway copy, adds a sample tree, care entries and a water line, then checks that
    /// sending the garden to Home Assistant and taking it straight back changes nothing. The answer goes to the log.
    @MainActor static func syncCheck(_ ctx: ModelContext) {
        guard requested, UserDefaults.standard.bool(forKey: "uiSyncCheck") else { return }
        let bed = try? ctx.fetch(FetchDescriptor<GardenBed>()).first
        let tree = YardPlant(name: "Check tree", catalogID: "tangelo", kind: .tree, latitude: Home.latitude, longitude: Home.longitude,
                             heightFt: 12, spreadFt: 10, plantedAt: .now, variety: "Minneola")
        ctx.insert(tree)
        ctx.insert(CareEvent(kind: .growth, note: "check", heightFt: 12.5, plant: tree))
        ctx.insert(CareEvent(kind: .pest, note: "check", pestID: "aphid", bed: bed, planting: bed?.plantings.first))
        ctx.insert(WaterLine(name: "Check line", kind: .mister, valveEntity: "switch.mist_control",
                             points: [.init(latitude: 28.5115123456789, longitude: -81.3314987654321), .init(latitude: 28.51161, longitude: -81.33152)], ratePerHour: 0.3))
        try? ctx.save()
        HASyncCodec.remoteCollections = Set(HASyncCodec.core + HASyncCodec.extra)
        var lines: [String] = []
        func counts() -> String {
            let n = [(try? ctx.fetchCount(FetchDescriptor<YardPlant>())) ?? -1, (try? ctx.fetchCount(FetchDescriptor<CareEvent>())) ?? -1,
                     (try? ctx.fetchCount(FetchDescriptor<WaterLine>())) ?? -1, (try? ctx.fetchCount(FetchDescriptor<GardenBed>())) ?? -1]
            return "plants \(n[0]) care \(n[1]) lines \(n[2]) beds \(n[3])"
        }
        lines.append("before: " + counts())
        // Round 1 settles times to whole seconds, the way a first sync does. Round 2 must then change nothing.
        var sent = HASyncCodec.export(ctx)
        for round in 1...2 {
            // Through JSON text and back, as it would travel.
            let wire = (try? JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: sent))) as? [String: Any] ?? [:]
            HASyncCodec.apply(wire, to: ctx)
            let back = HASyncCodec.export(ctx)
            let a = HASyncCodec.fingerprint(sent), b = HASyncCodec.fingerprint(back)
            let diff = Set(a.keys).union(b.keys).filter { a[$0] != b[$0] }.sorted()
            lines.append("round \(round): \(a.count) records, \(diff.count) differ \(diff.prefix(6).map { "\($0): \(a[$0] ?? "-") => \(b[$0] ?? "-")" })")
            sent = back
        }
        // An older Home Assistant that doesn't keep the new kinds must leave them alone on this Mac.
        HASyncCodec.remoteCollections = Set(HASyncCodec.core)
        var old = sent
        for c in HASyncCodec.extra { old[c] = nil }
        HASyncCodec.apply(old, to: ctx)
        lines.append("after an older Home Assistant: " + counts())
        // A newer one that has none of them removes them, like any other record.
        HASyncCodec.remoteCollections = Set(HASyncCodec.core + HASyncCodec.extra)
        for c in HASyncCodec.extra { old[c] = [String: Any]() }
        HASyncCodec.apply(old, to: ctx)
        lines.append("after a newer, empty one: " + counts())
        HASyncCodec.remoteCollections = Set(HASyncCodec.core)
        FileHandle.standardError.write(Data(lines.map { "SYNCCHECK \($0)\n" }.joined().utf8))
    }

    @MainActor static func run(_ app: AppState) async {
        let fm = FileManager.default
        try? fm.removeItem(at: folder)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let remembered = UserDefaults.standard.string(forKey: "lastSection")
        if CommandLine.arguments.contains("-uiDark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if CommandLine.arguments.contains("-uiLight") { NSApp.appearance = NSAppearance(named: .aqua) }
        NSApp.activate(ignoringOtherApps: true)
        try? await Task.sleep(for: .seconds(4))   // let the window open and the weather load

        if app.showOnboarding {
            try? await Task.sleep(for: .seconds(1))
            capture(mainWindow?.attachedSheet, "00 Guided Setup")
            app.showOnboarding = false
            try? await Task.sleep(for: .seconds(1))
        }
        // `-uiTransplant YES` opens the Transplant window on the first planting.
        if UserDefaults.standard.bool(forKey: "uiTransplant") {
            app.startTransplant()
            try? await Task.sleep(for: .seconds(4))
            capture(mainWindow?.attachedSheet, "00 Transplant")
            app.finishTransplant()
            try? await Task.sleep(for: .seconds(1))
        }
        // `-uiPlant advice -uiPlantCrop kale` opens the planting window at a step (place, crop, advice, record) for the first bed.
        if let step = UserDefaults.standard.string(forKey: "uiPlant") {
            app.startPlanting()
            app.planting?.debugStep = step
            try? await Task.sleep(for: .seconds(step == "place" || step == "crop" ? 2 : 5))
            capture(mainWindow?.attachedSheet, "00 Plant - \(step)")
            app.finishPlanting()
            try? await Task.sleep(for: .seconds(1))
        }
        mainWindow?.setContentSize(NSSize(width: 1320, height: 860))
        var n = 1
        // `-uiOnly "3D Yard"` captures a single screen.
        let only = UserDefaults.standard.string(forKey: "uiOnly")
        for tab in AppTab.allCases {
            for section in tab.sections where only == nil || only == section.rawValue {
                app.section = section
                try? await Task.sleep(for: .milliseconds(section == .yard3D ? 14000 : section == .map ? 3500 : 1200))
                if await search(app) {
                    // The search led somewhere else: picture that too.
                    capture(mainWindow, String(format: "%02d search results", n))
                    try? await Task.sleep(for: .milliseconds(app.section == .yard3D ? 14000 : 3500))
                    capture(mainWindow, String(format: "%02d search opened - %@", n, app.section.tabTitle))
                } else {
                    capture(mainWindow, String(format: "%02d %@ - %@", n, tab.rawValue, section.tabTitle))
                    // A window that opened on top (a sheet) gets its own picture.
                    if let sheet = mainWindow?.attachedSheet { capture(sheet, String(format: "%02d sheet", n)) }
                }
                n += 1
            }
        }
        UserDefaults.standard.set(remembered, forKey: "lastSection")
        NSApp.terminate(nil)
    }

    /// `-uiSearch "aphid"` puts words in the search box. `-uiSearchType "aphid"` instead presses ⌘F's command and types
    /// them as key presses, and `-uiSearchKeys "down,return"` presses keys afterwards. `-uiSearchPick 0` opens a result
    /// (handled by the results list). Returns true when a result is going to be opened.
    @MainActor private static func search(_ app: AppState) async -> Bool {
        let d = UserDefaults.standard
        if let typed = d.string(forKey: "uiSearchType") {
            app.searchFocusRequests += 1
            try? await Task.sleep(for: .milliseconds(900))
            for ch in typed {
                press(String(ch), keyCode: 0)
                try? await Task.sleep(for: .milliseconds(70))
            }
            try? await Task.sleep(for: .milliseconds(900))
            let keys = (d.string(forKey: "uiSearchKeys") ?? "").split(separator: ",").map(String.init)
            guard !keys.isEmpty else { return false }
            capture(mainWindow, "00 search typed")
            for key in keys {
                switch key {
                case "down": press(String(UnicodeScalar(0xF701)!), keyCode: 125)
                case "up": press(String(UnicodeScalar(0xF700)!), keyCode: 126)
                case "return": press("\r", keyCode: 36)
                case "esc": press("\u{1b}", keyCode: 53)
                default: break
                }
                try? await Task.sleep(for: .milliseconds(350))
            }
            return true
        }
        guard let words = d.string(forKey: "uiSearch") else { return false }
        app.searchText = words
        try? await Task.sleep(for: .milliseconds(1000))
        return d.object(forKey: "uiSearchPick") != nil
    }

    /// A key press delivered the way a real one is, through the app's event queue.
    @MainActor private static func press(_ characters: String, keyCode: UInt16) {
        guard let window = mainWindow else { return }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: window.windowNumber, context: nil, characters: characters,
                                        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode) {
                NSApp.postEvent(e, atStart: false)
            }
        }
    }

    @MainActor private static var mainWindow: NSWindow? {
        NSApp.windows.first { $0.isVisible && $0.sheetParent == nil && $0.contentView != nil && $0.styleMask.contains(.titled) }
    }

    /// Saves a picture of the whole window, title bar included, as a PNG. Asks the system for the window exactly
    /// as it appears on screen; if that isn't available, falls back to redrawing the views (which loses
    /// translucent materials and satellite imagery).
    @MainActor private static func capture(_ window: NSWindow?, _ name: String) {
        guard let window else { return }
        var png: Data?
        if let image = onScreenImage(of: window) {
            png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        } else if let view = window.contentView?.superview ?? window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            png = rep.representation(using: .png, properties: [:])
        }
        guard let png else { return }
        try? png.write(to: folder.appendingPathComponent(name + ".png"))
        // `-uiSnapshotsToStderr YES`: also hand the picture out through the app's error output, for when the app's
        // private folder can't be read from outside (macOS protects it once the app has had a real signature).
        if UserDefaults.standard.bool(forKey: "uiSnapshotsToStderr") {
            FileHandle.standardError.write(Data("SNAPSHOT-BEGIN \(name)\n\(png.base64EncodedString())\nSNAPSHOT-END\n".utf8))
        }
    }

    /// The system call for "a picture of this one window" is hidden from Swift in current SDKs, so look it up by name.
    @MainActor private static func onScreenImage(of window: NSWindow) -> CGImage? {
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard window.windowNumber > 0, let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let fn = unsafeBitCast(sym, to: Fn.self)
        // 8 = just this window; 1 | 8 = no drop shadow, full resolution.
        guard let image = fn(.null, 8, UInt32(window.windowNumber), 1 | 8)?.takeRetainedValue(), image.width > 16 else { return nil }
        return image
    }
}
#endif
