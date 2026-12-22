# Garden OS → Home Assistant: integration plan

Drafted 2026-12-22. Status: **plan only, nothing built yet.**

## Goal
Home Assistant (HA) becomes the home of all Garden OS data. The Mac app, Claude, and HA automations all read and write the same data, so it:
- lives on your HA server,
- is included in HA backups,
- keeps working when the Mac is off, and
- connects to the sensors and switches you already own.

Claude gets access through a long-lived access token: a password-like key, valid for 10 years, created in your HA profile.

## What I found in your Home Assistant today
Checked through the existing HA connection, which only sees entities exposed to Assist (HA's voice assistant):

| Already in HA | Garden use |
|---|---|
| **GW2000B** weather gateway (outdoor temp, humidity, dew point) | Frost alerts from *your yard's* temperature. If it has a rain gauge attached, that sensor isn't exposed to Assist, so I couldn't see it |
| **KFLORLAN1254** nearby weather station (solar radiation 665 W/m², temp, humidity) | Measured sunlight for daily water-use math, instead of a modeled forecast |
| **NWS KMCO** sensors | Backup weather source |
| Solar: Anker Solar Input, Total Daily System Solar | Sun-hour measurement. The Aferiy / Pecron / DatouBoss panel sensors from your sun profile are **not** exposed to Assist, so I couldn't see them |
| **Mist Control** switch (Exterior) | A possible first watering output, if it actually waters plants (needs confirming) |

The long-lived token unlocks everything your HA user can see, not just Assist-exposed entities. The first build step is a full read-only inventory of what's there.

## Recommended design

### Architecture
```
            Claude (iPhone app / claude.ai)        Claude Code (Mac)
                       │ custom connector                │ Garden OS tools
                       ▼                                 ▼
 ┌──────────────── Home Assistant server ─────────────────────────────┐
 │  "Garden OS" custom integration (Python, runs inside HA, 24/7)     │
 │   • Stores all garden data in HA's own storage (.storage/garden_os)│
 │   • Runs the garden brain: water balance, What to Do Next, sun     │
 │   • Reads your station, solar-panel and weather sensors directly   │
 │   • Publishes: to-do list, calendar, per-bed sensors               │
 │   • Offers Garden OS tools to HA's built-in MCP server             │
 └────────────────────────────────────────────────────────────────────┘
                       ▲ secure live connection (WebSocket + token)
                       │
              Garden OS Mac app (display + editing, offline cache)
```

**Terms used above:**
- **Custom integration:** a Python add-in that runs inside HA. It works on both supported install types (HA OS and Container). An "App" (formerly add-on) only runs on HA OS.
- **WebSocket:** a persistent two-way connection, so changes made on one device show up instantly on the others.
- **MCP:** the standard way Claude connects to outside tools. HA has a built-in MCP server.

### Why this shape
1. **Data in HA storage.**
   - It's saved in HA's config folder, so every HA backup includes it automatically.
   - Saves are versioned, so the data format can change safely in later releases.
2. **The garden brain moves into HA.**
   - Today the water math only runs while the Mac app is open.
   - Inside HA it runs around the clock, sends phone notifications, and can drive automations ("soil water is below 50% and no rain in the forecast, so water the side bed").
3. **The integration reads sensors from inside HA.**
   - It reads solar-panel history and station rain directly, which needs no admin rights over the network.
   - So the token can belong to a **non-admin** HA user. Admin-only parts of HA are unreachable even if the token leaks.
4. **HA's built-in MCP server publishes the Garden OS tools.**
   - Claude on your iPhone connects to HA **directly, with no Mac and no terminal script** (see the phone access options below).
5. **The Mac app becomes a client.**
   - It loads from HA, edits HA, and keeps a local copy for offline use.
   - The current "local only" mode stays as a fallback.

### What HA will show (usable in dashboards, automations, and the HA phone app)
| HA entity | Contents |
|---|---|
| `todo.garden_actions` | What to Do Next, in order. Check items off from the HA app or by voice |
| `calendar.garden` | Planting windows, Almanac and moon dates, expected harvests, compost turns |
| `sensor.<bed>_soil_water` (%) and `binary_sensor.<bed>_needs_water` | Per-bed water balance |
| `sensor.garden_rain_7d`, `sensor.garden_et0_today` | Rain and evaporation drivers |
| `sensor.garden_harvest_value`, `sensor.garden_roi` | Finances |
| `sensor.<zone>_sun_hours` | Measured sun per zone, updated daily from the panels |
| Actions such as `garden_os.log_water`, `log_harvest`, `log_rain`, `add_planting`, `complete_action` | Usable by automations, scripts, the Mac app, and Claude |
| Event `garden_os_updated` | Lets the Mac app and dashboards refresh instantly |

## Phone access options
| Option | Needs the Mac? | Needs internet access to HA? | Notes |
|---|---|---|---|
| **A. Claude custom connector → HA MCP server** (recommended) | No | Yes: HA Link (Nabu Casa remote access) or a Cloudflare Tunnel | Officially supported by HA. Add the URL once on claude.ai, and it appears in the Claude iPhone app. Sign in as the dedicated Garden OS user. HA must be on **2026.12.2 or later**, because Nabu Casa disabled remote access on older versions over a security flaw |
| **B. Today's setup** (Remote Control + Mac bridge) | Yes | No | Keeps working. Repoint the bridge at HA, so it works even with the Mac app closed (the Mac itself must still be on) |
| **C. Existing home-assistant MCP** | — | — | Only sees Assist-exposed entities. Fine for device control, not for garden data |

## The token: how to hand it over safely
**Don't paste it into a chat message.** Conversations are saved, and the token controls your whole house: anything the user can, including locks and switches.

1. In HA, create a dedicated user named **"Garden OS"** with **administrator off**.
2. Signed in as that user, go to Profile → **Security** → Long-lived access tokens → Create. Name it "Garden OS (Mac + Claude)".
3. On the Mac, store it in the Keychain. This command prompts for the token, so it never appears on screen or in shell history:
   `security add-generic-password -a garden-os -s home-assistant -U -w`
4. Tell me the HA address (e.g. `http://homeassistant.local:8123` or your HA Link URL). The Mac app and the Garden OS tool server read the token from the Keychain, so I use it without ever seeing it.

**Caveat:** HA has no per-entity permissions in its interface, so a non-admin user can still control most devices. That's why the token goes in the Keychain only. To revoke it, delete it from the same Security tab.

## Build phases
| # | Phase | Who | Result |
|---|---|---|---|
| 0 | **Prerequisites** | You | HA updated to 2026.12.2+. Remote access chosen. Garden OS user and token created and stored in the Keychain. HA address shared |
| 1 | **Read-only discovery** | Me | Full entity inventory (rain gauge? panel power sensors? any valves?), HA version, install type. Check that the panels keep hourly long-term statistics. Produce an entity map, with nothing changed in HA |
| 2 | **Integration skeleton + storage** | Me (you install via Settings → Marketplace from a private GitHub repo, or copy it into `config/custom_components/`) | Garden OS data store in HA, with WebSocket commands for full read/write and a version-migration path |
| 3 | **One-time move of your data** | Me, then you confirm | Export everything from the Mac app (beds, plantings, harvests, seeds, soil, compost, expenses, zones, profile) → import into HA → compare counts and totals → a fresh HA backup |
| 4 | **Garden brain in Python** | Me | Port the water balance, action planner, recommendations, sun/moon math and finances. Shared test cases run against both the Swift and Python versions, so results match to the decimal |
| 5 | **Mac app → HA client** | Me | Token from the Keychain, live sync, offline cache, server-wins conflict handling, and a "Connected to Home Assistant" status in Settings |
| 6 | **Entities + Claude tools** | Me | To-do, calendar and sensors. Garden OS tools registered with HA's MCP server. Repoint the Mac bridge at HA |
| 7 | **Phone connector** | You (5 min, guided) | claude.ai → Connectors → Add custom connector → HA MCP URL → sign in as Garden OS. Then it's on your phone |
| 8 | **Sensor-driven upgrades** | Me | See below |

Phases 1–3 are safe to stop after: you'd have your data in HA and backed up, with the Mac app unchanged. Each phase ends with a checkpoint before the next one starts.

### Phase 8 upgrades this unlocks
- **Real rain at your yard:** if the GW2000B has a rain gauge (piezo or tipping bucket), it replaces the weather-service estimate automatically. No more manual gauge entries.
- **Measured water use:** daily evapotranspiration (ET₀) from your station's temperature, humidity, and the nearby station's solar radiation, instead of a regional forecast.
- **Sun zones that measure themselves:**
  - The integration reads hourly panel power and counts hours above a "direct sun" threshold.
  - The zone tables then fill in every month, including the missing summer hours at the SE end.
  - The shade-model calibration runs continuously.
  - HA keeps detailed history only about 10 days, so this samples daily and keeps its own record.
- **Automated watering (optional):** if Mist Control, or a future drip valve, waters a bed, an automation can run it from the water balance. It would skip when rain is forecast, log the water automatically, and send a notification.
- **Phone alerts through the HA app:** frost tonight, a bed that needs water, a harvest due, or a planting window opening.
- **Optional hardware:** one Ecowitt WH51 soil-moisture probe (it pairs with the GW2000B) per main bed would check the water model against measured soil moisture.

## Risks and how they're handled
| Risk | Mitigation |
|---|---|
| Garden math differs between the Mac and HA | One authoritative engine (Python in HA). The Mac shows HA's numbers when connected, and shared test cases keep the offline Swift copy identical |
| An HA update breaks the custom integration | Pin a minimum HA version, run tests against new HA releases, and avoid HA internals that may change (use documented storage, actions and WebSocket APIs) |
| Data loss during the move | The Mac data stays untouched, an HA backup is taken before and after, and record counts and totals are compared |
| Exposing HA to the internet | Use HA Link (HA's recommended path) with multi-factor login, or skip Option A and stay Mac-only |
| Token leak | A non-admin dedicated user, Keychain-only storage, and revocation in one click |
| HA offline | The Mac app keeps working from its cache and syncs when HA returns |

## Decisions needed from you
1. **Phone access:** Option A (HA reachable from the internet via HA Link or Cloudflare Tunnel, no Mac needed), or stay with Option B (Mac must be on)?
2. **Install type:** HA OS (Green, Yellow, Pi, or VM) or Container (Docker)? Both work for this. It only changes the install steps.
3. **Watering control:** should HA ever switch water on automatically, or only advise and notify?
4. **Mist Control:** what does it actually water?
5. **Code location:** a private GitHub repo (installable and updatable through HA's Marketplace), or a direct copy into HA's config folder?
