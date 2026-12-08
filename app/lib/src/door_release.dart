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

/// Standaardtekst bij openen terwijl het alarm aan staat.
const doorArmedConfirmPrompt = ConfirmPrompt(
  title: 'Deur openen',
  message:
      'Het alarm staat aan. Weet u zeker dat u deze deur wilt openen?',
);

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
