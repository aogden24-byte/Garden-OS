"""Static garden knowledge (crops, pests, Almanac), generated from the Swift app by tools/dump_data.sh."""
from __future__ import annotations

import calendar
import json
from datetime import date, datetime
from functools import lru_cache
from pathlib import Path

DATA = Path(__file__).resolve().parent.parent / "data" / "knowledge.json"
MONTH_ABBR = list(calendar.month_abbr)  # ['', 'Jan', ...]
MONTH_NAME = list(calendar.month_name)


@lru_cache(maxsize=1)
def kb() -> dict:
    with DATA.open() as f:
        return json.load(f)


def crops() -> list[dict]:
    return kb()["crops"]


@lru_cache(maxsize=1)
def crop_index() -> dict[str, dict]:
    return {c["id"]: c for c in crops()}


def crop(cid: str) -> dict | None:
    return crop_index().get(cid)


def crops_sorted() -> list[dict]:
    return sorted(crops(), key=lambda c: c["name"])


def pests() -> list[dict]:
    return kb()["pests"]


def pest(pid: str) -> dict | None:
    return next((p for p in pests() if p["id"] == pid), None)


def pest_crops(p: dict) -> list[dict]:
    return [c for c in crops() if p["id"] in c["pests"]]


def active_pests(month: int) -> list[dict]:
    return [p for p in pests() if month in p["peak_months"]]


def almanac() -> dict:
    return kb()["almanac"]


def month_ranges_text(months: list[int]) -> str:
    s = set(months)
    if not s:
        return "—"
    if len(s) == 12:
        return "Year-round"
    start = next((m for m in range(1, 13) if m in s and (12 if m == 1 else m - 1) not in s), 1)
    runs, run_start, prev = [], None, start
    for k in range(12):
        m = (start - 1 + k) % 12 + 1
        if m in s:
            if run_start is None:
                run_start = m
            prev = m
        elif run_start is not None:
            runs.append(_fmt(run_start, prev))
            run_start = None
    if run_start is not None:
        runs.append(_fmt(run_start, prev))
    return ", ".join(runs)


def _fmt(a: int, b: int) -> str:
    return MONTH_ABBR[a] if a == b else f"{MONTH_ABBR[a]}–{MONTH_ABBR[b]}"


def is_plantable(c: dict, month: int) -> bool:
    return month in c["plant_months"]


def kc_for(c: dict, days_since: int) -> float:
    ini, mid, late = c["kc"]
    total = c["days_to_maturity"][1]
    f = days_since / max(total, 1)
    if f < 0.2:
        return ini
    if f < 0.45:
        return ini + (mid - ini) * (f - 0.2) / 0.25
    if f < 0.85:
        return mid
    return late


def growth_months(c: dict, plant_month: int) -> list[int]:
    n = max(1, -(-c["days_to_maturity"][1] // 30))
    return [(plant_month - 1 + i) % 12 + 1 for i in range(n)]


# --- Almanac windows -------------------------------------------------------

def md_text(md: dict) -> str:
    return f"{MONTH_ABBR[md['month']]} {md['day']}"


def window_text(w: dict) -> str:
    return md_text(w["start"]) if w["start"] == w["end"] else f"{md_text(w['start'])}–{md_text(w['end'])}"


def window_contains(w: dict, d: date) -> bool:
    v = d.month * 100 + d.day
    a = w["start"]["month"] * 100 + w["start"]["day"]
    b = w["end"]["month"] * 100 + w["end"]["day"]
    return (a <= v <= b) if a <= b else (v >= a or v <= b)


def window_next_start(w: dict, d: date) -> date:
    s = date(d.year, w["start"]["month"], w["start"]["day"])
    return s if s >= d else date(d.year + 1, w["start"]["month"], w["start"]["day"])


def spring_windows(cid: str) -> dict | None:
    return almanac()["spring_windows"].get(cid)


def forecast_periods() -> list[dict]:
    out = []
    for f in almanac()["forecast"]:
        out.append({**f, "start_date": datetime.fromisoformat(f["start"].replace("Z", "+00:00")).date(),
                    "end_date": datetime.fromisoformat(f["end"].replace("Z", "+00:00")).date()})
    return out
