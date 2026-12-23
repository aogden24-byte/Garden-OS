# Garden OS

A macOS (SwiftUI + SwiftData) garden planner for 4341 Benedictine Cir, Orlando FL 32812.

## Open / run
- `open GardenOS.xcodeproj`, then press ⌘R. The project is generated from `project.yml` (`xcodegen generate` after adding files).
- Data lives locally in the app's sandbox container (SwiftData). Weather comes from Open-Meteo (no API key).

## Layout
One window. Six tabs across the top (⌘1–⌘6); most have a second row of tabs underneath.

| Tab | Screens | What they do |
|---|---|---|
| **Yard** | 3D Yard | The app's opening screen: the iPhone LiDAR scan of the yard (`scans/*.glb`, drawn with SceneKit) sitting on the satellite photo. Drag the time and date to watch sunlight and shadows move, place and select beds by clicking, and line a new scan up with the map |
| | Sun Map | Satellite map. Trace trees and buildings, then see hours of direct sun as colors (NOAA solar algorithm + shadow ray-casting against the scan and anything traced), the sun's path, shadows at a time of day, and the best spots per crop |
| | Beds | Plantings, harvest log, rotation history |
| | Sun Zones | Measured monthly sun hours (NE side yard seeded from Home Assistant panel data); these replace the shade estimate for linked beds and add a solar-panel height limit |
| **Today** | Overview | Weather, frost/heat/rain alerts, watering needs, what to plant now, moon timing, Almanac forecast |
| | To-Do List | Ordered list (today → foundation → plant → upkeep → plan ahead), rebuilt from weather, beds, soil, seeds, sun zones and calendar; check items off (watering items also log the water) |
| | Setup | Progress through the 11 guided-setup questions |
| **Plant** | What to Plant | Ranked suggestions (University of Florida Central FL windows + Old Farmer's Almanac Orlando windows + moon signs + your seed vault + bed sun/pH/rotation fit) |
| | Calendar | 12-month planting calendar |
| | Seed Vault | Inventory, age-based viability, germination tests, when and where to plant each packet |
| | Almanac | Frost dates, 2026–27 outlook, moon-planting calendar, your own notes |
| **Care** | Water | Rain vs. evaporation chart, soil-water balance per bed (FAO-56), watering and rain-gauge log |
| | Soil | Native/imported/mix profiles, texture, pH/organic matter/NPK advice, mix calculator |
| | Compost | Batches, green-to-brown estimate, temperature/turning advice |
| | Pests · Wildlife · Spray Safety | Central FL pest ladder (gentlest fix first), rodent and wildlife defenses, spray rules |
| **Money** | Overview · Expenses · Crop Values | Expenses with lifespans (cost spread per year), harvest value at editable grocery prices, return so far / per year / expected, $ per sq ft per month crop ranking, estimated watering cost |
| **Learn** | | Garden OS guide, Central Florida basics, guides for the crops you have, glossary; searchable |

## Checking the look
Debug builds have a capture mode that walks every screen on a throwaway copy of the garden and saves a picture of each
(Claude bridge and Home Assistant sync stay off):

```sh
APP=~/Library/Developer/Xcode/DerivedData/GardenOS-*/Build/Products/Debug/"Garden OS.app"
open -n -a $~APP --args -uiSnapshots -ApplePersistenceIgnoreState YES   # add -uiLight or -uiDark
sleep 6; open -a $~APP                                                  # the window only appears on this second call
# pictures land in ~/Library/Containers/com.rpdockery.gardenos/Data/tmp/ui-snapshots/
```

`swift tools/make_icon.swift` regenerates the app icon.

## Updating Almanac data
`GardenOS/Data/AlmanacData.swift` holds frost dates, spring windows, and dated forecast periods (retrieved 2026-12-22).
The Almanacs' Feb–Nov 2027 forecast is print/paywalled; add it to that file or to Plant → Almanac → My Almanac Notes.

## Guided setup
An 11-question walkthrough opens on first launch (also under Garden OS → Guided Setup… and Today → Setup).
Answers go straight into the system:
- House and fence dimensions create shade obstructions.
- The panel lower-edge height sets the zone height limit.
- Beds are placed and linked to sun zones automatically.
- Soil test values update the soil profiles.
- Watering method and mulch change the water math (efficiency, ET).
- Seeds go into the vault, starting spend goes to Money → Expenses, and goals and favorites change recommendation priority.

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
- **Entities:** `todo.garden_os_garden_actions` (the To-Do List), `calendar.garden_os_garden`, per-bed `… soil water` %, `… needs water`, frost risk, rain 7 d, ET₀ today, harvest value, return, and measured sun per zone.
- **Actions:** `garden_os.call` (any command, returns data), `log_water`, `log_rain`, `log_harvest`, `add_planting`, `complete_action`, `water_bed`, `refresh`.
- **Station data:** past-day rain comes from your station's piezo gauge, and daily ET₀ from FAO-56 Penman-Monteith on your station's readings (Open-Meteo fills gaps and the forecast).
- **Sun zones measure themselves:** each night, hourly solar-panel power (Aferiy → fence zone, DatouBoss PV2 → SE end) becomes monthly direct-sun hours.
- **Claude tools:** registered as the "Garden OS" LLM API, so they appear in HA's MCP server (Settings → System → AI), Assist and Claude connectors.
- **WebSocket API for the Mac app:** `garden_os/export | import | apply | subscribe | call | catalog`.

**Mac app:** Settings → Home Assistant → paste URL and token (stored in the Keychain) → turn on sync. On first connect, "Upload this Mac's garden to Home Assistant" migrates everything once. A local backup is written to `~/Library/Containers/com.rpdockery.gardenos/Data/Library/Application Support/Backups/`.

**Development**
- `tools/dump_data.sh` regenerates `custom_components/garden_os/data/knowledge.json` from the Swift knowledge base.
- Tests: `cd ha-tests && .venv-test/bin/python -m pytest` (real HA instance via pytest-homeassistant-custom-component).
