import Foundation
import CoreLocation

/// Local flat-earth projection in meters around an origin. Accurate to well under 1 m across a yard.
struct LocalFrame {
    let origin: CLLocationCoordinate2D
    private var mPerDegLat: Double { 111_132.954 - 559.822 * cos(2 * origin.latitude * .pi / 180) }
    private var mPerDegLon: Double { 111_412.84 * cos(origin.latitude * .pi / 180) }

    func toXY(_ c: CLLocationCoordinate2D) -> SIMD2<Double> {
        SIMD2((c.longitude - origin.longitude) * mPerDegLon, (c.latitude - origin.latitude) * mPerDegLat)
    }
    func toCoord(_ p: SIMD2<Double>) -> CLLocationCoordinate2D {
        .init(latitude: origin.latitude + p.y / mPerDegLat, longitude: origin.longitude + p.x / mPerDegLon)
    }
    /// Corners of a rotated rectangle (feet), clockwise from north-west.
    func rectangle(center: CLLocationCoordinate2D, widthFt: Double, lengthFt: Double, rotationDeg: Double) -> [CLLocationCoordinate2D] {
        let c = toXY(center)
        let hw = widthFt * 0.3048 / 2, hl = lengthFt * 0.3048 / 2
        let r = rotationDeg * .pi / 180
        return [(-hw, hl), (hw, hl), (hw, -hl), (-hw, -hl)].map { (x, y) in
            let rx = x * cos(r) + y * sin(r)
            let ry = -x * sin(r) + y * cos(r)
            return toCoord(c + SIMD2(rx, ry))
        }
    }
}

struct SunPosition {
    let azimuth: Double   // degrees clockwise from true north
    let elevation: Double // degrees above horizon
}

enum SolarCalculator {
    static let tz = TimeZone(identifier: "America/New_York")!

    /// NOAA solar position algorithm (Meeus-based). Accurate to about 0.01°.
    static func position(at date: Date, latitude: Double, longitude: Double) -> SunPosition {
        let rad = Double.pi / 180
        let jd = date.timeIntervalSince1970 / 86400 + 2440587.5
        let t = (jd - 2451545) / 36525
        let l0 = (280.46646 + t * (36000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360)
        let m = 357.52911 + t * (35999.05029 - 0.0001537 * t)
        let e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let c = sin(m * rad) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(2 * m * rad) * (0.019993 - 0.000101 * t) + sin(3 * m * rad) * 0.000289
        let omega = 125.04 - 1934.136 * t
        let lambda = l0 + c - 0.00569 - 0.00478 * sin(omega * rad)
        let eps0 = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
        let eps = eps0 + 0.00256 * cos(omega * rad)
        let decl = asin(sin(eps * rad) * sin(lambda * rad))
        let y = pow(tan(eps * rad / 2), 2)
        let eqTime = 4 / rad * (y * sin(2 * l0 * rad) - 2 * e * sin(m * rad)
            + 4 * e * y * sin(m * rad) * cos(2 * l0 * rad)
            - 0.5 * y * y * sin(4 * l0 * rad) - 1.25 * e * e * sin(2 * m * rad))
        let utcMinutes = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 86400) / 60
        var tst = (utcMinutes + eqTime + 4 * longitude).truncatingRemainder(dividingBy: 1440)
        if tst < 0 { tst += 1440 }
        var ha = tst / 4 - 180
        if ha < -180 { ha += 360 }
        let latR = latitude * rad
        let cosZ = sin(latR) * sin(decl) + cos(latR) * cos(decl) * cos(ha * rad)
        let zenith = acos(min(1, max(-1, cosZ)))
        let elevation = 90 - zenith / rad
        let denom = cos(latR) * sin(zenith)
        var az: Double
        if abs(denom) < 1e-9 {
            az = latitude > 0 ? 180 : 0
        } else {
            let a = acos(min(1, max(-1, (sin(latR) * cos(zenith) - sin(decl)) / denom))) / rad
            az = ha > 0 ? (a + 180).truncatingRemainder(dividingBy: 360) : (540 - a).truncatingRemainder(dividingBy: 360)
        }
        return SunPosition(azimuth: az, elevation: elevation)
    }

    static func startOfLocalDay(_ date: Date) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal.startOfDay(for: date)
    }

    /// Sun samples across a local day at `stepMinutes`, only while the sun is up.
    private static let cacheLock = NSLock()
    private static var sampleCache: [String: [(Date, SunPosition)]] = [:]

    static func daySamples(date: Date, latitude: Double, longitude: Double, stepMinutes: Double = 10, minElevation: Double = 0) -> [(Date, SunPosition)] {
        let start = startOfLocalDay(date)
        let key = "\(start.timeIntervalSince1970)|\(latitude)|\(longitude)|\(stepMinutes)|\(minElevation)"
        cacheLock.lock()
        if let hit = sampleCache[key] { cacheLock.unlock(); return hit }
        cacheLock.unlock()
        let out = computeSamples(start: start, latitude: latitude, longitude: longitude, stepMinutes: stepMinutes, minElevation: minElevation)
        cacheLock.lock()
        if sampleCache.count > 400 { sampleCache.removeAll() }
        sampleCache[key] = out
        cacheLock.unlock()
        return out
    }

    private static func computeSamples(start: Date, latitude: Double, longitude: Double, stepMinutes: Double, minElevation: Double) -> [(Date, SunPosition)] {
        var out: [(Date, SunPosition)] = []
        var t = 0.0
        while t < 1440 {
            let d = start.addingTimeInterval(t * 60)
            let p = position(at: d, latitude: latitude, longitude: longitude)
            if p.elevation > minElevation { out.append((d, p)) }
            t += stepMinutes
        }
        return out
    }

    struct DaySummary {
        let sunrise: Date?
        let sunset: Date?
        let solarNoon: Date?
        let maxElevation: Double
        var daylightHours: Double {
            guard let r = sunrise, let s = sunset else { return 0 }
            return s.timeIntervalSince(r) / 3600
        }
    }

    static func summary(date: Date, latitude: Double, longitude: Double) -> DaySummary {
        // -0.833° accounts for refraction and the solar disk (standard sunrise/sunset definition).
        let s = daySamples(date: date, latitude: latitude, longitude: longitude, stepMinutes: 1, minElevation: -0.833)
        let noon = s.max { $0.1.elevation < $1.1.elevation }
        return DaySummary(sunrise: s.first?.0, sunset: s.last?.0, solarNoon: noon?.0, maxElevation: noon?.1.elevation ?? 0)
    }
}

// MARK: - Shade model

/// Geometry snapshot of an obstruction, decoupled from SwiftData so it can run off the main thread.
struct ShadeCaster: Sendable {
    enum Shape: Sendable { case circle(radius: Double), rect(halfW: Double, halfL: Double, rotation: Double) }
    let center: SIMD2<Double>  // meters in LocalFrame
    let height: Double         // meters
    let shape: Shape
    let kind: ObstructionKind

    init(_ o: Obstruction, frame: LocalFrame) {
        center = frame.toXY(o.coordinate)
        height = o.heightFt * 0.3048
        kind = o.kind
        if o.kind.isRectangular {
            shape = .rect(halfW: o.widthFt * 0.3048 / 2, halfL: o.lengthFt * 0.3048 / 2, rotation: o.rotationDeg * .pi / 180)
        } else {
            shape = .circle(radius: o.radiusFt * 0.3048)
        }
    }

    var cacheKey: String {
        switch shape {
        case .circle(let r): "\(center.x),\(center.y),\(height),c\(r),\(kind.rawValue)"
        case .rect(let w, let l, let rot): "\(center.x),\(center.y),\(height),r\(w),\(l),\(rot),\(kind.rawValue)"
        }
    }

    /// Horizontal distance along the ray (from p toward the sun) at which it first meets the footprint, or nil.
    func hitDistance(from p: SIMD2<Double>, dir: SIMD2<Double>) -> Double? {
        let o = p - center
        switch shape {
        case .circle(let r):
            let b = (o * dir).sum()
            let c = (o * o).sum() - r * r
            if c <= 0 { return 0 }
            let disc = b * b - c
            if disc < 0 { return nil }
            let t = -b - disc.squareRoot()
            return t >= 0 ? t : nil
        case .rect(let hw, let hl, let rot):
            // Rotate into the rectangle's frame (inverse of LocalFrame.rectangle rotation).
            let lo = SIMD2(o.x * cos(rot) - o.y * sin(rot), o.x * sin(rot) + o.y * cos(rot))
            let ld = SIMD2(dir.x * cos(rot) - dir.y * sin(rot), dir.x * sin(rot) + dir.y * cos(rot))
            var tmin = -Double.infinity, tmax = Double.infinity
            for (oi, di, h) in [(lo.x, ld.x, hw), (lo.y, ld.y, hl)] {
                if abs(di) < 1e-12 {
                    if abs(oi) > h { return nil }
                } else {
                    var t1 = (-h - oi) / di, t2 = (h - oi) / di
                    if t1 > t2 { swap(&t1, &t2) }
                    tmin = max(tmin, t1); tmax = min(tmax, t2)
                }
            }
            if tmax < max(tmin, 0) { return nil }
            return max(tmin, 0)
        }
    }

    func shadeFraction(at p: SIMD2<Double>, sun: SunPosition, month: Int) -> Double {
        let az = sun.azimuth * .pi / 180
        let dir = SIMD2(sin(az), cos(az))
        guard let s = hitDistance(from: p, dir: dir) else { return 0 }
        if s == 0 { return kind.opacity(month: month) }
        let blockAngle = atan2(height, s) * 180 / .pi
        return sun.elevation < blockAngle ? kind.opacity(month: month) : 0
    }
}

enum SunExposure {
    /// Below about 5° the sun gives negligible growing light through Florida haze.
    static let minUsefulElevation = 5.0

    /// Effective hours of direct sun at a point on one date.
    /// `own` is the outline of the bed the point is in: whatever the scan shows inside it (its crops, its frame) is not counted as shade on it.
    static func directSunHours(at p: SIMD2<Double>, samples: [(Date, SunPosition)], casters: [ShadeCaster], month: Int, stepMinutes: Double = 10, own: YardRect? = nil) -> Double {
        var minutes = 0.0
        // The 3D scan of the yard, when there is one, blocks sun the same way traced trees and buildings do.
        let scan = ScanShade.current
        for (_, sun) in samples where sun.elevation > minUsefulElevation {
            var light = 1.0
            for c in casters {
                light *= 1 - c.shadeFraction(at: p, sun: sun, month: month)
                if light <= 0.01 { break }
            }
            if light > 0.01, let scan {
                var start = 0.5
                if let own {
                    let az = sun.azimuth * .pi / 180
                    start = max(start, own.exitDistance(from: p, dir: SIMD2(sin(az), cos(az))) + 0.2)
                }
                if scan.blocks(p, sun: sun, from: start) { light = 0 }
            }
            minutes += stepMinutes * light
        }
        return minutes / 60
    }

    /// Representative dates for a planning period.
    enum Period: Hashable, Identifiable, Sendable {
        case today, coolSeason, springSeason, summer, winterSolstice, summerSolstice
        case month(Int)

        static let allCases: [Period] = [.today, .coolSeason, .springSeason, .summer, .winterSolstice, .summerSolstice]
            + (1...12).map { .month($0) }

        var rawValue: String {
            switch self {
            case .today: "Today"
            case .coolSeason: "Cool season (Oct–Mar)"
            case .springSeason: "Spring season (Feb–May)"
            case .summer: "Summer (Jun–Sep)"
            case .winterSolstice: "Winter solstice"
            case .summerSolstice: "Summer solstice"
            case .month(let m): Calendar.current.monthSymbols[(m - 1) % 12]
            }
        }
        var id: String { rawValue }

        func dates(year: Int) -> [Date] {
            let cal = Calendar.current
            func d(_ m: Int, _ day: Int = 15) -> Date { cal.date(from: DateComponents(year: year, month: m, day: day))! }
            switch self {
            case .today: return [.now]
            case .coolSeason: return [10, 11, 12, 1, 2, 3].map { d($0) }
            case .springSeason: return [2, 3, 4, 5].map { d($0) }
            case .summer: return [6, 7, 8, 9].map { d($0) }
            case .winterSolstice: return [d(12, 21)]
            case .summerSolstice: return [d(6, 21)]
            case .month(let m): return [d(m)]
            }
        }
    }

    static func averageSunHours(at p: SIMD2<Double>, period: Period, latitude: Double, longitude: Double, casters: [ShadeCaster], own: YardRect? = nil) -> Double {
        let dates = period.dates(year: Calendar.current.component(.year, from: .now))
        let total = dates.reduce(0.0) { acc, d in
            let samples = SolarCalculator.daySamples(date: d, latitude: latitude, longitude: longitude)
            return acc + directSunHours(at: p, samples: samples, casters: casters, month: Calendar.current.component(.month, from: d), own: own)
        }
        return total / Double(max(dates.count, 1))
    }

    private static let bedCacheLock = NSLock()
    private static var bedCache: [String: Double] = [:]

    /// Bed sun hours: average of the center and four corners. Memoized on geometry, since views ask repeatedly.
    static func bedSunHours(_ bed: GardenBed, frame: LocalFrame, period: Period, casters: [ShadeCaster]) -> Double {
        let key = "\(bed.latitude)|\(bed.longitude)|\(bed.widthFt)|\(bed.lengthFt)|\(bed.rotationDeg)|\(period.rawValue)|\(frame.origin.latitude)|\(Calendar.current.startOfDay(for: .now).timeIntervalSince1970)|"
            + casters.map(\.cacheKey).joined(separator: ";") + (ScanShade.current?.id ?? "")
        bedCacheLock.lock()
        if let hit = bedCache[key] { bedCacheLock.unlock(); return hit }
        bedCacheLock.unlock()
        let v = computeBedSunHours(bed, frame: frame, period: period, casters: casters)
        bedCacheLock.lock()
        if bedCache.count > 2000 { bedCache.removeAll() }
        bedCache[key] = v
        bedCacheLock.unlock()
        return v
    }

    private static func computeBedSunHours(_ bed: GardenBed, frame: LocalFrame, period: Period, casters: [ShadeCaster]) -> Double {
        let corners = frame.rectangle(center: bed.coordinate, widthFt: bed.widthFt * 0.8, lengthFt: bed.lengthFt * 0.8, rotationDeg: bed.rotationDeg)
        let pts = ([bed.coordinate] + corners).map(frame.toXY)
        let lat = frame.origin.latitude, lon = frame.origin.longitude
        let own = ZonePlacement.rect(bed, frame: frame)
        return pts.map { averageSunHours(at: $0, period: period, latitude: lat, longitude: lon, casters: casters, own: own) }.reduce(0, +) / Double(pts.count)
    }

    static func label(hours: Double) -> String {
        switch hours {
        case ..<3: "Full shade"
        case ..<6: "Part shade"
        case ..<8: "Full sun"
        default: "Full sun+"
        }
    }
}
