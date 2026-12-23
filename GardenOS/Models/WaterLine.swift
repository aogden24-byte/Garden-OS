import Foundation
import SwiftData
import CoreLocation
import simd

enum WaterKind: String, CaseIterable, Identifiable, Codable {
    case mister, drip, spray, hose
    var id: String { rawValue }
    var label: String {
        switch self {
        case .mister: "Misters"
        case .drip: "Drip line"
        case .spray: "Sprinkler / spray heads"
        case .hose: "Hose or soaker"
        }
    }
    /// Inches of water put down per hour of running, as a starting guess.
    var typicalRatePerHour: Double {
        switch self {
        case .mister: 0.3
        case .drip: 0.5
        case .spray: 1.2
        case .hose: 1.0
        }
    }
}

/// A run of misters, drip line or sprinklers drawn on the yard, the valve in Home Assistant that turns it on, and how
/// fast it waters. Beds and plants point at the same valve to say they're on it.
@Model
final class WaterLine {
    /// Stable id shared with Home Assistant (assigned on first sync).
    var syncID: String?
    var name: String
    /// The switch or valve in Home Assistant, like "switch.mist_control".
    var valveEntity: String
    var kindRaw: String
    /// The path on the ground, as [[latitude, longitude], …].
    var pointsJSON: String
    var ratePerHour: Double
    var createdAt: Date
    /// When the valve was last run from Garden OS, and for how many minutes. The schedule spaces runs from this.
    var lastRunAt: Date?
    var lastRunMinutes: Double?

    init(name: String, kind: WaterKind, valveEntity: String, points: [CLLocationCoordinate2D], ratePerHour: Double) {
        self.name = name
        self.kindRaw = kind.rawValue
        self.valveEntity = valveEntity
        self.pointsJSON = WaterLine.encode(points)
        self.ratePerHour = ratePerHour
        self.createdAt = .now
    }

    var kind: WaterKind {
        get { WaterKind(rawValue: kindRaw) ?? .drip }
        set { kindRaw = newValue.rawValue }
    }
    var points: [CLLocationCoordinate2D] {
        get {
            guard let d = pointsJSON.data(using: .utf8), let raw = try? JSONDecoder().decode([[Double]].self, from: d) else { return [] }
            return raw.compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
        }
        set { pointsJSON = WaterLine.encode(newValue) }
    }

    private static func encode(_ pts: [CLLocationCoordinate2D]) -> String {
        (try? JSONEncoder().encode(pts.map { [$0.latitude, $0.longitude] })).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    /// Distance in meters from a spot to the nearest part of the line.
    func distance(to p: SIMD2<Double>, frame: LocalFrame) -> Double {
        let pts = points.map { frame.toXY($0) }
        guard let first = pts.first else { return .infinity }
        var best = simd_distance(p, first)
        for (a, b) in zip(pts, pts.dropFirst()) {
            let ab = b - a, ap = p - a
            let t = max(0, min(1, simd_dot(ap, ab) / max(simd_dot(ab, ab), 1e-9)))
            best = min(best, simd_distance(p, a + ab * t))
        }
        return best
    }
}
