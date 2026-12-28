import Foundation

enum CropFamily: String, Codable {
    case nightshade = "Nightshade (Solanaceae)"
    case cucurbit = "Cucurbit (Cucurbitaceae)"
    case brassica = "Brassica (Brassicaceae)"
    case legume = "Legume (Fabaceae)"
    case allium = "Allium (Amaryllidaceae)"
    case umbellifer = "Carrot family (Apiaceae)"
    case amaranth = "Beet/spinach (Amaranthaceae)"
    case aster = "Aster (Asteraceae)"
    case mallow = "Mallow (Malvaceae)"
    case grass = "Grass (Poaceae)"
    case mint = "Mint (Lamiaceae)"
    case morningGlory = "Morning glory (Convolvulaceae)"
    case rose = "Rose (Rosaceae)"
    case other = "Other"
}

enum CropSeason: String, Codable { case cool = "Cool season", warm = "Warm season", hot = "Summer / tropical" }
enum PlantMethod: String, Codable { case direct = "Direct sow", transplant = "Transplant", either = "Sow or transplant", vegetative = "Slips / sets / cloves" }
/// Almanac moon-planting group: crops that bear above ground are planted while the Moon waxes,
/// root crops while it wanes.
enum MoonGroup: String, Codable { case aboveGround = "Above-ground crop", belowGround = "Below-ground / root crop" }

struct Crop: Identifiable, Hashable {
    let id: String
    let name: String
    let family: CropFamily
    let season: CropSeason
    /// Months (1–12) to plant in Central Florida (UF/IFAS Florida Vegetable Gardening Guide, Central region).
    let plantMonths: [Int]
    let method: PlantMethod
    let daysToMaturity: ClosedRange<Int>
    let spacingIn: Int
    let minSunHours: Double
    let idealSunHours: Double
    let pH: ClosedRange<Double>
    /// FAO-56 style crop coefficients: initial, mid-season, late.
    let kc: (initial: Double, mid: Double, late: Double)
    let rootDepthIn: Double
    /// Years seed stays reliably viable in cool, dry storage.
    let seedLongevity: Int
    let moonGroup: MoonGroup
    let frostTender: Bool
    let pests: [String]
    let tip: String

    static func == (a: Crop, b: Crop) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    func isPlantable(month: Int) -> Bool { plantMonths.contains(month) }

    func kc(daysSincePlanting d: Int) -> Double {
        let total = Double(daysToMaturity.upperBound)
        let f = Double(d) / max(total, 1)
        switch f {
        case ..<0.2: return kc.initial
        case ..<0.45: return kc.initial + (kc.mid - kc.initial) * (f - 0.2) / 0.25
        case ..<0.85: return kc.mid
        default: return kc.late
        }
    }

    var plantMonthsText: String { CropDatabase.monthRangesText(plantMonths) }
}

enum CropDatabase {
    static func crop(_ id: String) -> Crop? { byID[id] }
    static let byID: [String: Crop] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    static var sorted: [Crop] { all.sorted { $0.name < $1.name } }

    static func monthRangesText(_ months: [Int]) -> String {
        let syms = Calendar.current.shortMonthSymbols
        let s = Set(months)
        guard !s.isEmpty else { return "—" }
        if s.count == 12 { return "Year-round" }
        // Walk the circular year starting at a month that begins a run (e.g. Sep–Feb wraps).
        let start = (1...12).first { s.contains($0) && !s.contains($0 == 1 ? 12 : $0 - 1) } ?? 1
        func fmt(_ a: Int, _ b: Int) -> String { a == b ? syms[a - 1] : "\(syms[a - 1])–\(syms[b - 1])" }
        var runs: [String] = []
        var runStart: Int?
        var prev = start
        for k in 0..<12 {
            let m = (start - 1 + k) % 12 + 1
            if s.contains(m) {
                if runStart == nil { runStart = m }
                prev = m
            } else if let r = runStart {
                runs.append(fmt(r, prev))
                runStart = nil
            }
        }
        if let r = runStart { runs.append(fmt(r, prev)) }
        return runs.joined(separator: ", ")
    }

    static let all: [Crop] = [
        // Warm-season fruiting crops
        Crop(id: "tomato", name: "Tomato", family: .nightshade, season: .warm, plantMonths: [1, 2, 3, 8, 9], method: .transplant,
             daysToMaturity: 70...90, spacingIn: 24, minSunHours: 8, idealSunHours: 10, pH: 6.0...6.8,
             kc: (0.6, 1.15, 0.8), rootDepthIn: 24, seedLongevity: 5, moonGroup: .aboveGround, frostTender: true,
             pests: ["whitefly", "hornworm", "stinkbug", "nematode", "spidermite", "blight"],
             tip: "Use heat-set varieties (Heatmaster, Solar Fire, Everglades cherry). Fruit stops setting once nights stay above 75°F, so spring plants need to be in by mid-March."),
        Crop(id: "pepper", name: "Pepper (sweet & hot)", family: .nightshade, season: .warm, plantMonths: [1, 2, 3, 7, 8], method: .transplant,
             daysToMaturity: 70...90, spacingIn: 18, minSunHours: 7, idealSunHours: 9, pH: 6.0...6.8,
             kc: (0.6, 1.05, 0.9), rootDepthIn: 18, seedLongevity: 2, moonGroup: .aboveGround, frostTender: true,
             pests: ["aphid", "pepperweevil", "spidermite", "nematode", "thrips"],
             tip: "Peppers often survive a Central Florida summer and bear again in fall. Light afternoon shade in June–August cuts sunscald."),
        Crop(id: "eggplant", name: "Eggplant", family: .nightshade, season: .warm, plantMonths: [2, 3, 7, 8], method: .transplant,
             daysToMaturity: 80...100, spacingIn: 30, minSunHours: 8, idealSunHours: 10, pH: 5.5...6.8,
             kc: (0.6, 1.05, 0.9), rootDepthIn: 24, seedLongevity: 4, moonGroup: .aboveGround, frostTender: true,
             pests: ["fleabeetle", "spidermite", "whitefly", "nematode"],
             tip: "One of the few crops that keeps producing through Florida's summer heat. Asian long types tolerate humidity best."),
        Crop(id: "okra", name: "Okra", family: .mallow, season: .hot, plantMonths: [3, 4, 5, 6, 7], method: .direct,
             daysToMaturity: 50...65, spacingIn: 18, minSunHours: 8, idealSunHours: 10, pH: 6.0...7.5,
             kc: (0.5, 1.0, 0.8), rootDepthIn: 24, seedLongevity: 2, moonGroup: .aboveGround, frostTender: true,
             pests: ["aphid", "stinkbug", "nematode", "fireant"],
             tip: "Soak seed overnight before sowing. Pick pods at about 3 inches every 1–2 days, or the plant slows down."),
        Crop(id: "cucumber", name: "Cucumber", family: .cucurbit, season: .warm, plantMonths: [2, 3, 8, 9], method: .direct,
             daysToMaturity: 50...65, spacingIn: 12, minSunHours: 7, idealSunHours: 9, pH: 5.5...7.0,
             kc: (0.5, 1.0, 0.75), rootDepthIn: 18, seedLongevity: 5, moonGroup: .aboveGround, frostTender: true,
             pests: ["pickleworm", "cucumberbeetle", "aphid", "downymildew", "nematode"],
             tip: "Trellis them for airflow, since downy mildew is the main Florida killer. Poinsett 76 and Dasher II were bred for Southern humidity."),
        Crop(id: "squash", name: "Summer squash / zucchini", family: .cucurbit, season: .warm, plantMonths: [2, 3, 8, 9], method: .direct,
             daysToMaturity: 45...60, spacingIn: 24, minSunHours: 7, idealSunHours: 9, pH: 6.0...7.5,
             kc: (0.5, 0.95, 0.75), rootDepthIn: 18, seedLongevity: 4, moonGroup: .aboveGround, frostTender: true,
             pests: ["vineborer", "pickleworm", "aphid", "whitefly", "powderymildew"],
             tip: "Plant early spring (Feb) to beat pickleworm and vine borer. Hand-pollinate if bees are scarce."),
        Crop(id: "pumpkin", name: "Pumpkin / winter squash", family: .cucurbit, season: .warm, plantMonths: [3, 8], method: .direct,
             daysToMaturity: 85...120, spacingIn: 48, minSunHours: 8, idealSunHours: 10, pH: 6.0...7.0,
             kc: (0.5, 1.0, 0.8), rootDepthIn: 24, seedLongevity: 4, moonGroup: .aboveGround, frostTender: true,
             pests: ["vineborer", "pickleworm", "powderymildew"],
             tip: "Seminole pumpkin (C. moschata) is native to Florida, shrugs off vine borers, and stores for months."),
        Crop(id: "watermelon", name: "Watermelon", family: .cucurbit, season: .warm, plantMonths: [1, 2, 3, 8], method: .either,
             daysToMaturity: 80...95, spacingIn: 60, minSunHours: 8, idealSunHours: 10, pH: 5.8...7.0,
             kc: (0.4, 1.0, 0.75), rootDepthIn: 36, seedLongevity: 5, moonGroup: .aboveGround, frostTender: true,
             pests: ["aphid", "downymildew", "nematode", "cucumberbeetle"],
             tip: "Loves Florida sand. Icebox types (Sugar Baby) fit small yards. Cut back on water as fruit ripens for sweetness."),
        Crop(id: "cantaloupe", name: "Cantaloupe / melon", family: .cucurbit, season: .warm, plantMonths: [2, 3], method: .either,
             daysToMaturity: 80...90, spacingIn: 36, minSunHours: 8, idealSunHours: 10, pH: 6.0...7.0,
             kc: (0.5, 1.0, 0.75), rootDepthIn: 24, seedLongevity: 5, moonGroup: .aboveGround, frostTender: true,
             pests: ["pickleworm", "aphid", "powderymildew", "downymildew"],
             tip: "Spring only. Fruit that ripens in the summer rains splits and loses flavor."),
        Crop(id: "corn", name: "Sweet corn", family: .grass, season: .warm, plantMonths: [2, 3, 8], method: .direct,
             daysToMaturity: 70...90, spacingIn: 12, minSunHours: 8, idealSunHours: 10, pH: 5.8...6.8,
             kc: (0.3, 1.2, 0.6), rootDepthIn: 30, seedLongevity: 2, moonGroup: .aboveGround, frostTender: true,
             pests: ["armyworm", "earworm", "stinkbug"],
             tip: "Plant in blocks at least 4 rows deep so the wind pollinates it. Heavy feeder: side-dress nitrogen at knee height."),
        Crop(id: "snapbean", name: "Snap bean", family: .legume, season: .warm, plantMonths: [2, 3, 4, 8, 9], method: .direct,
             daysToMaturity: 50...60, spacingIn: 3, minSunHours: 7, idealSunHours: 8, pH: 6.0...7.0,
             kc: (0.5, 1.05, 0.9), rootDepthIn: 18, seedLongevity: 3, moonGroup: .aboveGround, frostTender: true,
             pests: ["beanleafroller", "stinkbug", "spidermite", "whitefly"],
             tip: "Sow every 2–3 weeks through the window for a steady harvest. Pole types produce longer than bush types."),
        Crop(id: "limabean", name: "Lima bean", family: .legume, season: .warm, plantMonths: [3, 4, 8, 9], method: .direct,
             daysToMaturity: 65...80, spacingIn: 6, minSunHours: 7, idealSunHours: 9, pH: 6.0...7.0,
             kc: (0.5, 1.05, 0.9), rootDepthIn: 18, seedLongevity: 3, moonGroup: .aboveGround, frostTender: true,
             pests: ["stinkbug", "beanleafroller", "spidermite"],
             tip: "Henderson bush and Fordhook do well. Pole limas (Christmas, Willow Leaf) tolerate heat."),
        Crop(id: "southernpea", name: "Southern pea / cowpea", family: .legume, season: .hot, plantMonths: [3, 4, 5, 6, 7, 8], method: .direct,
             daysToMaturity: 60...90, spacingIn: 4, minSunHours: 7, idealSunHours: 9, pH: 5.5...6.5,
             kc: (0.4, 1.0, 0.6), rootDepthIn: 24, seedLongevity: 3, moonGroup: .aboveGround, frostTender: true,
             pests: ["stinkbug", "aphid", "nematode"],
             tip: "A summer workhorse that also fixes nitrogen for the next fall crop. Pink-eye Purple Hull and Zipper Cream are reliable."),
        Crop(id: "sweetpotato", name: "Sweet potato", family: .morningGlory, season: .hot, plantMonths: [3, 4, 5, 6], method: .vegetative,
             daysToMaturity: 110...150, spacingIn: 14, minSunHours: 7, idealSunHours: 9, pH: 5.5...6.5,
             kc: (0.5, 1.15, 0.65), rootDepthIn: 24, seedLongevity: 1, moonGroup: .belowGround, frostTender: true,
             pests: ["sweetpotatoweevil", "wireworm", "nematode"],
             tip: "Plant slips, not seed. Doubles as a summer ground cover that shades out weeds. Leaves are edible greens too."),
        Crop(id: "malabar", name: "Malabar spinach", family: .other, season: .hot, plantMonths: [3, 4, 5, 6], method: .either,
             daysToMaturity: 60...75, spacingIn: 12, minSunHours: 5, idealSunHours: 8, pH: 6.0...7.5,
             kc: (0.6, 1.0, 0.95), rootDepthIn: 12, seedLongevity: 2, moonGroup: .aboveGround, frostTender: true,
             pests: ["spidermite"],
             tip: "Summer substitute for spinach. A climbing vine, so give it a trellis. Nick the seed coat before sowing."),
        Crop(id: "roselle", name: "Roselle (Florida cranberry)", family: .mallow, season: .hot, plantMonths: [4, 5, 6], method: .either,
             daysToMaturity: 150...180, spacingIn: 48, minSunHours: 8, idealSunHours: 10, pH: 6.0...7.5,
             kc: (0.5, 1.0, 0.8), rootDepthIn: 24, seedLongevity: 2, moonGroup: .aboveGround, frostTender: true,
             pests: ["nematode", "aphid"],
             tip: "A short-day plant that flowers as days shorten and gives you calyxes in Nov–Dec. Harvest before the first frost."),
        Crop(id: "sunflower", name: "Sunflower", family: .aster, season: .warm, plantMonths: [2, 3, 4, 5, 6, 7, 8], method: .direct,
             daysToMaturity: 70...100, spacingIn: 18, minSunHours: 8, idealSunHours: 10, pH: 6.0...7.5,
             kc: (0.4, 1.05, 0.4), rootDepthIn: 36, seedLongevity: 2, moonGroup: .aboveGround, frostTender: true,
             pests: ["stinkbug"],
             tip: "A good trap crop that pulls stink bugs and leaf-footed bugs off tomatoes. Plant it on the north edge so it doesn't shade beds."),
        Crop(id: "basil", name: "Basil", family: .mint, season: .warm, plantMonths: [3, 4, 5, 6, 7, 8, 9], method: .either,
             daysToMaturity: 60...70, spacingIn: 12, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.5,
             kc: (0.6, 1.0, 0.9), rootDepthIn: 12, seedLongevity: 5, moonGroup: .aboveGround, frostTender: true,
             pests: ["downymildew", "aphid"],
             tip: "Basil downy mildew is widespread in Florida. Grow resistant varieties (Prospera, Amazel, Rutgers Obsession)."),
        Crop(id: "blackberry", name: "Blackberry", family: .rose, season: .cool, plantMonths: [12, 1, 2], method: .transplant,
             daysToMaturity: 150...365, spacingIn: 36, minSunHours: 6, idealSunHours: 8, pH: 5.5...6.5,
             kc: (0.4, 1.0, 0.7), rootDepthIn: 18, seedLongevity: 1, moonGroup: .aboveGround, frostTender: false,
             pests: ["stinkbug", "spidermite", "birds"],
             tip: "A bush that lives for years, so give it a permanent spot with a fence or wires to tie the canes to. Plant a potted one in winter while it rests. Canes fruit in their second year (May and June here), then die: cut those to the ground after picking. Florida kinds: Natchez, Ouachita, Osage, Kiowa."),
        Crop(id: "strawberry", name: "Strawberry", family: .rose, season: .cool, plantMonths: [10, 11], method: .transplant,
             daysToMaturity: 90...110, spacingIn: 12, minSunHours: 7, idealSunHours: 8, pH: 5.5...6.5,
             kc: (0.4, 0.85, 0.75), rootDepthIn: 12, seedLongevity: 1, moonGroup: .aboveGround, frostTender: false,
             pests: ["spidermite", "thrips", "slug"],
             tip: "Grow as a winter annual from Florida-bred plugs (Florida Brilliance, Sensation). Use netting against birds and squirrels."),

        // Cool-season crops (Central Florida's main vegetable season)
        Crop(id: "broccoli", name: "Broccoli", family: .brassica, season: .cool, plantMonths: [8, 9, 10, 11, 12, 1], method: .transplant,
             daysToMaturity: 60...75, spacingIn: 18, minSunHours: 6, idealSunHours: 8, pH: 6.0...6.8,
             kc: (0.7, 1.05, 0.95), rootDepthIn: 18, seedLongevity: 5, moonGroup: .aboveGround, frostTender: false,
             pests: ["cabbagelooper", "diamondback", "aphid"],
             tip: "Harvest side shoots for weeks after the main head. Bolts once days pass 85°F."),
        Crop(id: "cabbage", name: "Cabbage", family: .brassica, season: .cool, plantMonths: [9, 10, 11, 12, 1], method: .transplant,
             daysToMaturity: 70...90, spacingIn: 15, minSunHours: 6, idealSunHours: 8, pH: 6.0...6.8,
             kc: (0.7, 1.05, 0.95), rootDepthIn: 18, seedLongevity: 4, moonGroup: .aboveGround, frostTender: false,
             pests: ["cabbagelooper", "diamondback", "aphid"],
             tip: "Steady water prevents split heads, which matters a lot in fast-draining sand."),
        Crop(id: "cauliflower", name: "Cauliflower", family: .brassica, season: .cool, plantMonths: [10, 11, 12, 1], method: .transplant,
             daysToMaturity: 75...90, spacingIn: 18, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.0,
             kc: (0.7, 1.05, 0.95), rootDepthIn: 18, seedLongevity: 4, moonGroup: .aboveGround, frostTender: false,
             pests: ["cabbagelooper", "diamondback", "aphid"],
             tip: "Tie the leaves over the curd once it's egg-sized to keep it white (blanching)."),
        Crop(id: "collards", name: "Collards", family: .brassica, season: .cool, plantMonths: [2, 3, 4, 8, 9, 10, 11], method: .either,
             daysToMaturity: 60...80, spacingIn: 18, minSunHours: 5, idealSunHours: 7, pH: 6.0...7.5,
             kc: (0.7, 1.0, 0.95), rootDepthIn: 18, seedLongevity: 5, moonGroup: .aboveGround, frostTender: false,
             pests: ["cabbagelooper", "diamondback", "aphid", "whitefly"],
             tip: "Tolerates more heat than other brassicas. Harvest lower leaves continually."),
        Crop(id: "kale", name: "Kale", family: .brassica, season: .cool, plantMonths: [9, 10, 11, 12, 1, 2], method: .either,
             daysToMaturity: 55...65, spacingIn: 15, minSunHours: 5, idealSunHours: 7, pH: 6.0...7.5,
             kc: (0.7, 1.0, 0.95), rootDepthIn: 18, seedLongevity: 4, moonGroup: .aboveGround, frostTender: false,
             pests: ["cabbagelooper", "diamondback", "aphid"],
             tip: "Light frost improves the flavor. Lacinato tolerates Florida heat a little better."),
        Crop(id: "mustard", name: "Mustard greens", family: .brassica, season: .cool, plantMonths: [9, 10, 11, 12, 1, 2, 3], method: .direct,
             daysToMaturity: 35...45, spacingIn: 6, minSunHours: 4, idealSunHours: 6, pH: 6.0...7.5,
             kc: (0.7, 1.0, 0.95), rootDepthIn: 12, seedLongevity: 4, moonGroup: .aboveGround, frostTender: false,
             pests: ["aphid", "cabbagelooper", "fleabeetle"],
             tip: "Very fast. Succession-sow every 3 weeks."),
        Crop(id: "lettuce", name: "Lettuce", family: .aster, season: .cool, plantMonths: [9, 10, 11, 12, 1, 2], method: .either,
             daysToMaturity: 45...60, spacingIn: 10, minSunHours: 4, idealSunHours: 6, pH: 6.0...7.0,
             kc: (0.7, 1.0, 0.95), rootDepthIn: 12, seedLongevity: 5, moonGroup: .aboveGround, frostTender: false,
             pests: ["aphid", "leafminer", "slug"],
             tip: "Bolts and turns bitter above about 80°F. In Feb plantings, use a spot with afternoon shade. Seed won't germinate in hot soil above 80°F."),
        Crop(id: "spinach", name: "Spinach", family: .amaranth, season: .cool, plantMonths: [10, 11, 12, 1], method: .direct,
             daysToMaturity: 40...50, spacingIn: 4, minSunHours: 4, idealSunHours: 6, pH: 6.5...7.5,
             kc: (0.7, 1.0, 0.95), rootDepthIn: 12, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: ["leafminer", "aphid"],
             tip: "Needs higher pH than most crops. Lime acidic Florida sand first. The season is short, so sow promptly."),
        Crop(id: "chard", name: "Swiss chard", family: .amaranth, season: .cool, plantMonths: [9, 10, 11, 12, 1, 2, 3], method: .either,
             daysToMaturity: 50...60, spacingIn: 12, minSunHours: 4, idealSunHours: 6, pH: 6.0...7.5,
             kc: (0.7, 1.0, 0.95), rootDepthIn: 18, seedLongevity: 4, moonGroup: .aboveGround, frostTender: false,
             pests: ["leafminer", "aphid"],
             tip: "Often lives into early summer in Central Florida. Pick outer leaves."),
        Crop(id: "peas", name: "English / snow pea", family: .legume, season: .cool, plantMonths: [10, 11, 12, 1, 2], method: .direct,
             daysToMaturity: 55...70, spacingIn: 2, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.5,
             kc: (0.5, 1.15, 1.1), rootDepthIn: 18, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: ["aphid", "powderymildew"],
             tip: "Snow and snap peas outperform shelling peas in Florida's short cool season."),
        Crop(id: "beet", name: "Beet", family: .amaranth, season: .cool, plantMonths: [10, 11, 12, 1, 2], method: .direct,
             daysToMaturity: 55...65, spacingIn: 3, minSunHours: 5, idealSunHours: 7, pH: 6.0...7.5,
             kc: (0.5, 1.05, 0.95), rootDepthIn: 18, seedLongevity: 4, moonGroup: .belowGround, frostTender: false,
             pests: ["leafminer", "nematode"],
             tip: "Each seed is a cluster, so thin to 3 inches. Boron deficiency (black heart) is common in Florida sand."),
        Crop(id: "carrot", name: "Carrot", family: .umbellifer, season: .cool, plantMonths: [10, 11, 12, 1, 2, 3], method: .direct,
             daysToMaturity: 65...80, spacingIn: 2, minSunHours: 6, idealSunHours: 8, pH: 6.0...6.8,
             kc: (0.7, 1.05, 0.95), rootDepthIn: 18, seedLongevity: 3, moonGroup: .belowGround, frostTender: false,
             pests: ["nematode", "wireworm", "parsleyworm"],
             tip: "Loose sand grows straight carrots, but root-knot nematodes cause forking. Solarize the bed in summer."),
        Crop(id: "radish", name: "Radish", family: .brassica, season: .cool, plantMonths: [9, 10, 11, 12, 1, 2, 3], method: .direct,
             daysToMaturity: 25...35, spacingIn: 2, minSunHours: 4, idealSunHours: 6, pH: 6.0...7.0,
             kc: (0.7, 0.9, 0.85), rootDepthIn: 8, seedLongevity: 5, moonGroup: .belowGround, frostTender: false,
             pests: ["fleabeetle", "aphid"],
             tip: "Sow between slow crops (carrots, broccoli) as a row marker and quick harvest."),
        Crop(id: "turnip", name: "Turnip", family: .brassica, season: .cool, plantMonths: [9, 10, 11, 12, 1, 2, 3], method: .direct,
             daysToMaturity: 40...60, spacingIn: 4, minSunHours: 5, idealSunHours: 7, pH: 6.0...7.5,
             kc: (0.7, 1.05, 0.95), rootDepthIn: 12, seedLongevity: 4, moonGroup: .belowGround, frostTender: false,
             pests: ["aphid", "cabbagelooper", "fleabeetle"],
             tip: "A two-for-one crop: greens plus roots."),
        Crop(id: "onion", name: "Bulb onion", family: .allium, season: .cool, plantMonths: [9, 10, 11, 12], method: .either,
             daysToMaturity: 120...160, spacingIn: 4, minSunHours: 7, idealSunHours: 9, pH: 6.0...7.0,
             kc: (0.7, 1.05, 0.75), rootDepthIn: 12, seedLongevity: 1, moonGroup: .belowGround, frostTender: false,
             pests: ["thrips"],
             tip: "Short-day varieties only (Texas Grano 502, Granex, Red Creole). Long-day types never bulb in Florida."),
        Crop(id: "greenonion", name: "Green onion / bunching", family: .allium, season: .cool, plantMonths: [8, 9, 10, 11, 12, 1, 2, 3], method: .either,
             daysToMaturity: 50...70, spacingIn: 2, minSunHours: 5, idealSunHours: 7, pH: 6.0...7.0,
             kc: (0.7, 1.0, 1.0), rootDepthIn: 10, seedLongevity: 1, moonGroup: .belowGround, frostTender: false,
             pests: ["thrips"],
             tip: "Perennial bunching types can stay in the ground year-round with some summer shade."),
        Crop(id: "garlic", name: "Garlic", family: .allium, season: .cool, plantMonths: [10, 11], method: .vegetative,
             daysToMaturity: 180...240, spacingIn: 6, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.0,
             kc: (0.7, 1.0, 0.7), rootDepthIn: 12, seedLongevity: 1, moonGroup: .belowGround, frostTender: false,
             pests: ["thrips"],
             tip: "Use softneck or Creole types. Chill cloves in the fridge for 6–8 weeks before planting to trigger bulbing."),
        Crop(id: "potato", name: "Irish potato", family: .nightshade, season: .cool, plantMonths: [1, 2], method: .vegetative,
             daysToMaturity: 90...110, spacingIn: 12, minSunHours: 7, idealSunHours: 9, pH: 5.0...6.0,
             kc: (0.5, 1.15, 0.75), rootDepthIn: 18, seedLongevity: 1, moonGroup: .belowGround, frostTender: true,
             pests: ["wireworm", "fleabeetle", "aphid", "blight"],
             tip: "Plant certified seed potatoes. Acidic soil (pH 5–6) prevents scab, so don't lime potato beds."),
        Crop(id: "cilantro", name: "Cilantro", family: .umbellifer, season: .cool, plantMonths: [10, 11, 12, 1, 2], method: .direct,
             daysToMaturity: 40...55, spacingIn: 6, minSunHours: 4, idealSunHours: 6, pH: 6.2...7.0,
             kc: (0.6, 1.0, 0.9), rootDepthIn: 12, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: ["aphid"],
             tip: "Bolts fast once it warms. Sow every 3 weeks. For summer, grow culantro (Eryngium foetidum) instead."),
        Crop(id: "dill", name: "Dill", family: .umbellifer, season: .cool, plantMonths: [9, 10, 11, 12, 1, 2, 3], method: .direct,
             daysToMaturity: 40...60, spacingIn: 12, minSunHours: 6, idealSunHours: 8, pH: 5.5...7.0,
             kc: (0.6, 1.0, 0.9), rootDepthIn: 12, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: ["parsleyworm", "aphid"],
             tip: "Its flowers attract the parasitic wasps that control hornworms and aphids."),
        Crop(id: "parsley", name: "Parsley", family: .umbellifer, season: .cool, plantMonths: [9, 10, 11, 12, 1, 2, 3], method: .either,
             daysToMaturity: 70...90, spacingIn: 10, minSunHours: 4, idealSunHours: 6, pH: 6.0...7.0,
             kc: (0.6, 1.0, 0.95), rootDepthIn: 12, seedLongevity: 2, moonGroup: .aboveGround, frostTender: false,
             pests: ["parsleyworm"],
             tip: "Slow to germinate (3+ weeks). Soak the seed. Black swallowtail caterpillars on it are worth sharing."),
        // Herbs and flowers. Most of these sulk through a Florida summer, so they're planted for the cool months.
        Crop(id: "celery", name: "Celery", family: .umbellifer, season: .cool, plantMonths: [8, 9, 10, 11, 12, 1, 2], method: .transplant,
             daysToMaturity: 90...125, spacingIn: 9, minSunHours: 5, idealSunHours: 7, pH: 6.0...7.0,
             kc: (0.7, 1.05, 1.0), rootDepthIn: 12, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: ["aphid", "leafminer", "nematode"],
             tip: "Shallow roots and a big appetite: never let it dry out, and feed it every 2–3 weeks. The seed is tiny and needs light, so press it onto the soil and don't cover it."),
        Crop(id: "chives", name: "Chives", family: .allium, season: .cool, plantMonths: [10, 11, 12, 1, 2], method: .either,
             daysToMaturity: 80...99, spacingIn: 6, minSunHours: 4, idealSunHours: 6, pH: 6.0...7.0,
             kc: (0.6, 1.0, 0.9), rootDepthIn: 10, seedLongevity: 1, moonGroup: .aboveGround, frostTender: false,
             pests: ["thrips", "aphid"],
             tip: "Comes back for years in a pot. Give it afternoon shade in summer. The seed only keeps about a year, so sow fresh."),
        Crop(id: "mint", name: "Mint", family: .mint, season: .cool, plantMonths: [9, 10, 11, 12, 1, 2, 3, 4], method: .either,
             daysToMaturity: 75...90, spacingIn: 18, minSunHours: 3, idealSunHours: 6, pH: 6.0...7.0,
             kc: (0.6, 1.15, 1.1), rootDepthIn: 18, seedLongevity: 2, moonGroup: .aboveGround, frostTender: false,
             pests: ["spidermite", "aphid", "whitefly"],
             tip: "Grow it in a pot, because its runners take over a bed. Morning sun and afternoon shade suit it in Florida. Peppermint grown from seed varies in flavor; true peppermint is normally grown from cuttings."),
        Crop(id: "pennyroyal", name: "Pennyroyal", family: .mint, season: .cool, plantMonths: [10, 11, 12, 1, 2, 3], method: .either,
             daysToMaturity: 80...100, spacingIn: 12, minSunHours: 3, idealSunHours: 6, pH: 6.0...7.5,
             kc: (0.6, 1.15, 1.1), rootDepthIn: 8, seedLongevity: 2, moonGroup: .aboveGround, frostTender: false,
             pests: ["spidermite"],
             tip: "Not for eating or tea: pennyroyal is poisonous to people and pets, and its oil is dangerous even in small amounts. Grow it as a low, scented ground cover in a pot, out of reach of children and pets."),
        Crop(id: "lemonmint", name: "Lemon Mint (Bee Balm)", family: .mint, season: .cool, plantMonths: [10, 11, 12, 1, 2, 3], method: .either,
             daysToMaturity: 60...90, spacingIn: 12, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.5,
             kc: (0.5, 1.0, 0.8), rootDepthIn: 12, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: ["powderymildew"],
             tip: "A bee balm, not a true mint, and it lives one season. Sow in fall for purple spring flowers that bees and butterflies crowd onto. Leave a few seed heads and it replants itself."),
        Crop(id: "anise", name: "Anise", family: .umbellifer, season: .cool, plantMonths: [10, 11, 12, 1, 2], method: .direct,
             daysToMaturity: 75...120, spacingIn: 8, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.0,
             kc: (0.5, 1.0, 0.8), rootDepthIn: 12, seedLongevity: 3, moonGroup: .aboveGround, frostTender: true,
             pests: ["aphid", "parsleyworm"],
             tip: "Sow it where it will grow, because its taproot hates being moved. Leaves are ready in about 10 weeks; the seeds need about 4 months of mild weather. Cover it on frost nights."),
        Crop(id: "yarrow", name: "Yarrow", family: .aster, season: .cool, plantMonths: [10, 11, 12, 1, 2, 3], method: .either,
             daysToMaturity: 110...130, spacingIn: 15, minSunHours: 6, idealSunHours: 8, pH: 5.5...7.5,
             kc: (0.4, 0.8, 0.7), rootDepthIn: 15, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: ["aphid", "powderymildew"],
             tip: "Its flat flower heads feed ladybugs, lacewings, and the tiny wasps that kill caterpillars and aphids. Needs fast-draining soil and little water. The seed needs light, so barely cover it."),
        Crop(id: "rosemary", name: "Rosemary", family: .mint, season: .warm, plantMonths: [10, 11, 12, 1, 2, 3, 4], method: .either,
             daysToMaturity: 80...110, spacingIn: 30, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.5,
             kc: (0.4, 0.7, 0.65), rootDepthIn: 24, seedLongevity: 2, moonGroup: .aboveGround, frostTender: false,
             pests: ["spidermite", "powderymildew"],
             tip: "Loves Florida sun but drowns in summer rain, so grow it in a pot or a raised, sandy spot and water sparingly. Seed is slow (2–4 weeks) and often only a third comes up, so sow extra."),
        Crop(id: "thyme", name: "Thyme", family: .mint, season: .cool, plantMonths: [10, 11, 12, 1, 2, 3], method: .either,
             daysToMaturity: 85...95, spacingIn: 12, minSunHours: 6, idealSunHours: 8, pH: 6.0...8.0,
             kc: (0.4, 0.7, 0.65), rootDepthIn: 8, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: ["spidermite"],
             tip: "Happy October to May. Summer heat and rain usually rot it, so keep it in a pot you can move under cover. Let the soil dry between waterings."),
        Crop(id: "sage", name: "Sage", family: .mint, season: .cool, plantMonths: [10, 11, 12, 1, 2, 3], method: .either,
             daysToMaturity: 75...90, spacingIn: 18, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.0,
             kc: (0.4, 0.75, 0.7), rootDepthIn: 12, seedLongevity: 2, moonGroup: .aboveGround, frostTender: false,
             pests: ["spidermite", "powderymildew", "whitefly"],
             tip: "Treat it as a cool-season herb here. It rots in wet summer soil, so use a pot with sandy mix and give it air. Pick lightly the first year."),
        Crop(id: "lavender", name: "Lavender", family: .mint, season: .cool, plantMonths: [10, 11, 12, 1, 2], method: .transplant,
             daysToMaturity: 126...200, spacingIn: 18, minSunHours: 6, idealSunHours: 8, pH: 6.5...7.5,
             kc: (0.4, 0.7, 0.6), rootDepthIn: 18, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: [],
             tip: "English lavender struggles with Central Florida's humidity. Grow it in a pot of gritty mix, start it in fall, and expect it to fade in summer. Seed is slow: 3–4 weeks in the fridge on damp paper first helps."),
        Crop(id: "lemongrass", name: "Lemongrass", family: .grass, season: .hot, plantMonths: [3, 4, 5, 6, 7, 8], method: .either,
             daysToMaturity: 75...100, spacingIn: 30, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.5,
             kc: (0.6, 1.0, 0.9), rootDepthIn: 18, seedLongevity: 2, moonGroup: .aboveGround, frostTender: true,
             pests: [],
             tip: "One of the few herbs that loves a Florida summer. Makes a 4-foot clump, so give it room away from small crops. Seed needs warmth (above 70°F) and light: press it in and barely cover."),
        Crop(id: "borage", name: "Borage", family: .other, season: .cool, plantMonths: [10, 11, 12, 1, 2, 3], method: .direct,
             daysToMaturity: 55...80, spacingIn: 15, minSunHours: 4, idealSunHours: 8, pH: 6.0...7.0,
             kc: (0.5, 1.0, 0.85), rootDepthIn: 18, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: ["aphid", "powderymildew"],
             tip: "Blue flowers that bees can't leave alone, so plant it beside squash, cucumbers, and strawberries to get them pollinated. Sow in place; it dislikes transplanting. It replants itself and fades by May."),
        Crop(id: "calendula", name: "Calendula", family: .aster, season: .cool, plantMonths: [10, 11, 12, 1, 2], method: .either,
             daysToMaturity: 60...98, spacingIn: 10, minSunHours: 4, idealSunHours: 8, pH: 6.0...7.0,
             kc: (0.5, 1.0, 0.85), rootDepthIn: 12, seedLongevity: 5, moonGroup: .aboveGround, frostTender: false,
             pests: ["aphid", "powderymildew", "whitefly"],
             tip: "A winter flower in Florida. The petals are edible, and the blooms draw hoverflies whose young eat aphids. Pick spent flowers to keep it blooming. It fades when the heat arrives in May."),
        Crop(id: "echinacea", name: "Echinacea (Coneflower)", family: .aster, season: .cool, plantMonths: [10, 11, 12, 1, 2, 3], method: .either,
             daysToMaturity: 80...120, spacingIn: 12, minSunHours: 5, idealSunHours: 8, pH: 6.0...7.0,
             kc: (0.4, 0.85, 0.75), rootDepthIn: 18, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: ["aphid", "powderymildew"],
             tip: "Comes back each year and feeds butterflies; goldfinches eat the seed heads. It may not flower until its second year. Needs soil that drains well in summer rain."),
        Crop(id: "brusselssprouts", name: "Brussels sprouts", family: .brassica, season: .cool, plantMonths: [10, 11, 12], method: .transplant,
             daysToMaturity: 90...120, spacingIn: 24, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.0,
             kc: (0.7, 1.05, 0.95), rootDepthIn: 18, seedLongevity: 4, moonGroup: .aboveGround, frostTender: false,
             pests: ["aphid", "cabbagelooper", "diamondback", "nematode"],
             tip: "The hardest cabbage-family crop here: it needs about four cool months, and Orlando barely has them. Start seed in September or October so the sprouts form in January and February. Warm spells make loose, leafy sprouts. Snap off the lower leaves as sprouts start to swell."),
        Crop(id: "leek", name: "Leek", family: .allium, season: .cool, plantMonths: [9, 10, 11, 12, 1, 2], method: .either,
             daysToMaturity: 120...150, spacingIn: 4, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.0,
             kc: (0.7, 1.0, 0.95), rootDepthIn: 14, seedLongevity: 2, moonGroup: .belowGround, frostTender: false,
             pests: ["thrips"],
             tip: "Slow: four to five months from seed. Start in trays and set out pencil-thick seedlings deep in a 6 inch hole or trench, then pull soil up around the stems as they grow to blanch them white. Shrugs off frost."),
        Crop(id: "butterflyweed", name: "Butterfly flower (butterfly weed)", family: .other, season: .cool, plantMonths: [10, 11, 12, 1, 2, 3], method: .either,
             daysToMaturity: 300...400, spacingIn: 12, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.0,
             kc: (0.4, 0.8, 0.7), rootDepthIn: 24, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: ["aphid"],
             tip: "A native orange milkweed that monarchs lay eggs on. It flowers in its second year and comes back for many more. Seed sprouts best after a month in a damp paper towel in the fridge. Grow it in deep pots and move it young: the taproot hates being disturbed. Needs dry, sandy soil; it rots where water stands. Yellow aphids are normal, so hose them off and never spray."),
        Crop(id: "cleome", name: "Cleome (spider flower)", family: .other, season: .warm, plantMonths: [3, 4, 5, 6], method: .either,
             daysToMaturity: 60...80, spacingIn: 12, minSunHours: 6, idealSunHours: 8, pH: 6.0...7.0,
             kc: (0.5, 1.0, 0.85), rootDepthIn: 18, seedLongevity: 3, moonGroup: .aboveGround, frostTender: true,
             pests: ["aphid", "whitefly"],
             tip: "A 4 to 5 ft summer flower that takes heat and dry spells. The seed needs light to sprout, so press it onto the surface and barely cover it. It sows itself for next year. Stems are a little thorny and sticky."),
        Crop(id: "englishdaisy", name: "English daisy", family: .aster, season: .cool, plantMonths: [10, 11, 12, 1], method: .either,
             daysToMaturity: 90...150, spacingIn: 6, minSunHours: 4, idealSunHours: 6, pH: 6.0...7.0,
             kc: (0.5, 0.95, 0.85), rootDepthIn: 8, seedLongevity: 3, moonGroup: .aboveGround, frostTender: false,
             pests: ["aphid", "slug"],
             tip: "A perennial up north, but in Florida a winter annual: sow in fall for flowers from late winter until the heat ends it in May. The seed is tiny and needs light, so press it onto the surface. Likes afternoon shade and steady moisture."),
    ]
}
