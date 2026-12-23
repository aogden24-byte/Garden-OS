"""Garden OS for Home Assistant: the system of record for the Garden OS Mac app, plus entities, actions and
Claude/LLM tools. All data lives in Home Assistant storage (.storage/garden_os.data) and is included in backups."""
from __future__ import annotations

import logging
from typing import Any

import voluptuous as vol

from homeassistant.components import websocket_api
from homeassistant.config_entries import ConfigEntry
from homeassistant.const import Platform
from homeassistant.core import HomeAssistant, ServiceCall, ServiceResponse, SupportsResponse, callback
from homeassistant.exceptions import HomeAssistantError
from homeassistant.helpers import llm

from .const import DOMAIN
from .coordinator import GardenHub
from .engine import api as API

_LOGGER = logging.getLogger(__name__)
PLATFORMS = [Platform.SENSOR, Platform.BINARY_SENSOR, Platform.TODO, Platform.CALENDAR]
TYPE_MAP = {"string": str, "number": vol.Coerce(float), "integer": vol.Coerce(int), "boolean": bool}


def hub(hass: HomeAssistant) -> GardenHub:
    entries = hass.config_entries.async_loaded_entries(DOMAIN)
    if not entries:
        raise HomeAssistantError("Garden OS is not set up")
    return entries[0].runtime_data


async def async_setup(hass: HomeAssistant, config) -> bool:
    for cmd in (ws_call, ws_export, ws_import, ws_apply, ws_subscribe, ws_catalog):
        websocket_api.async_register_command(hass, cmd)
    return True


async def async_setup_entry(hass: HomeAssistant, entry: ConfigEntry) -> bool:
    h = GardenHub(hass, entry)
    await h.async_setup()
    entry.runtime_data = h
    _register_services(hass)
    entry.async_on_unload(llm.async_register_api(hass, GardenLLMAPI(hass=hass, id=DOMAIN, name="Garden OS")))
    await hass.config_entries.async_forward_entry_setups(entry, PLATFORMS)
    entry.async_on_unload(entry.add_update_listener(_options_updated))
    return True


async def _options_updated(hass: HomeAssistant, entry: ConfigEntry) -> None:
    await hass.config_entries.async_reload(entry.entry_id)


async def async_unload_entry(hass: HomeAssistant, entry: ConfigEntry) -> bool:
    ok = await hass.config_entries.async_unload_platforms(entry, PLATFORMS)
    if ok:
        await entry.runtime_data.async_unload()
    return ok


async def _run(hass: HomeAssistant, action: str, params: dict) -> Any:
    try:
        return await hub(hass).async_call(action, params)
    except API.APIError as err:
        raise HomeAssistantError(str(err)) from err


# --- Actions (services) --------------------------------------------------------------

def _register_services(hass: HomeAssistant) -> None:
    if hass.services.has_service(DOMAIN, "call"):
        return

    async def call(sc: ServiceCall) -> ServiceResponse:
        res = await _run(hass, sc.data["action"], dict(sc.data.get("params") or {}))
        return {"result": res}

    hass.services.async_register(DOMAIN, "call", call, schema=vol.Schema({vol.Required("action"): str, vol.Optional("params"): dict}),
                                 supports_response=SupportsResponse.ONLY)

    def simple(action: str, schema: dict):
        async def handler(sc: ServiceCall) -> ServiceResponse:
            res = await _run(hass, action, dict(sc.data))
            return res if sc.return_response else None
        hass.services.async_register(DOMAIN, action, handler, schema=vol.Schema(schema), supports_response=SupportsResponse.OPTIONAL)

    simple("log_water", {vol.Required("bed"): str, vol.Required("inches"): vol.Coerce(float), vol.Optional("date"): str})
    simple("log_rain", {vol.Required("inches"): vol.Coerce(float), vol.Optional("date"): str})
    simple("log_harvest", {vol.Required("crop"): str, vol.Optional("bed"): str, vol.Required("lbs"): vol.Coerce(float), vol.Optional("date"): str})
    simple("add_planting", {vol.Required("crop"): str, vol.Required("bed"): str, vol.Optional("variety"): str,
                            vol.Optional("quantity"): vol.Coerce(int), vol.Optional("date"): str, vol.Optional("seed_used"): vol.Coerce(float)})
    simple("complete_action", {vol.Required("id"): str})
    simple("water_bed", {vol.Required("bed"): str, vol.Optional("minutes"): vol.Coerce(float), vol.Optional("inches"): vol.Coerce(float)})

    async def refresh(sc: ServiceCall) -> ServiceResponse:
        h = hub(hass)
        await h.async_refresh_weather()
        sun = await h.async_measure_zone_sun()
        return {"weather_days": len(h.weather), "sources": h.weather_meta, "zone_sun_updated": sun} if sc.return_response else None
    hass.services.async_register(DOMAIN, "refresh", refresh, supports_response=SupportsResponse.OPTIONAL)


# --- WebSocket commands (used by the Mac app) -------------------------------------------

@websocket_api.websocket_command({vol.Required("type"): "garden_os/call", vol.Required("action"): str, vol.Optional("params", default={}): dict})
@websocket_api.async_response
async def ws_call(hass, connection, msg):
    try:
        connection.send_result(msg["id"], {"result": await hub(hass).async_call(msg["action"], msg["params"])})
    except (API.APIError, HomeAssistantError) as err:
        connection.send_error(msg["id"], "garden_error", str(err))


@websocket_api.websocket_command({vol.Required("type"): "garden_os/catalog"})
@callback
def ws_catalog(hass, connection, msg):
    connection.send_result(msg["id"], {"tools": [{"name": n, "description": d, "params": p, "required": r} for n, d, p, r in API.CATALOG]})


@websocket_api.websocket_command({vol.Required("type"): "garden_os/export"})
@callback
def ws_export(hass, connection, msg):
    connection.send_result(msg["id"], hub(hass).snapshot())


@websocket_api.websocket_command({vol.Required("type"): "garden_os/import", vol.Required("data"): dict, vol.Optional("replace", default=False): bool})
@websocket_api.async_response
async def ws_import(hass, connection, msg):
    h = hub(hass)
    has_data = any(h.data.get(c) for c in ("beds", "plantings", "seeds", "expenses", "harvests"))
    if has_data and not msg["replace"]:
        connection.send_error(msg["id"], "not_empty", "Home Assistant already has Garden OS data. Pass replace=true to overwrite it.")
        return
    missing = [c for c in API.CORE_COLLECTIONS if c not in msg["data"]]
    if missing:
        connection.send_error(msg["id"], "invalid", f"Import is missing collections: {', '.join(missing)}")
        return
    connection.send_result(msg["id"], {"revision": await h.async_import(msg["data"])})


@websocket_api.websocket_command({vol.Required("type"): "garden_os/apply", vol.Required("changes"): list, vol.Optional("sections"): dict})
@websocket_api.async_response
async def ws_apply(hass, connection, msg):
    try:
        rev = await hub(hass).async_apply(msg["changes"], msg.get("sections"))
        connection.send_result(msg["id"], {"revision": rev})
    except (KeyError, ValueError) as err:
        connection.send_error(msg["id"], "invalid", str(err))


@websocket_api.websocket_command({vol.Required("type"): "garden_os/subscribe"})
@callback
def ws_subscribe(hass, connection, msg):
    h = hub(hass)

    @callback
    def forward(revision: int) -> None:
        connection.send_message(websocket_api.event_message(msg["id"], {"revision": revision}))
    connection.subscriptions[msg["id"]] = h.add_listener(forward)
    connection.send_result(msg["id"], {"revision": h.revision})


# --- LLM / MCP tools -----------------------------------------------------------------------

WRITE_DESTRUCTIVE = {"delete_bed", "water_bed"}


class GardenTool(llm.Tool):
    integration = DOMAIN

    def __init__(self, name: str, description: str, params: dict, required: list[str]) -> None:
        self.action = name
        self.name = f"garden_{name}"
        self.title = name.replace("_", " ").capitalize()
        self.description = description
        self.parameters = vol.Schema({(vol.Required(k) if k in required else vol.Optional(k)): TYPE_MAP.get(t, str) for k, t in params.items()})
        ro = name in API.READ_ONLY
        self.annotations = llm.ToolAnnotations(read_only=ro, destructive=name in WRITE_DESTRUCTIVE, idempotent=ro, open_world=name == "water_bed")

    async def async_call(self, hass, tool_input: llm.ToolInput, llm_context: llm.LLMContext):
        try:
            res = await hub(hass).async_call(self.action, dict(tool_input.tool_args))
            return llm.ToolResult(data={"result": res})
        except (API.APIError, HomeAssistantError) as err:
            return llm.ToolResult(data={"error": str(err)}, error=True)


class GardenLLMAPI(llm.API):
    async def async_get_api_instance(self, llm_context: llm.LLMContext) -> llm.APIInstance:
        return llm.APIInstance(
            api=self,
            api_prompt=("Garden OS tools manage the user's home vegetable garden in Orlando, FL (Central Florida's main season is "
                        "Sep–May). Call garden_status first for weather, alerts, per-bed water needs and the ordered to-do list. "
                        "Log what the user reports (watering, harvests, rain, plantings, spending) with the matching tool. "
                        "Crop and bed names match loosely. Confirm with the user before garden_delete_bed or garden_water_bed. "
                        "Keep replies short; the user is often outside on a phone."),
            llm_context=llm_context,
            tools=[GardenTool(*c) for c in API.CATALOG],
        )
