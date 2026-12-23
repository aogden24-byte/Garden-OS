import Foundation

/// What a landscape plant is shaped like. Decides how it is drawn in the yard and how it casts shade.
enum PlantKind: String, CaseIterable, Identifiable, Codable {
    case tree, shrub, hedge, palm, vine, groundcover
    var id: String { rawValue }
    var label: String {
        switch self {
        case .tree: "Tree"
        case .shrub: "Shrub"
        case .hedge: "Hedge (a run of shrubs)"
        case .palm: "Palm"
        case .vine: "Vine"
        case .groundcover: "Ground cover"
        }
    }
    var symbol: String {
        switch self {
        case .tree: "tree.fill"
        case .shrub, .groundcover: "leaf.fill"
        case .hedge: "rectangle.split.3x1.fill"
        case .palm: "tree"
        case .vine: "laurel.leading"
        }
    }
    /// How much direct light it blocks when the sun is behind it.
    var opacity: Double {
        switch self {
        case .tree, .shrub, .hedge: 0.85
        case .palm: 0.5
        case .vine: 0.6
        case .groundcover: 0.1
        }
    }
}

/// Groups for browsing the list.
enum PlantGroup: String, CaseIterable, Identifiable {
    case citrus = "Citrus", fruit = "Other fruit", berry = "Berries & vines", hedge = "Hedges & shrubs", flowering = "Flowering shrubs",
         palm = "Palms", shade = "Shade trees", native = "Native & wildlife"
    var id: String { rawValue }
}

/// A tree, shrub or other landscape plant Garden OS knows about: typical size, sun and water needs for Central Florida.
struct LandscapePlant: Identifiable, Hashable {
    let id: String
    let name: String
    let group: PlantGroup
    let kind: PlantKind
    /// Typical mature height and spread in feet, kept in check by normal pruning.
    let heightFt: Double
    let spreadFt: Double
    /// Direct sun it needs to do well.
    let minSunHours: Double
    /// Watering once established, in plain words.
    let water: String
    let tip: String
    /// Other names people search for.
    let aka: String

    static func == (a: LandscapePlant, b: LandscapePlant) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    var searchWords: String { "\(name) \(aka) \(group.rawValue) \(kind.label)".lowercased() }
}

enum LandscapePlants {
    static func plant(_ id: String) -> LandscapePlant? { byID[id] }
    static let byID: [String: LandscapePlant] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    static var sorted: [LandscapePlant] { all.sorted { $0.name < $1.name } }

    /// Matches on the name, other names, group and kind. Empty words match everything.
    static func search(_ text: String) -> [LandscapePlant] {
        let terms = text.lowercased().split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard !terms.isEmpty else { return sorted }
        return sorted.filter { p in terms.allSatisfy { p.searchWords.contains($0) } }
    }

    private static func p(_ id: String, _ name: String, _ group: PlantGroup, _ kind: PlantKind, h: Double, w: Double, sun: Double,
                          water: String, tip: String, aka: String = "") -> LandscapePlant {
        LandscapePlant(id: id, name: name, group: group, kind: kind, heightFt: h, spreadFt: w, minSunHours: sun, water: water, tip: tip, aka: aka)
    }

    static let all: [LandscapePlant] = [
        // Citrus
        p("tangelo", "Tangelo", .citrus, .tree, h: 15, w: 14, sun: 8, water: "Deep soak weekly in dry spells; let the top few inches dry between.",
          tip: "Needs a different citrus nearby to set a full crop (Minneola likes a Temple or Dancy mandarin). Feed citrus fertilizer Feb, May and Aug.", aka: "minneola honeybell citrus"),
        p("orange", "Orange", .citrus, .tree, h: 18, w: 16, sun: 8, water: "Deep soak weekly in dry spells.", tip: "Keep mulch a foot off the trunk; wet bark invites foot rot.", aka: "navel valencia hamlin citrus"),
        p("grapefruit", "Grapefruit", .citrus, .tree, h: 20, w: 18, sun: 8, water: "Deep soak weekly in dry spells.", tip: "Big tree in the end; give it room.", aka: "ruby red citrus"),
        p("lemon", "Lemon", .citrus, .tree, h: 14, w: 12, sun: 8, water: "Deep soak weekly in dry spells.", tip: "Meyer stays small and bears young; cover below 30°F.", aka: "meyer citrus"),
        p("lime", "Lime", .citrus, .tree, h: 12, w: 10, sun: 8, water: "Deep soak weekly in dry spells.", tip: "Key lime is the tenderest citrus; Persian lime takes cold a little better.", aka: "key persian citrus"),
        p("kumquat", "Kumquat", .citrus, .shrub, h: 10, w: 8, sun: 7, water: "Weekly in dry spells.", tip: "Hardiest citrus and happy in a big pot.", aka: "citrus"),
        p("mandarin", "Mandarin / tangerine", .citrus, .tree, h: 14, w: 12, sun: 8, water: "Deep soak weekly in dry spells.", tip: "Satsuma takes the most cold of any sweet citrus.", aka: "satsuma tangerine citrus"),
        // Other fruit
        p("mango", "Mango", .fruit, .tree, h: 25, w: 25, sun: 8, water: "Water young trees weekly; established trees only in long droughts.", tip: "Frost-tender: a bad freeze sets it back years. Condo varieties stay small.", aka: "tropical"),
        p("avocado", "Avocado", .fruit, .tree, h: 25, w: 20, sun: 7, water: "Deep soak weekly; hates wet feet.", tip: "Plant on a mound in sand that drains. Cold-hardy types (Brogdon, Lula) suit Orlando.", aka: "tropical"),
        p("banana", "Banana", .fruit, .shrub, h: 12, w: 8, sun: 7, water: "Thirsty: 1–2 in a week, more in summer.", tip: "Heavy feeder. Each stem fruits once, then the next pup takes over.", aka: "tropical plantain"),
        p("papaya", "Papaya", .fruit, .tree, h: 12, w: 5, sun: 8, water: "Even moisture; never soggy.", tip: "Short-lived (3–4 years) and fast. Plant a few; some are male.", aka: "tropical"),
        p("fig", "Fig", .fruit, .shrub, h: 12, w: 12, sun: 7, water: "Weekly in dry spells; mulch heavily.", tip: "Celeste and Brown Turkey do best here. Root-knot nematodes are the enemy: mulch and compost.", aka: "celeste brown turkey"),
        p("mulberry", "Mulberry", .fruit, .tree, h: 20, w: 20, sun: 6, water: "Drought-tolerant once established.", tip: "Fast, messy and generous. Keep it away from paths and cars.", aka: "everbearing"),
        p("loquat", "Loquat", .fruit, .tree, h: 20, w: 15, sun: 6, water: "Drought-tolerant once established.", tip: "Blooms in fall, fruits in late winter. Easy.", aka: "japanese plum"),
        p("peach", "Peach (low-chill)", .fruit, .tree, h: 12, w: 12, sun: 8, water: "Weekly in dry spells.", tip: "Only low-chill types fruit here (Florida Prince, TropicBeauty, UFSun). Prune open every winter.", aka: "nectarine"),
        p("persimmon", "Persimmon", .fruit, .tree, h: 18, w: 15, sun: 7, water: "Drought-tolerant once established.", tip: "Fuyu is eaten crisp; Hachiya must be soft. Few pests.", aka: "fuyu"),
        p("pomegranate", "Pomegranate", .fruit, .shrub, h: 12, w: 10, sun: 8, water: "Drought-tolerant; even water as fruit sizes.", tip: "Humidity splits fruit; pick early-ripening kinds.", aka: ""),
        p("starfruit", "Starfruit", .fruit, .tree, h: 20, w: 15, sun: 7, water: "Even moisture.", tip: "Tender below 30°F. Shelter it from wind.", aka: "carambola tropical"),
        p("lychee", "Lychee", .fruit, .tree, h: 25, w: 25, sun: 8, water: "Even moisture; mulch.", tip: "Needs a cool, dry winter to flower. Slow to start.", aka: "longan tropical"),
        p("guava", "Guava", .fruit, .shrub, h: 12, w: 12, sun: 8, water: "Weekly in dry spells.", tip: "Fruit flies love it; bag the fruit.", aka: "tropical"),
        // Berries and vines
        p("blueberry", "Blueberry (southern highbush)", .berry, .shrub, h: 6, w: 5, sun: 6, water: "1 in a week; shallow roots dry fast.", tip: "Needs acid soil (pH 4.5–5.5): plant in pine bark, mulch with pine straw. Plant two kinds.", aka: "rabbiteye"),
        p("blackberry", "Blackberry", .berry, .shrub, h: 5, w: 4, sun: 7, water: "1 in a week while fruiting.", tip: "Thornless Florida types (Natchez, Ouachita). Cut fruited canes to the ground.", aka: "bramble"),
        p("muscadine", "Muscadine grape", .berry, .vine, h: 7, w: 12, sun: 8, water: "Drought-tolerant once established.", tip: "The grape that thrives here. Needs a strong trellis and hard winter pruning.", aka: "scuppernong vine"),
        p("passionfruit", "Passion fruit", .berry, .vine, h: 8, w: 10, sun: 7, water: "Even moisture.", tip: "Fast vine for a fence; gulf fritillary caterpillars will share it.", aka: "passion flower vine"),
        p("pineapple", "Pineapple", .berry, .groundcover, h: 3, w: 3, sun: 7, water: "Light; it stores water.", tip: "Root the top of a store pineapple; fruit in about two years.", aka: "bromeliad"),
        // Hedges and shrubs
        p("podocarpus", "Podocarpus", .hedge, .hedge, h: 10, w: 4, sun: 4, water: "Drought-tolerant once established.", tip: "Slow, dense, takes shade and shearing. Yellowing in sand means it wants iron or manganese.", aka: "yew pine japanese yew hedge"),
        p("viburnum", "Viburnum (Walter's / sweet)", .hedge, .hedge, h: 10, w: 6, sun: 4, water: "Weekly in dry spells the first year.", tip: "Fast screening hedge; Walter's is native.", aka: "hedge screen"),
        p("ligustrum", "Ligustrum", .hedge, .hedge, h: 12, w: 8, sun: 5, water: "Drought-tolerant once established.", tip: "Tough as nails; shear after bloom.", aka: "privet hedge"),
        p("boxwood", "Boxwood", .hedge, .shrub, h: 4, w: 4, sun: 4, water: "Weekly in dry spells.", tip: "Formal and slow. Japanese boxwood handles our heat best.", aka: "hedge"),
        p("indianhawthorn", "Indian hawthorn", .hedge, .shrub, h: 4, w: 4, sun: 6, water: "Drought-tolerant once established.", tip: "Low, neat, spring flowers. Leaf spot in wet shade.", aka: "rhaphiolepis"),
        p("clusia", "Clusia", .hedge, .hedge, h: 10, w: 6, sun: 5, water: "Drought-tolerant once established.", tip: "Thick paddle leaves, salt-tolerant, fast privacy.", aka: "pitch apple hedge"),
        p("arecapalm", "Areca palm", .hedge, .palm, h: 15, w: 8, sun: 5, water: "Weekly in dry spells.", tip: "Clumping screen; yellows without manganese and magnesium.", aka: "butterfly palm screen"),
        p("bamboo", "Bamboo (clumping)", .hedge, .hedge, h: 20, w: 8, sun: 5, water: "Thirsty while filling in.", tip: "Only clumping kinds (Bambusa). Running bamboo takes over.", aka: "screen"),
        // Flowering shrubs
        p("hibiscus", "Hibiscus", .flowering, .shrub, h: 8, w: 6, sun: 6, water: "Weekly in dry spells.", tip: "Blooms on new wood; feed often. Whiteflies and aphids love it.", aka: "tropical flower"),
        p("ixora", "Ixora", .flowering, .shrub, h: 5, w: 4, sun: 6, water: "Weekly in dry spells.", tip: "Wants acid soil; yellows next to concrete.", aka: "flower"),
        p("plumbago", "Plumbago", .flowering, .shrub, h: 5, w: 6, sun: 6, water: "Drought-tolerant once established.", tip: "Sky-blue flowers most of the year; cut back hard in late winter.", aka: "flower"),
        p("bougainvillea", "Bougainvillea", .flowering, .vine, h: 12, w: 10, sun: 8, water: "Drought-tolerant; blooms best a little dry.", tip: "Thorny. Flowers on new growth, so prune after each flush.", aka: "vine flower"),
        p("jasmine", "Confederate jasmine", .flowering, .vine, h: 10, w: 6, sun: 5, water: "Drought-tolerant once established.", tip: "Fragrant fence cover; also a ground cover.", aka: "star jasmine vine"),
        p("croton", "Croton", .flowering, .shrub, h: 6, w: 4, sun: 6, water: "Weekly in dry spells.", tip: "Color comes with sun. Tender below 35°F.", aka: "foliage"),
        p("firebush", "Firebush", .native, .shrub, h: 8, w: 6, sun: 6, water: "Drought-tolerant once established.", tip: "Native; hummingbirds and butterflies all summer. Dies back in a freeze and returns.", aka: "hamelia native flower"),
        // Palms
        p("sabalpalm", "Sabal (cabbage) palm", .palm, .palm, h: 30, w: 12, sun: 6, water: "None once established.", tip: "The state tree. Leave the green fronds on.", aka: "cabbage palm native"),
        p("queenpalm", "Queen palm", .palm, .palm, h: 35, w: 20, sun: 7, water: "Weekly the first year.", tip: "Fast and graceful; needs palm fertilizer or the fronds frizzle.", aka: ""),
        p("foxtailpalm", "Foxtail palm", .palm, .palm, h: 25, w: 15, sun: 7, water: "Weekly the first year.", tip: "Self-cleaning; tender in a hard freeze.", aka: ""),
        p("pygmydate", "Pygmy date palm", .palm, .palm, h: 10, w: 8, sun: 5, water: "Weekly in dry spells.", tip: "Small, often sold triple-trunked. Sharp spines at the frond base.", aka: "phoenix roebelenii"),
        // Shade trees
        p("liveoak", "Live oak", .shade, .tree, h: 50, w: 60, sun: 6, water: "None once established.", tip: "Huge in time. Nothing fruits under it; plan for shade.", aka: "oak native"),
        p("magnolia", "Southern magnolia", .shade, .tree, h: 40, w: 25, sun: 6, water: "Weekly the first two years.", tip: "Evergreen, fragrant, drops leaves all year.", aka: "native"),
        p("crapemyrtle", "Crape myrtle", .flowering, .tree, h: 20, w: 15, sun: 7, water: "Drought-tolerant once established.", tip: "Don't top it. Summer flowers, winter bark.", aka: "crepe myrtle flower"),
        p("baldcypress", "Bald cypress", .native, .tree, h: 50, w: 25, sun: 6, water: "Loves wet feet; fine when dry too.", tip: "Native; deciduous; knees only in standing water.", aka: "native"),
        p("redmaple", "Red maple", .shade, .tree, h: 40, w: 30, sun: 6, water: "Likes moist ground.", tip: "Native; fall color in January.", aka: "native"),
        p("simpsonstopper", "Simpson's stopper", .native, .shrub, h: 10, w: 8, sun: 5, water: "Drought-tolerant once established.", tip: "Native hedge or small tree; birds eat the berries.", aka: "native hedge"),
        p("beautyberry", "American beautyberry", .native, .shrub, h: 6, w: 6, sun: 4, water: "None once established.", tip: "Native; purple berries in fall; cut back in winter.", aka: "native wildlife"),
        p("coontie", "Coontie", .native, .groundcover, h: 3, w: 4, sun: 3, water: "None once established.", tip: "Native cycad; host plant of the atala butterfly; grows in deep shade.", aka: "native shade"),
        p("other", "Something else", .shade, .shrub, h: 6, w: 5, sun: 6, water: "Write down what it needs in the notes.", tip: "Give it a name, a kind and a size, and Garden OS will keep it on the map.", aka: "custom unknown"),
    ]
}
