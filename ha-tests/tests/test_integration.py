"""End-to-end tests: load Garden OS into a real Home Assistant (2026.12.3) instance."""
from __future__ import annotations

import pytest
from homeassistant.core import HomeAssistant
from homeassistant.helpers import llm
from homeassistant.setup import async_setup_component
from pytest_homeassistant_custom_component.common import MockConfigEntry, async_mock_service

DOMAIN = "garden_os"
OPEN_METEO = "https://api.open-meteo.com/v1/forecast"


@pytest.fixture(autouse=True)
def auto_enable(recorder_mock, enable_custom_integrations):
    """Recorder must start before the hass fixture, so it's requested first here."""
    yield


def _weather_payload():
    from datetime import date, timedelta
    start = date.today() - timedelta(days=21)
    days = [(start + timedelta(days=i)).isoformat() for i in range(31)]
    return {"daily_units": {"et0_fao_evapotranspiration": "inch"},
            "daily": {"time": days, "precipitation_sum": [0.0] * 31, "et0_fao_evapotranspiration": [0.12] * 31,
                      "temperature_2m_max": [78] * 31, "temperature_2m_min": [58] * 31, "precipitation_probability_max": [10] * 31}}


@pytest.fixture
async def setup(hass: HomeAssistant, aioclient_mock, hass_ws_client):
    aioclient_mock.get(OPEN_METEO, json=_weather_payload())
    hass.states.async_set("sensor.gw2000b_daily_rain_piezo", "0.35", {"unit_of_measurement": "in"})
    hass.states.async_set("switch.mist_control", "off")
    entry = MockConfigEntry(domain=DOMAIN, title="Garden OS", options={"allow_watering": True})
    entry.add_to_hass(hass)
    assert await hass.config_entries.async_setup(entry.entry_id)
    await hass.async_block_till_done()
    return entry


async def _ws(hass_ws_client, hass, msg):
    client = await hass_ws_client(hass)
    await client.send_json_auto_id(msg)
    return await client.receive_json()


async def test_setup_creates_entities(hass, setup):
    st = hass.states
    assert st.get("todo.garden_os_garden_actions") is not None
    assert st.get("calendar.garden_os_garden") is not None
    assert st.get("binary_sensor.garden_os_frost_risk_next_3_nights") is not None
    assert st.get("sensor.garden_os_rain_last_7_days") is not None
    # The four measured side-yard zones ship as defaults.
    zone_sensors = [s.entity_id for s in st.async_all("sensor") if s.entity_id.endswith("sun_this_month")]
    assert len(zone_sensors) == 4


async def test_ws_call_and_beds_become_entities(hass, setup, hass_ws_client):
    client = await hass_ws_client(hass)
    await client.send_json_auto_id({"type": "garden_os/call", "action": "add_bed", "params": {"name": "Back bed 1"}})
    r = await client.receive_json()
    assert r["success"], r
    await client.send_json_auto_id({"type": "garden_os/call", "action": "add_planting", "params": {"crop": "broccoli", "bed": "back bed", "quantity": 6}})
    assert (await client.receive_json())["success"]
    await hass.async_block_till_done()
    await hass.async_block_till_done()
    soil = hass.states.get("sensor.garden_os_back_bed_1_soil_water")
    assert soil is not None and soil.state not in ("unknown", "unavailable"), soil
    assert hass.states.get("binary_sensor.garden_os_back_bed_1_needs_water") is not None
    await client.send_json_auto_id({"type": "garden_os/call", "action": "status"})
    r = await client.receive_json()
    assert r["success"] and r["result"]["result"]["top_actions"]
    # Today's rain comes from the station sensor, not Open-Meteo.
    await client.send_json_auto_id({"type": "garden_os/call", "action": "weather"})
    w = (await client.receive_json())["result"]["result"]
    today = [d for d in w["past"] if d["rain_source"] == "station"]
    assert today and today[-1]["rain_in"] == 0.35
    # Bad input comes back as a clean error.
    await client.send_json_auto_id({"type": "garden_os/call", "action": "add_planting", "params": {"crop": "zzz", "bed": "back bed"}})
    r = await client.receive_json()
    assert not r["success"] and "No crop matches" in r["error"]["message"]


async def test_service_call_returns_response(hass, setup):
    res = await hass.services.async_call(DOMAIN, "call", {"action": "recommendations", "params": {"limit": 3}}, blocking=True, return_response=True)
    assert len(res["result"]) == 3
    await hass.services.async_call(DOMAIN, "call", {"action": "add_bed", "params": {"name": "Side bed"}}, blocking=True, return_response=True)
    res = await hass.services.async_call(DOMAIN, "log_water", {"bed": "Side bed", "inches": 0.5}, blocking=True, return_response=True)
    assert res["ok"] and res["inches"] == 0.5


async def test_todo_check_off_completes_action(hass, setup):
    await hass.async_block_till_done()
    items = await hass.services.async_call("todo", "get_items", {"entity_id": "todo.garden_os_garden_actions"}, blocking=True, return_response=True)
    first = items["todo.garden_os_garden_actions"]["items"][0]
    await hass.services.async_call("todo", "update_item", {"entity_id": "todo.garden_os_garden_actions", "item": first["uid"], "status": "completed"}, blocking=True)
    res = await hass.services.async_call(DOMAIN, "call", {"action": "actions", "params": {"include_done": True}}, blocking=True, return_response=True)
    assert next(a for a in res["result"] if a["id"] == first["uid"])["done"] is True


async def test_import_export_apply_subscribe(hass, setup, hass_ws_client):
    client = await hass_ws_client(hass)
    await client.send_json_auto_id({"type": "garden_os/export"})
    snap = (await client.receive_json())["result"]
    data = snap["data"]
    data["beds"]["b1"] = {"id": "b1", "name": "Imported bed", "latitude": 28.5115, "longitude": -81.3314, "width_ft": 4, "length_ft": 8,
                          "rotation_deg": 0, "is_raised": True, "notes": "", "soil_id": None, "zone_id": None}
    await client.send_json_auto_id({"type": "garden_os/import", "data": data})
    r = await client.receive_json()
    assert r["success"], r
    # A second import without replace is refused (protects existing data).
    await client.send_json_auto_id({"type": "garden_os/import", "data": data})
    assert (await client.receive_json())["error"]["code"] == "not_empty"
    await client.send_json_auto_id({"type": "garden_os/subscribe"})
    sub = await client.receive_json()
    assert sub["success"]
    await client.send_json_auto_id({"type": "garden_os/apply", "changes": [
        {"collection": "seeds", "id": "s1", "record": {"crop_id": "lettuce", "variety": "Buttercrunch", "quantity": 2, "unit": "packets", "packed_for_year": 2023}}]})
    msgs = [await client.receive_json(), await client.receive_json()]
    assert any(m.get("type") == "event" and m["event"]["revision"] > snap["revision"] for m in msgs)
    res = await hass.services.async_call(DOMAIN, "call", {"action": "seeds"}, blocking=True, return_response=True)
    assert res["result"][0]["variety"] == "Buttercrunch"


async def test_water_bed_runs_switch_and_logs(hass, setup, freezer):
    on = async_mock_service(hass, "switch", "turn_on")
    off = async_mock_service(hass, "switch", "turn_off")
    await hass.services.async_call(DOMAIN, "call", {"action": "add_bed", "params": {"name": "Mist bed"}}, blocking=True, return_response=True)
    await hass.services.async_call(DOMAIN, "call", {"action": "update_bed", "params": {"bed": "Mist bed", "water_switch": "switch.mist_control", "application_rate_in_per_hr": 1.2}},
                                   blocking=True, return_response=True)
    res = await hass.services.async_call(DOMAIN, "water_bed", {"bed": "Mist bed", "inches": 0.2}, blocking=True, return_response=True)
    assert res["minutes"] == 10.0 and len(on) == 1
    from datetime import timedelta
    from pytest_homeassistant_custom_component.common import async_fire_time_changed
    freezer.tick(timedelta(minutes=11))
    async_fire_time_changed(hass)
    await hass.async_block_till_done()
    assert len(off) == 1
    beds = await hass.services.async_call(DOMAIN, "call", {"action": "water_status"}, blocking=True, return_response=True)
    assert next(b for b in beds["result"] if b["bed"] == "Mist bed")["irrigation_7d_in"] > 0


async def test_llm_api_exposes_garden_tools(hass, setup):
    apis = {a.id for a in llm.async_get_apis(hass)}
    assert DOMAIN in apis
    ctx = llm.LLMContext(platform="test", context=None, language="en", assistant="conversation", device_id=None)
    inst = await llm.async_get_api(hass, DOMAIN, ctx)
    names = {t.name for t in inst.tools}
    assert {"garden_status", "garden_log_harvest", "garden_water_bed"} <= names
    res = await inst.async_call_tool(llm.ToolInput(tool_name="garden_crop_guide", tool_args={"crop": "okra"}))
    data = res.data if hasattr(res, "data") else res
    assert "Okra" in data["result"]["crop"]


async def test_plants_care_log_and_water_lines(hass, setup, hass_ws_client):
    """Trees and shrubs, the care log and water lines arrive from the Mac and drive advice here."""
    client = await hass_ws_client(hass)

    async def call(action, params=None):
        await client.send_json_auto_id({"type": "garden_os/call", "action": action, "params": params or {}})
        r = await client.receive_json()
        assert r["success"], r
        return r["result"]["result"]

    await client.send_json_auto_id({"type": "garden_os/export"})
    snap = (await client.receive_json())["result"]
    assert {"yard_plants", "care_events", "water_lines"} <= set(snap["collections"]) and snap["data"]["yard_plants"] == {}
    await call("add_bed", {"name": "Back bed 1"})
    await call("add_planting", {"crop": "kale", "bed": "back bed"})
    bed_id = next(iter((await call("beds"))))["id"]
    await client.send_json_auto_id({"type": "garden_os/apply", "changes": [
        {"collection": "yard_plants", "id": "p1", "record": {
            "name": "Tangelo", "catalog_id": "tangelo", "catalog_name": "Tangelo", "group": "Citrus", "kind": "tree", "deciduous": False,
            "latitude": 28.5116, "longitude": -81.3315, "height_ft": 12, "spread_ft": 10, "length_ft": 10, "rotation_deg": 0,
            "planted": None, "variety": "", "notes": "", "is_active": True, "created": "2026-12-23T12:00:00Z", "water_switch": "switch.mist_control"}},
        {"collection": "water_lines", "id": "w1", "record": {
            "name": "Side misters", "valve_entity": "switch.mist_control", "kind": "mister", "points": [[28.5115, -81.3314], [28.5116, -81.3314]],
            "rate_in_per_hr": 0.3, "created": "2026-12-23T12:00:00Z"}}]})
    assert (await client.receive_json())["success"]
    await client.send_json_auto_id({"type": "garden_os/call", "action": "update_bed", "params": {"bed": "back bed", "water_switch": "switch.mist_control"}})
    assert (await client.receive_json())["success"]

    plants = await call("yard_plants")
    assert plants[0]["name"] == "Tangelo" and plants[0]["feeding_months"] == ["Feb", "May", "Aug"]
    lines = await call("water_lines")
    assert lines[0]["beds"] == ["Back bed 1"] and lines[0]["plants"] == ["Tangelo"]

    # A pest report returns what to do and puts a to-do on the list; ticking it logs the treatment.
    r = await call("log_care", {"kind": "pest", "bed": "back bed", "crop": "kale", "pest": "aphid", "note": "undersides"})
    assert r["advice"]["do_first"] and "kale in Back bed 1" in r["about"]
    todo = next(a for a in await call("actions") if a["id"].startswith("treat-"))
    assert "aphid" in todo["title"].lower() and todo["phase_title"] == "Do today"
    await call("complete_action", {"id": todo["id"]})
    log = (await call("care_log"))["entries"]
    assert {e["kind"] for e in log} == {"pest", "treated"}
    assert not any(a["id"].startswith("treat-") for a in await call("actions"))
    await call("uncomplete_action", {"id": todo["id"]})
    assert len((await call("care_log"))["entries"]) == 1

    # Growth on a tree updates its height; a bed's care entries go when the bed does.
    r = await call("log_care", {"kind": "growth", "plant": "tangelo", "height_ft": 13})
    assert r["about"] == "the Tangelo" and (await call("yard_plants"))[0]["height_ft"] == 13
    await call("delete_bed", {"bed": "back bed", "confirm": True})
    assert [e["kind"] for e in (await call("care_log"))["entries"]] == ["growth"]
    assert bed_id


async def test_feeding_schedule_from_care_log():
    """Feeding to-dos follow planting dates and the last feeding logged, for crops and for trees."""
    from datetime import date
    from custom_components.garden_os.engine import api as API

    d = API.default_data(28.5115, -81.3314, "Home")
    d["beds"]["b"] = {"id": "b", "name": "Bed 1", "latitude": 28.5115, "longitude": -81.3314, "width_ft": 4, "length_ft": 8,
                      "rotation_deg": 0, "is_raised": True, "notes": "", "soil_id": None, "zone_id": None}
    d["plantings"]["k"] = {"id": "k", "crop_id": "kale", "variety": "", "date_planted": "2026-01-01", "quantity": 4, "is_active": True,
                           "harvest_ended": None, "yield_lbs": 0, "notes": "", "bed_id": "b"}
    d["yard_plants"]["t"] = {"id": "t", "name": "Tangelo", "catalog_id": "tangelo", "group": "Citrus", "kind": "tree", "latitude": 28.5116,
                             "longitude": -81.3315, "height_ft": 12, "spread_ft": 10, "length_ft": 10, "is_active": True}

    def ids(today):
        return [a["id"] for a in API.GardenAPI(d, [], today).g.actions()]
    assert not any(i.startswith("feed-") for i in ids(date(2026, 1, 15)))
    assert "feed-kale-2026-01-01-Bed 1-2026-01-22" in ids(date(2026, 1, 25))
    # February is a citrus feeding month.
    assert "feed-plant-t-2026-02" in ids(date(2026, 2, 3))
    api = API.GardenAPI(d, [], date(2026, 2, 3))
    api.call("complete_action", {"id": "feed-plant-t-2026-02"})
    assert not any(i.startswith("feed-plant") for i in ids(date(2026, 2, 20)))
    # The tree shades the bed beside it less than nothing: it is a shade caster now.
    assert len(api.g.casters) == 1
