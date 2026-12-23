"""Garden OS sensors: per-bed soil water, rain/ET drivers, money, open actions, measured zone sun."""
from __future__ import annotations

from homeassistant.components.sensor import SensorDeviceClass, SensorEntity, SensorStateClass
from homeassistant.const import PERCENTAGE, UnitOfLength, UnitOfTime
from homeassistant.util import dt as dt_util

from .engine.planner import Garden
from .entities import GardenEntity, track_beds


async def async_setup_entry(hass, entry, async_add):
    hub = entry.runtime_data
    async_add([
        GardenStat(hub, "rain_7d", "Rain last 7 days", lambda v: v["rain_7d"], UnitOfLength.INCHES, SensorDeviceClass.PRECIPITATION,
                   attrs=lambda v: {"sources": hub.weather_meta}),
        GardenStat(hub, "et0_today", "Water loss today (ET0)", lambda v: v["et0_today"], UnitOfLength.INCHES, None),
        GardenStat(hub, "open_actions", "Open garden actions", lambda v: sum(1 for x in v["actions"] if not x["done"]), None, None,
                   attrs=lambda v: {"next": [x["title"] for x in v["actions"] if not x["done"]][:5]}),
        GardenStat(hub, "harvest_value", "Harvest value", lambda v: v["finance"].get("harvest_value_usd"), "USD", SensorDeviceClass.MONETARY),
        GardenStat(hub, "roi", "Garden return (lifetime)", lambda v: v["finance"].get("lifetime_roi_pct"), PERCENTAGE, None,
                   attrs=lambda v: {k: x for k, x in v["finance"].items() if k.endswith(("_usd", "_pct"))}),
    ] + [ZoneSun(hub, z) for z in hub.data["zones"].values()])
    entry.async_on_unload(track_beds(hass, hub, async_add, lambda b: [BedSoilWater(hub, b)], "sensor"))


class GardenStat(GardenEntity, SensorEntity):
    def __init__(self, hub, key, name, fn, unit, dc, attrs=None):
        super().__init__(hub, key, name)
        self._fn, self._attrs = fn, attrs
        self._attr_native_unit_of_measurement = unit
        self._attr_device_class = dc
        if dc != SensorDeviceClass.MONETARY:
            self._attr_state_class = SensorStateClass.MEASUREMENT if unit else None

    @property
    def native_value(self):
        return self._fn(self.hub.view) if self.hub.view.get("finance") is not None else None

    @property
    def extra_state_attributes(self):
        return self._attrs(self.hub.view) if self._attrs else None


class BedSoilWater(GardenEntity, SensorEntity):
    _attr_native_unit_of_measurement = PERCENTAGE
    _attr_state_class = SensorStateClass.MEASUREMENT
    _attr_icon = "mdi:water-percent"

    def __init__(self, hub, bed):
        super().__init__(hub, f"bed_{bed['id']}_soil_water", f"{bed['name']} soil water")
        self.bed_id = bed["id"]

    def _status(self):
        return self.hub.view["water"].get(self.bed_id)

    @property
    def available(self):
        return self.bed_id in self.hub.data["beds"]

    @property
    def native_value(self):
        s = self._status()
        return round(s["soil_water_pct"]) if s else None

    @property
    def extra_state_attributes(self):
        s = self._status()
        if not s:
            return None
        return {"action": s["action"], "advice": s["advice"], "apply_inches": round(s["apply_in"], 2), "gallons": s["gallons"],
                "crops": s["crops"], "crop_need_7d_in": round(s["crop_need_7d_in"], 2), "rain_7d_in": round(s["rain_7d_in"], 2)}


class ZoneSun(GardenEntity, SensorEntity):
    _attr_native_unit_of_measurement = UnitOfTime.HOURS
    _attr_icon = "mdi:white-balance-sunny"

    def __init__(self, hub, zone):
        super().__init__(hub, f"zone_{zone['id']}_sun", f"{zone['name']} sun this month")
        self.zone_id = zone["id"]

    @property
    def native_value(self):
        z = self.hub.data["zones"].get(self.zone_id)
        return Garden.zone_hours(z, dt_util.now().month) if z else None

    @property
    def extra_state_attributes(self):
        z = self.hub.data["zones"].get(self.zone_id) or {}
        log = self.hub.data.get("sun_log", {}).get(self.zone_id, {})
        last = sorted(log.items())[-7:]
        return {"area": z.get("area"), "window": Garden.zone_window(z, dt_util.now().month),
                "auto_measure_sensor": self.hub.data["settings"].get("zone_sensors", {}).get(self.zone_id),
                "last_7_days_measured": dict(last), "monthly_hours": z.get("monthly_hours")}
