import SwiftUI

/// What a plant is good for beyond growing it: eating, traditional remedies, and which neighbors help it.
struct PlantTraits {
    /// The parts people eat. Nil when it isn't a food plant.
    var edible: String?
    /// How it has traditionally been used as a remedy, in a sentence. Folk use, not medical advice.
    var medicinal: String?
    /// Crop ids it grows well beside, and ones to keep it away from.
    var goodWith: [String] = []
    var keepFrom: [String] = []
    /// Why those neighbors help, or what it does for the garden around it.
    var neighborNote: String?
    /// Poisonous parts or sap, for people or pets.
    var caution: String?
    /// The plant's name and where its how-to notes are filed ("crop:basil", "plant:aloe"). Filled in by `of(_:)`.
    var name = ""
    var key = ""

    /// Whether cats and dogs can be around it, and why. Nil when Garden OS has nothing firm to say.
    var pets: (safe: Bool, note: String)? {
        if let p = PlantTraits.petNotes[key] { return p }
        if key.hasPrefix("plant:"), let plant = LandscapePlants.plant(String(key.dropFirst(6))), plant.group == .citrus {
            return (false, "The peel, leaves and seeds hold oils that upset a cat's or dog's stomach and can make them drool and wobble. A lick of the flesh does no harm.")
        }
        return nil
    }

    enum Tag: String, CaseIterable, Identifiable {
        case edible = "Edible", medicinal = "Medicinal", neighbor = "Good neighbor", petSafe = "Pet safe", petToxic = "Toxic to pets", caution = "Poisonous"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .edible: "fork.knife"
            case .medicinal: "cross.case.fill"
            case .neighbor: "person.2.fill"
            case .caution: "exclamationmark.triangle.fill"
            case .petSafe: "pawprint"
            case .petToxic: "pawprint.fill"
            }
        }
        var tint: Color {
            switch self {
            case .edible: .green
            case .medicinal: .pink
            case .neighbor: .blue
            case .caution: .orange
            case .petSafe: .teal
            case .petToxic: .red
            }
        }
    }

    var tags: [Tag] {
        var t: [Tag] = []
        if edible != nil { t.append(.edible) }
        if medicinal != nil { t.append(.medicinal) }
        if !goodWith.isEmpty || neighborNote != nil { t.append(.neighbor) }
        if let p = pets { t.append(p.safe ? .petSafe : .petToxic) }
        if caution != nil { t.append(.caution) }
        return t
    }

    func text(for tag: Tag) -> String {
        switch tag {
        case .edible: "Edible: \(edible ?? "")"
        case .medicinal: "Traditional remedy: \(medicinal ?? "") Folk use, not medical advice."
        case .neighbor:
            [goodWith.isEmpty ? nil : "Grows well with \(PlantTraits.names(goodWith)).", neighborNote,
             keepFrom.isEmpty ? nil : "Keep it away from \(PlantTraits.names(keepFrom))."].compactMap { $0 }.joined(separator: " ")
        case .caution: "Careful: \(caution ?? "")"
        case .petSafe, .petToxic: pets?.note ?? ""
        }
    }

    static let medicalNote = "Traditional uses are folk practice, not medical advice. Check with a doctor or pharmacist before using any plant as a remedy, above all if you are pregnant, nursing or taking medicine."

    static func names(_ ids: [String]) -> String {
        ids.compactMap { CropDatabase.crop($0)?.name.lowercased() }.formatted(.list(type: .and))
    }

    static func of(_ crop: Crop) -> PlantTraits {
        var t = crops[crop.id] ?? PlantTraits()
        t.name = crop.name; t.key = "crop:\(crop.id)"
        return t
    }

    /// Trees, shrubs and other landscape plants. Fruit groups count as edible unless an entry says otherwise.
    static func of(_ plant: LandscapePlant) -> PlantTraits {
        var t: PlantTraits
        if let own = landscape[plant.id] { t = own } else {
            switch plant.group {
            case .citrus: t = PlantTraits(edible: "the fruit, and the zest and juice in cooking", neighborNote: "Bees work the blossoms, which helps everything flowering nearby.")
            case .fruit, .berry: t = PlantTraits(edible: "the ripe fruit")
            default: t = PlantTraits()
            }
        }
        t.name = plant.name; t.key = "plant:\(plant.id)"
        return t
    }

    /// The tags for a tree or shrub on record, or none when it isn't from the list.
    static func of(_ plant: YardPlant) -> PlantTraits { plant.catalog.map { of($0) } ?? PlantTraits() }

    // MARK: Why, and how to get the benefit

    /// The heading over the how-to part of a tag's hover card.
    static func howTitle(_ tag: Tag) -> String {
        switch tag {
        case .edible: "How to get the best from it"
        case .medicinal: "How it is prepared"
        case .neighbor: "How to plant it for the benefit"
        case .caution: "How to stay safe"
        case .petSafe: "How to share the garden with pets"
        case .petToxic: "How to keep pets safe"
        }
    }

    /// Why the plant has this tag.
    func why(_ tag: Tag) -> String {
        switch tag {
        case .edible: "You can eat \(edible ?? "it")."
        case .medicinal: medicinal ?? ""
        case .neighbor:
            [goodWith.isEmpty ? nil : "It grows well beside \(PlantTraits.names(goodWith)).", neighborNote,
             keepFrom.isEmpty ? nil : "It does poorly beside \(PlantTraits.names(keepFrom))."].compactMap { $0 }.joined(separator: " ")
        case .caution: caution ?? ""
        case .petSafe, .petToxic: pets?.note ?? ""
        }
    }

    /// How to get that benefit, or stay clear of the harm.
    func how(_ tag: Tag) -> String {
        let id = String(key.split(separator: ":").last ?? ""), isCrop = key.hasPrefix("crop:")
        switch tag {
        case .edible:
            if let own = PlantTraits.edibleHow[key] { return own }
            if isCrop, let signs = Education.harvestSigns[id] { return "Pick it at the right moment: \(signs) Eat or chill it the same day; flavor drops fast after picking." }
            return "Pick when fully colored and it comes away with a gentle twist. Citrus does not ripen off the tree, so taste one before picking the rest; most other fruit finishes ripening on the counter. Wash before eating."
        case .medicinal:
            return PlantTraits.remedyHow[key] ?? "Usually taken as a tea: steep 1 tablespoon of fresh leaves or flowers (1 teaspoon dried) in a cup of just-boiled water, covered, for 5 to 10 minutes."
        case .neighbor:
            if let own = PlantTraits.neighborHow[key] { return own }
            if !isCrop { return "Plant it in sun within about 30 ft of the vegetable beds, let it flower, and never spray it: the bees, butterflies and helpful insects it brings are the point." }
            var s = ""
            if !goodWith.isEmpty {
                let gap = max(12, (CropDatabase.crop(id)?.spacingIn ?? 12))
                s = "Put it in the same bed as its friends, about \(gap) to 36 inches away: close enough that the leaves nearly touch when grown, not so close they fight for light. Sow herbs and flowers two or three weeks ahead of the crop they help, so they are in leaf or flower when it needs them."
            }
            if !keepFrom.isEmpty { s += (s.isEmpty ? "" : " ") + "Give the poor neighbors a different bed, or at least 4 ft, and don't follow one with the other in the same soil." }
            return s
        case .caution:
            return "Wear gloves to cut it and wash your hands after. Keep clippings, seeds and fallen fruit away from children and pets. If any is swallowed, call Poison Control at 1-800-222-1222, or for a pet the ASPCA line at 888-426-4435."
        case .petSafe:
            return "Safe to grow where cats and dogs roam. Safe is not the same as food: a bellyful of any plant can bring it back up, and fertilizer, snail bait and sprays on the leaves are a bigger risk than the plant. Use pet-safe products around it."
        case .petToxic:
            return "Grow it where pets can't chew it: behind a low fence, in a raised bed or a hanging pot, and pick up clippings and fallen fruit. Watch for drooling, vomiting, wobbling or weakness. If your pet eats some, call your vet or the ASPCA poison line at 888-426-4435 and say which plant."
        }
    }

    static let petNotes: [String: (safe: Bool, note: String)] = [
        "crop:basil": (true, "Listed as non-toxic to cats and dogs."),
        "crop:cilantro": (true, "Listed as non-toxic to cats and dogs."),
        "crop:dill": (true, "Listed as non-toxic to cats and dogs."),
        "crop:sage": (true, "Listed as non-toxic to cats and dogs."),
        "crop:thyme": (true, "Listed as non-toxic to cats and dogs."),
        "crop:rosemary": (true, "Listed as non-toxic to cats and dogs."),
        "crop:lemonmint": (true, "Listed as non-toxic to cats and dogs."),
        "crop:calendula": (true, "Listed as non-toxic to cats and dogs."),
        "crop:echinacea": (true, "Listed as non-toxic to cats and dogs."),
        "crop:sunflower": (true, "Listed as non-toxic to cats and dogs."),
        "crop:cleome": (true, "Listed as non-toxic to cats and dogs."),
        "crop:squash": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:cucumber": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:pumpkin": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:watermelon": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:cantaloupe": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:carrot": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:lettuce": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:snapbean": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:peas": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:blackberry": (true, "Listed as non-toxic to cats and dogs. The thorns on some kinds are the only hazard."),
        "crop:strawberry": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:okra": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:celery": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:radish": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:turnip": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:beet": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:broccoli": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:cabbage": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:cauliflower": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:collards": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:kale": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:brusselssprouts": (true, "The plant and what you harvest from it are non-toxic to cats and dogs. A little of the vegetable is a fine treat."),
        "crop:corn": (true, "The plant and kernels are non-toxic. The cob is the danger: swallowed, it blocks a dog's gut."),
        "crop:onion": (false, "Onions and their relatives break down a pet's red blood cells. Cats are the most sensitive, and cooked or dried is as bad as raw. Signs can take a few days to show."),
        "crop:greenonion": (false, "Onions and their relatives break down a pet's red blood cells. Cats are the most sensitive, and cooked or dried is as bad as raw. Signs can take a few days to show."),
        "crop:garlic": (false, "Onions and their relatives break down a pet's red blood cells. Cats are the most sensitive, and cooked or dried is as bad as raw. Signs can take a few days to show."),
        "crop:leek": (false, "Onions and their relatives break down a pet's red blood cells. Cats are the most sensitive, and cooked or dried is as bad as raw. Signs can take a few days to show."),
        "crop:chives": (false, "Onions and their relatives break down a pet's red blood cells. Cats are the most sensitive, and cooked or dried is as bad as raw. Signs can take a few days to show."),
        "crop:tomato": (false, "The green parts (leaves, stems, unripe fruit) hold a nightshade poison that causes drooling, stomach upset and weakness. Ripe red fruit is harmless."),
        "crop:eggplant": (false, "The leaves and stems hold a nightshade poison that upsets the stomach. The ripe fruit is harmless."),
        "crop:potato": (false, "Leaves, sprouts and green or raw tubers hold a nightshade poison. Plain cooked potato is harmless."),
        "crop:pepper": (true, "Not poisonous. Hot peppers burn a pet's mouth and upset its stomach, so keep the hot ones out of reach."),
        "crop:mint": (false, "Mint oils upset a cat's or dog's stomach if they eat a lot of it. A nibble does no harm."),
        "crop:pennyroyal": (false, "The oil damages the liver of cats and dogs. Never use it as a home flea remedy."),
        "crop:lavender": (false, "Eaten in quantity it causes nausea and vomiting, and the concentrated oil is worse, for cats above all. Brushing past it does no harm."),
        "crop:lemongrass": (false, "Eaten in quantity it upsets the stomach of cats and dogs. Cats like to chew it, so watch for it."),
        "crop:borage": (false, "Listed as toxic to cats and dogs: it upsets the stomach and irritates the skin."),
        "crop:yarrow": (false, "Listed as toxic to cats and dogs: drooling, vomiting and diarrhea if eaten."),
        "crop:butterflyweed": (false, "A milkweed: the sap holds heart poisons. Vomiting, weakness and an uneven heartbeat if eaten."),
        "crop:parsley": (false, "A sprig is harmless, but eaten in quantity it makes a pet's skin burn in sunlight."),
        "crop:englishdaisy": (false, "Mildly toxic: drooling, vomiting and a skin rash if a pet eats or rolls in a lot of it."),
        "crop:sweetpotato": (false, "The vines and seeds upset the stomach and the seeds can cause confusion. Plain cooked sweet potato is a safe treat."),
        "plant:arecapalm": (true, "Listed as non-toxic to cats and dogs."),
        "plant:ladypalm": (true, "Listed as non-toxic to cats and dogs."),
        "plant:ponytail": (true, "Listed as non-toxic to cats and dogs."),
        "plant:pygmydate": (true, "Listed as non-toxic to cats and dogs."),
        "plant:catpalm": (true, "Listed as non-toxic to cats and dogs."),
        "plant:sabalpalm": (true, "Listed as non-toxic to cats and dogs."),
        "plant:banana": (true, "Listed as non-toxic to cats and dogs."),
        "plant:ornamentalbanana": (true, "Listed as non-toxic to cats and dogs."),
        "plant:bamboo": (true, "Listed as non-toxic to cats and dogs."),
        "plant:camellia": (true, "Listed as non-toxic to cats and dogs."),
        "plant:crapemyrtle": (true, "Listed as non-toxic to cats and dogs."),
        "plant:rose": (true, "Listed as non-toxic to cats and dogs."),
        "plant:magnolia": (true, "Listed as non-toxic to cats and dogs."),
        "plant:liriope": (true, "Listed as non-toxic to cats and dogs."),
        "plant:mondograss": (true, "Listed as non-toxic to cats and dogs."),
        "plant:pentas": (true, "Listed as non-toxic to cats and dogs."),
        "plant:bottlebrush": (true, "Listed as non-toxic to cats and dogs."),
        "plant:blueberry": (true, "Listed as non-toxic to cats and dogs."),
        "plant:blackberry": (true, "Listed as non-toxic to cats and dogs."),
        "plant:olive": (true, "Listed as non-toxic to cats and dogs."),
        "plant:loropetalum": (true, "Listed as non-toxic to cats and dogs."),
        "plant:viburnum": (true, "Listed as non-toxic to cats and dogs."),
        "plant:hibiscus": (true, "Listed as non-toxic to cats and dogs."),
        "plant:canna": (true, "Listed as non-toxic to cats and dogs."),
        "plant:bromeliad": (true, "Listed as non-toxic to cats and dogs."),
        "plant:calathea": (true, "Listed as non-toxic to cats and dogs."),
        "plant:castiron": (true, "Listed as non-toxic to cats and dogs."),
        "plant:bostonfern": (true, "Listed as non-toxic to cats and dogs."),
        "plant:kimberlyqueen": (true, "Listed as non-toxic to cats and dogs."),
        "plant:machofern": (true, "Listed as non-toxic to cats and dogs."),
        "plant:hollyfern": (true, "Listed as non-toxic to cats and dogs."),
        "plant:staghorn": (true, "Listed as non-toxic to cats and dogs."),
        "plant:birdsnest": (true, "Listed as non-toxic to cats and dogs."),
        "plant:maidenhair": (true, "Listed as non-toxic to cats and dogs."),
        "plant:jasmine": (true, "Listed as non-toxic to cats and dogs."),
        "plant:perennialpeanut": (true, "Listed as non-toxic to cats and dogs."),
        "plant:muhlygrass": (true, "Listed as non-toxic to cats and dogs."),
        "plant:pineapple": (true, "Listed as non-toxic to cats and dogs."),
        "plant:dragonfruit": (true, "Listed as non-toxic to cats and dogs."),
        "plant:guava": (true, "Listed as non-toxic to cats and dogs."),
        "plant:mulberry": (true, "Listed as non-toxic to cats and dogs."),
        "plant:papaya": (true, "Listed as non-toxic to cats and dogs."),
        "plant:dieffenbachia": (false, "The leaves hold needle-like crystals that burn the mouth: pawing at the face, drooling and vomiting follow."),
        "plant:elephantear": (false, "The leaves hold needle-like crystals that burn the mouth: pawing at the face, drooling and vomiting follow."),
        "plant:alocasiaodora": (false, "The leaves hold needle-like crystals that burn the mouth: pawing at the face, drooling and vomiting follow."),
        "plant:caladium": (false, "The leaves hold needle-like crystals that burn the mouth: pawing at the face, drooling and vomiting follow."),
        "plant:selloum": (false, "The leaves hold needle-like crystals that burn the mouth: pawing at the face, drooling and vomiting follow."),
        "plant:xanadu": (false, "The leaves hold needle-like crystals that burn the mouth: pawing at the face, drooling and vomiting follow."),
        "plant:pothos": (false, "The leaves hold needle-like crystals that burn the mouth: pawing at the face, drooling and vomiting follow."),
        "plant:peacelily": (false, "The leaves hold needle-like crystals that burn the mouth: pawing at the face, drooling and vomiting follow."),
        "plant:aglaonema": (false, "The leaves hold needle-like crystals that burn the mouth: pawing at the face, drooling and vomiting follow."),
        "plant:monstera": (false, "The leaves hold needle-like crystals that burn the mouth: pawing at the face, drooling and vomiting follow."),
        "plant:schefflera": (false, "The leaves hold needle-like crystals that burn the mouth: pawing at the face, drooling and vomiting follow."),
        "plant:scheffleraarboricola": (false, "The leaves hold needle-like crystals that burn the mouth: pawing at the face, drooling and vomiting follow."),
        "plant:sago": (false, "The most dangerous plant in a Florida yard for dogs. Every part causes liver failure, and one or two seeds can kill. Treat any chewing as an emergency."),
        "plant:cardboardpalm": (false, "A cycad like the sago: every part, the seeds most of all, causes liver failure in dogs."),
        "plant:coontie": (false, "A cycad like the sago: every part, the orange seeds most of all, causes liver failure in dogs."),
        "plant:oleander": (false, "A heart poison in every part, fresh or dried. A few leaves can kill a dog."),
        "plant:lantana": (false, "The leaves and green berries damage the liver: vomiting, weakness and trouble breathing."),
        "plant:azalea": (false, "A few leaves cause vomiting, drooling and weakness, and more can stop the heart."),
        "plant:tiplant": (false, "Vomiting, sometimes with blood, drooling and, in cats, wide pupils."),
        "plant:dracaena": (false, "Vomiting, sometimes with blood, drooling and, in cats, wide pupils."),
        "plant:snakeplant": (false, "Nausea, vomiting and diarrhea if chewed. Rarely serious."),
        "plant:kalanchoe": (false, "Vomiting and diarrhea, and in quantity an uneven heartbeat. The flowers are the worst part."),
        "plant:rubbertree": (false, "The milky sap irritates the mouth, stomach and skin."),
        "plant:ficushedge": (false, "The milky sap irritates the mouth, stomach and skin."),
        "plant:fig": (false, "The leaves and milky sap irritate the mouth, stomach and skin. The ripe fruit is harmless in small amounts."),
        "plant:ligustrum": (false, "Leaves and berries cause stomach upset and, in quantity, wobbling and a racing heart."),
        "plant:podocarpus": (false, "Leaves and seeds cause heavy vomiting and diarrhea."),
        "plant:clusia": (false, "The fruit and sap cause vomiting and diarrhea."),
        "plant:autographtree": (false, "The fruit and sap cause vomiting and diarrhea."),
        "plant:boxwood": (false, "Leaves cause vomiting and diarrhea."),
        "plant:oysterplant": (false, "The sap gives dogs an itchy red rash on the belly and paws where they lie in it."),
        "plant:inchplant": (false, "The sap gives dogs an itchy red rash on the belly and paws where they lie in it."),
        "plant:purpleheart": (false, "The sap can give dogs an itchy rash where they lie in it."),
        "plant:aloe": (false, "The yellow sap under the skin causes vomiting and diarrhea in cats and dogs. The clear gel on your own skin is not a risk to them."),
        "plant:foxtailfern": (false, "The berries cause vomiting and diarrhea, and the foliage gives a skin rash with repeated contact."),
        "plant:milkweed": (false, "The sap holds heart poisons: vomiting, weakness and an uneven heartbeat if eaten."),
        "plant:jatropha": (false, "Seeds and sap cause severe vomiting and diarrhea."),
        "plant:duranta": (false, "Berries and leaves cause vomiting, drowsiness and, in quantity, seizures."),
        "plant:angeltrumpet": (false, "Every part affects the nerves: wide pupils, a racing heart, confusion."),
        "plant:allamanda": (false, "The sap and all parts cause stomach upset and a skin rash."),
        "plant:plumeria": (false, "The milky sap irritates the mouth and stomach."),
        "plant:desertrose": (false, "The sap is a heart poison: vomiting, a slow uneven heartbeat, collapse."),
        "plant:crownofthorns": (false, "The milky sap burns the mouth and stomach and irritates eyes."),
        "plant:pencilcactus": (false, "The milky sap burns the mouth, stomach and eyes."),
        "plant:croton": (false, "The sap irritates the mouth and stomach."),
        "plant:hydrangea": (false, "Leaves and buds cause vomiting and diarrhea."),
        "plant:gardenia": (false, "Leaves and fruit cause mild vomiting and diarrhea."),
        "plant:holly": (false, "Berries and spiny leaves cause drooling, vomiting and diarrhea."),
        "plant:yaupon": (false, "The berries cause vomiting and diarrhea."),
        "plant:yucca": (false, "Eaten in quantity it causes drooling and vomiting."),
        "plant:agave": (false, "The sap irritates the mouth and skin, and the leaf tips can put out an eye."),
        "plant:avocado": (false, "Leaves, bark, skin and pit hold a toxin that is deadly to birds and upsets the stomach of dogs and cats. The pit also blocks the gut."),
        "plant:muscadine": (false, "Grapes can cause sudden kidney failure in dogs, and there is no known safe amount. Pick up fallen fruit."),
        "plant:starfruit": (false, "The fruit can cause sudden kidney trouble in dogs."),
        "plant:coffee": (false, "The beans and cherries hold caffeine: restlessness, a racing heart and tremors."),
        "plant:peach": (false, "The flesh is harmless, but the pit, leaves and stems hold cyanide and the pit blocks the gut."),
        "plant:loquat": (false, "The flesh is harmless, but the seeds hold cyanide and can block the gut."),
        "plant:orangebird": (false, "The seeds and fruit cause vomiting and drowsiness."),
        "plant:whitebird": (false, "The seeds and fruit cause vomiting and drowsiness."),
        "plant:agapanthus": (false, "The sap and roots irritate the mouth and stomach."),
        "plant:crinum": (false, "The bulb is the worst part: vomiting, drooling and, in quantity, tremors."),
        "plant:fishtailpalm": (false, "The fruit holds crystals that burn the mouth and skin."),
        "plant:lemongrass": (false, "Eaten in quantity it upsets the stomach of cats and dogs. Cats like to chew it, so watch for it."),
        "plant:bougainvillea": (false, "Mild: the sap and thorns irritate the mouth and skin."),
        "plant:mandevilla": (false, "Mild: the milky sap irritates the mouth and stomach."),
    ]

    private static let tea = "Steep 1 tablespoon of fresh leaves (1 teaspoon dried) in a cup of just-boiled water, covered, for 5 to 10 minutes."

    static let remedyHow: [String: String] = [
        "crop:pepper": "The heat is strongest in the pale ribs and seeds of ripe hot peppers. Commercial capsaicin creams are the safe way to use it on skin; home-made rubs burn. Wear gloves to cut hot peppers.",
        "crop:corn": "Pull the fresh, pale silk from an ear before it browns, and steep a small handful in a cup of just-boiled water for 10 minutes. Use it fresh or dry it on a screen in the shade.",
        "crop:roselle": "Pick the red calyces about 10 days after the flower drops, while they snap cleanly. Pop out the green seed pod, then simmer a handful in 2 cups of water for 10 minutes, fresh or dried. Drink hot or iced.",
        "crop:basil": "Pick leaves in the morning before it flowers, when the oils are strongest. " + tea,
        "crop:strawberry": "Use young, clean leaves either fresh or fully dried (never wilted, which can upset the stomach). " + tea,
        "crop:cabbage": "The folk remedy is fresh juice from raw green cabbage, drunk the day it is made. For a swelling, bruise a clean outer leaf with a rolling pin and lay it on for 20 minutes.",
        "crop:mustard": "Let some plants go to seed and collect the brown pods as they dry. The old plaster was ground seed mixed with flour and water, spread between two cloths and never left on bare skin more than 10 to 15 minutes.",
        "crop:onion": "Slice a raw onion, layer it in a jar with honey, and leave it overnight. The syrup that forms is taken by the spoonful for a cough. Not for children under one year (honey).",
        "crop:garlic": "Crush or chop a raw clove and let it sit 10 minutes before eating or cooking: that is what forms the active compound. One or two cloves a day in food is the usual amount.",
        "crop:cilantro": "Let it flower and set seed, then cut the heads when the seeds turn tan and dry them in a paper bag. Crush 1 teaspoon of seed and steep it in a cup of just-boiled water for 10 minutes.",
        "crop:dill": "Cut the seed heads when the seeds turn brown and dry them in a paper bag. Crush 1 teaspoon of seed and steep it in a cup of just-boiled water for 10 minutes.",
        "crop:parsley": "Chew a fresh sprig after a meal for the breath. For tea, steep a small handful of fresh leaves in a cup of just-boiled water for 5 to 10 minutes. Not in quantity during pregnancy.",
        "crop:mint": "Cut stems just before it flowers, in the morning. " + tea + " Dry bunches upside down in the shade for winter.",
        "crop:pennyroyal": "Don't take it in any form. Grow it for its looks and its scent, as a low mat that puts off ants and fleas, and keep pets from eating it.",
        "crop:lemonmint": "Pick leaves and flower heads as the flowers open. " + tea,
        "crop:anise": "Cut the seed heads when the seeds turn gray-brown and dry them in a paper bag. Crush 1 teaspoon of seed and steep it in a cup of just-boiled water for 10 minutes.",
        "crop:yarrow": "Cut the flowering tops when the flowers are fully open and dry them upside down in the shade. Steep 1 teaspoon dried in a cup of just-boiled water for 10 minutes. For a small cut, a clean bruised leaf pressed on was the old field dressing.",
        "crop:rosemary": "Snip the soft tips any time of year. Steep one 3 inch sprig in a cup of just-boiled water, covered, for 5 to 10 minutes. For sore muscles, warm a handful of sprigs gently in olive oil for an hour, strain, and rub it in.",
        "crop:thyme": "Cut sprigs just before it flowers, when the oils are strongest. Steep 1 teaspoon of fresh leaves (half a teaspoon dried) in a cup of just-boiled water, covered, for 10 minutes, with honey for a cough.",
        "crop:sage": "Pick leaves before it flowers. Steep 1 teaspoon of chopped fresh leaves in a cup of just-boiled water, covered, for 10 minutes; let it cool and gargle for a sore throat, or drink one cup a day.",
        "crop:lavender": "Cut the spikes when the lowest buds have just opened, in the morning, and dry them upside down in the shade. Steep 1 teaspoon of dried buds in a cup of just-boiled water for 5 minutes at bedtime, or tuck a sachet by the pillow.",
        "crop:lemongrass": "Twist off outer stalks once they are half an inch thick. Bruise one stalk or a handful of cut leaves and simmer in 2 cups of water for 5 to 10 minutes.",
        "crop:borage": "Use the flowers, not the leaves: float a few fresh in a drink or freeze them in ice cubes. Skip leaf tea as a habit, and skip it altogether in pregnancy.",
        "crop:calendula": "Pick fully open flowers on a dry morning every two or three days and dry the heads until crisp. Fill a jar with dried petals, cover with olive oil, leave it somewhere warm for 4 weeks, then strain. Melt 1 part beeswax into 4 parts of the oil for a salve.",
        "crop:echinacea": "Wait for the plant's second or third year. Use the flower heads in full bloom, or dig some root in fall, and dry them. Simmer 1 teaspoon dried in a cup of water for 10 minutes. Taken for a week or two at a time, not all year.",
        "crop:butterflyweed": "Don't dose yourself with it. Grow it for the monarchs and leave the root in the ground.",
        "crop:englishdaisy": "The old use was a fresh leaf or flower, crushed and laid on a bruise under a cloth for 20 minutes. Use only unsprayed plants.",
        "plant:lemon": "Squeeze half a ripe lemon into a mug of hot water and stir in a spoonful of honey. Fruit left to color fully on the tree has the most juice.",
        "plant:meyerlemon": "Squeeze half a ripe lemon into a mug of hot water and stir in a spoonful of honey. Meyers are ripe when deep yellow with an orange tint and slightly soft.",
        "plant:papaya": "The enzyme is in the green fruit: a few thin slices cooked with meat tenderize it, and ripe papaya after a meal is the gentle way to aid digestion. Wear gloves to peel green fruit.",
        "plant:guava": "Pick young, clean leaves. Simmer 4 or 5 in 2 cups of water for 10 minutes and drink a cup, cooled.",
        "plant:mulberry": "Pick young leaves in spring, dry them until crisp, and steep 1 teaspoon in a cup of just-boiled water for 5 minutes. Mention it to your doctor if you take diabetes medicine.",
        "plant:loquat": "Use older, leathery leaves: wipe the fuzz off the underside (it irritates the throat), slice, and simmer 2 leaves in 2 cups of water for 15 minutes. Strain through cloth and sweeten with honey.",
        "plant:pomegranate": "Roll the ripe fruit to burst the seeds inside, then squeeze, or pop the seeds out under water. The juice is the part to use; skip home remedies from the rind.",
        "plant:olive": "Pick clean, unsprayed leaves, dry them, and steep 1 teaspoon crumbled in a cup of just-boiled water for 10 minutes. It is bitter. Mention it to your doctor if you take blood-pressure medicine.",
        "plant:moringa": "Strip the small leaflets from the stems and add a handful to soups, eggs or rice in the last minute of cooking. To keep them, dry in the shade and crumble to a powder: a teaspoon a day in food.",
        "plant:barbadoscherry": "Eat the cherries fresh the day they are picked, bright red and soft: the vitamin C falls quickly once picked, and with cooking.",
        "plant:passionfruit": "The tea is made from the leaves and flowers of the native maypop, dried: 1 teaspoon in a cup of just-boiled water for 10 minutes at bedtime. Not for use with sedatives or in pregnancy.",
        "plant:pineapple": "The enzyme is strongest in the core of the fresh fruit, which most people throw away. Eat it raw: canning and cooking destroy it.",
        "plant:lemongrass": "Twist off outer stalks once they are half an inch thick. Bruise one stalk or a handful of cut leaves and simmer in 2 cups of water for 5 to 10 minutes.",
        "plant:pricklypear": "Cut young pads with tongs, burn or scrape off every spine and hair, then slice and boil or grill them as a vegetable with a meal.",
        "plant:beautyberry": "Crush a handful of fresh leaves and rub them on arms and legs before going out. Try a small patch of skin first.",
        "plant:sawpalmetto": "The supplements are a measured extract of the ripe berries. The raw berries taste foul and wild picking needs a state permit, so buy it, don't brew it.",
        "plant:rose": "Leave spent flowers on in fall so hips form. Pick them red and soft, split them, scrape out the hairy seeds, and simmer a tablespoon of hips in a cup of water for 10 minutes. Only from roses that were never sprayed.",
        "plant:aloe": "Cut a thick outer leaf, stand it cut end down for 10 minutes so the yellow sap drains away, then slice it open and scoop out the clear gel. Smooth it on the burn. Keep cut leaves wrapped in the fridge for a week.",
        "plant:ginger": "Only cooking ginger and turmeric are used, and they grow the same way as the garden kinds: shade, moisture, harvest when the tops yellow in fall. Simmer a few slices of fresh root in a cup of water for 10 minutes.",
        "plant:firebush": "The traditional wash is a handful of leaves simmered in water for 10 minutes, cooled, and dabbed on the skin. It is not taken by mouth.",
        "plant:waxmyrtle": "This is an old remedy best left in the books: the bark is harsh on the stomach. The safe old use is the berries, boiled so the wax floats off for scented candles.",
    ]

    static let edibleHow: [String: String] = [
        "crop:calendula": "Pick fully open flowers in the morning, pull the petals from the bitter green base, and scatter them fresh on salads or rice. They dry well for winter.",
        "crop:borage": "Pick the blue stars the day they open and use them at once: on salads, in drinks, or frozen in ice cubes. Young leaves taste of cucumber; a few, not a bowlful.",
        "crop:lavender": "Use the buds just as they open, a pinch at a time: it goes soapy fast. English kinds taste best. Dry the spikes upside down in the shade.",
        "crop:englishdaisy": "Use young leaves and just-opened flowers from unsprayed plants. Pull the petals for salads; the centers are bitter.",
        "crop:sunflower": "Cut the head when the back turns yellow-brown and the seeds are plump, and cover it with a paper bag before the birds find it. Hang it to dry, rub the seeds out, soak in salt water overnight and roast.",
        "crop:roselle": "Pick the red calyces about 10 days after each flower drops, while they are plump and snap off cleanly. Pop out the seed pod and use them fresh, or dry them for tea.",
        "crop:sweetpotato": "Dig the roots before soil cools below 55°F, cure them a week somewhere warm and humid so they sweeten, then store them cool. Pick the tender leaf tips all summer and cook them like spinach.",
        "crop:lemonmint": "Pick leaves any time and flower heads as they open. Use fresh in tea or as a stand-in for oregano.",
        "plant:moringa": "Cut the tree to waist height each spring so the leaves stay in reach. Strip the leaflets and cook them like spinach, pick the pods young and thin like green beans, and eat the flowers cooked.",
        "plant:olive": "Raw olives are too bitter to eat. Pick them green to purple in fall and cure them in brine for 4 to 6 weeks, changing it weekly, or press them for oil.",
        "plant:coffee": "Pick the cherries when deep red. Squeeze out the two beans, ferment them in water a day or two until the slime rinses off, dry them for a week, hull, then roast in a hot pan until brown.",
        "plant:sugarcane": "Cut canes at the ground in late fall once the lower leaves have dried. Peel a section and chew it, or press it for juice.",
        "plant:pricklypear": "Handle with tongs. Burn the fine hair-spines off over a flame, then peel. Young pads are sliced and cooked; ripe fruit is peeled and eaten fresh or juiced.",
        "plant:beautyberry": "The raw berries are bland and puckery. Pick them fully purple in fall, simmer and strain them, and use the juice for jelly.",
        "plant:yaupon": "Pick young leaves, dry them, and roast them in a low oven until they brown and smell toasty. Steep like tea. Use the leaves only, never the berries.",
        "plant:monstera": "Wait until the green scales at the base loosen and fall off by themselves, usually a year after flowering. Eat only the part that has shed its scales; the rest will burn your mouth.",
        "plant:banana": "Cut the whole bunch when the fruit has rounded out and the top hand starts to yellow, then hang it in the shade to ripen. Cut that stem down afterward; the next pup takes over.",
        "plant:pineapple": "It is ripe when the shell turns gold from the bottom up and it smells sweet. It does not sweeten after picking.",
        "plant:loquat": "Pick when fully orange and slightly soft. Peel if you like, and spit out the seeds: they are poisonous.",
        "plant:dragonfruit": "Pick when the fruit is fully colored and the little wings on it start to wither, about a month after the flower.",
        "plant:fig": "A ripe fig droops on its stem and is soft at the neck. It does not ripen once picked. Wear gloves if the sap bothers your skin.",
        "plant:rose": "Use petals from fragrant roses that were never sprayed; snip off the bitter white base of each petal.",
        "plant:perennialpeanut": "Pick the yellow flowers fresh for salads, from a patch that isn't walked on or sprayed.",
    ]

    static let neighborHow: [String: String] = [
        "crop:mint": "Grow it in a pot and stand the pot at the end of the cabbage or tomato row. Brush or pinch it as you pass to release the scent. Planted in the bed itself, it takes the bed over.",
        "crop:pennyroyal": "Keep it in a low pot or a contained edge beside the cabbage family, and brush it as you pass to release the scent.",
        "crop:corn": "Plant the corn first in a block. When it is 6 inches tall, sow a bean at the foot of each stalk; a week later, sow squash or pumpkin between the hills.",
        "crop:snapbean": "Sow bush beans between or beside heavy feeders. When they finish, cut the plants off at the soil and leave the roots in: that is where the nitrogen is.",
        "crop:southernpea": "Sow it thickly in any bed that is empty for the summer. Cut it at the soil before it sets seed and leave the roots and tops as mulch for the fall crop.",
        "crop:radish": "Mix a pinch of radish seed into the same row as carrots or lettuce. The radishes are up in days, mark the row, and are pulled before the slow crop needs the room.",
        "crop:borage": "One plant at each end of the tomato, squash or strawberry bed is enough; it gets 2 ft wide. Let it flower and self-sow.",
        "crop:calendula": "Dot plants every 3 or 4 ft along the bed edge. Keep picking the spent flowers so it blooms all season, and leave any aphids on it for the hoverflies.",
        "crop:yarrow": "Plant a clump at the end of a bed and let it flower: the flat flower heads are landing pads for ladybugs, hoverflies and tiny wasps.",
        "crop:dill": "Let a few plants at the bed edge go to flower near the cabbage family and cucumbers. Keep it a bed away from carrots and pull it from tomatoes before it gets big.",
        "crop:cilantro": "When it bolts in warm weather, leave it: the flowers are the useful part. Sow a little every few weeks so some is always in bloom.",
        "crop:basil": "Set one basil plant between every two tomatoes or peppers, on the sunny side. Pinch the tips for the kitchen but let a few stems flower for the bees.",
        "crop:mustard": "Sow a row along the edge of the cabbage bed two weeks before the main crop. When pests gather on it, pull that row and bag it, pests and all.",
        "crop:cleome": "Plant a clump at the edge of the squash or bean bed. Check it in the morning and knock the stink bugs into a bucket of soapy water.",
        "crop:sunflower": "Sow a row on the north side so it doesn't shade the bed, and let cucumbers or beans climb the stalks once they are 2 ft tall.",
        "crop:onion": "Run a row of onions on each side of the carrots, or dot them through the cabbage bed.",
        "crop:carrot": "Alternate rows of carrots with rows of onions or leeks, about 8 inches apart.",
        "crop:lemongrass": "Plant a clump at the windward corner of the bed or beside where you sit. Brush the leaves to release the scent.",
        "crop:butterflyweed": "Plant three or more together in full sun near the beds, and never spray them. Expect the caterpillars to strip the leaves; the plant grows back.",
        "plant:perennialpeanut": "Use it as a living mulch under fruit trees or along bed paths. Mow it once or twice a year; the clippings feed the soil.",
        "plant:sunshinemimosa": "Let it fill sunny paths and edges around the beds. Mow it like a lawn.",
        "plant:milkweed": "Plant three or more together within sight of the beds and never spray them. Cut tropical milkweed to the ground each fall so monarchs keep moving south.",
        "plant:banana": "Chop spent stems and leaves and lay them as mulch around heavy feeders.",
        "plant:mulberry": "Plant it where birds can reach it before they reach your other fruit, away from paths and cars.",
    ]

    /// Of the crops growing in the same bed, which are good neighbors for this one and which aren't.
    func neighbors(among ids: Set<String>) -> (good: [String], bad: [String]) {
        (goodWith.filter(ids.contains), keepFrom.filter(ids.contains))
    }

    private static let brassicaFriends = ["onion", "garlic", "celery", "dill", "beet", "chard", "calendula", "thyme", "rosemary", "sage", "mint"]
    private static let brassicaFoes = ["tomato", "strawberry"]
    private static let brassicaNote = "Strong-smelling herbs and onions make it harder for cabbage moths to find it, and dill and calendula bring in the tiny wasps that kill caterpillars."
    private static let beans = ["snapbean", "limabean", "southernpea", "peas"]

    static let crops: [String: PlantTraits] = [
        "tomato": .init(edible: "the ripe fruit (leaves and stems are not for eating)",
                        goodWith: ["basil", "carrot", "onion", "chives", "garlic", "parsley", "borage", "calendula", "lettuce"], keepFrom: ["potato", "corn", "broccoli", "cabbage", "dill"],
                        neighborNote: "Basil and borage draw pollinators and are said to throw hornworm moths off the scent. Potato shares its blights and corn shares its fruitworm."),
        "pepper": .init(edible: "the fruit, green or ripe", medicinal: "Hot peppers: the heat (capsaicin) is used in rubs for sore muscles and joints.",
                        goodWith: ["basil", "onion", "carrot", "okra", "parsley", "lemongrass"], keepFrom: ["potato"],
                        neighborNote: "Taller okra gives it the light afternoon shade it likes in summer."),
        "eggplant": .init(edible: "the fruit, cooked", goodWith: ["snapbean", "pepper", "thyme", "calendula", "malabar"], keepFrom: ["potato"],
                          neighborNote: "Bush beans feed the soil beside it. Potato draws the same beetles and blights."),
        "okra": .init(edible: "the young pods; the flowers and young leaves too", goodWith: ["pepper", "basil", "southernpea", "cucumber", "sunflower", "sweetpotato"], keepFrom: ["roselle"],
                      neighborNote: "Tall and open, so it shades peppers and greens lightly. Roselle is a close cousin with the same pests."),
        "cucumber": .init(edible: "the fruit", goodWith: ["corn", "snapbean", "peas", "radish", "dill", "sunflower", "borage"], keepFrom: ["potato", "sage", "rosemary"],
                          neighborNote: "Climbs corn and sunflowers; dill and borage bring the bees it needs to set fruit."),
        "squash": .init(edible: "the fruit, the flowers and the young shoot tips", goodWith: ["corn", "snapbean", "borage", "radish", "calendula", "cleome"], keepFrom: ["potato"],
                        neighborNote: "The old Three Sisters planting: corn for a pole, beans for nitrogen, squash to shade the ground."),
        "pumpkin": .init(edible: "the flesh, the seeds and the flowers", goodWith: ["corn", "snapbean", "sunflower", "borage"], keepFrom: ["potato"],
                         neighborNote: "Runs under corn and sunflowers and shades out weeds."),
        "watermelon": .init(edible: "the fruit; the rind pickles and the seeds roast", goodWith: ["corn", "radish", "sunflower", "borage"], keepFrom: ["potato"],
                            neighborNote: "Needs bees: flowers nearby mean more melons."),
        "cantaloupe": .init(edible: "the fruit", goodWith: ["corn", "sunflower", "radish", "borage"], keepFrom: ["potato"], neighborNote: "Needs bees: flowers nearby mean more melons."),
        "corn": .init(edible: "the kernels", medicinal: "Corn silk tea is an old remedy for the bladder and kidneys.",
                      goodWith: ["snapbean", "limabean", "southernpea", "squash", "pumpkin", "cucumber", "watermelon", "sunflower"], keepFrom: ["tomato", "celery"],
                      neighborNote: "Beans climb it and feed it; squash shades its roots. Tomato shares the earworm."),
        "snapbean": .init(edible: "the pods and the beans", goodWith: ["corn", "cucumber", "carrot", "squash", "eggplant", "strawberry", "radish", "potato"],
                          keepFrom: ["onion", "garlic", "chives", "leek", "greenonion"],
                          neighborNote: "Its roots add nitrogen for hungry neighbors. The onion family stunts beans."),
        "limabean": .init(edible: "the beans, always cooked", goodWith: ["corn", "cucumber", "carrot"], keepFrom: ["onion", "garlic", "chives", "leek", "greenonion"],
                          neighborNote: "Adds nitrogen to the soil. The onion family stunts beans.", caution: "Raw lima beans hold a cyanide compound. Boil them 10 minutes and pour off the water."),
        "southernpea": .init(edible: "the peas, the young pods and the leaf tips", goodWith: ["corn", "okra", "cucumber", "squash", "sweetpotato"], keepFrom: ["onion", "garlic"],
                             neighborNote: "The best summer soil-builder here: it adds nitrogen and shades out weeds."),
        "sweetpotato": .init(edible: "the roots, and the leaves as cooked greens", goodWith: ["okra", "southernpea", "thyme", "dill"], keepFrom: ["squash", "pumpkin"],
                             neighborNote: "Covers the ground under tall okra. Squash and pumpkin fight it for the same space."),
        "malabar": .init(edible: "the leaves and shoot tips, raw or cooked", goodWith: ["okra", "pepper", "eggplant"], neighborNote: "Climbs a trellis and shades the roots of summer crops."),
        "roselle": .init(edible: "the red calyces for tea, jam and sauce; the young leaves as sour greens",
                         medicinal: "Hibiscus tea from the calyces is drunk for blood pressure and as a cooling drink; studies back a mild effect.",
                         goodWith: ["southernpea", "basil", "sweetpotato"], keepFrom: ["okra"], neighborNote: "Okra is a close cousin with the same pests and nematodes.",
                         caution: "The tea can add to the effect of blood-pressure medicine."),
        "sunflower": .init(edible: "the seeds; the petals and unopened buds too", goodWith: ["corn", "cucumber", "squash", "pumpkin", "watermelon", "cantaloupe", "okra"], keepFrom: ["potato", "snapbean"],
                           neighborNote: "A living trellis and a magnet for bees and for birds that eat caterpillars. Its roots and hulls slow the growth of potatoes and pole beans."),
        "basil": .init(edible: "the leaves and flowers", medicinal: "Basil tea is a folk remedy for an upset stomach and gas.",
                       goodWith: ["tomato", "pepper", "eggplant", "okra", "lemongrass"], keepFrom: ["sage"],
                       neighborNote: "Left to flower, it feeds bees all summer. Likes the same water and heat as tomatoes and peppers; sage wants it drier."),
        "blackberry": .init(edible: "the ripe berries", medicinal: "Blackberry leaf tea is an old remedy for a sore throat and a loose stomach.",
                            goodWith: ["borage", "chives", "garlic", "mint", "yarrow", "calendula"], keepFrom: ["tomato", "pepper", "eggplant", "potato"],
                            neighborNote: "Bees work the spring flowers hard. Keep it away from tomatoes, peppers, eggplant and potatoes, which carry a wilt disease that lives in the soil and kills the canes."),
        "strawberry": .init(edible: "the fruit", medicinal: "Strawberry leaf tea is an old remedy for a loose stomach.",
                            goodWith: ["lettuce", "spinach", "onion", "garlic", "borage", "thyme", "snapbean", "chives"], keepFrom: ["broccoli", "cabbage", "cauliflower", "collards", "kale", "brusselssprouts"],
                            neighborNote: "Borage brings bees and is said to sweeten the berries. The cabbage family stunts it."),
        "broccoli": .init(edible: "the heads, stems and leaves", goodWith: brassicaFriends, keepFrom: brassicaFoes, neighborNote: brassicaNote),
        "cabbage": .init(edible: "the head and outer leaves", medicinal: "Cabbage juice is a folk remedy for stomach ulcers, and bruised leaves were laid on swellings.",
                         goodWith: brassicaFriends, keepFrom: brassicaFoes, neighborNote: brassicaNote),
        "cauliflower": .init(edible: "the head and leaves", goodWith: brassicaFriends, keepFrom: brassicaFoes, neighborNote: brassicaNote),
        "collards": .init(edible: "the leaves", goodWith: brassicaFriends, keepFrom: brassicaFoes, neighborNote: brassicaNote),
        "kale": .init(edible: "the leaves", goodWith: brassicaFriends, keepFrom: brassicaFoes, neighborNote: brassicaNote),
        "brusselssprouts": .init(edible: "the sprouts and the leafy top", goodWith: brassicaFriends, keepFrom: brassicaFoes, neighborNote: brassicaNote),
        "mustard": .init(edible: "the leaves; the flowers and seeds too", medicinal: "Ground mustard seed made the old mustard plaster for chest colds and sore muscles.",
                         goodWith: ["peas", "lettuce", "onion", "dill"], keepFrom: ["strawberry", "turnip"],
                         neighborNote: "Flea beetles and harlequin bugs prefer it, so a row of mustard draws them off cabbage and broccoli.",
                         caution: "A mustard plaster left on too long blisters the skin."),
        "lettuce": .init(edible: "the leaves", goodWith: ["carrot", "radish", "strawberry", "chives", "onion", "garlic", "cilantro", "calendula", "beet"],
                         neighborNote: "Tucks into the shade of taller crops, which keeps it from bolting. Chives and garlic put off aphids."),
        "spinach": .init(edible: "the leaves", goodWith: ["strawberry", "peas", "radish", "lettuce", "cilantro", "onion"], keepFrom: ["potato"],
                         neighborNote: "Peas shade it and feed it as the weather warms."),
        "chard": .init(edible: "the leaves and stalks", goodWith: ["onion", "garlic", "snapbean", "cabbage", "lettuce"], keepFrom: ["potato"],
                       neighborNote: "Beans feed it; onions and garlic put off leafminers and aphids."),
        "peas": .init(edible: "the peas, the pods of snow and snap kinds, and the shoot tips", goodWith: ["carrot", "radish", "turnip", "cucumber", "corn", "lettuce", "spinach", "mint"],
                      keepFrom: ["onion", "garlic", "chives", "leek", "greenonion"], neighborNote: "Adds nitrogen for leafy neighbors. The onion family stunts peas."),
        "beet": .init(edible: "the roots and the leaves", goodWith: ["onion", "garlic", "lettuce", "broccoli", "cabbage", "kale", "snapbean"],
                      neighborNote: "Its leaves are rich in minerals and make good mulch for the bed."),
        "carrot": .init(edible: "the roots; the leaves in small amounts", goodWith: ["onion", "leek", "chives", "greenonion", "rosemary", "sage", "lettuce", "tomato", "peas", "radish"], keepFrom: ["dill", "anise"],
                        neighborNote: "Onions and leeks hide its smell from carrot flies. Dill and anise are close cousins that stunt it and swap pests."),
        "radish": .init(edible: "the roots, the leaves and the green seed pods", goodWith: ["lettuce", "cucumber", "peas", "carrot", "squash", "spinach"],
                        neighborNote: "Up in days, so it marks slow rows like carrots and loosens the soil for them. Draws flea beetles off other crops."),
        "turnip": .init(edible: "the roots and the leaves", goodWith: ["peas", "onion", "garlic", "thyme", "mint"], keepFrom: ["potato", "mustard"], neighborNote: "Peas feed it."),
        "onion": .init(edible: "the bulb and the green tops", medicinal: "Onion syrup with honey is an old cough remedy.",
                       goodWith: ["carrot", "beet", "lettuce", "tomato", "pepper", "strawberry", "broccoli", "cabbage", "chard"], keepFrom: beans + ["sage"],
                       neighborNote: "Its smell hides carrots and cabbages from their pests. It stunts beans and peas."),
        "greenonion": .init(edible: "the whole plant", goodWith: ["carrot", "beet", "lettuce", "tomato", "pepper", "strawberry", "broccoli", "cabbage"], keepFrom: beans,
                            neighborNote: "Small enough to tuck between anything. Its smell puts off aphids and carrot flies; it stunts beans and peas."),
        "garlic": .init(edible: "the cloves, the green tops and the flower stalks",
                        medicinal: "Eaten for colds and for the heart and blood pressure; one of the better-studied kitchen remedies.",
                        goodWith: ["tomato", "strawberry", "broccoli", "cabbage", "kale", "carrot", "beet", "lettuce"], keepFrom: beans,
                        neighborNote: "Puts off aphids and spider mites. It stunts beans and peas.", caution: "Large amounts thin the blood: mention it before surgery or with blood thinners."),
        "leek": .init(edible: "the white stem and the tender green", goodWith: ["carrot", "celery", "onion", "strawberry", "lettuce"], keepFrom: ["snapbean", "limabean", "peas"],
                      neighborNote: "Carrots and leeks each hide the other from its fly."),
        "potato": .init(edible: "the tubers, cooked", goodWith: ["snapbean", "corn", "cabbage", "calendula", "cilantro"],
                        keepFrom: ["tomato", "eggplant", "pepper", "cucumber", "squash", "pumpkin", "sunflower"],
                        neighborNote: "Bush beans put off potato beetles. Tomato, eggplant and pepper are cousins that share its blights.",
                        caution: "Green skin, sprouts, leaves and berries are poisonous. Cut green parts away deeply."),
        "cilantro": .init(edible: "the leaves, stems, roots and the seeds (coriander)", medicinal: "Coriander seed tea is a folk remedy for gas and an upset stomach.",
                          goodWith: ["spinach", "lettuce", "tomato", "potato", "anise"],
                          neighborNote: "Let some flower: the tiny blooms feed hoverflies and wasps that eat aphids and caterpillars."),
        "dill": .init(edible: "the leaves, flowers and seeds", medicinal: "Dill seed tea (gripe water) is an old remedy for gas and colic.",
                      goodWith: ["broccoli", "cabbage", "collards", "kale", "cucumber", "lettuce", "onion", "corn"], keepFrom: ["carrot", "tomato"],
                      neighborNote: "In flower it brings ladybugs and wasps that hunt caterpillars. It feeds black swallowtail caterpillars too: plant extra."),
        "parsley": .init(edible: "the leaves and stems", medicinal: "Chewed to freshen breath, and drunk as a tea to shed water.",
                         goodWith: ["tomato", "pepper", "corn", "chives"], keepFrom: ["mint"],
                         neighborNote: "Flowers in its second year and feeds hoverflies. Black swallowtail caterpillars eat it."),
        "celery": .init(edible: "the stalks, leaves and seeds", goodWith: ["leek", "onion", "cabbage", "cauliflower", "broccoli", "tomato", "snapbean", "spinach"], keepFrom: ["corn", "potato"],
                        neighborNote: "Its smell puts off the white cabbage butterfly."),
        "chives": .init(edible: "the leaves and flowers", goodWith: ["carrot", "tomato", "lettuce", "strawberry", "broccoli", "parsley"], keepFrom: beans,
                        neighborNote: "Puts off aphids, and bees love the flowers. It stunts beans and peas."),
        "mint": .init(edible: "the leaves", medicinal: "Mint tea settles the stomach and eases a stuffy head.",
                      goodWith: ["cabbage", "broccoli", "kale", "tomato", "peas"], keepFrom: ["parsley"],
                      neighborNote: "Its smell puts off cabbage moths, ants and flea beetles. Keep it in a pot set beside the bed: in the ground it takes over."),
        "pennyroyal": .init(medicinal: "Once a tea for colds and a strewing herb against fleas. It is no longer thought safe to take.",
                            goodWith: ["cabbage", "broccoli", "kale"],
                            neighborNote: "Grown as a low mat that puts off ants, fleas and flea beetles. Keep it in a pot; it spreads like mint.",
                            caution: "Do not eat it or drink it as tea. Pennyroyal oil has killed people, and the plant is dangerous in pregnancy and to pets."),
        "lemonmint": .init(edible: "the leaves and flowers, as tea and seasoning", medicinal: "Bee balm tea is a folk remedy for colds and sore throats.",
                           goodWith: ["tomato", "squash", "cucumber", "echinacea", "butterflyweed"], neighborNote: "A top bee and butterfly plant: put it near anything that needs pollinating."),
        "anise": .init(edible: "the seeds, leaves and flowers", medicinal: "Anise seed tea is taken for gas, coughs and to settle the stomach.",
                       goodWith: ["cilantro", "cabbage"], keepFrom: ["carrot"], neighborNote: "Its flowers feed wasps that kill caterpillars. Cilantro sown beside it helps both sprout."),
        "yarrow": .init(medicinal: "The leaves were pressed on cuts to stop bleeding, and the tea was drunk for fevers and colds.",
                        goodWith: ["broccoli", "cabbage", "tomato", "rosemary", "thyme", "lavender", "echinacea"],
                        neighborNote: "One of the best plants for bringing in ladybugs, hoverflies and tiny wasps. Good at the end of any bed.",
                        caution: "Not for use in pregnancy. Some people get a rash from handling it."),
        "rosemary": .init(edible: "the leaves and flowers", medicinal: "Rosemary tea and oil are used for memory, headaches and sore muscles.",
                          goodWith: ["cabbage", "broccoli", "carrot", "snapbean", "sage", "thyme", "lavender"], keepFrom: ["cucumber", "pumpkin"],
                          neighborNote: "Its scent puts off cabbage moths and carrot flies. Wants it dry, so keep it at the edge away from thirsty crops."),
        "thyme": .init(edible: "the leaves and flowers", medicinal: "Thyme tea is a long-standing remedy for coughs and sore throats.",
                       goodWith: ["cabbage", "broccoli", "strawberry", "eggplant", "tomato", "rosemary", "sage", "lavender"],
                       neighborNote: "A low edging that puts off cabbage worms and feeds small bees."),
        "sage": .init(edible: "the leaves and flowers", medicinal: "Sage tea is gargled for sore throats and drunk for hot flashes and sweating.",
                      goodWith: ["rosemary", "cabbage", "broccoli", "carrot", "strawberry", "tomato", "thyme"], keepFrom: ["cucumber", "onion", "basil"],
                      neighborNote: "Puts off cabbage moths and carrot flies. Wants it drier than cucumbers and basil do.",
                      caution: "Not for daily use over months, or in pregnancy."),
        "lavender": .init(edible: "the flowers, in baking and tea", medicinal: "The scent and the tea are used for sleep and nerves, and the oil for small burns and bites.",
                          goodWith: ["rosemary", "thyme", "sage", "yarrow", "echinacea", "cabbage"], neighborNote: "Draws bees and butterflies; its scent puts off moths and fleas."),
        "lemongrass": .init(edible: "the lower stalks, and the leaves for tea", medicinal: "Lemongrass tea is drunk for fevers, stomach aches and to help sleep.",
                            goodWith: ["basil", "pepper", "tomato", "okra"], neighborNote: "A citronella cousin: a clump by the bed helps keep mosquitoes off you, and makes a windbreak."),
        "borage": .init(edible: "the flowers, and young leaves in small amounts", medicinal: "Borage tea was drunk for fevers and to lift the spirits.",
                        goodWith: ["tomato", "strawberry", "squash", "cucumber", "pumpkin", "cabbage"],
                        neighborNote: "Bees can't leave it alone, so plant it by anything that needs pollinating. Said to put off tomato hornworms.",
                        caution: "The leaves hold compounds that harm the liver in quantity: a garnish, not a salad."),
        "calendula": .init(edible: "the petals", medicinal: "Petals steeped in oil make the classic salve for scrapes, rashes and dry skin.",
                           goodWith: ["tomato", "lettuce", "broccoli", "cabbage", "kale", "carrot", "peas", "squash", "potato"],
                           neighborNote: "Brings hoverflies whose young eat aphids, and aphids go to it before your crops."),
        "echinacea": .init(medicinal: "Root and flower tea is taken at the first sign of a cold.",
                           goodWith: ["yarrow", "lavender", "lemonmint", "butterflyweed", "thyme"], neighborNote: "Feeds butterflies and bees for months, and goldfinches eat the seed.",
                           caution: "People allergic to ragweed or daisies may react to it."),
        "butterflyweed": .init(medicinal: "The root was called pleurisy root and used for chest complaints. It is not safe to dose yourself with.",
                               goodWith: ["echinacea", "yarrow", "lemonmint", "lavender"],
                               neighborNote: "A host plant for monarchs and a nectar plant for most butterflies. Put it where caterpillars eating it to the stem won't bother you.",
                               caution: "The root and leaves are poisonous in quantity, to people, pets and livestock."),
        "cleome": .init(goodWith: ["squash", "cucumber", "corn", "snapbean"],
                        neighborNote: "Draws bees, hummingbirds and hawk moths. Stink bugs and harlequin bugs gather on it, so you can knock them into soapy water there instead of off your crops. Keep it a bed away from cabbage and broccoli."),
        "englishdaisy": .init(edible: "the petals and young leaves, in salads", medicinal: "Once called bruisewort: the leaves were laid on bruises and sprains.",
                              goodWith: ["lettuce", "spinach", "chives", "strawberry"], neighborNote: "A low winter edging that feeds small bees when little else is in flower."),
    ]

    private static func toxic(_ what: String) -> PlantTraits { PlantTraits(caution: what) }
    private static func helper(_ how: String) -> PlantTraits { PlantTraits(neighborNote: how) }

    static let landscape: [String: PlantTraits] = [
        // Food from plants outside the fruit groups, and fruit with more to say
        "lemon": .init(edible: "the fruit, juice and zest", medicinal: "Lemon with honey in hot water is the household remedy for colds and sore throats.", neighborNote: "Bees work the blossoms."),
        "meyerlemon": .init(edible: "the fruit, juice and zest", medicinal: "Lemon with honey in hot water is the household remedy for colds and sore throats.", neighborNote: "Bees work the blossoms."),
        "papaya": .init(edible: "the ripe fruit; green fruit cooked", medicinal: "The green fruit's enzyme (papain) is used to aid digestion and tenderize meat.", caution: "The milky sap of green fruit irritates skin, and unripe papaya is avoided in pregnancy."),
        "guava": .init(edible: "the fruit", medicinal: "Guava leaf tea is a common remedy for diarrhea."),
        "banana": .init(edible: "the fruit, and the flower bud cooked", neighborNote: "Chopped stems and leaves make a rich mulch for nearby beds."),
        "fig": .init(edible: "the ripe fruit", caution: "The milky sap irritates skin and makes it burn in sunlight."),
        "mulberry": .init(edible: "the ripe berries", medicinal: "Mulberry leaf tea is drunk to steady blood sugar.", neighborNote: "Birds take mulberries first and leave other fruit alone.", caution: "Unripe berries and the sap upset the stomach."),
        "loquat": .init(edible: "the ripe fruit", medicinal: "Loquat leaf syrup is a traditional cough remedy.", caution: "The seeds are poisonous; don't chew them."),
        "pomegranate": .init(edible: "the juicy seeds", medicinal: "The juice is drunk for the heart, and the rind was used for stomach upsets."),
        "olive": .init(edible: "the fruit once cured, and its oil", medicinal: "Olive leaf tea is taken for blood pressure and colds."),
        "moringa": .init(edible: "the leaves, flowers and young pods", medicinal: "The leaves are eaten as a tonic, rich in vitamins and iron, and taken for blood sugar.", caution: "The root and bark are not safe to eat, and it is avoided in pregnancy."),
        "sugarcane": .init(edible: "the juice pressed or chewed from the cane"),
        "coffee": .init(edible: "the roasted beans; the ripe cherry pulp is sweet"),
        "dragonfruit": .init(edible: "the fruit, and the flower buds cooked"),
        "barbadoscherry": .init(edible: "the fruit", medicinal: "Among the richest fruits in vitamin C; eaten for colds."),
        "passionfruit": .init(edible: "the pulp of the ripe fruit", medicinal: "Passion flower leaf tea is a traditional aid for sleep and nerves.", neighborNote: "Host plant for gulf fritillary and zebra longwing butterflies."),
        "pineapple": .init(edible: "the fruit", medicinal: "Its enzyme (bromelain) is used for swelling and digestion."),
        "blueberry": .init(edible: "the berries", neighborNote: "Needs acid soil, so it pairs with azaleas, camellias and gardenias, not the vegetable bed."),
        "muscadine": .init(edible: "the grapes; the leaves for stuffing"),
        "lemongrass": .init(edible: "the lower stalks, and the leaves for tea", medicinal: "Lemongrass tea is drunk for fevers, stomach aches and to help sleep.", neighborNote: "A citronella cousin that helps keep mosquitoes off a sitting area."),
        "pricklypear": .init(edible: "the pads (nopales) and the fruit, once the hair-spines are burned off", medicinal: "The pads are eaten to steady blood sugar."),
        "beautyberry": .init(edible: "the berries, as jelly", medicinal: "Crushed leaves rubbed on the skin are a folk mosquito repellent that tests have backed up.", neighborNote: "Birds eat the berries in fall and winter."),
        "seagrape": .init(edible: "the ripe fruit, fresh or as jelly", neighborNote: "Feeds birds and gives shelter."),
        "pindo": .init(edible: "the orange fruit, fresh or as jelly"),
        "sabalpalm": .init(edible: "the small black fruit; the heart is edible but taking it kills the palm", neighborNote: "The flowers are a major honey source and the fruit feeds birds."),
        "sawpalmetto": .init(medicinal: "The berries are the source of the saw palmetto supplements taken for the prostate.", neighborNote: "A heavy nectar plant for bees, and cover for wildlife."),
        "simpsonstopper": .init(edible: "the ripe orange berries", neighborNote: "Flowers for bees, berries for birds."),
        "yaupon": .init(edible: "the leaves, roasted for a tea with caffeine", neighborNote: "Berries feed birds in winter.", caution: "The berries make people sick; only the leaves are used."),
        "rose": .init(edible: "the petals and the hips, from unsprayed plants", medicinal: "Rose hip tea is taken for colds; the hips are rich in vitamin C."),
        "hibiscus": .init(edible: "the flowers, as a garnish or tea"),
        "societygarlic": .init(edible: "the leaves and flowers, with a mild garlic taste", neighborNote: "Its smell is said to put off moles and deer."),
        "aloe": .init(medicinal: "The clear gel inside the leaf soothes burns, sunburn and scrapes.", neighborNote: "Winter flowers for hummingbirds.", caution: "The yellow sap under the skin is a harsh laxative, and the plant is poisonous to cats and dogs."),
        "ginger": .init(medicinal: "Cooking ginger and turmeric, grown the same way, are taken for nausea and sore joints. The showy garden gingers are not for eating."),
        "firebush": .init(edible: "the ripe black berries, tart", medicinal: "The leaves are a traditional wash for rashes and stings in the Caribbean.", neighborNote: "Hummingbirds, butterflies and bees all summer; birds eat the berries."),
        "magnolia": .init(edible: "the petals, pickled or as a ginger-like spice"),
        "bamboo": .init(edible: "the young shoots of some kinds, boiled first", neighborNote: "A source of free garden stakes."),
        "monstera": .init(edible: "the fruit, only when fully ripe and the scales fall off by themselves", caution: "Unripe fruit, leaves and sap burn the mouth and are poisonous to pets."),
        // Plants that help the rest of the garden
        "perennialpeanut": .init(edible: "the yellow flowers, with a nutty taste", neighborNote: "Takes nitrogen from the air and feeds the soil, and its flowers feed bees."),
        "sunshinemimosa": helper("Takes nitrogen from the air and feeds the soil. Bees work the flowers and it hosts the little sulphur butterfly."),
        "pentas": helper("One of the best nectar plants for butterflies and hummingbirds, which brings pollinators to the vegetable beds."),
        "firecracker": helper("Feeds hummingbirds and butterflies nearly all year."),
        "bottlebrush": helper("Bees and hummingbirds crowd the flowers."),
        "plumbago": helper("Host plant for the cassius blue butterfly, and a nectar plant."),
        "bluedaze": helper("Feeds small native bees."),
        "mexicanheather": helper("Covered in bees most of the year: good beside crops that need pollinating."),
        "thryallis": helper("Nectar for butterflies and bees most of the year."),
        "muhlygrass": helper("Shelter for ladybugs and other helpful insects over winter."),
        "waxmyrtle": .init(medicinal: "Bayberry root bark was an old remedy for colds and sore gums.", neighborNote: "Its roots add nitrogen to poor sand, and birds eat the waxy berries."),
        "liveoak": helper("Hosts hundreds of kinds of caterpillars that feed nesting birds, which then hunt pests in the garden."),
        // Poisonous or irritating
        "milkweed": .init(neighborNote: "The only food monarch caterpillars can eat, and a nectar plant for many butterflies.", caution: "The milky sap is poisonous and badly irritates eyes. Wash your hands after cutting it."),
        "lantana": .init(neighborNote: "A strong butterfly plant.", caution: "The green berries and leaves are poisonous to children, pets and livestock."),
        "jatropha": .init(neighborNote: "Butterflies and hummingbirds visit all year.", caution: "Seeds and sap are poisonous."),
        "duranta": .init(neighborNote: "Butterflies work the flowers.", caution: "The golden berries and the leaves are poisonous to people and pets."),
        "coontie": .init(neighborNote: "The only host plant of the rare atala butterfly.", caution: "Every part is poisonous, the seeds most of all. The old starch was only safe after long washing."),
        "oleander": toxic("Every part is deadly, even the smoke from burning it and water the flowers stood in."),
        "sago": toxic("Every part is poisonous, and the seeds kill dogs."),
        "cardboardpalm": toxic("The seeds and leaves are poisonous to people and pets."),
        "angeltrumpet": toxic("Every part is poisonous and causes dangerous hallucinations. Wash your hands after pruning."),
        "allamanda": toxic("The sap irritates skin and every part upsets the stomach."),
        "plumeria": toxic("The milky sap irritates skin and eyes."),
        "desertrose": toxic("The sap is a heart poison. Wear gloves to prune it."),
        "crownofthorns": toxic("The milky sap irritates skin and eyes and is poisonous if eaten."),
        "pencilcactus": toxic("The milky sap burns skin and can blind for days if it gets in an eye."),
        "croton": toxic("The sap stains, irritates skin and is poisonous if eaten."),
        "azalea": toxic("Leaves, flowers and nectar are poisonous to people and pets."),
        "hydrangea": toxic("Leaves and buds are poisonous if eaten."),
        "dieffenbachia": toxic("The sap burns the mouth and throat and can swell them shut."),
        "elephantear": toxic("Raw leaves and stems burn the mouth. Only true taro is eaten, and only well cooked."),
        "alocasiaodora": toxic("Every part burns the mouth and throat, and the sap irritates skin. It is not the edible taro."),
        "caladium": toxic("Every part burns the mouth; poisonous to pets."),
        "selloum": toxic("Leaves and sap burn the mouth and are poisonous to pets."),
        "xanadu": toxic("Leaves and sap burn the mouth and are poisonous to pets."),
        "pothos": toxic("Leaves burn the mouth and are poisonous to cats and dogs."),
        "peacelily": toxic("Leaves burn the mouth and are poisonous to cats and dogs."),
        "aglaonema": toxic("Leaves and sap burn the mouth and are poisonous to pets."),
        "tiplant": toxic("Poisonous to cats and dogs."),
        "dracaena": toxic("Poisonous to cats and dogs."),
        "snakeplant": toxic("Mildly poisonous to cats and dogs."),
        "kalanchoe": toxic("Poisonous to cats, dogs and livestock."),
        "schefflera": toxic("Leaves irritate the mouth of pets and children."),
        "scheffleraarboricola": toxic("Leaves irritate the mouth of pets and children."),
        "rubbertree": toxic("The milky sap irritates skin."),
        "ficushedge": toxic("The milky sap irritates skin."),
        "ligustrum": toxic("The berries and leaves are poisonous."),
        "podocarpus": toxic("The seeds and leaves are poisonous to pets; the fleshy purple stalk under the seed is the only harmless part."),
        "clusia": toxic("The fruit and sap are poisonous."),
        "autographtree": toxic("The fruit and sap are poisonous to people and pets."),
        "boxwood": toxic("Leaves are poisonous to pets and livestock."),
        "oysterplant": toxic("The sap irritates skin and makes dogs itch."),
        "inchplant": toxic("The sap can make skin itch, and dogs that lie in it get a rash."),
        "purpleheart": toxic("The sap can make skin itch."),
        "agave": toxic("The raw sap blisters skin, and the leaf tips are needles."),
        "yucca": .init(edible: "the flower petals, cooked", caution: "The roots are not the cassava sold as yuca and are not for eating."),
        "foxtailfern": toxic("The red berries are poisonous to pets."),
        "bougainvillea": toxic("The thorns carry a sap that leaves an itchy rash."),
        "madagascarpalm": toxic("The sap is poisonous and the spines are sharp."),
        "mandevilla": toxic("The milky sap irritates skin."),
        "tabebuia": PlantTraits(neighborNote: "An early spring feast for bees."),
        "jasmine": toxic("The milky sap irritates skin. It is not the jasmine used for tea."),
        "holly": toxic("The berries make people and pets sick."),
        "canna": .init(edible: "the starchy roots, cooked, of the old kinds", neighborNote: "Hummingbirds visit the red and orange ones."),
    ]
}

/// The row of small tags: Edible, Medicinal, Good neighbor, Poisonous. Rest the pointer on one to see why and how.
struct TraitTags: View {
    let traits: PlantTraits
    var compact = false

    var body: some View {
        if !traits.tags.isEmpty {
            HStack(spacing: 5) {
                ForEach(traits.tags) { tag in TraitChip(traits: traits, tag: tag, compact: compact) }
            }
            .fixedSize()
        }
    }
}

/// One tag. Resting the pointer on it opens a card that says why the plant has the tag and how to get the benefit.
private struct TraitChip: View {
    let traits: PlantTraits
    let tag: PlantTraits.Tag
    let compact: Bool
    @State private var overChip = false
    @State private var overCard = false
    @State private var showing = false
    /// Clicking the tag keeps its card open until you click somewhere else.
    @State private var pinned = false
    @State private var pinnedAt = Date.distantPast

    var body: some View {
        Group {
            if compact {
                Image(systemName: tag.symbol).font(.caption2)
            } else {
                Label(tag.rawValue, systemImage: tag.symbol).font(.caption.weight(.medium)).labelStyle(.titleAndIcon)
            }
        }
        .padding(.horizontal, compact ? 5 : 7).padding(.vertical, 3)
        .foregroundStyle(tag.tint)
        .background(tag.tint.opacity(showing ? 0.3 : 0.14), in: Capsule())
        .overlay { if pinned { Capsule().strokeBorder(tag.tint, lineWidth: 1) } }
        .contentShape(Capsule())
        .onHover { inside in
            overChip = inside
            if inside {
                // A short pause, so sweeping the pointer down a list doesn't open a card on every row.
                Task { try? await Task.sleep(for: .milliseconds(300)); if overChip { showing = true } }
            } else {
                closeSoon()
            }
        }
        .onTapGesture {
            if pinned && showing && Date().timeIntervalSince(pinnedAt) > 0.5 {
                pinned = false; showing = false
                return
            }
            pinned = true; pinnedAt = Date(); showing = true
            // The click itself can make the system close the card, so open it again a moment later.
            Task { try? await Task.sleep(for: .milliseconds(200)); if pinned { showing = true } }
        }
        .onChange(of: showing) { _, open in
            // Closed by a click somewhere else: let go of the pin (but not during the click that set it).
            if !open, Date().timeIntervalSince(pinnedAt) > 0.5 { pinned = false }
        }
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            TraitCard(traits: traits, tag: tag, pinned: pinned) { pinned = false; showing = false }
                .onHover { inside in
                    overCard = inside
                    if !inside { closeSoon() }
                }
        }
        .accessibilityLabel("\(tag.rawValue). \(traits.why(tag)) \(traits.how(tag))")
        .accessibilityHint("Click to keep the details open")
        .accessibilityAddTraits(.isButton)
    }

    /// Closes the card once the pointer has left both the tag and the card, unless it is pinned.
    /// The short wait lets the pointer travel from the tag into the card to scroll it.
    private func closeSoon() {
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            if !overChip && !overCard && !pinned { showing = false }
        }
    }
}

/// What the hover card says: why this plant has the tag, and how to get the benefit or stay safe.
struct TraitCard: View {
    let traits: PlantTraits
    let tag: PlantTraits.Tag
    var pinned = false
    var close: (() -> Void)? = nil
    /// How tall the wrapped text is, so a short card stays short and a long one scrolls.
    @State private var textHeight: CGFloat = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label(traits.name.isEmpty ? tag.rawValue : "\(tag.rawValue): \(traits.name)", systemImage: tag.symbol)
                    .font(.headline).foregroundStyle(tag.tint)
                Spacer(minLength: 8)
                if pinned, let close {
                    Button(action: close) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).help("Close").accessibilityLabel("Close")
                }
            }
            // Short cards size to their text. Long ones stop growing and scroll.
            ScrollView {
                details.padding(.trailing, 10)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { textHeight = $0 }
            }
            .scrollIndicators(textHeight > 300 ? .visible : .hidden)
            .frame(height: min(max(textHeight, 24), 300))
            Text(pinned ? "Kept open. Click anywhere else to close." : "Click the tag to keep this open.")
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(width: 360, alignment: .leading)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            part("Why it has this tag", traits.why(tag))
            part(PlantTraits.howTitle(tag), traits.how(tag))
            if tag == .medicinal {
                Text(PlantTraits.medicalNote).font(.caption).foregroundStyle(.secondary).lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: 322, alignment: .leading)
    }

    @ViewBuilder private func part(_ title: String, _ text: String) -> some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                Text(text).font(.callout).lineLimit(nil).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// The same facts written out: what's eaten, the traditional use, the neighbors, the cautions.
struct TraitLines: View {
    let traits: PlantTraits
    /// Crops already growing in the bed in question, to call out friends and foes by name.
    var growingHere: Set<String> = []
    var bedName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let e = traits.edible { line(.edible, "Edible", e.prefix(1).uppercased() + e.dropFirst() + ".") }
            if let m = traits.medicinal { line(.medicinal, "Traditional remedy", m) }
            if !traits.goodWith.isEmpty || traits.neighborNote != nil {
                line(.neighbor, "Good neighbor",
                     [traits.goodWith.isEmpty ? nil : "Grows well with \(PlantTraits.names(traits.goodWith)).", traits.neighborNote].compactMap { $0 }.joined(separator: " "))
            }
            if !traits.keepFrom.isEmpty {
                line(.caution, "Keep apart", "Don't plant it beside \(PlantTraits.names(traits.keepFrom)).", symbol: "arrow.left.and.right")
            }
            let n = traits.neighbors(among: growingHere)
            if !n.good.isEmpty {
                Label("\(bedName ?? "This bed") already has \(PlantTraits.names(n.good)): good company.", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout)
            }
            if !n.bad.isEmpty {
                Label("\(bedName ?? "This bed") already has \(PlantTraits.names(n.bad)): better in a different bed, or at the far end.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.callout)
            }
            if let p = traits.pets { line(p.safe ? .petSafe : .petToxic, p.safe ? "Pet safe" : "Toxic to pets", p.note) }
            if let c = traits.caution { line(.caution, "Careful", c) }
            if traits.medicinal != nil { Text(PlantTraits.medicalNote).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func line(_ tag: PlantTraits.Tag, _ title: String, _ text: String, symbol: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol ?? tag.symbol).foregroundStyle(tag.tint).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
