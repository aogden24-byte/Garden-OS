"""Soil-water balance, soil/compost advice, finances, and station-based ET0. Ported from the Swift app."""
from __future__ import annotations

import math
from datetime import date, datetime, timedelta

from . import knowledge as K

EFFICIENCY = {"drip": 0.9, "soaker": 0.85, "hand": 0.75, "sprinkler": 0.65}
IRRIGATION_LABEL = {"hand": "Hand watering (hose / can)", "drip": "Drip lines / emitters", "soaker": "Soaker hose", "sprinkler": "Sprinkler / overhead"}
GAL_PER_INCH_SQFT = 0.623


# --- Soil ------------------------------------------------------------------------

def texture(sand: float, silt: float, clay: float) -> str:
    total = max(sand + silt + clay, 1)
    sa, si, cl = sand / total * 100, silt / total * 100, clay / total * 100
    if cl >= 40:
        return "Clay"
    if cl >= 27:
        return "Sandy clay loam" if sa > 45 else "Clay loam"
    if cl >= 20 and sa > 45:
        return "Sandy clay loam"
    if si + 1.5 * cl < 15:
        return "Sand"
    if si + 2 * cl < 30:
        return "Loamy sand"
    if sa > 52 or (cl < 7 and si < 50):
        return "Sandy loam"
    if si >= 50:
        return "Silt loam"
    return "Loam"


AWC_BASE = {"Sand": 0.05, "Loamy sand": 0.08, "Sandy loam": 0.12, "Loam": 0.17, "Silt loam": 0.17,
            "Sandy clay loam": 0.16, "Clay loam": 0.16, "Clay": 0.15}


def awc(soil: dict | None) -> float:
    if not soil:
        return 0.06
    t = texture(soil["sand_pct"], soil["silt_pct"], soil["clay_pct"])
    return AWC_BASE[t] + min(soil["organic_matter_pct"], 10) * 0.01


def soil_advice(s: dict) -> list[str]:
    sand, silt, clay, om, ph = s["sand_pct"], s["silt_pct"], s["clay_pct"], s["organic_matter_pct"], s["ph"]
    out = []
    tex = texture(sand, silt, clay)
    if tex in ("Sand", "Loamy sand"):
        out.append(f"{tex}: drains in minutes and holds very little water or nutrients (typical Orlando Candler/Tavares/Myakka sand). Build organic matter every season and split fertilizer into small, frequent doses.")
    elif tex in ("Clay", "Clay loam"):
        out.append(f"{tex}: holds water well but drains slowly. Use raised beds and add compost, and don't work it when wet.")
    else:
        out.append(f"{tex}: a good balance of drainage and water-holding.")
    if om < 2:
        out.append(f"Organic matter is {om:.1f}%, very low. Work in 3–4 inches of finished compost before each season and mulch 2–3 inches. Target 5%+ in beds.")
    elif om < 5:
        out.append(f"Organic matter is {om:.1f}%. Topdress 1–2 inches of compost each season to reach 5%+.")
    else:
        out.append(f"Organic matter is {om:.1f}%, excellent. Maintain it with mulch and an annual compost topdress.")
    if ph < 5.5:
        out.append(f"pH {ph:.1f} is strongly acidic. Apply dolomitic lime (about 2–3 lb per 100 sq ft raises sand ~0.5) and retest in 2–3 months.")
    elif ph < 6.0:
        out.append(f"pH {ph:.1f} is slightly acidic. Ideal for potatoes, sweet potatoes, and strawberries. Light lime for brassicas and spinach.")
    elif ph <= 7.0:
        out.append(f"pH {ph:.1f} is ideal for most vegetables.")
    else:
        out.append(f"pH {ph:.1f} is alkaline. Lower it with elemental sulfur (about 1 lb per 100 sq ft lowers sand ~0.5), and watch for iron and manganese deficiency.")
    n, p, k = s.get("nitrogen_ppm"), s.get("phosphorus_ppm"), s.get("potassium_ppm")
    if n is not None and n < 20:
        out.append(f"Nitrogen is low ({n:.0f} ppm). Side-dress with blood meal, feather meal, or a slow-release fertilizer.")
    if p is not None:
        if p > 50:
            out.append(f"Phosphorus is high ({p:.0f} ppm), common in Florida. Use a low- or zero-P fertilizer.")
        elif p < 15:
            out.append(f"Phosphorus is low ({p:.0f} ppm). Add bone meal or rock phosphate.")
    if k is not None and k < 60:
        out.append(f"Potassium is low ({k:.0f} ppm). It leaches fast in sand. Add sulfate of potash or kelp meal.")
    out.append("For exact numbers, get a UF/IFAS Extension Soil Testing Lab test. Sample kits and drop-off are at UF/IFAS Orange County Extension, 6021 S Conway Rd.")
    return out


def compost_cn(greens: float, browns: float) -> float:
    t = greens + browns
    return 0 if t <= 0 else (greens * 20 + browns * 60) / t


def compost_advice(b: dict, today: date) -> list[str]:
    out = []
    cn = compost_cn(b.get("greens_parts", 1), b.get("browns_parts", 2))
    if cn < 25:
        out.append(f"C:N ≈ {cn:.0f}:1 is too nitrogen-rich and will smell like ammonia. Add browns.")
    elif cn > 35:
        out.append(f"C:N ≈ {cn:.0f}:1 is carbon-heavy and will be slow. Add greens.")
    else:
        out.append(f"C:N ≈ {cn:.0f}:1, right in the 25–35 sweet spot.")
    method, status = b.get("method", "hotPile"), b.get("status", "building")
    if method in ("hotPile", "tumbler"):
        t = b.get("last_temp_f")
        if t is not None:
            if 131 <= t <= 160:
                out.append(f"{t:.0f}°F is ideal. Hold above 131°F for 3+ days, then turn.")
            elif t > 160:
                out.append(f"{t:.0f}°F is too hot. Turn the pile and add water.")
            elif t >= 90:
                out.append(f"{t:.0f}°F is warm but not hot. Turn the pile, add greens, and check moisture.")
            else:
                out.append(f"{t:.0f}°F is cold. The pile needs nitrogen, moisture, or more mass (at least 3×3×3 ft).")
        lt = _d(b.get("last_turned"))
        if lt and status == "active" and (today - lt).days > 7:
            out.append(f"Last turned {(today - lt).days} days ago. In Florida heat, turn hot piles every 3–5 days.")
    out.append("Rodent-proof it: closed bins with a ¼-inch hardware-cloth floor, and no meat, dairy, or oily foods.")
    return out


def _d(v) -> date | None:
    if not v:
        return None
    if isinstance(v, date) and not isinstance(v, datetime):
        return v
    return datetime.fromisoformat(str(v).replace("Z", "+00:00")).date() if "T" in str(v) else date.fromisoformat(str(v)[:10])


# --- Water balance ------------------------------------------------------------------

def bed_area(bed: dict) -> float:
    return bed["width_ft"] * bed["length_ft"]


def days_since(d, today: date) -> int:
    return max(0, (today - _d(d)).days)


def water_status(bed: dict, plantings: list[dict], soil: dict | None, weather: list[dict], gauge: dict[date, float],
                 water_logs: list[dict], profile: dict, today: date) -> dict:
    """weather: [{date: date, rain_in, et0_in, ...}] oldest→newest, past and forecast."""
    active = [p for p in plantings if p.get("is_active", True)]
    crops = [K.crop(p["crop_id"]) for p in active if K.crop(p["crop_id"])]
    kc = max((K.kc_for(K.crop(p["crop_id"]), days_since(p["date_planted"], today)) for p in active if K.crop(p["crop_id"])), default=0.0)
    root = min(max((c["root_depth_in"] for c in crops), default=12), 12 if bed.get("is_raised", True) else 24)
    taw = awc(soil) * root
    eff = EFFICIENCY.get(profile.get("irrigation", "hand"), 0.75)
    mulch = 0.9 if profile.get("mulched") else 1.0
    past = [w for w in weather if w["date"] <= today]
    week_ago = today - timedelta(days=7)
    dep = need7 = rain7 = irr7 = 0.0
    for day in past:
        rain = gauge.get(day["date"], day["rain_in"])
        eff_rain = 0 if rain < 0.1 else rain * 0.9
        irr = sum(l["inches"] for l in water_logs if _d(l["date"]) == day["date"]) * eff
        etc = kc * day["et0_in"] * mulch
        dep = min(taw, max(0.0, dep + etc - eff_rain - irr))
        if day["date"] >= week_ago:
            need7 += etc
            rain7 += rain
            irr7 += irr
    nxt = [w for w in weather if w["date"] > today][:2]
    f_rain = sum(w["rain_in"] for w in nxt)
    f_chance = max((w.get("rain_chance") or 0 for w in nxt), default=0)
    mad = taw * 0.5
    if not crops:
        action = "noCrops"
    elif dep >= mad:
        action = "rainExpected" if (f_rain >= dep * 0.8 and f_chance >= 60) else "waterNow"
    elif dep >= mad * 0.7:
        action = "rainExpected" if f_rain > 0.25 else "waterSoon"
    else:
        action = "ok"
    apply_in = dep / eff
    gallons = round(apply_in * bed_area(bed) * GAL_PER_INCH_SQFT)
    advice = {
        "noCrops": "No active plantings.",
        "waterNow": f"Water today: apply about {apply_in:.2f}\" (≈ {gallons} gal) by {IRRIGATION_LABEL.get(profile.get('irrigation', 'hand'), 'hand').lower()}.",
        "waterSoon": "Water within 1–2 days if no rain.",
        "rainExpected": f"Hold off. {f_rain:.2f}\" of rain forecast within 48 h.",
        "ok": "Soil moisture is adequate.",
    }[action]
    return {"bed": bed["name"], "bed_id": bed["id"], "action": action, "advice": advice, "kc": kc, "root_depth_in": root,
            "available_water_in": taw, "depletion_in": dep, "apply_in": apply_in, "gallons": gallons,
            "soil_water_pct": max(0.0, 1 - dep / max(taw, 0.01)) * 100, "crop_need_7d_in": need7, "rain_7d_in": rain7,
            "irrigation_7d_in": irr7, "forecast_rain_48h_in": f_rain, "crops": [c["name"] for c in crops]}


# --- ET0 from your own station (FAO-56 Penman-Monteith, daily) --------------------------

def et0_penman_monteith(tmax_f: float, tmin_f: float, rh_mean: float, wind_mph: float, solar_mj: float,
                        lat: float, doy: int, elevation_m: float = 30, wind_height_m: float = 2.0) -> float:
    """Reference evapotranspiration in inches/day."""
    tmax, tmin = (tmax_f - 32) / 1.8, (tmin_f - 32) / 1.8
    tmean = (tmax + tmin) / 2
    u = wind_mph * 0.44704
    u2 = u * 4.87 / math.log(67.8 * wind_height_m - 5.42) if wind_height_m != 2 else u
    p = 101.3 * ((293 - 0.0065 * elevation_m) / 293) ** 5.26
    gamma = 0.000665 * p
    es_t = lambda t: 0.6108 * math.exp(17.27 * t / (t + 237.3))
    es = (es_t(tmax) + es_t(tmin)) / 2
    ea = es * rh_mean / 100
    delta = 4098 * es_t(tmean) / (tmean + 237.3) ** 2
    phi = lat * math.pi / 180
    dr = 1 + 0.033 * math.cos(2 * math.pi * doy / 365)
    dec = 0.409 * math.sin(2 * math.pi * doy / 365 - 1.39)
    ws = math.acos(-math.tan(phi) * math.tan(dec))
    ra = 24 * 60 / math.pi * 0.0820 * dr * (ws * math.sin(phi) * math.sin(dec) + math.cos(phi) * math.cos(dec) * math.sin(ws))
    rso = (0.75 + 2e-5 * elevation_m) * ra
    rns = 0.77 * solar_mj
    sigma = 4.903e-9
    rnl = sigma * (((tmax + 273.16) ** 4 + (tmin + 273.16) ** 4) / 2) * (0.34 - 0.14 * math.sqrt(max(ea, 0))) * (1.35 * min(solar_mj / rso, 1) - 0.35)
    rn = rns - rnl
    et0_mm = (0.408 * delta * rn + gamma * 900 / (tmean + 273) * u2 * (es - ea)) / (delta + gamma * (1 + 0.34 * u2))
    return max(0.0, et0_mm) / 25.4


# --- Finance --------------------------------------------------------------------------

def price(cid: str, overrides: dict) -> float:
    return overrides.get(cid) or (K.crop(cid) or {}).get("price_per_lb", 3)


def value_density(c: dict, overrides: dict) -> tuple[float, float]:
    sp = c["spacing_in"] / 12
    area = max(sp * sp, 0.11)
    per = c["yield_per_plant_lbs"] * price(c["id"], overrides) / area
    return per, per / max(c["days_to_maturity"][1] / 30, 1)


def harvest_events(plantings: list[dict], harvests: list[dict], overrides: dict, today: date) -> list[tuple[date, float, str]]:
    out = []
    by_p: dict[str, list] = {}
    for h in harvests:
        by_p.setdefault(h.get("planting_id"), []).append(h)
    for p in plantings:
        hs = by_p.get(p["id"], [])
        pr = price(p["crop_id"], overrides)
        logged = sum(h["lbs"] for h in hs)
        out += [(_d(h["date"]), h["lbs"] * pr, p["crop_id"]) for h in hs]
        legacy = p.get("yield_lbs", 0) - logged
        if legacy > 0.01:
            c = K.crop(p["crop_id"])
            exp = _d(p["date_planted"]) + timedelta(days=c["days_to_maturity"][0]) if c else today
            out.append((_d(p.get("harvest_ended")) or min(exp, today), legacy * pr, p["crop_id"]))
    return sorted(out)


def amortized(e: dict, year: int) -> float:
    start, life = _d(e["date"]).year, max(e.get("lifespan_years", 1), 1)
    return e["amount"] / life if start <= year < start + life else 0.0


def water_cost(logs: list[dict], beds: dict[str, dict], rate: float) -> float:
    return sum(l["inches"] * bed_area(beds[l["bed_id"]]) * GAL_PER_INCH_SQFT / 1000 * rate for l in logs if l.get("bed_id") in beds)


def finance_summary(d: dict, year: int, today: date) -> dict:
    ov = d["settings"].get("price_overrides", {})
    rate = d["settings"].get("water_rate_per_kgal") or K.kb()["water_rate_per_kgal"]
    beds = d["beds"]
    ev = harvest_events(list(d["plantings"].values()), list(d["harvests"].values()), ov, today)
    logs = list(d["water_logs"].values())
    exps = list(d["expenses"].values())
    invested = sum(e["amount"] for e in exps)
    wcost = water_cost(logs, beds, rate)
    hv = sum(v for _, v, _ in ev)
    projected = 0.0
    for p in d["plantings"].values():
        c = K.crop(p["crop_id"])
        if p.get("is_active", True) and c:
            projected += max(0, p.get("quantity", 1) * c["yield_per_plant_lbs"] - p.get("yield_lbs", 0)) * price(c["id"], ov)
    year_cost = sum(amortized(e, year) for e in exps) + water_cost([l for l in logs if _d(l["date"]).year == year], beds, rate)
    year_val = sum(v for dd, v, _ in ev if dd.year == year)
    total = invested + wcost
    return {"invested": invested, "water_cost": wcost, "total_cost": total, "harvest_value": hv, "net": hv - total,
            "roi": (hv - total) / total if total > 0 else None,
            "projected_value": projected, "projected_roi": (hv + projected - total) / total if total > 0 else None,
            "year": year, "year_cost": year_cost, "year_value": year_val,
            "year_roi": (year_val - year_cost) / year_cost if year_cost > 0 else None, "events": ev}
