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
        Article(id: "tour", title: "Finding your way around", symbol: "square.grid.2x2", summary: "The six tabs and what lives in each.", blocks: [
            .text("Everything is in one window. The six tabs across the top are the main areas, and most of them have a second row of tabs just below for the screens inside. Press **⌘1** to **⌘6** to jump between the six."),
            .bullets([
                "**Yard:** the 3D Yard built from your scan, the flat Sun Map of your property, your Beds and what's planted in them, and the Sun Zones where you've measured the light.",
                "**Today:** the Overview for today, the To-Do List in the order to do it, and Setup.",
                "**Plant:** What to Plant now, the planting Calendar, your Seed Vault and the Almanac.",
                "**Care:** Water, Soil, Compost, Pests, Wildlife and Spray Safety.",
                "**Money:** an Overview of cost against harvest, your Expenses, and Crop Values.",
                "**Learn:** these guides, a page for every crop, and a glossary.",
            ]),
            .heading("Finding anything"),
            .text("The search box at the top right of the window looks through the whole app at once: pests and diseases, wildlife, crop guides, your seeds, beds, sun zones, to-dos, expenses, lessons, the glossary and every screen. Click it or press **⌘F**, type a word such as “aphid”, and pick a result to go straight to that page. Use the ↑ and ↓ keys and Return if you'd rather not reach for the mouse."),
            .text("Your words stay in the box after you open a result. Click the box again to get the same list back and try another result; the ones you've already opened are ticked."),
            .text("Your address, the connection to Claude and the connection to Home Assistant are in **Garden OS → Settings** (⌘,). Guided Setup is in the **Garden OS** menu."),
            .tip("Garden OS remembers the screen you were on and reopens there. Closing the window doesn't quit the app, so Claude can still reach your garden from your phone."),
        ]),
        Article(id: "start", title: "Getting started", symbol: "flag.checkered", summary: "The first hour, in order.", blocks: [
            .text("Garden OS gives better advice the more it knows about your yard. Guided Setup asks the questions for you. If you'd rather do it by hand, go in this order, because each step feeds the next."),
            .bullets([
                "**1. Yard → Sun Map:** trace the house, the fences and every tree that could shade the yard, and give each one a height.",
                "**2. Yard → Sun Zones:** add any spot where you've measured the hours of direct sun.",
                "**3. Yard → Beds:** add your beds, then place them on the Sun Map. Pick each bed's soil and, if it has one, its sun zone.",
                "**4. Care → Soil:** replace the starting numbers with your soil test, and record any soil or bed mix you brought in.",
                "**5. Plant → Seed Vault:** enter the seed you own and the year on the packet.",
                "**6. Money → Expenses:** record what you've spent so far.",
                "**7. Today → To-Do List:** from here on, work this list from the top.",
            ]),
            .open("Open the To-Do List", .next),
        ]),
        Article(id: "sun", title: "The Sun Map and Sun Zones", symbol: "sun.max.fill", summary: "How Garden OS knows where the light is.", blocks: [
            .heading("Estimated sun"),
            .text("For every spot in the yard, Garden OS works out where the sun is every 10 minutes of the day and checks whether a tree or building you traced is in the way. Trees let some light through: about 15% for oaks and pines, 50% for palms, and 70% for trees that drop their leaves in winter. Sun lower than 5° above the horizon is ignored as too weak to grow on."),
            .bullets([
                "**Sun hours:** the colored overlay shows hours of direct sun per day. Blue is under 3 hours (shade), green to yellow is 4–7 hours, orange is 8 or more.",
                "**Sun path:** the dashed yellow arc is the sun's track across the sky as seen from above. The edge of the yard is the horizon and the middle is straight overhead.",
                "**Shadows:** drag the time slider to see the shadow each tree and building casts at that hour.",
                "**Best spots for a crop:** pick a crop to highlight the areas that get enough sun for it.",
            ]),
            .tip("Satellite pictures are flat, so they can't show how tall anything is. The estimate is only as good as the heights you type in. For example, a 40 ft oak standing 30 ft south of a bed takes away about 2 hours of winter sun."),
            .heading("Measured sun"),
            .text("Real measurements beat the estimate. A bed linked to a Sun Zone uses the hours you measured, averaged over the months a crop is growing. Each zone's page also lists which crops fit in each month, and compares the estimate with your measurements. Adjust the heights of the fence, houses and trees on the Sun Map until the two agree, and the map becomes trustworthy for the rest of the yard."),
            .open("Open the Sun Map", .map),
            .heading("Putting beds where they really are"),
            .text("In **Yard → 3D Yard**, drag a bed to where it sits in your real yard. While you move it, a readout shows which Sun Zone it's over, that zone's sun this month, and how close it is to the nearest other bed. To turn a bed, drag the round handle at its end. For a small move, select the bed and press the arrow keys. **Edit → Undo** (⌘Z) puts it back."),
            .text("The blue patches on the ground are your Sun Zones. When you drop a bed on a patch, the bed is linked to that zone and takes on its measured hours, its height limit under the solar panels, and the planting suggestions that go with them. Drop it on open ground and it goes back to the app's own shade estimate. You can drag the patches too, if one isn't quite where you took the measurements."),
            .open("Open the 3D Yard", .yard3D),
        ]),
        Article(id: "recs", title: "How planting suggestions are ranked", symbol: "list.star", summary: "Why a crop and a bed are picked.", blocks: [
            .text("A crop shows up in **Plant → What to Plant** when this month is in the University of Florida's planting calendar for Central Florida, or in an Old Farmer's Almanac planting window for Orlando, or one of those opens within 3 weeks. A crop ranks higher when both sources agree, when you already own the seed, and when that seed is getting old (so you use it first)."),
            .text("Each bed is then scored for that crop on:"),
            .bullets([
                "**Sun:** the average direct sun over the months it grows, compared with the least it needs and what it likes best. Any month below the minimum costs points.",
                "**Solar panels:** tall crops lose points in zones between the house and the panels.",
                "**Soil:** whether the bed's pH (how acid or alkaline it is) suits the crop, plus a bonus for soil with 4% or more organic matter.",
                "**Rotation:** points off for following a crop from the same family, and a bonus for following beans or peas.",
                "**Space:** the square feet still free in the bed.",
            ]),
            .text("**Moon dates** follow the Almanac tradition: crops that bear above ground while the Moon is growing toward full, root crops while it shrinks. **Cautions** come from the 7-day forecast (frost, heat) and the Almanac's long-range outlook."),
            .open("Open What to Plant", .planner),
        ]),
        Article(id: "water", title: "How watering advice works", symbol: "drop.fill", summary: "Rain against what each crop actually uses.", blocks: [
            .text("Think of each bed as a bucket of water stored in the soil. Every day the crop drinks some of it. How much depends on two things:"),
            .bullets([
                "**The weather.** Hot, sunny, windy, dry days pull more water out. The weather service reports this as one daily number.",
                "**The crop's age.** Seedlings use about half as much as a full-grown plant at its peak.",
            ]),
            .text("Rain of more than a tenth of an inch refills the bucket (lighter showers mostly dry off the mulch), and so does any watering you record. The size of the bucket is how deep the roots go times how much water the soil can hold, and Florida sand holds very little."),
            .bullets([
                "**Water now** means the bed has used half of its stored water, which is where plants start to suffer.",
                "**Hold off** means enough rain is forecast in the next 2 days to refill it.",
                "Record your own **rain gauge**. An afternoon storm can drop an inch on your yard and nothing a mile away.",
                "Ticking off a watering job on the To-Do List records that watering for you. Un-ticking it removes it again.",
            ]),
            .open("Open Water", .water),
        ]),
        Article(id: "next", title: "The To-Do List", symbol: "list.number", summary: "Everything to do, in the order to do it.", blocks: [
            .text("The list rebuilds itself whenever the weather, your beds, your soil, your seed or the date changes. It has five parts, and the numbering runs straight through them:"),
            .bullets([
                "**Do today:** frost cover, watering, harvests, getting ready for heavy rain.",
                "**Set up the foundation:** one-time jobs, in the order they depend on each other.",
                "**Plant in this window:** seeds to start and crops to plant, soonest first.",
                "**This week's upkeep:** checking for pests, feeding, re-sowing, compost.",
                "**Plan ahead:** next month's planting windows, summer soil care, fall planning.",
            ]),
            .text("Ticking off a job that repeats (daily watering, a weekly pest check) only clears it for that day or week. It comes back when it's due again."),
            .open("Open the To-Do List", .next),
        ]),
        Article(id: "vault", title: "The Seed Vault and how seed ages", symbol: "archivebox.fill", summary: "How Garden OS judges old seed.", blocks: [
            .text("Every kind of seed keeps for a typical time: 1 year for onion, 2 for pepper and okra, 3 for beans, carrots and peas, and 5 for tomato, lettuce, cucumbers and squash. Seed inside that time is assumed to sprout about 90% of the time, dropping about 20 points for each year past it. If you test a few seeds on a damp paper towel and record how many sprout, your number replaces the estimate."),
            .bullets(["**Good:** sow as usual.", "**Declining:** sow one and a half to two times thicker, and use these packets first.", "**Test first** or **Likely poor:** test before you rely on it."]),
            .open("Open the Seed Vault", .seeds),
        ]),
        Article(id: "money", title: "What the money numbers mean", symbol: "dollarsign.circle.fill", summary: "Cost, harvest value and return.", blocks: [
            .text("**Harvest value** is what the food you've picked would have cost at the grocery store: the pounds you recorded times a price per pound for that crop, which you can change under Money → Crop Values."),
            .text("**Return so far** is harvest value minus everything spent, divided by everything spent. It starts out negative because beds and watering gear are paid for up front."),
            .text("**Return for the year** spreads things that last over the years they'll serve. A $400 bed that lasts 10 years counts as $40 a year. **Expected return** adds the harvest still to come from what's growing now. The cost of water is worked out from the waterings you record and the price of water you enter on the Money overview."),
            .tip("To get the most from your space, rank crops by **value per square foot, per month** under Money → Crop Values and give your sunniest beds to the top of that list."),
            .open("Open Money", .finance),
        ]),
        Article(id: "almanacdata", title: "Where the Almanac data comes from", symbol: "book.closed.fill", summary: "What's included and what to update.", blocks: [
            .bullets([
                "**Frost dates:** Old Farmer's Almanac, from 30 years of records at Orlando International Airport. Last spring frost Feb 4, first fall frost Jan 1. There is still about a 1-in-3 chance of frost after the spring date or before the fall date.",
                "**Spring windows** (start indoors, transplant, direct sow): Old Farmer's Almanac, Pine Castle FL.",
                "**Long-range forecast:** the Old Farmer's Almanac and the Farmers' Almanac, through January 2027. Later forecasts are only in the printed edition or behind a subscription, so paste them in under Plant → Almanac → My Almanac Notes. Your notes show on the Today overview once the built-in forecast has run out.",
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
            .text("Integrated pest management (IPM for short) means using the least harmful tool that works: **identify → prevent → physical → biological → least-toxic spray → conventional**. Most insects in the garden are harmless or helpful. Ladybugs, lacewings, parasitic wasps, and spiders control most pests if you don't kill them with broad sprays."),
            .open("Open Pests", .pests),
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
        ("Available water", "How much water a soil holds that plants can actually use, in inches of water per inch of soil. Florida sand is about 0.05–0.08, which is very little."),
        ("Bolting", "A plant sending up a flower stalk early, usually from heat or long days. Leaves turn bitter (lettuce, cilantro, spinach)."),
        ("Browns and greens (carbon to nitrogen)", "The balance in a compost pile between dry brown material (carbon) and fresh green material (nitrogen). About 25 to 35 parts carbon to 1 part nitrogen breaks down fastest."),
        ("Cover crop", "A crop grown to improve soil rather than to eat, e.g. sunn hemp in summer."),
        ("Damping-off", "A fungal rot that topples seedlings at the soil line. Prevent it with sterile mix and airflow."),
        ("Determinate / indeterminate", "Determinate tomatoes stop at a set size and ripen all at once. Indeterminate ones vine and produce until they die."),
        ("Daily water loss (ET₀)", "How much water a patch of lawn would lose in a day to sun, heat, wind and dry air. Weather services report it, and Garden OS uses it to work out how thirsty each bed is."),
        ("Hardening off", "Gradually exposing indoor seedlings to outdoor sun and wind before transplanting."),
        ("Integrated pest management (IPM)", "Identifying a pest first, then choosing the least harmful control that works."),
        ("Share of a lawn's thirst (crop factor, Kc)", "How thirsty a crop is compared with lawn, at its current age. About 0.5 for seedlings, 1.0 to 1.2 at its peak."),
        ("OMRI-listed", "A label on products approved for organic growing by the Organic Materials Review Institute."),
        ("Open-pollinated (OP)", "Varieties that grow true from saved seed. Heirlooms are OP."),
        ("Days to harvest after spraying (PHI)", "The days you must wait between spraying a pesticide and picking the crop. It's printed on the label as the pre-harvest interval."),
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
        "blackberry": "Dull black, not shiny, and it comes off with a gentle tug. Shiny black ones are still sour. Pick every 2 to 3 days in May and June.",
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
        "celery": "Cut outer stalks once they're 6\" or taller, or cut the whole plant at the soil line.",
        "chives": "Snip leaves 1–2\" above the soil once they're 6\" tall. The flowers are edible too.",
        "mint": "Cut stems just above a pair of leaves. Flavor is strongest right before it flowers.",
        "pennyroyal": "Don't harvest it for eating or tea. Trim it to keep it tidy.",
        "lemonmint": "Cut flower stems when the first rings of bloom open. Leaves make a lemony tea.",
        "anise": "Leaves any time. For seed, cut the heads when they turn gray-brown and dry them in a paper bag.",
        "yarrow": "Cut flower heads when fully open, for vases or drying.",
        "rosemary": "Snip soft tips, never into bare wood. Take no more than a third at a time.",
        "thyme": "Cut sprigs just before flowering, leaving at least 3\" of growth.",
        "sage": "Pick single leaves as needed. Stop heavy cutting two months before summer.",
        "lavender": "Cut flower spikes when the lowest buds just open, in the morning.",
        "lemongrass": "Twist off outer stalks at the base once they're ½\" thick.",
        "borage": "Pick flowers as they open for salads and drinks. Young leaves taste like cucumber.",
        "calendula": "Pick flowers when fully open, every 2–3 days. Dry the petals for teas and salves.",
        "echinacea": "Cut flowers for vases when the petals have just opened. Leave late ones for the birds.",
        "brusselssprouts": "Twist off sprouts from the bottom of the stalk up once they're firm and 1 to 2 inches across.",
        "leek": "Pull or fork out once the white stem is about 1 inch thick. They hold in the ground for weeks.",
        "butterflyweed": "Grown for monarchs, not picking. Leave the pods if you want it to seed around, or snip them to keep it tidy.",
        "cleome": "Cut for vases when the lowest flowers on a spike open. Snip seed pods if you don't want volunteers.",
        "englishdaisy": "Pick or pinch off spent flowers every few days to keep it blooming.",
    ]

    static func cropArticle(_ c: Crop, seeds: [SeedPacket], plantings: [Planting]) -> Article {
        let mySeeds = seeds.filter { $0.cropID == c.id }
        let myPlantings = plantings.filter { $0.cropID == c.id }
        var blocks: [Block] = [.text(c.tip)]
        var youHave: [String] = []
        for s in mySeeds {
            youHave.append("Seed: \(s.variety.isEmpty ? "unnamed" : s.variety), \(s.unit.amount(s.quantity)), packed \(s.packedForYear) (\(s.viability.rawValue.lowercased()))")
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
            "**Water:** at full size it uses about \(Int((c.kc.mid * 100).rounded()))% of what a lawn does, roughly \(String(format: "%.1f", c.kc.mid * 1.2))\" a week in warm, sunny weather",
        ])]
        if let h = harvestSigns[c.id] { blocks += [.heading("Harvest"), .text(h)] }
        let t = PlantTraits.of(c)
        if !t.tags.isEmpty {
            var uses: [String] = []
            if let e = t.edible { uses.append("**Edible:** \(e)") }
            if let m = t.medicinal { uses.append("**Traditional remedy:** \(m)") }
            if !t.goodWith.isEmpty { uses.append("**Grows well with:** \(PlantTraits.names(t.goodWith))") }
            if let n = t.neighborNote { uses.append("**Why:** \(n)") }
            if !t.keepFrom.isEmpty { uses.append("**Keep apart from:** \(PlantTraits.names(t.keepFrom))") }
            if let p = t.pets { uses.append("**\(p.safe ? "Pet safe" : "Toxic to pets"):** \(p.note)") }
            if let w = t.caution { uses.append("**Careful:** \(w)") }
            blocks += [.heading("Uses and neighbors"), .bullets(uses)]
            if t.medicinal != nil { blocks.append(.tip(PlantTraits.medicalNote)) }
        }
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
