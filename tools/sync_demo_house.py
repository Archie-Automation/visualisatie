#!/usr/bin/env python3
"""Sanitize config/house.json into the Flutter demo house asset + Dart string."""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
# Voorkeur: verse dump van de NUC (config/house.live.json), anders house.json.
LIVE = ROOT / "config" / "house.live.json"
SRC = LIVE if LIVE.is_file() else ROOT / "config" / "house.json"
ASSET = ROOT / "app" / "assets" / "demo" / "house.json"
DART = ROOT / "app" / "lib" / "src" / "demo" / "demo_house_json.dart"


def _strip_demo_only(devices: list | None) -> list:
    """Apparaten die in de echte woning mogen, maar niet in de demo."""
    out: list = []
    for d in devices or []:
        if not isinstance(d, dict):
            continue
        name = (d.get("name") or "").strip().lower()
        # Afzuigkap hoort niet in de prospect-demo.
        if name == "afzuigkap" or d.get("id") == "dev-kitchen-hood":
            continue
        out.append(d)
    return out


def walk_devices(devices: list | None) -> None:
    for d in devices or []:
        if not isinstance(d, dict):
            continue
        sonos = d.get("sonos")
        if isinstance(sonos, dict):
            sonos["host"] = "127.0.0.1"
        bluesound = d.get("bluesound")
        if isinstance(bluesound, dict):
            bluesound["host"] = "127.0.0.1"
        camera = d.get("camera")
        if isinstance(camera, dict):
            camera["rtsp"] = ""
            camera.pop("username", None)
            camera.pop("password", None)


def main() -> None:
    data = json.loads(SRC.read_text(encoding="utf-8"))

    knx = data.get("knx") or {}
    gateway = knx.get("gateway")
    if isinstance(gateway, dict):
        gateway["host"] = "127.0.0.1"
    data["knx"] = knx

    for cam in data.get("cameras") or []:
        c = cam.get("camera")
        if isinstance(c, dict):
            c["rtsp"] = ""
            c.pop("username", None)
            c.pop("password", None)

    for ic in data.get("intercoms") or []:
        i = ic.get("intercom")
        if isinstance(i, dict):
            i["rtsp"] = ""
            for k in list(i.keys()):
                lk = k.lower()
                if any(x in lk for x in ("pass", "user", "token", "secret")):
                    i[k] = ""

    for floor in data.get("floors") or []:
        for room in floor.get("rooms") or []:
            room["devices"] = _strip_demo_only(room.get("devices"))
            walk_devices(room.get("devices"))
    data["devices"] = _strip_demo_only(data.get("devices"))
    walk_devices(data.get("devices"))

    lutron = data.get("lutron")
    if isinstance(lutron, dict):
        lutron["bridgeHost"] = ""
        tel = lutron.get("telnet")
        if isinstance(tel, dict):
            tel["host"] = ""
            tel["username"] = ""
            tel["password"] = ""

    users = []
    for u in data.get("users") or []:
        if not isinstance(u, dict):
            continue
        users.append(
            {
                "id": u.get("id", "user-demo"),
                "username": u.get("username", "demo"),
                "role": u.get("role", "user"),
                "displayName": u.get("displayName")
                or u.get("username")
                or "Demo",
            }
        )
    if not users:
        users = [
            {
                "id": "user-demo",
                "username": "demo",
                "role": "admin",
                "displayName": "Demo",
            }
        ]
    data["users"] = users

    # Energy is demo-only overlay so Systemen shows live-looking values.
    data["energy"] = {
        "enabled": True,
        "knx": {
            "gridPowerGa": "10/0/1",
            "solarPowerGa": "10/0/2",
            "housePowerGa": "10/0/3",
            "importEnergyGa": "10/0/4",
            "exportEnergyGa": "10/0/5",
            "solarEnergyGa": "10/0/6",
            "gasGa": "10/0/7",
            "batteryPowerGa": "10/0/8",
            "batterySocGa": "10/0/9",
        },
    }

    # Live house may share one GA across many lights; demo must not, otherwise
    # tapping one lamp flips the others. First claimant keeps the address.
    from demo_uniquify_light_gas import assert_unique_switch_gas, uniquify_lights

    n = uniquify_lights(data)
    assert_unique_switch_gas(data)
    print(f"uniquified light GAs ({n} reassigned roles)")

    ASSET.parent.mkdir(parents=True, exist_ok=True)
    ASSET.write_text(
        json.dumps(data, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    compact = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    if "'''" in compact:
        raise SystemExit("JSON contains triple-quote; cannot embed as raw string")
    DART.write_text(
        "// GENERATED from config/house.json — run tools/sync_demo_house.py\n"
        f"const String kDemoHouseJson = r'''{compact}''';\n",
        encoding="utf-8",
    )

    print(f"source {SRC}")
    print(f"wrote {ASSET} ({ASSET.stat().st_size} bytes)")
    print(f"wrote {DART} ({DART.stat().st_size} bytes)")
    print(
        "buildings:",
        [b.get("name") for b in data.get("buildings") or []],
    )
    print("floors:", [f.get("name") for f in data.get("floors") or []])
    print(
        "rooms:",
        [
            r.get("name")
            for f in data.get("floors") or []
            for r in f.get("rooms") or []
        ],
    )


if __name__ == "__main__":
    main()
