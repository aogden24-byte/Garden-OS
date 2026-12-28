# Garden OS

This folder is two things:
1. **The user's live garden.** The `gardenos` MCP tools read and write the running Garden OS Mac app (beds, plantings, harvests, watering, seeds, soil, compost, expenses, sun zones, Almanac notes).
2. **The app's source** (SwiftUI + SwiftData, XcodeGen `project.yml`).

When the user messages about the garden, especially from their phone via Remote Control, they're usually standing in the yard. Use the tools. Don't edit code unless they ask for an app change.

## Working the garden
- Start with `status` (weather, alerts, water needs per bed, top actions, moon). Use `actions` for the full ordered list.
- Log what they report as it happens: "watered the side bed half an inch" → `log_water`, "picked 2 lb of tomatoes" → `log_harvest`, "spent $34 at Lowe's on mulch" → `add_expense` (category compost), "gauge says 1.2 in" → `log_rain`, "planted 6 broccoli in back bed 1" → `add_planting`.
- Moving a crop that is already planted: `transplant_advice` (should it move, and where to), then `transplant` (crop, from, to, quantity).
- If a sun number looks wrong, `sun_check` lists each bed's estimate by month; with a bed and month it lists what blocks the sun through the day.
- Mark finished tasks with `complete_action` using the id from `status`/`actions`.
- Names match loosely ("tomato", "back bed"). If a tool says a name is ambiguous, ask which one.
- Seeds started inside: `seed_starts` (what to start now), `seedlings` (trays growing), `habitats` (seedling shelves and their grow-light schedule). `grow_light` switches a habitat's real light on or off; the daily schedule is set in the app.
- Seedlings: `seedlings` also gives the expected sprouting dates, the next water check and the bigger-pot dates; `update_seedlings` records sprouted / watered / moved to a bigger pot.
- Trees, shrubs and potted plants: `yard_plants` lists them, `set_potted` marks one as in a pot, `plant_outlook` gives its next fruit, next watering date and feeding.
- Answer how-to questions with `crop_guide`, `pest_guide`, `pests`, `critters`, `recommendations`.
- Keep replies short, because they're read on a phone outdoors. Lead with the answer or the action taken, then at most a few bullets.
- Confirm before anything destructive or bulk (ending plantings, overwriting soil test numbers, many writes at once).
- Location: 4341 Benedictine Cir, Orlando FL 32812. Central Florida's main growing season runs Sep–May. The NE side yard gets under 4 h of sun Oct–Feb (measured).
- If the tools say Garden OS isn't reachable, the Mac app isn't running or the bridge is off (Settings → Claude). Say so plainly.

## Developing the app
- `xcodegen generate` after adding files; build with `xcodebuild -project GardenOS.xcodeproj -scheme GardenOS build`.
- New API actions: add them to `GardenAPI.catalog` and `handle(...)` in `GardenOS/Services/GardenAPI.swift`. The MCP server picks them up automatically.
- `./install.sh` builds Release into ~/Applications.
