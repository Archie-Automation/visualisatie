"""Quick checks for DLOADX name → device type inference."""

from satel.protocol import device_type_from_name, infer_device_type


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


if __name__ == "__main__":
    test_name_hints()
    test_infer_prefers_name()
    print("ok")
