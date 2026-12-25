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
    /// One word for lists: "Hedge", not "Hedge (a run of shrubs)".
    var shortLabel: String {
        switch self {
        case .tree: "Tree"
        case .shrub: "Shrub"
        case .hedge: "Hedge"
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
         palm = "Palms", tropical = "Tropical foliage", fern = "Ferns", ground = "Ground covers & grasses", succulent = "Succulents & cycads",
         shade = "Shade trees", native = "Native & wildlife"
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

    var searchWords: String { "\(name) \(aka) \(group.rawValue) \(kind.label) \(PlantTraits.of(self).tags.map(\.rawValue).joined(separator: " "))".lowercased() }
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
        p("lemon", "Lemon", .citrus, .tree, h: 14, w: 12, sun: 8, water: "Deep soak weekly in dry spells.", tip: "Eureka and Lisbon are the true sour lemons: vigorous and thorny. Cover below 30°F.", aka: "eureka lisbon citrus"),
        p("meyerlemon", "Meyer lemon", .citrus, .shrub, h: 10, w: 8, sun: 7, water: "Deep soak weekly in dry spells.", tip: "Sweeter, thin-skinned and small enough for a big pot. Bears young and nearly year-round.", aka: "improved meyer lemon tree citrus"),
        p("ponderosalemon", "Ponderosa lemon", .citrus, .shrub, h: 12, w: 10, sun: 8, water: "Deep soak weekly in dry spells.", tip: "Grapefruit-sized lemons on a thorny bush. More cold-tender than Meyer.", aka: "giant lemon tree citrus"),
        p("calamondin", "Calamondin", .citrus, .shrub, h: 10, w: 6, sun: 7, water: "Weekly in dry spells.", tip: "Small sour orange fruit most of the year; very cold-hardy and good in a pot.", aka: "calamansi citrus"),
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
        p("olive", "Olive", .fruit, .tree, h: 20, w: 15, sun: 8, water: "Drought-tolerant once established; hates wet feet.", tip: "Arbequina is the kind that fruits best here, but crops are light: our winters are too mild and summers too wet. Lovely silver tree either way.", aka: "arbequina mission olea"),
        p("dragonfruit", "Dragon fruit", .fruit, .vine, h: 8, w: 6, sun: 7, water: "Light; weekly in dry spells while fruiting.", tip: "A climbing cactus: give it a stout post to hang from. Cover in a freeze.", aka: "pitaya pitahaya cactus"),
        p("barbadoscherry", "Barbados cherry", .fruit, .shrub, h: 10, w: 8, sun: 7, water: "Weekly in dry spells.", tip: "Tart red cherries loaded with vitamin C, several crops a year.", aka: "acerola"),
        p("jaboticaba", "Jaboticaba", .fruit, .tree, h: 15, w: 12, sun: 6, water: "Even moisture; never let it dry out.", tip: "Grape-like fruit right on the trunk. Slow: years before the first crop.", aka: "brazilian grape tree"),
        p("sugarapple", "Sugar apple / atemoya", .fruit, .tree, h: 15, w: 15, sun: 8, water: "Weekly in dry spells.", tip: "Drops its leaves in winter. Hand-pollinate for a good set.", aka: "annona custard apple sweetsop"),
        p("moringa", "Moringa", .fruit, .tree, h: 20, w: 10, sun: 8, water: "Drought-tolerant once established.", tip: "Grows 10 ft a year. Cut it to waist height each spring to keep the leaves in reach.", aka: "drumstick tree"),
        p("sugarcane", "Sugarcane", .fruit, .shrub, h: 10, w: 4, sun: 8, water: "Thirsty: 1–2 in a week.", tip: "Plant a cane section on its side in spring; cut in late fall.", aka: "cane grass"),
        p("coffee", "Coffee", .fruit, .shrub, h: 8, w: 5, sun: 3, water: "Even moisture.", tip: "Wants shade and shelter; cover below 35°F.", aka: "arabica"),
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
        p("clusia", "Clusia", .hedge, .hedge, h: 10, w: 6, sun: 5, water: "Drought-tolerant once established.", tip: "The small-leaf hedge kind. Thick paddle leaves, salt-tolerant, fast privacy. The big tree kind is listed as Autograph tree.", aka: "small leaf clusia guttifera pitch apple hedge"),
        p("arecapalm", "Areca palm", .hedge, .palm, h: 15, w: 8, sun: 5, water: "Weekly in dry spells.", tip: "Clumping screen; yellows without manganese and magnesium.", aka: "butterfly palm screen"),
        p("bamboo", "Bamboo (clumping)", .hedge, .hedge, h: 20, w: 8, sun: 5, water: "Thirsty while filling in.", tip: "Only clumping kinds (Bambusa). Running bamboo takes over.", aka: "screen"),
        p("scheffleraarboricola", "Dwarf schefflera (arboricola)", .hedge, .shrub, h: 8, w: 5, sun: 3, water: "Weekly in dry spells.", tip: "Green or gold-splashed 'Trinette'. Takes sun or shade and hard shearing.", aka: "umbrella plant trinette hedge"),
        p("ficushedge", "Ficus hedge", .hedge, .hedge, h: 15, w: 6, sun: 5, water: "Weekly in dry spells.", tip: "Fast and dense, but whiteflies strip it and the roots lift paving. Keep it away from pipes and the house.", aka: "weeping fig benjamina green island"),
        p("loropetalum", "Loropetalum", .hedge, .shrub, h: 6, w: 5, sun: 5, water: "Weekly in dry spells.", tip: "Purple leaves, pink fringe flowers. Wants acid soil.", aka: "chinese fringe flower"),
        p("pittosporum", "Pittosporum", .hedge, .shrub, h: 8, w: 6, sun: 4, water: "Drought-tolerant once established.", tip: "Variegated kind brightens shade. Rots in wet ground.", aka: "mock orange hedge"),
        p("waxmyrtle", "Wax myrtle", .native, .shrub, h: 15, w: 10, sun: 5, water: "None once established.", tip: "Native, fast screen; birds love the berries. Brittle in storms.", aka: "southern bayberry native hedge"),
        p("yaupon", "Yaupon holly", .native, .shrub, h: 15, w: 8, sun: 4, water: "None once established.", tip: "Native. Dwarf kinds make a 3 ft mound; weeping and upright kinds make small trees.", aka: "dwarf schillings holly native hedge"),
        p("copperleaf", "Copperleaf", .hedge, .shrub, h: 6, w: 5, sun: 5, water: "Weekly in dry spells.", tip: "Red and bronze leaves. Tender below 35°F; comes back from the roots.", aka: "acalypha foliage"),
        p("eugenia", "Eugenia", .hedge, .hedge, h: 12, w: 4, sun: 5, water: "Weekly in dry spells.", tip: "Glossy topiary and hedge plant with red new growth.", aka: "syzygium brush cherry topiary hedge"),
        // Flowering shrubs
        p("hibiscus", "Hibiscus", .flowering, .shrub, h: 8, w: 6, sun: 6, water: "Weekly in dry spells.", tip: "Blooms on new wood; feed often. Whiteflies and aphids love it.", aka: "tropical flower"),
        p("ixora", "Ixora", .flowering, .shrub, h: 5, w: 4, sun: 6, water: "Weekly in dry spells.", tip: "Wants acid soil; yellows next to concrete.", aka: "flower"),
        p("plumbago", "Plumbago", .flowering, .shrub, h: 5, w: 6, sun: 6, water: "Drought-tolerant once established.", tip: "Sky-blue flowers most of the year; cut back hard in late winter.", aka: "flower"),
        p("bougainvillea", "Bougainvillea", .flowering, .vine, h: 12, w: 10, sun: 8, water: "Drought-tolerant; blooms best a little dry.", tip: "Thorny. Flowers on new growth, so prune after each flush.", aka: "vine flower"),
        p("jasmine", "Confederate jasmine", .flowering, .vine, h: 10, w: 6, sun: 5, water: "Drought-tolerant once established.", tip: "Fragrant fence cover; also a ground cover.", aka: "star jasmine vine"),
        p("croton", "Croton", .flowering, .shrub, h: 6, w: 4, sun: 6, water: "Weekly in dry spells.", tip: "Color comes with sun. Tender below 35°F.", aka: "foliage"),
        p("azalea", "Azalea", .flowering, .shrub, h: 5, w: 5, sun: 3, water: "1 in a week; shallow roots dry fast.", tip: "Wants acid soil and filtered shade under pines or oaks. Prune right after bloom.", aka: "formosa flower"),
        p("gardenia", "Gardenia", .flowering, .shrub, h: 6, w: 5, sun: 5, water: "Even moisture.", tip: "Buy one grafted for Florida sand, or nematodes get it. Yellow leaves mean it wants iron.", aka: "cape jasmine fragrant flower"),
        p("camellia", "Camellia", .flowering, .shrub, h: 10, w: 6, sun: 3, water: "Weekly in dry spells.", tip: "Winter flowers in part shade. Sasanqua kinds take more sun.", aka: "sasanqua japonica flower"),
        p("oleander", "Oleander", .flowering, .shrub, h: 12, w: 8, sun: 7, water: "Drought-tolerant once established.", tip: "Every part is poisonous to people and pets. Orange caterpillars can strip it.", aka: "flower"),
        p("jatropha", "Jatropha", .flowering, .shrub, h: 10, w: 8, sun: 6, water: "Drought-tolerant once established.", tip: "Red flowers all year for butterflies. Sap and seeds are poisonous.", aka: "peregrina flower"),
        p("duranta", "Duranta (golden dewdrop)", .flowering, .shrub, h: 10, w: 8, sun: 6, water: "Weekly in dry spells.", tip: "Purple flowers then gold berries (poisonous). 'Gold Mound' is the low yellow-leaved kind.", aka: "gold mound sky flower"),
        p("thryallis", "Thryallis", .flowering, .shrub, h: 6, w: 5, sun: 6, water: "Drought-tolerant once established.", tip: "Yellow flowers most of the year with almost no care.", aka: "galphimia flower"),
        p("pentas", "Pentas", .flowering, .shrub, h: 3, w: 2, sun: 5, water: "Weekly in dry spells.", tip: "The best butterfly and hummingbird flower for the money. Tall old-fashioned red is the favorite.", aka: "butterfly flower"),
        p("lantana", "Lantana", .flowering, .groundcover, h: 2, w: 4, sun: 7, water: "Drought-tolerant once established.", tip: "Buy sterile kinds ('Bloomify', 'Gold Mound'); the common one seeds into wild land.", aka: "butterfly flower"),
        p("firecracker", "Firecracker plant", .flowering, .shrub, h: 4, w: 5, sun: 6, water: "Drought-tolerant once established.", tip: "Arching stems of red tubes; hummingbirds work it all day.", aka: "russelia coral plant flower"),
        p("angeltrumpet", "Angel's trumpet", .flowering, .shrub, h: 10, w: 8, sun: 5, water: "Thirsty; wilts to tell you.", tip: "Huge hanging night-scented flowers. Every part is poisonous.", aka: "brugmansia flower"),
        p("plumeria", "Plumeria", .flowering, .tree, h: 15, w: 12, sun: 7, water: "Light; none while bare in winter.", tip: "Bare sticks in winter. A cut branch dried for a week roots in sand. Cover in a freeze.", aka: "frangipani lei flower"),
        p("rose", "Rose", .flowering, .shrub, h: 5, w: 4, sun: 7, water: "1 in a week at the roots, not the leaves.", tip: "Knock Out and old garden roses shrug off our black spot. Others need Fortuniana roots to last.", aka: "knockout drift flower"),
        p("hydrangea", "Hydrangea", .flowering, .shrub, h: 5, w: 5, sun: 3, water: "Thirsty; wilts by afternoon.", tip: "Morning sun only. Oakleaf hydrangea is native and tougher.", aka: "oakleaf flower"),
        p("tibouchina", "Princess flower", .flowering, .shrub, h: 10, w: 6, sun: 6, water: "Weekly in dry spells.", tip: "Royal-purple flowers on velvet leaves. Wants acid soil.", aka: "tibouchina glory bush"),
        p("mandevilla", "Mandevilla", .flowering, .vine, h: 8, w: 4, sun: 6, water: "Weekly in dry spells.", tip: "Pink, red or white trumpets on a mailbox or trellis. Tender in a freeze.", aka: "dipladenia vine flower"),
        p("allamanda", "Allamanda", .flowering, .vine, h: 10, w: 6, sun: 7, water: "Weekly in dry spells.", tip: "Big yellow trumpets. Bush and vine kinds; sap irritates skin.", aka: "golden trumpet vine flower"),
        p("bottlebrush", "Bottlebrush", .flowering, .tree, h: 15, w: 10, sun: 7, water: "Drought-tolerant once established.", tip: "Red brushes for hummingbirds. Weeping kind is the graceful one.", aka: "callistemon flower"),
        p("tabebuia", "Trumpet tree (tabebuia)", .flowering, .tree, h: 25, w: 20, sun: 7, water: "Drought-tolerant once established.", tip: "Bare, then solid yellow or pink in March. Brittle wood.", aka: "yellow pink tab handroanthus"),
        p("jacaranda", "Jacaranda", .flowering, .tree, h: 40, w: 40, sun: 7, water: "Drought-tolerant once established.", tip: "Purple cloud in May. Big, brittle and messy: not next to the house.", aka: "flower"),
        p("milkweed", "Milkweed", .native, .shrub, h: 3, w: 2, sun: 6, water: "Weekly in dry spells.", tip: "The monarch host plant. Cut tropical milkweed to the ground each fall, or plant native kinds.", aka: "asclepias monarch butterfly native"),
        p("firebush", "Firebush", .native, .shrub, h: 8, w: 6, sun: 6, water: "Drought-tolerant once established.", tip: "Native; hummingbirds and butterflies all summer. Dies back in a freeze and returns.", aka: "hamelia native flower"),
        // Palms
        p("sabalpalm", "Sabal (cabbage) palm", .palm, .palm, h: 30, w: 12, sun: 6, water: "None once established.", tip: "The state tree. Leave the green fronds on.", aka: "cabbage palm native"),
        p("queenpalm", "Queen palm", .palm, .palm, h: 35, w: 20, sun: 7, water: "Weekly the first year.", tip: "Fast and graceful; needs palm fertilizer or the fronds frizzle.", aka: ""),
        p("foxtailpalm", "Foxtail palm", .palm, .palm, h: 25, w: 15, sun: 7, water: "Weekly the first year.", tip: "Self-cleaning; tender in a hard freeze.", aka: ""),
        p("pygmydate", "Pygmy date palm", .palm, .palm, h: 10, w: 8, sun: 5, water: "Weekly in dry spells.", tip: "Small, often sold triple-trunked. Sharp spines at the frond base.", aka: "phoenix roebelenii"),
        p("ladypalm", "Lady palm", .palm, .palm, h: 8, w: 5, sun: 2, water: "Weekly in dry spells.", tip: "Slow clump of thin canes for deep shade. Burns in full sun.", aka: "rhapis shade"),
        p("catpalm", "Cat palm", .palm, .palm, h: 6, w: 5, sun: 2, water: "Even moisture.", tip: "Soft, trunkless clump for shade.", aka: "chamaedorea cataractarum shade"),
        p("christmaspalm", "Christmas palm", .palm, .palm, h: 20, w: 8, sun: 6, water: "Weekly in dry spells.", tip: "Neat small palm with red winter fruit. Tender: a hard freeze can kill it in Orlando.", aka: "adonidia manila"),
        p("bismarck", "Bismarck palm", .palm, .palm, h: 40, w: 18, sun: 8, water: "None once established.", tip: "Huge silver fans. Needs a 20 ft circle; never move it once planted.", aka: "silver fan"),
        p("sylvester", "Sylvester date palm", .palm, .palm, h: 40, w: 14, sun: 8, water: "Drought-tolerant once established.", tip: "The diamond-cut trunk palm. Long spines at the frond bases.", aka: "phoenix sylvestris silver date"),
        p("pindo", "Pindo (jelly) palm", .palm, .palm, h: 15, w: 12, sun: 6, water: "Drought-tolerant once established.", tip: "Blue-gray arching fronds; very cold-hardy; the orange fruit makes jelly.", aka: "butia jelly"),
        p("chinesefan", "Chinese fan palm", .palm, .palm, h: 25, w: 12, sun: 4, water: "Drought-tolerant once established.", tip: "Drooping fan tips. Takes shade when young; seeds around.", aka: "livistona fountain"),
        p("europeanfan", "European fan palm", .palm, .palm, h: 10, w: 8, sun: 5, water: "Drought-tolerant once established.", tip: "Slow, clumping, cold-hardy. Thorny stems.", aka: "chamaerops mediterranean"),
        p("sawpalmetto", "Saw palmetto", .palm, .palm, h: 6, w: 8, sun: 4, water: "None once established.", tip: "Native and nearly indestructible. Silver form is the showy one. Saw-toothed stems.", aka: "serenoa native"),
        p("fishtailpalm", "Fishtail palm", .palm, .palm, h: 20, w: 10, sun: 4, water: "Weekly in dry spells.", tip: "Clumping screen with jagged leaflets. The fruit burns skin: cut flower stalks off.", aka: "caryota screen"),
        p("travelerspalm", "Traveler's palm", .tropical, .palm, h: 25, w: 15, sun: 6, water: "Weekly in dry spells.", tip: "A giant flat fan of banana-like leaves; not a true palm. Needs shelter from wind and frost.", aka: "ravenala travellers fan banana"),
        // Tropical foliage
        p("monstera", "Monstera", .tropical, .vine, h: 8, w: 6, sun: 2, water: "Weekly in dry spells; let the top dry between.", tip: "Bright shade, never afternoon sun. Give it a trunk or post to climb and the leaves get bigger and more split. Cover below 32°F.", aka: "swiss cheese plant deliciosa split leaf philodendron"),
        p("alocasiaodora", "Alocasia odora", .tropical, .shrub, h: 6, w: 4, sun: 3, water: "Even moisture; thirsty in summer.", tip: "The upright elephant ear: leaves point at the sky. Frost melts the leaves, and it regrows from the trunk. Sap irritates skin.", aka: "elephant ear night scented lily upright giant taro"),
        p("elephantear", "Elephant ear", .tropical, .shrub, h: 5, w: 4, sun: 3, water: "Thirsty; fine in wet ground.", tip: "Leaves that hang point-down are colocasia; point-up are alocasia. Keep green wild taro out of ponds and ditches, where it takes over.", aka: "colocasia alocasia taro black magic"),
        p("aglaonema", "Aglaonema", .tropical, .groundcover, h: 2.5, w: 2.5, sun: 1, water: "Let the top inch dry; rots if kept wet.", tip: "Full shade only: sun bleaches the leaves. The pink and red kinds are the most cold-tender; cover below 45°F.", aka: "chinese evergreen silver bay shade"),
        p("tiplant", "Ti plant", .tropical, .shrub, h: 6, w: 3, sun: 3, water: "Weekly in dry spells.", tip: "Best color in bright shade or morning sun. When it gets leggy, cut a cane off and push it in the ground: both pieces grow.", aka: "cordyline fruticosa hawaiian good luck red sister"),
        p("ornamentalbanana", "Wild / ornamental banana", .tropical, .shrub, h: 14, w: 8, sun: 6, water: "Thirsty: 1–2 in a week, more in summer.", tip: "Grown for the leaves; fruit is small and seedy. Thin the clump to three or four stems. Frost browns it and it comes back.", aka: "musa balbisiana basjoo red abyssinian ensete blood banana tropical"),
        p("whitebird", "White bird of paradise", .tropical, .shrub, h: 20, w: 10, sun: 5, water: "Weekly in dry spells.", tip: "Often called wild banana. Gets as tall as the house; leaves shred in wind, so give it a sheltered corner.", aka: "wild banana giant strelitzia nicolai"),
        p("orangebird", "Bird of paradise", .tropical, .shrub, h: 4, w: 4, sun: 5, water: "Drought-tolerant once established.", tip: "Orange crane flowers. Blooms best a little crowded and with at least half a day of sun.", aka: "orange strelitzia reginae crane flower"),
        p("selloum", "Split-leaf philodendron", .tropical, .shrub, h: 6, w: 8, sun: 3, water: "Weekly in dry spells.", tip: "Grows a trunk and sprawls. Give it room; takes more cold than most tropicals.", aka: "selloum tree philodendron hope thaumatophyllum"),
        p("xanadu", "Philodendron 'Xanadu'", .tropical, .shrub, h: 3, w: 4, sun: 3, water: "Weekly in dry spells.", tip: "A tidy low mound for shade to part sun.", aka: "dwarf philodendron"),
        p("heliconia", "Heliconia", .tropical, .shrub, h: 6, w: 4, sun: 4, water: "Even moisture.", tip: "Lobster-claw flowers. Spreads by runners. Cut each stem to the ground after it blooms.", aka: "lobster claw parrot flower"),
        p("ginger", "Ginger (ornamental)", .tropical, .shrub, h: 6, w: 4, sun: 3, water: "Even moisture.", tip: "Shell, butterfly, red and variegated gingers all want part shade. Cut the old canes out in spring.", aka: "shell butterfly red variegated alpinia hedychium costus turmeric"),
        p("canna", "Canna", .tropical, .shrub, h: 5, w: 3, sun: 6, water: "Thirsty; fine in wet ground.", tip: "Leaf-roller caterpillars glue the leaves shut: cut the damaged stalks to the ground.", aka: "canna lily flower"),
        p("crinum", "Crinum lily", .tropical, .shrub, h: 4, w: 4, sun: 4, water: "Drought-tolerant once established.", tip: "A big bulb that lives for generations. Red-leaved 'Queen Emma' is the showy one.", aka: "queen emma swamp string lily"),
        p("dracaena", "Dracaena", .tropical, .shrub, h: 8, w: 3, sun: 3, water: "Let it dry between waterings.", tip: "Corn plant, dragon tree and 'Janet Craig'. Bright shade. Cut the top off to make it branch.", aka: "corn plant dragon tree marginata fragrans janet craig song of india"),
        p("schefflera", "Schefflera (umbrella tree)", .tropical, .tree, h: 20, w: 12, sun: 4, water: "Drought-tolerant once established.", tip: "The big umbrella tree seeds into wild land in Florida. Better to plant the dwarf kind.", aka: "umbrella tree octopus actinophylla amate"),
        p("rubbertree", "Rubber tree / fiddle-leaf fig", .tropical, .tree, h: 30, w: 25, sun: 5, water: "Drought-tolerant once established.", tip: "A houseplant that becomes a giant outdoors, with roots that lift slabs. Keep it in a pot or 30 ft from anything.", aka: "ficus elastica lyrata fiddle leaf"),
        p("peacelily", "Peace lily", .tropical, .groundcover, h: 3, w: 3, sun: 1, water: "Thirsty; it droops to tell you.", tip: "Deep shade. Cover below 40°F.", aka: "spathiphyllum shade"),
        p("dieffenbachia", "Dumb cane", .tropical, .shrub, h: 5, w: 3, sun: 1, water: "Let the top inch dry.", tip: "Shade. The sap burns mouths: keep it away from pets and small children.", aka: "dieffenbachia shade"),
        p("calathea", "Calathea / prayer plant", .tropical, .groundcover, h: 2.5, w: 2.5, sun: 1, water: "Even moisture.", tip: "Patterned leaves for deep, sheltered shade. Brown edges mean dry air or sun.", aka: "maranta rattlesnake peacock plant shade"),
        p("caladium", "Caladium", .tropical, .groundcover, h: 2, w: 2, sun: 2, water: "Even moisture while in leaf.", tip: "Vanishes in winter and returns in April. Mark the spot so you don't dig it up.", aka: "angel wings bulb shade"),
        p("bromeliad", "Bromeliad", .tropical, .groundcover, h: 2, w: 2, sun: 2, water: "Fill the cup; little else.", tip: "Flush the cups with the hose weekly so mosquitoes don't breed in them.", aka: "neoregelia aechmea guzmania air plant"),
        p("castiron", "Cast iron plant", .tropical, .groundcover, h: 2.5, w: 2.5, sun: 1, water: "Drought-tolerant once established.", tip: "For the darkest dry shade where nothing else lives. Sun scorches it.", aka: "aspidistra shade"),
        p("pothos", "Pothos", .tropical, .vine, h: 1, w: 6, sun: 1, water: "Let it dry between waterings.", tip: "Fine as a ground cover in shade, but keep it off trees: once it climbs, the leaves get huge and it smothers the tree.", aka: "devils ivy epipremnum golden shade"),
        // Ferns
        p("bostonfern", "Boston / sword fern", .fern, .groundcover, h: 3, w: 3, sun: 1, water: "Even moisture.", tip: "Spreads by runners. If you dig up round marble-sized tubers, it is the invasive look-alike: pull it and bag it.", aka: "nephrolepis sword fern shade"),
        p("kimberlyqueen", "Kimberly Queen fern", .fern, .groundcover, h: 3, w: 3, sun: 2, water: "Even moisture.", tip: "Upright, neat, and takes more sun than a Boston fern.", aka: "australian sword fern shade"),
        p("machofern", "Macho fern", .fern, .groundcover, h: 4, w: 6, sun: 2, water: "Even moisture.", tip: "The giant one: fronds 4–6 ft long. Fills a shady corner fast.", aka: "giant sword fern broad shade"),
        p("hollyfern", "Holly fern", .fern, .groundcover, h: 2, w: 3, sun: 1, water: "Weekly in dry spells.", tip: "Glossy and tough; the best fern for dry shade under oaks.", aka: "cyrtomium shade"),
        p("autumnfern", "Autumn fern", .fern, .groundcover, h: 2, w: 2, sun: 1, water: "Even moisture.", tip: "New fronds come up copper-red.", aka: "dryopteris shade"),
        p("staghorn", "Staghorn fern", .fern, .shrub, h: 3, w: 4, sun: 2, water: "Soak weekly in dry spells.", tip: "Hangs from a tree or board, not in soil. Bring it in or cover below 40°F.", aka: "platycerium elkhorn hanging"),
        p("birdsnest", "Bird's nest fern", .fern, .groundcover, h: 3, w: 3, sun: 1, water: "Even moisture; water the soil, not the center.", tip: "Wide apple-green rosette for deep shade.", aka: "asplenium shade"),
        p("treefern", "Australian tree fern", .fern, .tree, h: 15, w: 12, sun: 2, water: "Thirsty; wet the trunk too.", tip: "Needs shade, shelter and steady water. The hairs on the stems itch.", aka: "cyathea sphaeropteris cooperi shade"),
        p("foxtailfern", "Foxtail / asparagus fern", .fern, .groundcover, h: 2, w: 3, sun: 3, water: "Drought-tolerant once established.", tip: "Not a true fern. Foxtail stays put; the loose trailing kind (Sprenger's) is invasive here.", aka: "asparagus meyeri sprengeri"),
        p("maidenhair", "Maidenhair fern", .fern, .groundcover, h: 1.5, w: 1.5, sun: 1, water: "Never let it dry out.", tip: "Delicate; likes limestone and constant damp shade.", aka: "adiantum shade"),
        p("leatherleaf", "Leatherleaf fern", .fern, .groundcover, h: 3, w: 3, sun: 1, water: "Weekly in dry spells.", tip: "The florist's fern; dark, stiff and long-lasting in shade.", aka: "rumohra florist shade"),
        p("cinnamonfern", "Cinnamon / royal fern", .fern, .groundcover, h: 4, w: 3, sun: 2, water: "Likes wet ground.", tip: "Native ferns for a low wet spot. They die back in winter.", aka: "osmunda native wet"),
        // Ground covers and grasses
        p("inchplant", "Inch plant (wandering Jew)", .ground, .groundcover, h: 1, w: 3, sun: 2, water: "Weekly in dry spells.", tip: "Purple-and-silver striped trailer. Any broken piece roots where it lands, so edge it. Pull the plain green small-leaved kind: it's invasive. Sap can make skin and dogs itch.", aka: "wandering jew dude tradescantia zebrina spiderwort"),
        p("purpleheart", "Purple heart", .ground, .groundcover, h: 1, w: 2, sun: 5, water: "Drought-tolerant once established.", tip: "Deepest purple in full sun. Cut back when leggy and stick the pieces in the ground.", aka: "purple queen tradescantia pallida setcreasea wandering jew"),
        p("oysterplant", "Oyster plant", .ground, .groundcover, h: 1, w: 1.5, sun: 3, water: "Drought-tolerant once established.", tip: "The tall kind is invasive in Florida; plant only the dwarf or tricolor kinds. Sap irritates skin.", aka: "moses in the cradle boat lily tradescantia spathacea rhoeo"),
        p("liriope", "Liriope", .ground, .groundcover, h: 1.5, w: 1.5, sun: 2, water: "Drought-tolerant once established.", tip: "Grassy edging for sun or shade. Mow or shear in February before new growth.", aka: "lilyturf monkey grass border evergreen giant"),
        p("mondograss", "Mondo grass", .ground, .groundcover, h: 0.5, w: 1, sun: 1, water: "Weekly in dry spells.", tip: "Dark, fine and slow, for shade where lawn won't grow.", aka: "dwarf mondo ophiopogon"),
        p("asiaticjasmine", "Asiatic jasmine", .ground, .groundcover, h: 1, w: 4, sun: 2, water: "Drought-tolerant once established.", tip: "The toughest lawn substitute for sun or shade. Edge it or it keeps going.", aka: "minima jasmine"),
        p("perennialpeanut", "Perennial peanut", .ground, .groundcover, h: 0.5, w: 4, sun: 6, water: "Drought-tolerant once established.", tip: "Yellow flowers, feeds itself, takes light foot traffic. Thins out in shade.", aka: "arachis lawn"),
        p("sunshinemimosa", "Sunshine mimosa", .native, .groundcover, h: 0.5, w: 6, sun: 6, water: "None once established.", tip: "Native; pink powderpuffs; leaves fold when touched. Runs far, so give it edges.", aka: "powderpuff sensitive plant native lawn"),
        p("bluedaze", "Blue daze", .ground, .groundcover, h: 1, w: 3, sun: 6, water: "Weekly in dry spells.", tip: "True-blue flowers that close by afternoon. Rots if kept wet.", aka: "evolvulus flower"),
        p("mexicanheather", "Mexican heather", .ground, .groundcover, h: 1.5, w: 2, sun: 5, water: "Weekly in dry spells.", tip: "Tiny purple flowers all year; bees love it.", aka: "cuphea false heather"),
        p("bulbine", "Bulbine", .ground, .groundcover, h: 1.5, w: 2, sun: 6, water: "None once established.", tip: "Orange or yellow flower spikes in the hottest, driest spot.", aka: "succulent flower"),
        p("africaniris", "African iris", .ground, .groundcover, h: 3, w: 2, sun: 5, water: "Drought-tolerant once established.", tip: "Leave the flower stalks: they bloom again from the same stem.", aka: "dietes fortnight lily"),
        p("agapanthus", "Agapanthus", .ground, .groundcover, h: 2, w: 2, sun: 5, water: "Weekly in dry spells.", tip: "Blue globes in early summer; blooms best a little crowded.", aka: "lily of the nile"),
        p("societygarlic", "Society garlic", .ground, .groundcover, h: 1.5, w: 1.5, sun: 6, water: "Drought-tolerant once established.", tip: "Lavender flowers, garlic smell when brushed.", aka: "tulbaghia"),
        p("flaxlily", "Flax lily", .ground, .groundcover, h: 2, w: 2, sun: 3, water: "Drought-tolerant once established.", tip: "White-striped blades that light up shade.", aka: "dianella variegated"),
        p("muhlygrass", "Muhly grass", .native, .groundcover, h: 3, w: 3, sun: 7, water: "None once established.", tip: "Native; pink haze in October. Cut back in late winter.", aka: "pink muhly native ornamental grass"),
        p("fakahatchee", "Fakahatchee grass", .native, .groundcover, h: 5, w: 5, sun: 4, water: "Likes moist ground; fine when dry.", tip: "Big native fountain of green; takes part shade.", aka: "gamagrass tripsacum native ornamental grass"),
        p("lemongrass", "Lemongrass", .ground, .groundcover, h: 4, w: 3, sun: 7, water: "Weekly in dry spells.", tip: "Cooking grass that doubles as an ornamental clump. Divide every couple of years.", aka: "citronella grass herb"),
        // Succulents and cycads
        p("ponytail", "Ponytail palm", .succulent, .palm, h: 12, w: 6, sun: 5, water: "Very little: the swollen base stores water.", tip: "Not a true palm but a succulent. Too much water rots it. Slow; fine in a pot for decades.", aka: "pony tail palm beaucarnea elephant foot bottle palm"),
        p("sago", "Sago palm", .succulent, .palm, h: 6, w: 6, sun: 4, water: "Drought-tolerant once established.", tip: "A cycad, not a palm. Every part, the seeds most of all, is deadly to dogs. White crust on the leaves is cycad scale.", aka: "king queen sago cycas cycad"),
        p("cardboardpalm", "Cardboard palm", .succulent, .groundcover, h: 4, w: 6, sun: 4, water: "None once established.", tip: "A stiff, wide cycad. Seeds are poisonous to pets.", aka: "zamia furfuracea cycad cardboard plant"),
        p("agave", "Agave", .succulent, .shrub, h: 4, w: 5, sun: 6, water: "None once established.", tip: "Needs sand that drains. Clip the needle tips near paths. Blooms once, then dies and leaves pups.", aka: "century plant blue foxtail"),
        p("aloe", "Aloe", .succulent, .groundcover, h: 2, w: 2, sun: 5, water: "Little; rots if kept wet.", tip: "Orange winter flower spikes for hummingbirds. Pups pull apart easily.", aka: "aloe vera burn plant"),
        p("yucca", "Yucca", .succulent, .shrub, h: 10, w: 4, sun: 6, water: "None once established.", tip: "Spineless yucca is the safe one near paths; Spanish bayonet is a native with dagger tips.", aka: "spineless spanish bayonet adams needle"),
        p("snakeplant", "Snake plant", .succulent, .groundcover, h: 3, w: 2, sun: 1, water: "Very little.", tip: "Takes anything from deep shade to sun. Spreads by runners and is hard to remove: keep it in a pot or inside an edging.", aka: "sansevieria mother in law tongue dracaena trifasciata"),
        p("desertrose", "Desert rose", .succulent, .shrub, h: 4, w: 3, sun: 7, water: "Little; none in winter.", tip: "Best in a pot of gritty mix. Rots in our summer rains if planted in the ground.", aka: "adenium"),
        p("crownofthorns", "Crown of thorns", .succulent, .shrub, h: 3, w: 3, sun: 6, water: "Little.", tip: "Flowers all year in heat and drought. Thorny; sap irritates skin.", aka: "euphorbia milii"),
        p("pencilcactus", "Pencil cactus (firestick)", .succulent, .shrub, h: 8, w: 4, sun: 7, water: "Little.", tip: "The milky sap burns skin and eyes badly: wear glasses and gloves to prune it.", aka: "euphorbia tirucalli sticks on fire"),
        p("pricklypear", "Prickly pear", .succulent, .shrub, h: 5, w: 5, sun: 7, water: "None once established.", tip: "Native kinds stay low. Pads and fruit are edible once the tiny hair-spines are burned off.", aka: "opuntia nopal cactus native"),
        p("kalanchoe", "Kalanchoe", .succulent, .groundcover, h: 1.5, w: 1.5, sun: 4, water: "Little.", tip: "Winter flowers. Skip 'mother of thousands': it drops plantlets everywhere.", aka: "flaming katy succulent"),
        p("madagascarpalm", "Madagascar palm", .succulent, .palm, h: 8, w: 3, sun: 7, water: "Little; none while leafless in winter.", tip: "A spiny succulent trunk with a tuft of leaves; not a palm. Cover in a freeze.", aka: "pachypodium"),
        // Shade trees
        p("liveoak", "Live oak", .shade, .tree, h: 50, w: 60, sun: 6, water: "None once established.", tip: "Huge in time. Nothing fruits under it; plan for shade.", aka: "oak native"),
        p("magnolia", "Southern magnolia", .shade, .tree, h: 40, w: 25, sun: 6, water: "Weekly the first two years.", tip: "Evergreen, fragrant, drops leaves all year.", aka: "native"),
        p("autographtree", "Autograph tree", .shade, .tree, h: 25, w: 20, sun: 5, water: "Drought-tolerant once established.", tip: "Scratch a name in a leaf and it stays for months. Makes a wide, low-branched tree; tender in a hard freeze, so plant it near the south side of the house.", aka: "clusia rosea pitch apple signature tree"),
        p("seagrape", "Sea grape", .native, .tree, h: 20, w: 15, sun: 6, water: "None once established.", tip: "Native with dinner-plate leaves. A hard freeze burns it back in Orlando; it resprouts.", aka: "coccoloba native"),
        p("japaneseblueberry", "Japanese blueberry tree", .shade, .tree, h: 30, w: 20, sun: 6, water: "Weekly the first two years.", tip: "Dense evergreen screen tree; old leaves turn red before they drop.", aka: "elaeocarpus screen"),
        p("holly", "Holly tree", .shade, .tree, h: 30, w: 12, sun: 5, water: "Weekly the first two years.", tip: "'East Palatka' and 'Nellie Stevens' stay narrow, good for tight side yards.", aka: "east palatka nellie stevens dahoon"),
        p("slashpine", "Slash pine", .native, .tree, h: 70, w: 30, sun: 8, water: "None once established.", tip: "Native. High filtered shade that azaleas and blueberries love. Don't pile soil or drive over the roots.", aka: "longleaf pine native"),
        p("norfolkpine", "Norfolk Island pine", .shade, .tree, h: 60, w: 20, sun: 6, water: "Drought-tolerant once established.", tip: "The living Christmas tree grows to 60 ft and snaps in hurricanes: keep it well away from the house.", aka: "araucaria christmas tree"),
        p("sweetgum", "Sweetgum", .native, .tree, h: 60, w: 35, sun: 6, water: "Likes moist ground.", tip: "Native; fall color; drops spiky gumballs.", aka: "liquidambar native"),
        p("crapemyrtle", "Crape myrtle", .flowering, .tree, h: 20, w: 15, sun: 7, water: "Drought-tolerant once established.", tip: "Don't top it. Summer flowers, winter bark.", aka: "crepe myrtle flower"),
        p("baldcypress", "Bald cypress", .native, .tree, h: 50, w: 25, sun: 6, water: "Loves wet feet; fine when dry too.", tip: "Native; deciduous; knees only in standing water.", aka: "native"),
        p("redmaple", "Red maple", .shade, .tree, h: 40, w: 30, sun: 6, water: "Likes moist ground.", tip: "Native; fall color in January.", aka: "native"),
        p("simpsonstopper", "Simpson's stopper", .native, .shrub, h: 10, w: 8, sun: 5, water: "Drought-tolerant once established.", tip: "Native hedge or small tree; birds eat the berries.", aka: "native hedge"),
        p("beautyberry", "American beautyberry", .native, .shrub, h: 6, w: 6, sun: 4, water: "None once established.", tip: "Native; purple berries in fall; cut back in winter.", aka: "native wildlife"),
        p("coontie", "Coontie", .native, .groundcover, h: 3, w: 4, sun: 3, water: "None once established.", tip: "Native cycad; host plant of the atala butterfly; grows in deep shade.", aka: "native shade"),
        p("other", "Something else", .shade, .shrub, h: 6, w: 5, sun: 6, water: "Write down what it needs in the notes.", tip: "Give it a name, a kind and a size, and Garden OS will keep it on the map.", aka: "custom unknown"),
    ]
}
