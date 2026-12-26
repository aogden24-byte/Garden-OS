import Foundation
import CoreLocation
import SwiftData
import simd

/// A turned rectangle on the ground, in meters east and north of the home point. Beds and sun zones are both one of these.
struct YardRect: Equatable {
    var center: SIMD2<Double>
    var widthM: Double, lengthM: Double
    /// Degrees the long side is turned clockwise from north.
    var rotationDeg: Double

    var areaSqM: Double { widthM * lengthM }

    /// The inverse of `LocalFrame.rectangle`.
    func contains(_ p: SIMD2<Double>) -> Bool {
        let d = p - center, r = rotationDeg * .pi / 180
        let x = d.x * cos(r) - d.y * sin(r), y = d.x * sin(r) + d.y * cos(r)
        return abs(x) <= widthM / 2 && abs(y) <= lengthM / 2
    }

    /// How far a ray from `p` travels (meters) before it leaves the rectangle. 0 when `p` is outside it.
    func exitDistance(from p: SIMD2<Double>, dir: SIMD2<Double>) -> Double {
        guard contains(p) else { return 0 }
        let d = p - center, r = rotationDeg * .pi / 180
        let o = SIMD2(d.x * cos(r) - d.y * sin(r), d.x * sin(r) + d.y * cos(r))
        let v = SIMD2(dir.x * cos(r) - dir.y * sin(r), dir.x * sin(r) + dir.y * cos(r))
        var out = Double.infinity
        for (oi, vi, h) in [(o.x, v.x, widthM / 2), (o.y, v.y, lengthM / 2)] where abs(vi) > 1e-9 {
            out = min(out, ((vi > 0 ? h : -h) - oi) / vi)
        }
        return out.isFinite ? max(0, out) : 0
    }

    var corners: [SIMD2<Double>] {
        let r = rotationDeg * .pi / 180, hw = widthM / 2, hl = lengthM / 2
        return [(-hw, hl), (hw, hl), (hw, -hl), (-hw, -hl)].map { (x, y) in
            center + SIMD2(x * cos(r) + y * sin(r), -x * sin(r) + y * cos(r))
        }
    }

    /// Clear ground between two rectangles in meters, or 0 when they touch or overlap.
    func gap(to other: YardRect) -> Double {
        let a = corners, b = other.corners
        if a.contains(where: other.contains) || b.contains(where: contains) || contains(other.center) || other.contains(center) { return 0 }
        func distance(_ p: SIMD2<Double>, _ s: SIMD2<Double>, _ e: SIMD2<Double>) -> Double {
            let v = e - s, l = simd_length_squared(v)
            let t = l > 0 ? min(1, max(0, simd_dot(p - s, v) / l)) : 0
            return simd_distance(p, s + v * t)
        }
        var best = Double.infinity
        for i in 0..<4 {
            for j in 0..<4 {
                best = min(best, distance(a[i], b[j], b[(j + 1) % 4]), distance(b[j], a[i], a[(i + 1) % 4]))
            }
        }
        return best
    }
}

/// Where a measured sun zone sits in the yard.
struct ZoneFootprint: Equatable {
    var latitude: Double, longitude: Double
    var widthFt: Double, lengthFt: Double
    var rotationDeg: Double
}

extension SunZone {
    var footprint: ZoneFootprint? {
        get {
            guard let latitude, let longitude, let widthFt, let lengthFt else { return nil }
            return ZoneFootprint(latitude: latitude, longitude: longitude, widthFt: widthFt, lengthFt: lengthFt, rotationDeg: rotationDeg ?? 0)
        }
        set {
            latitude = newValue?.latitude; longitude = newValue?.longitude
            widthFt = newValue?.widthFt; lengthFt = newValue?.lengthFt; rotationDeg = newValue?.rotationDeg
        }
    }

    /// "2.5 h of sun a day this month (8:45–11:15)", or that nothing is measured for the month yet.
    func sunThisMonth(_ now: Date = .now) -> String {
        let m = Calendar.current.component(.month, from: now)
        guard let h = hours(month: m) else { return "no sun hours on record for \(Calendar.current.monthSymbols[m - 1]) yet" }
        return "\(h.formatted(.number.precision(.fractionLength(0...1)))) h of sun a day this month" + (window(month: m).map { " (\($0))" } ?? "")
    }
}

/// Keeps beds and measured sun zones in step: a bed takes on the zone it sits in.
enum ZonePlacement {
    static func rect(_ f: ZoneFootprint, frame: LocalFrame) -> YardRect {
        YardRect(center: frame.toXY(.init(latitude: f.latitude, longitude: f.longitude)), widthM: f.widthFt * 0.3048, lengthM: f.lengthFt * 0.3048,
                 rotationDeg: f.rotationDeg)
    }

    static func rect(_ bed: GardenBed, frame: LocalFrame) -> YardRect {
        YardRect(center: frame.toXY(bed.coordinate), widthM: bed.widthFt * 0.3048, lengthM: bed.lengthFt * 0.3048, rotationDeg: bed.rotationDeg)
    }

    /// The placed zone a spot falls in. Where two zones overlap, the smaller one wins.
    static func zone(at p: SIMD2<Double>, zones: [SunZone], frame: LocalFrame) -> SunZone? {
        zones.compactMap { z in z.footprint.map { (z, rect($0, frame: frame)) } }
            .filter { $0.1.contains(p) }
            .min { $0.1.areaSqM < $1.1.areaSqM }?.0
    }

    /// The zone a bed should be linked to once its middle is at `p`. Outside every placed zone, a bed drops a link
    /// to a placed zone (it has left it) but keeps one to a zone with no place in the yard (that link was made by hand).
    static func zone(for bed: GardenBed, at p: SIMD2<Double>, zones: [SunZone], frame: LocalFrame) -> SunZone? {
        if let z = zone(at: p, zones: zones, frame: frame) { return z }
        return bed.sunZone?.footprint == nil ? bed.sunZone : nil
    }

    /// Links a bed to the zone it sits in. Returns true if the link changed.
    @discardableResult
    static func assign(_ bed: GardenBed, zones: [SunZone], frame: LocalFrame) -> Bool {
        let z = zone(for: bed, at: frame.toXY(bed.coordinate), zones: zones, frame: frame)
        guard z !== bed.sunZone else { return false }
        bed.sunZone = z
        return true
    }

    /// After a zone is moved or resized: beds now inside it join it, and its beds now outside it are linked afresh.
    static func refit(_ zone: SunZone, beds: [GardenBed], zones: [SunZone], frame: LocalFrame) {
        for bed in beds {
            let here = self.zone(at: frame.toXY(bed.coordinate), zones: zones, frame: frame)
            if here === zone || bed.sunZone === zone { bed.sunZone = here }
        }
    }

    /// Gives the side-yard zones that ship with Garden OS their place in the yard, the first time they're found without one.
    /// The traced house is only a rough box, so when there's a lined-up scan the zones start at the wall the scan shows.
    static func placeSeededZones(_ context: ModelContext) {
        let zones = (try? context.fetch(FetchDescriptor<SunZone>())) ?? []
        let missing = zones.filter { $0.footprint == nil && $0.area == SunZoneSeed.area }
        guard !missing.isEmpty else { return }
        let house = ((try? context.fetch(FetchDescriptor<Obstruction>())) ?? []).first { $0.kind == .building && $0.name.hasPrefix("House") }
        let p = GardenProfile.current
        let wall = ScanShade.current.flatMap {
            scannedWallFt(center: Home.frame.toXY(house?.coordinate ?? Home.coordinate), bearing: house?.rotationDeg ?? p.neBearing,
                          expectedFt: (house?.lengthFt ?? p.houseFrontageFt) / 2, depthFt: house?.widthFt ?? p.houseDepthFt, shade: $0)
        }
        let spots = SunZoneSeed.footprints(house: house, profile: p, wallFt: wall)
        for z in missing { z.footprint = spots[z.name] }
        assignAll(context)
        try? context.save()
    }

    /// Links every bed that sits inside a placed zone and has no zone yet.
    static func assignAll(_ context: ModelContext) {
        let zones = (try? context.fetch(FetchDescriptor<SunZone>())) ?? []
        for bed in (try? context.fetch(FetchDescriptor<GardenBed>())) ?? [] where bed.sunZone == nil { assign(bed, zones: zones, frame: Home.frame) }
    }

    /// How far the house's scanned wall is from the middle of the house, in feet, looking along `bearing`.
    /// Walks outward from inside the house on several lines and takes the typical place a wall first shows up.
    static func scannedWallFt(center: SIMD2<Double>, bearing: Double, expectedFt: Double, depthFt: Double, shade: ScanShade) -> Double? {
        let b = bearing * .pi / 180
        let out = SIMD2(sin(b), cos(b)), along = SIMD2(cos(b), -sin(b))
        var found: [Double] = []
        for k in -4...4 {
            let start = center + along * (Double(k) / 4 * 0.35 * depthFt * 0.3048)
            var d = (expectedFt - 10) * 0.3048
            while d <= (expectedFt + 10) * 0.3048 {
                if shade.hasWall(at: start + out * d) { found.append(d / 0.3048); break }
                d += 0.1
            }
        }
        guard found.count >= 5 else { return nil }
        return found.sorted()[found.count / 2]
    }
}
