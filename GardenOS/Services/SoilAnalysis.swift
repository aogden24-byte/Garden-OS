import Foundation

enum TextureClass: String {
    case sand = "Sand", loamySand = "Loamy sand", sandyLoam = "Sandy loam", loam = "Loam", siltLoam = "Silt loam"
    case sandyClayLoam = "Sandy clay loam", clayLoam = "Clay loam", clay = "Clay"
}

struct BlendComponent: Identifiable {
    let id = UUID()
    var profile: SoilProfile
    var parts: Double
}

struct BlendResult {
    let sand, silt, clay, om, pH: Double
    var texture: TextureClass { SoilAnalysis.textureClass(sand: sand, silt: silt, clay: clay) }
}

enum SoilAnalysis {
    /// Simplified USDA texture triangle.
    static func textureClass(sand: Double, silt: Double, clay: Double) -> TextureClass {
        let total = max(sand + silt + clay, 1)
        let sa = sand / total * 100, si = silt / total * 100, cl = clay / total * 100
        if cl >= 40 { return .clay }
        if cl >= 27 { return sa > 45 ? .sandyClayLoam : .clayLoam }
        if cl >= 20 && sa > 45 { return .sandyClayLoam }
        if si + 1.5 * cl < 15 { return .sand }
        if si + 2 * cl < 30 { return .loamySand }
        if sa > 52 || (cl < 7 && si < 50) { return .sandyLoam }
        if si >= 50 { return .siltLoam }
        return .loam
    }

    static func blend(_ parts: [BlendComponent]) -> BlendResult? {
        let w = parts.reduce(0) { $0 + $1.parts }
        guard w > 0 else { return nil }
        func avg(_ k: (SoilProfile) -> Double) -> Double { parts.reduce(0) { $0 + k($1.profile) * $1.parts } / w }
        // pH is logarithmic, so blend hydrogen-ion concentration rather than pH itself (an approximation that ignores buffering).
        let h = parts.reduce(0) { $0 + pow(10, -$1.profile.pH) * $1.parts } / w
        return BlendResult(sand: avg(\.sandPct), silt: avg(\.siltPct), clay: avg(\.clayPct), om: avg(\.organicMatterPct), pH: -log10(h))
    }

    /// Practical advice for Central Florida soils.
    static func advice(sand: Double, silt: Double, clay: Double, om: Double, pH: Double,
                       n: Double? = nil, p: Double? = nil, k: Double? = nil) -> [String] {
        var out: [String] = []
        let tex = textureClass(sand: sand, silt: silt, clay: clay)
        switch tex {
        case .sand, .loamySand:
            out.append("\(tex.rawValue): drains in minutes and holds very little water or nutrients (typical Orlando Candler/Tavares/Myakka sand). Build organic matter every season and split fertilizer into small, frequent doses.")
        case .clay, .clayLoam:
            out.append("\(tex.rawValue): holds water well but drains slowly. Use raised beds and add compost, and don't work it when wet.")
        default:
            out.append("\(tex.rawValue): a good balance of drainage and water-holding.")
        }
        if om < 2 {
            out.append("Organic matter is \(String(format: "%.1f", om))%, very low. Work in 3–4 inches of finished compost before each season and mulch 2–3 inches. Target 5%+ in beds.")
        } else if om < 5 {
            out.append("Organic matter is \(String(format: "%.1f", om))%. Topdress 1–2 inches of compost each season to reach 5%+.")
        } else {
            out.append("Organic matter is \(String(format: "%.1f", om))%, excellent. Maintain it with mulch and an annual compost topdress.")
        }
        if pH < 5.5 {
            out.append("pH \(String(format: "%.1f", pH)) is strongly acidic. Apply dolomitic lime (it also supplies magnesium, which Florida sand often lacks). Rule of thumb for sand: about 2–3 lb per 100 sq ft raises pH ~0.5. Retest after 2–3 months.")
        } else if pH < 6.0 {
            out.append("pH \(String(format: "%.1f", pH)) is slightly acidic. Ideal for potatoes, sweet potatoes, and strawberries. Light lime for brassicas and spinach.")
        } else if pH <= 7.0 {
            out.append("pH \(String(format: "%.1f", pH)) is ideal for most vegetables.")
        } else {
            out.append("pH \(String(format: "%.1f", pH)) is alkaline. Florida soil near limestone, shell, or concrete foundations often is. Lower it with elemental sulfur (about 1 lb per 100 sq ft lowers sand ~0.5) and acidifying fertilizers, and watch for iron and manganese deficiency (yellow new leaves).")
        }
        if let n, n < 20 { out.append("Nitrogen is low (\(Int(n)) ppm). Side-dress with blood meal, feather meal, or a slow-release fertilizer.") }
        if let p {
            if p > 50 { out.append("Phosphorus is high (\(Int(p)) ppm), common in Florida. Use a low- or zero-P fertilizer to protect lakes and springs (and follow local summer fertilizer ordinances).") }
            else if p < 15 { out.append("Phosphorus is low (\(Int(p)) ppm). Add bone meal or rock phosphate.") }
        }
        if let k, k < 60 { out.append("Potassium is low (\(Int(k)) ppm). It leaches fast in sand. Add sulfate of potash or kelp meal.") }
        out.append("For exact numbers, get a UF/IFAS Extension Soil Testing Lab test. Sample kits and drop-off are at UF/IFAS Orange County Extension, 6021 S Conway Rd.")
        return out
    }

    static func advice(for s: SoilProfile) -> [String] {
        advice(sand: s.sandPct, silt: s.siltPct, clay: s.clayPct, om: s.organicMatterPct, pH: s.pH,
               n: s.nitrogenPPM, p: s.phosphorusPPM, k: s.potassiumPPM)
    }

    // MARK: Compost

    /// Rough C:N estimate: greens ≈ 20:1, browns ≈ 60:1, blended by parts.
    static func compostCN(greens: Double, browns: Double) -> Double {
        let t = greens + browns
        guard t > 0 else { return 0 }
        return (greens * 20 + browns * 60) / t
    }

    static func compostAdvice(_ b: CompostBatch) -> [String] {
        var out: [String] = []
        let cn = compostCN(greens: b.greensParts, browns: b.brownsParts)
        if cn < 25 { out.append("C:N ≈ \(Int(cn)):1 is too nitrogen-rich and will smell like ammonia. Add browns (dry leaves, shredded cardboard, pine straw).") }
        else if cn > 35 { out.append("C:N ≈ \(Int(cn)):1 is carbon-heavy and will be slow. Add greens (grass clippings, kitchen scraps, coffee grounds).") }
        else { out.append("C:N ≈ \(Int(cn)):1, right in the 25–35 sweet spot.") }

        if b.method == .hotPile || b.method == .tumbler {
            if let t = b.lastTempF {
                if t >= 131 && t <= 160 { out.append("\(Int(t))°F is ideal and kills weed seeds and pathogens. Hold above 131°F for 3+ days, then turn.") }
                else if t > 160 { out.append("\(Int(t))°F is too hot. Beneficial microbes are dying, so turn and add water.") }
                else if t >= 90 { out.append("\(Int(t))°F is warm but not hot. Turn the pile, add greens, and check moisture.") }
                else { out.append("\(Int(t))°F is cold. The pile needs nitrogen, moisture, or more mass (at least 3×3×3 ft).") }
            }
            if let lt = b.lastTurned {
                let days = Calendar.current.dateComponents([.day], from: lt, to: .now).day ?? 0
                if days > 7 && b.status == .active { out.append("Last turned \(days) days ago. In Florida heat, turn hot piles every 3–5 days.") }
            } else if b.status == .active { out.append("Log when you turn it so turn reminders work.") }
        }
        if volumeTooSmall(b) { out.append("Under 27 cu ft rarely heats up. Combine piles or insulate.") }
        let weeks = (Calendar.current.dateComponents([.day], from: b.startDate, to: .now).day ?? 0) / 7
        let target: Int = switch b.method {
            case .hotPile, .tumbler: 8
            case .coldPile: 26
            case .vermicompost: 12
            case .leafMold: 40
            case .bokashi: 4
            case .purchased: 0
        }
        if b.status != .finished && b.status != .used && target > 0 {
            out.append(weeks >= target ? "\(weeks) weeks in. Likely ready once it's dark, crumbly, and smells earthy, then cure 2–4 weeks." : "\(weeks) of ~\(target) weeks for this method.")
        }
        out.append("Rodent-proof it: closed bins with a ¼-inch hardware-cloth floor, and no meat, dairy, or oily foods. Bury fresh scraps in the center.")
        return out
    }

    private static func volumeTooSmall(_ b: CompostBatch) -> Bool {
        (b.method == .hotPile) && b.volumeCuFt < 27
    }
}
