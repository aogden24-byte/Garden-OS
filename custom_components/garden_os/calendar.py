"""'Garden' calendar: Almanac planting windows for crops you care about, expected harvests, frost dates,
Almanac forecast periods and favorable moon-planting days."""
from __future__ import annotations

from datetime import date, datetime, timedelta

from homeassistant.components.calendar import CalendarEntity, CalendarEvent
from homeassistant.util import dt as dt_util

from .engine import astro as A
from .engine import knowledge as K
from .engine import water as W
from .entities import GardenEntity


async def async_setup_entry(hass, entry, async_add):
    async_add([GardenCalendar(entry.runtime_data)])


class GardenCalendar(GardenEntity, CalendarEntity):
    _attr_icon = "mdi:calendar-leaf"

    def __init__(self, hub):
        super().__init__(hub, "calendar", "Garden")

    def _events(self, start: date, end: date) -> list[CalendarEvent]:
        d = self.hub.data
        ev: list[CalendarEvent] = []
        add = lambda s, e, summary, desc="": ev.append(CalendarEvent(start=s, end=e + timedelta(days=1), summary=summary, description=desc)) if (s <= end and e >= start) else None
        care = set(d["profile"].get("favorite_crops", [])) | {s["crop_id"] for s in d["seeds"].values()} | {p["crop_id"] for p in d["plantings"].values() if p.get("is_active", True)}
        for year in {start.year, end.year}:
            for cid in care:
                c, w = K.crop(cid), K.spring_windows(cid)
                if not c or not w:
                    continue
                for lbl, k in (("Start indoors", "start_indoors"), ("Transplant", "transplant"), ("Direct sow", "direct_sow")):
                    x = w.get(k)
                    if not x:
                        continue
                    s = date(year, x["start"]["month"], x["start"]["day"])
                    e = date(year + (1 if (x["end"]["month"], x["end"]["day"]) < (x["start"]["month"], x["start"]["day"]) else 0), x["end"]["month"], x["end"]["day"])
                    add(s, e, f"{lbl}: {c['name']}", "Old Farmer's Almanac window for Orlando")
            lf, ff = K.almanac()["last_spring_frost"], K.almanac()["first_fall_frost"]
            add(date(year, lf["month"], lf["day"]), date(year, lf["month"], lf["day"]), "Average last spring frost (Almanac)")
            add(date(year, ff["month"], ff["day"]), date(year, ff["month"], ff["day"]), "Average first fall frost (Almanac)")
        for p in d["plantings"].values():
            c = K.crop(p["crop_id"])
            if c and p.get("is_active", True):
                h = W._d(p["date_planted"]) + timedelta(days=c["days_to_maturity"][0])
                bed = d["beds"].get(p.get("bed_id"), {}).get("name", "")
                add(h, h, f"Harvest starts: {c['name']} ({bed})", c.get("harvest_signs", ""))
        for f in K.forecast_periods():
            add(f["start_date"], f["end_date"], f"Almanac: {f['summary']}", f["source"])
        today = dt_util.now().date()
        if end >= today:
            for act, label in (("above", "Moon: plant above-ground crops"), ("below", "Moon: plant root crops")):
                for s, e in A.favorable_ranges(act, max(start, today), min(90, (end - max(start, today)).days + 1)):
                    add(s, e, label, A.ACTIVITIES[act][1])
        return sorted(ev, key=lambda x: x.start)

    @property
    def event(self) -> CalendarEvent | None:
        today = dt_util.now().date()
        evs = [e for e in self._events(today, today + timedelta(days=60)) if e.end > today]
        return evs[0] if evs else None

    async def async_get_events(self, hass, start_date: datetime, end_date: datetime) -> list[CalendarEvent]:
        return self._events(start_date.date(), end_date.date())
