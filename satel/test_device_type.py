"""Quick checks for DLOADX name → device type inference + zone capacity."""

import time

from satel.protocol import (
    CMD_READ_NAME,
    NAME_TYPE_OUTPUT,
    NAME_TYPE_ZONE_WITH_PART,
    OUTPUT_FUNCTION_DOOR,
    _le_bitmask,
    device_type_from_name,
    infer_device_type,
    output_is_programmed,
    panel_scan_limits,
    parse_device_name,
    suggest_output_is_door,
    zone_name_is_factory,
    zone_used_in_dloadx,
)
from satel.protocol import SatelClient


def test_name_hints() -> None:
    assert device_type_from_name("PIR woonkamer") == "pir_beweging"
    assert device_type_from_name("Bewegingsmelder Hal") == "pir_beweging"
    assert device_type_from_name("Achterdeur") == "magneetcontact"
    assert device_type_from_name("Raam keuken") == "magneetcontact"
    assert device_type_from_name("Deur/raam contact") == "magneetcontact"
    assert device_type_from_name("Rookmelder overloop") == "rookmelder"
    assert device_type_from_name("Watermelder kelder") == "watermelder"
    assert device_type_from_name("Paniekknop slaap") == "paniekknop"
    assert device_type_from_name("Glasbreuk woon") == "glasbreuk"
    assert device_type_from_name("Trilcontact raam") == "trilcontact"
    assert device_type_from_name("Gas keuken") == "gasmelder"
    assert device_type_from_name("MC achterdeur") == "magneetcontact"
    assert device_type_from_name("mc-hal") == "magneetcontact"
    assert device_type_from_name("BM overloop") == "pir_beweging"
    assert device_type_from_name("RM zolder") == "rookmelder"
    assert device_type_from_name("GB woon") == "glasbreuk"
    assert device_type_from_name("Schakelaar hal") == "schakelen"
    assert device_type_from_name("Zone 12") is None
    # "mc" alleen als token, niet als substring van een langer woord
    assert device_type_from_name("MCextra") is None


def test_infer_prefers_name() -> None:
    assert infer_device_type("PIR gang", reaction=4) == "pir_beweging"
    assert infer_device_type("Onbekend", reaction=3) == "rookmelder"
    assert infer_device_type("Onbekend", reaction=0) == "magneetcontact"


def test_parse_zone_with_partition() -> None:
    # 0xEE, type 5, zone 3, reaction 0, 16 name bytes "MC hal", pad, partition 2
    name = b"MC hal".ljust(16, b" ")
    body = bytes([CMD_READ_NAME, NAME_TYPE_ZONE_WITH_PART, 3, 0]) + name + bytes([2])
    dn = parse_device_name(body)
    assert dn is not None
    assert dn.number == 3
    assert dn.name == "MC hal"
    assert dn.partition == 2


def test_parse_zone_unused_partition_zero() -> None:
    name = b"Zone 17".ljust(16, b" ")
    body = bytes([CMD_READ_NAME, NAME_TYPE_ZONE_WITH_PART, 17, 5]) + name + bytes([0])
    dn = parse_device_name(body)
    assert dn is not None
    assert dn.partition == 0


def test_panel_scan_limits() -> None:
    # Integra 64 en 64 Plus: zones en uitgangen tot 64.
    assert panel_scan_limits(2, False) == (64, 64)
    assert panel_scan_limits(66, False) == (64, 64)
    # Integra 128, 128 Plus en 128-WRL: tot 128, ook zonder 32-byte module.
    for panel_type in (3, 4, 132, 67):
        assert panel_scan_limits(panel_type, False) == (128, 128)
        assert panel_scan_limits(panel_type, True) == (128, 128)
    # Integra 24/32 blijven op hun eigen maximum.
    assert panel_scan_limits(0, False) == (24, 24)
    assert panel_scan_limits(1, False) == (32, 32)
    # Integra 256 Plus: 256 alleen als de module 32-byte lijsten aankan.
    assert panel_scan_limits(72, False) == (128, 128)
    assert panel_scan_limits(72, True) == (256, 256)
    # Onbekend type: tot 128, zodat een Integra 128 niet half wordt gelezen.
    assert panel_scan_limits(None, False) == (128, 128)
    assert panel_scan_limits(999, False) == (128, 128)


def test_output_is_programmed() -> None:
    assert output_is_programmed(0) is False
    assert output_is_programmed(101) is True


def test_unused_zone_keeps_factory_name() -> None:
    assert zone_name_is_factory("Zone 17", 17) is True
    assert zone_name_is_factory("Wejście 64", 64) is True
    assert zone_name_is_factory("PIR zolder", 17) is False
    assert zone_used_in_dloadx("Zone 17", 17, 1, require_partition=True) is False
    assert zone_used_in_dloadx("Voordeur", 1, 1, require_partition=True) is True
    assert zone_used_in_dloadx("Voordeur", 1, 0, require_partition=True) is False


def test_arm_mode_names_keep_installer_text() -> None:
    from satel.config_schema import ArmModeConfig, migrate_arm_mode_name

    assert migrate_arm_mode_name(0, "Afwezig") == "Afwezig"
    assert migrate_arm_mode_name(1, "Deel 1") == "Deel 1"
    assert migrate_arm_mode_name(2, "Aanwezig") == "Aanwezig"
    assert migrate_arm_mode_name(3, "Nacht") == "Nacht"
    assert migrate_arm_mode_name(2, "Avond") == "Avond"
    assert migrate_arm_mode_name(0, "  ") == "volledig inschakelen"
    assert ArmModeConfig(mode=0, name="Afwezig").name == "Afwezig"


def test_arm_stays_exit_until_panel_exit_ends() -> None:
    client = SatelClient("127.0.0.1", 7094)
    client._poll_primed = True
    client._apply_arm_local(1, 0)
    assert client.state.partition_state(1) == "Exit_Delay"
    # Lege uitloop-poll mag de hold niet wissen.
    client._update_exit(0x0F, set())
    client._update_exit(0x10, set())
    assert client.state.partition_state(1) == "Exit_Delay"
    client._update_exit(0x0F, {1})
    assert client.state.partition_state(1) == "Exit_Delay"
    client._update_armed(0x0A, {1})
    client._update_exit(0x0F, set())
    # 0x0F leeg, 0x10 nog niet gelezen: nog steeds uitloop, geen Armed.
    assert client.state.partition_state(1) == "Exit_Delay"
    client._update_exit(0x10, {1})
    assert client.state.partition_state(1) == "Exit_Delay"
    client._update_exit(0x10, set())
    # Eén lege poll is nog uitloop. Pas na de stabiele tijd Armed.
    assert client.state.partition_state(1) == "Exit_Delay"
    client._exit_clear_since[1] = time.monotonic() - 3
    client._reconcile_exit()
    assert client.state.partition_state(1) == "Armed"


def test_wide_bitmask_covers_integra_128_and_256() -> None:
    legacy = _le_bitmask([1, 128], 16)
    assert legacy[0] & 0x01
    assert legacy[15] & 0x80
    wide = _le_bitmask([128, 129, 256], 32)
    assert wide[15] & 0x80
    assert wide[16] & 0x01
    assert wide[31] & 0x80


def test_suggest_output_is_door() -> None:
    assert suggest_output_is_door("Licht", 0) is False
    assert suggest_output_is_door("Sirene", 5) is False
    assert suggest_output_is_door("Voordeur", 0) is True
    assert suggest_output_is_door("Poort oprit", 12) is True
    assert suggest_output_is_door("Uitgang 3", OUTPUT_FUNCTION_DOOR) is True


def test_parse_output_name() -> None:
    name = b"Voordeur".ljust(16, b" ")
    body = bytes([CMD_READ_NAME, NAME_TYPE_OUTPUT, 7, OUTPUT_FUNCTION_DOOR]) + name
    dn = parse_device_name(body)
    assert dn is not None
    assert dn.device_type == NAME_TYPE_OUTPUT
    assert dn.number == 7
    assert dn.function == OUTPUT_FUNCTION_DOOR
    assert dn.name == "Voordeur"
    # Nummer 0 in het antwoord is zone/uitgang 256.
    body256 = bytes([CMD_READ_NAME, NAME_TYPE_OUTPUT, 0, OUTPUT_FUNCTION_DOOR]) + name
    dn256 = parse_device_name(body256)
    assert dn256 is not None
    assert dn256.number == 256


if __name__ == "__main__":
    test_name_hints()
    test_infer_prefers_name()
    test_parse_zone_with_partition()
    test_parse_zone_unused_partition_zero()
    test_panel_scan_limits()
    test_output_is_programmed()
    test_unused_zone_keeps_factory_name()
    try:
        test_legacy_arm_mode_names_migrate()
    except ModuleNotFoundError:
        print("skip arm-mode migrate: pydantic ontbreekt")
    test_arm_stays_exit_until_panel_exit_ends()
    test_wide_bitmask_covers_integra_128_and_256()
    test_suggest_output_is_door()
    test_parse_output_name()
    print("ok")
