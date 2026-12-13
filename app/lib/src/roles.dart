import 'package:archie_os/l10n/app_localizations.dart';

/// Canonical app roles. Stored `admin` is treated as installer.
enum AppRole { installer, superuser, user }

AppRole normalizeRole(String? role) {
  final r = (role ?? '').trim().toLowerCase();
  if (r == 'admin' || r == 'installer') return AppRole.installer;
  if (r == 'superuser' || r == 'super_user' || r == 'super-user') {
    return AppRole.superuser;
  }
  return AppRole.user;
}

bool isInstallerRole(String? role) => normalizeRole(role) == AppRole.installer;

bool isSuperUserRole(String? role) => normalizeRole(role) == AppRole.superuser;

bool isStaffRole(String? role) {
  final n = normalizeRole(role);
  return n == AppRole.installer || n == AppRole.superuser;
}

String roleLabel(String? role, [AppLocalizations? l10n]) {
  switch (normalizeRole(role)) {
    case AppRole.installer:
      return l10n?.roleInstaller ?? 'Installer';
    case AppRole.superuser:
      return l10n?.roleSuperUser ?? 'Super user';
    case AppRole.user:
      return l10n?.roleUser ?? 'Gebruiker';
  }
}

class HouseFunctionDef {
  const HouseFunctionDef(this.slug, this.label);
  final String slug;
  final String label;
}

const kHouseFunctionDefs = <HouseFunctionDef>[
  HouseFunctionDef('verlichting', 'Verlichting'),
  HouseFunctionDef('schakelen', 'Schakelen'),
  HouseFunctionDef('klimaat', 'Klimaat'),
  HouseFunctionDef('zonwering', 'Zonwering'),
  HouseFunctionDef('ventilatie', 'Ventilatie'),
  HouseFunctionDef('openhaard', 'Openhaard'),
  HouseFunctionDef('cameras', 'Camera\'s'),
  HouseFunctionDef('intercom', 'Intercom'),
  HouseFunctionDef('audio', 'Audio'),
  HouseFunctionDef('meldingen', 'Meldingen'),
  HouseFunctionDef('diverse', 'Diverse'),
  HouseFunctionDef('alarm', 'Alarm'),
];

String functionSlugForDeviceType(String type) {
  switch (type) {
    case 'light_switch':
    case 'light_dimmer':
    case 'rgbw_ww':
    case 'lutron_homeworks':
      return 'verlichting';
    case 'switch_actuator':
      return 'schakelen';
    case 'climate':
    case 'ac':
      return 'klimaat';
    case 'shading':
    case 'position_actuator':
      return 'zonwering';
    case 'fan':
    case 'wtw':
      return 'ventilatie';
    case 'fireplace':
      return 'openhaard';
    case 'camera':
      return 'cameras';
    case 'intercom':
      return 'intercom';
    case 'media_sonos':
    case 'media_bluesound':
    case 'media_heos':
      return 'audio';
    case 'melding':
      return 'meldingen';
    default:
      return 'diverse';
  }
}

String houseFunctionLabel(String slug, [AppLocalizations? l10n]) {
  if (l10n != null) {
    return switch (slug) {
      'verlichting' => l10n.fnLighting,
      'schakelen' => l10n.fnSwitching,
      'klimaat' => l10n.fnClimate,
      'zonwering' => l10n.fnShading,
      'ventilatie' => l10n.fnVentilation,
      'openhaard' => l10n.fnFireplace,
      'cameras' => l10n.fnCameras,
      'intercom' => l10n.fnIntercom,
      'audio' => l10n.fnAudio,
      'meldingen' => l10n.fnNotifications,
      'diverse' => l10n.fnMisc,
      'alarm' => l10n.fnAlarm,
      _ => slug,
    };
  }
  for (final f in kHouseFunctionDefs) {
    if (f.slug == slug) return f.label;
  }
  return slug;
}
