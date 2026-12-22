"""Constants for Garden OS."""
DOMAIN = "garden_os"
STORAGE_KEY = "garden_os.data"
STORAGE_VERSION = 1
SIGNAL_UPDATED = "garden_os_updated"
EVENT_UPDATED = "garden_os_updated"

CONF_RAIN_SENSOR = "rain_sensor"          # daily-resetting rain total (in), e.g. sensor.gw2000b_daily_rain_piezo
CONF_TEMP_SENSOR = "temperature_sensor"
CONF_HUMIDITY_SENSOR = "humidity_sensor"
CONF_WIND_SENSOR = "wind_sensor"
CONF_SOLAR_SENSOR = "solar_sensor"        # irradiance W/m²
CONF_NOTIFY = "notify_service"            # e.g. notify.mobile_app_iphone
CONF_ALLOW_WATERING = "allow_watering"

# Your station first, then fall back to anything similar that exists.
DEFAULT_SENSORS = {
    CONF_RAIN_SENSOR: ["sensor.gw2000b_daily_rain_piezo", "sensor.kflorlan1254_precipitation_today"],
    CONF_TEMP_SENSOR: ["sensor.gw2000b_outdoor_temperature", "sensor.kflorlan1254_temperature"],
    CONF_HUMIDITY_SENSOR: ["sensor.gw2000b_humidity", "sensor.kflorlan1254_relative_humidity"],
    CONF_WIND_SENSOR: ["sensor.gw2000b_wind_speed"],
    # The KFLORLAN1254 radiation sensor sits in open sun; the GW2000B reads far lower in the afternoon (shaded).
    CONF_SOLAR_SENSOR: ["sensor.kflorlan1254_solar_radiation", "sensor.gw2000b_solar_radiation"],
}

# Solar-panel power sensors that measure each side-yard sun zone (from the NE side-yard sun profile).
DEFAULT_ZONE_SENSORS = {
    "Fence panels (NW end & middle)": "sensor.aferiy_solar_input",
    "Fence SE end": "sensor.datouboss_inverter_pv2_power_reported",
}
MAX_WATERING_MINUTES = 60
