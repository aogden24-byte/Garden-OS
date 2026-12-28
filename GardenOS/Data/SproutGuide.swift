import Foundation

/// What it takes for one crop's seed to come up in a pot, what the sprout looks like, and when it wants a bigger pot.
/// Times assume damp seed-starting mix at the warmth given; cooler than that and everything runs slower.
struct SproutGuide {
    /// Days from sowing until the first sprouts show.
    let days: ClosedRange<Int>
    /// "¼ inch deep", or on the surface.
    let depth: String
    /// The warmth the seed wants, in words: "75 to 85°F".
    let warmth: String
    /// True when the seed needs light to sprout, so it must not be buried.
    let needsLight: Bool
    /// What the brand-new seedling looks like.
    let looksLike: String
    /// Days after sowing when it is usually ready for a bigger pot. Nil for crops that should never be potted on.
    let potUpDays: ClosedRange<Int>?
    /// How to pot it on, or why not to.
    let potUpNote: String
    /// Anything particular to this crop.
    let extra: [String]

    /// What to do, from sowing until it shows.
    var beforeSprouting: [String] {
        var out: [String] = []
        if needsLight {
            out.append("This seed needs light to sprout. It should sit \(depth): if it got buried, it may not come up, so sow a few more on top.")
            out.append("Keep it at \(warmth), and in light from day one: under the grow light or in a bright window.")
            out.append("The surface must never dry out, not even for an afternoon. Keep a clear lid or plastic wrap over it and mist when the top looks pale.")
        } else {
            out.append("Sown \(depth). Keep it at \(warmth): the right temperature matters more than anything else at this stage.")
            out.append("Keep the mix damp like a wrung-out sponge, never soggy. A clear lid or plastic wrap holds the damp in; mist if the top looks pale and dry.")
            out.append("It needs no light until it shows. Look every morning, because it needs light the same day it comes up.")
        }
        return out + extra
    }

    /// What to do the day it shows, and in the days after.
    var afterSprouting: [String] {
        [
            "Take the lid or plastic off the same day, or the seedlings rot at the soil line.",
            "Give strong light right away: 2 to 4 inches under the grow light for 14 hours a day. Tall, pale, leaning seedlings mean the light is too weak or too far away.",
            "Water from below: stand the pots in half an inch of water for 20 minutes, then drain. Let the surface dry a little between waterings.",
            "When the second pair of leaves opens, snip all but the strongest seedling in each pot with scissors. Don't pull them: that tears the keeper's roots.",
            "Brush your hand across the tops once a day, or run a small fan on low. The movement makes the stems sturdy.",
            "Start a liquid plant food at a quarter of the strength on the label once the second pair of leaves is open, once a week.",
        ]
    }
}

enum SproutGuides {
    static func guide(for crop: Crop) -> SproutGuide { byID[crop.id] ?? fallback(for: crop) }
    static func guide(for cropID: String) -> SproutGuide? { CropDatabase.crop(cropID).map { guide(for: $0) } }

    private static func g(_ days: ClosedRange<Int>, _ depth: String, _ warmth: String, light: Bool = false, looks: String,
                          pot: ClosedRange<Int>?, _ potNote: String, _ extra: [String] = []) -> SproutGuide {
        SproutGuide(days: days, depth: depth, warmth: warmth, needsLight: light, looksLike: looks, potUpDays: pot, potUpNote: potNote, extra: extra)
    }

    private static let surface = "on the surface, pressed in and not covered"
    private static let quarter = "¼ inch deep"
    private static let samePot = "Move it to a 3 to 4 inch pot of potting mix at the same depth, when roots show at the drain holes or it has 2 to 3 pairs of true leaves."

    private static let brassicaLooks = "Two heart-shaped seed leaves, each with a notch at the tip, on a pale stem that is often purplish. The true leaves that follow are blue-green with wavy edges."
    private static func brassica(_ extra: [String] = []) -> SproutGuide {
        g(4...7, quarter, "65 to 75°F (room temperature is fine)", looks: brassicaLooks, pot: 14...21,
          "If it started in a small cell, move it to a 3 to 4 inch pot and bury the stem up to the seed leaves. In a pot that size already, it can stay there until it goes to the garden.",
          ["It comes up fast and stretches thin within a day or two in weak light. Have the grow light ready before it shows."] + extra)
    }
    private static let onionLooks = "A single green thread that comes up bent double like a hairpin, then straightens, often still carrying the black seed coat on its tip. It looks like a blade of grass."
    private static func onion() -> SproutGuide {
        g(7...14, quarter, "65 to 80°F", looks: onionLooks, pot: nil,
          "It does not need a bigger pot. Leave the clump in its cell, trim the tops back to 3 inches when they flop, and plant out when the stems are as thick as a pencil lead.")
    }
    private static let vineLooks = "Two large, thick, oval seed leaves, far bigger than any other seedling here, on a stout stem. It often pushes up with the seed shell still pinched on one leaf."
    private static func vine(_ days: ClosedRange<Int> = 3...10) -> SproutGuide {
        g(days, "½ to 1 inch deep", "75 to 90°F", looks: vineLooks, pot: nil,
          "Do not pot it on: it hates having its roots disturbed. Plant it out, pot-shaped root ball and all, at 2 to 3 weeks old, before it outgrows its pot.",
          ["Too wet and cold, the big seed rots before it sprouts. Water once at sowing, then only when the top is dry."])
    }
    private static let mintLooks = "Tiny: two rounded seed leaves about an eighth of an inch across on a hair-thin stem. The true leaves come in pairs and smell of mint when rubbed."

    static let byID: [String: SproutGuide] = [
        "tomato": g(5...10, quarter, "75 to 85°F",
                    looks: "Two long, narrow, pointed seed leaves on a thin stem that is finely hairy and often purple near the soil. The true leaves, about a week later, are jagged and smell of tomato.",
                    pot: 21...28, "Move it to a 4 inch pot and bury the stem right up to the lowest leaves. The buried stem grows roots, which makes a sturdier plant.",
                    ["Below about 60°F it sits and can rot. On top of the fridge or on a seedling heat mat is ideal until it shows."]),
        "pepper": g(10...21, quarter, "80 to 85°F",
                    looks: "Two smooth, narrow, pointed seed leaves, glossier and darker than a tomato's, on a hairless stem. It often comes up wearing its seed coat like a cap.",
                    pot: 28...35, samePot,
                    ["Peppers are slow and need real warmth: at 70°F they can take three weeks, and below 65°F many never come up. A heat mat makes the biggest difference.",
                     "If a seedling is stuck in its seed coat, mist the coat and let it soften. Don't pull it off dry."]),
        "eggplant": g(7...14, quarter, "80 to 85°F",
                      looks: "Two oval seed leaves, wider and rounder than a tomato's, on a stem that is often purple. The true leaves are soft, fuzzy and grey-green.",
                      pot: 28...35, samePot,
                      ["It wants the same heat as peppers. Cool nights stall it for weeks."]),
        "okra": g(5...12, "½ inch deep", "80 to 90°F",
                  looks: "Two broad, rounded, slightly crinkled seed leaves on a thick stem, sometimes with a red tint.",
                  pot: nil, "Do not pot it on: okra has a long taproot. Plant it out at 2 to 3 weeks old.",
                  ["Soak the hard seed in water overnight before sowing."]),
        "cucumber": vine(), "squash": vine(), "pumpkin": vine(), "cantaloupe": vine(4...10), "watermelon": vine(4...12),
        "basil": g(5...10, "⅛ to ¼ inch deep", "75 to 85°F",
                   looks: "Two small seed leaves shaped like a capital D, as if a circle had been cut in half. The true leaves are glossy and smell of basil.",
                   pot: 21...28, samePot,
                   ["Basil seedlings rot at the soil line if kept wet and cool. Water in the morning and let the surface dry by evening."]),
        "broccoli": brassica(), "cabbage": brassica(), "cauliflower": brassica(), "collards": brassica(), "kale": brassica(), "mustard": brassica(),
        "brusselssprouts": brassica(),
        "lettuce": g(3...8, "barely covered, an eighth of an inch at most", "60 to 70°F", light: true,
                     looks: "Two small, rounded, pale green seed leaves sitting close to the soil. The true leaves that follow already have the color and frill of the variety.",
                     pot: 14...21, "In small cells, move each to a 3 inch pot when the leaves touch. Otherwise it can go straight to the garden at 3 to 4 weeks old.",
                     ["Lettuce seed will not sprout when it is hot: above about 80°F it goes dormant. Keep it in the coolest bright spot you have."]),
        "spinach": g(5...10, "½ inch deep", "55 to 70°F",
                     looks: "Two very long, narrow, strap-like seed leaves, like blades of grass. The true leaves are rounded.",
                     pot: nil, "Do not pot it on: it has a taproot and bolts when disturbed. Plant it out as a whole plug at 2 to 3 weeks.",
                     ["It sprouts poorly in warmth. Above 75°F few come up."]),
        "chard": g(5...10, "½ inch deep", "65 to 80°F",
                   looks: "Narrow seed leaves on stems already colored red, pink or yellow. Each seed is a cluster, so two or three come up together.",
                   pot: 21...28, samePot, ["Each lumpy seed holds several plants. Snip the cluster down to the strongest one."]),
        "beet": g(5...10, "½ inch deep", "65 to 80°F",
                  looks: "Narrow seed leaves on bright red stems, two or three from each seed cluster.",
                  pot: nil, "Do not pot it on: plant the plug out whole at 2 to 3 weeks.", []),
        "onion": onion(), "greenonion": onion(), "leek": onion(), "chives": onion(),
        "celery": g(14...21, surface, "65 to 75°F", light: true,
                    looks: "Tiny: two narrow seed leaves barely a quarter inch across, like green threads. The first true leaf is small and three-lobed, like parsley.",
                    pot: 35...49, "Move each one to its own 3 inch pot when it has three true leaves. It is slow: this is two months from sowing to planting out.",
                    ["It is slow and uneven. Some come up at two weeks and others at three, so don't give up on the bare cells."]),
        "parsley": g(14...28, quarter, "65 to 75°F",
                     looks: "Two narrow, strap-shaped seed leaves. The first true leaf is three-lobed and already looks like parsley.",
                     pot: 28...42, "Move it to a 3 to 4 inch pot while it is small, keeping the root ball whole: the long root does not like being broken.",
                     ["It is one of the slowest: three to four weeks is normal. Soaking the seed overnight before sowing helps."]),
        "cilantro": g(7...14, quarter, "60 to 70°F",
                      looks: "Two long, narrow seed leaves, often with the round seed husk stuck on the tips. The first true leaf is fan-shaped.",
                      pot: nil, "Do not pot it on: it has a taproot and bolts when moved. Plant the plug out whole at 2 to 3 weeks.", []),
        "dill": g(7...14, quarter, "60 to 70°F",
                  looks: "Two long, thin, grass-like seed leaves. The first true leaf is feathery and smells of dill.",
                  pot: nil, "Do not pot it on: it has a taproot. Move the whole plug, undisturbed, to its final place at 3 to 4 weeks old.", []),
        "anise": g(10...14, quarter, "65 to 70°F",
                   looks: "Two long, narrow seed leaves, followed by a rounded, toothed first leaf.",
                   pot: nil, "Do not pot it on: it has a taproot. Plant the plug out whole at 3 weeks.", []),
        "mint": g(10...16, surface, "65 to 75°F", light: true, looks: mintLooks, pot: 28...42, samePot),
        "pennyroyal": g(10...16, surface, "65 to 75°F", light: true, looks: mintLooks, pot: 28...42, samePot),
        "lemonmint": g(10...20, surface, "65 to 75°F", light: true,
                       looks: "Tiny, with two rounded seed leaves on a thin stem. The true leaves come in pairs and smell of lemon when rubbed.", pot: 28...42, samePot),
        "thyme": g(8...20, surface, "65 to 70°F", light: true,
                   looks: "Minute: two round seed leaves the size of a pinhead on a thread of a stem. You may need to look closely to see them at all.",
                   pot: 35...49, "Move the little clump, not single plants, to a 3 inch pot of gritty mix once it is an inch tall.",
                   ["Water with a mist only. A poured stream washes the dust-fine seed into a corner."]),
        "lavender": g(14...28, surface, "65 to 70°F", light: true,
                      looks: "Very small: two rounded seed leaves about an eighth of an inch across on a hair-thin stem. The true leaves are narrow and grey-green.",
                      pot: 42...56, "Move it to a 3 to 4 inch pot of gritty, fast-draining mix when it has three pairs of true leaves.",
                      ["It is slow and often patchy: half coming up is a good result. Keep it only just damp, since wet mix rots it.",
                       "If nothing shows in four weeks, put the pot in the fridge for two weeks, then bring it back to the warmth. The cold spell wakes the seed."]),
        "rosemary": g(14...28, surface, "65 to 75°F", light: true,
                      looks: "Small, with two oval seed leaves, then narrow needle-like true leaves in pairs.",
                      pot: 42...56, samePot, ["Rosemary seed is unreliable: often only one in three comes up. Sow plenty."]),
        "sage": g(10...21, quarter, "65 to 70°F",
                  looks: "Two rounded seed leaves, then grey-green, pebbly, felted true leaves.", pot: 28...42, samePot),
        "echinacea": g(10...20, "⅛ inch deep", "65 to 70°F", light: true,
                       looks: "Two smooth oval seed leaves, then rough, pointed true leaves.", pot: 28...42, samePot),
        "yarrow": g(10...14, surface, "65 to 70°F", light: true,
                    looks: "Tiny oval seed leaves, then finely cut, ferny true leaves.", pot: 28...42, samePot),
        "calendula": g(5...14, quarter, "60 to 70°F",
                       looks: "Two long, paddle-shaped seed leaves, pale green and slightly sticky.", pot: 21...28, samePot),
        "englishdaisy": g(10...15, surface, "60 to 70°F", light: true,
                          looks: "Tiny rounded seed leaves, then spoon-shaped leaves in a flat rosette.", pot: 28...42, samePot),
        "cleome": g(10...14, surface, "70 to 80°F", light: true,
                    looks: "Two small oval seed leaves, then leaves divided like the fingers of a hand.", pot: 21...28, samePot),
        "butterflyweed": g(14...28, quarter, "70 to 75°F",
                           looks: "Two narrow oval seed leaves on a slender stem, then narrow, pointed leaves in pairs.",
                           pot: nil, "Do not pot it on more than once: it grows a deep taproot early. Plant it out while small.",
                           ["The seed sprouts far better after a month in the fridge in a damp paper towel."]),
        "borage": g(5...10, "¼ to ½ inch deep", "65 to 75°F",
                    looks: "Two large, rounded seed leaves, then bristly true leaves.",
                    pot: nil, "Do not pot it on: it has a taproot. Plant the plug out whole at 2 to 3 weeks.", []),
        "strawberry": g(14...30, surface, "65 to 75°F", light: true,
                        looks: "Very small: two round seed leaves, then a single toothed leaf, then the familiar three-part leaf.",
                        pot: 42...56, samePot, ["Slow and tiny. Mist only, and expect a month before most are up."]),
        "lemongrass": g(7...21, "barely covered", "75 to 85°F", light: true,
                        looks: "A single fine blade, like a sprouting lawn.", pot: 35...49, "Move the clump to a 4 inch pot when it is 3 inches tall."),
        "sunflower": g(5...10, "½ to 1 inch deep", "70 to 85°F",
                       looks: "Two thick oval seed leaves on a stout stem, usually lifting the striped seed shell with them.",
                       pot: nil, "Do not pot it on: plant it out at 2 weeks, before the taproot circles the pot.", []),
    ]

    /// For a crop with no entry of its own: a middle-of-the-road guess, said as such.
    private static func fallback(for crop: Crop) -> SproutGuide {
        let big = crop.spacingIn >= 18 && crop.method == .direct
        return g(big ? 5...10 : 7...14, big ? "½ to 1 inch deep" : quarter, crop.season == .cool ? "60 to 75°F" : "70 to 85°F",
                 looks: "Most seedlings first show a pair of plain seed leaves that look nothing like the grown plant. The next leaves are the true ones.",
                 pot: crop.method == .direct ? nil : 21...35,
                 crop.method == .direct ? "This crop is usually sown where it will grow. If you started it in a pot, plant the whole plug out early, at 2 to 3 weeks."
                    : "Move it to a 3 to 4 inch pot when roots show at the drain holes or it has 2 to 3 pairs of true leaves.")
    }
}
