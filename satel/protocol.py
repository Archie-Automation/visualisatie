"""Low-level async TCP client for the Satel ETHM-1 / INT-ETHER module.

Protocol reference: "ETHM-1 Plus – integration protocol" (Satel) and the
well-tested ``satel_integra`` library. Frames are:

    0xFE 0xFE <CMD> [data…] <CRC_H> <CRC_L> 0xFE 0x0D

with 0xFE inside the payload escaped as 0xFE 0xF0. Multi-byte state bitmasks
are LITTLE-endian (byte 0 = items 1-8, bit 0 = item 1).

Optionally the whole framed message is wrapped in an AES-encrypted PDU when an
integration key is configured (see encryption.py). Encryption is optional: with
no key the plain-text transport is used.

Read commands (queried every poll cycle):
  0x00  Zones violated            (128 bits / 16 bytes, 256 bits / 32 bytes)
  0x06  Zones bypassed            (128 bits / 16 bytes, 256 bits / 32 bytes)
  0x0A  Partitions armed mode 0   (away / full)        32 bits / 4 bytes
  0x2A  Partitions armed mode 1
  0x0B  Partitions armed mode 2
  0x0C  Partitions armed mode 3
  0x0E  Partitions with entry time
  0x0F  Partitions exit countdown > 10 s
  0x10  Partitions exit countdown < 10 s
  0x13  Partitions alarm          (burglary / tamper)  32 bits / 4 bytes
  0x14  Partitions fire alarm                          32 bits / 4 bytes

Write commands:
  0x80-0x83  Arm partitions in mode 0-3   payload: usercode(8) + partitions(4)
  0x84       Disarm partitions            payload: usercode(8) + partitions(4)
  0x85       Clear alarm                  payload: usercode(8) + partitions(4)
  0x86       Bypass zones                 payload: usercode(8) + zones(16/32)
  0x87       Unbypass zones               payload: usercode(8) + zones(16/32)
  0x88       Outputs on                   payload: usercode(8) + outputs(16/32)
  0x89       Outputs off                  payload: usercode(8) + outputs(16/32)
  0x8A       Open door (fn 101)           payload: usercode(8) + outputs(16/32) + expanders(8)
  0xA0-0xA3  Force-arm partitions mode 0-3  (after 0xEF 0x11)

Name dump (on demand, not polled):
  0xEE  Read device name   payload: type (1) + number (1)
        type 0 = partition, type 1 = zone, type 3 = expander, type 4 = output.
        Reply: type, number, function (zone reaction / output fn /
        partition type / expander type), 16-byte Windows-1250 name.
"""

from __future__ import annotations

import asyncio
import logging
import re
import struct
import time
from dataclasses import dataclass

from .encryption import EncryptedCommunicationHandler

log = logging.getLogger("satel.protocol")

# ---------------------------------------------------------------------------
# Frame helpers
# ---------------------------------------------------------------------------

_START = bytes([0xFE, 0xFE])
_END   = bytes([0xFE, 0x0D])


def _crc(data: bytes) -> int:
    """Satel CRC-16 (custom polynomial 0x1021, seed 0x147A)."""
    crc = 0x147A
    for b in data:
        crc = ((crc << 1) & 0xFFFF) | (crc >> 15)  # rotate left 1
        crc ^= 0xFFFF
        crc = (crc + (crc >> 8) + b) & 0xFFFF
    return crc


def _escape(data: bytes) -> bytes:
    return data.replace(b'\xfe', b'\xfe\xf0')


def _unescape(data: bytes) -> bytes:
    return data.replace(b'\xfe\xf0', b'\xfe')


def _build_frame(cmd: int, payload: bytes = b'') -> bytes:
    body = bytes([cmd]) + payload
    crc  = _crc(body)
    raw  = body + struct.pack('>H', crc)
    return _START + _escape(raw) + _END


def _parse_frames(buf: bytearray) -> tuple[list[bytes], bytearray]:
    """Extract complete frames from a raw receive buffer.

    Returns (list_of_command_bodies, remaining_buffer).
    """
    frames: list[bytes] = []
    while True:
        start = buf.find(b'\xfe\xfe')
        if start == -1:
            buf = bytearray()
            break
        if start > 0:
            del buf[:start]

        end = buf.find(b'\xfe\x0d', 2)
        if end == -1:
            break

        raw_escaped = bytes(buf[2:end])
        raw = _unescape(raw_escaped)
        del buf[:end + 2]

        if len(raw) < 3:          # cmd + 2 crc bytes minimum
            continue
        body    = raw[:-2]
        got_crc = struct.unpack('>H', raw[-2:])[0]
        if _crc(body) != got_crc:
            log.warning("CRC mismatch – frame discarded")
            continue
        frames.append(body)       # body[0] = cmd, body[1:] = payload

    return frames, buf


# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------

CMD_ZONES_VIOLATED        = 0x00
CMD_ZONES_BYPASSED        = 0x06
CMD_PART_ARMED_MODE0      = 0x0A   # away / full arm
CMD_PART_ARMED_MODE1      = 0x2A
CMD_PART_ARMED_MODE2      = 0x0B
CMD_PART_ARMED_MODE3      = 0x0C
CMD_PART_ENTRY_TIME       = 0x0E
CMD_PART_EXIT_OVER_10     = 0x0F
CMD_PART_EXIT_UNDER_10    = 0x10
CMD_PART_ALARM            = 0x13   # burglary / sabotage alarm active
CMD_PART_FIRE_ALARM       = 0x14   # fire alarm active
CMD_READ_NAME             = 0xEE   # read device name (partition / zone)
CMD_NEW_DATA              = 0xEF   # RESULT / command response
CMD_MODULE_VERSION        = 0x7C   # module version + 32-byte capability
CMD_INTEGRA_VERSION       = 0x7E   # panel type + firmware date

# 0xEE device types (ETHM-1 integration protocol).
NAME_TYPE_PARTITION = 0
NAME_TYPE_ZONE = 1
NAME_TYPE_EXPANDER = 3
NAME_TYPE_OUTPUT = 4
# Zone + 21e byte = partitienummer (1–32). Zo filteren we ongebruikte zones.
NAME_TYPE_ZONE_WITH_PART = 5

# DLOADX output function: "Controlled gate / door" — only these accept 0x8A.
OUTPUT_FUNCTION_DOOR = 101

# Arm-mode write command per mode index (0-3).
CMD_ARM_MODE = {0: 0x80, 1: 0x81, 2: 0x82, 3: 0x83}
CMD_FORCE_ARM_MODE = {0: 0xA0, 1: 0xA1, 2: 0xA2, 3: 0xA3}
CMD_DISARM        = 0x84
CMD_CLEAR_ALARM   = 0x85
CMD_ZONES_BYPASS  = 0x86
CMD_ZONES_UNBYP   = 0x87
CMD_OUTPUTS_ON    = 0x88
CMD_OUTPUTS_OFF   = 0x89
CMD_OPEN_DOOR     = 0x8A

# 0x7E panel type → (onboard zones, max with expanders).
# Discover leest tot het paneelmaximum. Alleen geconfigureerde items:
# zone met partitie, uitgang met een functie anders dan niet gebruikt.
_PANEL_ZONE_CAPACITY: dict[int, tuple[int, int]] = {
    0: (24, 24),      # INTEGRA 24
    1: (32, 32),      # INTEGRA 32
    2: (16, 64),      # INTEGRA 64
    3: (16, 128),     # INTEGRA 128
    4: (16, 128),     # INTEGRA 128-WRL SIM300
    132: (16, 128),   # INTEGRA 128-WRL LEON
    66: (16, 64),     # INTEGRA 64 Plus
    67: (16, 128),    # INTEGRA 128 Plus
    72: (16, 256),    # INTEGRA 256 Plus
}

# 0x7E panel type → (onboard outputs, max programmable outputs).
_PANEL_OUTPUT_CAPACITY: dict[int, tuple[int, int]] = {
    0: (4, 24),       # INTEGRA 24 (20 fysiek + 4 virtueel)
    1: (8, 32),       # INTEGRA 32
    2: (16, 64),      # INTEGRA 64
    3: (16, 128),     # INTEGRA 128
    4: (8, 128),      # INTEGRA 128-WRL
    132: (8, 128),    # INTEGRA 128-WRL LEON
    66: (16, 64),     # INTEGRA 64 Plus
    67: (16, 128),    # INTEGRA 128 Plus
    72: (16, 256),    # INTEGRA 256 Plus
}

# Full query list we send after every successful connection / poll cycle.
# Uitloop vóór de armed-bitmasks: het paneel zet armed vaak al tijdens de
# uitloop. Eerst 0x0F/0x10 lezen houdt de partitie op Exit_Delay.
_QUERY_CMDS = [
    CMD_ZONES_VIOLATED,
    CMD_ZONES_BYPASSED,
    CMD_PART_EXIT_OVER_10,
    CMD_PART_EXIT_UNDER_10,
    CMD_PART_ENTRY_TIME,
    CMD_PART_ARMED_MODE0,
    CMD_PART_ARMED_MODE1,
    CMD_PART_ARMED_MODE2,
    CMD_PART_ARMED_MODE3,
    CMD_PART_ALARM,
    CMD_PART_FIRE_ALARM,
]

# Paneel kan armed melden voordat de uitloopbits er zijn. Tot die bits
# binnen zijn (of deze tijd om is bij uitlooptijd 0) blijft de status uitloop.
_EXIT_HOLD_S = 8.0
# Eén lege uitloop-poll tijdens de uitloop mag de status niet op Armed zetten.
_EXIT_CLEAR_STABLE_S = 2.0


# ---------------------------------------------------------------------------
# State snapshot
# ---------------------------------------------------------------------------

class SatelState:
    __slots__ = (
        "zones_violated",
        "zones_bypassed",
        "partitions_armed",
        "partitions_armed_mode",
        "partitions_entry",
        "partitions_exit",
        "partitions_exit_under_10",
        "partitions_alarm",
        "partitions_fire",
    )

    def __init__(self) -> None:
        self.zones_violated:   set[int] = set()   # 1-indexed zone numbers
        self.zones_bypassed:   set[int] = set()
        self.partitions_armed: set[int] = set()   # union of all arm modes
        # partition number → arm mode 0–3 (panel truth from 0x0A/2A/0B/0C)
        self.partitions_armed_mode: dict[int, int] = {}
        self.partitions_entry: set[int] = set()
        self.partitions_exit:  set[int] = set()
        self.partitions_exit_under_10: set[int] = set()
        self.partitions_alarm: set[int] = set()   # 0x13 burglary / tamper
        self.partitions_fire:  set[int] = set()   # 0x14 fire

    def clear(self) -> None:
        """Drop all remembered bits (call on every new TCP session)."""
        self.zones_violated.clear()
        self.zones_bypassed.clear()
        self.partitions_armed.clear()
        self.partitions_armed_mode.clear()
        self.partitions_entry.clear()
        self.partitions_exit.clear()
        self.partitions_exit_under_10.clear()
        self.partitions_alarm.clear()
        self.partitions_fire.clear()

    def partition_state(self, partition: int) -> str:
        """Return a human-readable state string for a single partition."""
        # Active alarms outrank delays — panel may still report Armed+Alarm.
        if partition in self.partitions_fire:
            return "Fire_Alarm"
        if partition in self.partitions_alarm:
            return "Alarm"
        if partition in self.partitions_exit:
            return "Exit_Delay"
        if partition in self.partitions_entry:
            return "Entry_Delay"
        if partition in self.partitions_armed:
            return "Armed"
        return "Disarmed"

    def partition_armed_mode(self, partition: int) -> int | None:
        """Arm mode 0–3 while armed / in exit; ``None`` when disarmed."""
        return self.partitions_armed_mode.get(partition)


def _bits_to_set(data: bytes, offset: int = 1) -> set[int]:
    """Convert a little-endian bitmask payload to a set of 1-indexed numbers.

    Satel sends LSB first: byte 0 = items 1-8, bit 0 = item 1.
    """
    result: set[int] = set()
    for byte_idx, byte in enumerate(data):
        for bit in range(8):
            if byte & (1 << bit):
                result.add(byte_idx * 8 + bit + offset)
    return result


def _le_bitmask(numbers: list[int], nbytes: int) -> bytes:
    """Encode 1-indexed numbers as a little-endian bitmask of nbytes."""
    value = 0
    limit = nbytes * 8
    for n in numbers:
        if n < 1 or n > limit:
            raise ValueError(f"number {n} outside 1..{limit}")
        value |= 1 << (n - 1)
    return value.to_bytes(nbytes, "little")


def _final_ef_result(frames: list[bytes]) -> int | None:
    """Last meaningful 0xEF result byte (skip trailing 0xFF if a real code exists)."""
    codes = [
        f[1]
        for f in frames
        if f and f[0] == CMD_NEW_DATA and len(f) >= 2
    ]
    if not codes:
        return None
    for c in reversed(codes):
        if c != 0xFF:
            return c
    return codes[-1]


# ---------------------------------------------------------------------------
# Async client
# ---------------------------------------------------------------------------

_POLL_INTERVAL      = 0.35  # idle gap after a finished query cycle
_POLL_INTERVAL_EXIT = 0.25  # sneller tijdens uitloop → exit_final (0x10) op tijd
_POLL_READ_WINDOW   = 0.8   # max wait for status replies; stop earlier when the bus goes quiet
_POLL_IDLE_GAP      = 0.12  # no new frame for this long → replies are in
_CONNECT_RETRY    = 5.0   # seconds before reconnect after failure
_READ_TIMEOUT     = 10.0  # seconds before assuming connection is dead
# Arm/disarm follow-up after 0xFF must stay under the Flutter (8s) / bridge (10s)
# HTTP budgets — a second full 10s wait made the app hang while the panel already acted.
_ACTION_FOLLOWUP_TIMEOUT = 2.5
_NAME_READ_TIMEOUT = 1.5  # seconds to wait for one 0xEE reply
_MAX_PARTITIONS   = 32
_MAX_ZONES        = 256
_MAX_OUTPUTS      = 256
# Zonder 32-byte module blijven zones en uitgangen 1–128.
_LEGACY_IO_MAX    = 128

# Naamhints die een uitgang waarschijnlijk als deursturing markeren.
_OUTPUT_DOOR_NAME_HINTS = (
    "deur",
    "door",
    "gate",
    "poort",
    "hek",
    "garage",
    "slot",
    "toegang",
    "entry",
    "exit",
)


def suggest_output_is_door(name: str, function: int) -> bool:
    """True when DLOADX marks fn 101 or the name looks like a door/gate."""
    if function == OUTPUT_FUNCTION_DOOR:
        return True
    lowered = (name or "").casefold()
    return any(h in lowered for h in _OUTPUT_DOOR_NAME_HINTS)

_ARMED_CMD_TO_MODE = {
    CMD_PART_ARMED_MODE0: 0,
    CMD_PART_ARMED_MODE1: 1,
    CMD_PART_ARMED_MODE2: 2,
    CMD_PART_ARMED_MODE3: 3,
}
_MODE_TO_ARMED_CMD = {m: c for c, m in _ARMED_CMD_TO_MODE.items()}


def panel_scan_limits(panel_type: int | None, wide_io: bool) -> tuple[int, int]:
    """Hoogste zone- en uitgangnummer dat discover mag lezen.

    Het paneelmaximum dekt onboard, expanders, manipulatorzones, virtuele
    uitgangen en hernummering in DLOADX. Boven 128 alleen als de module
    32-byte zone/uitganglijsten aankan.
    """
    cap = _MAX_ZONES if wide_io else _LEGACY_IO_MAX
    if panel_type is None or panel_type not in _PANEL_ZONE_CAPACITY:
        return cap, min(cap, _MAX_OUTPUTS)
    zone_max = _PANEL_ZONE_CAPACITY[panel_type][1]
    output_max = _PANEL_OUTPUT_CAPACITY.get(panel_type, (16, cap))[1]
    return max(1, min(zone_max, cap)), max(1, min(output_max, cap, _MAX_OUTPUTS))


def output_is_programmed(function: int) -> bool:
    """False voor DLOADX-functie 0 (niet gebruikt)."""
    return function != 0


_FACTORY_ZONE_PREFIXES = (
    "zone",
    "wejscie",
    "wejście",
    "ingang",
    "input",
    "linie",
    "linea",
    "zona",
    "zon",
)


def zone_name_is_factory(name: str, number: int) -> bool:
    """True als de DLOADX-naam nog de fabrieksnaam van dit zonenummer is."""
    text = " ".join((name or "").casefold().split())
    if not text:
        return False
    for prefix in _FACTORY_ZONE_PREFIXES:
        if text == f"{prefix} {number}" or text == f"{prefix}{number}":
            return True
    return False


def zone_used_in_dloadx(
    name: str,
    number: int,
    partition: int | None,
    *,
    require_partition: bool,
) -> bool:
    """Zone hoort in de app als DLOADX hem echt gebruikt.

    Ongebruikte slots houden de fabrieksnaam (Zone 17) en zijn in DLOADX
    'geen detector'. Die naam leest 0xEE wel, het aansluittype niet.
    Met type 5 moet de zone ook aan een partitie 1–32 hangen.
    """
    if not (name or "").strip():
        return False
    if zone_name_is_factory(name, number):
        return False
    if require_partition and (partition is None or partition < 1 or partition > 32):
        return False
    return True


def _decode_satel_name(raw: bytes) -> str:
    """Decode a 16-byte DLOADX name (Windows-1250, space/NUL padded)."""
    text = raw.split(b"\x00", 1)[0]
    for enc in ("cp1250", "cp1252", "latin-1"):
        try:
            return text.decode(enc).strip()
        except UnicodeDecodeError:
            continue
    return text.decode("latin-1", errors="replace").strip()


def reaction_to_device_type(reaction: int) -> str | None:
    """Map an Integra zone reaction to our DeviceType, or None if unknown.

    Reaction codes differ slightly by firmware; only obvious 24h types are
    mapped. PIR vs. magnet is not in the reaction.
    """
    if reaction in (3, 13):
        return "rookmelder"
    if reaction in (4, 5, 6):
        return "paniekknop"
    return None


# DLOADX-namen (NL/EN) + afkortingen die installateurs in de zonenaam zetten.
# Eerste match wint — specifieke termen vóór generieke.
# Needles ≤3 tekens: alleen als heel woord/token (anders matcht "mc" te los).
_NAME_TYPE_HINTS: tuple[tuple[str, tuple[str, ...]], ...] = (
    ("rookmelder", ("rook", "smoke", "brandmelder", "fire", "rm", "sm", "sd")),
    ("watermelder", ("water", "lek", "flood", "overstrom", "wm")),
    ("gasmelder", ("gas", "co2", "koolmonoxide", "co melder", "gm")),
    (
        "paniekknop",
        ("paniek", "panic", "hold up", "holdup", "overval", "noodknop", "pk", "hu"),
    ),
    ("sabotage", ("sabotage", "tamper", "manipulatie", "deksel", "sb")),
    ("glasbreuk", ("glasbreuk", "glas", "glass", "break", "gb")),
    ("trilcontact", ("tril", "shock", "vibrat", "schok", "tc")),
    (
        "pir_beweging",
        (
            "pir",
            "beweging",
            "motion",
            "infra",
            "melder",  # vaak "bewegingsmelder"; rook/water/gas staan hierboven
            "bm",
        ),
    ),
    (
        "schakelen",
        ("schakel", "schakelaar", "switch", "keyswitch", "sleutelschakelaar"),
    ),
    (
        "magneetcontact",
        (
            "magneet",
            "deur",
            "raam",
            "contact",
            "reed",
            "magnet",
            "door",
            "window",
            "mc",  # magneetcontact
            "dc",  # door contact
        ),
    ),
)


def device_type_from_name(name: str) -> str | None:
    """Afleiden uit DLOADX-zonenaam (bv. 'PIR woonkamer', 'MC achterdeur')."""
    raw = name.casefold()
    n = " ".join(raw.replace("_", " ").replace("-", " ").replace("/", " ").split())
    if not n:
        return None
    # Tokens: "MC-hal", "m.c.", "PIR_woon" → mc, hal, pir, woon
    tokens = {t for t in re.findall(r"[a-z0-9]+", raw) if t}
    for dtype, needles in _NAME_TYPE_HINTS:
        for needle in needles:
            if " " in needle:
                if needle in n:
                    return dtype
            elif len(needle) <= 3:
                if needle in tokens:
                    return dtype
            elif needle in n:
                return dtype
    return None


def infer_device_type(name: str, reaction: int = 0) -> str:
    """Naam eerst (programmeur zet PIR/deur in de naam), daarna reactie."""
    return (
        device_type_from_name(name)
        or reaction_to_device_type(reaction)
        or "magneetcontact"
    )


@dataclass(frozen=True)
class DeviceName:
    device_type: int
    number: int
    function: int
    name: str
    # Alleen bij type 5: partitie 1–32, of 0 = niet toegewezen.
    partition: int | None = None


@dataclass(frozen=True)
class PanelPartition:
    number: int
    name: str


@dataclass(frozen=True)
class PanelZone:
    zone_number: int
    name: str
    reaction: int
    device_type: str
    # DLOADX partitie 1–32 (type-5 naamuitlezing); None als onbekend.
    partition: int | None = None


@dataclass(frozen=True)
class PanelOutput:
    output_number: int
    name: str
    # DLOADX output function (101 = controlled gate/door).
    function: int
    # Suggestie voor de installer: fn 101 of deur-achtige naam.
    suggest_door: bool


@dataclass(frozen=True)
class PanelLayout:
    partitions: list[PanelPartition]
    zones: list[PanelZone]
    outputs: list[PanelOutput]


def parse_device_name(body: bytes) -> DeviceName | None:
    """Parse an 0xEE response body (cmd byte included)."""
    if not body or body[0] != CMD_READ_NAME:
        return None
    data = body[1:]
    if len(data) < 19:
        return None
    number = 256 if data[1] == 0 else data[1]
    partition: int | None = None
    if data[0] == NAME_TYPE_ZONE_WITH_PART and len(data) >= 20:
        partition = data[19]
    return DeviceName(
        device_type=data[0],
        number=number,
        function=data[2],
        name=_decode_satel_name(bytes(data[3:19])),
        partition=partition,
    )


def _encode_user_code(pin: str) -> bytes:
    """Encode a numeric PIN (4-8 digits) as an 8-byte Satel user code.

    Codes are BCD, LEFT-aligned, padded on the right with 0xF nibbles.
    Example: "1234" -> 12 34 FF FF FF FF FF FF
    """
    digits = ''.join(ch for ch in pin if ch.isdigit())[:16]
    padded = digits.ljust(16, 'F')
    return bytes(int(padded[i:i + 2], 16) for i in range(0, 16, 2))


class SatelClient:
    """Manages a persistent async TCP connection to an ETHM-1 module.

    After ``start()`` the client polls continuously and keeps ``state``
    up-to-date. It reconnects automatically on TCP errors. When
    ``integration_key`` is set, all traffic is AES-encrypted.
    """

    def __init__(self, host: str, port: int, password: str = "",
                 integration_key: str = "") -> None:
        self.host            = host
        self.port            = port
        self.password        = password
        self.integration_key = integration_key or ""

        self.state = SatelState()
        self._connected = False
        self._task: asyncio.Task | None = None
        self._reader: asyncio.StreamReader | None = None
        self._writer: asyncio.StreamWriter | None = None
        self._crypto: EncryptedCommunicationHandler | None = None
        self._io_lock = asyncio.Lock()   # serialise request/response exchanges
        self._buf = bytearray()          # plaintext receive buffer
        # Per-mode armed/exit sets so the union stays accurate across modes.
        self._armed_by_cmd: dict[int, set[int]] = {}
        self._exit_by_cmd: dict[int, set[int]] = {}
        # Laatst gekozen arm-modus per partitie (app/keypad via onze arm()).
        # Paneelbitmasks 0x0A/0x0B/0x0C flikkeren tijdens de poll (mode 2 vóór
        # mode 3) — sticky voorkomt kort “Aanwezig” na “Nacht”.
        self._armed_mode_sticky: dict[int, int] = {}
        # 0x7C bit 0: module kan 32-byte zone/uitganglijsten (1–256).
        self._wide_io = False
        # Uitloop zoals het paneel die meldt, los van de gepubliceerde status.
        self._panel_exit: set[int] = set()
        self._exit_hold_until: dict[int, float] = {}
        self._exit_confirmed: set[int] = set()
        self._exit_clear_since: dict[int, float] = {}
        self._armed_last_seen: set[int] = set()
        self._poll_primed = False

    # ------------------------------------------------------------------
    # Public API
    # ------------------------------------------------------------------

    def start(self) -> None:
        if self._task is None or self._task.done():
            self._task = asyncio.create_task(self._run(), name="satel-client")

    def stop(self) -> None:
        if self._task:
            self._task.cancel()

    @property
    def connected(self) -> bool:
        return self._connected

    async def arm(self, pin: str, partition: int, mode: int = 0) -> int:
        """Arm a partition. Returns 0xEF result code (0x00 = ok)."""
        mode = mode if mode in CMD_ARM_MODE else 0
        cmd = CMD_ARM_MODE[mode]
        payload = _encode_user_code(pin) + _le_bitmask([partition], 4)
        code = await self._send_action(cmd, payload)
        if code in (0x00, 0xFF):
            # Panel usually enters exit delay; remember mode so status ≠ mode 0.
            self._apply_arm_local(partition, mode)
        return code

    async def force_arm(self, pin: str, partition: int, mode: int = 0) -> int:
        """Force-arm after panel returned 0xEF 0x11 (open zones / trouble)."""
        mode = mode if mode in CMD_FORCE_ARM_MODE else 0
        cmd = CMD_FORCE_ARM_MODE[mode]
        payload = _encode_user_code(pin) + _le_bitmask([partition], 4)
        code = await self._send_action(cmd, payload)
        if code in (0x00, 0xFF):
            self._apply_arm_local(partition, mode)
        return code

    async def disarm(self, pin: str, partition: int) -> int:
        """Disarm a partition. Returns 0xEF result code (0x00 = ok)."""
        payload = _encode_user_code(pin) + _le_bitmask([partition], 4)
        code = await self._send_action(CMD_DISARM, payload)
        if code in (0x00, 0xFF):
            # Don't wait for the next poll — clear exit/armed so the app
            # stops Exit_Delay beeps even if the follow-up PDU is slow.
            self._apply_disarm_local(partition)
        return code

    async def clear_alarm(self, pin: str, partition: int) -> int:
        """Silence alarm without disarming. Returns 0xEF result code."""
        payload = _encode_user_code(pin) + _le_bitmask([partition], 4)
        code = await self._send_action(CMD_CLEAR_ALARM, payload)
        if code in (0x00, 0xFF):
            self.state.partitions_alarm.discard(partition)
            self.state.partitions_fire.discard(partition)
        return code

    def _apply_arm_local(self, partition: int, mode: int) -> None:
        cmd = _MODE_TO_ARMED_CMD.get(mode, CMD_PART_ARMED_MODE0)
        for c in list(self._armed_by_cmd):
            self._armed_by_cmd[c].discard(partition)
        self._armed_by_cmd.setdefault(cmd, set()).add(partition)
        self._armed_mode_sticky[partition] = mode
        self.state.partitions_entry.discard(partition)
        # Uitloop vasthouden tot het paneel 0x0F/0x10 zet en daarna weer wist.
        # Een lege uitloop-poll mag de status niet al op Armed zetten.
        self._start_exit_hold(partition)
        self.state.partitions_armed_mode[partition] = mode

    def _apply_disarm_local(self, partition: int) -> None:
        for c in list(self._armed_by_cmd):
            self._armed_by_cmd[c].discard(partition)
        self._armed_mode_sticky.pop(partition, None)
        self._rebuild_armed()
        self.state.partitions_entry.discard(partition)
        self.state.partitions_exit.discard(partition)
        self.state.partitions_exit_under_10.discard(partition)
        self._panel_exit.discard(partition)
        self._exit_hold_until.pop(partition, None)
        self._exit_confirmed.discard(partition)
        self._exit_clear_since.pop(partition, None)
        for c in list(self._exit_by_cmd):
            self._exit_by_cmd[c].discard(partition)
        self.state.partitions_armed_mode.pop(partition, None)
        self.state.partitions_alarm.discard(partition)
        self.state.partitions_fire.discard(partition)

    async def bypass(self, pin: str, zones: list[int], on: bool) -> int:
        """Bypass/unbypass zones. Returns 0xEF result code (0x00 = ok)."""
        cmd = CMD_ZONES_BYPASS if on else CMD_ZONES_UNBYP
        payload = _encode_user_code(pin) + _le_bitmask(zones, self._io_mask_bytes())
        return await self._send_action(cmd, payload)

    async def outputs_on(self, pin: str, outputs: list[int]) -> int:
        """Switch outputs on (0x88). Returns 0xEF result code."""
        payload = _encode_user_code(pin) + _le_bitmask(outputs, self._io_mask_bytes())
        return await self._send_action(CMD_OUTPUTS_ON, payload)

    async def outputs_off(self, pin: str, outputs: list[int]) -> int:
        """Switch outputs off (0x89). Returns 0xEF result code."""
        payload = _encode_user_code(pin) + _le_bitmask(outputs, self._io_mask_bytes())
        return await self._send_action(CMD_OUTPUTS_OFF, payload)

    async def open_door(
        self,
        pin: str,
        outputs: list[int] | None = None,
        expanders: list[int] | None = None,
    ) -> int:
        """Open door/gate outputs (0x8A, DLOADX fn 101) and/or expander doors.

        ``outputs`` = panel output numbers (1–256). ``expanders`` = expander
        addresses whose onboard door contact should open (bitmask of 8 bytes).
        At least one of the two lists must be non-empty.
        """
        outs = outputs or []
        exps = expanders or []
        if not outs and not exps:
            raise ValueError("open_door requires outputs and/or expanders")
        payload = (
            _encode_user_code(pin)
            + _le_bitmask(outs, self._io_mask_bytes())
            + _le_bitmask(exps, 8)
        )
        return await self._send_action(CMD_OPEN_DOOR, payload)

    async def read_device_name(self, device_type: int, number: int) -> DeviceName | None:
        """Query one DLOADX name.

        Returns a ``DeviceName`` (``name=""`` means unused).
        ``None`` means timeout or not connected.
        """
        if not self._connected or self._writer is None:
            return None
        async with self._io_lock:
            return await self._read_device_name_locked(device_type, number)

    async def _read_device_name_locked(
        self, device_type: int, number: int
    ) -> DeviceName | None:
        """One 0xEE read. Caller must hold ``_io_lock``."""
        num_byte = 0 if number == 256 else number
        if self._crypto is not None:
            frames = await self._exchange_encrypted(
                CMD_READ_NAME, bytes([device_type, num_byte])
            )
        else:
            frames = await self._exchange_plain(
                CMD_READ_NAME, bytes([device_type, num_byte])
            )
        if not frames:
            return None
        for frame in frames:
            if not frame:
                continue
            if frame[0] == CMD_NEW_DATA:
                return DeviceName(
                    device_type=device_type,
                    number=number,
                    function=0,
                    name="",
                )
            parsed = parse_device_name(frame)
            if parsed is not None:
                return parsed
        return None

    def _io_mask_bytes(self) -> int:
        return 32 if self._wide_io else 16

    def _status_payload(self, cmd: int) -> bytes:
        """Extra byte vraagt 32-byte zonebitmasks. Andere status blijft 1 byte."""
        if self._wide_io and cmd in (CMD_ZONES_VIOLATED, CMD_ZONES_BYPASSED):
            return b"\x00"
        return b""

    async def read_panel_layout(self) -> PanelLayout:
        """Dump named partitions, zones and outputs up to the panel maximum.

        Holds ``_io_lock`` for the whole dump so the status poller cannot
        inject query frames between 0xEE reads (that used to yield partitions
        but zero zones).
        """
        if not self._connected or self._writer is None:
            raise ConnectionError("Satel not connected")

        async with self._io_lock:
            # Drop leftovers from the last poll cycle before the name dump.
            self._buf.clear()

            zone_limit, output_limit = await self._layout_limits_locked()

            partitions: list[PanelPartition] = []
            timeouts = 0
            for n in range(1, _MAX_PARTITIONS + 1):
                dn = await self._read_device_name_locked(NAME_TYPE_PARTITION, n)
                if dn is None:
                    timeouts += 1
                    if timeouts >= 8:
                        raise TimeoutError(
                            "Het paneel reageert niet op naam-uitlezing. "
                            "Controleer de ETHM-1 integratie (commando 0xEE)."
                        )
                    continue
                timeouts = 0
                if dn.name:
                    partitions.append(
                        PanelPartition(number=dn.number, name=dn.name)
                    )

            zones = await self._read_zones_locked(zone_limit)
            outputs = await self._read_outputs_locked(output_limit)
            return PanelLayout(
                partitions=partitions, zones=zones, outputs=outputs
            )

    async def _read_outputs_locked(self, output_limit: int) -> list[PanelOutput]:
        """Named outputs within capacity (0xEE type 4). Caller holds lock."""
        outputs: list[PanelOutput] = []
        timeouts = 0
        limit = max(1, min(output_limit, _MAX_OUTPUTS))
        for n in range(1, limit + 1):
            dn = await self._read_device_name_locked(NAME_TYPE_OUTPUT, n)
            if dn is None:
                timeouts += 1
                if timeouts >= 16 and n > 32 and not outputs:
                    break
                if timeouts >= 24:
                    break
                continue
            timeouts = 0
            # Functie 0 = niet gebruikt in DLOADX. Die uitgang is niet
            # geactiveerd, ook niet als de INT-KNX-2 het nummer heeft gekregen.
            if not dn.name or not output_is_programmed(dn.function):
                continue
            outputs.append(
                PanelOutput(
                    output_number=dn.number,
                    name=dn.name,
                    function=dn.function,
                    suggest_door=suggest_output_is_door(dn.name, dn.function),
                )
            )
        return outputs

    async def _layout_limits_locked(self) -> tuple[int, int]:
        """Scan tot het paneelmaximum. Caller holds lock."""
        panel_type = await self._read_panel_type_locked()
        zone_limit, output_limit = panel_scan_limits(panel_type, self._wide_io)
        if panel_type == 72 and not self._wide_io:
            log.warning(
                "Satel: INTEGRA 256 Plus, maar de module levert geen "
                "32-byte lijsten. Zones en uitgangen 129–256 blijven buiten bereik."
            )
        log.info(
            "Satel: paneeltype=%s wide_io=%s → zones=%s uitgangen=%s",
            panel_type,
            self._wide_io,
            zone_limit,
            output_limit,
        )
        return zone_limit, output_limit

    async def _read_panel_type_locked(self) -> int | None:
        """0x7E → Integra type byte, or None on failure."""
        if self._crypto is not None:
            frames = await self._exchange_encrypted(CMD_INTEGRA_VERSION)
        else:
            frames = await self._exchange_plain(CMD_INTEGRA_VERSION)
        for frame in frames:
            if frame and frame[0] == CMD_INTEGRA_VERSION and len(frame) >= 2:
                return frame[1]
        return None

    async def _probe_wide_io_locked(self) -> None:
        """0x7C: laatste byte bit 0 = 32-byte zone- en uitganglijsten."""
        self._wide_io = False
        if self._crypto is not None:
            frames = await self._exchange_encrypted(CMD_MODULE_VERSION)
        else:
            frames = await self._exchange_plain(CMD_MODULE_VERSION)
        for frame in frames:
            if frame and frame[0] == CMD_MODULE_VERSION and len(frame) >= 13:
                self._wide_io = bool(frame[12] & 0x01)
                log.info("Satel: module 32-byte zone/uitgang = %s", self._wide_io)
                return
        log.info("Satel: modulecapaciteit onbekend, zone/uitgang 1–128")

    async def _read_zones_locked(self, zone_limit: int) -> list[PanelZone]:
        """Zones met naam binnen capaciteit; type 5 = alleen met partitie.

        Probeert eerst 0xEE type 5 (partitietoewijzing). Alleen terugval op
        type 1 als type 5 echt niet ondersteund wordt — niet als alle zones
        partitie 0 hebben (dat zijn juist ongebruikte slots).
        Caller moet ``_io_lock`` vasthouden.
        """
        limit = max(1, min(zone_limit, _MAX_ZONES))
        zones, type5_ok = await self._scan_zones_locked(
            NAME_TYPE_ZONE_WITH_PART, limit
        )
        if type5_ok:
            return zones
        log.info("Satel: zone type 5 niet bruikbaar, terugval op type 1")
        zones, _ = await self._scan_zones_locked(NAME_TYPE_ZONE, limit)
        return zones

    async def _scan_zones_locked(
        self, zone_type: int, zone_limit: int
    ) -> tuple[list[PanelZone], bool]:
        zones: list[PanelZone] = []
        timeouts = 0
        type5_supported = False
        require_partition = zone_type == NAME_TYPE_ZONE_WITH_PART
        for n in range(1, zone_limit + 1):
            dn = await self._read_device_name_locked(zone_type, n)
            if dn is None:
                timeouts += 1
                if timeouts >= 16 and n > 32 and not zones:
                    break
                if timeouts >= 24:
                    break
                continue
            timeouts = 0
            # Echte type-5-frames hebben een partitiebyte (ook 0 = ongebruikt).
            # 0xEF-leegtes echoën device_type=5 zonder partitie → telt niet mee.
            if dn.partition is not None:
                type5_supported = True
            # Fabrieksnaam (Zone 17) = in DLOADX niet in gebruik.
            # Type 5: partitie 0 of buiten 1–32 = niet toegewezen.
            if not zone_used_in_dloadx(
                dn.name,
                dn.number,
                dn.partition,
                require_partition=require_partition,
            ):
                continue
            part = dn.partition
            if part is not None and (part < 1 or part > 32):
                part = None
            zones.append(PanelZone(
                zone_number=dn.number,
                name=dn.name,
                reaction=dn.function,
                device_type=infer_device_type(dn.name, dn.function),
                partition=part,
            ))
        return zones, type5_supported

    async def _send_action(self, cmd: int, payload: bytes) -> int:
        """Send a control command and return the final 0xEF result code.

        Raises ``ConnectionError`` when offline. ``0x00`` / ``0xFF`` = accepted.
        ``0x01`` = unknown / wrong user code (see ETHM-1 protocol).
        """
        if self._writer is None or not self._connected:
            log.warning("Satel: cannot send cmd 0x%02X – not connected", cmd)
            raise ConnectionError("Satel not connected")
        try:
            async with self._io_lock:
                if self._crypto is not None:
                    frames = await self._exchange_encrypted(cmd, payload)
                    code = _final_ef_result(frames)
                    # 0xFF = "accepted, will process" — wait briefly for the real
                    # result (not a full dead-link 10s read).
                    if code == 0xFF:
                        try:
                            more = await self._read_encrypted_followup(
                                timeout=_ACTION_FOLLOWUP_TIMEOUT,
                            )
                            code = _final_ef_result(more) if more else code
                        except asyncio.TimeoutError:
                            log.info(
                                "Satel: cmd 0x%02X – 0xFF follow-up timed out; "
                                "treating as accepted",
                                cmd,
                            )
                            code = 0x00
                else:
                    frames = await self._exchange_plain_action(cmd, payload)
                    code = _final_ef_result(frames)
            if code is None:
                log.warning("Satel: cmd 0x%02X – no 0xEF result", cmd)
                # Panel silent: keep previous behaviour (treat as sent).
                return 0x00
            log.info("Satel: cmd 0x%02X → result 0x%02X", cmd, code)
            return code
        except ConnectionError:
            raise
        except Exception as exc:
            log.warning("Satel: failed to send cmd 0x%02X: %s", cmd, exc)
            raise ConnectionError(str(exc)) from exc

    # ------------------------------------------------------------------
    # Internal loop
    # ------------------------------------------------------------------

    async def _run(self) -> None:
        while True:
            try:
                await self._session()
            except asyncio.CancelledError:
                raise
            except Exception as exc:
                log.warning("Satel connection lost: %s – retrying in %.0fs",
                            exc, _CONNECT_RETRY)
            finally:
                self._connected = False
                self._crypto = None
                self._writer = None
                self._reader = None
            await asyncio.sleep(_CONNECT_RETRY)

    async def _session(self) -> None:
        log.info("Connecting to Satel %s:%s%s …", self.host, self.port,
                 " (encrypted)" if self.integration_key else "")
        reader, writer = await asyncio.wait_for(
            asyncio.open_connection(self.host, self.port),
            timeout=_CONNECT_RETRY,
        )
        self._reader = reader
        self._writer = writer
        self._buf = bytearray()
        self._armed_by_cmd.clear()
        self._exit_by_cmd.clear()
        self._armed_mode_sticky.clear()
        self._panel_exit.clear()
        self._exit_hold_until.clear()
        self._exit_confirmed.clear()
        self._exit_clear_since.clear()
        self._armed_last_seen.clear()
        self._poll_primed = False
        # Stale Exit_Delay / Armed across reconnect kept the app beeping.
        self.state.clear()
        # A fresh encryption handler per connection (rolling counter resets).
        self._crypto = (
            EncryptedCommunicationHandler(self.integration_key)
            if self.integration_key else None
        )
        try:
            async with self._io_lock:
                await self._probe_wide_io_locked()
        except Exception as exc:
            self._wide_io = False
            log.info("Satel: modulecapaciteit niet gelezen: %s", exc)
        self._connected = True
        log.info("Satel connected.")

        try:
            if self._crypto is not None:
                await self._poll_encrypted()
            else:
                await self._poll_plain()
        finally:
            self._writer = None
            self._reader = None
            self._crypto = None
            writer.close()
            try:
                await writer.wait_closed()
            except Exception:
                pass

    # --- Plain-text polling -------------------------------------------------

    async def _poll_plain(self) -> None:
        assert self._reader and self._writer
        writer = self._writer
        while True:
            # Hold the IO lock for the whole send+read so 0xEE dumps never
            # race the poller on the same StreamReader.
            async with self._io_lock:
                for cmd in _QUERY_CMDS:
                    writer.write(_build_frame(cmd, self._status_payload(cmd)))
                await writer.drain()
                await self._collect_plain(_POLL_READ_WINDOW)
                self._finish_poll_cycle()
            delay = (
                _POLL_INTERVAL_EXIT
                if self.state.partitions_exit
                else _POLL_INTERVAL
            )
            await asyncio.sleep(delay)

    async def _collect_plain(self, window: float) -> None:
        """Read plaintext status replies. Caller holds ``_io_lock``.

        The old loop always sat out the full window, so a cycle was
        window + sleep (~2.3 s). Stop shortly after the last reply so a
        keypad disarm reaches the app in well under a second.
        """
        assert self._reader
        reader = self._reader
        loop = asyncio.get_event_loop()
        deadline = loop.time() + window
        got_frame = False
        idle_deadline: float | None = None
        while True:
            now = loop.time()
            if now >= deadline:
                break
            if got_frame and idle_deadline is not None and now >= idle_deadline:
                break
            wait_until = deadline
            if got_frame and idle_deadline is not None:
                wait_until = min(deadline, idle_deadline)
            try:
                chunk = await asyncio.wait_for(
                    reader.read(512),
                    timeout=max(0.02, wait_until - now),
                )
            except asyncio.TimeoutError:
                break
            if not chunk:
                raise ConnectionResetError("EOF from Satel module")
            self._buf.extend(chunk)
            frames, self._buf = _parse_frames(self._buf)
            for frame in frames:
                self._handle_frame(frame)
            if frames:
                got_frame = True
                idle_deadline = loop.time() + _POLL_IDLE_GAP

    # --- Encrypted polling --------------------------------------------------

    async def _poll_encrypted(self) -> None:
        while True:
            for cmd in _QUERY_CMDS:
                async with self._io_lock:
                    await self._exchange_encrypted(cmd, self._status_payload(cmd))
            self._finish_poll_cycle()
            delay = (
                _POLL_INTERVAL_EXIT
                if self.state.partitions_exit
                else _POLL_INTERVAL
            )
            await asyncio.sleep(delay)

    async def _request(self, cmd: int, payload: bytes = b'') -> list[bytes]:
        """Send one command and return response frames. Serialised on ``_io_lock``."""
        if self._writer is None or not self._connected:
            return []
        async with self._io_lock:
            if self._crypto is not None:
                return await self._exchange_encrypted(cmd, payload)
            return await self._exchange_plain(cmd, payload)

    async def _exchange_plain(self, cmd: int, payload: bytes = b'',
                             timeout: float = _NAME_READ_TIMEOUT) -> list[bytes]:
        """Send one plaintext command and wait for its reply. Caller holds ``_io_lock``."""
        assert self._reader and self._writer
        self._writer.write(_build_frame(cmd, payload))
        await self._writer.drain()
        loop = asyncio.get_event_loop()
        deadline = loop.time() + timeout
        collected: list[bytes] = []
        while loop.time() < deadline:
            try:
                chunk = await asyncio.wait_for(
                    self._reader.read(512),
                    timeout=max(0.05, deadline - loop.time()),
                )
            except asyncio.TimeoutError:
                break
            if not chunk:
                raise ConnectionResetError("EOF from Satel module")
            self._buf.extend(chunk)
            frames, self._buf = _parse_frames(self._buf)
            for frame in frames:
                self._handle_frame(frame)
                collected.append(frame)
                if frame and frame[0] in (cmd, CMD_NEW_DATA):
                    return collected
        return collected

    async def _exchange_plain_action(
        self, cmd: int, payload: bytes = b'', timeout: float = 2.5
    ) -> list[bytes]:
        """Plaintext control cmd: keep reading until a non-0xFF 0xEF result."""
        assert self._reader and self._writer
        self._writer.write(_build_frame(cmd, payload))
        await self._writer.drain()
        loop = asyncio.get_event_loop()
        deadline = loop.time() + timeout
        collected: list[bytes] = []
        while loop.time() < deadline:
            try:
                chunk = await asyncio.wait_for(
                    self._reader.read(512),
                    timeout=max(0.05, deadline - loop.time()),
                )
            except asyncio.TimeoutError:
                break
            if not chunk:
                raise ConnectionResetError("EOF from Satel module")
            self._buf.extend(chunk)
            frames, self._buf = _parse_frames(self._buf)
            for frame in frames:
                self._handle_frame(frame)
                collected.append(frame)
                if (
                    frame
                    and frame[0] == CMD_NEW_DATA
                    and len(frame) >= 2
                    and frame[1] != 0xFF
                ):
                    return collected
        return collected

    async def _exchange_encrypted(self, cmd: int, payload: bytes = b'') -> list[bytes]:
        """Send one encrypted frame and read its single response PDU.

        Must be called while holding ``self._io_lock`` (mutates crypto state).
        """
        assert self._reader and self._writer and self._crypto
        reader, writer, crypto = self._reader, self._writer, self._crypto

        pdu = crypto.prepare_pdu(_build_frame(cmd, payload))
        writer.write(len(pdu).to_bytes(1, "big") + pdu)
        await writer.drain()

        return await self._read_encrypted_followup()

    async def _read_encrypted_followup(
        self, timeout: float = _READ_TIMEOUT
    ) -> list[bytes]:
        """Read one encrypted response PDU. Caller holds ``_io_lock``."""
        assert self._reader and self._crypto
        reader, crypto = self._reader, self._crypto
        len_byte = await asyncio.wait_for(reader.readexactly(1), timeout)
        data = await asyncio.wait_for(
            reader.readexactly(len_byte[0]), timeout)
        decrypted = crypto.extract_data_from_pdu(data)
        frames, _ = _parse_frames(bytearray(decrypted))
        for frame in frames:
            self._handle_frame(frame)
        return frames

    # --- Frame handling -----------------------------------------------------

    def _handle_frame(self, body: bytes) -> None:
        if not body:
            return
        cmd     = body[0]
        payload = body[1:]

        if cmd == CMD_ZONES_VIOLATED:
            self.state.zones_violated = _bits_to_set(payload)
        elif cmd == CMD_ZONES_BYPASSED:
            self.state.zones_bypassed = _bits_to_set(payload)
        elif cmd in (CMD_PART_ARMED_MODE0, CMD_PART_ARMED_MODE1,
                     CMD_PART_ARMED_MODE2, CMD_PART_ARMED_MODE3):
            self._update_armed(cmd, _bits_to_set(payload))
        elif cmd == CMD_PART_ENTRY_TIME:
            self.state.partitions_entry = _bits_to_set(payload)
        elif cmd in (CMD_PART_EXIT_OVER_10, CMD_PART_EXIT_UNDER_10):
            self._update_exit(cmd, _bits_to_set(payload))
        elif cmd == CMD_PART_ALARM:
            self.state.partitions_alarm = _bits_to_set(payload)
        elif cmd == CMD_PART_FIRE_ALARM:
            self.state.partitions_fire = _bits_to_set(payload)
        elif cmd in (CMD_NEW_DATA, CMD_READ_NAME):
            pass  # command result / name dump (handled by the requester)
        else:
            log.debug("Unhandled Satel cmd 0x%02X", cmd)

    def _rebuild_armed(self) -> None:
        """Recompute union + per-partition mode from ``_armed_by_cmd``.

        While a partition is still in exit delay the panel sometimes omits it
        from the armed-mode bitmasks for a poll or two. Keep the last known
        mode so the app can mute quiet-exit beeps without a gap.

        Sticky arm mode wins while the partition is still armed/exiting: the
        panel often reports mode 2 (Aanwezig) for a reply or two before mode 3
        (Nacht) after a night arm.
        """
        modes: dict[int, int] = {}
        for cmd, parts in self._armed_by_cmd.items():
            mode = _ARMED_CMD_TO_MODE.get(cmd)
            if mode is None:
                continue
            for p in parts:
                modes[p] = mode
        for p in self.state.partitions_exit:
            prev = self.state.partitions_armed_mode.get(p)
            if prev is not None:
                # Exit: always keep the mode we armed with (bitmasks lag).
                modes[p] = prev
        for p, sticky in list(self._armed_mode_sticky.items()):
            if p in modes or p in self.state.partitions_exit:
                modes[p] = sticky
            else:
                # Paneel heeft uitgeschakeld (bijv. code op het bedienpaneel).
                self._armed_mode_sticky.pop(p, None)
        self.state.partitions_armed = set(modes)
        self.state.partitions_armed_mode = modes

    def _panel_armed_now(self) -> set[int]:
        armed: set[int] = set()
        for parts in self._armed_by_cmd.values():
            armed |= parts
        return armed

    def _start_exit_hold(self, partition: int) -> None:
        if partition not in self._panel_exit:
            self._exit_hold_until[partition] = time.monotonic() + _EXIT_HOLD_S
            self._exit_confirmed.discard(partition)
        self._reconcile_exit()

    def _finish_poll_cycle(self) -> None:
        """Na een volledige statusronde: nieuwe inschakeling nog als uitloop tonen."""
        armed = self._panel_armed_now()
        if self._poll_primed:
            for partition in armed - self._armed_last_seen:
                if partition not in self._panel_exit:
                    self._exit_hold_until.setdefault(
                        partition, time.monotonic() + _EXIT_HOLD_S
                    )
        self._armed_last_seen = armed
        self._poll_primed = True
        self._reconcile_exit()

    def _reconcile_exit(self) -> None:
        """Publiceer uitloop zolang het paneel die meldt, of de hold nog loopt.

        Armed tijdens de uitloop is nog geen ingeschakeld. Pas als de
        uitloopbits weg zijn, of de hold verstrijkt zonder uitloop, wordt
        de partitie Armed.
        """
        now = time.monotonic()
        published = set(self._panel_exit)
        for partition in self._panel_exit:
            self._exit_confirmed.add(partition)
            self._exit_clear_since.pop(partition, None)
            self._exit_hold_until.pop(partition, None)
        # Uitloopbits kunnen één poll wegvallen terwijl de uitloop nog loopt.
        # Pas Armed als ze lang genoeg weg zijn.
        for partition in list(self._exit_confirmed):
            if partition in self._panel_exit:
                continue
            since = self._exit_clear_since.setdefault(partition, now)
            if now - since < _EXIT_CLEAR_STABLE_S:
                published.add(partition)
            else:
                self._exit_confirmed.discard(partition)
                self._exit_clear_since.pop(partition, None)
        for partition, until in list(self._exit_hold_until.items()):
            if partition in self._panel_exit or partition in published:
                self._exit_hold_until.pop(partition, None)
            elif now < until:
                published.add(partition)
            else:
                self._exit_hold_until.pop(partition, None)
        under = set(self._exit_by_cmd.get(CMD_PART_EXIT_UNDER_10, set()))
        self.state.partitions_exit = published
        self.state.partitions_exit_under_10 = under & published
        self._rebuild_armed()

    def _update_armed(self, cmd: int, value: set[int]) -> None:
        previous = self._panel_armed_now()
        self._armed_by_cmd[cmd] = value
        if self._poll_primed:
            for partition in self._panel_armed_now() - previous:
                if (
                    partition not in self._armed_last_seen
                    and partition not in self._panel_exit
                ):
                    self._exit_hold_until.setdefault(
                        partition, time.monotonic() + _EXIT_HOLD_S
                    )
        self._reconcile_exit()

    def _update_exit(self, cmd: int, value: set[int]) -> None:
        """Merge 0x0F (>10 s) and 0x10 (<10 s) exit bitmasks.

        Last 10 seconds live only in 0x10; that drives ``exit_final`` so the
        app can switch to the rapid short-beep cadence like a real keypad.
        """
        self._exit_by_cmd[cmd] = value
        over = set(self._exit_by_cmd.get(CMD_PART_EXIT_OVER_10, set()))
        under = set(self._exit_by_cmd.get(CMD_PART_EXIT_UNDER_10, set()))
        # Mutual exclusion: under-10 wins if a bit somehow appears in both.
        over -= under
        self._exit_by_cmd[CMD_PART_EXIT_OVER_10] = over
        panel = over | under
        if cmd == CMD_PART_EXIT_OVER_10:
            # 0x0F wordt vóór 0x10 gelezen. Tussen >10 s en <10 s is 0x0F
            # al leeg en 0x10 nog de vorige (lege) poll. Die partitie blijft
            # in uitloop tot 0x10 deze ronde is bijgewerkt.
            panel |= self._panel_exit - under
        self._panel_exit = panel
        self._reconcile_exit()
