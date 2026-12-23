"""Garden OS commands: the same action names and shapes as the Mac app's GardenAPI.

Pure Python operating on the data dict. The Home Assistant layer persists the result and refreshes entities.
`call()` returns (result, changed: bool).
"""
from __future__ import annotations

import uuid
from datetime import date, datetime, timezone

from . import astro as A
from . import knowledge as K
from . import water as W
from . import planner as PL
from .planner import Garden, SOWING, viability

# The collections every copy of the garden has always had. An upload from an older Mac app carries only these.
CORE_COLLECTIONS = ["beds", "plantings", "harvests", "water_logs", "rain_readings", "seeds", "soils", "compost",
                    "expenses", "zones", "obstructions"]
# Trees and shrubs outside beds, the care log, and water lines drawn on the yard (added in 1.1).
COLLECTIONS = CORE_COLLECTIONS + ["yard_plants", "care_events", "water_lines"]
CARE_KINDS = ["growth", "pest", "fed", "treated", "pruned", "note"]

BED_LOCATIONS = {
    "sideWall": ("NE side yard: beside house wall", "Beside house wall"),
    "sideMiddle": ("NE side yard: middle", "Middle of yard"),
    "sideFence": ("NE side yard: in front of fence panels", "Fence panels (NW end & middle)"),
    "sideSEEnd": ("NE side yard: SE end of fence", "Fence SE end"),
    "backYard": ("Back yard (SE side)", None),
    "frontYard": ("Front yard (NW side)", None),
    "other": ("Somewhere else", None),
}
EXPENSE_CATEGORIES = {"infrastructure": 10, "irrigation": 5, "tools": 5, "soil": 1, "compost": 1, "seeds": 1,
                      "transplants": 1, "fertilizer": 1, "pestControl": 1, "water": 1, "other": 1}


class APIError(Exception):
    pass


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def new_id() -> str:
    return uuid.uuid4().hex


def default_data(lat: float, lon: float, address: str) -> dict:
    d = {c: {} for c in COLLECTIONS}
    d["completions"] = {}
    d["profile"] = {"irrigation": "hand", "mulched": False, "goal": "balanced", "favorite_crops": [], "avoid_crops": [],
                    "house_frontage_ft": 50, "house_depth_ft": 40, "house_height_ft": 16, "house_rotation_deg": 50,
                    "side_yard_width_ft": 12, "fence_height_ft": 8}
    d["settings"] = {"home": {"latitude": lat, "longitude": lon, "address": address}, "almanac_notes": "",
                     "price_overrides": {}, "water_rate_per_kgal": K.kb()["water_rate_per_kgal"], "zone_sensors": {}}
    sid = new_id()
    d["soils"][sid] = {"id": sid, "name": "Native yard sand (estimate)", "source": "native", "supplier": "", "date_added": now_iso(),
                       "volume_cu_yd": 0, "sand_pct": 94, "silt_pct": 3, "clay_pct": 3, "organic_matter_pct": 1.0, "ph": 6.0,
                       "lab_tested": False, "notes": "Typical Orlando ridge sand. Replace with your soil test."}
    for z in K.kb()["default_zones"]:
        zid = new_id()
        d["zones"][zid] = {"id": zid, "name": z["name"], "area": z["area"], "monthly_hours": z["monthly_hours"],
                           "sun_windows": z["sun_windows"], "measured_months": z["measured_months"], "source": z["source"],
                           "panel_shade_risk": z["panel_shade_risk"], "max_plant_height_ft": None, "notes": z["notes"],
                           "sort_order": z["sort_order"]}
    return d


CATALOG = [
    ("status", "Today's dashboard: weather, alerts, per-bed water needs, top actions, moon, Almanac, setup progress. Start here.", {}, []),
    ("actions", "The full ordered To-Do List with ids.", {"include_done": "boolean"}, []),
    ("complete_action", "Mark a To-Do List action done by id (watering actions also log the water).", {"id": "string"}, ["id"]),
    ("uncomplete_action", "Un-mark an action.", {"id": "string"}, ["id"]),
    ("recommendations", "What to plant now (or on a date YYYY-MM-DD), ranked, with best bed, moon dates, seed on hand, cautions.", {"date": "string", "limit": "integer"}, []),
    ("weather", "Past and forecast days: rain (your station where available), ET0, highs/lows.", {}, []),
    ("water_status", "Per-bed soil-water balance and watering advice.", {}, []),
    ("log_water", "Record irrigation applied to a bed (inches).", {"bed": "string", "inches": "number", "date": "string"}, ["bed", "inches"]),
    ("water_bed", "Physically run a bed's linked water switch/valve for minutes (or inches using its application rate), then log it. Confirm with the user before calling.", {"bed": "string", "minutes": "number", "inches": "number"}, ["bed"]),
    ("log_rain", "Record a manual rain-gauge reading (inches) — overrides other rain sources for that day.", {"inches": "number", "date": "string"}, ["inches"]),
    ("beds", "All beds with size, soil, sun zone, sun hours this month, active plantings, free space, water switch.", {}, []),
    ("add_bed", "Create a bed. location: sideWall|sideMiddle|sideFence|sideSEEnd|backYard|frontYard|other.", {"name": "string", "location": "string", "width_ft": "number", "length_ft": "number", "raised": "boolean"}, ["name"]),
    ("update_bed", "Change a bed's soil, sun zone, size, raised flag, notes, linked water switch (entity id) or application rate (in/hr).", {"bed": "string", "soil": "string", "zone": "string", "width_ft": "number", "length_ft": "number", "raised": "boolean", "notes": "string", "water_switch": "string", "application_rate_in_per_hr": "number"}, ["bed"]),
    ("delete_bed", "Permanently delete a bed with its plantings, harvests and water logs. Requires confirm=true; ask the user first.", {"bed": "string", "confirm": "boolean"}, ["bed", "confirm"]),
    ("plantings", "Plantings with day count, expected harvest, yield.", {"active_only": "boolean"}, []),
    ("add_planting", "Plant a crop in a bed. Optionally deduct seed from the vault.", {"crop": "string", "bed": "string", "variety": "string", "quantity": "integer", "date": "string", "seed_used": "number"}, ["crop", "bed"]),
    ("log_harvest", "Record harvest weight (lb) for a crop (and bed if more than one planting).", {"crop": "string", "bed": "string", "lbs": "number", "date": "string"}, ["crop", "lbs"]),
    ("end_planting", "Mark a planting finished.", {"crop": "string", "bed": "string"}, ["crop"]),
    ("seeds", "Seed vault with age, viability, next planting window.", {}, []),
    ("add_seed", "Add seed to the vault. unit: seeds|packets|grams|ounces|slipsOrSets.", {"crop": "string", "variety": "string", "quantity": "number", "unit": "string", "year": "integer", "source": "string", "storage": "string", "notes": "string"}, ["crop"]),
    ("update_seed", "Change quantity or log a germination test (%) for a seed lot.", {"crop": "string", "variety": "string", "quantity": "number", "germ_test_percent": "number"}, ["crop"]),
    ("crop_guide", "Full growing guide for a crop.", {"crop": "string"}, ["crop"]),
    ("crops", "All crops with ids and Central Florida planting months.", {}, []),
    ("pests", "Pests at peak this month (or a given month / crop), with first IPM steps.", {"month": "integer", "crop": "string"}, []),
    ("pest_guide", "Full IPM ladder for one pest or disease.", {"pest": "string"}, ["pest"]),
    ("critters", "Rodent & wildlife defenses for Orange County, FL.", {}, []),
    ("soils", "Soil profiles with texture, pH, OM, nutrients and advice.", {}, []),
    ("update_soil", "Update or create a soil profile (e.g. after a soil test).", {"name": "string", "ph": "number", "organic_matter_pct": "number", "sand_pct": "number", "silt_pct": "number", "clay_pct": "number", "n_ppm": "number", "p_ppm": "number", "k_ppm": "number", "lab_tested": "boolean", "source": "string"}, ["name"]),
    ("compost", "Compost batches with C:N and advice.", {}, []),
    ("update_compost", "Log a turn/temperature/status for a compost batch (creates it if new). status: building|active|curing|finished|used.", {"name": "string", "turned": "boolean", "temp_f": "number", "status": "string", "greens_parts": "number", "browns_parts": "number", "ingredients": "string"}, ["name"]),
    ("add_expense", "Log money spent. category: infrastructure|irrigation|tools|soil|compost|seeds|transplants|fertilizer|pestControl|water|other.", {"category": "string", "item": "string", "amount": "number", "date": "string", "vendor": "string", "lifespan_years": "integer"}, ["amount"]),
    ("finance", "Invested, harvest value, net, lifetime/annual/projected ROI, spend by category, top crops.", {"year": "integer"}, []),
    ("crop_values", "Crops ranked by grocery value per sq ft per month.", {"limit": "integer"}, []),
    ("moon", "Moon phase/sign by day and favorable Almanac activities.", {"days": "integer"}, []),
    ("almanac", "Frost dates, long-range forecast periods, implications, and your Almanac notes.", {}, []),
    ("add_almanac_note", "Append text to My Almanac Notes.", {"text": "string"}, ["text"]),
    ("zones", "Measured sun zones (monthly hours, windows, panel limit, linked beds, auto-measure sensor).", {}, []),
    ("update_zone", "Set a zone's panel height limit, one month's hours/window, or its solar-panel power sensor for automatic sun measurement.", {"zone": "string", "max_plant_height_ft": "number", "month": "integer", "hours": "number", "window": "string", "measured": "boolean", "power_sensor": "string"}, ["zone"]),
    ("setup_progress", "Which setup items are complete.", {}, []),
    ("profile", "Read the garden profile (irrigation, mulch, goals, favorites, house, sensors).", {}, []),
    ("yard_plants", "Trees, shrubs and hedges on record outside the beds: size, age, feeding months, the valve that waters them.", {}, []),
    ("log_care", "Log an update about a bed, a crop in it, or a tree/shrub: kind = growth|pest|fed|treated|pruned|note. A pest report needs 'pest' and returns what to do.",
     {"kind": "string", "bed": "string", "crop": "string", "plant": "string", "pest": "string", "note": "string", "height_ft": "number", "date": "string"}, ["kind"]),
    ("care_log", "Recent updates you logged: growth, pests, feedings, treatments.", {"limit": "integer"}, []),
    ("water_lines", "Water lines drawn on the yard: the valve each one runs, how fast it waters, and the beds and plants on it.", {}, []),
    ("update_profile", "Change profile answers. irrigation: hand|drip|soaker|sprinkler; goal: maxValue|maxPounds|favorites|balanced; favorites/avoid: comma-separated crop names.", {"irrigation": "string", "mulched": "boolean", "goal": "string", "favorites": "string", "avoid": "string", "panel_lower_edge_ft": "number"}, []),
]
READ_ONLY = {"catalog", "status", "actions", "recommendations", "weather", "water_status", "beds", "plantings", "seeds", "crop_guide", "crops",
             "pests", "pest_guide", "critters", "soils", "compost", "finance", "crop_values", "moon", "almanac", "zones",
             "setup_progress", "profile", "yard_plants", "care_log", "water_lines"}


# --- param helpers ---------------------------------------------------------------

def _s(p, k, required=False):
    v = p.get(k)
    v = v.strip() if isinstance(v, str) else v
    if required and (v is None or v == ""):
        raise APIError(f"Missing '{k}'")
    return v if v not in ("", None) else None


def _n(p, k):
    v = p.get(k)
    if v is None or v == "":
        return None
    try:
        return float(v)
    except (TypeError, ValueError):
        raise APIError(f"'{k}' must be a number")


def _b(p, k):
    v = p.get(k)
    if isinstance(v, bool):
        return v
    if isinstance(v, str):
        return v.lower() in ("true", "yes", "1")
    return None if v is None else bool(v)


def _date(p, k, default: date) -> date:
    v = _s(p, k)
    if not v:
        return default
    try:
        return date.fromisoformat(v[:10])
    except ValueError:
        raise APIError(f"'{k}' must be YYYY-MM-DD")


def _match(items: list[dict], q: str, names, kind: str, exact: int | None = None) -> dict:
    """Find one item by name. Same rules as the Mac app's GardenAPI.match.

    A whole-name hit (also trying the singular) wins only when exactly one item has it. `exact` limits
    that pass to the first few names, so "pepper" can't settle on whichever "... Pepper" comes first.
    """
    ql = q.lower().strip()
    singular = ql[:-2] if ql.endswith("es") else ql[:-1] if ql.endswith("s") else ql
    for cand in sorted({ql, singular, ql[:-1] if ql.endswith("s") else ql}, key=len, reverse=True):
        hits = [i for i in items if any(n.lower() == cand for n in names(i)[:exact])]
        if len(hits) == 1:
            return hits[0]
    part = [i for i in items if any(ql in n.lower() or (len(n) > 3 and n.lower() in ql) for n in names(i))]
    if len(part) == 1:
        return part[0]
    if len(part) > 1:
        raise APIError(f"'{q}' matches several {kind}s: {', '.join(names(i)[0] for i in part)}. Be more specific.")
    raise APIError(f"No {kind} matches '{q}'. Options: {', '.join(names(i)[0] for i in items[:40])}")


def find_crop(q: str) -> dict:
    return _match(K.crops(), q, lambda c: [c["name"], c["id"]] + [w for w in c["name"].replace("/", " ").replace("(", " ").replace(")", " ").split() if len(w) > 3], "crop", exact=2)


class GardenAPI:
    def __init__(self, data: dict, weather: list[dict], today: date, weather_meta: dict | None = None):
        self.d = data
        self.g = Garden(data, weather, today)
        self.today = today
        self.weather_meta = weather_meta or {}

    def bed(self, q: str) -> dict:
        return _match(list(self.d["beds"].values()), q, lambda b: [b["name"]], "bed")

    def planting(self, crop_q: str, bed_q: str | None) -> dict:
        c = find_crop(crop_q)
        ps = [p for p in self.d["plantings"].values() if p["crop_id"] == c["id"]]
        if bed_q:
            b = self.bed(bed_q)
            ps = [p for p in ps if p.get("bed_id") == b["id"]]
        act = [p for p in ps if p.get("is_active", True)]
        if len(act) == 1:
            return act[0]
        if len(act) > 1:
            names = ", ".join(self.d["beds"].get(p.get("bed_id"), {}).get("name", "?") for p in act)
            raise APIError(f"{c['name']} is planted in several beds ({names}). Say which bed.")
        if ps:
            return max(ps, key=lambda p: p["date_planted"])
        raise APIError(f"No {c['name']} planting found" + (f" in {bed_q}" if bed_q else "") + ".")

    # --- dispatch ---
    def call(self, action: str, p: dict) -> tuple[object, bool]:
        fn = getattr(self, "a_" + action, None)
        if fn is None:
            raise APIError(f"Unknown action '{action}'. Valid: {', '.join(c[0] for c in CATALOG)}")
        res = fn(p or {})
        return res, action not in READ_ONLY

    # --- serializers ---
    def day_json(self, w):
        return {"date": w["date"].isoformat(), "high_f": round(w["high_f"]), "low_f": round(w["low_f"]), "rain_in": round(w["rain_in"], 2),
                "et0_in": round(w["et0_in"], 3), "rain_chance_pct": w.get("rain_chance"), "rain_source": w.get("rain_source"), "et0_source": w.get("et0_source")}

    def water_json(self, b):
        s = self.g.water_status(b)
        return {k: (round(v, 2) if isinstance(v, float) else v) for k, v in s.items() if k not in ("bed_id",)}

    def bed_json(self, b):
        m = self.today.month
        h, measured = self.g.bed_hours(b, m)
        z, s = self.g.zone(b), self.g.soil(b)
        act = [p for p in self.g.plantings_in(b["id"]) if p.get("is_active", True)]
        used = sum(p.get("quantity", 1) * ((K.crop(p["crop_id"]) or {"spacing_in": 12})["spacing_in"] / 12) ** 2 for p in act)
        return {"name": b["name"], "id": b["id"], "size_ft": f"{b['width_ft']:g}×{b['length_ft']:g}", "raised": b.get("is_raised", True),
                "soil": s["name"] if s else None, "sun_zone": f"{z['area']}: {z['name']}" if z else None,
                "sun_hours_this_month": round(h, 1), "sun_source": "measured" if measured else "modeled",
                "sun_window": self.g.zone_window(z, m), "free_sq_ft": int(max(0, W.bed_area(b) - used)),
                "active": [f"{(K.crop(p['crop_id']) or {'name': p['crop_id']})['name']} ×{p.get('quantity', 1)} (day {W.days_since(p['date_planted'], self.today)})" for p in act],
                "water_switch": b.get("water_switch"), "application_rate_in_per_hr": b.get("application_rate_in_per_hr"), "notes": b.get("notes", "")}

    def planting_json(self, p):
        c = K.crop(p["crop_id"]) or {"name": p["crop_id"], "days_to_maturity": [0, 0], "harvest_signs": ""}
        planted = W._d(p["date_planted"])
        from datetime import timedelta
        return {"crop": c["name"], "variety": p.get("variety", ""), "bed": self.d["beds"].get(p.get("bed_id"), {}).get("name"),
                "planted": planted.isoformat(), "day": W.days_since(planted, self.today), "quantity": p.get("quantity", 1),
                "active": p.get("is_active", True), "expected_first_harvest": (planted + timedelta(days=c["days_to_maturity"][0])).isoformat(),
                "yield_lbs": round(p.get("yield_lbs", 0), 2), "value_usd": round(p.get("yield_lbs", 0) * W.price(p["crop_id"], self.d["settings"].get("price_overrides", {})), 2),
                "harvest_signs": c.get("harvest_signs")}

    def seed_json(self, s):
        c = K.crop(s["crop_id"])
        lbl, g = viability(s, self.today)
        nxt = None
        if c:
            nxt = next((K.MONTH_NAME[(self.today.month - 1 + i) % 12 + 1] for i in range(12) if K.is_plantable(c, (self.today.month - 1 + i) % 12 + 1)), None)
        return {"crop": c["name"] if c else s.get("custom_name") or s["crop_id"], "variety": s.get("variety", ""), "quantity": s.get("quantity", 0),
                "unit": s.get("unit", "packets"), "year": s["packed_for_year"], "age_years": max(0, self.today.year - s["packed_for_year"]),
                "viability": lbl, "est_germination_pct": round(g * 100), "advice": SOWING[lbl], "next_window": nxt, "storage": s.get("storage_location", "")}

    def soil_json(self, s):
        return {"name": s["name"], "source": s.get("source"), "texture": W.texture(s["sand_pct"], s["silt_pct"], s["clay_pct"]),
                "sand_silt_clay": f"{s['sand_pct']:.0f}/{s['silt_pct']:.0f}/{s['clay_pct']:.0f}", "ph": s["ph"], "organic_matter_pct": s["organic_matter_pct"],
                "n_p_k_ppm": [s.get("nitrogen_ppm"), s.get("phosphorus_ppm"), s.get("potassium_ppm")], "lab_tested": s.get("lab_tested", False),
                "beds": [b["name"] for b in self.d["beds"].values() if b.get("soil_id") == s["id"]], "advice": W.soil_advice(s)}

    def zone_json(self, z):
        return {"name": z["name"], "area": z["area"], "panel_shade_risk": z.get("panel_shade_risk"), "max_plant_height_ft": z.get("max_plant_height_ft"),
                "months": [{"month": K.MONTH_ABBR[m], "hours": Garden.zone_hours(z, m), "window": Garden.zone_window(z, m),
                            "basis": "Unknown" if Garden.zone_hours(z, m) is None else "Measured" if m in z.get("measured_months", []) else "Modeled / estimated"} for m in range(1, 13)],
                "beds": [b["name"] for b in self.d["beds"].values() if b.get("zone_id") == z["id"]],
                "power_sensor": self.d["settings"].get("zone_sensors", {}).get(z["id"]), "notes": z.get("notes", "")}

    # --- reads ---
    def a_catalog(self, p):
        return [{"name": n, "description": d, "params": ps, "required": r} for n, d, ps, r in CATALOG]

    def a_status(self, p):
        m = A.moon_state(datetime.now(A.TZ))
        acts = [a for a in self.g.actions() if not a["done"]]
        steps = self.g.setup_steps()
        today_w = next((w for w in self.g.weather if w["date"] == self.today), None)
        return {"date": self.today.isoformat(), "location": self.d["settings"]["home"].get("address"),
                "today": self.day_json(today_w) if today_w else None, "next_3_days": [self.day_json(w) for w in self.g.forecast()[:3]],
                "alerts": self.alerts(), "water": [w for w in (self.water_json(b) for b in self.g.beds()) if w["action"] != "noCrops"],
                "top_actions": [self.action_json(a) for a in acts[:10]], "open_action_count": len(acts),
                "moon": {"phase": m["phase"], "sign": m["sign"], "fertility": m["fertility"], "illumination_pct": round(m["illumination"] * 100),
                         "favorable_today": [A.ACTIVITIES[k][0] for k in A.ACTIVITIES if A.favorable(k, m)]},
                "almanac_upcoming": [f"{f['start_date']}–{f['end_date']}: {f['summary']} ({f['source']})" for f in K.forecast_periods() if f["end_date"] >= self.today][:3],
                "setup": f"{sum(s['done'] for s in steps)}/{len(steps)} complete", "weather_sources": self.weather_meta}

    def alerts(self) -> list[str]:
        out, nxt = [], self.g.forecast()[:7]
        if nxt:
            cold = min(nxt, key=lambda w: w["low_f"])
            if cold["low_f"] <= 36:
                out.append(f"Frost risk {cold['date']:%A %b} {cold['date'].day}: low of {cold['low_f']:.0f}°F. Cover tender crops and water beds the day before.")
            elif cold["low_f"] <= 45:
                out.append(f"Cold night ahead ({cold['low_f']:.0f}°F {cold['date']:%a}). Tomatoes and peppers stall below 50°F.")
            hot = max(nxt, key=lambda w: w["high_f"])
            if hot["high_f"] >= 92:
                out.append(f"Heat {hot['high_f']:.0f}°F expected. Watch cool-season crops for bolting and water early.")
            big = next((w for w in nxt if w["rain_in"] >= 1), None)
            if big:
                out.append(f"Heavy rain ({big['rain_in']:.1f}\") {big['date']:%A}. Hold off fertilizing and check drainage.")
        return out

    def action_json(self, a):
        return {k: a.get(k) for k in ("id", "phase_title", "title", "detail", "due", "order", "done")}

    def a_actions(self, p):
        inc = _b(p, "include_done") or False
        return [self.action_json(a) for a in self.g.actions() if inc or not a["done"]]

    def a_recommendations(self, p):
        when = _date(p, "date", self.today)
        lim = int(_n(p, "limit") or 10)
        return [{k: v for k, v in r.items() if k not in ("seed_lots", "priority")} for r in self.g.recommendations(when)[:lim]]

    def a_weather(self, p):
        return {"past": [self.day_json(w) for w in self.g.past()], "forecast": [self.day_json(w) for w in self.g.forecast()],
                "rain_last_7_days_in": round(sum(w["rain_in"] for w in self.g.past()[-7:]), 2), "sources": self.weather_meta, "alerts": self.alerts()}

    def a_water_status(self, p):
        return [self.water_json(b) for b in self.g.beds()]

    def a_beds(self, p):
        return [self.bed_json(b) for b in self.g.beds()]

    def a_plantings(self, p):
        only = _b(p, "active_only") or False
        ps = sorted(self.d["plantings"].values(), key=lambda x: x["date_planted"], reverse=True)
        return [self.planting_json(x) for x in ps if not only or x.get("is_active", True)]

    def a_seeds(self, p):
        return [self.seed_json(s) for s in sorted(self.d["seeds"].values(), key=lambda s: s["crop_id"])]

    def a_crop_guide(self, p):
        c = find_crop(_s(p, "crop", True))
        nxt = next(((self.today.month - 1 + i) % 12 + 1 for i in range(12) if K.is_plantable(c, (self.today.month - 1 + i) % 12 + 1)), self.today.month)
        return {"crop": c["name"], "guide": self.g.crop_guide(c), "best_beds_next_window": self.g.rank_beds(c, nxt)[:3]}

    def a_crops(self, p):
        return [{"id": c["id"], "name": c["name"], "plant_months": K.month_ranges_text(c["plant_months"]), "season": c["season"]} for c in K.crops_sorted()]

    def pest_json(self, x, full=False):
        j = {"name": x["name"], "kind": x["kind"], "peak": K.month_ranges_text(x["peak_months"]), "signs": x["signs"], "crops": [c["name"] for c in K.pest_crops(x)]}
        if full:
            j.update({"prevention": x["prevention"], "mechanical": x["mechanical"], "biological": x["biological"],
                      "least_toxic_sprays": [f"{s['product']}: {s['note']}" for s in x["organic"]],
                      "conventional_last_resort": [f"{s['product']}: {s['note']}" for s in x["conventional"]], "spray_rules": K.kb()["spray_rules"]})
        else:
            j["first_steps"] = (x["prevention"] + x["mechanical"])[:3]
        return j

    def a_pests(self, p):
        month = int(_n(p, "month") or self.today.month)
        lst = [x for x in K.active_pests(month) if x["kind"] != "Usually beneficial"]
        if _s(p, "crop"):
            c = find_crop(_s(p, "crop"))
            lst = [x for x in lst if c["id"] in [y["id"] for y in K.pest_crops(x)]]
        else:
            growing = {q["crop_id"] for q in self.g.active_plantings()}
            if growing:
                lst = [x for x in lst if any(y["id"] in growing for y in K.pest_crops(x))]
        return [self.pest_json(x) for x in lst]

    def a_pest_guide(self, p):
        return self.pest_json(_match(K.pests(), _s(p, "pest", True), lambda x: [x["name"], x["id"]], "pest"), True)

    def a_critters(self, p):
        return K.kb()["critters"]

    def a_soils(self, p):
        return [self.soil_json(s) for s in self.d["soils"].values()]

    def a_compost(self, p):
        return [{"name": b["name"], "method": b.get("method"), "status": b.get("status"), "started": b.get("start_date"), "last_turned": b.get("last_turned"),
                 "last_temp_f": b.get("last_temp_f"), "cn_estimate": round(W.compost_cn(b.get("greens_parts", 1), b.get("browns_parts", 2))),
                 "advice": W.compost_advice(b, self.today)} for b in self.d["compost"].values()]

    def a_finance(self, p):
        year = int(_n(p, "year") or self.today.year)
        s = W.finance_summary(self.d, year, self.today)
        by_cat: dict = {}
        for e in self.d["expenses"].values():
            by_cat[e["category"]] = round(by_cat.get(e["category"], 0) + e["amount"], 2)
        by_crop: dict = {}
        for _, v, cid in s["events"]:
            n = (K.crop(cid) or {"name": cid})["name"]
            by_crop[n] = round(by_crop.get(n, 0) + v, 2)
        pct = lambda v: None if v is None else round(v * 100)
        return {"total_invested_usd": round(s["total_cost"], 2), "purchases_usd": round(s["invested"], 2), "est_water_usd": round(s["water_cost"], 2),
                "harvest_value_usd": round(s["harvest_value"], 2), "net_usd": round(s["net"], 2), "lifetime_roi_pct": pct(s["roi"]),
                "projected_roi_pct": pct(s["projected_roi"]), "projected_remaining_value_usd": round(s["projected_value"], 2), "year": year,
                "year_amortized_cost_usd": round(s["year_cost"], 2), "year_harvest_value_usd": round(s["year_value"], 2), "year_roi_pct": pct(s["year_roi"]),
                "spend_by_category": by_cat, "value_by_crop": by_crop}

    def a_crop_values(self, p):
        ov = self.d["settings"].get("price_overrides", {})
        rows = sorted(((c, W.value_density(c, ov)) for c in K.crops()), key=lambda r: -r[1][1])[: int(_n(p, "limit") or 15)]
        return [{"crop": c["name"], "usd_per_sqft_month": round(v[1], 2), "usd_per_sqft_season": round(v[0], 2), "price_per_lb": W.price(c["id"], ov)} for c, v in rows]

    def a_moon(self, p):
        days = min(int(_n(p, "days") or 14), 60)
        return {"days": [{"date": m["date"].date().isoformat(), "phase": m["phase"], "sign": m["sign"], "fertility": m["fertility"],
                          "good_for": [A.ACTIVITIES[k][0] for k in A.ACTIVITIES if A.favorable(k, m)]} for m in A.moon_days(self.today, days)],
                "rules": {v[0]: v[1] for v in A.ACTIVITIES.values()}}

    def a_almanac(self, p):
        a = K.almanac()
        return {"last_spring_frost": K.md_text(a["last_spring_frost"]), "first_fall_frost": K.md_text(a["first_fall_frost"]), "station": a["station"],
                "forecast_periods": [{"from": f["start_date"].isoformat(), "to": f["end_date"].isoformat(), "summary": f["summary"], "source": f["source"]} for f in K.forecast_periods()],
                "monthly": [f"{m['month']}: {m['text']}" for m in a["monthly"]], "seasonal": a["seasonal"], "implications": a["implications"],
                "my_notes": self.d["settings"].get("almanac_notes", "")}

    def a_zones(self, p):
        return [self.zone_json(z) for z in sorted(self.d["zones"].values(), key=lambda z: z.get("sort_order", 0))]

    def a_setup_progress(self, p):
        return self.g.setup_steps()

    def a_profile(self, p):
        pr = dict(self.d["profile"])
        pr["favorites"] = [K.crop(c)["name"] for c in pr.get("favorite_crops", []) if K.crop(c)]
        pr["avoid"] = [K.crop(c)["name"] for c in pr.get("avoid_crops", []) if K.crop(c)]
        pr["water_rate_per_kgal"] = self.d["settings"].get("water_rate_per_kgal")
        return pr

    # --- writes ---
    def a_complete_action(self, p, done=True):
        aid = _s(p, "id", True)
        item = next((a for a in self.g.actions() if a["id"] == aid), None)
        if not item:
            raise APIError(f"No current action with id '{aid}'. Call 'actions' for ids.")
        if done:
            self.d["completions"][aid] = now_iso()
            eff = item.get("effect") or {}
            if "log_water" in eff and eff["log_water"]["inches"] > 0:
                self._add("water_logs", {"date": self.today.isoformat(), "inches": eff["log_water"]["inches"], "note": f"From the To-Do List ({aid})", "bed_id": eff["log_water"]["bed_id"]})
            # Ticking a feeding or a pest treatment writes it into the care log, once.
            note = f"From the To-Do List ({aid})"
            if "log_care" in eff and not any(e.get("note") == note for e in self.d["care_events"].values()):
                c = eff["log_care"]
                self._add("care_events", {"date": now_iso(), "kind": c["kind"], "note": note, "pest_id": c.get("pest_id"), "height_ft": None,
                                          "bed_id": c.get("bed_id"), "planting_id": c.get("planting_id"), "plant_id": c.get("plant_id"), "created": now_iso()})
        else:
            self.d["completions"].pop(aid, None)
            # Un-ticking takes that same care entry back out.
            note = f"From the To-Do List ({aid})"
            for k in [k for k, e in self.d["care_events"].items() if e.get("note") == note]:
                del self.d["care_events"][k]
        return {"ok": True, "action": item["title"], "done": done}

    def a_uncomplete_action(self, p):
        return self.a_complete_action(p, done=False)

    def _add(self, coll: str, rec: dict) -> dict:
        rec = {"id": new_id(), **rec, "updated": now_iso()}
        self.d[coll][rec["id"]] = rec
        return rec

    def a_log_water(self, p):
        b = self.bed(_s(p, "bed", True))
        inches = _n(p, "inches")
        if inches is None or not 0 < inches < 6:
            raise APIError("'inches' must be between 0 and 6")
        self._add("water_logs", {"date": _date(p, "date", self.today).isoformat(), "inches": inches, "note": _s(p, "note") or "Logged via Garden OS", "bed_id": b["id"]})
        return {"ok": True, "bed": b["name"], "inches": inches, "now": self.water_json(b)}

    def a_water_bed(self, p):
        raise APIError("water_bed runs inside Home Assistant only.")

    def a_log_rain(self, p):
        inches = _n(p, "inches")
        if inches is None or not 0 <= inches < 20:
            raise APIError("'inches' must be 0–20")
        d = _date(p, "date", self.today).isoformat()
        for k in [k for k, r in self.d["rain_readings"].items() if r["date"][:10] == d]:
            del self.d["rain_readings"][k]
        self._add("rain_readings", {"date": d, "inches": inches})
        return {"ok": True, "date": d, "inches": inches}

    def placement(self, loc: str, index: int) -> tuple[float, float, float]:
        pr, home = self.d["profile"], self.d["settings"]["home"]
        lat, lon = home["latitude"], home["longitude"]
        ne = pr.get("house_rotation_deg", 50)
        se, nw = (ne + 90) % 360, (ne + 270) % 360
        to_wall = pr.get("house_frontage_ft", 50) / 2
        w, depth = pr.get("side_yard_width_ft", 12), pr.get("house_depth_ft", 40)
        along = index * 10 - 10

        def side(dist, shift=0.0):
            a = A.offset(lat, lon, ne, dist)
            b = A.offset(a[0], a[1], se, along + shift)
            return b[0], b[1], se
        if loc == "sideWall":
            return side(to_wall + 2.5)
        if loc == "sideMiddle":
            return side(to_wall + w / 2)
        if loc == "sideFence":
            return side(to_wall + w - 3, -depth / 4)
        if loc == "sideSEEnd":
            return side(to_wall + w - 3, depth / 2 - 4 - along)
        if loc == "frontYard":
            a = A.offset(lat, lon, nw, depth / 2 + 12)
        else:
            a = A.offset(lat, lon, se, depth / 2 + 15 + (15 if loc == "other" else 0))
        b = A.offset(a[0], a[1], ne, along * 1.2)
        return b[0], b[1], ne

    def a_add_bed(self, p):
        name = _s(p, "name", True)
        if any(b["name"].lower() == name.lower() for b in self.d["beds"].values()):
            raise APIError(f"A bed named '{name}' already exists.")
        loc = _s(p, "location") or "backYard"
        loc = next((k for k, v in BED_LOCATIONS.items() if k.lower() == loc.lower() or loc.lower() in v[0].lower()), "backYard")
        idx = sum(1 for b in self.d["beds"].values() if BED_LOCATIONS[loc][0] in b.get("notes", ""))
        lat, lon, rot = self.placement(loc, idx)
        raised = _b(p, "raised")
        raised = True if raised is None else raised
        soils = list(self.d["soils"].values())
        soil = next((s for s in soils if s.get("source") == "raisedBedMix"), None) if raised else None
        soil = soil or next((s for s in soils if s.get("source") == "native"), None)
        zname = BED_LOCATIONS[loc][1]
        zone = next((z for z in self.d["zones"].values() if z["name"] == zname), None) if zname else None
        b = self._add("beds", {"name": name, "latitude": lat, "longitude": lon, "width_ft": _n(p, "width_ft") or 4, "length_ft": _n(p, "length_ft") or 8,
                               "rotation_deg": rot, "is_raised": raised, "notes": f"Added via Garden OS ({BED_LOCATIONS[loc][0]}). Adjust position on the Sun Map.",
                               "created": now_iso(), "soil_id": soil["id"] if soil else None, "zone_id": zone["id"] if zone else None})
        return {"ok": True, "bed": self.bed_json(b)}

    def a_update_bed(self, p):
        b = self.bed(_s(p, "bed", True))
        if _s(p, "soil"):
            b["soil_id"] = _match(list(self.d["soils"].values()), _s(p, "soil"), lambda s: [s["name"]], "soil profile")["id"]
        if _s(p, "zone"):
            b["zone_id"] = None if _s(p, "zone").lower() == "none" else _match(list(self.d["zones"].values()), _s(p, "zone"), lambda z: [z["name"]], "sun zone")["id"]
        for k in ("width_ft", "length_ft", "application_rate_in_per_hr"):
            if _n(p, k) is not None:
                b[k] = _n(p, k)
        if _b(p, "raised") is not None:
            b["is_raised"] = _b(p, "raised")
        if _s(p, "notes") is not None:
            b["notes"] = _s(p, "notes")
        if _s(p, "water_switch") is not None:
            ws = _s(p, "water_switch")
            if ws.lower() == "none":
                b["water_switch"] = None
            elif ws.split(".")[0] not in ("switch", "valve"):
                raise APIError("water_switch must be a switch.* or valve.* entity id")
            else:
                b["water_switch"] = ws
        b["updated"] = now_iso()
        return {"ok": True, "bed": self.bed_json(b)}

    def a_delete_bed(self, p):
        b = self.bed(_s(p, "bed", True))
        if _b(p, "confirm") is not True:
            raise APIError("Not deleted. Pass confirm=true after the user agrees.")
        pids = [k for k, x in self.d["plantings"].items() if x.get("bed_id") == b["id"]]
        for k in pids:
            del self.d["plantings"][k]
        for coll, key in (("harvests", "planting_id"), ("water_logs", "bed_id")):
            for k in [k for k, x in self.d[coll].items() if x.get(key) in (pids if key == "planting_id" else [b["id"]])]:
                del self.d[coll][k]
        for k in [k for k, x in self.d["care_events"].items() if x.get("bed_id") == b["id"] or x.get("planting_id") in pids]:
            del self.d["care_events"][k]
        del self.d["beds"][b["id"]]
        return {"ok": True, "deleted": b["name"]}

    # --- plants outside beds, the care log, water lines ---
    def yard_plant(self, q: str) -> dict:
        plants = [p for p in self.d["yard_plants"].values() if p.get("is_active", True)]
        if not plants:
            raise APIError("No trees or shrubs are on record yet. Mark them in the 3D Yard on the Mac (Mark a Plant).")
        return _match(plants, q, lambda p: [p["name"], PL.plant_display(p)] + ([p["catalog_name"]] if p.get("catalog_name") else []), "plant")

    def plant_json(self, p):
        f = PL.plant_feeding(p)
        return {"name": PL.plant_display(p), "id": p["id"], "what": p.get("catalog_name") or None, "kind": p.get("kind"),
                "height_ft": p.get("height_ft"), "spread_ft": p.get("spread_ft"),
                "planted": p.get("planted") or "Already here when Garden OS started", "active": p.get("is_active", True),
                "feeding_months": [K.MONTH_ABBR[m] for m in f[0]] if f else [], "feed_with": f[1] if f else "Needs no feeding",
                "water_switch": p.get("water_switch"), "notes": p.get("notes", "")}

    def a_yard_plants(self, p):
        return [self.plant_json(x) for x in sorted(self.d["yard_plants"].values(), key=lambda x: x["name"])]

    def a_water_lines(self, p):
        out = []
        for l in sorted(self.d["water_lines"].values(), key=lambda l: l.get("name", "")):
            valve = l.get("valve_entity") or None
            out.append({"name": l.get("name"), "kind": l.get("kind"), "valve": valve, "inches_per_hour": l.get("rate_in_per_hr"),
                        "beds": [b["name"] for b in self.g.beds() if valve and b.get("water_switch") == valve],
                        "plants": [PL.plant_display(x) for x in self.d["yard_plants"].values() if valve and x.get("water_switch") == valve and x.get("is_active", True)]})
        return out

    def care_json(self, e):
        pest = K.pest(e.get("pest_id") or "")
        return {"date": PL.care_when(e).date().isoformat(), "kind": e.get("kind"), "about": self.g.care_target(e)[0],
                "summary": self.g.care_summary(e), "pest": pest["name"] if pest else None}

    def a_care_log(self, p):
        events = sorted(self.d["care_events"].values(), key=PL.care_when, reverse=True)
        return {"entries": [self.care_json(e) for e in events[: int(_n(p, "limit") or 30)]]}

    def a_log_care(self, p):
        kind = (_s(p, "kind") or "note").lower()
        if kind not in CARE_KINDS:
            raise APIError(f"'kind' must be one of {', '.join(CARE_KINDS)}")
        bed = planting = plant = None
        if _s(p, "plant"):
            plant = self.yard_plant(_s(p, "plant"))
        elif _s(p, "bed"):
            bed = self.bed(_s(p, "bed"))
            if _s(p, "crop"):
                planting = self.planting(_s(p, "crop"), _s(p, "bed"))
        elif _s(p, "crop"):
            planting = self.planting(_s(p, "crop"), None)
            bed = self.d["beds"].get(planting.get("bed_id") or "")
        else:
            raise APIError("Say what it's about: 'bed' (with an optional 'crop'), 'crop', or 'plant'")
        pest = _match(K.pests(), _s(p, "pest"), lambda x: [x["name"], x["id"]], "pest") if _s(p, "pest") else None
        if kind == "pest" and not pest:
            raise APIError("A pest report needs 'pest' (a name from the pest list)")
        when = _date(p, "date", self.today)
        stamp = now_iso() if when == self.today else datetime(when.year, when.month, when.day, 12, tzinfo=A.TZ).astimezone(timezone.utc).isoformat(timespec="seconds")
        height = _n(p, "height_ft")
        e = self._add("care_events", {"date": stamp, "kind": kind, "note": _s(p, "note") or "", "pest_id": pest["id"] if pest else None,
                                      "height_ft": height, "bed_id": bed["id"] if bed else None, "planting_id": planting["id"] if planting else None,
                                      "plant_id": plant["id"] if plant else None, "created": now_iso()})
        if plant and kind == "growth" and height and height > 0:
            plant["height_ft"] = height
            plant["updated"] = now_iso()
        out = {"ok": True, "logged": self.g.care_summary(e), "about": self.g.care_target(e)[0], "date": when.isoformat()}
        if pest and kind == "pest":
            out["advice"] = {"signs": pest["signs"], "do_first": pest["mechanical"], "helpers": pest["biological"],
                             "if_needed": [f"{s['product']}: {s['note']}" for s in pest["organic"]],
                             "next": "A to-do to deal with it is on the list now, and a reminder to check again follows the treatment."}
        return out

    def a_add_planting(self, p):
        c, b = find_crop(_s(p, "crop", True)), self.bed(_s(p, "bed", True))
        when = _date(p, "date", self.today)
        pl = self._add("plantings", {"crop_id": c["id"], "variety": _s(p, "variety") or "", "date_planted": when.isoformat(), "quantity": int(_n(p, "quantity") or 1),
                                     "is_active": True, "harvest_ended": None, "yield_lbs": 0.0, "notes": "", "bed_id": b["id"]})
        notes = []
        used = _n(p, "seed_used")
        if used:
            lots = sorted([s for s in self.d["seeds"].values() if s["crop_id"] == c["id"] and s.get("quantity", 0) > 0], key=lambda s: s["packed_for_year"])
            lot = next((s for s in lots if not pl["variety"] or s.get("variety", "").lower() == pl["variety"].lower()), lots[0] if lots else None)
            if lot:
                lot["quantity"] = max(0, lot["quantity"] - used)
                lot["updated"] = now_iso()
                pl["variety"] = pl["variety"] or lot.get("variety", "")
                notes.append(f"Deducted {used:g} {lot.get('unit', 'packets')} from {lot.get('variety') or c['name']} ({lot['packed_for_year']}); {lot['quantity']:g} left.")
        if not K.is_plantable(c, when.month):
            notes.append(f"Note: outside the Central FL window ({K.month_ranges_text(c['plant_months'])}).")
        return {"ok": True, "planting": self.planting_json(pl), "notes": notes}

    def a_log_harvest(self, p):
        pl = self.planting(_s(p, "crop", True), _s(p, "bed"))
        lbs = _n(p, "lbs")
        if lbs is None or not 0 < lbs < 500:
            raise APIError("'lbs' must be between 0 and 500")
        pl["yield_lbs"] = pl.get("yield_lbs", 0) + lbs
        pl["updated"] = now_iso()
        self._add("harvests", {"date": _date(p, "date", self.today).isoformat(), "lbs": lbs, "planting_id": pl["id"]})
        return {"ok": True, "logged_lbs": lbs, "value_usd": round(lbs * W.price(pl["crop_id"], self.d["settings"].get("price_overrides", {})), 2), "planting": self.planting_json(pl)}

    def a_end_planting(self, p):
        pl = self.planting(_s(p, "crop", True), _s(p, "bed"))
        pl.update(is_active=False, harvest_ended=self.today.isoformat(), updated=now_iso())
        return {"ok": True, "planting": self.planting_json(pl)}

    def a_add_seed(self, p):
        q = _s(p, "crop", True)
        try:
            c = find_crop(q)
        except APIError:
            c = None
        s = self._add("seeds", {"crop_id": c["id"] if c else "custom", "custom_name": "" if c else q, "variety": _s(p, "variety") or "",
                                "quantity": _n(p, "quantity") or 1, "unit": _s(p, "unit") or "packets", "packed_for_year": int(_n(p, "year") or self.today.year),
                                "source": _s(p, "source") or "", "storage_location": _s(p, "storage") or "", "germ_test_percent": None,
                                "is_open_pollinated": False, "saved_myself": False, "notes": _s(p, "notes") or "", "date_added": now_iso()})
        return {"ok": True, "seed": self.seed_json(s)}

    def a_update_seed(self, p):
        c = find_crop(_s(p, "crop", True))
        lots = [s for s in self.d["seeds"].values() if s["crop_id"] == c["id"]]
        if _s(p, "variety"):
            lots = [s for s in lots if _s(p, "variety").lower() in s.get("variety", "").lower()]
        if len(lots) != 1:
            raise APIError(f"No {c['name']} seed in the vault." if not lots else f"Several {c['name']} lots: " + ", ".join(f"{s.get('variety')} {s['packed_for_year']}" for s in lots) + ". Give 'variety'.")
        s = lots[0]
        if _n(p, "quantity") is not None:
            s["quantity"] = _n(p, "quantity")
        if _n(p, "germ_test_percent") is not None:
            s["germ_test_percent"] = _n(p, "germ_test_percent")
        s["updated"] = now_iso()
        return {"ok": True, "seed": self.seed_json(s)}

    def a_update_soil(self, p):
        name = _s(p, "name", True)
        s = next((x for x in self.d["soils"].values() if name.lower() in x["name"].lower()), None)
        if not s:
            s = self._add("soils", {"name": name, "source": _s(p, "source") or "native", "supplier": "", "date_added": now_iso(), "volume_cu_yd": 0,
                                    "sand_pct": 94, "silt_pct": 3, "clay_pct": 3, "organic_matter_pct": 1.0, "ph": 6.0, "lab_tested": False, "notes": ""})
        for k, f in (("ph", "ph"), ("organic_matter_pct", "organic_matter_pct"), ("sand_pct", "sand_pct"), ("silt_pct", "silt_pct"), ("clay_pct", "clay_pct"),
                     ("n_ppm", "nitrogen_ppm"), ("p_ppm", "phosphorus_ppm"), ("k_ppm", "potassium_ppm")):
            if _n(p, k) is not None:
                s[f] = _n(p, k)
        if _b(p, "lab_tested") is not None:
            s["lab_tested"] = _b(p, "lab_tested")
        s["updated"] = now_iso()
        return {"ok": True, "soil": self.soil_json(s)}

    def a_update_compost(self, p):
        name = _s(p, "name", True)
        b = next((x for x in self.d["compost"].values() if x["name"].lower() == name.lower()), None)
        if not b:
            b = self._add("compost", {"name": name, "method": "hotPile", "status": "building", "start_date": self.today.isoformat(), "last_turned": None,
                                      "greens_parts": 1, "browns_parts": 2, "ingredients": "", "last_temp_f": None, "moisture": "Wrung-out sponge", "volume_cu_ft": 27, "notes": ""})
        if _b(p, "turned"):
            b["last_turned"] = self.today.isoformat()
        if _n(p, "temp_f") is not None:
            b["last_temp_f"] = _n(p, "temp_f")
        if _s(p, "status") and _s(p, "status").lower() in ("building", "active", "curing", "finished", "used"):
            b["status"] = _s(p, "status").lower()
        for k in ("greens_parts", "browns_parts"):
            if _n(p, k) is not None:
                b[k] = _n(p, k)
        if _s(p, "ingredients"):
            b["ingredients"] = _s(p, "ingredients")
        b["updated"] = now_iso()
        return {"ok": True, "compost": self.a_compost({})}

    def a_add_expense(self, p):
        amt = _n(p, "amount")
        if not amt or amt <= 0:
            raise APIError("'amount' must be > 0")
        cat = (_s(p, "category") or "other")
        cat = next((k for k in EXPENSE_CATEGORIES if k.lower() == cat.lower() or cat.lower() in k.lower()), "other")
        e = self._add("expenses", {"date": _date(p, "date", self.today).isoformat(), "category": cat, "item": _s(p, "item") or cat, "vendor": _s(p, "vendor") or "",
                                   "amount": amt, "lifespan_years": max(1, int(_n(p, "lifespan_years") or EXPENSE_CATEGORIES[cat])), "notes": "Logged via Garden OS"})
        return {"ok": True, "expense": e}

    def a_add_almanac_note(self, p):
        t = _s(p, "text", True)
        old = self.d["settings"].get("almanac_notes", "")
        self.d["settings"]["almanac_notes"] = (old + "\n\n" if old else "") + f"[{self.today:%b %d, %Y}] {t}"
        return {"ok": True}

    def a_update_zone(self, p):
        z = _match(list(self.d["zones"].values()), _s(p, "zone", True), lambda z: [z["name"], f"{z['area']} {z['name']}"], "sun zone")
        if _n(p, "max_plant_height_ft") is not None:
            z["max_plant_height_ft"] = _n(p, "max_plant_height_ft") or None
        m = _n(p, "month")
        if m and 1 <= int(m) <= 12:
            m = int(m)
            hrs, win = list(z.get("monthly_hours", [-1] * 12)), list(z.get("sun_windows", [""] * 12))
            if _n(p, "hours") is not None:
                hrs[m - 1] = _n(p, "hours")
            if _s(p, "window") is not None:
                win[m - 1] = _s(p, "window")
            z["monthly_hours"], z["sun_windows"] = hrs, win
            if _b(p, "measured") is not False:
                z["measured_months"] = sorted(set(z.get("measured_months", [])) | {m})
        if _s(p, "power_sensor") is not None:
            ps = _s(p, "power_sensor")
            sensors = self.d["settings"].setdefault("zone_sensors", {})
            if ps.lower() == "none":
                sensors.pop(z["id"], None)
            else:
                sensors[z["id"]] = ps
        z["updated"] = now_iso()
        return {"ok": True, "zone": self.zone_json(z)}

    def a_update_profile(self, p):
        pr = self.d["profile"]
        if _s(p, "irrigation"):
            if _s(p, "irrigation") not in W.EFFICIENCY:
                raise APIError("irrigation: hand|drip|soaker|sprinkler")
            pr["irrigation"] = _s(p, "irrigation"); pr["water_questions_answered"] = True
        if _b(p, "mulched") is not None:
            pr["mulched"] = _b(p, "mulched"); pr["water_questions_answered"] = True
        if _s(p, "goal"):
            if _s(p, "goal") not in ("maxValue", "maxPounds", "favorites", "balanced"):
                raise APIError("goal: maxValue|maxPounds|favorites|balanced")
            pr["goal"] = _s(p, "goal"); pr["goals_answered"] = True
        if _s(p, "favorites") is not None:
            pr["favorite_crops"] = [find_crop(x)["id"] for x in _s(p, "favorites").split(",") if x.strip()]; pr["goals_answered"] = True
        if _s(p, "avoid") is not None:
            pr["avoid_crops"] = [find_crop(x)["id"] for x in _s(p, "avoid").split(",") if x.strip()]
        if _n(p, "panel_lower_edge_ft") is not None:
            h = _n(p, "panel_lower_edge_ft")
            pr["panel_lower_edge_ft"], pr["panel_height_unknown"] = h, False
            for z in self.d["zones"].values():
                if z.get("panel_shade_risk"):
                    z["max_plant_height_ft"] = h
        return {"ok": True, "profile": self.a_profile({})}
