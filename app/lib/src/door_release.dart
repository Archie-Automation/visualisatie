/// Naamheuristiek: KNX-deur/poort zonder apart device-type.
///
/// Gebruikt voor universele knoppanelen en custom systeemtegels. Geen GA-
/// inferentie — alleen installer-gekozen namen.
library;

import 'knx_alarm.dart';
import 'models.dart';
import 'satel_api.dart';
import 'system_category.dart';

const _doorNameNeedles = <String>[
  'deur',
  'door',
  'poort',
  'gate',
  'hek',
  'toegang',
  'entry',
  'exit',
  'garage',
];

/// True wanneer de tekst op een deur-/poortsturing lijkt.
bool looksLikeDoorReleaseName(String? name) {
  final lowered = (name ?? '').trim().toLowerCase();
  if (lowered.isEmpty) return false;
  return _doorNameNeedles.any(lowered.contains);
}

/// Satel of KNX-alarm in een beveiligde fase (aan / uitloop / inloop / alarm).
bool houseAlarmIsSecured({
  required SatelStatus satel,
  required KnxAlarmStatus knx,
}) {
  if (satel.anyPartitionSecured) return true;
  if (!knx.enabled) return false;
  switch (knx.phase) {
    case 'off':
    case '':
      return false;
    default:
      return true;
  }
}

/// Universeel paneel, knoplabel, of custom systeemtegel met deur-achtige naam.
bool deviceLooksLikeDoorRelease(
  Device device,
  HouseConfig? cfg, {
  String? buttonLabel,
}) {
  if (looksLikeDoorReleaseName(device.name)) return true;
  if (looksLikeDoorReleaseName(buttonLabel)) return true;
  if (cfg == null) return false;

  final slug = systemSlugForDevice(device, cfg);
  if (slug != null) {
    final sys = houseSystemBySlug(slug, cfg);
    if (sys != null && looksLikeDoorReleaseName(sys.name)) return true;
  }

  for (final custom in cfg.customHouseSystems) {
    if (!custom.deviceIds.contains(device.id)) continue;
    if (looksLikeDoorReleaseName(custom.name)) return true;
  }
  return false;
}

bool? _triBool(Object? v) {
  if (v == true) return true;
  if (v == false) return false;
  return null;
}

/// Of bij ingeschakeld alarm om bevestiging moet worden gevraagd.
///
/// Volgorde: apparaat-vlag → tegel-vlag → naamheuristiek (aan).
bool doorConfirmWhenArmedEnabled(
  Device device,
  HouseConfig? cfg, {
  String? buttonLabel,
}) {
  final onDevice = _triBool(device.raw['confirmWhenArmed']);
  if (onDevice != null) return onDevice;

  if (cfg != null) {
    for (final custom in cfg.customHouseSystems) {
      if (!custom.deviceIds.contains(device.id) &&
          systemSlugForDevice(device, cfg) != custom.id) {
        continue;
      }
      if (custom.confirmWhenArmed != null) {
        return custom.confirmWhenArmed!;
      }
    }
  }

  return deviceLooksLikeDoorRelease(device, cfg, buttonLabel: buttonLabel);
}
