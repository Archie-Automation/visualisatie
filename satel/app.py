"""FastAPI service for the Satel INTEGRA alarm integration.

Endpoints
---------
GET  /satel/config       — Return current configuration (password + PIN excluded).
POST /satel/config       — Store a new config and hot-reload.
POST /satel/pin          — Set or overwrite the stored arm/disarm PIN (write-only).
GET  /satel/status       — Partition states, room sensors, zone list.
GET  /satel/discover     — Dump partition + zone + output names (DLOADX).
POST /satel/arm          — Arm one partition   (body: {partition, mode, pin?}).
POST /satel/force-arm    — Force-arm after 0x11 (body: {partition, mode, pin?}).
POST /satel/disarm       — Disarm one partition (body: {partition, pin?}).
POST /satel/clear-alarm  — Clear alarm, stay armed (body: {partition, pin?}).
POST /satel/bypass       — Bypass/unbypass zones (body: {zones, bypass, pin?}).
POST /satel/open-door    — Open a mapped door output (body: {output, pin?}).

Run with:
    uvicorn satel.app:app --host 0.0.0.0 --port 8001 --reload
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
from collections import defaultdict
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Annotated

from fastapi import FastAPI, HTTPException, status
from pydantic import BaseModel, Field

from .config_schema import (
    ArmModeConfig,
    DeviceType,
    OutputMapping,
    PartitionConfig,
    SatelConfig,
    ZoneMapping,
    _default_arm_modes,
)
from .protocol import OUTPUT_FUNCTION_DOOR, SatelClient, zone_name_is_factory

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s – %(message)s",
)
log = logging.getLogger("satel.app")

_HERE       = Path(__file__).parent
CONFIG_FILE = Path(os.environ.get("SATEL_CONFIG_PATH") or _HERE / "config.json")

_client: SatelClient | None = None
_config: SatelConfig | None = None
_discover_lock = asyncio.Lock()
# Serialize config writes so a later partial POST cannot snapshot a stale
# zone_mapping and wipe room links that were just saved.
_config_lock = asyncio.Lock()

# ---------------------------------------------------------------------------
# Config helpers
# ---------------------------------------------------------------------------


def _load_config() -> SatelConfig | None:
    if not CONFIG_FILE.exists():
        return None
    try:
        return SatelConfig.model_validate(
            json.loads(CONFIG_FILE.read_text(encoding="utf-8"))
        )
    except Exception as exc:
        log.error("Failed to load config.json: %s", exc)
        return None


def _save_config(cfg: SatelConfig) -> None:
    CONFIG_FILE.parent.mkdir(parents=True, exist_ok=True)
    CONFIG_FILE.write_text(cfg.model_dump_json(indent=2), encoding="utf-8")


def _connection_unchanged(old: SatelConfig | None, new: SatelConfig) -> bool:
    """True when ETHM link params are identical — no TCP restart needed."""
    if old is None:
        return False
    return (
        old.host == new.host
        and old.port == new.port
        and old.password == new.password
        and old.integration_key == new.integration_key
    )


def _visible_zone_mappings() -> list[ZoneMapping]:
    """Sla zones over die in DLOADX nog de fabrieksnaam hebben."""
    if _config is None:
        return []
    return [
        zm
        for zm in _config.zone_mapping
        if not zone_name_is_factory(zm.name, zm.zone_number)
    ]


def _apply_config(cfg: SatelConfig, *, reconnect: bool = True) -> None:
    global _client, _config
    if not reconnect and _client is not None:
        # Names / zones / arm modes only — keep the live ETHM session.
        _config = cfg
        log.info(
            "Satel config updated in-place (no reconnect) "
            "partitions=%s zones=%s outputs=%s",
            [p.number for p in cfg.partitions],
            len(cfg.zone_mapping),
            len(cfg.output_mapping),
        )
        return
    if _client is not None:
        _client.stop()
        _client = None
    _config = cfg
    _client = SatelClient(
        host=cfg.host, port=cfg.port, password=cfg.password,
        integration_key=cfg.integration_key,
    )
    _client.start()
    log.info(
        "Satel client (re)started → %s:%s  partitions=%s  pin=%s  encryption=%s",
        cfg.host, cfg.port,
        [p.number for p in cfg.partitions],
        "set" if cfg.pin else "not set",
        "on" if cfg.integration_key else "off",
    )


# ---------------------------------------------------------------------------
# Lifespan
# ---------------------------------------------------------------------------


@asynccontextmanager
async def lifespan(app: FastAPI):
    cfg = _load_config()
    if cfg:
        _apply_config(cfg)
    else:
        log.warning("No config.json – POST /satel/config to configure.")
    yield
    if _client:
        _client.stop()


app = FastAPI(title="Satel INTEGRA Integration", version="2.1.0", lifespan=lifespan)


# ---------------------------------------------------------------------------
# GET /satel/config
# ---------------------------------------------------------------------------


class PartitionOut(BaseModel):
    number:    int
    name:      str
    arm_modes: list[ArmModeConfig]
    building_ids: list[str] = []
    visible: bool = True
    follow_partition: int | None = None


class ConfigOut(BaseModel):
    host:           str
    port:           int
    partitions:     list[PartitionOut]
    zone_mapping:   list[ZoneMapping]
    output_mapping: list[OutputMapping]
    has_pin:        bool  # True when a PIN has been configured; the PIN itself is never returned.
    has_encryption: bool  # True when an integration key is set; the key itself is never returned.


@app.get("/satel/config", response_model=ConfigOut,
         summary="Return current config (password, PIN and key excluded).")
async def get_config() -> ConfigOut:
    if _config is None:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                            detail="Not configured yet.")
    return ConfigOut(
        host=_config.host,
        port=_config.port,
        partitions=[PartitionOut(
            number=p.number,
            name=p.name,
            arm_modes=list(p.arm_modes),
            building_ids=list(p.building_ids),
            visible=p.visible,
            follow_partition=p.follow_partition,
        ) for p in _config.partitions],
        zone_mapping=_visible_zone_mappings(),
        output_mapping=list(_config.output_mapping),
        has_pin=bool(_config.pin),
        has_encryption=bool(_config.integration_key),
    )


# ---------------------------------------------------------------------------
# POST /satel/config
# ---------------------------------------------------------------------------


class _ConfigIn(BaseModel):
    """Accepted body for updating the configuration.

    All fields are optional so callers can do partial updates:
      * ``host="keep"`` (or omit) keeps the existing host/port.
      * ``pin`` omitted / null keeps the existing PIN; ``""`` clears it.
      * ``integration_key`` omitted / null keeps it; ``""`` disables encryption.
      * ``partitions`` / ``zone_mapping`` / ``output_mapping`` omitted (null)
        keeps the existing list.
    """
    host:            str | None = None
    port:            int | None = None
    password:        str | None = None
    pin:             str | None = None              # None = keep existing; "" = clear
    integration_key: str | None = None             # None = keep; "" = disable encryption
    partitions:      list[PartitionConfig] | None = None   # None = keep existing
    zone_mapping:    list[ZoneMapping] | None = None       # None = keep existing
    output_mapping:  list[OutputMapping] | None = None     # None = keep existing


@app.post("/satel/config", status_code=status.HTTP_204_NO_CONTENT,
          summary="Store a new Satel configuration and reconnect immediately.")
async def post_config(body: _ConfigIn) -> None:
    async with _config_lock:
        existing = _config

        # Host: "keep" or omitted → preserve existing host/port.
        if body.host is None or body.host == "keep":
            host = existing.host if existing else ""
            port = existing.port if existing else 7094
        else:
            host = body.host
            port = body.port if body.port is not None else 7094

        password = body.password if body.password is not None else (
            existing.password if existing else "")

        # PIN: None keeps existing; "" clears it.
        new_pin = body.pin if body.pin is not None else (
            existing.pin if existing else None)

        # Integration key: None keeps existing; "" disables encryption.
        integration_key = body.integration_key if body.integration_key is not None else (
            existing.integration_key if existing else "")

        # Partitions / zone_mapping / output_mapping: None keeps existing.
        partitions = body.partitions if body.partitions is not None else (
            list(existing.partitions) if existing
            else [PartitionConfig(number=1, name="Geheel huis")])
        zone_mapping = body.zone_mapping if body.zone_mapping is not None else (
            list(existing.zone_mapping) if existing else [])
        output_mapping = body.output_mapping if body.output_mapping is not None else (
            list(existing.output_mapping) if existing else [])

        cfg = SatelConfig(
            host=host,
            port=port,
            password=password,
            pin=new_pin,
            integration_key=integration_key,
            partitions=partitions,
            zone_mapping=zone_mapping,
            output_mapping=output_mapping,
        )
        need_reconnect = not _connection_unchanged(_config, cfg)
        _save_config(cfg)
        # Apply before 204 so the next GET/POST sees this mapping.
        # A 50 ms delayed reload let the following outputs-save rewrite
        # zone_mapping from the previous in-memory config.
        _apply_config(cfg, reconnect=need_reconnect)


# ---------------------------------------------------------------------------
# POST /satel/pin  — set or overwrite the stored user code
# ---------------------------------------------------------------------------


class _PinBody(BaseModel):
    pin: str = Field(..., pattern=r'^\d{4,8}$',
                     description="New arm/disarm PIN (4–8 digits).")


@app.post("/satel/pin", status_code=status.HTTP_204_NO_CONTENT,
          summary="Set or overwrite the stored arm/disarm PIN (write-only).")
async def post_pin(body: _PinBody) -> None:
    global _config
    if _config is None:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                            detail="Satel not configured yet.")
    # Update only the PIN field, keep everything else.
    updated = _config.model_copy(update={"pin": body.pin})
    _save_config(updated)
    _config = updated
    log.info("Arm/disarm PIN updated.")


# ---------------------------------------------------------------------------
# GET /satel/status
# ---------------------------------------------------------------------------


class ZoneStatus(BaseModel):
    zone_number: int
    name:        str
    room:        str
    room_id:     str | None = None
    device_type: str
    violated:    bool
    bypassed:    bool = False
    partition:   int | None = None
    visible:     bool = True


class RoomStatus(BaseModel):
    room:     str
    violated: bool
    sensors:  list[ZoneStatus]


class PartitionStatus(BaseModel):
    number: int
    name:   str
    state:  str   # Disarmed|Armed|Exit_Delay|Entry_Delay|Alarm|Fire_Alarm
    # True while the panel's exit countdown is under 10 seconds.
    exit_final: bool = False
    # Panel arm mode 0–3 while armed / in exit delay; omitted when disarmed.
    armed_mode: int | None = None


class DoorStatus(BaseModel):
    """Mapped door/gate output exposed to the app."""
    output_number: int
    name: str
    room: str
    room_id: str | None = None
    function: int = 0
    confirm_always: bool = False
    confirm_when_armed: bool = True


class StatusResponse(BaseModel):
    connected:  bool
    partitions: list[PartitionStatus]
    rooms:      list[RoomStatus]
    all_zones:  list[ZoneStatus]
    doors:      list[DoorStatus] = []


@app.get("/satel/status", response_model=StatusResponse,
         summary="Current partition states and per-zone sensor statuses.")
async def get_status() -> StatusResponse:
    if _config is None:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                            detail="Satel not configured yet.")

    bus_state = _client.state if _client else None
    violated_zones: set[int] = bus_state.zones_violated if bus_state else set()
    bypassed_zones: set[int] = bus_state.zones_bypassed if bus_state else set()

    # Per-partition state
    partitions = [
        PartitionStatus(
            number=p.number,
            name=p.name,
            state=bus_state.partition_state(p.number) if bus_state else "Disarmed",
            exit_final=(
                bus_state is not None
                and p.number in bus_state.partitions_exit_under_10
            ),
            armed_mode=(
                bus_state.partition_armed_mode(p.number) if bus_state else None
            ),
        )
        for p in _config.partitions
    ]

    # Zones
    all_zones = [
        ZoneStatus(
            zone_number=zm.zone_number,
            name=zm.name,
            room=zm.room,
            room_id=zm.room_id,
            device_type=zm.device_type.value,
            violated=zm.zone_number in violated_zones,
            bypassed=zm.zone_number in bypassed_zones,
            partition=zm.partition,
            visible=zm.visible,
        )
        for zm in _visible_zone_mappings()
    ]

    # Group by room
    room_map: dict[str, list[ZoneStatus]] = defaultdict(list)
    for z in all_zones:
        room_map[z.room].append(z)

    rooms = sorted(
        [
            RoomStatus(
                room=room,
                violated=any(s.violated for s in sensors),
                sensors=sensors,
            )
            for room, sensors in room_map.items()
        ],
        key=lambda r: r.room,
    )

    doors = [
        DoorStatus(
            output_number=om.output_number,
            name=om.name,
            room=om.room,
            room_id=om.room_id,
            function=om.function,
            confirm_always=om.confirm_always,
            confirm_when_armed=om.confirm_when_armed,
        )
        for om in _config.output_mapping
        if om.is_door
    ]

    return StatusResponse(
        connected=bool(_client and _client.connected),
        partitions=partitions,
        rooms=rooms,
        all_zones=all_zones,
        doors=doors,
    )


# ---------------------------------------------------------------------------
# GET /satel/discover  — one-shot DLOADX name dump (does not write config)
# ---------------------------------------------------------------------------


class DiscoverOut(BaseModel):
    partitions:     list[PartitionOut]
    zone_mapping:   list[ZoneMapping]
    output_mapping: list[OutputMapping] = []


@app.get("/satel/discover", response_model=DiscoverOut,
         summary="Read partition and zone names from the panel (does not save).")
async def get_discover() -> DiscoverOut:
    if _config is None or _client is None:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                            detail="Satel not configured yet.")
    if not _client.connected:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Geen verbinding met het paneel. Controleer IP-adres en poort.",
        )
    if _discover_lock.locked():
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Er loopt al een uitlezing.",
        )
    async with _discover_lock:
        try:
            layout = await _client.read_panel_layout()
        except HTTPException:
            raise
        except ConnectionError:
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail="Geen verbinding met het paneel. Controleer IP-adres en poort.",
            )
        except TimeoutError as exc:
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail=str(exc) or "Het paneel reageert niet op naam-uitlezing.",
            )
        except Exception as exc:
            log.warning("Satel discover failed: %s", exc)
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail="Uitlezen van het paneel is mislukt.",
            )
    if not layout.partitions and not layout.zones and not layout.outputs:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Het paneel gaf geen namen terug. Controleer de ETHM-1 integratie.",
        )
    partitions = [
        PartitionOut(
            number=p.number,
            name=p.name,
            # Panel does not expose app button labels — client defaults apply.
            arm_modes=list(_default_arm_modes()),
        )
        for p in layout.partitions
    ]
    zones: list[ZoneMapping] = []
    for z in layout.zones:
        try:
            dtype = DeviceType(z.device_type)
        except ValueError:
            dtype = DeviceType.magneetcontact
        zones.append(ZoneMapping(
            zone_number=z.zone_number,
            name=z.name,
            room="",
            room_id=None,
            device_type=dtype,
            partition=z.partition,
        ))
    outputs: list[OutputMapping] = []
    for o in layout.outputs:
        outputs.append(OutputMapping(
            output_number=o.output_number,
            name=o.name,
            room="",
            room_id=None,
            function=o.function,
            is_door=o.suggest_door,
            prefer_open_door=o.function == OUTPUT_FUNCTION_DOOR,
            confirm_always=False,
            confirm_when_armed=True,
        ))
    log.info(
        "Satel discover: %s partitions, %s zones, %s outputs",
        len(partitions), len(zones), len(outputs),
    )
    return DiscoverOut(
        partitions=partitions,
        zone_mapping=zones,
        output_mapping=outputs,
    )


# ---------------------------------------------------------------------------
# POST /satel/arm  /  POST /satel/disarm
# ---------------------------------------------------------------------------


class _ActionBody(BaseModel):
    partition: int = Field(1, ge=1, le=32,
                           description="Partition number to arm/disarm.")
    mode: int = Field(0, ge=0, le=3,
                      description="Arm mode 0-3 (ignored for disarm).")
    pin: str | None = Field(
        None,
        description=(
            "User's arm/disarm code entered in the app. "
            "If omitted, the server-side stored PIN is used as fallback."
        ),
    )


def _resolve_pin(body_pin: str | None) -> str:
    """Return the PIN to use: prefer the client-supplied PIN, then the stored one."""
    client = (body_pin or "").strip()
    stored = (_config.pin if _config else None) or ""
    effective = client or stored
    if not effective:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Ongeldige of ontbrekende code.",
        )
    return effective


def _raise_for_ef_result(code: int) -> None:
    """Map Integra 0xEF result codes to HTTP errors."""
    if code in (0x00, 0xFF):
        return
    if code in (0x01, 0x02, 0x03, 0x05):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Ongeldige code.",
        )
    if code == 0x11:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Kan niet inschakelen (open zones of storing).",
        )
    if code == 0x12:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Kan niet inschakelen.",
        )
    raise HTTPException(
        status_code=status.HTTP_502_BAD_GATEWAY,
        detail=f"Alarmcentrale weigerde de actie (0x{code:02X}).",
    )


@app.post("/satel/arm", status_code=status.HTTP_204_NO_CONTENT,
          summary="Arm a partition. Client PIN takes priority; falls back to server-stored PIN.")
async def post_arm(body: _ActionBody) -> None:
    if _config is None or _client is None:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                            detail="Satel not configured.")
    pin = _resolve_pin(body.pin)
    try:
        code = await _client.arm(pin, body.partition, body.mode)
    except ConnectionError:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY,
                            detail="Satel not connected.")
    _raise_for_ef_result(code)


@app.post("/satel/disarm", status_code=status.HTTP_204_NO_CONTENT,
          summary="Disarm a partition. Client PIN takes priority; falls back to server-stored PIN.")
async def post_disarm(body: _ActionBody) -> None:
    if _config is None or _client is None:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                            detail="Satel not configured.")
    pin = _resolve_pin(body.pin)
    try:
        code = await _client.disarm(pin, body.partition)
    except ConnectionError:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY,
                            detail="Satel not connected.")
    _raise_for_ef_result(code)


@app.post("/satel/force-arm", status_code=status.HTTP_204_NO_CONTENT,
          summary="Force-arm after open zones / trouble (ETHM 0xA0–0xA3).")
async def post_force_arm(body: _ActionBody) -> None:
    if _config is None or _client is None:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                            detail="Satel not configured.")
    pin = _resolve_pin(body.pin)
    try:
        code = await _client.force_arm(pin, body.partition, body.mode)
    except ConnectionError:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY,
                            detail="Satel not connected.")
    _raise_for_ef_result(code)


@app.post("/satel/clear-alarm", status_code=status.HTTP_204_NO_CONTENT,
          summary="Clear alarm siren without disarming (ETHM 0x85).")
async def post_clear_alarm(body: _ActionBody) -> None:
    if _config is None or _client is None:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                            detail="Satel not configured.")
    pin = _resolve_pin(body.pin)
    try:
        code = await _client.clear_alarm(pin, body.partition)
    except ConnectionError:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY,
                            detail="Satel not connected.")
    _raise_for_ef_result(code)


# ---------------------------------------------------------------------------
# POST /satel/bypass  — bypass / unbypass one or more zones
# ---------------------------------------------------------------------------


class _BypassBody(BaseModel):
    zones:  list[Annotated[int, Field(ge=1, le=256)]] = Field(
        ..., description="Zone numbers to (un)bypass.")
    bypass: bool = Field(True, description="True = bypass, False = unbypass.")
    pin: str | None = Field(
        None, description="User code; falls back to the stored PIN if omitted.")


@app.post("/satel/bypass", status_code=status.HTTP_204_NO_CONTENT,
          summary="Bypass or unbypass zones. Client PIN takes priority.")
async def post_bypass(body: _BypassBody) -> None:
    if _config is None or _client is None:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                            detail="Satel not configured.")
    if not body.zones:
        return
    pin = _resolve_pin(body.pin)
    try:
        code = await _client.bypass(pin, body.zones, body.bypass)
    except ConnectionError:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY,
                            detail="Satel not connected.")
    _raise_for_ef_result(code)


# ---------------------------------------------------------------------------
# POST /satel/open-door  — open a mapped door/gate output
# ---------------------------------------------------------------------------


class _OpenDoorBody(BaseModel):
    output: Annotated[int, Field(ge=1, le=256)] = Field(
        ..., description="Mapped Satel output number to open."
    )
    pin: str | None = Field(
        None, description="User code; falls back to the stored PIN if omitted."
    )
    # Client already confirmed (armed / always). Server does not re-prompt.
    confirmed: bool = Field(
        False,
        description="True when the app already showed a confirmation dialog.",
    )


class OpenDoorOut(BaseModel):
    ok: bool = True
    # Hint for the app when confirmation is still required.
    needs_confirm: bool = False
    reason: str | None = None
    alarm_active: bool = False


def _any_partition_secured() -> bool:
    """True when any partition looks armed / exit / entry / alarm.

    Prefer configured partitions, but also honour live panel bitmasks so a
    mismatch between DLOADX numbering and app config cannot skip the door
    confirm dialog.
    """
    if _client is None:
        return False
    st = _client.state
    if (
        st.partitions_armed
        or st.partitions_exit
        or st.partitions_entry
        or st.partitions_alarm
        or st.partitions_fire
    ):
        return True
    if _config is None:
        return False
    secured = {"Armed", "Exit_Delay", "Entry_Delay", "Alarm", "Fire_Alarm"}
    for p in _config.partitions:
        if st.partition_state(p.number) in secured:
            return True
    return False


@app.post("/satel/open-door", response_model=OpenDoorOut,
          summary="Open a mapped door output (0x8A or 0x88 pulse).")
async def post_open_door(body: _OpenDoorBody) -> OpenDoorOut:
    if _config is None or _client is None:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                            detail="Satel not configured.")
    mapping = next(
        (o for o in _config.output_mapping
         if o.output_number == body.output and o.is_door),
        None,
    )
    if mapping is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Uitgang is niet als deur geconfigureerd.",
        )

    alarm_active = _any_partition_secured()
    if not body.confirmed:
        if mapping.confirm_always:
            return OpenDoorOut(
                ok=False,
                needs_confirm=True,
                reason="Bevestig het openen van deze deur.",
                alarm_active=alarm_active,
            )
        if mapping.confirm_when_armed and alarm_active:
            return OpenDoorOut(
                ok=False,
                needs_confirm=True,
                reason=(
                    "Het alarm staat aan. Weet u zeker dat u deze deur "
                    "wilt openen?"
                ),
                alarm_active=True,
            )

    try:
        pin = _resolve_pin(body.pin)
    except HTTPException as exc:
        # Open-door without a typed or stored code — not “wrong PIN”.
        if exc.status_code == status.HTTP_422_UNPROCESSABLE_ENTITY:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=(
                    "Geen alarmcode beschikbaar om de deur te openen. "
                    "Voer de code in of sla een code op bij Satel."
                ),
            ) from exc
        raise
    use_open_door = (
        mapping.prefer_open_door
        or mapping.function == OUTPUT_FUNCTION_DOOR
    )
    try:
        if use_open_door:
            code = await _client.open_door(pin, outputs=[body.output])
        else:
            # Mono-stable / timed door strike: pulse via outputs-on.
            code = await _client.outputs_on(pin, [body.output])
    except ConnectionError:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY,
                            detail="Satel not connected.")
    _raise_for_ef_result(code)
    return OpenDoorOut(ok=True, alarm_active=alarm_active)
