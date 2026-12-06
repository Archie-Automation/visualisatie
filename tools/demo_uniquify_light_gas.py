#!/usr/bin/env python3
"""Give every demo light its own GAs so switching one lamp does not move others.

First claimant of a GA keeps it (so existing scene actions still hit a real
device). Later devices that shared the same address get a fresh demo GA in
the 9/x/y range. Empty GA maps are filled.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ASSET = ROOT / "app" / "assets" / "demo" / "house.json"
DART = ROOT / "app" / "lib" / "src" / "demo" / "demo_house_json.dart"

LIGHT_TYPES = {
    "light_switch",
    "light_dimmer",
    "switch_actuator",
    "rgb",
    "rgbw",
    "rgbw_ww",
}

ROLE_SETS = {
    "light_switch": ["switch", "switch_status"],
    "switch_actuator": ["switch", "switch_status"],
    "light_dimmer": ["switch", "switch_status", "dim_value", "dim_status"],
    "rgb": ["switch", "switch_status", "r", "g", "b"],
    "rgbw": ["switch", "switch_status", "r", "g", "b", "w"],
    "rgbw_ww": ["switch", "switch_status", "r", "g", "b", "w", "ww", "cw"],
}


def iter_devices(house: dict):
    for d in house.get("devices") or []:
        if isinstance(d, dict):
            yield d
    for floor in house.get("floors") or []:
        for room in floor.get("rooms") or []:
            for d in room.get("devices") or []:
                if isinstance(d, dict):
                    yield d


def collect_used_gas(house: dict) -> set[str]:
    used: set[str] = set()

    def walk(node):
        if isinstance(node, dict):
            for k, v in node.items():
                if k in ("ga", "statusGa") and isinstance(v, str) and "/" in v:
                    used.add(v)
                elif k == "ga" and isinstance(v, dict):
                    for gv in v.values():
                        if isinstance(gv, str) and "/" in gv:
                            used.add(gv)
                else:
                    walk(v)
        elif isinstance(node, list):
            for item in node:
                walk(item)

    walk(house)
    return used


def next_free(used: set[str], counter: list[int]) -> str:
    while True:
        main = 1 + (counter[0] // 200)
        sub = 1 + (counter[0] % 200)
        counter[0] += 1
        ga = f"9/{main}/{sub}"
        if ga not in used:
            used.add(ga)
            return ga


def uniquify_lights(house: dict) -> int:
    used = collect_used_gas(house)
    counter = [0]
    # GA -> device id that currently owns it (first wins).
    claim: dict[str, str] = {}
    reassigned = 0

    for d in iter_devices(house):
        t = d.get("type")
        if t not in LIGHT_TYPES:
            continue
        did = str(d.get("id") or "")
        roles = ROLE_SETS.get(t, ["switch", "switch_status"])
        ga = d.get("ga")
        if not isinstance(ga, dict):
            ga = {}
        new_ga: dict[str, str] = {
            k: v for k, v in ga.items() if not (isinstance(v, str) and "/" in v)
        }

        def take(preferred: str | None) -> str:
            nonlocal reassigned
            if (
                isinstance(preferred, str)
                and "/" in preferred
                and claim.get(preferred) in (None, did)
            ):
                claim[preferred] = did
                used.add(preferred)
                return preferred
            fresh = next_free(used, counter)
            claim[fresh] = did
            reassigned += 1
            return fresh

        switch = take(ga.get("switch") if isinstance(ga.get("switch"), str) else None)
        new_ga["switch"] = switch

        if "switch_status" in roles:
            st_pref = ga.get("switch_status")
            # Same-as-switch status is fine if nobody else claimed it.
            if st_pref == switch or not isinstance(st_pref, str):
                new_ga["switch_status"] = switch
                claim[switch] = did
            else:
                new_ga["switch_status"] = take(st_pref)

        if "dim_value" in roles:
            dim = take(ga.get("dim_value") if isinstance(ga.get("dim_value"), str) else None)
            new_ga["dim_value"] = dim
            dst_pref = ga.get("dim_status")
            if dst_pref == dim or not isinstance(dst_pref, str):
                new_ga["dim_status"] = dim
            else:
                new_ga["dim_status"] = take(dst_pref)

        for role in roles:
            if role in new_ga:
                continue
            pref = ga.get(role) if isinstance(ga.get(role), str) else None
            new_ga[role] = take(pref)

        d["ga"] = new_ga

    return reassigned


def assert_unique_switch_gas(house: dict) -> None:
    seen: dict[str, str] = {}
    for d in iter_devices(house):
        if d.get("type") not in LIGHT_TYPES:
            continue
        ga = d.get("ga") or {}
        sw = ga.get("switch") if isinstance(ga, dict) else None
        if not isinstance(sw, str) or "/" not in sw:
            raise SystemExit(f"device {d.get('id')} ({d.get('name')}) missing switch GA")
        if sw in seen:
            raise SystemExit(
                f"shared switch GA {sw}: {seen[sw]} and {d.get('id')}"
            )
        seen[sw] = str(d.get("id"))


def load_house() -> dict:
    if ASSET.is_file():
        return json.loads(ASSET.read_text(encoding="utf-8"))
    raw = DART.read_text(encoding="utf-8")
    m = re.search(r"r'''(\{.*\})'''", raw, re.S)
    if not m:
        raise SystemExit("no demo json found")
    return json.loads(m.group(1))


def write_house(house: dict) -> None:
    ASSET.parent.mkdir(parents=True, exist_ok=True)
    ASSET.write_text(
        json.dumps(house, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    compact = json.dumps(house, ensure_ascii=False, separators=(",", ":"))
    if "'''" in compact:
        raise SystemExit("JSON contains triple-quote")
    DART.write_text(
        "// GENERATED — unique demo light GAs; run tools/demo_uniquify_light_gas.py\n"
        f"const String kDemoHouseJson = r'''{compact}''';\n",
        encoding="utf-8",
    )


def main() -> None:
    # Always start from the Dart string if we already uniquified the asset once
    # in a broken way — prefer asset if present (current source of truth).
    house = load_house()
    n = uniquify_lights(house)
    assert_unique_switch_gas(house)
    write_house(house)
    print(f"reassigned roles: {n}")
    print(f"wrote {ASSET}")
    print(f"wrote {DART}")


if __name__ == "__main__":
    main()
