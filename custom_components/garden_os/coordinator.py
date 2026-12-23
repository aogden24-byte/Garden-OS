"""Garden OS hub: owns the data store, builds weather from your station + Open-Meteo, measures zone sun from
solar panels, runs the engine, and notifies entities and connected clients when anything changes."""
from __future__ import annotations

import asyncio
import copy
import logging
from collections.abc import Callable
from datetime import date, datetime, timedelta, timezone
from typing import Any

from homeassistant.config_entries import ConfigEntry
from homeassistant.core import HomeAssistant, callback
from homeassistant.helpers.aiohttp_client import async_get_clientsession
from homeassistant.helpers.dispatcher import async_dispatcher_send
from homeassistant.helpers.event import async_call_later, async_track_time_change, async_track_time_interval
from homeassistant.helpers.storage import Store
from homeassistant.util import dt as dt_util

from .const import (CONF_ALLOW_WATERING, CONF_HUMIDITY_SENSOR, CONF_NOTIFY, CONF_RAIN_SENSOR, CONF_SOLAR_SENSOR,
                    CONF_TEMP_SENSOR, CONF_WIND_SENSOR, DEFAULT_SENSORS, DEFAULT_ZONE_SENSORS, DOMAIN, EVENT_UPDATED,
                    MAX_WATERING_MINUTES, SIGNAL_UPDATED, STORAGE_KEY, STORAGE_VERSION)
from .engine import api as API
from .engine import water as W

_LOGGER = logging.getLogger(__name__)


class GardenStore(Store[dict]):
    async def _async_migrate_func(self, old_major_version, old_minor_version, old_data):
        # v1 is the first version; future schema changes migrate here.
        return old_data


class GardenHub:
    def __init__(self, hass: HomeAssistant, entry: ConfigEntry) -> None:
        self.hass = hass
        self.entry = entry
        self.store = GardenStore(hass, STORAGE_VERSION, STORAGE_KEY, private=True, atomic_writes=True)
        self.data: dict = {}
        self.revision = 0
        self.weather: list[dict] = []
        self.weather_meta: dict = {}
        self.lock = asyncio.Lock()
        self._unsubs: list[Callable[[], None]] = []
        self._listeners: list[Callable[[int], None]] = []
        self._watering: dict[str, Callable[[], None]] = {}
        self._notified: set[str] = set()
        self.view: dict = {"actions": [], "water": {}, "finance": {}, "rain_7d": 0.0, "et0_today": 0.0, "coldest": None}
        self._recompute_pending = False

    # --- options ---
    def sensor(self, key: str) -> str | None:
        configured = self.entry.options.get(key)
        if configured:
            return configured
        return next((e for e in DEFAULT_SENSORS.get(key, []) if self.hass.states.get(e)), None)

    @property
    def allow_watering(self) -> bool:
        return self.entry.options.get(CONF_ALLOW_WATERING, True)

    # --- lifecycle ---
    async def async_setup(self) -> None:
        stored = await self.store.async_load()
        if stored:
            self.data, self.revision = stored["data"], stored.get("revision", 0)
        else:
            cfg = self.hass.config
            self.data = API.default_data(cfg.latitude, cfg.longitude, cfg.location_name or "Home")
            self.revision = 0
        self._normalize()
        await self.async_refresh_weather()
        self._unsubs.append(async_track_time_interval(self.hass, self._interval, timedelta(minutes=30)))
        self._unsubs.append(async_track_time_change(self.hass, self._nightly, hour=21, minute=15, second=0))
        self._unsubs.append(async_track_time_change(self.hass, self._morning, hour=7, minute=0, second=0))

    async def async_unload(self) -> None:
        for u in self._unsubs:
            u()
        for bed_id in list(self._watering):
            await self._stop_watering(bed_id)
        await self.store.async_save(self._payload())

    def _normalize(self) -> None:
        d = self.data
        for c in API.COLLECTIONS:
            d.setdefault(c, {})
        d.setdefault("completions", {})
        d.setdefault("profile", {})
        s = d.setdefault("settings", {})
        s.setdefault("home", {"latitude": self.hass.config.latitude, "longitude": self.hass.config.longitude, "address": ""})
        s.setdefault("price_overrides", {})
        s.setdefault("almanac_notes", "")
        s.setdefault("zone_sensors", {})
        d.setdefault("sun_log", {})
        # Map default panel sensors to zones once, if those entities exist here.
        for z in d["zones"].values():
            ent = DEFAULT_ZONE_SENSORS.get(z["name"])
            if ent and z["id"] not in s["zone_sensors"] and self.hass.states.get(ent):
                s["zone_sensors"][z["id"]] = ent

    def _payload(self) -> dict:
        return {"revision": self.revision, "data": self.data}

    # --- change propagation ---
    def add_listener(self, cb: Callable[[int], None]) -> Callable[[], None]:
        self._listeners.append(cb)
        return lambda: self._listeners.remove(cb) if cb in self._listeners else None

    @callback
    def changed(self, persist: bool = True) -> None:
        if persist:
            self.revision += 1
            self.store.async_delay_save(self._payload, 2)
            self.hass.bus.async_fire(EVENT_UPDATED, {"revision": self.revision})
            for cb in list(self._listeners):
                cb(self.revision)
        if not self._recompute_pending:
            self._recompute_pending = True
            self.hass.async_create_task(self._recompute(), "garden_os recompute")

    async def _recompute(self) -> None:
        """Compute everything entities show once, off the event loop, then tell entities to refresh."""
        await asyncio.sleep(0.5)  # coalesce bursts of changes
        self._recompute_pending = False
        try:
            self.view = await self.hass.async_add_executor_job(self._build_view)
        except Exception:  # never break entities on a bad record
            _LOGGER.exception("Garden OS recompute failed")
        async_dispatcher_send(self.hass, SIGNAL_UPDATED)

    def _build_view(self) -> dict:
        a = self.api()
        g = a.g
        fc = g.forecast()[:3]
        return {"actions": g.actions(), "water": {b["id"]: g.water_status(b) for b in g.beds()}, "finance": a.a_finance({}),
                "rain_7d": round(sum(w["rain_in"] for w in g.past()[-7:]), 2),
                "et0_today": round(next((w["et0_in"] for w in g.weather if w["date"] == a.today), 0.0), 3),
                "coldest": min(fc, key=lambda w: w["low_f"]) if fc else None, "today": a.today}

    def api(self) -> API.GardenAPI:
        return API.GardenAPI(self.data, self.weather, dt_util.now().date(), self.weather_meta)

    async def async_call(self, action: str, params: dict) -> Any:
        if action == "water_bed":
            return await self.async_water_bed(params)
        async with self.lock:
            result, changed = await self.hass.async_add_executor_job(self._call_sync, action, params)
        if changed:
            self.changed()
        return result

    def _call_sync(self, action: str, params: dict):
        return self.api().call(action, params)

    def snapshot(self) -> dict:
        # "collections" tells the Mac app which kinds of record this version keeps, so it only sends those.
        return {"revision": self.revision, "data": copy.deepcopy(self.data), "collections": list(API.COLLECTIONS)}

    async def async_import(self, data: dict) -> int:
        async with self.lock:
            self.data = data
            self._normalize()
            self.changed()
        return self.revision

    async def async_apply(self, changes: list[dict], sections: dict | None) -> int:
        """Record-level upserts/deletes from the Mac app: [{collection, id, record|None}]."""
        async with self.lock:
            for ch in changes:
                coll = ch["collection"]
                if coll not in API.COLLECTIONS:
                    raise ValueError(f"Unknown collection {coll}")
                if ch.get("record") is None:
                    self.data[coll].pop(ch["id"], None)
                else:
                    self.data[coll][ch["id"]] = {**ch["record"], "id": ch["id"]}
            for key in ("profile", "settings", "completions"):
                if sections and key in sections:
                    if key == "settings":
                        keep_sensors = self.data["settings"].get("zone_sensors", {})
                        self.data["settings"] = {**sections[key], "zone_sensors": sections[key].get("zone_sensors", keep_sensors)}
                    else:
                        self.data[key] = sections[key]
            self.changed()
        return self.revision

    # --- schedule ---
    async def _interval(self, _now) -> None:
        await self.async_refresh_weather()

    async def _nightly(self, _now) -> None:
        await self.async_measure_zone_sun()

    async def _morning(self, _now) -> None:
        await self.async_refresh_weather()
        await self._notify_morning()

    # --- weather ---
    async def async_refresh_weather(self) -> None:
        home = self.data["settings"]["home"]
        today = dt_util.now().date()
        days: dict[date, dict] = {}
        try:
            session = async_get_clientsession(self.hass)
            params = {"latitude": home["latitude"], "longitude": home["longitude"],
                      "daily": "precipitation_sum,et0_fao_evapotranspiration,temperature_2m_max,temperature_2m_min,precipitation_probability_max",
                      "temperature_unit": "fahrenheit", "precipitation_unit": "inch", "timezone": "America/New_York",
                      "past_days": 21, "forecast_days": 10}
            async with session.get("https://api.open-meteo.com/v1/forecast", params=params, timeout=20) as r:
                j = await r.json()
            dd, units = j["daily"], j.get("daily_units", {})
            f = (1 / 25.4) if "mm" in units.get("et0_fao_evapotranspiration", "mm") else 1
            for i, t in enumerate(dd["time"]):
                dte = date.fromisoformat(t)
                days[dte] = {"date": dte, "rain_in": dd["precipitation_sum"][i] or 0.0, "et0_in": (dd["et0_fao_evapotranspiration"][i] or 0) * f,
                             "high_f": dd["temperature_2m_max"][i] or 0, "low_f": dd["temperature_2m_min"][i] or 0,
                             "rain_chance": (dd.get("precipitation_probability_max") or [None] * len(dd["time"]))[i],
                             "rain_source": "open-meteo", "et0_source": "open-meteo"}
        except Exception as err:  # keep last good data
            _LOGGER.warning("Open-Meteo fetch failed: %s", err)
            days = {w["date"]: w for w in self.weather}
        try:
            await self._overlay_station(days, today)
        except Exception as err:
            _LOGGER.warning("Station overlay failed: %s", err)
        self.weather = [days[k] for k in sorted(days)]
        self.weather_meta = {"rain": self.sensor(CONF_RAIN_SENSOR) or "open-meteo", "et0": "station (FAO-56)" if any(w.get("et0_source") == "station" for w in self.weather) else "open-meteo",
                             "updated": dt_util.now().isoformat(timespec="minutes")}
        self.changed(persist=False)

    async def _stats(self, ids: set[str], start: datetime, period: str, types: set[str]) -> dict:
        from homeassistant.components.recorder import get_instance
        from homeassistant.components.recorder.statistics import statistics_during_period
        return await get_instance(self.hass).async_add_executor_job(
            statistics_during_period, self.hass, start, None, ids, period, None, types)

    async def _overlay_station(self, days: dict[date, dict], today: date) -> None:
        """Replace past-day rain, highs/lows and ET0 with your own station's measurements."""
        tz = dt_util.get_default_time_zone()
        start = datetime.combine(today - timedelta(days=21), datetime.min.time(), tz)
        rain, temp, hum, wind, solar = (self.sensor(k) for k in (CONF_RAIN_SENSOR, CONF_TEMP_SENSOR, CONF_HUMIDITY_SENSOR, CONF_WIND_SENSOR, CONF_SOLAR_SENSOR))
        ids = {x for x in (rain, temp, hum, wind, solar) if x}
        if not ids:
            return
        hourly = await self._stats(ids, start, "hour", {"mean", "min", "max", "change", "state"})

        def by_day(eid):
            out: dict[date, list] = {}
            for row in hourly.get(eid, []):
                st = row["start"]
                t = datetime.fromtimestamp(st, tz) if isinstance(st, (int, float)) else st.astimezone(tz)
                out.setdefault(t.date(), []).append(row)
            return out
        R, T, H, Wd, S = (by_day(x) if x else {} for x in (rain, temp, hum, wind, solar))
        lat = self.data["settings"]["home"]["latitude"]
        for dte in sorted(set(R) | set(T)):
            if dte > today or dte not in days:
                continue
            w = days[dte]
            if dte in R:
                rows = R[dte]
                ch = [r.get("change") for r in rows if r.get("change") is not None]
                if ch:
                    w["rain_in"], w["rain_source"] = max(0.0, sum(ch)), "station"
                else:
                    mx = [r.get("max") or r.get("state") for r in rows if (r.get("max") or r.get("state")) is not None]
                    if mx:
                        w["rain_in"], w["rain_source"] = max(mx), "station"
            if dte in T and len(T[dte]) >= 20:
                tmax = max(r["max"] for r in T[dte] if r.get("max") is not None)
                tmin = min(r["min"] for r in T[dte] if r.get("min") is not None)
                w["high_f"], w["low_f"] = tmax, tmin
                complete = all(dte in X and len(X[dte]) >= 20 for X in (H, Wd, S) if X is not None) and H and Wd and S
                if complete and dte < today:
                    rh = sum(r["mean"] for r in H[dte] if r.get("mean") is not None) / len(H[dte])
                    ws = sum(r["mean"] for r in Wd[dte] if r.get("mean") is not None) / len(Wd[dte])
                    mj = sum(max(0, r.get("mean") or 0) for r in S[dte]) * 3600 / 1e6
                    w["et0_in"], w["et0_source"] = W.et0_penman_monteith(tmax, tmin, rh, ws, mj, lat, dte.timetuple().tm_yday), "station"
        # Live value for today so far.
        if rain and (st := self.hass.states.get(rain)) and today in days:
            try:
                days[today]["rain_in"], days[today]["rain_source"] = float(st.state), "station"
            except ValueError:
                pass

    # --- sun from solar panels ---
    async def async_measure_zone_sun(self) -> dict:
        sensors = self.data["settings"].get("zone_sensors", {})
        if not sensors:
            return {}
        tz = dt_util.get_default_time_zone()
        today = dt_util.now().date()
        start = datetime.combine(today - timedelta(days=30), datetime.min.time(), tz)
        stats = await self._stats(set(sensors.values()), start, "hour", {"mean"})
        results = {}
        async with self.lock:
            for zid, eid in sensors.items():
                z = self.data["zones"].get(zid)
                rows = stats.get(eid, [])
                if not z or not rows:
                    continue
                peak = max((r.get("mean") or 0) for r in rows)
                if peak <= 5:
                    continue
                thr = 0.5 * peak  # an hour at half of the 30-day best counts as one full hour of direct sun
                per_day: dict[date, float] = {}
                for r in rows:
                    st = r["start"]
                    t = datetime.fromtimestamp(st, tz) if isinstance(st, (int, float)) else st.astimezone(tz)
                    per_day[t.date()] = per_day.get(t.date(), 0) + min(1.0, max(0.0, (r.get("mean") or 0) / thr))
                log = self.data["sun_log"].setdefault(zid, {})
                for d0, h in per_day.items():
                    if d0 < today:
                        log[d0.isoformat()] = round(h, 2)
                m = today.month
                month_vals = sorted(v for k, v in log.items() if date.fromisoformat(k).month == m)
                if len(month_vals) >= 5:
                    # 80th percentile ≈ a clear day (cloudy days and full batteries read low).
                    v = month_vals[min(len(month_vals) - 1, int(0.8 * len(month_vals)))]
                    hrs = list(z.get("monthly_hours", [-1] * 12))
                    hrs[m - 1] = round(v * 2) / 2
                    z["monthly_hours"] = hrs
                    z["measured_months"] = sorted(set(z.get("measured_months", [])) | {m})
                    z["source"] = (z.get("source", "").split(" | Auto-measured")[0] + f" | Auto-measured from {eid}")
                    results[z["name"]] = hrs[m - 1]
            self.changed()
        return results

    # --- watering ---
    async def async_water_bed(self, params: dict) -> dict:
        if not self.allow_watering:
            raise API.APIError("Watering control is turned off in Garden OS options.")
        api = self.api()
        bed = api.bed(str(params.get("bed", "")))
        ent = bed.get("water_switch")
        if not ent:
            raise API.APIError(f"{bed['name']} has no linked water switch. Set one with update_bed water_switch=switch.xxx.")
        rate = bed.get("application_rate_in_per_hr")
        minutes, inches = params.get("minutes"), params.get("inches")
        if minutes is None and inches is not None:
            if not rate:
                raise API.APIError(f"Set {bed['name']}'s application_rate_in_per_hr (inches per hour) first, or give minutes.")
            minutes = float(inches) / rate * 60
        if minutes is None:
            raise API.APIError("Give minutes or inches.")
        minutes = float(minutes)
        if not 0 < minutes <= MAX_WATERING_MINUTES:
            raise API.APIError(f"minutes must be between 0 and {MAX_WATERING_MINUTES}.")
        if bed["id"] in self._watering:
            raise API.APIError(f"{bed['name']} is already watering.")
        domain = ent.split(".")[0]
        await self.hass.services.async_call(domain, "open_valve" if domain == "valve" else "turn_on", {"entity_id": ent}, blocking=True)
        applied = round(minutes / 60 * rate, 2) if rate else None

        async def _done(_now):
            await self._stop_watering(bed["id"])
            if applied:
                await self.async_call("log_water", {"bed": bed["name"], "inches": applied, "note": f"Auto: {ent} for {minutes:.0f} min"})
        self._watering[bed["id"]] = async_call_later(self.hass, minutes * 60, _done)
        self._watering_meta = getattr(self, "_watering_meta", {})
        self._watering_meta[bed["id"]] = ent
        return {"ok": True, "bed": bed["name"], "switch": ent, "minutes": round(minutes, 1), "will_log_inches": applied,
                "note": None if applied else "No application rate set, so nothing was auto-logged. Log inches with log_water."}

    async def _stop_watering(self, bed_id: str) -> None:
        cancel = self._watering.pop(bed_id, None)
        if cancel:
            cancel()
        ent = getattr(self, "_watering_meta", {}).pop(bed_id, None)
        if ent:
            domain = ent.split(".")[0]
            await self.hass.services.async_call(domain, "close_valve" if domain == "valve" else "turn_off", {"entity_id": ent}, blocking=True)

    # --- notifications ---
    async def _notify_morning(self) -> None:
        svc = self.entry.options.get(CONF_NOTIFY)
        if not svc:
            return
        api = self.api()
        lines = api.alerts()
        lines += [w["advice"].replace("Water today", f"{w['bed']}: water") for w in (api.water_json(b) for b in api.g.beds()) if w["action"] == "waterNow"]
        key = dt_util.now().date().isoformat()
        if lines and key not in self._notified:
            self._notified.add(key)
            domain, name = svc.split(".", 1)
            await self.hass.services.async_call(domain, name, {"title": "Garden OS", "message": "\n".join(lines[:6])}, blocking=False)
