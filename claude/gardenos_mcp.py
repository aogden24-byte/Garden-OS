#!/usr/bin/env python3
"""Garden OS MCP server (stdio, standard library only).

Exposes every Garden OS action as an MCP tool by forwarding calls to the app's
local bridge (127.0.0.1, token-protected). The tool list comes from the running
app, so new app features appear here automatically. If the app isn't running,
it is launched in the background.
"""
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request

BUNDLE_ID = "com.rpdockery.gardenos"
# Home Assistant backend (preferred): set GARDENOS_HA_URL; the token is read from the macOS Keychain
# (security add-generic-password -a garden-os -s home-assistant -w).
HA_URL = os.environ.get("GARDENOS_HA_URL", "").rstrip("/")
CONFIG = os.path.expanduser(
    "~/Library/Containers/com.rpdockery.gardenos/Data/Library/Application Support/claude-bridge.json")
SUPPORTED_PROTOCOLS = ["2025-06-18", "2025-03-26", "2024-11-05"]
TYPE_MAP = {"string": "string", "number": "number", "integer": "integer", "boolean": "boolean"}

_catalog = None


def log(*a):
    print("[gardenos-mcp]", *a, file=sys.stderr, flush=True)


def load_config():
    with open(CONFIG) as f:
        return json.load(f)


def request(path, body=None, timeout=30):
    cfg = load_config()
    req = urllib.request.Request(
        f"http://127.0.0.1:{cfg['port']}{path}",
        data=None if body is None else json.dumps(body).encode(),
        method="GET" if body is None else "POST",
        headers={"X-GardenOS-Token": cfg["token"], "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:  # app returns JSON errors with 4xx codes
        return json.loads(e.read() or b'{"ok": false, "error": "HTTP error"}')


def ha_token():
    r = subprocess.run(["security", "find-generic-password", "-a", "garden-os", "-s", "home-assistant", "-w"], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else None


def ha_call(action, params, timeout=45):
    """Call the Garden OS integration through HA's REST API (garden_os.call returns data)."""
    token = ha_token()
    if not token:
        raise RuntimeError("No Home Assistant token in the Keychain (account garden-os, service home-assistant).")
    req = urllib.request.Request(f"{HA_URL}/api/services/garden_os/call?return_response",
                                 data=json.dumps({"action": action, "params": params or {}}).encode(), method="POST",
                                 headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return True, json.loads(r.read())["service_response"]["result"]
    except urllib.error.HTTPError as e:
        body = e.read().decode(errors="replace")
        try:
            msg = json.loads(body).get("message", body)
        except ValueError:
            msg = body
        return False, msg[:500] or f"HTTP {e.code}"


def use_ha():
    return bool(HA_URL)


def ensure_app():
    """Make sure Garden OS is running and its bridge answers; launch it if needed."""
    for attempt in range(2):
        try:
            if request("/health", timeout=3).get("ok"):
                return None
        except (OSError, ValueError, KeyError):
            pass
        if attempt == 0:
            log("Garden OS not reachable; launching it")
            subprocess.run(["open", "-g", "-b", BUNDLE_ID], capture_output=True)
            for _ in range(40):
                time.sleep(0.5)
                try:
                    if request("/health", timeout=2).get("ok"):
                        return None
                except (OSError, ValueError, KeyError):
                    continue
    return ("Garden OS isn't reachable. Open the Garden OS app on the Mac and make sure "
            "Settings → Claude → 'Allow Claude to use Garden OS' is on.")


def tools():
    global _catalog
    if _catalog is None:
        if use_ha():
            ok, res = ha_call("catalog", {})
            if not ok:
                return [{"name": "status", "description": f"Home Assistant unreachable: {res}", "inputSchema": {"type": "object", "properties": {}}}]
            _catalog = res
        else:
            err = ensure_app()
            if err:
                return [{"name": "status", "description": err, "inputSchema": {"type": "object", "properties": {}}}]
            _catalog = request("/catalog").get("tools", [])
    out = []
    for t in _catalog:
        props = {}
        for k, desc in t["params"].items():
            kind = desc.split()[0]
            props[k] = {"type": TYPE_MAP.get(kind, "string")}
            if " " in desc:
                props[k]["description"] = desc
        schema = {"type": "object", "properties": props}
        if t["required"]:
            schema["required"] = t["required"]
        out.append({"name": t["name"], "description": t["description"], "inputSchema": schema})
    return out


def call(name, args):
    if use_ha():
        try:
            ok, res = ha_call(name, args)
        except (OSError, RuntimeError) as e:
            return f"Error: Home Assistant unreachable ({e})", True
        return (json.dumps(res, indent=1, ensure_ascii=False), False) if ok else (f"Error: {res}", True)
    err = ensure_app()
    if err:
        return err, True
    r = request(f"/api/{name}", args or {})
    if r.get("ok"):
        return json.dumps(r.get("result"), indent=1, ensure_ascii=False), False
    return f"Error: {r.get('error', 'unknown')}", True


def reply(id_, result=None, error=None):
    msg = {"jsonrpc": "2.0", "id": id_}
    if error:
        msg["error"] = error
    else:
        msg["result"] = result
    sys.stdout.write(json.dumps(msg) + "\n")
    sys.stdout.flush()


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except ValueError:
            continue
        method, id_ = msg.get("method"), msg.get("id")
        params = msg.get("params") or {}
        if id_ is None:  # notifications need no reply
            continue
        try:
            if method == "initialize":
                asked = params.get("protocolVersion")
                reply(id_, {
                    "protocolVersion": asked if asked in SUPPORTED_PROTOCOLS else SUPPORTED_PROTOCOLS[0],
                    "capabilities": {"tools": {"listChanged": False}},
                    "serverInfo": {"name": "gardenos", "version": "1.0"},
                    "instructions": ("Garden OS: the user's home garden planner (Orlando FL). Call 'status' first for "
                                     "today's weather, water needs and ordered actions. Crop and bed names are matched "
                                     "loosely. Confirm before deleting or bulk-changing data."),
                })
            elif method == "ping":
                reply(id_, {})
            elif method == "tools/list":
                reply(id_, {"tools": tools()})
            elif method == "tools/call":
                text, is_err = call(params.get("name"), params.get("arguments") or {})
                reply(id_, {"content": [{"type": "text", "text": text}], "isError": is_err})
            else:
                reply(id_, error={"code": -32601, "message": f"Method not found: {method}"})
        except Exception as e:  # never crash the stdio loop
            log("error", repr(e))
            reply(id_, error={"code": -32603, "message": str(e)})


if __name__ == "__main__":
    main()
