"""Recommendations, bed ranking, the ordered action plan, setup progress and crop guides.

`Garden` wraps one snapshot of the data store plus weather, so every calculation sees consistent inputs.
Ported from the Swift RecommendationEngine / ActionPlanner / SetupProgress / Education.
"""
from __future__ import annotations

from datetime import date, datetime, timedelta

from . import astro as A
from . import knowledge as K
from . import water as W

PHASES = [
    ("today", "Do today", "Time-critical. Skipping these costs plants or yield today."),
    ("foundation", "Set up the foundation", "In dependency order. Each step makes the advice after it more accurate."),
    ("plant", "Plant in this window", "Ordered by how soon the window closes and whether you already have seed."),
    ("upkeep", "This week's upkeep", "Recurring care that keeps plants producing at full output."),
    ("ahead", "Plan ahead", "Prepare now so the next window doesn't slip by."),
]
HEAVY_FEEDERS = {"corn", "broccoli", "cabbage", "cauliflower", "tomato", "pepper", "eggplant", "collards", "kale", "squash", "cucumber"}
SUCCESSION = {"radish", "lettuce", "mustard", "cilantro", "snapbean", "greenonion", "turnip"}


def viability(seed: dict, today: date) -> tuple[str, float]:
    if seed.get("germ_test_percent") is not None:
        g = seed["germ_test_percent"] / 100
    else:
        c = K.crop(seed["crop_id"])
        life = c["seed_longevity"] if c else 3
        over = max(0, today.year - seed["packed_for_year"]) - life
        g = 0.9 if over <= 0 else max(0.05, 0.9 - 0.2 * over)
    label = "Good" if g >= 0.75 else "Declining" if g >= 0.5 else "Test first" if g >= 0.25 else "Likely poor"
    return label, g


def crop_feeding(c: dict) -> tuple[int, int, str] | None:
    """(days until the first feed, days between feeds, what to use) for a crop in Florida sand. None = needs none."""
    fam = c.get("family", "")
    if fam.startswith("Legume"):
        return None  # beans and peas feed themselves
    if c["id"] in HEAVY_FEEDERS:
        return (21, 28, "Heavy feeder in sandy soil: scratch a band of balanced organic fertilizer (5-5-5 or so, about 1 cup per 10 ft of row) "
                        "or blood or feather meal beside the plants, then water it in.")
    if fam.startswith(("Carrot family", "Beet/spinach", "Allium", "Brassica")):
        return (28, 35, "A light side-dressing of balanced organic fertilizer (about ½ cup per 10 ft of row), watered in.")
    if fam.startswith(("Mint", "Aster", "Other")):
        return (35, 60, "Herbs and flowers want little: a handful of compost or a weak fish-emulsion drink is plenty.")
    return (28, 42, "A light side-dressing of balanced organic fertilizer, watered in.")


def plant_feeding(p: dict) -> tuple[list[int], str] | None:
    """(feeding months, what to use) for a tree or shrub. None = leave it alone."""
    group = p.get("group") or ""
    if p.get("catalog_id", "other") == "other" or not group:
        return ([3, 6, 9], "a slow-release shrub and tree fertilizer, spread to the drip line and watered in")
    if group == "Citrus":
        return ([2, 5, 8], "citrus fertilizer (8-3-9 with minors), about 1 lb per inch of trunk width, spread from a foot off the trunk out to the drip line and watered in")
    if group == "Other fruit":
        return ([2, 6, 10], "a fruit-tree fertilizer with minors, spread to the drip line and watered in")
    if group == "Berries & vines":
        if p.get("catalog_id") == "blueberry":
            return ([2, 4, 6, 8], "an acid (azalea and camellia) fertilizer, a small handful at a time; blueberries burn easily")
        return ([3, 6], "a balanced organic fertilizer along the row, watered in")
    if group == "Palms":
        return ([3, 6, 9, 11], "palm fertilizer (8-2-12 with magnesium and manganese) under the whole canopy; it stops the frizzled yellow fronds")
    if group in ("Hedges & shrubs", "Flowering shrubs"):
        return ([3, 6, 9], "a slow-release shrub fertilizer along the planting, watered in")
    if group == "Tropical foliage":
        return ([3, 6, 9], "a slow-release palm or tropical fertilizer (8-2-12 with magnesium), a light handful around each clump, watered in")
    if group == "Ferns":
        return ([4, 8], "a light sprinkle of slow-release fertilizer or a weak fish-emulsion drink; ferns burn easily")
    if group == "Ground covers & grasses":
        return ([3, 9], "a light sprinkle of slow-release fertilizer over the planting, watered in")
    if group == "Succulents & cycads":
        if p.get("kind") in ("groundcover", "shrub"):
            return ([4], "a light sprinkle of slow-release fertilizer once a year; too much makes it soft and floppy")
        return ([3, 6, 9], "palm fertilizer (8-2-12 with magnesium and manganese), a light handful, watered in")
    if group == "Shade trees":
        return ([3], "a slow-release tree fertilizer while it's young; established shade trees need none")
    return None


def plant_display(p: dict) -> str:
    return f"{p['name']} ({p['variety']})" if p.get("variety") else p["name"]


def care_when(e: dict) -> datetime:
    """When a care entry happened, as a time in the garden's time zone."""
    s = e.get("date") or ""
    try:
        t = datetime.fromisoformat(s.replace("Z", "+00:00"))
    except ValueError:
        t = datetime(1970, 1, 1)
    if t.tzinfo is None:
        t = t.replace(tzinfo=A.TZ)
    return t.astimezone(A.TZ)


def days_ago(d: date, today: date) -> str:
    n = (today - d).days
    return "today" if n <= 0 else "yesterday" if n == 1 else f"{n} days ago"


SOWING = {"Good": "Sow at the normal rate.", "Declining": "Sow 1.5–2× thicker and thin later. Use these first.",
          "Test first": "Do a paper-towel test with 10 seeds before relying on them.",
          "Likely poor": "Likely mostly dead. Test it, and order fresh seed as a backup."}


class Garden:
    def __init__(self, data: dict, weather: list[dict], today: date):
        self.d = data
        self.weather = weather
        self.today = today
        home = data["settings"]["home"]
        self.frame = A.LocalFrame(home["latitude"], home["longitude"])
        self.casters = [A.Caster.from_obstruction(o, self.frame) for o in data["obstructions"].values() if o.get("kind") not in ("boundary", "habitat")]
        self.casters += [A.Caster.from_plant(p, self.frame) for p in data.get("yard_plants", {}).values() if p.get("is_active", True)]
        self.profile = data["profile"]
        self._model_cache: dict = {}

    # --- lookups ---
    def beds(self) -> list[dict]:
        return sorted(self.d["beds"].values(), key=lambda b: b["name"])

    def plantings_in(self, bed_id: str) -> list[dict]:
        return [p for p in self.d["plantings"].values() if p.get("bed_id") == bed_id]

    def active_plantings(self) -> list[dict]:
        return [p for p in self.d["plantings"].values() if p.get("is_active", True)]

    def zone(self, bed: dict) -> dict | None:
        return self.d["zones"].get(bed.get("zone_id") or "")

    def soil(self, bed: dict) -> dict | None:
        return self.d["soils"].get(bed.get("soil_id") or "")

    def gauge(self) -> dict[date, float]:
        return {W._d(r["date"]): r["inches"] for r in self.d["rain_readings"].values()}

    def forecast(self) -> list[dict]:
        return [w for w in self.weather if w["date"] > self.today]

    def past(self) -> list[dict]:
        return [w for w in self.weather if w["date"] <= self.today]

    # --- sun ---
    @staticmethod
    def zone_hours(z: dict | None, month: int) -> float | None:
        if not z:
            return None
        h = z.get("monthly_hours", [])
        v = h[month - 1] if len(h) >= month else -1
        return None if v is None or v < 0 else v

    @staticmethod
    def zone_window(z: dict | None, month: int) -> str | None:
        if not z:
            return None
        w = z.get("sun_windows", [])
        return (w[month - 1] or None) if len(w) >= month else None

    def model_hours(self, bed: dict, month: int) -> float:
        key = (bed["id"], bed["latitude"], bed["longitude"], bed["width_ft"], bed["length_ft"], bed.get("rotation_deg", 0), month, len(self.casters))
        if key not in self._model_cache:
            self._model_cache[key] = A.bed_model_hours(bed, month, self.frame, self.casters, self.today.year)
        return self._model_cache[key]

    def bed_hours(self, bed: dict, month: int) -> tuple[float, bool]:
        z = self.zone_hours(self.zone(bed), month)
        return (z, True) if z is not None else (self.model_hours(bed, month), False)

    def effective_sun(self, c: dict, bed: dict, plant_month: int) -> dict:
        vals, measured = [], False
        for m in K.growth_months(c, plant_month):
            h, meas = self.bed_hours(bed, m)
            measured |= meas
            vals.append((m, h))
        low = min(vals, key=lambda v: v[1])
        return {"average": sum(v for _, v in vals) / len(vals), "lowest": low[1], "lowest_month": low[0],
                "measured": measured, "window": self.zone_window(self.zone(bed), plant_month)}

    # --- water ---
    def water_status(self, bed: dict) -> dict:
        logs = [l for l in self.d["water_logs"].values() if l.get("bed_id") == bed["id"]]
        return W.water_status(bed, self.plantings_in(bed["id"]), self.soil(bed), self.weather, self.gauge(), logs, self.profile, self.today)

    # --- ranking ---
    def rank_beds(self, c: dict, month: int) -> list[dict]:
        out = []
        for bed in self.beds():
            eff = self.effective_sun(c, bed, month)
            sun, score, why = eff["average"], 0.0, []
            tag = "measured" if eff["measured"] else "estimated"
            if sun >= c["ideal_sun_hours"]:
                score += 5; why.append(f"{sun:.1f} h sun, {tag} (ideal ≥ {c['ideal_sun_hours']:.0f} h)")
            elif sun >= c["min_sun_hours"]:
                score += 3.5; why.append(f"{sun:.1f} h sun, {tag} (meets the {c['min_sun_hours']:.0f} h minimum)")
            else:
                score -= 3 * (c["min_sun_hours"] - sun); why.append(f"Only {sun:.1f} h sun, {tag} (needs {c['min_sun_hours']:.0f} h)")
            if eff["lowest"] < c["min_sun_hours"] <= sun:
                score -= 1; why.append(f"Dips to {eff['lowest']:.1f} h in {K.MONTH_ABBR[eff['lowest_month']]}")
            if eff["window"]:
                why.append(f"Sun {eff['window']}")
            z = self.zone(bed)
            if z and z.get("panel_shade_risk"):
                h = c["mature_height_ft"]
                lim = z.get("max_plant_height_ft")
                if lim:
                    if h > lim:
                        score -= 4; why.append(f"Grows ~{h:.1f} ft, which would shade the panels (limit {lim:.1f} ft)")
                elif h >= 3:
                    score -= 1; why.append(f"Grows ~{h:.1f} ft. Check panel clearance")
            if c["season"] == "Cool season" and month in (2, 3, 9) and sun > c["ideal_sun_hours"] + 2:
                score -= 1; why.append("Hot spot. Expect early bolting this late in the season")
            s = self.soil(bed)
            if s:
                if c["ph"][0] <= s["ph"] <= c["ph"][1]:
                    score += 2; why.append(f"pH {s['ph']:.1f} fits")
                else:
                    score -= 1.5; why.append(f"pH {s['ph']:.1f} is outside {c['ph'][0]:.1f}–{c['ph'][1]:.1f}")
                if s["organic_matter_pct"] >= 4:
                    score += 1
            recent = [K.crop(p["crop_id"]) for p in sorted(self.plantings_in(bed["id"]), key=lambda p: p["date_planted"], reverse=True)[:3]]
            recent = [r for r in recent if r]
            if any(r["family"] == c["family"] for r in recent):
                score -= 2; why.append(f"Rotate: {c['family'].split(' (')[0]} grew here recently")
            elif any("Legume" in r["family"] for r in recent) and "Legume" not in c["family"]:
                score += 1; why.append("Follows legumes (bonus nitrogen)")
            used = sum(p.get("quantity", 1) * ((K.crop(p["crop_id"]) or {"spacing_in": 12})["spacing_in"] / 12) ** 2
                       for p in self.plantings_in(bed["id"]) if p.get("is_active", True))
            free = W.bed_area(bed) - used
            if free <= 0:
                score -= 4; why.append("Bed is full")
            else:
                why.append(f"{int(free)} sq ft free")
            out.append({"bed": bed["name"], "bed_id": bed["id"], "sun_hours": round(sun, 1), "score": round(score, 1), "why": why})
        return sorted(out, key=lambda b: -b["score"])

    def cautions(self, c: dict, when: date) -> list[str]:
        out = []
        nxt = self.forecast()[:7]
        lows = [w["low_f"] for w in nxt]
        highs = [w["high_f"] for w in nxt]
        if c["frost_tender"] and lows and min(lows) <= 38:
            out.append(f"Forecast low {min(lows):.0f}°F. Wait, or be ready with frost cloth.")
        if c["season"] == "Cool season" and highs and max(highs) >= 88:
            out.append(f"Highs near {max(highs):.0f}°F slow germination and cause bolting. Shade-cloth the seedbed.")
        for f in K.forecast_periods():
            if f["end_date"] >= when and f["start_date"] <= when + timedelta(days=14):
                if f["cold"] and c["frost_tender"]:
                    out.append(f"Almanac: {f['summary']} ({f['start_date']:%b} {f['start_date'].day}–{f['end_date']:%b} {f['end_date'].day})")
                if f["wet"] and any(x in c["family"] for x in ("Cucurbit", "Nightshade")):
                    out.append(f"Almanac wet spell {f['start_date']:%b} {f['start_date'].day}. Use preventive fungicide and good airflow.")
        lf = K.almanac()["last_spring_frost"]
        if c["frost_tender"] and when < date(when.year, lf["month"], lf["day"]):
            out.append(f"Before the Almanac's average last frost ({K.md_text(lf)}). Protect early plantings.")
        return list(dict.fromkeys(out))

    def recommendations(self, when: date | None = None, horizon: int = 21) -> list[dict]:
        when = when or self.today
        month = when.month
        seeds = list(self.d["seeds"].values())
        out = []
        for c in K.crops():
            if c["id"] in self.profile.get("avoid_crops", []):
                continue
            uf = K.is_plantable(c, month)
            w = K.spring_windows(c["id"]) or {}
            allw = [(lbl, w[k]) for lbl, k in (("Start indoors", "start_indoors"), ("Transplant", "transplant"), ("Direct sow", "direct_sow")) if w.get(k)]
            in_now = next(((l, x) for l, x in allw if K.window_contains(x, when)), None)
            ups = [(l, x, K.window_next_start(x, when)) for l, x in allw if not K.window_contains(x, when)]
            ups = [u for u in ups if u[2] <= when + timedelta(days=horizon)]
            upcoming = min(ups, key=lambda u: u[2]) if ups else None
            if not (uf or in_now or upcoming):
                continue
            my = sorted([s for s in seeds if s["crop_id"] == c["id"] and s.get("quantity", 0) > 0], key=lambda s: s["packed_for_year"])
            beds = self.rank_beds(c, month)[:3]
            rec = {
                "crop": c["name"], "crop_id": c["id"], "method": c["method"], "uf_ifas_window": uf,
                "almanac": " · ".join(f"{l}: {K.window_text(x)}" for l, x in allw) or None,
                "almanac_open_action": in_now[0] if in_now else None,
                "almanac_now_or_next": (f"{upcoming[0]} window opens {upcoming[2]:%b} {upcoming[2].day}" if upcoming
                                        else f"Now: {in_now[0].lower()} ({K.window_text(in_now[1])})" if in_now else None),
                "plant_out_now": uf or (in_now is not None and in_now[0] != "Start indoors"),
                "moon_dates": [A.fmt_range(r) for r in A.favorable_ranges(c["moon_group"], when, 45)[:3]],
                "seeds_on_hand": [f"{s.get('variety') or c['name']} ({s['packed_for_year']}, {viability(s, self.today)[0]})" for s in my],
                "seed_lots": my, "best_beds": beds, "cautions": self.cautions(c, when), "tip": c["tip"],
            }
            p = (2 if uf else 0) + (1.5 if in_now else 0) + (2 if my else 0)
            if my and viability(my[0], self.today)[0] == "Declining":
                p += 0.5
            if beds:
                p += beds[0]["score"] / 10
            if c["id"] in self.profile.get("favorite_crops", []):
                p += 4 if self.profile.get("goal") == "favorites" else 2
            goal = self.profile.get("goal", "balanced")
            if goal == "maxValue":
                p += min(W.value_density(c, self.d["settings"].get("price_overrides", {}))[1] / 2, 3)
            elif goal == "maxPounds":
                sp = max(c["spacing_in"] / 12, 0.33)
                p += min(c["yield_per_plant_lbs"] / (sp * sp) / 2, 3)
            rec["priority"] = round(p, 2)
            out.append(rec)
        return sorted(out, key=lambda r: -r["priority"])

    # --- setup progress ---
    def setup_steps(self) -> list[dict]:
        pr, d = self.profile, self.d
        trees = [o for o in d["obstructions"].values() if o.get("kind") not in ("building", "fence", "solarPanel", "boundary", "habitat")]
        panel_zones = [z for z in d["zones"].values() if z.get("panel_shade_risk")]
        return [
            {"step": "Confirm your garden location", "done": pr.get("location_confirmed", False)},
            {"step": "House & fence dimensions", "done": pr.get("house_traced", False) or any(o.get("kind") == "building" for o in d["obstructions"].values())},
            {"step": "Solar panels & measured sun", "done": pr.get("panel_lower_edge_ft") is not None or pr.get("panel_height_unknown", False) or all(z.get("max_plant_height_ft") for z in panel_zones)},
            {"step": "Your beds", "done": bool(d["beds"])},
            {"step": "Your soil", "done": pr.get("soil_answered", False) or any(s.get("lab_tested") for s in d["soils"].values())},
            {"step": "How you water", "done": pr.get("water_questions_answered", False)},
            {"step": "Seeds you have", "done": pr.get("seeds_answered", False) or bool(d["seeds"])},
            {"step": "Your goals & favorite crops", "done": pr.get("goals_answered", False)},
            {"step": "What you've spent so far", "done": pr.get("spending_answered", False) or bool(d["expenses"])},
            {"step": "Trace trees on the Sun Map", "done": bool(trees)},
            {"step": "Connect Claude on your phone", "done": pr.get("claude_answered", False)},
        ]

    # --- action plan ---
    def actions(self) -> list[dict]:
        t = self.today
        day, week, month = t.isoformat(), f"{t.isocalendar().year}-W{t.isocalendar().week:02d}", f"{t:%Y-%m}"
        out: list[dict] = []
        add = lambda key, phase, title, detail, due=None, effect=None: out.append(
            {"id": key, "phase": phase, "title": title, "detail": detail, "due": due, "effect": effect})
        active = self.active_plantings()
        # Today
        fc3 = self.forecast()[:3]
        if fc3 and active:
            cold = min(fc3, key=lambda w: w["low_f"])
            if cold["low_f"] <= 36:
                tender = sorted({K.crop(p["crop_id"])["name"] for p in active if K.crop(p["crop_id"]) and K.crop(p["crop_id"])["frost_tender"]})
                add(f"frost-{cold['date']}", "today", f"Protect plants before {cold['date']:%A} night (low {cold['low_f']:.0f}°F)",
                    f"Water beds during the day, then cover {', '.join(tender) or 'tender plants'} with frost cloth to the ground by sunset.", "Before sunset")
        for bed in self.beds():
            s = self.water_status(bed)
            if s["action"] == "waterNow":
                add(f"water-{bed['name']}-{day}", "today", f"Water {bed['name']}: about {s['apply_in']:.2f}\" ({s['gallons']} gal)",
                    f"The soil is {100 - s['soil_water_pct']:.0f}% depleted for {', '.join(s['crops'])}. Water at the base before 10 a.m. Checking this off logs the watering.",
                    "Before 10 a.m.", {"log_water": {"bed_id": bed["id"], "inches": round(s["apply_in"], 2)}})
        for p in active:
            c = K.crop(p["crop_id"])
            if not c:
                continue
            exp = W._d(p["date_planted"]) + timedelta(days=c["days_to_maturity"][0])
            if exp <= t:
                bed = self.d["beds"].get(p.get("bed_id"), {}).get("name", "the garden")
                add(f"harvest-{p['crop_id']}-{p['date_planted'][:10]}-{bed}-{week}", "today", f"Harvest {c['name']} in {bed}",
                    f"Day {W.days_since(p['date_planted'], t)}. {c['harvest_signs']} Log the pounds.")
        big = next((w for w in fc3[:2] if w["rain_in"] >= 1), None)
        if big:
            add(f"rain-{big['date']}", "today", f"Heavy rain {big['date']:%A} ({big['rain_in']:.2f}\"): hold fertilizer",
                "Nitrogen washes through Florida sand. Fertilize after the storm instead.")
        # Foundation
        steps = self.setup_steps()
        remaining = [s for s in steps if not s["done"]]
        if remaining:
            add(f"setup-{len(remaining)}", "foundation", f"Finish guided setup ({len(steps) - len(remaining)} of {len(steps)} done)",
                "Next up: " + ", ".join(s["step"] for s in remaining[:3]) + ". Open Garden OS on the Mac, then Today → Setup.")
        d = self.d
        if not d["obstructions"]:
            add("map-shade", "foundation", "Trace the house, fences and trees on the Sun Map", "Every sun-hour number in Garden OS depends on this.")
        if any(z.get("panel_shade_risk") and not z.get("max_plant_height_ft") for z in d["zones"].values()):
            add("panel-height", "foundation", "Measure the solar panels' lower edge and enter it as the height limit",
                "Keeps tall crops out of the beds between the house and the panels.")
        if not any(s.get("lab_tested") for s in d["soils"].values()):
            add("soil-test", "foundation", "Get a soil test for each growing area",
                "The University of Florida runs low-cost soil tests through county extension offices. For Orlando, pick up a kit at Orange County Extension (6021 S Conway Rd).")
        for bed in self.beds():
            s = self.soil(bed)
            if not s:
                continue
            fixes = []
            if s["ph"] < 5.8: fixes.append(f"raise pH from {s['ph']:.1f} with dolomitic lime")
            if s["ph"] > 7.2: fixes.append(f"lower pH from {s['ph']:.1f} with elemental sulfur")
            if s["organic_matter_pct"] < 3: fixes.append(f"work in 3–4\" of compost (organic matter is only {s['organic_matter_pct']:.1f}%)")
            if fixes:
                add(f"amend-{bed['name']}-{s['ph']}-{s['organic_matter_pct']}", "foundation", f"Amend {bed['name']}: " + "; ".join(fixes),
                    "Do this 2–4 weeks before planting.")
        if not d["seeds"]:
            add("seed-inventory", "foundation", "Inventory your stored seed in the Seed Vault", "Recommendations plan around what you own.")
        for s in d["seeds"].values():
            lbl, _ = viability(s, t)
            c = K.crop(s["crop_id"])
            if s.get("germ_test_percent") is None and lbl in ("Test first", "Likely poor") and c and (
                    K.is_plantable(c, t.month) or K.is_plantable(c, (t + timedelta(days=45)).month)):
                add(f"germ-{s['crop_id']}-{s.get('variety', '')}-{s['packed_for_year']}", "foundation",
                    f"Germination-test {c['name']} '{s.get('variety', '')}' ({t.year - s['packed_for_year']} yr old)", "10 seeds in a damp paper towel. Log the percentage.")
        pr = self.profile
        if not d["rain_readings"] and not pr.get("rain_sensor"):
            add("rain-gauge", "foundation", "Log rain-gauge readings after storms", "Your own readings override the weather service.")
        if pr.get("irrigation", "hand") in ("hand", "sprinkler") or not pr.get("mulched"):
            add(f"drip-mulch-{pr.get('irrigation', 'hand')}-{pr.get('mulched', False)}", "foundation", "Set up drip/soaker lines and 2–3\" of mulch",
                f"{W.IRRIGATION_LABEL.get(pr.get('irrigation', 'hand'))} gets ~{W.EFFICIENCY.get(pr.get('irrigation', 'hand'), .75) * 100:.0f}% of water to the roots, and drip gets about 90%.")
        add("rodent-proof", "foundation", "Rodent-proof the beds and compost", "¼\" hardware cloth under raised beds, a closed compost bin, trimmed palm fronds.")
        if not d["expenses"]:
            add("log-expenses", "foundation", "Log what you've spent on the garden so far", "Needed for return-on-investment numbers.")
        if not d["compost"]:
            add("compost-start", "foundation", "Start a compost system", "Florida sand burns through organic matter. You'll need compost every season.")
        # Plant
        recs = self.recommendations()
        covered = set()
        indoor = []
        for cid, w in K.almanac()["spring_windows"].items():
            si = w.get("start_indoors")
            c = K.crop(cid)
            if not si or not c:
                continue
            opn = K.window_contains(si, t)
            nxt = K.window_next_start(si, t)
            if opn or (nxt - t).days < 14:
                indoor.append((0 if opn else 1, nxt, c, si, w, opn))
        for _, _, c, si, w, opn in sorted(indoor, key=lambda x: (x[0], x[1], x[2]["name"])):
            covered.add(c["id"])
            have = any(s["crop_id"] == c["id"] and s.get("quantity", 0) > 0 for s in d["seeds"].values())
            add(f"indoor-{c['id']}-{t.year}", "plant", f"{'Start' if opn else 'Get ready to start'} {c['name']} seeds indoors ({K.window_text(si)})",
                f"Old Farmer's Almanac window for Orlando. {'You have seed in the vault.' if have else 'No seed in the vault, so order it now.'}", K.window_text(si))
        ready = [r for r in recs if r["plant_out_now"]]
        for r in [r for r in ready if r["seed_lots"]][:8]:
            b = r["best_beds"][0] if r["best_beds"] else None
            moon = r["moon_dates"][0] if r["moon_dates"] else None
            lbl, _ = viability(r["seed_lots"][0], t)
            detail = f"{r['method']}. " + ("; ".join(b["why"][:3]) + ". " if b else "") + SOWING[lbl]
            if r["cautions"]:
                detail += " ⚠︎ " + " ".join(r["cautions"])
            add(f"plant-{r['crop_id']}-{month}", "plant", f"Plant {r['crop']}" + (f" in {b['bed']}" if b else "") + (f" on {moon} (moon)" if moon else ""), detail, moon)
        buy = [r for r in ready if not r["seed_lots"] and r["crop_id"] not in covered][:8]
        if buy:
            add(f"buy-{month}-{','.join(r['crop_id'] for r in buy)}", "plant", "Get seed or transplants: " + ", ".join(r["crop"] for r in buy),
                "In their planting window now but not in your vault.")
        # Upkeep
        growing = {p["crop_id"] for p in active}
        if active:
            ps = [p for p in K.active_pests(t.month) if p["kind"] != "Usually beneficial" and any(c["id"] in growing for c in K.pest_crops(p))]
            weed = A.favorable_ranges("weed", t, 10)
            add(f"scout-{week}", "upkeep", "Scout leaf undersides for " + (", ".join(p["name"] for p in ps[:4]) or "pests"),
                "Early catches mean hand-picking instead of spraying." + (f" Almanac weed and pest-control days: {A.fmt_range(weed[0])}." if weed else ""),
                A.fmt_range(weed[0]) if weed else None)
        for p in active:
            c = K.crop(p["crop_id"])
            ds = W.days_since(p["date_planted"], t)
            bed = d["beds"].get(p.get("bed_id"), {}).get("name", "bed")
            # Feeding reminders come from the care log (care_actions), which knows when each crop was last fed.
            if c and p["crop_id"] in SUCCESSION and ds >= 21 and K.is_plantable(c, t.month):
                add(f"succ-{c['id']}-{week}", "upkeep", f"Succession-sow another round of {c['name']}", f"The last sowing was {ds} days ago.")
        for b in d["compost"].values():
            if b.get("method") in ("hotPile", "tumbler") and b.get("status") == "active":
                lt = W._d(b.get("last_turned"))
                days = (t - lt).days if lt else 99
                if days >= 5:
                    add(f"turn-{b['name']}-{week}", "upkeep", f"Turn {b['name']} and check its temperature",
                        ("No turn logged yet." if days == 99 else f"Last turned {days} days ago.") + " Aim for 131–160°F.")
        for a in self.care_actions():
            out.append(a)
        # Ahead
        nxt_m = t.month % 12 + 1
        opening = [c["name"] for c in K.crops_sorted() if K.is_plantable(c, nxt_m) and not K.is_plantable(c, t.month)]
        if opening:
            add(f"ahead-{month}", "ahead", f"{K.MONTH_NAME[nxt_m]} windows open: {', '.join(opening)}", "Order seed or reserve transplants now.")
        fps = K.forecast_periods()
        if fps and max(f["end_date"] for f in fps) < t + timedelta(days=21):
            add(f"almanac-update-{t.year + (1 if t.month == 12 else 0)}", "ahead", "Add the Almanac's Feb–Nov 2027 forecast", "The built-in forecast ends soon. Use add_almanac_note.")
        if 4 <= t.month <= 6:
            add(f"solarize-{t.year}", "ahead", "Plan summer soil solarization or a cover crop", "Six weeks under clear plastic in Jun–Aug kills root-knot nematodes.")
        if 5 <= t.month <= 7:
            add(f"fall-plan-{t.year}", "ahead", "Plan the fall garden (Florida's main season)", "Brassica transplants go out Aug–Oct.")
        done = d["completions"]
        order = {p[0]: i for i, p in enumerate(PHASES)}
        out.sort(key=lambda a: order[a["phase"]])
        n = 0
        for a in out:
            a["phase_title"] = dict((p[0], p[1]) for p in PHASES)[a["phase"]]
            a["done"] = a["id"] in done
            if not a["done"]:
                n += 1
                a["order"] = n
        return out

    # --- care log ---
    def care_events(self) -> list[dict]:
        return list(self.d.get("care_events", {}).values())

    def care_target(self, e: dict) -> tuple[str, str]:
        """(what it's about in words, a key that stays the same for the same bed, crop or plant)."""
        d = self.d
        plant = d.get("yard_plants", {}).get(e.get("plant_id") or "")
        if plant:
            return f"the {plant_display(plant)}", f"plant-{plant['id']}"
        bed = d["beds"].get(e.get("bed_id") or "")
        pl = d["plantings"].get(e.get("planting_id") or "")
        if pl:
            c = K.crop(pl["crop_id"])
            pbed = d["beds"].get(pl.get("bed_id") or "") or bed
            where = pbed["name"] if pbed else "a bed"
            key_bed = d["beds"].get(pl.get("bed_id") or "", {}).get("name") or (bed["name"] if bed else "bed")
            return f"the {(c['name'] if c else pl['crop_id']).lower()} in {where}", f"{pl['crop_id']}-{pl['date_planted'][:10]}-{key_bed}"
        return (bed["name"] if bed else "the garden"), f"bed-{bed['name'] if bed else 'garden'}"

    def care_summary(self, e: dict) -> str:
        kind, note = e.get("kind", "note"), e.get("note") or ""
        pest = K.pest(e.get("pest_id") or "")
        pname = pest["name"].lower() if pest else "a pest"
        tail = f": {note}" if note else ""
        if kind == "pest":
            return f"Spotted {pname}{tail}"
        if kind == "treated":
            return f"Treated {pname}{tail}"
        if kind == "growth":
            return (f"{e['height_ft']:g} ft tall. " if e.get("height_ft") else "") + note
        if kind == "fed":
            return "Fed" + tail
        if kind == "pruned":
            return "Pruned" + tail
        return note

    def care_actions(self) -> list[dict]:
        """To-dos that come out of the care log: feedings due, pests to deal with, and a look back after treating."""
        t, d = self.today, self.d
        out: list[dict] = []
        add = lambda key, phase, title, detail, effect=None: out.append(
            {"id": key, "phase": phase, "title": title, "detail": detail, "due": None, "effect": effect})
        events = self.care_events()
        fed = [e for e in events if e.get("kind") == "fed"]
        # Crops in beds: a first feed a few weeks after planting, then on a cycle. A feeding logged for the whole bed counts.
        for p in self.active_plantings():
            c = K.crop(p["crop_id"])
            bed = d["beds"].get(p.get("bed_id") or "")
            f = crop_feeding(c) if c else None
            if not (c and bed and f):
                continue
            mine = [care_when(e).date() for e in fed
                    if e.get("planting_id") == p["id"] or (not e.get("planting_id") and e.get("bed_id") == bed["id"])]
            last = max(mine) if mine else None
            planted = W._d(p["date_planted"])
            due = (last or planted) + timedelta(days=f[1] if last else f[0])
            if t < due:
                continue
            # Not worth feeding in its last two weeks.
            if last and t > planted + timedelta(days=c["days_to_maturity"][0] - 14):
                continue
            add(f"feed-{p['crop_id']}-{p['date_planted'][:10]}-{bed['name']}-{due.isoformat()}", "upkeep",
                f"Feed the {c['name'].lower()} in {bed['name']}",
                f[2] + (f" Last fed {days_ago(last, t)}." if last else f" Day {W.days_since(p['date_planted'], t)} since planting: its first feed.")
                + " Checking this off logs the feeding.",
                {"log_care": {"kind": "fed", "bed_id": bed["id"], "planting_id": p["id"], "plant_id": None, "pest_id": None}})
        # Trees and shrubs: feeding months by kind, once a month.
        for plant in d.get("yard_plants", {}).values():
            if not plant.get("is_active", True):
                continue
            f = plant_feeding(plant)
            if not f or t.month not in f[0]:
                continue
            if any(e.get("plant_id") == plant["id"] and care_when(e).date() >= t.replace(day=1) for e in fed):
                continue
            add(f"feed-plant-{plant['id']}-{t:%Y-%m}", "upkeep", f"Feed the {plant_display(plant)}",
                f"{K.MONTH_NAME[t.month]} is a feeding month for it: {f[1]}. Checking this off logs the feeding.",
                {"log_care": {"kind": "fed", "bed_id": None, "planting_id": None, "plant_id": plant["id"], "pest_id": None}})
        # Pests you reported: what to do, then a look back a few days later.
        same = lambda a, b: all((a.get(k) or None) == (b.get(k) or None) for k in ("plant_id", "bed_id", "planting_id"))
        for e in events:
            when = care_when(e)
            days = (t - when.date()).days
            pest = K.pest(e.get("pest_id") or "")
            if e.get("kind") != "pest" or days >= 21 or not pest:
                continue
            later = [x for x in events if care_when(x) > when and same(x, e)]
            treated = next((x for x in later if x.get("kind") == "treated" and x.get("pest_id") == pest["id"]), None)
            name, key = self.care_target(e)
            stamp = when.date().isoformat()
            if treated is None:
                dot = lambda s: s if s.endswith(".") else s + "."
                steps = " ".join(dot(s) for s in pest["mechanical"][:2] + [f"Helpers: {b}" for b in pest["biological"][:1]])
                spray = f" If that isn't enough: {pest['organic'][0]['product']}, {pest['organic'][0]['note'].lower()}." if pest["organic"] else ""
                add(f"treat-{pest['id']}-{key}-{stamp}", "today" if days <= 3 else "upkeep", f"Deal with {pest['name'].lower()} on {name}",
                    f"You spotted it {days_ago(when.date(), t)}. {steps}{spray} Checking this off logs the treatment.",
                    {"log_care": {"kind": "treated", "bed_id": e.get("bed_id"), "planting_id": e.get("planting_id"),
                                  "plant_id": e.get("plant_id"), "pest_id": pest["id"]}})
            else:
                tw = care_when(treated)
                if (t - tw.date()).days >= 5 and not any(care_when(x) > tw and x.get("kind") in ("pest", "growth") for x in later):
                    add(f"recheck-{pest['id']}-{key}-{stamp}", "upkeep", f"Check {name} again for {pest['name'].lower()}",
                        f"Treated {days_ago(tw.date(), t)}. Look under the leaves and log what you find, so Garden OS knows whether it worked.")
        return out

    # --- crop guide ---
    def crop_guide(self, c: dict) -> str:
        lines = [c["tip"]]
        mine = [s for s in self.d["seeds"].values() if s["crop_id"] == c["id"]]
        grow = [p for p in self.active_plantings() if p["crop_id"] == c["id"]]
        if mine or grow:
            lines.append("\n## In your garden")
            lines += [f"- Seed: {s.get('variety') or 'unnamed'}, {s.get('quantity', 0)} {s.get('unit', 'packets')}, packed {s['packed_for_year']} ({viability(s, self.today)[0].lower()})" for s in mine]
            lines += [f"- Growing in {self.d['beds'].get(p.get('bed_id'), {}).get('name', 'a bed')}: day {W.days_since(p['date_planted'], self.today)}" for p in grow]
        lines.append("\n## When")
        lines.append(f"- Central FL planting months: {K.month_ranges_text(c['plant_months'])}")
        lines.append(f"- Method: {c['method']}. Days to harvest: {c['days_to_maturity'][0]}–{c['days_to_maturity'][1]}")
        w = K.spring_windows(c["id"]) or {}
        for lbl, k in (("Almanac start indoors", "start_indoors"), ("Almanac transplant", "transplant"), ("Almanac direct sow", "direct_sow")):
            if w.get(k):
                lines.append(f"- {lbl}: {K.window_text(w[k])}")
        lines.append(f"- Moon: plant on {'waxing' if c['moon_group'] == 'above' else 'waning'}-moon fruitful days")
        lines.append("\n## Where & how")
        lines.append(f"- Sun: at least {c['min_sun_hours']:.0f} h direct, ideally {c['ideal_sun_hours']:.0f} h")
        lines.append(f"- Spacing {c['spacing_in']}\". Mature height ~{c['mature_height_ft']} ft. pH {c['ph'][0]:.1f}–{c['ph'][1]:.1f}. Roots ~{c['root_depth_in']:.0f}\"")
        lines.append(f"- Family: {c['family']}. Rotate away from it for 2–3 seasons. {'Frost tender.' if c['frost_tender'] else 'Tolerates light frost.'}")
        if c.get("harvest_signs"):
            lines += ["\n## Harvest", c["harvest_signs"]]
        if c.get("tags"):
            name = lambda i: (K.crop(i) or {}).get("name", i).lower()
            lines.append("\n## Uses and neighbors")
            if c.get("edible"):
                lines.append(f"- Edible: {c['edible']}")
            if c.get("medicinal"):
                lines.append(f"- Traditional remedy (folk use, not medical advice): {c['medicinal']}")
            if c.get("good_with"):
                lines.append(f"- Grows well with: {', '.join(name(i) for i in c['good_with'])}")
            if c.get("neighbor_note"):
                lines.append(f"- Why: {c['neighbor_note']}")
            if c.get("keep_from"):
                lines.append(f"- Keep apart from: {', '.join(name(i) for i in c['keep_from'])}")
            if c.get("pets"):
                lines.append(f"- {c['pets']}")
            if c.get("caution"):
                lines.append(f"- Careful: {c['caution']}")
        ps = [K.pest(p) for p in c["pests"] if K.pest(p)]
        if ps:
            lines.append("\n## Watch for")
            lines += [f"- {p['name']} (peak {K.month_ranges_text(p['peak_months'])}): {(p['prevention'] or [p['signs']])[0]}" for p in ps]
        per, pm = W.value_density(c, self.d["settings"].get("price_overrides", {}))
        lines.append(f"\n## Value\nAbout ${W.price(c['id'], self.d['settings'].get('price_overrides', {})):.2f}/lb at the store, about ${per:.2f} per sq ft per season (${pm:.2f}/sq ft/month).")
        return "\n".join(lines)
