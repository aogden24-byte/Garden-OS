"""Config and options flow for Garden OS."""
from __future__ import annotations

import voluptuous as vol

from homeassistant.config_entries import ConfigEntry, ConfigFlow, OptionsFlow
from homeassistant.core import callback
from homeassistant.helpers import selector

from .const import (CONF_ALLOW_WATERING, CONF_HUMIDITY_SENSOR, CONF_NOTIFY, CONF_RAIN_SENSOR, CONF_SOLAR_SENSOR,
                    CONF_TEMP_SENSOR, CONF_WIND_SENSOR, DEFAULT_SENSORS, DOMAIN)


class GardenOSConfigFlow(ConfigFlow, domain=DOMAIN):
    VERSION = 1

    async def async_step_user(self, user_input=None):
        if self._async_current_entries():
            return self.async_abort(reason="single_instance_allowed")
        if user_input is not None:
            return self.async_create_entry(title="Garden OS", data={}, options=_defaults(self.hass, user_input))
        return self.async_show_form(step_id="user", data_schema=vol.Schema({vol.Optional(CONF_ALLOW_WATERING, default=True): bool}))

    @staticmethod
    @callback
    def async_get_options_flow(config_entry: ConfigEntry) -> OptionsFlow:
        return GardenOSOptionsFlow()


def _defaults(hass, extra: dict) -> dict:
    opts = {k: next((e for e in cands if hass.states.get(e)), None) for k, cands in DEFAULT_SENSORS.items()}
    opts = {k: v for k, v in opts.items() if v}
    opts.update(extra)
    return opts


class GardenOSOptionsFlow(OptionsFlow):
    async def async_step_init(self, user_input=None):
        if user_input is not None:
            return self.async_create_entry(data=user_input)
        o = self.config_entry.options
        ent = lambda dc=None: selector.EntitySelector(selector.EntitySelectorConfig(domain="sensor", device_class=dc))

        def opt(key):
            return vol.Optional(key, description={"suggested_value": o.get(key)})
        schema = vol.Schema({
            opt(CONF_RAIN_SENSOR): ent("precipitation"),
            opt(CONF_TEMP_SENSOR): ent("temperature"),
            opt(CONF_HUMIDITY_SENSOR): ent("humidity"),
            opt(CONF_WIND_SENSOR): ent("wind_speed"),
            opt(CONF_SOLAR_SENSOR): ent("irradiance"),
            opt(CONF_NOTIFY): str,
            vol.Optional(CONF_ALLOW_WATERING, default=o.get(CONF_ALLOW_WATERING, True)): bool,
        })
        return self.async_show_form(step_id="init", data_schema=schema)
