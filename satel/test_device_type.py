"""Quick checks for DLOADX name → device type inference + zone capacity."""

from satel.protocol import (
    CMD_READ_NAME,
    NAME_TYPE_OUTPUT,
    NAME_TYPE_ZONE_WITH_PART,
    OUTPUT_FUNCTION_DOOR,
    device_type_from_name,
    infer_device_type,
    panel_zone_capacity,
    parse_device_name,
    suggest_output_is_door,
)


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


def test_panel_zone_capacity() -> None:
    # Integra 64: 16 onboard, max 64 with expanders
    assert panel_zone_capacity(2, 0) == 16
    assert panel_zone_capacity(2, 8) == 24
    assert panel_zone_capacity(2, 64) == 64
    # Integra 24: all onboard
    assert panel_zone_capacity(0, 0) == 24
    # Unknown type → conservative onboard default via (16, 128) fallback in helper
    assert panel_zone_capacity(999, 0) == 16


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


if __name__ == "__main__":
    test_name_hints()
    test_infer_prefers_name()
    test_parse_zone_with_partition()
    test_parse_zone_unused_partition_zero()
    test_panel_zone_capacity()
    test_suggest_output_is_door()
    test_parse_output_name()
    print("ok")
