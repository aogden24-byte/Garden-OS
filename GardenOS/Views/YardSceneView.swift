import SwiftUI
import SceneKit
import MapKit

enum YardLook: String, CaseIterable, Identifiable {
    case photo = "Photo"
    case shape = "Shape"
    var id: String { rawValue }
}

enum YardCamera: Equatable {
    case wholeYard, straightDown
    /// Fly in close to one thing: its spot (meters east, north) and roughly how big it is (meters).
    case focus(SIMD2<Double>, Double)
}

/// What a click in the 3D yard landed on. A zone also says where on the ground the click was.
/// A traced shape (a tree, building, fence or panel array) also says where on the ground behind it the click was.
enum YardHit { case bed(Int), plant(Int), water(Int), zone(Int, SIMD2<Double>), obstacle(Int, SIMD2<Double>), ground(SIMD2<Double>), nothing }

/// Something in the 3D yard that can be dragged to a new spot: a bed, a zone patch, a plant, or one point of a water line.
enum YardItem: Equatable { case bed(Int), zone(Int), plant(Int), waterPoint(Int, Int), obstacle(Int) }

/// Where something is while it's being dragged, or where it was dropped. Sizes travel along for corner drags.
struct YardMove: Equatable {
    var item: YardItem
    var position: SIMD2<Double>
    var rotationDeg: Double
    /// True when it's being turned by its handle, not slid.
    var turning = false
    /// Across and along, in meters. Zero for things without a size (a point on a line).
    var widthM = 0.0
    var lengthM = 0.0
    /// Which corner handle is being dragged to resize it, if any: 0 front-right, then counter-clockwise seen from above.
    var corner: Int? = nil
}

/// A bed as the 3D view draws it. Positions are meters east and north of the home point.
struct YardBedShape: Equatable {
    var name: String
    var position: SIMD2<Double>
    var widthM: Double, lengthM: Double
    var rotationDeg: Double
    var selected: Bool
    /// A planter tower stands this many tiers tall; 0 for an ordinary bed.
    var tiers: Int = 0

    var rect: YardRect { YardRect(center: position, widthM: widthM, lengthM: lengthM, rotationDeg: rotationDeg) }
}

/// A measured sun zone as the 3D view draws it: a tinted patch on the ground.
struct YardZoneShape: Equatable {
    var name: String
    var position: SIMD2<Double>
    var widthM: Double, lengthM: Double
    var rotationDeg: Double
    var selected: Bool

    var rect: YardRect { YardRect(center: position, widthM: widthM, lengthM: lengthM, rotationDeg: rotationDeg) }
}

/// A traced tree, building or fence as the 3D view draws it.
struct YardObstacleShape: Equatable {
    var name = ""
    var selected = false
    /// A property line: drawn as an outline on the ground, not as a block.
    var outline = false
    /// A seedling habitat: a small glowing shelf, bright enough to find inside a building's block.
    var glow = false
    /// A fence: pulling a corner changes how long it is and leaves its thickness alone.
    var fixedWidth = false
    var position: SIMD2<Double>
    var heightM: Double
    var isTree: Bool
    var radiusM: Double
    var widthM: Double, lengthM: Double
    var rotationDeg: Double
}

/// A tree, shrub or hedge on record, as the 3D view draws it.
struct YardPlantShape: Equatable {
    var name: String
    var position: SIMD2<Double>
    var heightM: Double
    var spreadM: Double, lengthM: Double
    var rotationDeg: Double
    var kind: PlantKind
    var isRun: Bool
    var selected: Bool
}

/// A water line as the 3D view draws it: a run of tube along the ground.
struct YardWaterLineShape: Equatable {
    var name: String
    var points: [SIMD2<Double>]
    var kind: WaterKind
    var selected: Bool
    var running: Bool
}

/// Everything the 3D view shows. SwiftUI hands over a new one whenever something changes.
struct YardSceneConfig: Equatable {
    var scanID: String?
    var alignment = ScanAlignment()
    var look = YardLook.photo
    var sunDate = Date.now
    var showSun = true
    var showSunPath = true
    var aligning = false
    var beds: [YardBedShape] = []
    var zones: [YardZoneShape] = []
    var obstacles: [YardObstacleShape] = []
    var plants: [YardPlantShape] = []
    var waterLines: [YardWaterLineShape] = []
    /// The water line being drawn, point by point, before it is saved.
    var draftLine: [SIMD2<Double>] = []
    /// True while a loop is being drawn around a plant that is already in the yard.
    var marking = false
    /// Whether beds and zones can be dragged right now (not while a new bed is being placed).
    var arranging = true
    /// The direction the house's walls run, in degrees clockwise from north. Beds being turned click into line with it.
    var houseDeg: Double?
    /// Goes up by one each time a camera button is pressed.
    var cameraMoves = 0
    var camera = YardCamera.wholeYard
}

struct YardSceneView: NSViewRepresentable {
    let config: YardSceneConfig
    let scan: LoadedScan?
    var onHit: (YardHit) -> Void
    /// Called as a bed or zone is dragged, and with nil when the drag ends.
    var onDrag: (YardMove?) -> Void
    /// Called when a bed or zone has been dropped somewhere new.
    var onMoved: (YardMove) -> Void
    var onHeading: (Double) -> Void
    var onPreparing: (Bool) -> Void
    /// Called with the loop drawn around something in the yard while marking, as points on the ground.
    var onMarked: ([SIMD2<Double>]) -> Void = { _ in }
    /// Called when something from the palette is dropped on the ground: what it was, and where.
    var onDrop: (String, SIMD2<Double>) -> Void = { _, _ in }

    func makeCoordinator() -> YardSceneController { YardSceneController() }
    func makeNSView(context: Context) -> SCNView { context.coordinator.view }

    func updateNSView(_ view: SCNView, context: Context) {
        let c = context.coordinator
        c.onHit = onHit
        c.onDrag = onDrag
        c.onMoved = onMoved
        c.onHeading = onHeading
        c.onPreparing = onPreparing
        c.onMarked = onMarked
        c.onDrop = onDrop
        c.apply(config, scan: scan)
    }
}

/// The 3D view itself. Presses that land on a bed or zone drag it; everything else turns the camera as usual.
final class YardSCNView: SCNView {
    weak var yard: YardSceneController?
    private var tracking: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if yard?.beginMark(at: p) == true || yard?.press(at: p) == true {
            window?.makeFirstResponder(self)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if yard?.isMarking == true { yard?.extendMark(to: p) }
        else if yard?.isDragging == true { yard?.drag(to: p) }
        else { super.mouseDragged(with: event) }
    }

    override func mouseUp(with event: NSEvent) {
        if yard?.isMarking == true { yard?.endMark() }
        else if yard?.isDragging == true { yard?.release() }
        else { super.mouseUp(with: event) }
    }

    // MARK: Drops from the palette

    static let palettePrefix = "gardenos-palette:"

    private static func paletteItem(_ sender: NSDraggingInfo) -> String? {
        guard let s = sender.draggingPasteboard.string(forType: .string), s.hasPrefix(palettePrefix) else { return nil }
        return String(s.dropFirst(palettePrefix.count))
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { Self.paletteItem(sender) == nil ? [] : .copy }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { Self.paletteItem(sender) == nil ? [] : .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let item = Self.paletteItem(sender) else { return false }
        return yard?.drop(item, at: convert(sender.draggingLocation, from: nil)) == true
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        yard?.hover(at: convert(event.locationInWindow, from: nil))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func keyDown(with event: NSEvent) {
        // Arrow keys: left, right, down, up.
        let arrows: [UInt16: (Double, Double)] = [123: (-1, 0), 124: (1, 0), 125: (0, -1), 126: (0, 1)]
        if let (right, up) = arrows[event.keyCode], yard?.nudge(right: right, up: up, big: event.modifierFlags.contains(.shift)) == true { return }
        super.keyDown(with: event)
    }
}

@MainActor
final class YardSceneController: NSObject, SCNSceneRendererDelegate {
    let view = YardSCNView()
    var onHit: ((YardHit) -> Void)?
    var onDrag: ((YardMove?) -> Void)?
    var onMoved: ((YardMove) -> Void)?
    var onHeading: ((Double) -> Void)?
    var onPreparing: ((Bool) -> Void)?
    var onMarked: (([SIMD2<Double>]) -> Void)?
    var onDrop: ((String, SIMD2<Double>) -> Void)?

    private let scene = SCNScene()
    /// Turned and slid so the scan matches the map.
    private let scanHolder = SCNNode()
    private let groundNode = SCNNode()
    private let bedsNode = SCNNode()
    private let zonesNode = SCNNode()
    private let obstaclesNode = SCNNode()
    private let plantsNode = SCNNode()
    private let waterNode = SCNNode()
    private let draftNode = SCNNode()
    /// The loop being drawn around a plant while marking.
    private let markNode = SCNNode()
    private let sunPathNode = SCNNode()
    private let sunBall = SCNNode()
    private let sunNode = SCNNode()
    private let ambientNode = SCNNode()

    private var config = YardSceneConfig()
    private var scan: LoadedScan?
    private var shownScanID: String?
    private var building: Task<Void, Never>?
    private var groundLoaded = false
    private var sunPathKey = ""
    /// One node per bed and per zone, in the order the config lists them. Sliding one moves everything drawn for it.
    private var bedHolders: [SCNNode] = []
    private var zoneHolders: [SCNNode] = []
    private var plantHolders: [SCNNode] = []
    private var obstacleHolders: [SCNNode] = []
    private var drag: Drag?
    /// Points of the loop being drawn while marking, on the ground (meters east, north).
    private var mark: [SIMD2<Double>]?
    private var markHeight = 0.0
    nonisolated(unsafe) private var lastHeading = Double.nan

    /// Middle of the scan on the map, and how far its corners reach. Sets how the camera frames the yard.
    private var center = SCNVector3(0, 0, 0)
    private var reach: CGFloat = 30

    nonisolated private static let clay: SCNMaterial = {
        let m = SCNMaterial()
        m.diffuse.contents = NSColor(calibratedRed: 0.78, green: 0.77, blue: 0.74, alpha: 1)
        m.lightingModel = .lambert
        m.isDoubleSided = true
        return m
    }()

    override init() {
        super.init()
        view.scene = scene
        view.delegate = self
        view.yard = self
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = true
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        view.defaultCameraController.minimumVerticalAngle = 4
        view.defaultCameraController.maximumVerticalAngle = 89
        view.setAccessibilityLabel("3D view of the yard")
        view.registerForDraggedTypes([.string])

        let click = NSClickGestureRecognizer(target: self, action: #selector(clicked(_:)))
        click.delaysPrimaryMouseButtonEvents = false
        view.addGestureRecognizer(click)

        let sun = SCNLight()
        sun.type = .directional
        sun.castsShadow = true
        sun.shadowMapSize = CGSize(width: 4096, height: 4096)
        sun.shadowSampleCount = 8
        sun.shadowRadius = 2.5
        sun.shadowBias = 3
        sun.shadowCascadeCount = 3
        sun.maximumShadowDistance = 220
        sun.shadowColor = NSColor(white: 0, alpha: 0.85)
        sunNode.light = sun
        let ambient = SCNLight()
        ambient.type = .ambient
        ambientNode.light = ambient

        let ball = SCNSphere(radius: 0.9)
        ball.firstMaterial?.lightingModel = .constant
        ball.firstMaterial?.diffuse.contents = NSColor(calibratedRed: 1, green: 0.84, blue: 0.25, alpha: 1)
        sunBall.geometry = ball
        sunBall.castsShadow = false

        let ground = SCNPlane(width: 400, height: 400)
        ground.firstMaterial?.diffuse.contents = NSColor(calibratedRed: 0.42, green: 0.47, blue: 0.38, alpha: 1)
        ground.firstMaterial?.lightingModel = .lambert
        groundNode.geometry = ground
        groundNode.eulerAngles.x = -.pi / 2
        groundNode.name = "ground"

        for n in [groundNode, scanHolder, zonesNode, bedsNode, obstaclesNode, plantsNode, waterNode, draftNode, markNode, sunPathNode, sunBall, sunNode, ambientNode] {
            scene.rootNode.addChildNode(n)
        }
        updateSun()
        moveCamera(.wholeYard, animated: false)
    }

    // MARK: Applying changes

    func apply(_ new: YardSceneConfig, scan newScan: LoadedScan?) {
        let old = config
        config = new
        if newScan?.file.id != shownScanID || (newScan == nil) != (scan == nil) {
            scan = newScan
            rebuildScan()
        }
        if !groundLoaded { groundLoaded = true; loadGround() }
        if new.alignment != old.alignment { place() }
        if new.look != old.look { applyLook() }
        if new.sunDate != old.sunDate || new.showSun != old.showSun || new.showSunPath != old.showSunPath || new.look != old.look || new.aligning != old.aligning {
            updateSun()
        }
        if new.aligning != old.aligning {
            scanHolder.opacity = new.aligning ? 0.6 : 1
            moveCamera(new.aligning ? .straightDown : .wholeYard, animated: true)
        }
        if new.beds != old.beds || new.alignment != old.alignment || new.arranging != old.arranging { rebuildBeds() }
        if new.zones != old.zones || new.alignment != old.alignment || new.arranging != old.arranging { rebuildZones() }
        if !new.arranging || new.aligning, drag != nil { drag = nil; onDrag?(nil) }
        if new.obstacles != old.obstacles || new.alignment != old.alignment || new.arranging != old.arranging { rebuildObstacles() }
        if new.plants != old.plants || new.alignment != old.alignment { rebuildPlants() }
        if new.waterLines != old.waterLines || new.alignment != old.alignment { rebuildWater() }
        if new.draftLine != old.draftLine { drawDraft() }
        if !new.marking, mark != nil { cancelMark() }
        if new.cameraMoves != old.cameraMoves { moveCamera(new.camera, animated: true) }
    }

    // MARK: The scan

    /// The scan twice over, sharing the same triangles: once wearing its photos, once as plain clay.
    private struct Built: @unchecked Sendable {
        let photo: SCNNode
        let shape: SCNNode
    }

    private func rebuildScan() {
        building?.cancel()
        scanHolder.childNodes.forEach { $0.removeFromParentNode() }
        shownScanID = scan?.file.id
        guard let scan else { onPreparing?(false); return }
        frameScan()
        place()
        onPreparing?(true)
        building = Task { [weak self] in
            let built = await Task.detached(priority: .userInitiated) { Self.build(scan) }.value
            guard let self, !Task.isCancelled, self.shownScanID == scan.file.id else { return }
            self.scanHolder.addChildNode(built.photo)
            self.scanHolder.addChildNode(built.shape)
            self.applyLook()
            self.rebuildBeds()
            self.rebuildZones()
            self.onPreparing?(false)
            #if DEBUG
            // Capture aid: `-uiYardClick 0.5,0.6` clicks that spot (as fractions of the view) twice, a moment apart.
            let spot = (UserDefaults.standard.string(forKey: "uiYardClick") ?? "").split(separator: ",").compactMap { Double($0) }
            if spot.count == 2 {
                for _ in 0..<2 {
                    try? await Task.sleep(for: .seconds(2))
                    self.hit(at: CGPoint(x: self.view.bounds.width * spot[0], y: self.view.bounds.height * spot[1]))
                }
            }
            // Capture aid: `-uiYardDrag 0.4,0.3,0.6,0.5` presses the first spot and drags to the second. A fifth number
            // holds the drag that many seconds before letting go, so a picture can catch it mid-drag. Several drags
            // separated by ";" run one after another.
            for one in (UserDefaults.standard.string(forKey: "uiYardDrag") ?? "").split(separator: ";") {
                let path = one.split(separator: ",").compactMap { Double($0) }
                guard path.count >= 4 else { continue }
                try? await Task.sleep(for: .seconds(2))
                let size = self.view.bounds.size
                let from = CGPoint(x: size.width * path[0], y: size.height * path[1]), to = CGPoint(x: size.width * path[2], y: size.height * path[3])
                // Real mouse events through the window, so this takes the same route a hand on the trackpad does.
                func send(_ type: NSEvent.EventType, _ p: CGPoint) {
                    guard let window = self.view.window,
                          let e = NSEvent.mouseEvent(with: type, location: self.view.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
                    window.sendEvent(e)
                }
                send(.leftMouseDown, from)
                if !self.isDragging { NSLog("uiYardDrag: nothing to drag at %@", NSStringFromPoint(from)) }
                for step in 1...8 {
                    let f = CGFloat(step) / 8
                    send(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * f, y: from.y + (to.y - from.y) * f))
                    try? await Task.sleep(for: .milliseconds(60))
                }
                if path.count > 4 { try? await Task.sleep(for: .seconds(path[4])) }
                send(.leftMouseUp, to)
            }
            #endif
        }
    }

    /// A large, flat, thin piece lying at ground level: the ground plane of a solid model rather than scanned ground.
    nonisolated private static func isGroundSlab(_ part: ScanMesh.Part, groundY: Double) -> Bool {
        guard part.positions.count >= 3 else { return false }
        var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
        for p in part.positions { lo = min(lo, p.y); hi = max(hi, p.y) }
        guard hi - lo < 0.35, abs(Double(lo) - groundY) < 0.6 else { return false }
        var area: Float = 0, flat: Float = 0
        var t = 0
        while t + 2 < part.indices.count {
            let a = part.positions[Int(part.indices[t])], b = part.positions[Int(part.indices[t + 1])], c = part.positions[Int(part.indices[t + 2])]
            let n = simd_cross(b - a, c - a), l = simd_length(n)
            area += l
            if l > 0, abs(n.y) / l > 0.95 { flat += l }
            t += 3
        }
        // `area` is twice the true area, so 40 means 20 m².
        return area > 40 && flat > 0.9 * area
    }

    /// Turns the scan's triangles and photos into something SceneKit can draw. Runs off the main thread.
    nonisolated private static func build(_ scan: LoadedScan) -> Built {
        let lift = ScanTextures.lift(for: scan.mesh.parts.compactMap(\.image))
        let photo = SCNNode(), shape = SCNNode()
        for part in scan.mesh.parts {
            // A solid model's ground is a big flat slab at ground level. Leave it out so the satellite photo shows
            // through; a photo scan's ground is never this flat, so it is unaffected.
            if isGroundSlab(part, groundY: scan.grid.groundY) { continue }
            let count = part.positions.count
            // Smooth shading: each corner leans the average way of the triangles that meet there.
            var normals = [SIMD3<Float>](repeating: .zero, count: count)
            var t = 0
            while t + 2 < part.indices.count {
                let a = Int(part.indices[t]), b = Int(part.indices[t + 1]), c = Int(part.indices[t + 2])
                let n = simd_cross(part.positions[b] - part.positions[a], part.positions[c] - part.positions[a])
                normals[a] += n; normals[b] += n; normals[c] += n
                t += 3
            }
            for i in 0..<count {
                let l = simd_length(normals[i])
                normals[i] = l > 0 ? normals[i] / l : SIMD3(0, 1, 0)
            }
            let stride3 = MemoryLayout<SIMD3<Float>>.stride
            var sources = [
                SCNGeometrySource(data: part.positions.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .vertex, vectorCount: count,
                                  usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: stride3),
                SCNGeometrySource(data: normals.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .normal, vectorCount: count,
                                  usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: stride3),
            ]
            if part.uvs.count == count {
                sources.append(SCNGeometrySource(data: part.uvs.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .texcoord, vectorCount: count,
                                                 usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0,
                                                 dataStride: MemoryLayout<SIMD2<Float>>.stride))
            }
            let element = SCNGeometryElement(data: part.indices.withUnsafeBufferPointer { Data(buffer: $0) }, primitiveType: .triangles,
                                             primitiveCount: part.indices.count / 3, bytesPerIndex: 4)
            let geometry = SCNGeometry(sources: sources, elements: [element])
            let m = SCNMaterial()
            m.lightingModel = .lambert
            m.isDoubleSided = true
            if let data = part.image, let image = ScanTextures.image(data, lift: lift) {
                m.diffuse.contents = image
                m.diffuse.mipFilter = .linear
            } else {
                m.diffuse.contents = NSColor(calibratedRed: CGFloat(part.color.x), green: CGFloat(part.color.y), blue: CGFloat(part.color.z), alpha: 1)
            }
            geometry.materials = [m]
            let plain = SCNGeometry(sources: sources, elements: [element])
            plain.materials = [clay]
            for (holder, g) in [(photo, geometry), (shape, plain)] {
                let node = SCNNode(geometry: g)
                node.name = "scan"
                holder.addChildNode(node)
            }
        }
        return Built(photo: photo, shape: shape)
    }

    private func applyLook() {
        // Photo first, shape second, as `rebuildScan` adds them.
        for (i, node) in scanHolder.childNodes.enumerated() {
            node.isHidden = (i == 0) != (config.look == .photo)
        }
    }

    /// Puts the scan where the map says it is, with its typical ground at height zero.
    private func place() {
        guard let scan else { return }
        let a = config.alignment
        scanHolder.position = SCNVector3(a.eastM, -scan.grid.groundY, -a.northM)
        scanHolder.eulerAngles.y = -a.turnDeg * .pi / 180
        groundNode.position.y = scan.grid.lowestY - scan.grid.groundY - 0.06
        frameScan()
    }

    private func frameScan() {
        guard let scan else { return }
        let m = scan.mesh
        let mid = config.alignment.toMap(SIMD2(Double(m.min.x + m.max.x) / 2, Double(m.min.z + m.max.z) / 2))
        center = SCNVector3(mid.x, 0.5, -mid.y)
        reach = max(8, CGFloat(hypot(m.size.x, m.size.z)) / 2)
        view.defaultCameraController.target = center
    }

    private func groundHeight(_ p: SIMD2<Double>) -> Double {
        guard let scan else { return 0 }
        let s = config.alignment.toScan(p)
        return scan.grid.ground(s.x, s.y).map { $0 - scan.grid.groundY } ?? 0
    }

    // MARK: Satellite photo under the scan

    private func loadGround() {
        let home = Home.coordinate
        let options = MKMapSnapshotter.Options()
        options.camera = MKMapCamera(lookingAtCenter: home, fromDistance: 60, pitch: 0, heading: 0)
        options.size = CGSize(width: 1024, height: 1024)
        options.preferredConfiguration = MKImageryMapConfiguration()
        Task { [weak self] in
            guard let shot = try? await MKMapSnapshotter(options: options).start(), let self else { return }
            // The picture's real scale comes from where two known points land in it.
            let a = shot.point(for: home)
            let b = shot.point(for: Home.frame.toCoord(SIMD2(50, 0)))
            let pointsPerMeter = abs(b.x - a.x) / 50
            guard pointsPerMeter > 0.01, let plane = self.groundNode.geometry as? SCNPlane else { return }
            plane.width = shot.image.size.width / pointsPerMeter
            plane.height = shot.image.size.height / pointsPerMeter
            plane.firstMaterial?.diffuse.contents = shot.image
            plane.firstMaterial?.diffuse.mipFilter = .linear
        }
    }

    // MARK: Sun, sky and shadows

    private func updateSun() {
        let lat = Home.latitude, lon = Home.longitude
        let sun = SolarCalculator.position(at: config.sunDate, latitude: lat, longitude: lon)
        let lit = config.showSun && !config.aligning
        // 0 at night, 1 once the sun is well clear of the horizon.
        let day = lit ? min(1, max(0, sun.elevation / 8)) : 1
        let direction = Self.direction(sun)
        sunNode.position = SCNVector3(center.x + direction.x * 150, center.y + direction.y * 150, center.z + direction.z * 150)
        sunNode.look(at: center)
        let photo = config.look == .photo
        // The picture is brightened on its way to the screen, so these are lower than they look.
        sunNode.light?.intensity = lit ? (photo ? 1000 : 900) * day : 0
        // Low sun is warmer.
        let warmth = min(1, max(0, (25 - sun.elevation) / 25))
        sunNode.light?.color = NSColor(calibratedRed: 1, green: 1 - 0.14 * warmth, blue: 1 - 0.32 * warmth, alpha: 1)
        ambientNode.light?.intensity = lit ? (photo ? 160 + 170 * day : 90 + 110 * day) : 1000
        ambientNode.light?.color = lit ? NSColor(calibratedRed: 0.86 + 0.14 * day, green: 0.9 + 0.1 * day, blue: 1, alpha: 1) : NSColor.white

        sunBall.isHidden = !lit || sun.elevation <= 0
        let far = reach * 1.25
        sunBall.position = SCNVector3(center.x + direction.x * far, direction.y * far, center.z + direction.z * far)
        scene.background.contents = Self.sky(day: day)

        let showPath = lit && config.showSunPath
        let key = showPath ? "\(Calendar.current.startOfDay(for: config.sunDate).timeIntervalSince1970)|\(reach)|\(center.x)|\(center.z)" : ""
        if key != sunPathKey {
            sunPathKey = key
            rebuildSunPath(show: showPath)
        }
    }

    /// Unit vector from the yard toward the sun (x east, y up, z south).
    private static func direction(_ sun: SunPosition) -> SCNVector3 {
        let az = sun.azimuth * .pi / 180, el = sun.elevation * .pi / 180
        return SCNVector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
    }

    private func rebuildSunPath(show: Bool) {
        sunPathNode.childNodes.forEach { $0.removeFromParentNode() }
        guard show else { return }
        let dot = SCNSphere(radius: 0.11)
        dot.segmentCount = 8
        dot.firstMaterial?.lightingModel = .constant
        dot.firstMaterial?.diffuse.contents = NSColor(calibratedRed: 1, green: 0.82, blue: 0.2, alpha: 0.9)
        let far = reach * 1.25
        var calendar = Calendar.current
        calendar.timeZone = SolarCalculator.tz
        for (date, sun) in SolarCalculator.daySamples(date: config.sunDate, latitude: Home.latitude, longitude: Home.longitude) where sun.elevation > 0 {
            let d = Self.direction(sun)
            let position = SCNVector3(center.x + d.x * far, d.y * far, center.z + d.z * far)
            let node = SCNNode(geometry: dot)
            node.position = position
            node.castsShadow = false
            sunPathNode.addChildNode(node)
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            if parts.minute == 0, let hour = parts.hour {
                let label = YardLabel.node("\(hour % 12 == 0 ? 12 : hour % 12)\(hour < 12 ? "a" : "p")", height: reach * 0.02,
                                           fill: NSColor(calibratedRed: 1, green: 0.84, blue: 0.25, alpha: 1), ink: .black)
                label.position = SCNVector3(position.x, position.y + reach * 0.026, position.z)
                sunPathNode.addChildNode(label)
            }
        }
    }

    private static var skies: [Int: NSImage] = [:]

    /// A soft top-to-horizon gradient: pale blue by day, deep blue at night.
    private static func sky(day: Double) -> NSImage {
        let step = Int((day * 20).rounded())
        if let hit = skies[step] { return hit }
        let f = CGFloat(step) / 20
        func mix(_ night: (CGFloat, CGFloat, CGFloat), _ noon: (CGFloat, CGFloat, CGFloat)) -> NSColor {
            NSColor(calibratedRed: night.0 + (noon.0 - night.0) * f, green: night.1 + (noon.1 - night.1) * f, blue: night.2 + (noon.2 - night.2) * f, alpha: 1)
        }
        let top = mix((0.04, 0.06, 0.14), (0.47, 0.68, 0.92)), horizon = mix((0.13, 0.16, 0.27), (0.87, 0.93, 0.98))
        let image = NSImage(size: NSSize(width: 4, height: 256), flipped: false) { rect in
            NSGradient(starting: horizon, ending: top)?.draw(in: rect, angle: 90)
            return true
        }
        skies[step] = image
        return image
    }

    // MARK: Beds, sun zones and traced shapes

    private func rebuildBeds() {
        bedsNode.childNodes.forEach { $0.removeFromParentNode() }
        bedHolders = config.beds.enumerated().map { i, bed in
            let box = SCNBox(width: bed.widthM, height: 0.32, length: bed.lengthM, chamferRadius: 0.04)
            let m = SCNMaterial()
            m.lightingModel = .lambert
            m.diffuse.contents = NSColor(calibratedRed: 0.80, green: 0.47, blue: 0.16, alpha: 1)
            m.emission.contents = bed.selected ? NSColor(white: 0.45, alpha: 1) : NSColor.black
            m.transparency = bed.selected ? 0.9 : 0.7
            box.materials = [m]
            let body = SCNNode(geometry: box)
            body.name = "bed:\(i)"
            body.position.y = 0.16
            body.castsShadow = false
            // A planter tower: its tiers stacked on the base, each a little narrower than the one below.
            var top = 0.32
            if bed.tiers > 0 {
                let each = 0.2, r = min(bed.widthM, bed.lengthM) / 2
                box.height = 0.08; body.position.y = 0.04
                for t in 0..<bed.tiers {
                    let pot = SCNCone(topRadius: r * (0.95 - 0.03 * Double(t)), bottomRadius: r * (0.7 - 0.03 * Double(t)), height: each)
                    let pm = SCNMaterial()
                    pm.lightingModel = .lambert
                    pm.diffuse.contents = t % 2 == 0 ? NSColor(calibratedRed: 0.72, green: 0.36, blue: 0.2, alpha: 1) : NSColor(calibratedRed: 0.8, green: 0.45, blue: 0.26, alpha: 1)
                    pm.emission.contents = bed.selected ? NSColor(white: 0.35, alpha: 1) : NSColor.black
                    pot.materials = [pm]
                    let n = SCNNode(geometry: pot)
                    n.name = "bed:\(i)"
                    n.position.y = 0.08 + each * (Double(t) + 0.5)
                    n.castsShadow = false
                    body.addChildNode(n)
                    n.position.y -= 0.04
                }
                top = 0.08 + each * Double(bed.tiers)
            }
            // Whatever turns with the bed: its box and, when it's selected, the handle that turns it.
            let turns = SCNNode()
            turns.name = "turns"
            turns.eulerAngles.y = -bed.rotationDeg * .pi / 180
            turns.addChildNode(body)
            if bed.selected && config.arranging {
                turns.addChildNode(Self.turnHandle(beyond: bed.lengthM / 2, height: 0.32))
                for h in Self.sizeHandles(halfW: bed.widthM / 2, halfL: bed.lengthM / 2, height: 0.36) { turns.addChildNode(h) }
            }

            let label = YardLabel.node(bed.name, height: 0.75, fill: bed.selected ? .white : NSColor(calibratedRed: 0.86, green: 0.46, blue: 0.1, alpha: 1),
                                       ink: bed.selected ? .black : .white)
            label.name = "bed:\(i)"
            label.position.y = max(1.5, top + 0.7)
            let holder = SCNNode()
            holder.position = SCNVector3(bed.position.x, groundHeight(bed.position), -bed.position.y)
            holder.addChildNode(turns)
            holder.addChildNode(label)
            bedsNode.addChildNode(holder)
            return holder
        }
        if let drag { show(drag.now) }
    }

    /// A white ball on a short stem past the north end of a bed. Dragging it turns the bed.
    /// Four small knobs at the corners of a selected thing. Dragging one resizes it, the opposite corner staying put.
    /// Corner 0 is +across, +along; then counter-clockwise seen from above.
    private static func sizeHandles(halfW: Double, halfL: Double, height: Double) -> [SCNNode] {
        let white = SCNMaterial()
        white.lightingModel = .constant
        white.diffuse.contents = NSColor.white
        let rim = SCNMaterial()
        rim.lightingModel = .constant
        rim.diffuse.contents = NSColor(calibratedRed: 0.2, green: 0.5, blue: 1, alpha: 1)
        return (0..<4).map { k in
            let s = cornerSign(k)
            let knob = SCNNode(geometry: SCNSphere(radius: 0.16))
            knob.geometry?.materials = [white]
            let ring = SCNNode(geometry: SCNTorus(ringRadius: 0.2, pipeRadius: 0.035))
            ring.geometry?.materials = [rim]
            knob.addChildNode(ring)
            // Local x runs across; local z runs against the length (south when it isn't turned).
            knob.position = SCNVector3(s.x * halfW, height, -s.y * halfL)
            knob.name = "size:\(k)"
            ring.name = knob.name
            return knob
        }
    }

    /// Which way each corner lies, as (across, along) signs.
    private static func cornerSign(_ k: Int) -> SIMD2<Double> { [SIMD2(1, 1), SIMD2(-1, 1), SIMD2(-1, -1), SIMD2(1, -1)][k & 3] }

    /// A rectangle's axes when turned `deg` clockwise from north, in meters east and north: along its length, and across.
    private static func axes(_ deg: Double) -> (along: SIMD2<Double>, across: SIMD2<Double>) {
        let r = deg * .pi / 180
        return (SIMD2(sin(r), cos(r)), SIMD2(cos(r), -sin(r)))
    }

    private static func turnHandle(beyond end: Double, height: Double) -> SCNNode {
        let white = SCNMaterial()
        white.lightingModel = .constant
        white.diffuse.contents = NSColor.white
        let ball = SCNSphere(radius: 0.24)
        ball.materials = [white]
        let stem = SCNBox(width: 0.06, height: 0.06, length: 0.6, chamferRadius: 0)
        stem.materials = [white]
        let handle = SCNNode()
        for (geometry, z) in [(ball as SCNGeometry, -(end + 0.6)), (stem, -(end + 0.3))] {
            let node = SCNNode(geometry: geometry)
            node.name = "turn"
            node.position = SCNVector3(0, height, z)
            node.castsShadow = false
            handle.addChildNode(node)
        }
        return handle
    }

    private static let zoneBlue = NSColor(calibratedRed: 0.25, green: 0.55, blue: 1, alpha: 1)

    private func rebuildZones() {
        zonesNode.childNodes.forEach { $0.removeFromParentNode() }
        zoneHolders = config.zones.enumerated().map { i, zone in
            let patch = SCNNode(geometry: patch(for: zone))
            patch.name = "zone:\(i)"
            patch.castsShadow = false
            let turns = SCNNode()
            turns.name = "turns"
            turns.eulerAngles.y = -zone.rotationDeg * .pi / 180
            turns.addChildNode(patch)
            if zone.selected && config.arranging {
                turns.addChildNode(Self.turnHandle(beyond: zone.lengthM / 2, height: 0.12))
                for h in Self.sizeHandles(halfW: zone.widthM / 2, halfL: zone.lengthM / 2, height: 0.16) { turns.addChildNode(h) }
            }
            // Zones often lie side by side, so their name tags are spread out along their length to stay readable.
            let short = zone.name.components(separatedBy: " (").first ?? zone.name
            let label = YardLabel.node(short, height: 0.55, fill: zone.selected ? .white : Self.zoneBlue, ink: zone.selected ? .black : .white)
            label.name = "zone:\(i)"
            label.position = SCNVector3(0, groundHeight(zone.position) + 0.75, zone.lengthM * [-0.3, 0, 0.3][i % 3])
            turns.addChildNode(label)
            let holder = SCNNode()
            holder.position = SCNVector3(zone.position.x, 0, -zone.position.y)
            holder.addChildNode(turns)
            zonesNode.addChildNode(holder)
            return holder
        }
        if let drag { show(drag.now) }
    }

    /// A see-through sheet the size of a zone, laid over the scanned ground so slopes and steps don't bury it.
    private func patch(for zone: YardZoneShape) -> SCNGeometry {
        let nx = min(60, max(1, Int((zone.widthM / 0.4).rounded(.up)))), nz = min(60, max(1, Int((zone.lengthM / 0.4).rounded(.up))))
        let r = zone.rotationDeg * .pi / 180
        var flat: [SIMD2<Double>] = [], heights: [Double] = []
        for j in 0...nz {
            for i in 0...nx {
                let x = (Double(i) / Double(nx) - 0.5) * zone.widthM, z = (Double(j) / Double(nz) - 0.5) * zone.lengthM
                flat.append(SIMD2(x, z))
                heights.append(groundHeight(zone.position + SIMD2(x * cos(r) - z * sin(r), -(x * sin(r) + z * cos(r)))))
            }
        }
        // Stay on the ground where the scan only caught something standing on it, then soften the steps.
        let typical = heights.sorted()[heights.count / 2]
        heights = heights.map { min(typical + 0.35, max(typical - 0.35, $0)) }
        var vertices: [SCNVector3] = []
        for j in 0...nz {
            for i in 0...nx {
                var sum = 0.0, n = 0.0
                for dj in -1...1 where (0...nz).contains(j + dj) {
                    for di in -1...1 where (0...nx).contains(i + di) { sum += heights[(j + dj) * (nx + 1) + i + di]; n += 1 }
                }
                let p = flat[j * (nx + 1) + i]
                vertices.append(SCNVector3(p.x, sum / n + 0.07, p.y))
            }
        }
        var triangles: [UInt32] = [], outline: [UInt32] = []
        func at(_ i: Int, _ j: Int) -> UInt32 { UInt32(j * (nx + 1) + i) }
        for j in 0..<nz {
            for i in 0..<nx { triangles += [at(i, j), at(i, j + 1), at(i + 1, j), at(i + 1, j), at(i, j + 1), at(i + 1, j + 1)] }
        }
        for i in 0..<nx { outline += [at(i, 0), at(i + 1, 0), at(i, nz), at(i + 1, nz)] }
        for j in 0..<nz { outline += [at(0, j), at(0, j + 1), at(nx, j), at(nx, j + 1)] }
        let fill = SCNMaterial(), edge = SCNMaterial()
        for m in [fill, edge] {
            m.lightingModel = .constant
            m.isDoubleSided = true
            m.writesToDepthBuffer = false
        }
        fill.diffuse.contents = Self.zoneBlue
        fill.transparency = zone.selected ? 0.5 : 0.28
        edge.diffuse.contents = zone.selected ? NSColor.white : Self.zoneBlue
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices)],
                                   elements: [SCNGeometryElement(indices: triangles, primitiveType: .triangles),
                                              SCNGeometryElement(indices: outline, primitiveType: .line)])
        geometry.materials = [fill, edge]
        return geometry
    }

    /// Brightens the zone a dragged bed is over, so it's plain which zone it will join.
    private func highlightZone(under p: SIMD2<Double>?) {
        let over = p.flatMap(zoneIndex)
        for (i, holder) in zoneHolders.enumerated() where config.zones.indices.contains(i) {
            let patch = holder.childNode(withName: "zone:\(i)", recursively: true)
            patch?.geometry?.firstMaterial?.transparency = i == over ? 0.7 : config.zones[i].selected ? 0.5 : 0.28
        }
    }

    private func rebuildObstacles() {
        obstaclesNode.childNodes.forEach { $0.removeFromParentNode() }
        obstacleHolders = []
        for (i, o) in config.obstacles.enumerated() {
            let m = SCNMaterial()
            m.lightingModel = .lambert
            m.transparency = o.selected ? 0.7 : 0.45
            m.emission.contents = o.selected ? NSColor(white: 0.3, alpha: 1) : NSColor.black
            let ground = groundHeight(o.position)
            let node: SCNNode
            if o.isTree {
                m.diffuse.contents = NSColor(calibratedRed: 0.2, green: 0.55, blue: 0.25, alpha: 1)
                // A leafy ball on a trunk: the ball's top is the tree's height.
                let crown = SCNSphere(radius: o.radiusM)
                crown.materials = [m]
                let squash = min(1, max(0.3, o.heightM * 0.7 / max(0.1, o.radiusM * 2)))
                let ball = SCNNode(geometry: crown)
                ball.scale = SCNVector3(1, squash, 1)
                ball.position.y = o.heightM - o.radiusM * squash
                let trunk = SCNNode(geometry: SCNCylinder(radius: min(0.4, o.radiusM * 0.12), height: max(0.1, ball.position.y)))
                trunk.geometry?.materials = [m]
                trunk.position.y = ball.position.y / 2
                node = SCNNode()
                node.addChildNode(ball); node.addChildNode(trunk)
            } else if o.outline {
                // A property line: four low rails on the ground, bright enough to follow across the photo.
                m.lightingModel = .constant
                m.transparency = o.selected ? 1 : 0.85
                m.diffuse.contents = o.selected ? NSColor.white : NSColor(calibratedRed: 1, green: 0.85, blue: 0.2, alpha: 1)
                node = SCNNode()
                let t = 0.14
                for (w, l, x, z) in [(o.widthM + t, t, 0.0, o.lengthM / 2), (o.widthM + t, t, 0.0, -o.lengthM / 2),
                                     (t, o.lengthM, o.widthM / 2, 0.0), (t, o.lengthM, -o.widthM / 2, 0.0)] {
                    let rail = SCNNode(geometry: SCNBox(width: w, height: 0.12, length: l, chamferRadius: 0))
                    rail.geometry?.materials = [m]
                    rail.position = SCNVector3(x, 0.25, z)
                    node.addChildNode(rail)
                }
            } else {
                m.diffuse.contents = NSColor(calibratedWhite: 0.7, alpha: 1)
                if o.glow {
                    m.lightingModel = .constant
                    m.transparency = o.selected ? 1 : 0.9
                    m.diffuse.contents = o.selected ? NSColor.white : NSColor(calibratedRed: 0.85, green: 0.45, blue: 1, alpha: 1)
                    m.readsFromDepthBuffer = false
                }
                let box = SCNBox(width: o.widthM, height: o.heightM, length: o.lengthM, chamferRadius: 0)
                box.materials = [m]
                let body = SCNNode(geometry: box)
                body.position.y = o.heightM / 2
                node = SCNNode()
                node.addChildNode(body)
            }
            // Clicks pass through these see-through shapes to beds, plants and zones; one that lands on open ground
            // behind a shape selects the shape (see `target`).
            node.enumerateHierarchy { n, _ in n.name = "obs:\(i)"; n.castsShadow = false }
            // Whatever turns with it, so a building's handles follow its walls.
            let turns = SCNNode()
            turns.name = "turns"
            turns.eulerAngles.y = o.isTree ? 0 : -o.rotationDeg * .pi / 180
            turns.addChildNode(node)
            let holder = SCNNode()
            holder.position = SCNVector3(o.position.x, ground, -o.position.y)
            holder.addChildNode(turns)
            if o.selected {
                if config.arranging {
                    let halfW = o.isTree ? o.radiusM : o.widthM / 2, halfL = o.isTree ? o.radiusM : o.lengthM / 2
                    if !o.isTree { turns.addChildNode(Self.turnHandle(beyond: halfL, height: 0.32)) }
                    for h in Self.sizeHandles(halfW: halfW, halfL: halfL, height: 0.36) { turns.addChildNode(h) }
                }
                let label = YardLabel.node(o.name.isEmpty ? "Traced shape" : o.name, height: 0.6, fill: .white, ink: .black)
                label.name = "obs:\(i)"
                label.position.y = o.heightM + 0.7
                holder.addChildNode(label)
            }
            obstaclesNode.addChildNode(holder)
            obstacleHolders.append(holder)
        }
        if let drag { show(drag.now) }
    }

    // MARK: Camera

    private func moveCamera(_ preset: YardCamera, animated: Bool) {
        let camera = SCNCamera()
        camera.fieldOfView = 38
        camera.zNear = 0.3
        camera.zFar = 3000
        let node = SCNNode()
        node.camera = camera
        node.name = "camera"
        let distance = reach * 2.15
        var lookAt = center
        switch preset {
        case .wholeYard:
            // From the south looking north, so east is on the right, like the map.
            let tilt = 42.0 * .pi / 180
            node.position = SCNVector3(center.x, center.y + distance * sin(tilt), center.z + distance * cos(tilt))
            node.look(at: center)
        case .straightDown:
            node.position = SCNVector3(center.x, center.y + distance * 1.25, center.z + 0.01)
            node.look(at: center, up: SCNVector3(0, 0, -1), localFront: SCNVector3(0, 0, -1))
        case .focus(let spot, let size):
            // Fly in close to one thing, from the south like the whole-yard view.
            lookAt = SCNVector3(spot.x, groundHeight(spot) + 0.4, -spot.y)
            let d = max(10.0, size * 5)
            let tilt = 50.0 * .pi / 180
            node.position = SCNVector3(lookAt.x, lookAt.y + d * sin(tilt), lookAt.z + d * cos(tilt))
            node.look(at: lookAt)
        }
        scene.rootNode.childNodes.filter { $0.name == "camera" }.forEach { $0.removeFromParentNode() }
        scene.rootNode.addChildNode(node)
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.6 : 0
        view.pointOfView = node
        SCNTransaction.commit()
        view.defaultCameraController.target = lookAt
    }

    // MARK: Plants on record

    private func rebuildPlants() {
        plantsNode.childNodes.forEach { $0.removeFromParentNode() }
        plantHolders = []
        for (i, p) in config.plants.enumerated() {
            let holder = SCNNode()
            holder.name = "plant:\(i)"
            holder.position = SCNVector3(p.position.x, groundHeight(p.position), -p.position.y)
            // Whatever turns with the plant, so a hedge's handles follow its run.
            let turns = SCNNode()
            turns.name = "turns"
            turns.eulerAngles.y = -p.rotationDeg * .pi / 180
            holder.addChildNode(turns)
            if p.selected && config.arranging {
                let halfW = p.isRun ? p.spreadM / 2 : max(0.3, p.spreadM / 2), halfL = p.isRun ? p.lengthM / 2 : halfW
                if p.isRun { turns.addChildNode(Self.turnHandle(beyond: halfL, height: 0.32)) }
                for h in Self.sizeHandles(halfW: halfW, halfL: halfL, height: 0.36) { turns.addChildNode(h) }
            }
            let leaf = SCNMaterial()
            leaf.lightingModel = .lambert
            leaf.diffuse.contents = p.selected ? NSColor(calibratedRed: 0.55, green: 0.85, blue: 0.45, alpha: 1)
                                               : NSColor(calibratedRed: 0.22, green: 0.52, blue: 0.26, alpha: 1)
            let wood = SCNMaterial()
            wood.lightingModel = .lambert
            wood.diffuse.contents = NSColor(calibratedRed: 0.42, green: 0.3, blue: 0.2, alpha: 1)
            if p.isRun {
                // A hedge: a long rounded box along its run.
                let box = SCNBox(width: p.spreadM, height: p.heightM, length: p.lengthM, chamferRadius: min(0.3, p.spreadM / 4))
                box.materials = [leaf]
                let body = SCNNode(geometry: box)
                body.name = holder.name
                body.position.y = p.heightM / 2
                turns.addChildNode(body)
            } else {
                // A crown on a trunk: the crown's top is the plant's height. Palms get a small crown on a tall trunk.
                let r = max(0.3, p.spreadM / 2)
                let crownHeight = p.kind == .palm ? min(p.heightM * 0.4, r * 1.2) : min(p.heightM, r * 2)
                let crown = SCNSphere(radius: r)
                crown.materials = [leaf]
                let ball = SCNNode(geometry: crown)
                ball.name = holder.name
                ball.scale = SCNVector3(1, crownHeight / (2 * r), 1)
                ball.position.y = p.heightM - crownHeight / 2
                let trunkHeight = max(0.05, p.heightM - crownHeight)
                let trunk = SCNNode(geometry: SCNCylinder(radius: p.kind == .palm ? 0.15 : min(0.3, r * 0.15), height: trunkHeight))
                trunk.geometry?.materials = [wood]
                trunk.name = holder.name
                trunk.position.y = trunkHeight / 2
                turns.addChildNode(ball)
                turns.addChildNode(trunk)
            }
            let label = YardLabel.node(p.name, height: 0.6, fill: p.selected ? .white : NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.2, alpha: 1),
                                       ink: p.selected ? NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.2, alpha: 1) : .white)
            label.name = holder.name
            label.position.y = p.heightM + 0.7
            holder.addChildNode(label)
            plantsNode.addChildNode(holder)
            plantHolders.append(holder)
        }
    }

    // MARK: Water lines

    private static func waterColor(_ kind: WaterKind, selected: Bool, running: Bool) -> NSColor {
        if running { return NSColor(calibratedRed: 0.3, green: 0.9, blue: 1, alpha: 1) }
        if selected { return NSColor(calibratedRed: 0.55, green: 0.8, blue: 1, alpha: 1) }
        switch kind {
        case .mister: return NSColor(calibratedRed: 0.25, green: 0.65, blue: 0.95, alpha: 1)
        case .drip: return NSColor(calibratedRed: 0.15, green: 0.45, blue: 0.85, alpha: 1)
        case .spray: return NSColor(calibratedRed: 0.2, green: 0.6, blue: 0.75, alpha: 1)
        case .hose: return NSColor(calibratedRed: 0.3, green: 0.5, blue: 0.6, alpha: 1)
        }
    }

    /// A tube along the ground through the points, plus a bead at each point. Beads can carry their own names
    /// (so the points of a selected line can be dragged).
    private func tube(_ pts: [SIMD2<Double>], radius: Double, color: NSColor, name: String?, beadName: ((Int) -> String)? = nil) -> SCNNode {
        let holder = SCNNode()
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = color
        let lift = radius + 0.03
        let positions = pts.map { SCNVector3($0.x, groundHeight($0) + lift, -$0.y) }
        for (a, b) in zip(positions, positions.dropFirst()) {
            let length = sqrt(pow(b.x - a.x, 2) + pow(b.y - a.y, 2) + pow(b.z - a.z, 2))
            guard length > 0.01 else { continue }
            let seg = SCNNode(geometry: SCNCylinder(radius: radius, height: length))
            seg.geometry?.materials = [m]
            seg.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
            seg.look(at: b, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 1, 0))
            seg.name = name
            holder.addChildNode(seg)
        }
        for (k, p) in positions.enumerated() {
            let bead = SCNNode(geometry: SCNSphere(radius: beadName == nil ? radius * 1.6 : radius * 2.4))
            bead.geometry?.materials = [m]
            bead.position = p
            bead.name = beadName?(k) ?? name
            holder.addChildNode(bead)
        }
        return holder
    }

    /// Draws one line, with a point moved while it's being dragged.
    private func lineNode(_ i: Int, points: [SIMD2<Double>]) -> SCNNode {
        let line = config.waterLines[i]
        let name = "water:\(i)"
        let node = tube(points, radius: line.selected ? 0.14 : 0.1, color: Self.waterColor(line.kind, selected: line.selected, running: line.running), name: name,
                        beadName: line.selected && config.arranging ? { "wpt:\(i):\($0)" } : nil)
        node.name = name
        let mid = points[points.count / 2]
        let label = YardLabel.node(line.name, height: 0.45, fill: line.selected ? .white : NSColor(calibratedRed: 0.1, green: 0.35, blue: 0.7, alpha: 0.9),
                                   ink: line.selected ? NSColor(calibratedRed: 0.1, green: 0.35, blue: 0.7, alpha: 1) : .white)
        label.position = SCNVector3(mid.x, groundHeight(mid) + 0.9, -mid.y)
        label.name = name
        node.addChildNode(label)
        return node
    }

    private func rebuildWater() {
        waterNode.childNodes.forEach { $0.removeFromParentNode() }
        for (i, line) in config.waterLines.enumerated() where line.points.count >= 2 {
            waterNode.addChildNode(lineNode(i, points: line.points))
        }
    }

    private func drawDraft() {
        draftNode.childNodes.forEach { $0.removeFromParentNode() }
        guard !config.draftLine.isEmpty else { return }
        let node = tube(config.draftLine, radius: 0.07, color: NSColor.systemYellow, name: "traced")
        draftNode.addChildNode(node)
    }

    // MARK: Marking what's already in the yard

    var isMarking: Bool { mark != nil }

    /// Starts a loop around something, when marking is on and the press landed on the ground.
    func beginMark(at point: CGPoint) -> Bool {
        guard config.marking, let spot = groundSpot(at: point) else { return false }
        mark = [spot]
        markHeight = groundHeight(spot)
        drawMark([spot])
        return true
    }

    func extendMark(to point: CGPoint) {
        guard var pts = mark, let spot = groundSpot(at: point) else { return }
        if let last = pts.last, simd_distance(last, spot) < 0.15 { return }
        pts.append(spot)
        mark = pts
        drawMark(pts)
    }

    func endMark() {
        guard let pts = mark else { return }
        cancelMark()
        if pts.count >= 3 { onMarked?(pts) }
    }

    private func cancelMark() {
        mark = nil
        markNode.childNodes.forEach { $0.removeFromParentNode() }
    }

    /// The loop as a yellow line laid on the ground.
    private func drawMark(_ pts: [SIMD2<Double>]) {
        markNode.childNodes.forEach { $0.removeFromParentNode() }
        guard pts.count >= 2 else { return }
        var verts = pts.map { SCNVector3($0.x, groundHeight($0) + 0.08, -$0.y) }
        verts.append(verts[0])
        var indices: [UInt32] = []
        for i in 0..<(verts.count - 1) { indices += [UInt32(i), UInt32(i + 1)] }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: verts)], elements: [SCNGeometryElement(indices: indices, primitiveType: .line)])
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = NSColor.systemYellow
        geometry.materials = [m]
        let line = SCNNode(geometry: geometry)
        line.name = "traced"   // hit-tests skip it
        markNode.addChildNode(line)
    }

    /// Where on the ground the pointer is: the scan or map under it, or else flat ground at the height the loop started.
    private func groundSpot(at point: CGPoint) -> SIMD2<Double>? {
        switch target(at: point) {
        case .ground(let s), .zone(_, let s): return s
        default: return groundPoint(at: point, height: markHeight)
        }
    }

    /// Something from the palette was dropped on the yard.
    func drop(_ item: String, at point: CGPoint) -> Bool {
        guard let spot = groundSpot(at: point) else { return false }
        onDrop?(item, spot)
        return true
    }

    // MARK: Clicks

    @objc private func clicked(_ gesture: NSClickGestureRecognizer) {
        hit(at: gesture.location(in: view))
    }

    private enum Target { case bed(Int), plant(Int), water(Int), waterPoint(Int, Int), turnHandle, sizeHandle(Int), zone(Int, SIMD2<Double>),
                          obstacle(Int, SIMD2<Double>), ground(SIMD2<Double>) }

    /// The nearest thing under the pointer that Garden OS drew or scanned. Beds, plants, lines, handles and zones come
    /// first, seen straight through the see-through traced shapes. A traced shape is the answer only when the pointer
    /// is on it and nothing but open ground or the scan (or nothing at all) lies behind.
    private func target(at point: CGPoint) -> Target? {
        let hits = view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue as NSNumber, .ignoreHiddenNodes: true])
        // Of the traced shapes under the pointer, the smallest wins, so a habitat inside the house can be picked.
        let traced = hits.compactMap { h in h.node.name.flatMap { $0.hasPrefix("obs:") ? Int($0.dropFirst(4)) : nil } }
            .filter { config.obstacles.indices.contains($0) }
            .min { config.obstacles[$0].widthM * config.obstacles[$0].lengthM < config.obstacles[$1].widthM * config.obstacles[$1].lengthM }
        let behind = target(in: hits)
        guard let i = traced else { return behind }
        switch behind {
        case .ground(let spot)?: return .obstacle(i, spot)
        case nil: return .obstacle(i, config.obstacles[i].position)
        default: return behind
        }
    }

    private func target(in hits: [SCNHitTestResult]) -> Target? {
        guard let hit = hits.first(where: { $0.node.name != nil && $0.node.name != "traced" && $0.node.name?.hasPrefix("obs:") != true }),
              let name = hit.node.name else { return nil }
        let spot = SIMD2(Double(hit.worldCoordinates.x), -Double(hit.worldCoordinates.z))
        if name.hasPrefix("bed:"), let i = Int(name.dropFirst(4)) { return .bed(i) }
        if name.hasPrefix("plant:"), let i = Int(name.dropFirst(6)) { return .plant(i) }
        if name.hasPrefix("water:"), let i = Int(name.dropFirst(6)) { return .water(i) }
        if name.hasPrefix("wpt:") {
            let parts = name.dropFirst(4).split(separator: ":").compactMap { Int($0) }
            if parts.count == 2 { return .waterPoint(parts[0], parts[1]) }
        }
        if name.hasPrefix("size:"), let k = Int(name.dropFirst(5)) { return .sizeHandle(k) }
        if name == "turn" { return .turnHandle }
        if name.hasPrefix("zone:"), let i = Int(name.dropFirst(5)) { return .zone(i, spot) }
        guard name == "scan" || name == "ground" else { return nil }
        // Low plants and bumps in the scan poke up through a zone's patch. A click on them is still a click on the zone.
        if Double(hit.worldCoordinates.y) < groundHeight(spot) + 0.6, let i = zoneIndex(at: spot) { return .zone(i, spot) }
        return .ground(spot)
    }

    /// The zone drawn at a spot. Where two overlap, the smaller one.
    private func zoneIndex(at p: SIMD2<Double>) -> Int? {
        config.zones.indices.filter { config.zones[$0].rect.contains(p) }.min { config.zones[$0].rect.areaSqM < config.zones[$1].rect.areaSqM }
    }

    private func hit(at point: CGPoint) {
        switch target(at: point) {
        case .bed(let i): onHit?(.bed(i))
        case .plant(let i): onHit?(.plant(i))
        case .obstacle(let i, let spot): onHit?(.obstacle(i, spot))
        case .water(let i), .waterPoint(let i, _): onHit?(.water(i))
        case .turnHandle, .sizeHandle:
            // A click on a handle keeps whatever it belongs to selected.
            switch selectedItem {
            case .bed(let i)?: onHit?(.bed(i))
            case .plant(let i)?: onHit?(.plant(i))
            case .zone(let i)?: onHit?(.zone(i, config.zones[i].position))
            case .obstacle(let i)?: onHit?(.obstacle(i, config.obstacles[i].position))
            default: onHit?(.nothing)
            }
        case .zone(let i, let spot): onHit?(.zone(i, spot))
        case .ground(let spot): onHit?(.ground(spot))
        case nil: onHit?(.nothing)
        }
    }

    // MARK: Dragging beds and zones

    private struct Drag {
        /// Where the press started, in the view.
        let from: CGPoint
        /// The level the pointer is followed across: the ground under the thing being dragged.
        let height: Double
        /// From the pressed spot on the ground to the middle of the thing, so it doesn't jump under the pointer.
        let grab: SIMD2<Double>
        let start: YardMove
        var now: YardMove
        var moved = false
    }

    var isDragging: Bool { drag != nil }

    private func shape(of item: YardItem) -> YardMove? {
        switch item {
        case .bed(let i):
            guard config.beds.indices.contains(i) else { return nil }
            let b = config.beds[i]
            return YardMove(item: item, position: b.position, rotationDeg: b.rotationDeg, widthM: b.widthM, lengthM: b.lengthM)
        case .zone(let i):
            guard config.zones.indices.contains(i) else { return nil }
            let z = config.zones[i]
            return YardMove(item: item, position: z.position, rotationDeg: z.rotationDeg, widthM: z.widthM, lengthM: z.lengthM)
        case .plant(let i):
            guard config.plants.indices.contains(i) else { return nil }
            let p = config.plants[i]
            return YardMove(item: item, position: p.position, rotationDeg: p.rotationDeg, widthM: p.spreadM, lengthM: p.isRun ? p.lengthM : p.spreadM)
        case .waterPoint(let i, let k):
            guard config.waterLines.indices.contains(i), config.waterLines[i].points.indices.contains(k) else { return nil }
            return YardMove(item: item, position: config.waterLines[i].points[k], rotationDeg: 0)
        case .obstacle(let i):
            guard config.obstacles.indices.contains(i) else { return nil }
            let o = config.obstacles[i]
            return YardMove(item: item, position: o.position, rotationDeg: o.isTree ? 0 : o.rotationDeg,
                            widthM: o.isTree ? o.radiusM * 2 : o.widthM, lengthM: o.isTree ? o.radiusM * 2 : o.lengthM)
        }
    }

    private var selectedItem: YardItem? {
        if let i = config.beds.firstIndex(where: \.selected) { return .bed(i) }
        if let i = config.zones.firstIndex(where: \.selected) { return .zone(i) }
        if let i = config.plants.firstIndex(where: \.selected) { return .plant(i) }
        if let i = config.obstacles.firstIndex(where: \.selected) { return .obstacle(i) }
        return nil
    }

    /// What a press at this spot would pick up: any bed, the selected bed's turn handle, or the selected zone.
    /// Zones only move once selected, because they cover a lot of ground you'd otherwise drag to turn the view.
    private func grabbable(at point: CGPoint) -> (item: YardItem, turning: Bool, corner: Int?)? {
        guard config.arranging, !config.aligning else { return nil }
        switch target(at: point) {
        case .bed(let i): return (.bed(i), false, nil)
        case .plant(let i): return (.plant(i), false, nil)
        case .turnHandle: return selectedItem.map { ($0, true, nil) }
        case .sizeHandle(let k): return selectedItem.map { ($0, false, k) }
        case .waterPoint(let i, let k): return config.waterLines.indices.contains(i) && config.waterLines[i].selected ? (.waterPoint(i, k), false, nil) : nil
        case .zone(let i, _): return config.zones.indices.contains(i) && config.zones[i].selected ? (.zone(i), false, nil) : nil
        // Like zones, traced shapes are big: they only move once selected, so dragging across one still turns the view.
        case .obstacle(let i, _): return config.obstacles.indices.contains(i) && config.obstacles[i].selected ? (.obstacle(i), false, nil) : nil
        case .water, .ground, nil: return nil
        }
    }

    /// Starts a drag if the press landed on something that can be moved. Returns false to leave the press to the camera.
    func press(at point: CGPoint) -> Bool {
        guard drag == nil, let (item, turning, corner) = grabbable(at: point), var start = shape(of: item) else { return false }
        start.turning = turning
        start.corner = corner
        let height = groundHeight(start.position)
        guard let ground = groundPoint(at: point, height: height) else { return false }
        drag = Drag(from: point, height: height, grab: start.position - ground, start: start, now: start)
        NSCursor.closedHand.set()
        return true
    }

    func drag(to point: CGPoint) {
        guard var d = drag else { return }
        // A press that barely moves is a click, not a drag.
        if !d.moved {
            guard hypot(point.x - d.from.x, point.y - d.from.y) > 3 else { return }
            d.moved = true
        }
        guard let ground = groundPoint(at: point, height: d.height) else { return }
        if let k = d.start.corner {
            // Resize from a corner: the opposite corner stays put. A round plant just grows or shrinks around its middle.
            let s = d.start
            let round: Bool = {
                if case .plant(let i) = s.item, config.plants.indices.contains(i) { return !config.plants[i].isRun }
                if case .obstacle(let i) = s.item, config.obstacles.indices.contains(i) { return config.obstacles[i].isTree }
                return false
            }()
            if round {
                let r = max(0.15, simd_length(ground - s.position))
                d.now.widthM = r * 2
                d.now.lengthM = r * 2
            } else {
                let ax = Self.axes(s.rotationDeg), sg = Self.cornerSign(k)
                let anchor = s.position - (ax.across * (sg.x * s.widthM / 2) + ax.along * (sg.y * s.lengthM / 2))
                var diag = ground - anchor
                // A fence keeps its thickness: only the pull along its run counts.
                if case .obstacle(let i) = s.item, config.obstacles.indices.contains(i), config.obstacles[i].fixedWidth {
                    diag = ax.along * simd_dot(diag, ax.along) + ax.across * (sg.x * s.widthM)
                }
                d.now.widthM = max(0.15, abs(simd_dot(diag, ax.across)))
                d.now.lengthM = max(0.3, abs(simd_dot(diag, ax.along)))
                d.now.position = anchor + diag / 2
            }
        } else if d.start.turning {
            let toward = ground - d.start.position
            guard simd_length(toward) > 0.2 else { return }
            d.now.rotationDeg = snappedTurn(atan2(toward.x, toward.y) * 180 / .pi)
        } else {
            d.now.position = ground + d.grab
        }
        drag = d
        show(d.now)
        onDrag?(Self.tidy(d.now))
    }

    func release() {
        guard let d = drag else { return }
        drag = nil
        highlightZone(under: nil)
        NSCursor.arrow.set()
        onDrag?(nil)
        if d.moved, d.now != d.start { onMoved?(Self.tidy(d.now)) }
    }

    /// Open hand over anything that can be dragged.
    func hover(at point: CGPoint) {
        guard drag == nil, config.arranging, !config.aligning else { return }
        var over = !view.hitTest(point, options: [.rootNode: bedsNode, .ignoreHiddenNodes: true]).isEmpty
            || !view.hitTest(point, options: [.rootNode: plantsNode, .ignoreHiddenNodes: true]).isEmpty
        if !over, let i = config.zones.firstIndex(where: \.selected), zoneHolders.indices.contains(i) {
            over = !view.hitTest(point, options: [.rootNode: zoneHolders[i]]).isEmpty
        }
        if !over, let i = config.obstacles.firstIndex(where: \.selected), obstacleHolders.indices.contains(i) {
            over = !view.hitTest(point, options: [.rootNode: obstacleHolders[i]]).isEmpty
        }
        if !over, config.waterLines.contains(where: \.selected) {
            over = view.hitTest(point, options: [.rootNode: waterNode]).contains { $0.node.name?.hasPrefix("wpt:") == true }
        }
        (over ? NSCursor.openHand : NSCursor.arrow).set()
    }

    /// Arrow keys slide the selected bed or zone 3 inches (a foot with Shift), the way the arrow points on screen.
    func nudge(right: Double, up: Double, big: Bool) -> Bool {
        guard drag == nil, config.arranging, !config.aligning, let item = selectedItem, var move = shape(of: item),
              let eye = view.pointOfView?.presentation else { return false }
        func flat(_ v: SIMD3<Float>) -> SIMD2<Double> {
            let d = SIMD2(Double(v.x), -Double(v.z)), l = simd_length(d)
            return l > 1e-6 ? d / l : .zero
        }
        // Looking straight down, "ahead" is the top of the picture.
        let ahead = abs(eye.simdWorldFront.y) > 0.999 ? eye.simdWorldUp : eye.simdWorldFront
        move.position += (flat(eye.simdWorldRight) * right + flat(ahead) * up) * (big ? 0.3048 : 0.0762)
        onMoved?(move)
        return true
    }

    /// Whole degrees, clicking into line with the house's walls and with the compass points when within 3° of them.
    private func snappedTurn(_ degrees: Double) -> Double {
        for base in [config.houseDeg, 0].compactMap({ $0 }) {
            let near = base + ((degrees - base) / 90).rounded() * 90
            if abs(degrees - near) <= 3 { return near }
        }
        return degrees.rounded()
    }

    /// A bed looks the same turned half way round, so turns are kept between 0° and 180°.
    private static func tidy(_ move: YardMove) -> YardMove {
        var m = move
        m.rotationDeg = (m.rotationDeg.truncatingRemainder(dividingBy: 180) + 180).truncatingRemainder(dividingBy: 180)
        return m
    }

    /// Moves what's drawn for a bed or zone, without waiting for the garden's records to change.
    private func show(_ move: YardMove) {
        let holder: SCNNode?
        var height = 0.0
        switch move.item {
        case .bed(let i):
            holder = bedHolders.indices.contains(i) ? bedHolders[i] : nil
            height = groundHeight(move.position)
            highlightZone(under: move.position)
        case .zone(let i):
            holder = zoneHolders.indices.contains(i) ? zoneHolders[i] : nil
        case .plant(let i):
            holder = plantHolders.indices.contains(i) ? plantHolders[i] : nil
            height = groundHeight(move.position)
        case .obstacle(let i):
            holder = obstacleHolders.indices.contains(i) ? obstacleHolders[i] : nil
            height = groundHeight(move.position)
        case .waterPoint(let i, let k):
            // Redraw that line with the point where the pointer is.
            guard config.waterLines.indices.contains(i), waterNode.childNodes.indices.contains(i) else { return }
            var pts = config.waterLines[i].points
            guard pts.indices.contains(k) else { return }
            pts[k] = move.position
            let fresh = lineNode(i, points: pts)
            waterNode.replaceChildNode(waterNode.childNodes[i], with: fresh)
            return
        }
        holder?.position = SCNVector3(move.position.x, height, -move.position.y)
        let turns = holder?.childNode(withName: "turns", recursively: false)
        turns?.eulerAngles.y = -move.rotationDeg * .pi / 180
        // While a corner is dragged, stretch what's drawn; the records catch up on release.
        if move.corner != nil, let s = drag?.start, s.widthM > 0, s.lengthM > 0 {
            turns?.scale = SCNVector3(move.widthM / s.widthM, 1, move.lengthM / s.lengthM)
        }
    }

    /// Where the pointer is over level ground at a given height, in meters east and north of home.
    private func groundPoint(at point: CGPoint, height: Double) -> SIMD2<Double>? {
        let near = view.unprojectPoint(SCNVector3(point.x, point.y, 0)), far = view.unprojectPoint(SCNVector3(point.x, point.y, 1))
        let fall = Double(far.y - near.y)
        guard fall < -1e-6 else { return nil }
        let t = (height - Double(near.y)) / fall
        guard t >= 0, t <= 1 else { return nil }
        let x = Double(near.x) + Double(far.x - near.x) * t, z = Double(near.z) + Double(far.z - near.z) * t
        // Near the horizon a small move of the pointer is a long way on the ground; stay around the yard.
        guard hypot(x - Double(center.x), z - Double(center.z)) < Double(reach) * 3 else { return nil }
        return SIMD2(x, -z)
    }

    // MARK: Compass

    nonisolated func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        guard let front = renderer.pointOfView?.presentation.simdWorldFront else { return }
        // Looking straight down, "front" has no compass direction; use the top of the picture instead.
        let flat = abs(front.y) > 0.999 ? renderer.pointOfView!.presentation.simdWorldUp : front
        let heading = Double(atan2(flat.x, -flat.z)) * 180 / .pi
        guard lastHeading.isNaN || abs(heading - lastHeading) > 0.5 else { return }
        lastHeading = heading
        DispatchQueue.main.async { [weak self] in self?.onHeading?(heading) }
    }
}

/// Text tags that float in the 3D view and always face the camera.
enum YardLabel {
    @MainActor static func node(_ text: String, height: CGFloat, fill: NSColor, ink: NSColor) -> SCNNode {
        let font = NSFont.systemFont(ofSize: 40, weight: .semibold)
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: ink])
        let textSize = string.size()
        let size = NSSize(width: ceil(textSize.width) + 36, height: ceil(textSize.height) + 14)
        let image = NSImage(size: size, flipped: false) { rect in
            fill.setFill()
            NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
            string.draw(at: NSPoint(x: 18, y: 7))
            return true
        }
        let plane = SCNPlane(width: height * size.width / size.height, height: height)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.isDoubleSided = true
        m.readsFromDepthBuffer = false
        plane.materials = [m]
        let node = SCNNode(geometry: plane)
        node.constraints = [SCNBillboardConstraint()]
        node.renderingOrder = 100
        node.castsShadow = false
        return node
    }
}

/// Photo handling for scans: shrink the big photos to a size the graphics card is happy with, and
/// brighten ones taken at night so the yard isn't a black blob.
enum ScanTextures {
    /// A brightening curve (gamma below 1) for dark scans, or nil when the photos are bright enough already.
    static func lift(for images: [Data]) -> Double? {
        var total = 0.0, n = 0.0
        for data in images {
            guard let small = thumbnail(data, maxSide: 48), let px = pixels(small) else { continue }
            var i = 0
            while i + 3 < px.bytes.count {
                total += (0.299 * Double(px.bytes[i]) + 0.587 * Double(px.bytes[i + 1]) + 0.114 * Double(px.bytes[i + 2])) / 255
                n += 1; i += 4
            }
        }
        guard n > 0 else { return nil }
        let average = total / n
        guard average > 0.01, average < 0.3 else { return nil }
        return min(1, max(0.45, log(0.36) / log(average)))
    }

    static func image(_ data: Data, lift: Double?) -> CGImage? {
        guard let small = thumbnail(data, maxSide: 2048) else { return nil }
        guard let lift, var px = pixels(small) else { return small }
        let table = (0..<256).map { UInt8(min(255, (pow(Double($0) / 255, lift) * 255).rounded())) }
        px.bytes.withUnsafeMutableBufferPointer { b in
            var i = 0
            while i + 3 < b.count {
                b[i] = table[Int(b[i])]; b[i + 1] = table[Int(b[i + 1])]; b[i + 2] = table[Int(b[i + 2])]
                i += 4
            }
        }
        return px.bytes.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: px.width, height: px.height, bitsPerComponent: 8, bytesPerRow: px.width * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
        }
    }

    private static func thumbnail(_ data: Data, maxSide: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxSide,
                                        kCGImageSourceCreateThumbnailWithTransform: false, kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func pixels(_ image: CGImage) -> (bytes: [UInt8], width: Int, height: Int)? {
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return drawn ? (bytes, w, h) : nil
    }
}
