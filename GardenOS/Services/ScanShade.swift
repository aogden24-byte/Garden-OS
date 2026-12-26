import Foundation
import simd

/// Where a scan sits on the map. A scan has its own zero point and no idea which way is north,
/// so it has to be turned and slid until it matches the satellite photo.
struct ScanAlignment: Codable, Equatable, Sendable {
    /// Degrees the scan is turned clockwise, seen from above.
    var turnDeg: Double = 0
    /// Where the scan's own zero point sits, in meters east and north of the home point.
    var eastM: Double = 0
    var northM: Double = 0
    /// False until someone has lined the scan up; shade from it is only trusted after that.
    var linedUp: Bool = false

    /// Map position (meters east, north of home) to the scan's own flat coordinates (x, z).
    func toScan(_ p: SIMD2<Double>) -> SIMD2<Double> {
        let t = turnDeg * .pi / 180
        let x = p.x - eastM, z = -p.y + northM
        return SIMD2(x * cos(t) + z * sin(t), -x * sin(t) + z * cos(t))
    }

    /// The scan's own flat coordinates (x, z) to a map position (meters east, north of home).
    func toMap(_ s: SIMD2<Double>) -> SIMD2<Double> {
        let t = turnDeg * .pi / 180
        let x = s.x * cos(t) - s.y * sin(t), z = s.x * sin(t) + s.y * cos(t)
        return SIMD2(x + eastM, -z + northM)
    }

    /// A compass direction (unit vector east, north) in the scan's own flat coordinates.
    func directionToScan(_ d: SIMD2<Double>) -> SIMD2<Double> {
        let t = turnDeg * .pi / 180
        let x = d.x, z = -d.y
        return SIMD2(x * cos(t) + z * sin(t), -x * sin(t) + z * cos(t))
    }
}

/// The scan cut into small blocks (20 cm square, about 12 cm tall), each marked filled or empty.
/// Asking "is the sun blocked from here?" is then a walk through the blocks toward the sun.
struct ScanShadeGrid: Sendable {
    static let cell = 0.2
    let slab: Double
    let minX: Double, minZ: Double, minY: Double, maxY: Double
    let nx: Int, nz: Int
    /// One 64-bit column per square; bit k set means the block k slabs above `minY` has something in it.
    let columns: [UInt64]
    /// Typical ground level in the scan's own heights.
    let groundY: Double
    /// Lowest ground anywhere in the scan.
    let lowestY: Double

    init(mesh: ScanMesh) {
        let cell = Self.cell
        minX = Double(mesh.min.x) - cell; minZ = Double(mesh.min.z) - cell
        minY = Double(mesh.min.y); maxY = Double(mesh.max.y)
        nx = Int((Double(mesh.size.x) + 2 * cell) / cell) + 1
        nz = Int((Double(mesh.size.z) + 2 * cell) / cell) + 1
        slab = Swift.max(0.125, (maxY - minY) / 63.5)
        var cols = [UInt64](repeating: 0, count: nx * nz)
        let fx = Float(minX), fz = Float(minZ), fy = Float(minY), inv = Float(1 / cell), invSlab = Float(1 / slab)
        let nx = self.nx, nz = self.nz
        cols.withUnsafeMutableBufferPointer { out in
            for part in mesh.parts {
                var t = 0
                while t + 2 < part.indices.count {
                    let a = part.positions[Int(part.indices[t])], b = part.positions[Int(part.indices[t + 1])], c = part.positions[Int(part.indices[t + 2])]
                    t += 3
                    // Sample the triangle finely enough that no block it passes through is missed.
                    let longest = Swift.max(simd_distance(a, b), simd_distance(b, c), simd_distance(a, c))
                    guard longest.isFinite else { continue }
                    let n = Swift.min(400, Swift.max(1, Int((longest * inv * 2).rounded(.up))))
                    for i in 0...n {
                        for j in 0...(n - i) {
                            let u = Float(i) / Float(n), v = Float(j) / Float(n)
                            let p = a * (1 - u - v) + b * u + c * v
                            let ix = Int((p.x - fx) * inv), iz = Int((p.z - fz) * inv)
                            guard ix >= 0, ix < nx, iz >= 0, iz < nz else { continue }
                            let k = Swift.min(63, Swift.max(0, Int((p.y - fy) * invSlab)))
                            out[iz * nx + ix] |= 1 << UInt64(k)
                        }
                    }
                }
            }
        }
        columns = cols
        // The lowest filled run in each square is ground (or the bottom of something standing on it). A solid model
        // draws the ground as a slab a few blocks thick, so ground is the top of that run, not its bottom.
        let tops = cols.filter { $0 != 0 }.map { Double(Self.groundBlock($0)) }.sorted()
        if tops.isEmpty {
            groundY = minY; lowestY = minY
        } else {
            groundY = minY + tops[tops.count / 2] * slab
            lowestY = minY + (tops[tops.count / 50] - 1) * slab
        }
    }

    /// The first empty block above a column's lowest filled run, when that run is short (half a meter or less):
    /// the top of the ground. Anything taller standing there (a wall, a tree) counts from its bottom block instead.
    private static func groundBlock(_ c: UInt64) -> Int {
        let bottom = c.trailingZeroBitCount
        var k = bottom
        while k < 64, c & (1 << UInt64(k)) != 0 {
            k += 1
            if k - bottom > 4 { return bottom + 1 }
        }
        return k
    }

    private func column(_ x: Double, _ z: Double) -> UInt64 {
        let ix = Int((x - minX) / Self.cell), iz = Int((z - minZ) / Self.cell)
        guard x >= minX, z >= minZ, ix < nx, iz < nz else { return 0 }
        return columns[iz * nx + ix]
    }

    /// Height of the ground at a spot in the scan, or nil where the scan has nothing.
    func ground(_ x: Double, _ z: Double) -> Double? {
        var top = 64
        for dz in -1...1 {
            for dx in -1...1 {
                let c = column(x + Double(dx) * Self.cell, z + Double(dz) * Self.cell)
                if c != 0 { top = Swift.min(top, Self.groundBlock(c)) }
            }
        }
        return top == 64 ? nil : minY + Double(top) * slab
    }

    /// Whether the scan has anything at a spot between two heights above typical ground. Walls and fences do;
    /// open ground and roof overhangs don't.
    func hasSurface(_ x: Double, _ z: Double, from low: Double, to high: Double) -> Bool {
        let lo = Swift.max(0, Int((groundY + low - minY) / slab)), hi = Swift.min(63, Int((groundY + high - minY) / slab))
        guard hi >= lo else { return false }
        let mask: UInt64 = (hi >= 63 ? ~0 : (1 << UInt64(hi + 1)) - 1) & ~((1 << UInt64(lo)) - 1)
        return column(x, z) & mask != 0
    }

    /// Whether anything in the scan stands between a spot and the sun.
    /// `dir` is the flat direction toward the sun in the scan's coordinates; `rise` is height gained per meter traveled.
    func blocked(x: Double, z: Double, dir: SIMD2<Double>, rise: Double, above: Double = 0.3, from start: Double = 0.5) -> Bool {
        hit(x: x, z: z, dir: dir, rise: rise, above: above, from: start) != nil
    }

    /// The first thing in the scan between a spot and the sun: how far away it is and how high above the spot's ground, in meters.
    /// Up to `start` meters along the ray the spot is still inside its own bed: there, low things (its crops, its frame)
    /// don't count as shade on it. Anything standing 1.5 m or taller there (a fence, a wall, a tree) still does.
    func hit(x: Double, z: Double, dir: SIMD2<Double>, rise: Double, above: Double = 0.3, from start: Double = 0.5) -> (distance: Double, height: Double)? {
        let y0 = (ground(x, z) ?? groundY) + above
        // Only the stretch of the ray that is over the scan matters.
        var t0 = 0.5, t1 = rise > 1e-6 ? (maxY - y0) / rise : 200.0
        for (o, d, lo, hi) in [(x, dir.x, minX, minX + Double(nx) * Self.cell), (z, dir.y, minZ, minZ + Double(nz) * Self.cell)] {
            if abs(d) < 1e-9 {
                if o < lo || o > hi { return nil }
            } else {
                let a = (lo - o) / d, b = (hi - o) / d
                t0 = Swift.max(t0, Swift.min(a, b)); t1 = Swift.min(t1, Swift.max(a, b))
            }
        }
        guard t1 > t0 else { return nil }
        let step = Self.cell / 2
        let tallFrom = Swift.max(0, Swift.min(63, Int((y0 - above + 1.5 - minY) / slab)))
        let tall: UInt64 = ~((1 << UInt64(tallFrom)) - 1)
        var t = t0
        var previous = Int((y0 + (t - step) * rise - minY) / slab)
        while t <= t1 {
            let k = Int((y0 + t * rise - minY) / slab)
            if k > 63 { return nil }
            var c = column(x + dir.x * t, z + dir.y * t)
            if t < start, c & tall == 0 { c = 0 }
            if c != 0 {
                // Every block the ray climbed through since the last step.
                let lo = Swift.max(0, Swift.min(previous, k)), hi = Swift.max(0, k)
                let mask: UInt64 = (hi >= 63 ? ~0 : (1 << UInt64(hi + 1)) - 1) & ~((1 << UInt64(lo)) - 1)
                if c & mask != 0 { return (t, y0 + t * rise - (y0 - above)) }
            }
            previous = k
            t += step
        }
        return nil
    }
}

/// The scan that shade is currently worked out from, readable from any thread.
struct ScanShade: Sendable {
    let grid: ScanShadeGrid
    let alignment: ScanAlignment
    /// Changes whenever the scan or its position on the map changes, so cached sun hours are thrown out.
    let id: String

    /// Whether the scan blocks the sun at a spot (meters east, north of home).
    func blocks(_ p: SIMD2<Double>, sun: SunPosition, from start: Double = 0.5) -> Bool {
        let s = alignment.toScan(p)
        let az = sun.azimuth * .pi / 180
        let d = alignment.directionToScan(SIMD2(sin(az), cos(az)))
        return grid.blocked(x: s.x, z: s.y, dir: d, rise: tan(sun.elevation * .pi / 180), from: start)
    }

    /// What in the scan stands between a spot and the sun, if anything: distance and height above the spot's ground, in meters.
    func blocker(_ p: SIMD2<Double>, sun: SunPosition, from start: Double = 0.5) -> (distance: Double, height: Double)? {
        let s = alignment.toScan(p)
        let az = sun.azimuth * .pi / 180
        let d = alignment.directionToScan(SIMD2(sin(az), cos(az)))
        return grid.hit(x: s.x, z: s.y, dir: d, rise: tan(sun.elevation * .pi / 180), from: start)
    }

    /// Ground height at a spot, in meters above the scan's typical ground. Nil where the scan has nothing.
    func groundHeight(at p: SIMD2<Double>) -> Double? {
        let s = alignment.toScan(p)
        return grid.ground(s.x, s.y).map { $0 - grid.groundY }
    }

    /// Whether something stands at waist-to-head height at a spot (meters east, north of home): a wall, a fence, a hedge.
    func hasWall(at p: SIMD2<Double>) -> Bool {
        let s = alignment.toScan(p)
        return grid.hasSurface(s.x, s.y, from: 0.6, to: 1.6)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var stored: ScanShade?

    static var current: ScanShade? {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}
