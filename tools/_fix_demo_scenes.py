"""Rewrite Welkom Thuis + Woning verlaten; drop broken demo scenes."""
from __future__ import annotations

import json
from pathlib import Path

DART = Path("app/lib/src/demo/demo_house_json.dart")
LIGHT_TYPES = {"light_dimmer", "light_switch", "rgbw_ww", "rgbw", "light"}
OUTDOOR_HINTS = ("tuin", "terras", "buiten")
WELCOME_ROOMS = {"woonkamer", "hal", "woonruimte", "keuken"}


def is_outdoor(room_name: str) -> bool:
    n = room_name.lower()
    return any(h in n for h in OUTDOOR_HINTS)


def is_welcome_room(room_name: str) -> bool:
    return room_name.lower() in WELCOME_ROOMS


def collect_lights(cfg: dict):
    indoor_off = []
    outdoor_on = []
    welcome_on = []
    seen_sw = set()

    def add_switch(bucket, sw, on: bool, delay=None):
        if not sw or sw in seen_sw and on is False:
            # still allow welcome on even if previously listed for off
            pass
        key = (sw, on)
        if key in seen_sw:
            return
        seen_sw.add(key)
        a = {"ga": sw, "role": "switch", "value": on}
        if delay is not None:
            a["delayMs"] = delay
        bucket.append(a)

    for fl in cfg["floors"]:
        for r in fl["rooms"]:
            rn = r.get("name") or ""
            out = is_outdoor(rn)
            welcome = is_welcome_room(rn)
            for d in r.get("devices", []):
                t = d.get("type") or ""
                if t not in LIGHT_TYPES and "light" not in t and t != "rgbw_ww":
                    continue
                ga = d.get("ga") or {}
                sw = ga.get("switch")
                if not sw:
                    continue
                dim = ga.get("dim_value")
                if out:
                    add_switch(outdoor_on, sw, True)
                elif welcome:
                    add_switch(welcome_on, sw, True)
                    if dim:
                        welcome_on.append(
                            {
                                "ga": dim,
                                "role": "dim_value",
                                "value": 35,
                                "delayMs": 150,
                            }
                        )
                else:
                    add_switch(indoor_off, sw, False)
                    # zero rgb channels when present (hall strip style)
                    for ch in ("r", "g", "b", "w"):
                        if ga.get(ch):
                            indoor_off.append(
                                {"ga": ga[ch], "role": "byte", "value": 0}
                            )

    # Deduplicate switch-off list by ga (last wins for same ga)
    def dedupe_actions(actions):
        by_ga = {}
        ordered = []
        for a in actions:
            ga = a["ga"]
            # keep dims always; for switch keep one
            if a["role"] == "switch":
                if ga in by_ga:
                    # replace
                    idx = by_ga[ga]
                    ordered[idx] = a
                else:
                    by_ga[ga] = len(ordered)
                    ordered.append(a)
            else:
                ordered.append(a)
        return ordered

    return (
        dedupe_actions(indoor_off),
        dedupe_actions(outdoor_on),
        dedupe_actions(welcome_on),
    )


def main():
    text = DART.read_text(encoding="utf-8")
    start = text.index("r'''") + 4
    end = text.rindex("'''")
    cfg = json.loads(text[start:end])

    indoor_off, outdoor_on, welcome_on = collect_lights(cfg)

    # Welkom: other indoor off, then welcome rooms on + music
    welkom_actions = []
    # Off first for non-welcome indoor
    welkom_actions.extend(indoor_off)
    # Also turn off outdoor? No — leave outdoor alone for welcome
    welkom_actions.extend(welcome_on)

    leave_actions = list(indoor_off)
    # Also turn off welcome-room lights when leaving
    for fl in cfg["floors"]:
        for r in fl["rooms"]:
            if not is_welcome_room(r.get("name") or ""):
                continue
            for d in r.get("devices", []):
                t = d.get("type") or ""
                if t not in LIGHT_TYPES and "light" not in t and t != "rgbw_ww":
                    continue
                ga = d.get("ga") or {}
                sw = ga.get("switch")
                if sw:
                    leave_actions.append({"ga": sw, "role": "switch", "value": False})
                for ch in ("r", "g", "b", "w"):
                    if ga.get(ch):
                        leave_actions.append(
                            {"ga": ga[ch], "role": "byte", "value": 0}
                        )
    # outdoor stays / goes on
    leave_actions.extend(outdoor_on)

    # dedupe leave switches
    seen = {}
    leave_deduped = []
    for a in leave_actions:
        if a["role"] == "switch":
            if a["ga"] in seen:
                leave_deduped[seen[a["ga"]]] = a
            else:
                seen[a["ga"]] = len(leave_deduped)
                leave_deduped.append(a)
        else:
            leave_deduped.append(a)

    kitchen_sonos = "dev-4b797c10-5a6b-4d19-b64f-99bbdf756c5a"
    media_play = [
        {"deviceId": "dev-living-sonos", "kind": "volume", "value": 18},
        {"deviceId": "dev-living-sonos", "kind": "mute", "muted": False},
        {"deviceId": "dev-living-sonos", "kind": "transport", "action": "play"},
        {"deviceId": kitchen_sonos, "kind": "volume", "value": 14},
        {"deviceId": kitchen_sonos, "kind": "mute", "muted": False},
        {"deviceId": kitchen_sonos, "kind": "transport", "action": "play"},
    ]
    media_stop = [
        {"deviceId": "dev-living-sonos", "kind": "transport", "action": "stop"},
        {
            "deviceId": "dev-4b797c10-5a6b-4d19-b64f-99bbdf756c5a",
            "kind": "transport",
            "action": "stop",
        },
    ]

    new_scenes = []
    for s in cfg.get("scenes", []):
        sid = s.get("id")
        name = s.get("name")
        # drop broken junk
        if sid in ("scn-1796325126850", "scn-1796325957697"):
            continue
        if sid == "scn-welcome" or name == "Welkom Thuis":
            s = {
                **s,
                "id": "scn-welcome",
                "name": "Welkom Thuis",
                "icon": s.get("icon") or "door",
                "actions": welkom_actions,
                "mediaActions": media_play,
            }
        elif name == "Woning verlaten" or sid == "scn-1796327039924":
            s = {
                **s,
                "id": "scn-leave",
                "name": "Woning verlaten",
                "icon": s.get("icon") or "logout",
                "actions": leave_deduped,
                "mediaActions": media_stop,
            }
        new_scenes.append(s)

    # Ensure leave exists
    if not any(s.get("id") == "scn-leave" for s in new_scenes):
        new_scenes.append(
            {
                "id": "scn-leave",
                "name": "Woning verlaten",
                "icon": "logout",
                "actions": leave_deduped,
                "mediaActions": media_stop,
            }
        )

    cfg["scenes"] = new_scenes

    # Verify summary
    for s in new_scenes:
        if s["id"] in ("scn-welcome", "scn-leave"):
            ons = sum(1 for a in s["actions"] if a.get("value") is True)
            offs = sum(1 for a in s["actions"] if a.get("value") is False)
            print(
                s["id"],
                s["name"],
                "actions",
                len(s["actions"]),
                "on",
                ons,
                "off",
                offs,
                "media",
                len(s.get("mediaActions", [])),
            )

    dumped = json.dumps(cfg, ensure_ascii=False, separators=(",", ":"))
    DART.write_text(
        "// GENERATED — unique demo light GAs; run tools/_fix_demo_light_gas.py\n"
        f"const String kDemoHouseJson = r'''{dumped}''';\n",
        encoding="utf-8",
    )
    print("wrote", DART)


if __name__ == "__main__":
    main()
