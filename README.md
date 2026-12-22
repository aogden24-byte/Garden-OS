# Garden OS

A macOS (SwiftUI + SwiftData) garden planner for 4341 Benedictine Cir, Orlando FL 32812.

## Open / run
- `open GardenOS.xcodeproj`, then press ⌘R. The project is generated from `project.yml` (`xcodegen generate` after adding files).
- Data lives locally in the app's sandbox container (SwiftData). Weather comes from Open-Meteo (no API key).

## Sections
| Section | What it does |
|---|---|
| What to Do Next | Ordered action list (today → foundation → plant → upkeep → plan ahead), rebuilt from weather, beds, soil, seeds, sun zones and calendar; check items off (watering items also log the water) |
| Sun Zones | Measured monthly sun hours (NE side yard seeded from Home Assistant panel data); these override the shade model for linked beds, add a solar-panel height limit, show what fits each month, and compare the model against measurements for calibration |
| Today | Weather, frost/heat/rain alerts, per-bed water needs, top plantings, moon timing, Almanac forecast, pests, yield |
| Sun Map | Satellite map. Trace trees and buildings, then see a sun-hours heatmap (NOAA solar algorithm + shadow ray-casting), sun path, hourly shadows, and the best spots per crop |
| Beds & Plantings | Plantings, harvest/yield log, rotation history |
| What to Plant | Ranked recommendations (UF/IFAS Central FL windows + Old Farmer's Almanac Orlando windows + moon signs + your seed vault + bed sun/pH/rotation fit), plus a 12-month calendar |
| Water | Rain vs ET₀ chart, FAO-56 soil-water balance per bed, watering and rain-gauge log |
| Seed Vault | Inventory, age-based viability, germination tests, when and where to plant each lot |
| Soil | Native/imported/mix profiles, texture class, pH/OM/NPK advice, volume mix calculator |
| Compost | Batches, C:N estimate, temperature/turning advice |
| Finances | Expense ledger with lifespans (amortized annual cost), harvest value at editable grocery prices, lifetime/annual/projected ROI, payback chart, $ per sq ft per month crop ranking, estimated irrigation water cost |
| Education | Garden OS user guide, Central Florida fundamentals, auto-generated guides for crops in your vault or beds, glossary; searchable |
| Pests & Rodents | Central FL IPM ladder per pest, rodent and wildlife defenses, spray safety |
| Almanac | Frost dates, 2026–27 outlook, moon-planting calendar, your own notes |

## Updating Almanac data
`GardenOS/Data/AlmanacData.swift` holds frost dates, spring windows, and dated forecast periods (retrieved 2026-12-22).
The Almanacs' Feb–Nov 2027 forecast is print/paywalled; add it to that file or to Almanac → My Almanac Notes.

## Setup Progress & guided setup
A 13-step walkthrough opens on first launch (also under Garden OS → Guided Setup… and the Setup Progress sidebar item).
Answers go straight into the system:
- House and fence dimensions create shade obstructions.
- The panel lower-edge height sets the zone height limit.
- Beds are placed and linked to sun zones automatically.
- Soil test values update the soil profiles.
- Watering method and mulch change the water math (efficiency, ET).
- Seeds go into the vault, starting spend goes to Finances, and goals and favorites change recommendation priority.

## Claude from your phone
- The app runs a local bridge (127.0.0.1:48721, token in its container, browser requests rejected). Toggle it in Settings → Claude.
- `claude/gardenos_mcp.py` is a stdlib-only MCP server that exposes every `GardenAPI` action as a tool. `.mcp.json` registers it, and `.claude/settings.json` pre-approves `mcp__gardenos__*` in this folder only.
- `./garden-remote.sh` opens Garden OS and runs `claude remote-control --name "Garden OS"` under `caffeinate`. Connect from the Claude iOS app → Code.
- The first time, trust the folder in an interactive `claude` session (the script prompts you).
- `./install.sh` installs a Release build to ~/Applications.

## Home Assistant integration (`custom_components/garden_os`)
Home Assistant is the system of record. All Garden OS data lives in `.storage/garden_os.data` on the HA server and is included in HA backups.

**Install**
1. HA → Settings → Marketplace → ⋮ → Add from link → this repo → install **Garden OS** → restart HA.
2. Settings → Devices & services → Add integration → **Garden OS**.
3. Optional: Configure → pick the rain / temperature / humidity / wind / solar sensors (defaults: your GW2000B station, with KFLORLAN1254 for solar radiation) and a morning notification action.

**What it adds**
- **Entities:** `todo.garden_os_garden_actions` (What to Do Next), `calendar.garden_os_garden`, per-bed `… soil water` %, `… needs water`, frost risk, rain 7 d, ET₀ today, harvest value, ROI, and measured sun per zone.
- **Actions:** `garden_os.call` (any command, returns data), `log_water`, `log_rain`, `log_harvest`, `add_planting`, `complete_action`, `water_bed`, `refresh`.
- **Station data:** past-day rain comes from your station's piezo gauge, and daily ET₀ from FAO-56 Penman-Monteith on your station's readings (Open-Meteo fills gaps and the forecast).
- **Sun zones measure themselves:** each night, hourly solar-panel power (Aferiy → fence zone, DatouBoss PV2 → SE end) becomes monthly direct-sun hours.
- **Claude tools:** registered as the "Garden OS" LLM API, so they appear in HA's MCP server (Settings → System → AI), Assist and Claude connectors.
- **WebSocket API for the Mac app:** `garden_os/export | import | apply | subscribe | call | catalog`.

**Mac app:** Settings → Home Assistant → paste URL and token (stored in the Keychain) → turn on sync. On first connect, "Upload this Mac's garden to Home Assistant" migrates everything once. A local backup is written to `~/Library/Containers/com.rpdockery.gardenos/Data/Library/Application Support/Backups/`.

**Development**
- `tools/dump_data.sh` regenerates `custom_components/garden_os/data/knowledge.json` from the Swift knowledge base.
- Tests: `cd ha-tests && .venv-test/bin/python -m pytest` (real HA instance via pytest-homeassistant-custom-component).
