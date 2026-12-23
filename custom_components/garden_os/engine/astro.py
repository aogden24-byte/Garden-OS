"""Sun position (NOAA), yard geometry, shade ray-casting, and moon phase/sign. Ported from the Swift app."""
from __future__ import annotations

import math
from dataclasses import dataclass
from datetime import date, datetime, timedelta, timezone
from functools import lru_cache
from zoneinfo import ZoneInfo

TZ = ZoneInfo("America/New_York")
RAD = math.pi / 180


# --- Geometry ----------------------------------------------------------------

class LocalFrame:
    """Flat-earth meters around an origin (accurate to well under 1 m across a yard)."""

    def __init__(self, lat: float, lon: float):
        self.lat, self.lon = lat, lon
        self.m_lat = 111_132.954 - 559.822 * math.cos(2 * lat * RAD)
        self.m_lon = 111_412.84 * math.cos(lat * RAD)

    def to_xy(self, lat: float, lon: float) -> tuple[float, float]:
        return ((lon - self.lon) * self.m_lon, (lat - self.lat) * self.m_lat)

    def to_coord(self, x: float, y: float) -> tuple[float, float]:
        return (self.lat + y / self.m_lat, self.lon + x / self.m_lon)

    def rectangle(self, lat, lon, width_ft, length_ft, rotation_deg) -> list[tuple[float, float]]:
        cx, cy = self.to_xy(lat, lon)
        hw, hl = width_ft * 0.3048 / 2, length_ft * 0.3048 / 2
        r = rotation_deg * RAD
        out = []
        for x, y in ((-hw, hl), (hw, hl), (hw, -hl), (-hw, -hl)):
            rx = x * math.cos(r) + y * math.sin(r)
            ry = -x * math.sin(r) + y * math.cos(r)
            out.append(self.to_coord(cx + rx, cy + ry))
        return out


def offset(lat: float, lon: float, bearing: float, feet: float) -> tuple[float, float]:
    f = LocalFrame(lat, lon)
    m = feet * 0.3048
    return f.to_coord(math.sin(bearing * RAD) * m, math.cos(bearing * RAD) * m)


# --- Sun -----------------------------------------------------------------------

@dataclass(frozen=True)
class Sun:
    azimuth: float
    elevation: float


def sun_position(t: datetime, lat: float, lon: float) -> Sun:
    ts = t.timestamp()
    jd = ts / 86400 + 2440587.5
    T = (jd - 2451545) / 36525
    l0 = math.fmod(280.46646 + T * (36000.76983 + T * 0.0003032), 360)
    m = 357.52911 + T * (35999.05029 - 0.0001537 * T)
    e = 0.016708634 - T * (0.000042037 + 0.0000001267 * T)
    c = (math.sin(m * RAD) * (1.914602 - T * (0.004817 + 0.000014 * T))
         + math.sin(2 * m * RAD) * (0.019993 - 0.000101 * T) + math.sin(3 * m * RAD) * 0.000289)
    omega = 125.04 - 1934.136 * T
    lam = l0 + c - 0.00569 - 0.00478 * math.sin(omega * RAD)
    eps0 = 23 + (26 + (21.448 - T * (46.815 + T * (0.00059 - T * 0.001813))) / 60) / 60
    eps = eps0 + 0.00256 * math.cos(omega * RAD)
    decl = math.asin(math.sin(eps * RAD) * math.sin(lam * RAD))
    y = math.tan(eps * RAD / 2) ** 2
    eq = 4 / RAD * (y * math.sin(2 * l0 * RAD) - 2 * e * math.sin(m * RAD)
                    + 4 * e * y * math.sin(m * RAD) * math.cos(2 * l0 * RAD)
                    - 0.5 * y * y * math.sin(4 * l0 * RAD) - 1.25 * e * e * math.sin(2 * m * RAD))
    utc_min = math.fmod(ts, 86400) / 60
    tst = math.fmod(utc_min + eq + 4 * lon, 1440)
    if tst < 0:
        tst += 1440
    ha = tst / 4 - 180
    if ha < -180:
        ha += 360
    lat_r = lat * RAD
    cos_z = math.sin(lat_r) * math.sin(decl) + math.cos(lat_r) * math.cos(decl) * math.cos(ha * RAD)
    zen = math.acos(min(1, max(-1, cos_z)))
    elev = 90 - zen / RAD
    den = math.cos(lat_r) * math.sin(zen)
    if abs(den) < 1e-9:
        az = 180 if lat > 0 else 0
    else:
        a = math.acos(min(1, max(-1, (math.sin(lat_r) * math.cos(zen) - math.sin(decl)) / den))) / RAD
        az = math.fmod(a + 180, 360) if ha > 0 else math.fmod(540 - a, 360)
    return Sun(az, elev)


def local_midnight(d: date) -> datetime:
    return datetime(d.year, d.month, d.day, tzinfo=TZ)


@lru_cache(maxsize=512)
def day_samples(d: date, lat: float, lon: float, step_min: float = 10, min_elev: float = 0.0) -> tuple:
    start = local_midnight(d)
    out = []
    t = 0.0
    while t < 1440:
        when = start + timedelta(minutes=t)
        p = sun_position(when, lat, lon)
        if p.elevation > min_elev:
            out.append((when, p))
        t += step_min
    return tuple(out)


def day_summary(d: date, lat: float, lon: float) -> dict:
    s = day_samples(d, lat, lon, 1, -0.833)
    if not s:
        return {"sunrise": None, "sunset": None, "daylight_h": 0, "noon_altitude": 0}
    noon = max(s, key=lambda x: x[1].elevation)
    return {"sunrise": s[0][0], "sunset": s[-1][0], "daylight_h": (s[-1][0] - s[0][0]).total_seconds() / 3600,
            "noon_altitude": noon[1].elevation}


# --- Shade -----------------------------------------------------------------------

OPACITY = {"building": 1.0, "fence": 1.0, "solarPanel": 1.0, "evergreenTree": 0.85, "deciduousTree": 0.85, "palm": 0.5}


def opacity(kind: str, month: int) -> float:
    if kind == "deciduousTree" and (month == 12 or month <= 2):
        return 0.3
    return OPACITY.get(kind, 0.85)


@dataclass(frozen=True)
class Caster:
    cx: float
    cy: float
    height: float
    kind: str
    radius: float = 0.0
    half_w: float = 0.0
    half_l: float = 0.0
    rot: float = 0.0

    @property
    def rect(self) -> bool:
        return self.half_w > 0

    @staticmethod
    def from_obstruction(o: dict, frame: LocalFrame) -> "Caster":
        cx, cy = frame.to_xy(o["latitude"], o["longitude"])
        kind = o.get("kind", "evergreenTree")
        if kind in ("building", "fence", "solarPanel"):
            return Caster(cx, cy, o["height_ft"] * 0.3048, kind, half_w=o["width_ft"] * 0.3048 / 2,
                          half_l=o["length_ft"] * 0.3048 / 2, rot=o.get("rotation_deg", 0) * RAD)
        return Caster(cx, cy, o["height_ft"] * 0.3048, kind, radius=o["radius_ft"] * 0.3048)

    @staticmethod
    def from_plant(p: dict, frame: LocalFrame) -> "Caster":
        """A tree, shrub or hedge on record blocks sun like a traced tree: a round canopy, or a long box for a hedge."""
        cx, cy = frame.to_xy(p["latitude"], p["longitude"])
        kind = p.get("kind", "shrub")
        shade_kind = "palm" if kind == "palm" else "deciduousTree" if kind == "tree" and p.get("deciduous") else "evergreenTree"
        spread, length = p.get("spread_ft", 4), p.get("length_ft") or p.get("spread_ft", 4)
        if kind == "hedge" or length > spread * 1.6:
            return Caster(cx, cy, p["height_ft"] * 0.3048, shade_kind, half_w=spread * 0.3048 / 2, half_l=length * 0.3048 / 2,
                          rot=p.get("rotation_deg", 0) * RAD)
        return Caster(cx, cy, p["height_ft"] * 0.3048, shade_kind, radius=spread * 0.3048 / 2)

    def hit(self, px: float, py: float, dx: float, dy: float) -> float | None:
        ox, oy = px - self.cx, py - self.cy
        if not self.rect:
            b = ox * dx + oy * dy
            c = ox * ox + oy * oy - self.radius ** 2
            if c <= 0:
                return 0.0
            disc = b * b - c
            if disc < 0:
                return None
            t = -b - math.sqrt(disc)
            return t if t >= 0 else None
        cr, sr = math.cos(self.rot), math.sin(self.rot)
        lox, loy = ox * cr - oy * sr, ox * sr + oy * cr
        ldx, ldy = dx * cr - dy * sr, dx * sr + dy * cr
        tmin, tmax = -math.inf, math.inf
        for oi, di, h in ((lox, ldx, self.half_w), (loy, ldy, self.half_l)):
            if abs(di) < 1e-12:
                if abs(oi) > h:
                    return None
            else:
                t1, t2 = (-h - oi) / di, (h - oi) / di
                if t1 > t2:
                    t1, t2 = t2, t1
                tmin, tmax = max(tmin, t1), min(tmax, t2)
        if tmax < max(tmin, 0):
            return None
        return max(tmin, 0)

    def shade(self, px, py, sun: Sun, month: int) -> float:
        az = sun.azimuth * RAD
        s = self.hit(px, py, math.sin(az), math.cos(az))
        if s is None:
            return 0.0
        if s == 0:
            return opacity(self.kind, month)
        return opacity(self.kind, month) if sun.elevation < math.atan2(self.height, s) / RAD else 0.0


def direct_sun_hours(px, py, samples, casters, month: int, step_min: float = 10) -> float:
    minutes = 0.0
    for _, sun in samples:
        if sun.elevation <= 5:
            continue
        light = 1.0
        for c in casters:
            light *= 1 - c.shade(px, py, sun, month)
            if light <= 0.01:
                break
        minutes += step_min * light
    return minutes / 60


def bed_model_hours(bed: dict, month: int, frame: LocalFrame, casters: list[Caster], year: int | None = None) -> float:
    """Modeled direct sun for the 15th of a month, averaged over the bed center and corners."""
    return _bed_model_hours(bed["latitude"], bed["longitude"], bed["width_ft"], bed["length_ft"], bed.get("rotation_deg", 0),
                            month, frame.lat, frame.lon, tuple(casters), year or date.today().year)


@lru_cache(maxsize=4096)
def _bed_model_hours(lat, lon, w, l, rot, month, olat, olon, casters: tuple, year: int) -> float:
    frame = LocalFrame(olat, olon)
    samples = day_samples(date(year, month, 15), olat, olon)
    corners = frame.rectangle(lat, lon, w * 0.8, l * 0.8, rot)
    pts = [frame.to_xy(lat, lon)] + [frame.to_xy(*c) for c in corners]
    return sum(direct_sun_hours(x, y, samples, casters, month) for x, y in pts) / len(pts)


# --- Moon --------------------------------------------------------------------------

SYNODIC = 29.530588853
REF_NEW_MOON = datetime(2000, 1, 6, 18, 14, tzinfo=timezone.utc).timestamp()
SIGNS = ["Aries", "Taurus", "Gemini", "Cancer", "Leo", "Virgo", "Libra", "Scorpio", "Sagittarius", "Capricorn", "Aquarius", "Pisces"]
FRUITFUL = {"Cancer", "Scorpio", "Pisces"}
SEMI = {"Taurus", "Capricorn", "Libra"}
DRY = {"Aries", "Leo", "Sagittarius", "Aquarius", "Gemini"}


def moon_state(t: datetime) -> dict:
    age = math.fmod((t.timestamp() - REF_NEW_MOON) / 86400, SYNODIC)
    if age < 0:
        age += SYNODIC
    d = (t.timestamp() / 86400 + 2440587.5) - 2451545.0
    L = 218.316 + 13.176396 * d
    M = 134.963 + 13.064993 * d
    D = 297.850 + 12.190749 * d
    F = 93.272 + 13.229350 * d
    Ms = 357.529 + 0.98560028 * d
    lon = (L + 6.289 * math.sin(M * RAD) - 1.274 * math.sin((M - 2 * D) * RAD) + 0.658 * math.sin(2 * D * RAD)
           + 0.214 * math.sin(2 * M * RAD) - 0.186 * math.sin(Ms * RAD) - 0.114 * math.sin(2 * F * RAD))
    lon = math.fmod(lon, 360)
    if lon < 0:
        lon += 360
    sign = SIGNS[int(lon / 30) % 12]
    fert = "Fruitful" if sign in FRUITFUL else "Semi-fruitful" if sign in SEMI else "Barren"
    names = [(1.85, "New Moon"), (5.54, "Waxing Crescent"), (9.23, "First Quarter"), (12.92, "Waxing Gibbous"),
             (16.61, "Full Moon"), (20.30, "Waning Gibbous"), (23.99, "Last Quarter"), (27.68, "Waning Crescent")]
    phase = next((n for lim, n in names if age < lim), "New Moon")
    return {"date": t, "age": age, "illumination": (1 - math.cos(2 * math.pi * age / SYNODIC)) / 2,
            "waxing": age < SYNODIC / 2, "phase": phase, "sign": sign, "fertility": fert}


ACTIVITIES = {
    "above": ("Plant above-ground crops", "Waxing moon (new → full) in a fruitful sign"),
    "below": ("Plant root crops", "Waning moon (full → new) in a fruitful sign"),
    "transplant": ("Transplant", "Fruitful sign, any phase (Cancer, Scorpio, Pisces best)"),
    "weed": ("Weed & control pests", "Waning moon in a barren sign"),
    "harvest": ("Harvest & store", "Waning moon in a barren / dry sign (Aries, Leo, Sagittarius, Aquarius, Gemini)"),
}


def favorable(activity: str, m: dict) -> bool:
    fertile = m["fertility"] != "Barren"
    if activity == "above":
        return m["waxing"] and fertile and m["phase"] != "Full Moon"
    if activity == "below":
        return (not m["waxing"]) and fertile and m["phase"] != "New Moon"
    if activity == "transplant":
        return m["fertility"] == "Fruitful"
    if activity == "weed":
        return (not m["waxing"]) and m["fertility"] == "Barren"
    if activity == "harvest":
        return (not m["waxing"]) and m["sign"] in DRY
    return False


def moon_days(start: date, count: int) -> list[dict]:
    return [moon_state(datetime(start.year, start.month, start.day, 12, tzinfo=TZ) + timedelta(days=i)) for i in range(count)]


def favorable_ranges(activity: str, start: date, days: int = 60) -> list[tuple[date, date]]:
    out, run_s, last = [], None, None
    for m in moon_days(start, days):
        d = m["date"].date()
        if favorable(activity, m):
            run_s = run_s or d
            last = d
        elif run_s:
            out.append((run_s, last))
            run_s = None
    if run_s:
        out.append((run_s, last))
    return out


def fmt_range(r: tuple[date, date]) -> str:
    a = f"{r[0]:%b} {r[0].day}"
    b = f"{r[1]:%b} {r[1].day}"
    return a if a == b else f"{a}–{b}"
