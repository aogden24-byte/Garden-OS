"""Shared entity plumbing: one device ("Garden OS"), refresh on every data change, dynamic per-bed entities."""
from __future__ import annotations

from collections.abc import Callable

from homeassistant.core import callback
from homeassistant.helpers import entity_registry as er
from homeassistant.helpers.device_registry import DeviceInfo
from homeassistant.helpers.dispatcher import async_dispatcher_connect
from homeassistant.helpers.entity import Entity

from .const import DOMAIN, SIGNAL_UPDATED


class GardenEntity(Entity):
    _attr_has_entity_name = True
    _attr_should_poll = False

    def __init__(self, hub, key: str, name: str) -> None:
        self.hub = hub
        self._attr_unique_id = f"{hub.entry.entry_id}_{key}"
        self._attr_name = name
        self._attr_device_info = DeviceInfo(identifiers={(DOMAIN, hub.entry.entry_id)}, name="Garden OS",
                                            manufacturer="Garden OS", model="Home garden planner")

    async def async_added_to_hass(self) -> None:
        self.async_on_remove(async_dispatcher_connect(self.hass, SIGNAL_UPDATED, self._handle))

    @callback
    def _handle(self) -> None:
        self.async_write_ha_state()


def track_beds(hass, hub, async_add, factory: Callable[[dict], list[Entity]], platform: str) -> Callable[[], None]:
    """Add entities for new beds and remove ones whose bed was deleted."""
    known: dict[str, list[Entity]] = {}

    @callback
    def sync() -> None:
        beds = hub.data["beds"]
        new = []
        for bid, bed in beds.items():
            if bid not in known:
                ents = factory(bed)
                known[bid] = ents
                new += ents
        if new:
            async_add(new)
        reg = er.async_get(hass)
        for bid in [b for b in known if b not in beds]:
            for e in known.pop(bid):
                if e.entity_id and reg.async_get(e.entity_id):
                    reg.async_remove(e.entity_id)
    sync()
    return async_dispatcher_connect(hass, SIGNAL_UPDATED, sync)
