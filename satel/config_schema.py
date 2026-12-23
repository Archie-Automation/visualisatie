"""Pydantic models for the Satel integration configuration."""

from __future__ import annotations

from enum import Enum
from typing import Annotated

from pydantic import BaseModel, Field, model_validator


class DeviceType(str, Enum):
    magneetcontact = "magneetcontact"   # Door / window contact
    pir_beweging   = "pir_beweging"     # PIR motion sensor
    trilcontact    = "trilcontact"      # Vibration / shock
    glasbreuk      = "glasbreuk"        # Glass break
    rookmelder     = "rookmelder"       # Smoke detector
    watermelder    = "watermelder"      # Water leakage
    gasmelder      = "gasmelder"        # Gas leak
    paniekknop     = "paniekknop"       # Panic / holdup button
    sabotage       = "sabotage"         # Tamper / sabotage contact
    schakelen      = "schakelen"        # Switch / key input


class ZoneMapping(BaseModel):
    zone_number: Annotated[int, Field(ge=1, le=256, description="Satel zone number (1-256)")]
    name:        str        = Field(..., description="Human-readable sensor name")
    # Display label kept for the alarm-page grouping and backwards-compat.
    room:        str        = Field("", description="Room display name (label / grouping)")
    # Stable app room id — used to couple the zone to the correct room even
    # when the room is later renamed. Null when not assigned to a room.
    room_id:     str | None = Field(None, description="App room id used for matching")
    device_type: DeviceType
    # Integra partition assignment from 0xEE type 5 (1–32). None = unknown.
    partition: int | None = Field(
        None,
        ge=1,
        le=32,
        description="Partition number this zone belongs to (1–32)",
    )
    # App-only: hide from rooms, meldingen and the customer alarm lists.
    visible: bool = Field(
        True,
        description="Show this zone in the customer app",
    )


class OutputMapping(BaseModel):
    """Satel panel output — typically used as a door/gate release in the app."""

    output_number: Annotated[int, Field(ge=1, le=256, description="Satel output number (1-256)")]
    name: str = Field(..., description="Human-readable output name")
    room: str = Field("", description="Room display name (label / grouping)")
    room_id: str | None = Field(None, description="App room id used for matching")
    # DLOADX output function (101 = controlled gate/door). 0 = unknown.
    function: int = Field(0, ge=0, le=255, description="DLOADX output function code")
    # When true the output appears as a door tile in the assigned room.
    is_door: bool = Field(
        True,
        description="Show/control this output as a door in the app",
    )
    # Prefer ETHM 0x8A (open door) when function is 101; otherwise pulse 0x88.
    prefer_open_door: bool = Field(
        False,
        description="Use 0x8A open-door when possible (fn 101)",
    )
    # Always ask before opening (app-side confirmation).
    confirm_always: bool = Field(
        False,
        description="Always confirm before opening this door",
    )
    # Soft block when any monitored partition is armed / exit / entry / alarm.
    confirm_when_armed: bool = Field(
        True,
        description="Confirm when the alarm is armed before opening",
    )


class ArmModeConfig(BaseModel):
    """A single arm mode offered to the user for a partition.

    `mode` is the Satel arm mode (0 = full/away, 1-3 = installer-defined
    partial modes). `name` is the label shown in the app, chosen to match the
    installer's programming and the users' wishes (e.g. "Volledig", "Nacht").

    `quiet_exit` is app-only: suppress exit-delay beeps (panel exit time
    still applies — Mode 3 only removes entry delay, not exit delay).
    """
    mode: Annotated[int, Field(ge=0, le=3)] = Field(
        0, description="Satel arm mode (0-3)"
    )
    name: str = Field(..., description="Label shown in the app")
    quiet_exit: bool = Field(
        False,
        description="App: no exit-delay beeps for this button",
    )

    @model_validator(mode="after")
    def _rename_legacy_default(self) -> "ArmModeConfig":
        self.name = migrate_arm_mode_name(self.mode, self.name)
        return self


_DEFAULT_ARM_MODE_NAMES = {
    0: "volledig inschakelen",
    1: "gedeeltelijk inschakelen",
    2: "nachtmodus",
    3: "inschakelen zonder vertraging",
}

# Oude standaardlabels. Een eigen knoptekst blijft staan.
_LEGACY_ARM_MODE_NAMES = {
    0: "afwezig",
    1: "deel 1",
    2: "aanwezig",
    3: "nacht",
}


def default_arm_mode_name(mode: int) -> str:
    return _DEFAULT_ARM_MODE_NAMES.get(mode, f"modus {mode}")


def migrate_arm_mode_name(mode: int, name: str) -> str:
    text = (name or "").strip()
    if not text or text.casefold() == _LEGACY_ARM_MODE_NAMES.get(mode):
        return default_arm_mode_name(mode)
    return text


def _default_arm_modes() -> list["ArmModeConfig"]:
    return [
        ArmModeConfig(mode=2, name=default_arm_mode_name(2), quiet_exit=True),
        ArmModeConfig(mode=3, name=default_arm_mode_name(3), quiet_exit=True),
        ArmModeConfig(mode=0, name=default_arm_mode_name(0), quiet_exit=False),
    ]


class PartitionConfig(BaseModel):
    """A single INTEGRA partition that the app can arm/disarm."""
    number: Annotated[int, Field(ge=1, le=32)] = Field(
        ..., description="Partition number (1–32)"
    )
    name: str = Field(..., description="Display name shown in the app")
    arm_modes: list[ArmModeConfig] = Field(
        default_factory=_default_arm_modes,
        description="Arm modes the user can choose for this partition.",
    )
    # App-only filter: empty = all buildings. Not used by the ETHM client.
    building_ids: list[str] = Field(
        default_factory=list,
        description="Building ids where this partition is shown (empty = all).",
    )
    # App-only: hide from the customer alarm pages. The panel still has it.
    visible: bool = Field(
        True,
        description="Show this partition as its own page in the customer app",
    )
    # App-only: hidden partition arms/disarms with this visible partition.
    follow_partition: int | None = Field(
        None,
        ge=1,
        le=32,
        description="Visible partition this hidden partition follows",
    )


class SatelConfig(BaseModel):
    host:         str = Field(..., description="ETHM-1 / INT-ETHER IP address")
    port:         int = Field(7094, ge=1, le=65535)
    password:     str = Field("", description="Integration password (hex string, leave empty if not set)")
    # AES integration key (DLOADX "Encrypted integration"). Empty = plain-text
    # connection (encryption is fully optional).
    integration_key: str = Field("", description="AES integration key; empty = no encryption")
    # User code used by the app to arm/disarm the panel.
    # Stored server-side; never returned via the API (write-only).
    pin:          str | None = Field(None, description="Arm/disarm user code (write-only, never returned by API)")
    partitions:   list[PartitionConfig] = Field(
        default_factory=lambda: [PartitionConfig(number=1, name="Geheel huis")],
        description="One or more partitions to monitor and control.",
    )
    zone_mapping: list[ZoneMapping] = Field(default_factory=list)
    output_mapping: list[OutputMapping] = Field(default_factory=list)

    @model_validator(mode="before")
    @classmethod
    def _migrate_legacy_partition(cls, data: dict) -> dict:
        """Accept old configs that only have `partition: int`."""
        if isinstance(data, dict) and "partition" in data and "partitions" not in data:
            data["partitions"] = [{"number": data.pop("partition"), "name": "Geheel huis"}]
        return data
