"""Per-bed 'needs water' and garden frost-risk binary sensors."""
from __future__ import annotations

from homeassistant.components.binary_sensor import BinarySensorDeviceClass, BinarySensorEntity

from .entities import GardenEntity, track_beds


async def async_setup_entry(hass, entry, async_add):
    hub = entry.runtime_data
    async_add([FrostRisk(hub)])
    entry.async_on_unload(track_beds(hass, hub, async_add, lambda b: [NeedsWater(hub, b)], "binary_sensor"))


class NeedsWater(GardenEntity, BinarySensorEntity):
    _attr_device_class = BinarySensorDeviceClass.PROBLEM
    _attr_icon = "mdi:watering-can"

    def __init__(self, hub, bed):
        super().__init__(hub, f"bed_{bed['id']}_needs_water", f"{bed['name']} needs water")
        self.bed_id = bed["id"]

    @property
    def available(self):
        return self.bed_id in self.hub.data["beds"]

    @property
    def is_on(self):
        s = self.hub.view["water"].get(self.bed_id)
        return bool(s) and s["action"] == "waterNow"

    @property
    def extra_state_attributes(self):
        bed = self.hub.data["beds"].get(self.bed_id)
        s = self.hub.view["water"].get(self.bed_id)
        if not bed or not s:
            return None
        return {"apply_inches": round(s["apply_in"], 2), "advice": s["advice"], "water_switch": bed.get("water_switch"),
                "application_rate_in_per_hr": bed.get("application_rate_in_per_hr")}


class FrostRisk(GardenEntity, BinarySensorEntity):
    _attr_device_class = BinarySensorDeviceClass.COLD

    def __init__(self, hub):
        super().__init__(hub, "frost_risk", "Frost risk (next 3 nights)")

    def _coldest(self):
        return self.hub.view.get("coldest")

    @property
    def is_on(self):
        c = self._coldest()
        return bool(c) and c["low_f"] <= 36

    @property
    def extra_state_attributes(self):
        c = self._coldest()
        return {"coldest_night": c["date"].isoformat(), "low_f": round(c["low_f"])} if c else None
