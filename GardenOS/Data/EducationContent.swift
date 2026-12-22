import Foundation

enum Block: Hashable {
    case heading(String)
    case text(String)        // Markdown
    case bullets([String])   // Markdown items
    case tip(String)
    case open(String, AppSection)
}

struct Article: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let summary: String
    let blocks: [Block]

    var searchText: String {
        ([title, summary] + blocks.flatMap { b -> [String] in
            switch b {
            case .heading(let s), .text(let s), .tip(let s): [s]
            case .bullets(let a): a
            case .open(let s, _): [s]
            }
        }).joined(separator: " ")
    }
}

enum Education {
    // MARK: - Using Garden OS

    static let guide: [Article] = [
        Article(id: "start", title: "Getting started", symbol: "flag.checkered", summary: "The first hour, in order.", blocks: [
            .text("Garden OS gives better advice the more it knows about your yard. Set it up in this order, because each step feeds the next."),
            .bullets([
                "**1. Sun Map:** trace the house, fences, and every tree that could shade the yard (canopy circle plus estimated height).",
                "**2. Sun Zones:** your measured NE side-yard hours are already loaded. Add other areas you measure.",
                "**3. Beds:** place beds on the Sun Map. In each bed's settings, choose its soil profile and, if it has one, its measured sun zone.",
                "**4. Soil:** replace the default 'Native yard sand' numbers with your UF/IFAS soil test, and log imported soil and bed mix.",
                "**5. Seed Vault:** enter the seed you own, with the packed-for year.",
                "**6. Finances:** log what you've spent so far.",
                "**7. What to Do Next:** from here on, work this list top to bottom.",
            ]),
            .open("Open What to Do Next", .next),
        ]),
        Article(id: "sun", title: "Sun Map & Sun Zones", symbol: "sun.max.fill", summary: "How the app knows where the light is.", blocks: [
            .heading("Modeled sun"),
            .text("For every spot in the yard, Garden OS calculates the sun's exact position every 10 minutes (NOAA solar algorithm) and checks whether a traced tree or building blocks it. Trees let some light through: about 15% for oaks and pines, 50% for palms, and 70% for deciduous trees in winter. Sun under 5° above the horizon is ignored as too weak to grow on."),
            .bullets([
                "**Heatmap:** daily hours of direct sun. Blue is under 3 h (shade), green-yellow is 4–7 h, orange is 8 h+.",
                "**Sun path:** the yellow dashed arc is the sky seen from above. The yard edge is the horizon and the center is overhead. Labels mark every 2 hours.",
                "**Shadows at:** drag the time slider to see each obstruction's shadow.",
                "**Best spots for:** pick a crop to highlight areas that meet its minimum sun.",
            ]),
            .tip("Satellite imagery is flat and has no heights. The model is only as good as your traced heights. For example, a 40 ft oak 30 ft south of a bed takes about 2 hours of winter sun."),
            .heading("Measured sun (Sun Zones)"),
            .text("Real measurements beat the model. Your NE side-yard zones come from Home Assistant solar-panel output. A bed linked to a zone uses those hours, averaged across the months the crop grows. Each zone page also shows which crops fit each month, and a **calibration table** comparing the model with your measurements. Adjust the fence, neighbor house, and tree heights until they agree, and the heatmap becomes trustworthy for the rest of the yard."),
            .open("Open Sun Map", .map),
        ]),
        Article(id: "recs", title: "How recommendations are ranked", symbol: "list.star", summary: "Why a crop and bed are picked.", blocks: [
            .text("A crop appears in **What to Plant** when it's inside the UF/IFAS Central Florida planting months or an Old Farmer's Almanac window for Orlando (or one opens within 3 weeks). Crops are ranked higher when both sources agree, when you already have the seed, and when that seed is aging (so you use it first)."),
            .text("Each bed is scored for that crop on:"),
            .bullets([
                "**Sun:** average direct sun over the growing months against the crop's minimum and ideal, with a penalty if any month dips below the minimum.",
                "**Panel clearance:** tall crops lose points in zones between the house and the solar panels.",
                "**Soil pH:** whether the bed's pH is in the crop's range, plus a bonus for 4%+ organic matter.",
                "**Rotation:** a penalty for repeating a crop family, and a bonus for following legumes.",
                "**Space:** free square feet left after current plantings.",
            ]),
            .text("**Moon dates** follow the Almanac rule: above-ground crops during a waxing moon, root crops during a waning moon, both in fruitful signs. **Cautions** come from the 7-day forecast (frost, heat) and the Almanac's long-range periods."),
        ]),
        Article(id: "water", title: "The water planner", symbol: "drop.fill", summary: "Rain vs. what each crop actually uses.", blocks: [
            .text("Each bed is treated as a bucket of soil water. Every day, the crop drinks **ET₀ × Kc**:"),
            .bullets([
                "**ET₀** is reference evapotranspiration from the weather service, based on sun, heat, wind, and humidity.",
                "**Kc** is the crop coefficient. It's low for seedlings (about 0.5) and peaks at mid-season (1.0–1.2).",
            ]),
            .text("Rain over 0.1\" refills the bucket (light showers mostly evaporate off mulch), and so does watering you log. Bucket size is the root depth times the soil's water-holding capacity, so Florida sand holds very little."),
            .bullets([
                "**Water now** means the bed has used half its available water, the point where stress starts.",
                "**Hold off** means enough rain is forecast in 48 h to refill it.",
                "Log your own **rain gauge**. Afternoon storms can drop 1\" on your yard and nothing a mile away.",
                "Checking off a watering task in What to Do Next logs the water automatically.",
            ]),
            .open("Open Water", .water),
        ]),
        Article(id: "next", title: "What to Do Next", symbol: "list.number", summary: "Your ordered action list.", blocks: [
            .text("The list rebuilds every time your weather, beds, soil, seed, or the calendar changes. It has five stages, and the numbering runs straight through them:"),
            .bullets([
                "**Do today:** frost cover, watering, harvests, rain prep.",
                "**Set up the foundation:** one-time steps in dependency order.",
                "**Plant in this window:** seed starting and planting, soonest window first.",
                "**This week's upkeep:** scouting, side-dressing, succession sowing, compost.",
                "**Plan ahead:** next month's windows, solarization, fall planning, data updates.",
            ]),
            .text("Checking off a recurring item (daily watering, weekly scouting) only clears it for that day or week. It comes back when it's due again."),
        ]),
        Article(id: "vault", title: "Seed Vault & viability", symbol: "archivebox.fill", summary: "How seed age is judged.", blocks: [
            .text("Each crop has a typical storage life: 1 year for onion, 2 for pepper and okra, 3 for beans, carrots, and peas, and 5 for tomato, lettuce, and cucurbits. Seed within that life is estimated at about 90% germination, dropping about 20 points for each year past it. If you run a paper-towel germination test and log the result, your number replaces the estimate."),
            .bullets(["**Good:** sow normally.", "**Declining:** sow 1.5–2× thicker, and use these first.", "**Test first** or **Likely poor:** test before trusting it."]),
        ]),
        Article(id: "money", title: "Finances & ROI", symbol: "dollarsign.circle.fill", summary: "What the return numbers mean.", blocks: [
            .text("**Harvest value** is what your logged harvest would cost at the grocery store: pounds × a per-crop price you can edit. **Lifetime ROI** = (harvest value − everything spent) ÷ everything spent. It starts negative because beds and irrigation are paid for up front."),
            .text("**Annual ROI** spreads long-lived purchases over their lifespan. A $400 bed that lasts 10 years counts as $40 a year. **Projected ROI** adds the expected yield still to come from active plantings. Estimated irrigation water cost comes from your watering log and your water rate."),
            .tip("To maximize output, rank crops by **$ per sq ft per month** on the Crop value tab and give your sunniest beds to the top of that list."),
            .open("Open Finances", .finance),
        ]),
        Article(id: "almanacdata", title: "Where the Almanac data comes from", symbol: "book.closed.fill", summary: "What's included and what to update.", blocks: [
            .bullets([
                "**Frost dates:** Old Farmer's Almanac, ORLANDO INTL AP station. Last spring frost Feb 4, first fall frost Jan 1 (30% probability).",
                "**Spring windows** (start indoors, transplant, direct sow): Old Farmer's Almanac, Pine Castle FL.",
                "**Forecast periods:** OFA and Farmers' Almanac, through January 2027. The Feb–Nov 2027 forecast is print-only or paywalled, so add it under Almanac → My Almanac Notes.",
                "**Moon phase and sign:** calculated on your Mac for your location.",
            ]),
            .text("The Almanac's fall planting table is built for frost-based climates and doesn't fit Florida, so fall and winter timing comes from the University of Florida's Central Florida calendar."),
        ]),
        Article(id: "phone", title: "Using Garden OS from your phone", symbol: "iphone.radiowaves.left.and.right", summary: "Message Claude from the yard.", blocks: [
            .text("Claude Code on this Mac can read and change everything in Garden OS through a built-in tool bridge. With **Remote Control**, you message that session from the Claude app on your iPhone."),
            .heading("Each time"),
            .bullets([
                "On the Mac, run `~/GardenOS/garden-remote.sh` in Terminal. The first run asks you to trust the folder once.",
                "On the phone, open the Claude app, go to **Code**, and pick the \"Garden OS\" session.",
                "Keep the Mac on and online. The script stops it from sleeping while it runs.",
            ]),
            .heading("Things to say"),
            .bullets([
                "\"Status\" or \"what should I do today?\"",
                "\"I watered Side bed 1 about half an inch.\"",
                "\"Picked 2 pounds of tomatoes from Back bed 1.\"",
                "\"Planted 6 broccoli transplants in Back bed 2, using 6 seeds.\"",
                "\"Rain gauge says 1.3 inches.\"",
                "\"Spent $42 on pine straw at Home Depot.\"",
                "\"What's eating my collards? Small green caterpillars.\"",
                "\"Mark the frost-cover task done.\"",
                "\"The panels' lower edge is 2.5 feet.\"",
            ]),
            .tip("Changes show up in the open Garden OS window right away. Turn access off any time in Garden OS → Settings → Claude."),
        ]),
        Article(id: "privacy", title: "Your data", symbol: "lock.fill", summary: "What stays on your Mac.", blocks: [
            .text("Everything you enter is stored only on this Mac, in the app's private container. The app makes just two kinds of network calls: Open-Meteo for weather at your coordinates, and Apple Maps for satellite imagery and address lookup. There's no account and no sync."),
        ]),
    ]

    // MARK: - Central Florida fundamentals

    static let fundamentals: [Article] = [
        Article(id: "seasons", title: "Florida's upside-down seasons", symbol: "calendar", summary: "Why fall, not spring, is the main season.", blocks: [
            .text("In Central Florida, the best vegetable weather runs from **September to May**. Summer brings heat, nightly temperatures above 75°F (tomatoes stop setting fruit), daily storms, and peak pest pressure."),
            .bullets([
                "**Aug–Oct:** fall planting. Transplant brassicas, sow greens, roots, and herbs, and start a second round of tomatoes and peppers in Aug–Sep.",
                "**Nov–Feb:** cool season. Lettuce, kale, broccoli, carrots, strawberries, and peas. Watch for frost nights a few times a winter.",
                "**Feb–Mar:** spring planting. Tomatoes, peppers, squash, cucumbers, beans, and melons go in after the Feb 4 average last frost, by mid-March.",
                "**Jun–Aug:** summer. Grow heat-lovers (okra, southern peas, sweet potatoes, Malabar spinach, roselle), or solarize and cover-crop the beds.",
            ]),
        ]),
        Article(id: "sand", title: "Sandy soil & organic matter", symbol: "mountain.2.fill", summary: "The single biggest lever in Orlando.", blocks: [
            .text("Orlando's native soils (Candler, Tavares, Myakka) are 90%+ sand with about 1% organic matter. Water and nutrients drain straight through. Organic matter is the fix: each 1% roughly adds 0.01\" of water held per inch of soil, and it feeds the soil microbes that suppress nematodes."),
            .bullets([
                "Work in **3–4\" of compost** before each season, and topdress 1–2\" between crops.",
                "Keep **2–3\" of mulch** on the surface at all times.",
                "Raised beds with an imported mix (topsoil + compost) sidestep the worst sand and nematode problems.",
                "Florida sand burns through organic matter fast in the heat, so this is a permanent, every-season job.",
            ]),
        ]),
        Article(id: "watering", title: "Watering in sand", symbol: "drop", summary: "Little and often, at the roots, in the morning.", blocks: [
            .bullets([
                "Sand holds only about 0.5–0.75\" of usable water per foot. Water more often, in smaller amounts.",
                "Water **before 10 a.m.** Evening water plus Florida humidity breeds fungus.",
                "Drip or soaker lines on a timer, under mulch, are the best investment you can make.",
                "Seedbeds need daily light watering until germination, then taper off to deep, less frequent watering.",
                "Check moisture with a finger 2\" down: dry means water.",
            ]),
        ]),
        Article(id: "feeding", title: "Fertilizing", symbol: "flask.fill", summary: "Split doses, because sand leaches.", blocks: [
            .bullets([
                "Use slow-release or organic fertilizer at planting, then **side-dress** heavy feeders (tomato, pepper, corn, brassicas) every 3–4 weeks.",
                "Heavy summer rain washes nitrogen out. Fertilize after storms, not before.",
                "Florida soils are often already high in phosphorus. Your soil test tells you whether to use a low-P formula.",
                "Florida sand often lacks magnesium and micronutrients. Dolomitic lime supplies magnesium if your pH is low.",
                "Orange County restricts nitrogen and phosphorus on lawns and landscapes from June to September. Vegetable gardens are generally exempt, but check the current ordinance.",
            ]),
        ]),
        Article(id: "seedstart", title: "Starting seeds & transplanting", symbol: "sparkles", summary: "Indoor starts, hardening off, setting out.", blocks: [
            .bullets([
                "Use a sterile seed-starting mix, not garden soil, to prevent damping-off.",
                "Use bright light: a shop light 2–3\" above the seedlings, on 14–16 h a day. A window alone makes them leggy.",
                "**Harden off** for 7–10 days: set seedlings outside in shade, then move them into a little more sun each day.",
                "Transplant in the late afternoon or on a cloudy day, water in well, and shade new transplants in hot weather for 2–3 days.",
                "Plant tomatoes deep, up to the first leaves. They root along the buried stem.",
            ]),
        ]),
        Article(id: "rotation", title: "Crop rotation & families", symbol: "arrow.triangle.2.circlepath", summary: "Break pest and disease cycles.", blocks: [
            .text("Don't grow the same family in a bed for 2–3 seasons. Garden OS tracks this for you in each bed's rotation history."),
            .bullets([
                "**Nightshades:** tomato, pepper, eggplant, potato.",
                "**Cucurbits:** cucumber, squash, melons, pumpkin.",
                "**Brassicas:** broccoli, cabbage, kale, collards, radish, turnip, mustard.",
                "**Legumes:** beans and peas fix nitrogen. Follow them with heavy feeders.",
                "**Alliums:** onion, garlic. **Umbellifers:** carrot, dill, cilantro, parsley.",
            ]),
        ]),
        Article(id: "output", title: "Maximizing output", symbol: "chart.line.uptrend.xyaxis", summary: "Get more food from the same beds.", blocks: [
            .bullets([
                "**Succession planting:** sow small amounts of quick crops (lettuce, radish, beans, cilantro) every 2–3 weeks.",
                "**Interplanting:** tuck radishes or lettuce between slow crops like broccoli or tomatoes. They're harvested before the big plants need the space.",
                "**Go vertical:** trellis cucumbers, pole beans, Malabar spinach, and indeterminate tomatoes.",
                "**Never leave a bed empty** during the Sep–May season. Have transplants ready when a crop finishes.",
                "**Pick often:** okra, beans, cucumbers, squash, and herbs produce more the more you harvest.",
                "**Match crop to light:** your best sun goes to fruiting crops, and part shade to greens and herbs.",
            ]),
        ]),
        Article(id: "nematodes", title: "Nematodes & solarization", symbol: "sun.max.trianglebadge.exclamationmark", summary: "Florida's hidden root pest.", blocks: [
            .text("Root-knot nematodes are microscopic worms that form galls on roots. They're everywhere in Florida sand, and they explain most cases of a 'plant wilting with moist soil'."),
            .bullets([
                "**Solarize** in June–August: water the bare bed, cover it tightly with clear plastic, bury the edges, and leave it 6+ weeks.",
                "Plant a **sunn hemp** or dense French marigold cover crop, then turn it under.",
                "Choose resistant varieties ('N' in the tomato code VFN).",
                "Build organic matter, which feeds the fungi that prey on nematodes.",
            ]),
        ]),
        Article(id: "ipm", title: "Integrated pest management", symbol: "ant.fill", summary: "Spray last, not first.", blocks: [
            .text("IPM means using the least harmful tool that works: **identify → prevent → physical → biological → least-toxic spray → conventional**. Most insects in the garden are harmless or helpful. Ladybugs, lacewings, parasitic wasps, and spiders control most pests if you don't kill them with broad sprays."),
            .open("Open Pests & Rodents", .pests),
        ]),
        Article(id: "hurricane", title: "Hurricane season", symbol: "hurricane", summary: "June 1 – November 30.", blocks: [
            .bullets([
                "Before a storm, harvest anything close to ripe and take down or tie off trellises and shade cloth.",
                "Bring in containers, seed trays, and loose tools, and secure compost bins.",
                "Afterward, rinse salt or debris off leaves, and fix drainage. Standing water kills roots in 48 h.",
                "Re-apply nitrogen after flooding rains have leached it out.",
            ]),
        ]),
        Article(id: "harvest", title: "Harvest & storage", symbol: "basket.fill", summary: "Pick at peak, store right.", blocks: [
            .bullets([
                "Harvest in the cool morning, when produce is crisp and fully hydrated.",
                "Store tomatoes, melons, sweet potatoes, onions, and garlic at room temperature, never in the fridge.",
                "Refrigerate greens, beans, peas, broccoli, carrots, and herbs (except basil) promptly.",
                "Cure sweet potatoes at 80–85°F and high humidity for 7–10 days, then store them at 55–60°F.",
                "Log every harvest weight. It's how Garden OS knows which beds and crops pay off.",
            ]),
        ]),
        Article(id: "seedsaving", title: "Seed saving", symbol: "archivebox", summary: "Free seed adapted to your yard.", blocks: [
            .bullets([
                "Save seed only from **open-pollinated / heirloom** varieties. Hybrid (F1) seed doesn't come true.",
                "Easiest to save: tomatoes, peppers, beans, peas, southern peas, okra, lettuce.",
                "Squash and melons cross-pollinate within a species. Hand-pollinate and bag the flowers, or grow one variety at a time.",
                "Dry seed fully, then store it in airtight jars with silica gel. Log it in the Seed Vault as 'saved from my garden'.",
                "Save seed from your best, healthiest plants, so each year's seed is a little better adapted to your yard.",
            ]),
        ]),
    ]

    // MARK: - Glossary

    static let glossary: [(term: String, meaning: String)] = [
        ("AWC (available water capacity)", "How much water a soil holds that plants can actually use, in inches per inch of soil. Florida sand is about 0.05–0.08."),
        ("Bolting", "A plant sending up a flower stalk early, usually from heat or long days. Leaves turn bitter (lettuce, cilantro, spinach)."),
        ("C:N ratio", "Carbon-to-nitrogen balance in compost. 25–35:1 composts fastest."),
        ("Cover crop", "A crop grown to improve soil rather than to eat, e.g. sunn hemp in summer."),
        ("Damping-off", "A fungal rot that topples seedlings at the soil line. Prevent it with sterile mix and airflow."),
        ("Determinate / indeterminate", "Determinate tomatoes stop at a set size and ripen all at once. Indeterminate ones vine and produce until they die."),
        ("ET₀ (reference evapotranspiration)", "Water lost per day by a reference grass crop. Weather-driven."),
        ("Hardening off", "Gradually exposing indoor seedlings to outdoor sun and wind before transplanting."),
        ("IPM", "Integrated pest management: the least-toxic effective control, chosen after identifying the pest."),
        ("Kc (crop coefficient)", "A multiplier on ET₀ for a crop at a given growth stage."),
        ("OMRI-listed", "Approved for organic production by the Organic Materials Review Institute."),
        ("Open-pollinated (OP)", "Varieties that grow true from saved seed. Heirlooms are OP."),
        ("PHI (pre-harvest interval)", "The days required between a pesticide application and harvest. It's printed on the label."),
        ("Short-day onion", "An onion that bulbs when days reach about 10–12 h. The only kind that works in Florida."),
        ("Side-dressing", "Applying fertilizer in a band beside growing plants mid-season."),
        ("Solarization", "Heating covered moist soil under clear plastic to kill nematodes, weeds, and disease."),
        ("Succession planting", "Sowing small batches every 2–3 weeks for a continuous harvest."),
        ("Waxing / waning moon", "The Moon growing toward full (waxing) or shrinking toward new (waning). This drives the Almanac's moon-planting rules."),
    ]

    // MARK: - Crop guides

    static let harvestSigns: [String: String] = [
        "tomato": "Pick at first blush (breaker stage) and ripen indoors to beat birds, squirrels, and splitting.",
        "pepper": "Pick green any time it's full size, or leave it to color for sweetness. Cut, don't pull.",
        "eggplant": "Glossy skin that springs back when pressed. Dull skin means overripe and seedy.",
        "okra": "Pods at 2–4\", every 1–2 days. Large pods turn woody.",
        "cucumber": "Firm and dark green, before it yellows. Slicers at 6–8\", picklers at 3–5\".",
        "squash": "Zucchini at 6–8\", yellow squash at 4–6\". Check daily.",
        "pumpkin": "Rind too hard to dent with a fingernail and the stem drying. Cure 2 weeks.",
        "watermelon": "The ground spot turns creamy yellow, the nearest tendril browns, and it thumps dull.",
        "cantaloupe": "Slips off the vine with light pressure, with a sweet smell at the stem end.",
        "corn": "About 20 days after silking: silks brown, and a kernel squirts milky juice.",
        "snapbean": "Pencil-thick pods before the seeds bulge. Pick every 2–3 days.",
        "limabean": "Plump, green pods. Shell them promptly.",
        "southernpea": "For fresh shelling, pods just changing color. For dry, pods fully brown.",
        "sweetpotato": "110–150 days. Dig before soil temperatures drop. Cure before eating.",
        "malabar": "Cut tender stem tips and leaves regularly.",
        "roselle": "Calyxes plump and red, about 10 days after flowering (Nov–Dec).",
        "sunflower": "The back of the head turns yellow-brown and the seeds plump.",
        "basil": "Pinch tops above a leaf pair weekly, and remove flower spikes.",
        "strawberry": "Fully red to the cap. Pick every 2 days.",
        "broccoli": "Tight green heads before the yellow buds open. Leave the plant for side shoots.",
        "cabbage": "Firm heads. Cut before they split.",
        "cauliflower": "Compact white curds, 6–8\" across.",
        "collards": "Pick lower leaves continually and leave the crown.",
        "kale": "Lower leaves at 8–10\". Never strip more than a third.",
        "mustard": "Young leaves at 4–6\" for salad, larger ones for cooking.",
        "lettuce": "Outer leaves as needed, or whole heads before bolting.",
        "spinach": "Outer leaves at 3–4\". Harvest everything at the first sign of bolting.",
        "chard": "Outer stalks at 8–12\".",
        "peas": "Snow peas while flat, snap peas when plump and crisp.",
        "beet": "Golf-ball to tennis-ball size. Greens are edible too.",
        "carrot": "Shoulders at ¾–1\". Loosen the soil and pull.",
        "radish": "At ¾–1\", 25–30 days after sowing. They turn pithy fast.",
        "turnip": "Roots at 2–3\". Greens any time.",
        "onion": "Tops fall over and brown. Cure 2–3 weeks in shade.",
        "greenonion": "Pencil-thick and 6–8\" tall.",
        "garlic": "Lower third of the leaves brown (Apr–May in Florida). Cure 3–4 weeks.",
        "potato": "New potatoes when the plants flower. Full-size 2 weeks after the vines die back.",
        "cilantro": "Cut leaves at 4–6\". Let some bolt for coriander seed.",
        "dill": "Leaves any time, seed heads when they brown.",
        "parsley": "Cut outer stems at the base.",
    ]

    static func cropArticle(_ c: Crop, seeds: [SeedPacket], plantings: [Planting]) -> Article {
        let mySeeds = seeds.filter { $0.cropID == c.id }
        let myPlantings = plantings.filter { $0.cropID == c.id }
        var blocks: [Block] = [.text(c.tip)]
        var youHave: [String] = []
        for s in mySeeds {
            youHave.append("Seed: \(s.variety.isEmpty ? "unnamed" : s.variety), \(s.quantity.formatted()) \(s.unit.label), packed \(s.packedForYear) (\(s.viability.rawValue.lowercased()))")
        }
        for p in myPlantings where p.isActive {
            youHave.append("Growing in \(p.bed?.name ?? "a bed"): day \(p.daysSincePlanting)\(p.expectedHarvest.map { ", first harvest ≈ \($0.formatted(.dateTime.month().day()))" } ?? "")")
        }
        if !youHave.isEmpty { blocks += [.heading("In your garden"), .bullets(youHave)] }
        var timing = ["**Central FL planting months:** \(c.plantMonthsText)", "**Method:** \(c.method.rawValue)",
                      "**Days to harvest:** \(c.daysToMaturity.lowerBound)–\(c.daysToMaturity.upperBound)"]
        if let w = AlmanacData.springWindows[c.id] {
            timing += [w.startIndoors.map { "**Almanac start indoors:** \($0.text)" }, w.transplant.map { "**Almanac transplant:** \($0.text)" },
                       w.directSow.map { "**Almanac direct sow:** \($0.text)" }].compactMap { $0 }
        }
        timing.append("**Moon:** \(c.moonGroup.rawValue). Plant on \(c.moonGroup == .aboveGround ? "waxing" : "waning")-moon fruitful days.")
        blocks += [.heading("When"), .bullets(timing)]
        blocks += [.heading("Where & how"), .bullets([
            "**Sun:** at least \(Int(c.minSunHours)) h direct, ideally \(Int(c.idealSunHours)) h",
            "**Spacing:** \(c.spacingIn)\" apart. Mature height about \((CropDatabase.matureHeightFt[c.id] ?? 2).formatted()) ft",
            "**Soil pH:** \(String(format: "%.1f–%.1f", c.pH.lowerBound, c.pH.upperBound)), roots to about \(Int(c.rootDepthIn))\"",
            "**Family:** \(c.family.rawValue). Rotate away from it for 2–3 seasons",
            "**Frost:** \(c.frostTender ? "tender, so cover it below 36°F" : "tolerates light frost")",
            "**Water:** peak use is about \(String(format: "%.2f", c.kc.mid))× ET₀, roughly \(String(format: "%.1f", c.kc.mid * 1.2))\" a week in warm, sunny weather",
        ])]
        if let h = harvestSigns[c.id] { blocks += [.heading("Harvest"), .text(h)] }
        let pests = c.pests.compactMap(PestDatabase.pest)
        if !pests.isEmpty {
            blocks += [.heading("Watch for"), .bullets(pests.map { "**\($0.name)** (peak \(CropDatabase.monthRangesText($0.peakMonths))): \($0.prevention.first ?? $0.signs)" })]
        }
        let d = Finance.valueDensity(c)
        blocks += [.heading("Value"), .text("About \(Finance.price(c.id).currency)/lb at the store, and about \(d.perSqFt.currency) per sq ft per season (\(d.perSqFtMonth.currency) per sq ft per month).")]
        blocks += [.tip("Seed keeps about \(c.seedLongevity) yr in cool, dry storage.")]
        return Article(id: "crop-\(c.id)", title: c.name, symbol: "leaf.fill",
                       summary: youHave.isEmpty ? c.season.rawValue : "In your garden", blocks: blocks)
    }
}
