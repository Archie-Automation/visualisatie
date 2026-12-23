import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../tr.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../ac_mode_config.dart';
import 'device_reorder.dart';
import 'energy_installer_section.dart';
import 'logic_installer_section.dart';
import 'knx_alarm_installer.dart';
import 'lutron_button_monitor.dart';
import 'ga_offset.dart';
import 'lutron_zone_import.dart';
import '../api.dart';
import '../door_release.dart';
import '../fireplace_step_ranges.dart';
import '../models.dart';
import '../satel_api.dart'
    show
        SatelArmMode,
        SatelDiscoverImport,
        SatelDiscoverResult,
        SatelOutputMapping,
        SatelPartitionConfig,
        SatelPartitionState,
        SatelServiceConfig,
        SatelZoneMapping,
        discoverSatelPanel,
        kDefaultSatelArmModes,
        kSatelMeldingenRoomId,
        kSatelMeldingenRoomName,
        mergeImportedSatelOutputs,
        mergeImportedSatelPartitions,
        mergeImportedSatelZones,
        satelArmModeDefaultName,
        satelArmModeDefaultQuietExit,
        satelArmModeDescription,
        SatelConnectionDraft,
        satelConnectionDraftProvider,
        satelDeviceTypes,
        satelDeviceTypeLabel,
        satelDiscoverImportProvider,
        satelEnabledProvider,
        satelInstallerReloadProvider,
        satelMainConfigProvider,
        satelOutputsDraftProvider,
        satelOutputsSaveRequestProvider,
        satelPartitionsArePlaceholder,
        satelSanitizedPartitionName,
        satelServiceConfigProvider,
        satelSessionTokenProvider,
        satelStatusProvider,
        satelZonesSaveRequestProvider,
        satelFullSaveRequestProvider,
        satelPartitionsDraftProvider,
        SatelPartitionsFlush,
        satelPartitionsFlushProvider,
        satelZonesDraftProvider,
        satelZoneIsMeldingTarget,
        pickSatelArmModes,
        saveSatelOutputs,
        saveSatelPartitions,
        saveSatelZones,
        saveSatelConnection,
        saveSatelEncryptionKey;
import '../shading_subtype_glyph.dart';
import '../theme.dart';
import '../roles.dart';
import '../room_control_category.dart';
import '../system_category.dart';
import '../user_credentials.dart';
import '../ui/responsive.dart';
import '../ui/user_access_editor.dart';
import '../ui/builtin_labels.dart';
import '../ui/widgets/admin_full_restart_card.dart';
import '../ui/widgets/admin_server_update_card.dart';
import '../ui/widgets/host_network_card.dart';
import '../ui/widgets/remote_enroll_card.dart';
import '../ui/widgets/back_pill.dart';
import '../ui/widgets/confirm_dialog.dart';
import '../ui/widgets/function_screen_header.dart';
import '../ui/widgets/luxe_backdrop.dart';
import '../ui/widgets/luxe_form.dart';
import '../ui/scope_icons.dart';
import '../ui/widgets/heater_icon.dart';
import 'installer_api.dart';
import 'installer_auth.dart';
import 'installer_form_sections.dart';
import 'intercom_installer_wizard.dart';
import 'intercom_sip_config.dart';
import 'knx_ga_catalog.dart';
import 'voip_installer_section.dart';

const _deviceTypesKnx = [
  'light_switch',
  'light_dimmer',
  'switch_actuator',
  'rgbw_ww',
  'shading',
  'position_actuator',
  'climate',
  'fireplace',
  'ac',
  'fan',
  'universal',
];

/// Huisbrede apparaten (niet aan één kamer gekoppeld) — sectie Algemeen.
const _deviceTypesGeneral = [
  'wtw',
  'melding',
  'universal',
  'fan',
  'position_actuator',
];

const _deviceTypesAudio = [
  'media_sonos',
  'media_bluesound',
  'media_heos',
];

const _deviceTypesLutron = [
  'light_switch',
  'light_dimmer',
  'rgbw_ww',
  'shading',
  'lutron_homeworks',
];

enum DeviceBusCategory { knx, lutron, audio }

const _deviceBusCategoryLabels = <DeviceBusCategory, String>{
  DeviceBusCategory.knx: 'KNX',
  DeviceBusCategory.lutron: 'Lutron',
  DeviceBusCategory.audio: 'Audio',
};

const _deviceBusCategoryHints = <DeviceBusCategory, String>{
  DeviceBusCategory.knx:
      'Licht, schakelaar, zonwering, klimaat, haard, knoppaneel',
  DeviceBusCategory.lutron:
      'Lampen, kleur/RGBW, gordijnen en keypad',
  DeviceBusCategory.audio: 'Sonos, Bluesound en HEOS in een kamer',
};

List<String> _deviceTypesForBus(DeviceBusCategory bus) {
  switch (bus) {
    case DeviceBusCategory.knx:
      return _deviceTypesKnx;
    case DeviceBusCategory.lutron:
      return _deviceTypesLutron;
    case DeviceBusCategory.audio:
      return _deviceTypesAudio;
  }
}

IconData _deviceBusCategoryIcon(DeviceBusCategory bus) {
  switch (bus) {
    case DeviceBusCategory.knx:
      return Icons.settings_input_component_outlined;
    case DeviceBusCategory.lutron:
      return Icons.lightbulb_outline;
    case DeviceBusCategory.audio:
      return Icons.speaker_outlined;
  }
}

/// Gekozen apparaattype + bus (voor standaard KNX- of Lutron-config).
class DeviceTypePick {
  const DeviceTypePick({required this.type, required this.bus});
  final String type;
  final DeviceBusCategory bus;
}

String _deviceTypeLabel(String dt, DeviceBusCategory bus) {
  if (bus == DeviceBusCategory.lutron) {
    switch (dt) {
      case 'light_switch':
        return 'Lamp / schakelcontact (aan/uit)';
      case 'light_dimmer':
        return 'Dimbare lamp';
      case 'rgbw_ww':
        return 'Kleur / RGBW';
      case 'shading':
        return 'Gordijn / jaloezie';
      case 'lutron_homeworks':
        return 'Keypad ? KNX (QSX/QS)';
    }
  }
  return _deviceTypeLabels[dt] ?? dt;
}

/// Twee stappen: eerst KNX of Lutron, daarna alleen passende types.
/// [lockBus] slaat de buskeuze over (Audio is geen bus: Sonos/Bluesound/HEOS).
Future<DeviceTypePick?> showPickDeviceTypeSheet(
  BuildContext context, {
  DeviceBusCategory? lockBus,
}) {
  return showModalBottomSheet<DeviceTypePick>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _DeviceTypePickerSheet(lockBus: lockBus),
  );
}

/// Picker voor huisbrede apparaten (Algemeen): WTW/MV, meldingen, …
Future<DeviceTypePick?> showPickGeneralDeviceTypeSheet(BuildContext context) {
  return showModalBottomSheet<DeviceTypePick>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final bottom = MediaQuery.paddingOf(ctx).bottom;
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Text(
                'Algemeen apparaat',
                style: theme.textTheme.titleMedium,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Niet gekoppeld aan één kamer — voor het hele huis.',
                style: theme.textTheme.bodySmall,
              ),
            ),
            for (final dt in _deviceTypesGeneral)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                title: Text(tr(context, _deviceTypeLabels[dt] ?? dt)),
                onTap: () => Navigator.pop(
                  ctx,
                  DeviceTypePick(type: dt, bus: DeviceBusCategory.knx),
                ),
              ),
            SizedBox(height: 8 + bottom),
          ],
        ),
      );
    },
  );
}

const _deviceTypeLabels = <String, String>{
  'light_switch': 'Licht (aan/uit)',
  'light_dimmer': 'Licht (dimmen)',
  'switch_actuator': 'Schakelaar (geen lamp)',
  'rgbw_ww': 'RGB / W / WW (KNX)',
  'shading': 'Zonwering / gordijn',
  'position_actuator': 'Positie-aansturing (klep / raam)',
  'climate': 'Thermostaat / klimaat',
  'media_sonos': 'Sonos',
  'media_bluesound': 'Bluesound',
  'media_heos': 'HEOS (Denon/Marantz)',
  'camera': 'Camera (RTSP, IP)',
  'intercom': 'Intercom / deurbel',
  'fireplace': 'Haard',
  'ac': 'Airco',
  'fan': 'Ventilator',
  'universal': 'Universeel knoppaneel',
  'wtw': 'WTW / MV / ventilatie',
  'melding': 'Meldingen / Alarmen monitor',
  'lutron_homeworks': 'Lutron Homeworks → KNX',
};

/// Vasthouden vóór slepen. Web: kort (muis); telefoon/tablet: standaard long-press.
Duration get _deviceLongPressDragDelay => kIsWeb
    ? const Duration(milliseconds: 120)
    : kLongPressTimeout;

class _DeviceTypePickerSheet extends StatefulWidget {
  const _DeviceTypePickerSheet({this.lockBus});

  final DeviceBusCategory? lockBus;

  @override
  State<_DeviceTypePickerSheet> createState() => _DeviceTypePickerSheetState();
}

class _DeviceTypePickerSheetState extends State<_DeviceTypePickerSheet> {
  DeviceBusCategory? _bus;

  @override
  void initState() {
    super.initState();
    _bus = widget.lockBus;
  }

  static const _physicalBuses = [
    DeviceBusCategory.knx,
    DeviceBusCategory.lutron,
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final locked = widget.lockBus != null;

    if (_bus == null) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Text(
                'Welke bus?',
                style: theme.textTheme.titleMedium,
              ),
            ),
            for (final bus in _physicalBuses)
              ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                leading: Icon(_deviceBusCategoryIcon(bus)),
                title: Text(_deviceBusCategoryLabels[bus]!),
                subtitle: Text(
                  _deviceBusCategoryHints[bus]!,
                  style: theme.textTheme.bodySmall,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => _bus = bus),
              ),
            SizedBox(height: 8 + bottom),
          ],
        ),
      );
    }

    final types = _deviceTypesForBus(_bus!);
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            leading: IconButton(
              icon: Icon(locked ? Icons.close : Icons.arrow_back),
              onPressed: locked
                  ? () => Navigator.pop(context)
                  : () => setState(() => _bus = null),
            ),
            title: Text(
              _deviceBusCategoryLabels[_bus!]!,
              style: theme.textTheme.titleMedium,
            ),
            subtitle: Text(
              'Kies apparaattype',
              style: theme.textTheme.bodySmall,
            ),
          ),
          for (final dt in types)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              title: Text(_deviceTypeLabel(dt, _bus!)),
              onTap: () => Navigator.pop(
                context,
                DeviceTypePick(type: dt, bus: _bus!),
              ),
            ),
          SizedBox(height: 8 + bottom),
        ],
      ),
    );
  }
}

/// Verwijzing naar een apparaat in [floors ? rooms ? devices] (installateur).
class _RoomDevRef {
  const _RoomDevRef({
    required this.fi,
    required this.ri,
    required this.di,
    required this.dev,
    required this.location,
  });
  final int fi;
  final int ri;
  final int di;
  final Map<String, dynamic> dev;
  final String location;
}

bool _deviceHasKnxGa(Map<String, dynamic> device) {
  final ga = device['ga'];
  if (ga is! Map) return false;
  for (final v in ga.values) {
    if (v != null && v.toString().trim().isNotEmpty) return true;
  }
  return false;
}

/// Diepe kopie van apparaat-JSON met nieuwe id(s) voor plakken in config.
Map<String, dynamic> _cloneDeviceJson(Map<String, dynamic> source, Uuid uuid) {
  final clone = Map<String, dynamic>.from(
    jsonDecode(jsonEncode(source)) as Map<String, dynamic>,
  );

  String freshNestedId(String old) {
    if (RegExp(r'^\d+/\d+/\d+').hasMatch(old)) return old;
    final dash = old.indexOf('-');
    if (dash > 0) return '${old.substring(0, dash + 1)}${uuid.v4()}';
    return 'dev-${uuid.v4()}';
  }

  void walk(dynamic node, {required bool root}) {
    if (node is Map) {
      final map = node.cast<String, dynamic>();
      final id = map['id'];
      if (id is String && id.isNotEmpty) {
        map['id'] = root ? 'dev-${uuid.v4()}' : freshNestedId(id);
      }
      if (root) {
        final name = map['name'];
        if (name is String && name.isNotEmpty && !name.contains('(kopie)')) {
          map['name'] = '$name (kopie)';
        }
      }
      for (final v in map.values) {
        walk(v, root: false);
      }
    } else if (node is List) {
      for (final v in node) {
        walk(v, root: false);
      }
    }
  }

  walk(clone, root: true);
  return clone;
}

Map<String, dynamic> _ensureChildMap(Map<String, dynamic> parent, String key) {
  final x = parent[key];
  if (x is Map<String, dynamic>) return x;
  final m = <String, dynamic>{};
  parent[key] = m;
  return m;
}

class _CopyInstallerDeviceIntent extends Intent {
  const _CopyInstallerDeviceIntent();
}

class _PasteInstallerDeviceIntent extends Intent {
  const _PasteInstallerDeviceIntent();
}

class _ForceCopyInstallerDeviceIntent extends Intent {
  const _ForceCopyInstallerDeviceIntent();
}

class _ForcePasteInstallerDeviceIntent extends Intent {
  const _ForcePasteInstallerDeviceIntent();
}

/// Device copy/paste shortcuts must not win from a focused text field.
class _UnlessEditingAction<T extends Intent> extends Action<T> {
  _UnlessEditingAction(this._invoke);
  final VoidCallback _invoke;

  static bool get editingText {
    final primary = FocusManager.instance.primaryFocus;
    final ctx = primary?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorStateOfType<EditableTextState>() != null;
  }

  @override
  bool isEnabled(T intent) => !editingText;

  @override
  Object? invoke(T intent) {
    _invoke();
    return null;
  }
}

/// Always copies/pastes the focused installer device (even over a text field).
class _ForceDeviceClipboardAction<T extends Intent> extends Action<T> {
  _ForceDeviceClipboardAction(this._invoke);
  final VoidCallback _invoke;

  @override
  Object? invoke(T intent) {
    _invoke();
    return null;
  }
}

enum _FocusKind {
  project,
  knx,
  lutron,
  cameras,
  cameraDetail,
  audio,
  intercoms,
  intercomDetail,
  users,
  user,
  logs,
  backup,
  satel,
  knxAlarm,
  energy,
  logics,
  floors,
  floor,
  room,
  device,
  houseSystems,
  buildings,
  globalDevices,
  /// A device that is NOT placed in any room.
  globalDevice,
}

class _Focus {
  const _Focus.project()
      : kind = _FocusKind.project,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.knx()
      : kind = _FocusKind.knx,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.lutron()
      : kind = _FocusKind.lutron,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.cameras()
      : kind = _FocusKind.cameras,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.cameraDetail(int index)
      : kind = _FocusKind.cameraDetail,
        fi = -1,
        ri = -1,
        di = -1,
        ci = index;
  const _Focus.audio()
      : kind = _FocusKind.audio,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.intercoms()
      : kind = _FocusKind.intercoms,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.intercomDetail(int index)
      : kind = _FocusKind.intercomDetail,
        fi = -1,
        ri = -1,
        di = -1,
        ci = index;
  const _Focus.users()
      : kind = _FocusKind.users,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.logs()
      : kind = _FocusKind.logs,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.backup()
      : kind = _FocusKind.backup,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.satel()
      : kind = _FocusKind.satel,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.knxAlarm()
      : kind = _FocusKind.knxAlarm,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.energy()
      : kind = _FocusKind.energy,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.logics()
      : kind = _FocusKind.logics,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.floors()
      : kind = _FocusKind.floors,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.buildings({this.fi = -1, this.ri = -1})
      : kind = _FocusKind.buildings,
        di = -1,
        ci = null;
  const _Focus.houseSystems()
      : kind = _FocusKind.houseSystems,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.globalDevices()
      : kind = _FocusKind.globalDevices,
        fi = -1,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.user(this.fi)
      : kind = _FocusKind.user,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.floor(this.fi)
      : kind = _FocusKind.floor,
        ri = -1,
        di = -1,
        ci = null;
  const _Focus.room(this.fi, this.ri)
      : kind = _FocusKind.room,
        di = -1,
        ci = null;
  const _Focus.device(this.fi, this.ri, this.di)
      : kind = _FocusKind.device,
        ci = null;
  const _Focus.globalDevice(this.di)
      : kind = _FocusKind.globalDevice,
        fi = -1,
        ri = -1,
        ci = null;

  final _FocusKind kind;
  final int fi;
  final int ri;
  final int di;
  final int? ci;
}

/// Apparaat dat versleept of verplaatst wordt. [id] blijft geldig als de
/// lijst intussen verschuift (dialoog, andere verdieping).
class _DeviceDrag {
  const _DeviceDrag({
    required this.fi,
    required this.ri,
    required this.di,
    required this.id,
  });

  final int fi;
  final int ri;
  final int di;
  final String id;
}

class HouseEditorScreen extends ConsumerStatefulWidget {
  /// When true, uses [authProvider] (customer app admin session). When false,
  /// uses [installerAuthProvider] (standalone installateur-app).
  const HouseEditorScreen({
    super.key,
    this.useCustomerSession = false,
  });

  final bool useCustomerSession;

  @override
  ConsumerState<HouseEditorScreen> createState() => _HouseEditorScreenState();
}

class _HouseEditorScreenState extends ConsumerState<HouseEditorScreen> {
  static const _uuid = Uuid();
  Map<String, dynamic>? _house;
  _Focus _sel = const _Focus.project();
  /// Gebouw dat in Visualisatie gekozen is. Leeg = eerste gebouw, of één woning.
  String? _vizBuildingId;
  int _vizMenuEpoch = 0;
  Map<String, dynamic>? _copiedDevice;
  /// Whether the mobile detail panel is in view (vs. the menu list).
  bool _mobileShowDetail = false;
  bool _loading = true;
  bool _saving = false;
  bool _backupBusy = false;
  bool _knxSyncExisting = false;
  String? _loadErr;
  ProviderSubscription<AuthState>? _customerAuthSub;

  void _selectFocus(_Focus focus) {
    setState(() {
      _sel = focus;
      if (!_isInstallerWide()) {
        _mobileShowDetail = true;
      }
    });
  }

  bool _isInstallerWide([double? width]) {
    final w = width ?? MediaQuery.sizeOf(context).width;
    return w >= 900 && !context.isPhone;
  }

  bool get _hasInstallerBack =>
      !_isInstallerWide() && _mobileShowDetail;

  bool get _isBuildingFocus =>
      _sel.kind == _FocusKind.floors ||
      _sel.kind == _FocusKind.floor ||
      _sel.kind == _FocusKind.room ||
      _sel.kind == _FocusKind.device;

  void _setVizBuilding(String id) {
    setState(() {
      _vizBuildingId = id;
      _vizMenuEpoch++;
      _clampVizFocus();
    });
  }

  /// Verlaat een verdieping of apparaat dat niet bij het gekozen gebouw hoort.
  void _clampVizFocus() {
    switch (_sel.kind) {
      case _FocusKind.buildings:
        final floors = _floors();
        final fi = _sel.fi;
        if (fi >= 0 &&
            (fi >= floors.length || !_onActiveBuilding(floors[fi]))) {
          _sel = const _Focus.buildings();
        }
      case _FocusKind.floor:
      case _FocusKind.room:
      case _FocusKind.device:
        final floors = _floors();
        final fi = _sel.fi;
        if (fi < 0 || fi >= floors.length || !_onActiveBuilding(floors[fi])) {
          _sel = const _Focus.floors();
        }
      case _FocusKind.globalDevice:
        final list = _globalDeviceList();
        final di = _sel.di;
        if (di < 0 || di >= list.length || !_onActiveBuilding(list[di])) {
          _sel = const _Focus.globalDevices();
        }
      default:
        break;
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.useCustomerSession) {
      _customerAuthSub = ref.listenManual<AuthState>(authProvider, (prev, next) {
        _onCustomerAuth(next);
      });
      _onCustomerAuth(ref.read(authProvider));
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _customerAuthSub?.close();
    super.dispose();
  }

  void _onCustomerAuth(AuthState auth) {
    if (!auth.restoreComplete) {
      if (!mounted) return;
      setState(() {
        _loading = true;
        _loadErr = null;
      });
      return;
    }
    if (!auth.isAuthed) {
      if (!mounted) return;
      setState(() {
        _loadErr = 'Log in om technische configuratie te openen.';
        _loading = false;
      });
      return;
    }
    if (!auth.isAdmin) {
      if (!mounted) return;
      setState(() {
        _loadErr = 'Alleen beheerders maken technische configuratie aan.';
        _loading = false;
      });
      return;
    }
    _load();
  }

  Future<void> _load() async {
    String? token;
    if (widget.useCustomerSession) {
      final auth = ref.read(authProvider);
      if (!auth.restoreComplete || !auth.isAuthed || !auth.isAdmin) {
        return;
      }
      token = auth.token;
    } else {
      final auth = ref.read(installerAuthProvider);
      if (!auth.isAuthed) return;
      token = auth.token;
    }
    if (token == null) return;
    setState(() {
      _loading = true;
      _loadErr = null;
    });
    try {
      final h = await fetchInstallerHouse(token);
      await loadKnxGaCatalog(token);
      if (!mounted) return;
      setState(() {
        _house = h;
        _normalizeHouseIntercoms();
        _loading = false;
      });
      // Satel partition/zone editors keep their own _local — force them to
      // follow house Herladen instead of showing a stale Uitlezen buffer.
      ref.read(satelDiscoverImportProvider.notifier).clear();
      ref.invalidate(satelMainConfigProvider);
      ref.invalidate(satelServiceConfigProvider);
      ref.read(satelInstallerReloadProvider.notifier).bump();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadErr = '$e';
        _loading = false;
      });
    }
  }

  void _syncHouseSatelEnabled(bool enabled) {
    final house = _house;
    if (house == null) return;
    final prev = house['satel'];
    final satel = <String, dynamic>{
      if (prev is Map) ...Map<String, dynamic>.from(prev),
      'enabled': enabled,
    };
    if (enabled) {
      final alarm = house['knxAlarm'];
      if (alarm is Map) alarm['enabled'] = false;
    }
    setState(() => house['satel'] = satel);
  }

  void _syncHouseSatelPartitions(List<SatelPartitionConfig> partitions) {
    final house = _house;
    if (house == null) return;
    final prev = house['satel'];
    final satel = <String, dynamic>{
      if (prev is Map) ...Map<String, dynamic>.from(prev),
      // Incl. arm_modes — anders wist header-Opslaan de Nacht-knop.
      'partitions': [for (final p in partitions) p.toJson()],
    };
    setState(() => house['satel'] = satel);
  }

  Future<void> _save() async {
    String? token;
    if (widget.useCustomerSession) {
      final auth = ref.read(authProvider);
      token = auth.token;
      if (token == null || !auth.isAdmin) return;
    } else {
      final auth = ref.read(installerAuthProvider);
      token = auth.token;
      if (token == null) return;
    }
    final house = _house;
    if (house == null) return;
    setState(() => _saving = true);
    try {
      final credErr = validateUsersLoginCredentials(_users());
      if (credErr != null) {
        if (!mounted) return;
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(credErr), backgroundColor: Colors.red.shade800),
        );
        return;
      }
      _stripEmptyPasswordFields();
      _normalizeHouseIntercoms();
      _normalizeKnxAlarm();

      // Satel-editors zitten buiten _house: flush host/knoppen/zones mee, anders
      // zegt header "opgeslagen" zonder ETHM-IP of Nacht-modus e.d.
      // enabled moet hier ook in _house staan — anders wist PUT de toggle
      // die al via POST /satel-config stond.
      final satelOn = ref.read(satelEnabledProvider).value;
      if (satelOn != null) _syncHouseSatelEnabled(satelOn);
      final satelConn = ref.read(satelConnectionDraftProvider);
      if (satelConn != null && satelConn.host.trim().isNotEmpty) {
        final connResult = await saveSatelConnection(
          host: satelConn.host,
          port: satelConn.port,
          token: token,
        );
        if (!connResult.ok) {
          if (!mounted) return;
          setState(() => _saving = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                connResult.error ?? 'Satel-verbinding opslaan mislukt.',
              ),
              backgroundColor: Colors.red.shade800,
            ),
          );
          return;
        }
      }
      final flushedParts = ref.read(satelPartitionsFlushProvider).flush?.call();
      final satelParts =
          flushedParts ?? ref.read(satelPartitionsDraftProvider);
      String? satelWarn;
      if (satelParts != null) {
        _syncHouseSatelPartitions(satelParts);
        final partResult =
            await saveSatelPartitions(satelParts, token: token);
        if (!partResult.ok) {
          if (!mounted) return;
          setState(() => _saving = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                partResult.error ?? 'Satel-partities opslaan mislukt.',
              ),
              backgroundColor: Colors.red.shade800,
            ),
          );
          return;
        }
        satelWarn = partResult.warning;
      }
      final satelZones = ref.read(satelZonesDraftProvider);
      if (satelZones != null) {
        final zoneResult = await saveSatelZones(satelZones, token: token);
        if (!zoneResult.ok) {
          if (!mounted) return;
          setState(() => _saving = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                zoneResult.error ?? 'Satel-zones opslaan mislukt.',
              ),
              backgroundColor: Colors.red.shade800,
            ),
          );
          return;
        }
      }
      final satelOutputs = ref.read(satelOutputsDraftProvider);
      if (satelOutputs != null) {
        final outResult = await saveSatelOutputs(satelOutputs, token: token);
        if (!outResult.ok) {
          if (!mounted) return;
          setState(() => _saving = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                outResult.error ?? 'Satel-uitgangen opslaan mislukt.',
              ),
              backgroundColor: Colors.red.shade800,
            ),
          );
          return;
        }
      }

      // Nogmaals uit de draft: een eerdere sync mag de knoppen niet kwijt
      // zijn voordat de volledige house-PUT house.json terugschrijft.
      final satelPartsBeforePut =
          ref.read(satelPartitionsFlushProvider).flush?.call() ??
              ref.read(satelPartitionsDraftProvider);
      if (satelPartsBeforePut != null) {
        _syncHouseSatelPartitions(satelPartsBeforePut);
      }
      final payload = Map<String, dynamic>.from(house);
      payload['users'] = usersPayloadForSave(_users());
      final version = await putInstallerHouse(token, payload);
      if (!mounted) return;
      house['configVersion'] = version;
      clearNewUserFlags(_users());
      setState(() {});
      if (widget.useCustomerSession) {
        ref.invalidate(configProvider);
      }
      ref.invalidate(satelMainConfigProvider);
      ref.invalidate(satelServiceConfigProvider);
      final msg = satelWarn == null
          ? 'Configuratie opgeslagen.'
          : 'Configuratie opgeslagen. $satelWarn';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: Colors.red.shade800),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  List<({String id, String label})> _sceneLearnRooms() {
    final out = <({String id, String label})>[];
    for (final f in _floors()) {
      final floorName = '${f['name'] ?? ''}'.trim();
      final rooms = f['rooms'];
      if (rooms is! List) continue;
      for (final r in rooms) {
        if (r is! Map) continue;
        final id = '${r['id'] ?? ''}'.trim();
        if (id.isEmpty) continue;
        final roomName = '${r['name'] ?? ''}'.trim();
        final label = floorName.isEmpty
            ? (roomName.isEmpty ? id : roomName)
            : '$floorName · ${roomName.isEmpty ? id : roomName}';
        out.add((id: id, label: label));
      }
    }
    return out;
  }

  Map<String, dynamic> _ensureProject() {
    final h = _house!;
    final p = h['project'];
    if (p is Map<String, dynamic>) return p;
    final m = <String, dynamic>{'id': '', 'name': ''};
    h['project'] = m;
    return m;
  }

  Map<String, dynamic> _ensureSceneLearn() {
    final h = _house!;
    var sl = h['knxSceneLearn'];
    if (sl is! Map<String, dynamic>) {
      sl = <String, dynamic>{'addresses': <dynamic>[]};
      h['knxSceneLearn'] = sl;
    }
    if (sl['addresses'] is! List) sl['addresses'] = <dynamic>[];
    return sl;
  }

  Map<String, dynamic> _ensureEnergy() {
    final h = _house!;
    final e = h['energy'];
    if (e is Map<String, dynamic>) {
      if (e['knx'] is! Map<String, dynamic>) {
        e['knx'] = <String, dynamic>{};
      }
      return e;
    }
    final m = <String, dynamic>{
      'enabled': false,
      'knx': <String, dynamic>{},
    };
    h['energy'] = m;
    return m;
  }

  Map<String, dynamic> _ensureKnx() {
    final h = _house!;
    final k = h['knx'];
    if (k is Map<String, dynamic>) return k;
    final m = <String, dynamic>{
      'enabled': true,
      'gateway': {'host': '', 'port': 3671, 'mode': 'tunneling'},
    };
    h['knx'] = m;
    return m;
  }

  Map<String, dynamic> _ensureLutron() {
    final h = _house!;
    final l = h['lutron'];
    if (l is Map<String, dynamic>) {
      _ensureLutronTelnet(l);
      return l;
    }
    final m = <String, dynamic>{
      'bridgeHost': '',
      'telnet': <String, dynamic>{
        'enabled': false,
        'host': '',
        'port': 23,
        'username': '',
        'password': '',
        'postLoginCommands': <String>['#MONITORING,3,1'],
      },
      'buttonToKnx': <Map<String, dynamic>>[],
    };
    h['lutron'] = m;
    return m;
  }

  void _ensureLutronTelnet(Map<String, dynamic> lutron) {
    final t = lutron['telnet'];
    if (t is Map<String, dynamic>) return;
    lutron['telnet'] = <String, dynamic>{
      'enabled': false,
      'host': '',
      'port': 23,
      'username': '',
      'password': '',
      'postLoginCommands': <String>['#MONITORING,3,1'],
    };
  }

  List<Map<String, dynamic>> _floors() {
    final h = _house!;
    final f = h['floors'];
    if (f is! List) {
      h['floors'] = <Map<String, dynamic>>[];
    }
    return (h['floors'] as List).cast<Map<String, dynamic>>();
  }

  List<Map<String, dynamic>> _users() {
    final h = _house!;
    final u = h['users'];
    if (u is! List) {
      h['users'] = <Map<String, dynamic>>[];
    }
    return (h['users'] as List).cast<Map<String, dynamic>>();
  }

  void _addUser() {
    _users().add({
      'id': 'usr-${_uuid.v4()}',
      'username': '',
      'displayName': '',
      'role': 'user',
      'passwordHash': '',
      '_new': true,
      'access': {
        'floors': '*',
        'rooms': '*',
        'functions': '*',
        'devices': '*',
        'scenes': '*',
        'editScenes': true,
      },
      'enabled': true,
    });
    setState(() => _sel = _Focus.user(_users().length - 1));
  }

  void _stripEmptyPasswordFields() {
    final h = _house;
    if (h == null) return;
    for (final u in _users()) {
      final p = u['password'];
      if (p is! String || p.isEmpty) {
        u.remove('password');
      }
    }
  }

  void _addFloor() {
    final scope = _activeVizBuildingId;
    _floors().add({
      'id': 'fl-${_uuid.v4()}',
      'name': 'Nieuwe verdieping',
      'order': _floors().length,
      'icon': 'floor',
      'rooms': <Map<String, dynamic>>[],
      if (scope != null) 'buildingId': scope,
    });
    final fi = _floors().length - 1;
    if (_sel.kind == _FocusKind.buildings) {
      _selectFocus(_Focus.buildings(fi: fi));
    } else {
      _selectFocus(_Focus.floor(fi));
    }
  }

  Future<void> _addDeviceFromPicker(int fi, int ri) async {
    final pick = await showPickDeviceTypeSheet(context);
    if (!mounted) return;
    if (pick != null) _addDevice(fi, ri, pick);
  }

  void _addRoom(int fi) {
    final rooms = _roomList(fi);
    rooms.add({
      'id': 'rm-${_uuid.v4()}',
      'name': 'Nieuwe ruimte',
      'devices': <Map<String, dynamic>>[],
    });
    final ri = rooms.length - 1;
    if (_sel.kind == _FocusKind.buildings) {
      _selectFocus(_Focus.buildings(fi: fi, ri: ri));
    } else {
      _selectFocus(_Focus.room(fi, ri));
    }
  }

  Widget _rowTrash({
    required String tooltip,
    required VoidCallback onPressed,
    bool compact = false,
  }) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: compact ? VisualDensity.compact : null,
      padding: compact ? EdgeInsets.zero : null,
      constraints: compact
          ? const BoxConstraints(minWidth: 36, minHeight: 36)
          : null,
      icon: const Icon(Icons.delete_outline),
      onPressed: onPressed,
    );
  }

  /// Plus in de kolom van het prullenbakje, onder de laatste rij.
  /// [rounded] volgt de extra zij-inset van [LuxeNavRow].
  Widget _plusUnderTrash({
    required String tooltip,
    required VoidCallback onPressed,
    bool compact = false,
    bool rounded = false,
  }) {
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: EdgeInsets.only(right: rounded ? 18 : 12, top: 2, bottom: 6),
        child: IconButton(
          tooltip: tooltip,
          visualDensity: compact ? VisualDensity.compact : null,
          style: IconButton.styleFrom(
            backgroundColor: LuxeColors.brassSoft,
            foregroundColor: LuxeColors.brassDeep,
            side: BorderSide(color: LuxeColors.brass.withValues(alpha: 0.85)),
          ),
          icon: Icon(Icons.add_rounded, size: compact ? 24 : 28),
          onPressed: onPressed,
        ),
      ),
    );
  }

  Widget _deviceDragFeedback(String name) {
    return Material(
      color: LuxeColors.surface,
      elevation: 8,
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.tune_outlined, size: 18, color: LuxeColors.ink),
            const SizedBox(width: 8),
            Text(
              name,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: LuxeColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Grip: tik opent de kamerkeuze, vasthouden sleept.
  Widget _deviceMoveHandle(
    _DeviceDrag drag,
    String name, {
    bool compact = false,
    bool draggable = true,
  }) {
    Widget button() => IconButton(
          tooltip:
              'Sleep om te ordenen of naar een andere kamer. Tik om een kamer te kiezen',
          visualDensity: compact ? VisualDensity.compact : null,
          padding: compact ? EdgeInsets.zero : null,
          constraints: compact
              ? const BoxConstraints(minWidth: 36, minHeight: 36)
              : null,
          onPressed: () => _pickRoomAndMove(drag),
          icon: const Icon(Icons.drag_indicator),
        );
    if (!draggable) return button();
    return LongPressDraggable<_DeviceDrag>(
      data: drag,
      delay: _deviceLongPressDragDelay,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      hapticFeedbackOnStart: !kIsWeb,
      feedback: _deviceDragFeedback(name),
      childWhenDragging: Opacity(opacity: 0.35, child: button()),
      child: button(),
    );
  }

  Widget _deviceDragRow({
    required int fi,
    required int ri,
    required int di,
    required Map<String, dynamic> device,
    required bool selected,
    required bool rounded,
  }) {
    final name = _namedOr(device, 'Apparaat');
    final drag = _DeviceDrag(
      fi: fi,
      ri: ri,
      di: di,
      id: '${device['id'] ?? ''}',
    );
    Widget row() {
      return         LuxeNavRow(
        icon: Icons.tune_outlined,
        title: name,
        subtitle: _deviceRowSubtitle(device),
        selectedTextMatchesIcon: true,
        selected: selected,
        rounded: rounded,
        onSecondaryTap: (pos) => _showDeviceClipboardMenu(
          pos,
          device: device,
          onPaste: () => _pasteDeviceIntoList(
            _deviceList(fi, ri),
            afterIndex: di,
            onPasted: (i) => _selectFocus(_Focus.device(fi, ri, i)),
          ),
        ),
        onTap: () => _selectFocus(_Focus.device(fi, ri, di)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _deviceCopyButton(device),
            _roomPasteButton(fi, ri),
            // Drag only via the handle — wrapping the whole row in
            // LongPressDraggable (esp. 120ms on web) stole taps from copy/paste.
            _deviceMoveHandle(drag, name, compact: true, draggable: true),
            _rowTrash(
              tooltip: tr(context, 'Apparaat verwijderen'),
              compact: true,
              onPressed: () => _deleteDeviceAt(fi, ri, di),
            ),
          ],
        ),
      );
    }

    return DragTarget<_DeviceDrag>(
      onWillAcceptWithDetails: (d) =>
          d.data.fi == fi && d.data.ri == ri && d.data.id != drag.id,
      onAcceptWithDetails: (d) => _reorderDeviceInRoom(d.data, di),
      builder: (context, candidate, rejected) {
        return _dropHighlight(
          hot: candidate.isNotEmpty,
          child: row(),
        );
      },
    );
  }

  Widget _deviceCopyButton(
    Map<String, dynamic> device, {
    bool compact = true,
  }) {
    return IconButton(
      tooltip: tr(context, 'Apparaat kopiëren'),
      visualDensity: compact ? VisualDensity.compact : null,
      padding: compact ? EdgeInsets.zero : null,
      constraints: compact
          ? const BoxConstraints(minWidth: 36, minHeight: 36)
          : null,
      icon: const Icon(Icons.copy_outlined),
      onPressed: () => _copyDevice(device),
    );
  }

  Widget _roomPasteButton(int fi, int ri, {bool compact = true}) {
    final armed = _copiedDevice != null;
    final copiedName =
        armed ? _namedOr(_copiedDevice!, 'apparaat') : null;
    return IconButton(
      tooltip: armed
          ? 'Plak $copiedName in deze kamer'
          : 'Plakken in deze kamer (kopieer eerst een apparaat)',
      visualDensity: compact ? VisualDensity.compact : null,
      padding: compact ? EdgeInsets.zero : null,
      constraints: compact
          ? const BoxConstraints(minWidth: 36, minHeight: 36)
          : null,
      icon: Icon(
        Icons.content_paste_outlined,
        color: armed ? LuxeColors.brass : null,
      ),
      onPressed: () => _pasteIntoRoom(fi, ri),
    );
  }

  /// Lege kamer: plak + nieuw apparaat duidelijk zichtbaar.
  Widget _emptyRoomDeviceActions(int fi, int ri, {bool rounded = false}) {
    final armed = _copiedDevice != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(rounded ? 8 : 14, 4, rounded ? 8 : 14, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              armed
                  ? 'Plak het gekopieerde apparaat, of voeg er een toe.'
                  : 'Nog geen apparaat — kopieer ergens anders en plak hier.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          _roomPasteButton(fi, ri),
          IconButton(
            tooltip: tr(context, 'Apparaat toevoegen'),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            style: IconButton.styleFrom(
              backgroundColor: LuxeColors.brassSoft,
              foregroundColor: LuxeColors.brassDeep,
              side: BorderSide(color: LuxeColors.brass.withValues(alpha: 0.85)),
            ),
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _addDeviceFromPicker(fi, ri),
          ),
        ],
      ),
    );
  }

  Widget _dropHighlight({required bool hot, required Widget child}) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        border: hot ? Border.all(color: LuxeColors.brass, width: 1.5) : null,
        color: hot ? LuxeColors.brass.withValues(alpha: 0.12) : null,
      ),
      child: child,
    );
  }

  Widget _roomDropRow({
    required int fi,
    required int ri,
    required bool selected,
    required bool rounded,
  }) {
    final title = _namedOr(_roomList(fi)[ri], 'Kamer');
    return DragTarget<_DeviceDrag>(
      onWillAcceptWithDetails: (d) => d.data.fi != fi || d.data.ri != ri,
      onAcceptWithDetails: (d) => _moveDeviceToRoom(d.data, fi, ri),
      builder: (context, candidate, rejected) {
        return _dropHighlight(
          hot: candidate.isNotEmpty,
          child: LuxeNavRow(
            icon: Icons.meeting_room_outlined,
            title: title,
            subtitle: _countLabel(
              _deviceList(fi, ri).length,
              'apparaat',
              'apparaten',
            ),
            selectedTextMatchesIcon: true,
            selected: selected,
            rounded: rounded,
            onTap: () => _selectFocus(_Focus.room(fi, ri)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _roomPasteButton(fi, ri),
                _rowTrash(
                  tooltip: tr(context, 'Kamer verwijderen'),
                  compact: true,
                  onPressed: () => _deleteRoomAt(fi, ri),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _floorDropRow({required int fi, required bool selected}) {
    return DragTarget<_DeviceDrag>(
      onWillAcceptWithDetails: (d) => d.data.fi != fi,
      onAcceptWithDetails: (d) => _pickRoomAndMove(d.data, onlyFi: fi),
      builder: (context, candidate, rejected) {
        return _dropHighlight(
          hot: candidate.isNotEmpty,
          child: LuxeNavRow(
            icon: Icons.layers_outlined,
            leading: _floorLeading(fi),
            title: _namedOr(_floors()[fi], 'Verdieping'),
            subtitle: _countLabel(_roomList(fi).length, 'kamer', 'kamers'),
            selectedTextMatchesIcon: true,
            selected: selected,
            rounded: true,
            trailing: _rowTrash(
              tooltip: tr(context, 'Verdieping verwijderen'),
              onPressed: () => _deleteFloorAt(fi),
            ),
            onTap: () => _selectFocus(_Focus.floor(fi)),
          ),
        );
      },
    );
  }

  void _moveDeviceToRoom(_DeviceDrag drag, int toFi, int toRi) {
    if (drag.fi == toFi && drag.ri == toRi) return;
    final source = _deviceList(drag.fi, drag.ri);
    var index = drag.di;
    if (index < 0 ||
        index >= source.length ||
        '${source[index]['id'] ?? ''}' != drag.id) {
      index = source.indexWhere((d) => '${d['id'] ?? ''}' == drag.id);
    }
    if (index < 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Apparaat niet gevonden')),
      );
      return;
    }
    final device = source.removeAt(index);
    final dest = _deviceList(toFi, toRi);
    dest.add(device);
    _selectFocus(_Focus.device(toFi, toRi, dest.length - 1));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${_namedOr(device, 'Apparaat')} verplaatst')),
    );
  }

  void _reorderDeviceInRoom(_DeviceDrag drag, int toIndex) {
    final list = _deviceList(drag.fi, drag.ri);
    var from = drag.di;
    if (from < 0 ||
        from >= list.length ||
        '${list[from]['id'] ?? ''}' != drag.id) {
      from = list.indexWhere((d) => '${d['id'] ?? ''}' == drag.id);
    }
    if (from < 0) return;
    final landed = placeListItem(list, from, toIndex);
    if (landed == null) return;
    _selectFocus(_Focus.device(drag.fi, drag.ri, landed));
  }

  Future<void> _pickRoomAndMove(_DeviceDrag drag, {int? onlyFi}) async {
    final floors = _floors();
    final options = <(int, int, String)>[];
    for (var fi = 0; fi < floors.length; fi++) {
      if (onlyFi != null && fi != onlyFi) continue;
      if (onlyFi == null && !_onActiveBuilding(floors[fi])) continue;
      final rooms = _roomList(fi);
      for (var ri = 0; ri < rooms.length; ri++) {
        if (fi == drag.fi && ri == drag.ri) continue;
        final roomName = _namedOr(rooms[ri], 'Kamer');
        final label = onlyFi == null
            ? '${_namedOr(floors[fi], 'Verdieping')} · $roomName'
            : roomName;
        options.add((fi, ri, label));
      }
    }
    if (!mounted) return;
    if (options.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            onlyFi == null
                ? 'Geen andere kamer'
                : 'Deze verdieping heeft nog geen kamer',
          ),
        ),
      );
      return;
    }
    final title = onlyFi == null
        ? 'Verplaatsen naar kamer'
        : 'Verplaatsen naar ${_namedOr(floors[onlyFi], 'verdieping')}';
    final picked = await showDialog<(int, int)>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.5,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final o in options)
                  ListTile(
                    title: Text(o.$3),
                    onTap: () => Navigator.pop(ctx, (o.$1, o.$2)),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr(context, 'Annuleren')),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    _moveDeviceToRoom(drag, picked.$1, picked.$2);
  }

  void _deleteFloorAt(int fi) {
    final kind = _sel.kind;
    final selFi = _sel.fi;
    final ri = _sel.ri;
    final di = _sel.di;
    _floors().removeAt(fi);
    setState(() {
      if (selFi == fi && kind == _FocusKind.buildings) {
        _sel = const _Focus.buildings();
      } else if (selFi > fi && kind == _FocusKind.buildings) {
        _sel = _Focus.buildings(fi: selFi - 1, ri: ri);
      } else if (selFi == fi &&
          (kind == _FocusKind.floor ||
              kind == _FocusKind.room ||
              kind == _FocusKind.device)) {
        _sel = const _Focus.floors();
      } else if (selFi > fi) {
        final n = selFi - 1;
        _sel = switch (kind) {
          _FocusKind.floor => _Focus.floor(n),
          _FocusKind.room => _Focus.room(n, ri),
          _FocusKind.device => _Focus.device(n, ri, di),
          _ => _sel,
        };
      }
    });
  }

  void _deleteRoomAt(int fi, int ri) {
    final kind = _sel.kind;
    final selFi = _sel.fi;
    final selRi = _sel.ri;
    final di = _sel.di;
    _roomList(fi).removeAt(ri);
    setState(() {
      if (selFi != fi) return;
      if (kind == _FocusKind.buildings) {
        if (selRi == ri) {
          _sel = _Focus.buildings(fi: fi);
        } else if (selRi > ri) {
          _sel = _Focus.buildings(fi: fi, ri: selRi - 1);
        }
        return;
      }
      if (selRi == ri &&
          (kind == _FocusKind.room || kind == _FocusKind.device)) {
        _sel = _Focus.floor(fi);
      } else if (selRi > ri) {
        final n = selRi - 1;
        _sel = switch (kind) {
          _FocusKind.room => _Focus.room(fi, n),
          _FocusKind.device => _Focus.device(fi, n, di),
          _ => _sel,
        };
      }
    });
  }

  void _deleteDeviceAt(int fi, int ri, int di) {
    final kind = _sel.kind;
    final selFi = _sel.fi;
    final selRi = _sel.ri;
    final selDi = _sel.di;
    _deviceList(fi, ri).removeAt(di);
    setState(() {
      if (kind != _FocusKind.device || selFi != fi || selRi != ri) return;
      if (selDi == di) {
        _sel = _Focus.room(fi, ri);
      } else if (selDi > di) {
        _sel = _Focus.device(fi, ri, selDi - 1);
      }
    });
  }

  void _deleteCameraAt(int i) {
    _cameras().removeAt(i);
    setState(() {
      if (_sel.kind != _FocusKind.cameraDetail) return;
      final ci = _sel.ci;
      if (ci == null) return;
      if (ci == i) {
        _sel = const _Focus.cameras();
      } else if (ci > i) {
        _sel = _Focus.cameraDetail(ci - 1);
      }
    });
  }

  void _deleteIntercomAt(int i) {
    _intercoms().removeAt(i);
    setState(() {
      if (_sel.kind != _FocusKind.intercomDetail) return;
      final ci = _sel.ci;
      if (ci == null) return;
      if (ci == i) {
        _sel = const _Focus.intercoms();
      } else if (ci > i) {
        _sel = _Focus.intercomDetail(ci - 1);
      }
    });
  }

  void _deleteGlobalDeviceAt(int i) {
    _globalDeviceList().removeAt(i);
    setState(() {
      if (_sel.kind != _FocusKind.globalDevice) return;
      if (_sel.di == i) {
        _sel = const _Focus.globalDevices();
      } else if (_sel.di > i) {
        _sel = _Focus.globalDevice(_sel.di - 1);
      }
    });
  }

  String? _currentToken() {
    if (widget.useCustomerSession) {
      final auth = ref.read(authProvider);
      if (!auth.isAdmin) return null;
      return auth.token;
    }
    return ref.read(installerAuthProvider).token;
  }

  Future<void> _importKnx() async {
    final token = _currentToken();
    if (token == null) return;
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['xml'],
    );
    if (picked == null) return;
    Uint8List bytes;
    try {
      bytes = await picked.readAsBytes();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Kon het bestand niet lezen.')),
      );
      return;
    }
    String xml;
    try {
      xml = utf8.decode(bytes);
    } catch (_) {
      xml = String.fromCharCodes(bytes);
    }
    setState(() => _saving = true);
    Map<String, dynamic> result;
    try {
      result = await importKnxXml(token, xml);
      // Refresh the searchable catalog with the freshly imported addresses.
      await loadKnxGaCatalog(token);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: Colors.red.shade800),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    _knxSyncExisting = false;
    final confirmed = await _showKnxPreview(result);
    if (confirmed != true) return;
    final merged = _mergeKnxProposal(result, sync: _knxSyncExisting);
    setState(() {});
    if (merged.added > 0 || merged.updated > 0) {
      await _save();
      if (mounted) {
        final parts = <String>[
          if (merged.added > 0) '${merged.added} toegevoegd',
          if (merged.updated > 0) '${merged.updated} bijgewerkt',
        ];
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('KNX-import: ${parts.join(' · ')}.')),
        );
      }
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Niets toegevoegd (alles bestond al).'),
        ),
      );
    }
  }

  Future<bool?> _showKnxPreview(Map<String, dynamic> result) {
    final floors = (result['floors'] as List?) ?? const [];
    final stats = (result['stats'] as Map?) ?? const {};
    final warnings = (result['warnings'] as List?) ?? const [];
    final skipped = (result['skipped'] as List?) ?? const [];
    final review = (result['review'] as Map?) ?? const {};
    final manualDevices = (review['manualDevices'] as List?) ?? const [];
    final duplicateNames = (review['duplicateNames'] as List?) ?? const [];
    final singleDeviceRooms = (review['singleDeviceRooms'] as List?) ?? const [];
    final unclassified = (review['unclassified'] as List?) ?? const [];
    final rgbwGroups = (review['rgbwGroups'] as List?) ?? const [];
    final groupChannelDevices =
        (review['groupChannelDevices'] as List?) ?? const [];
    final acDevices = (review['acDevices'] as List?) ?? const [];

    List<Widget> reviewBlock(String title, List<dynamic> items, Color color) {
      if (items.isEmpty) return const [];
      return [
        const SizedBox(height: 8),
        Text('$title (${items.length})',
            style: TextStyle(fontWeight: FontWeight.bold, color: color)),
        for (final it in items.take(12))
          Text(
            '• ${(it as Map)['name'] ?? it['address'] ?? ''}'
            '${it['reason'] != null ? '  —  ${it['reason']}' : ''}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (items.length > 12)
          Text('  … en ${items.length - 12} meer',
              style: Theme.of(context).textTheme.bodySmall),
      ];
    }
    return showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
        title: const Text('KNX-import voorbeeld'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${stats['addresses'] ?? 0} groepsadressen · '
                  '${stats['devices'] ?? 0} apparaten · '
                  '${stats['floors'] ?? 0} verdiepingen · '
                  '${stats['rooms'] ?? 0} ruimtes',
                  style: Theme.of(ctx).textTheme.titleSmall,
                ),
                const SizedBox(height: 12),
                for (final f in floors.cast<Map>()) ...[
                  Text(
                    f['name']?.toString() ?? '',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final r in ((f['rooms'] as List?) ?? const []).cast<Map>())
                    Padding(
                      padding: const EdgeInsets.only(left: 12, top: 2, bottom: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${r['name']} (${r['code']})',
                              style: const TextStyle(
                                  fontStyle: FontStyle.italic)),
                          for (final d
                              in ((r['devices'] as List?) ?? const []).cast<Map>())
                            Padding(
                              padding: const EdgeInsets.only(left: 12),
                              child: Text(
                                '• ${d['name']}  —  ${d['type']}',
                                style: Theme.of(ctx).textTheme.bodySmall,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
                if (warnings.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Waarschuwingen (${warnings.length})',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.orange.shade800)),
                  for (final w in warnings.take(10))
                    Text('• $w',
                        style: Theme.of(ctx).textTheme.bodySmall),
                ],
                const Divider(height: 20),
                Text('Nakijken',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.bold)),
                ...reviewBlock('Handmatig toevoegen (geen hoofdfunctie)',
                    manualDevices, Colors.blue.shade700),
                ...reviewBlock('Dubbele namen (automatisch onderscheiden)',
                    duplicateNames, Colors.purple.shade700),
                ...reviewBlock(
                    'RGB(W) samengevoegd', rgbwGroups, Colors.teal.shade700),
                ...reviewBlock('Groeps-GA (stuurt meerdere contacten)',
                    groupChannelDevices, Colors.indigo.shade700),
                ...reviewBlock('Airco — instellingen controleren', acDevices,
                    Colors.cyan.shade700),
                ...reviewBlock('Ruimtenaam uit één device',
                    singleDeviceRooms, Colors.orange.shade700),
                ...reviewBlock('Rol niet herkend', unclassified,
                    Colors.red.shade700),
                if (skipped.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${skipped.length} adressen niet als apparaat herkend '
                    '(wel doorzoekbaar bij de GA-velden).',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
                const Divider(height: 20),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _knxSyncExisting,
                  onChanged: (v) =>
                      setLocal(() => _knxSyncExisting = v ?? false),
                  title: const Text('Bestaande apparaten bijwerken (sync)'),
                  subtitle: const Text(
                    'Werk de groepsadressen bij van apparaten die op een GA '
                    'matchen. Type en zelf aangepaste namen blijven behouden. '
                    'Zonder dit vinkje worden bestaande apparaten overgeslagen.',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr(context, 'Annuleren')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_knxSyncExisting ? 'Toevoegen + bijwerken' : 'Toevoegen'),
          ),
        ],
      ),
      ),
    );
  }

  /// Merge a parsed KNX proposal into `_house`, keeping floors/rooms unique on
  /// their KNX floor number / room code. Returns the number of devices added.
  ({int added, int updated}) _mergeKnxProposal(
    Map<String, dynamic> result, {
    bool sync = false,
  }) {
    final floors = (result['floors'] as List?)?.cast<Map>() ?? const [];
    var addedDevices = 0;
    var updatedDevices = 0;
    for (final pf in floors) {
      final floorNr = (pf['floor'] as num?)?.toInt();
      final floorName = pf['name']?.toString() ?? 'Verdieping';
      final floor = _findOrCreateFloor(floorNr, floorName);
      final rooms = (pf['rooms'] as List?)?.cast<Map>() ?? const [];
      for (final pr in rooms) {
        final code = pr['code']?.toString() ?? '';
        final roomName = pr['name']?.toString() ?? 'Ruimte';
        final room = _findOrCreateRoom(floor, code, roomName);
        final devices =
            (room['devices'] as List).cast<Map<String, dynamic>>();
        final proposed = (pr['devices'] as List?)?.cast<Map>() ?? const [];
        for (final pd in proposed) {
          final device = Map<String, dynamic>.from(pd);
          final existing = _findMatchingDevice(devices, device);
          if (existing != null) {
            // Sync only rewrites the group addresses of a matched device;
            // its id, type and any manual rename/options stay intact.
            if (sync && _syncDeviceGa(existing, device)) updatedDevices++;
            continue;
          }
          device['id'] = 'dev-${_uuid.v4()}';
          devices.add(device);
          addedDevices++;
        }
      }
    }
    return (added: addedDevices, updated: updatedDevices);
  }

  /// Overwrites the `ga` map of [existing] with the freshly imported addresses.
  /// Returns true when something actually changed.
  bool _syncDeviceGa(
    Map<String, dynamic> existing,
    Map<String, dynamic> proposed,
  ) {
    final newGa = proposed['ga'];
    if (newGa is! Map) return false;
    final oldGa = existing['ga'];
    if (oldGa is Map &&
        oldGa.length == newGa.length &&
        oldGa.entries.every((e) => '${newGa[e.key]}' == '${e.value}')) {
      return false;
    }
    existing['ga'] = Map<String, dynamic>.from(newGa);
    return true;
  }

  Map<String, dynamic> _findOrCreateFloor(int? floorNr, String name) {
    final floors = _floors();
    for (final f in floors) {
      if (floorNr != null && (f['knxFloor'] as num?)?.toInt() == floorNr) {
        return f;
      }
    }
    for (final f in floors) {
      if ((f['name'] as String?)?.toLowerCase() == name.toLowerCase()) {
        if (floorNr != null) f['knxFloor'] = floorNr;
        return f;
      }
    }
    final created = <String, dynamic>{
      'id': 'fl-${_uuid.v4()}',
      'name': name,
      'order': floors.length,
      if (floorNr != null) 'knxFloor': floorNr,
      'rooms': <Map<String, dynamic>>[],
    };
    floors.add(created);
    return created;
  }

  Map<String, dynamic> _findOrCreateRoom(
    Map<String, dynamic> floor,
    String code,
    String name,
  ) {
    final rooms = (floor['rooms'] as List).cast<Map<String, dynamic>>();
    for (final r in rooms) {
      if (code.isNotEmpty && r['knxRoom'] == code) return r;
    }
    for (final r in rooms) {
      // Don't hijack a room already claimed by a different KNX room code:
      // e.g. "1.01 Overloop" and "1.01p Overloop" share a name but are
      // physically distinct rooms (the ".p" wing) and must stay separate.
      final claimed = r['knxRoom'];
      if (claimed != null && claimed != code) continue;
      if ((r['name'] as String?)?.toLowerCase() == name.toLowerCase()) {
        if (code.isNotEmpty) r['knxRoom'] = code;
        return r;
      }
    }
    final created = <String, dynamic>{
      'id': 'rm-${_uuid.v4()}',
      'name': name,
      if (code.isNotEmpty) 'knxRoom': code,
      'devices': <Map<String, dynamic>>[],
    };
    rooms.add(created);
    return created;
  }

  /// Idempotency guard: returns the existing device in the room that shares at
  /// least one group address with [device], or null when it is new.
  Map<String, dynamic>? _findMatchingDevice(
    List<Map<String, dynamic>> existing,
    Map<String, dynamic> device,
  ) {
    final ga = device['ga'];
    if (ga is! Map || ga.isEmpty) return null;
    final addrs = ga.values.map((v) => '$v').toSet();
    for (final d in existing) {
      final dga = d['ga'];
      if (dga is Map) {
        for (final v in dga.values) {
          if (addrs.contains('$v')) return d;
        }
      }
    }
    return null;
  }

  List<Map<String, dynamic>> _roomList(int fi) {
    final floor = _floors()[fi];
    final r = floor['rooms'];
    if (r is! List) {
      floor['rooms'] = <Map<String, dynamic>>[];
    }
    return (floor['rooms'] as List).cast<Map<String, dynamic>>();
  }

  List<Map<String, dynamic>> _deviceList(int fi, int ri) {
    final room = _roomList(fi)[ri];
    final d = room['devices'];
    if (d is! List) {
      room['devices'] = <Map<String, dynamic>>[];
    }
    return (room['devices'] as List).cast<Map<String, dynamic>>();
  }

  /// Devices at the project root level — NOT placed in any room.
  List<Map<String, dynamic>> _globalDeviceList() {
    final h = _house!;
    final d = h['devices'];
    if (d is! List) {
      h['devices'] = <dynamic>[];
    }
    return (h['devices'] as List).cast<Map<String, dynamic>>();
  }

  List<Map<String, dynamic>> _houseSystemsList() {
    final h = _house!;
    final raw = h['houseSystems'];
    if (raw is! List) {
      h['houseSystems'] = <dynamic>[];
    }
    return (h['houseSystems'] as List).cast<Map<String, dynamic>>();
  }

  void _addHouseSystemTile() {
    final list = _houseSystemsList();
    final reserved = {
      for (final s in kHouseSystems) s.slug,
      kFavorietenSlug,
      kGrafiekenSlug,
      kHeatersActivitySlug,
      'alarm',
      'diverse',
      for (final e in list) (e['id'] as String? ?? ''),
    };
    var n = 1;
    var id = 'tegel';
    while (reserved.contains(id)) {
      n++;
      id = 'tegel-$n';
    }
    final scope = _activeVizBuildingId;
    list.add(<String, dynamic>{
      'id': id,
      'name': 'Nieuwe tegel',
      'icon': 'grid',
      'deviceIds': <dynamic>[],
      if (scope != null) 'buildingId': scope,
    });
    setState(() {});
  }

  void _deleteHouseSystemTile(int index) {
    final list = _houseSystemsList();
    if (index < 0 || index >= list.length) return;
    final id = list[index]['id'] as String? ?? '';
    list.removeAt(index);
    if (id.isNotEmpty) {
      for (final d in _globalDeviceList()) {
        if (d['systemId'] == id) d.remove('systemId');
      }
    }
    setState(() {});
  }

  List<dynamic> _tileDeviceIds(Map<String, dynamic> tile) {
    final raw = tile['deviceIds'];
    if (raw is List) return raw;
    final list = <dynamic>[];
    tile['deviceIds'] = list;
    return list;
  }

  List<({String id, String name, String type, String where, String control})>
      _catalogAllDevices() {
    final out = <({String id, String name, String type, String where, String control})>[];
    void add(Map<String, dynamic> d, String where) {
      final id = (d['id'] as String?)?.trim() ?? '';
      if (id.isEmpty) return;
      out.add((
        id: id,
        name: _namedOr(d, 'Apparaat'),
        type: d['type'] as String? ?? '',
        where: where,
        control: d['control'] as String? ?? '',
      ));
    }

    final floors = _floors();
    for (var fi = 0; fi < floors.length; fi++) {
      final fn = _namedOr(floors[fi], 'Verdieping');
      final rooms = _roomList(fi);
      for (var ri = 0; ri < rooms.length; ri++) {
        final rn = _namedOr(rooms[ri], 'Kamer');
        for (final d in _deviceList(fi, ri)) {
          add(d, '$fn · $rn');
        }
      }
    }
    for (final d in _globalDeviceList()) {
      add(d, 'Algemeen');
    }
    for (final d in _cameras()) {
      add(d, "Camera's");
    }
    for (final d in _intercoms()) {
      add(d, 'Intercom');
    }
    return out;
  }

  ({String id, String name, String type, String where, String control})? _catalogDevice(
      String id) {
    for (final d in _catalogAllDevices()) {
      if (d.id == id) return d;
    }
    return null;
  }

  Future<void> _pickDeviceForSystemTile(int tileIndex) async {
    if (!mounted) return;
    final tile = _houseSystemsList()[tileIndex];
    final taken = {
      for (final e in _tileDeviceIds(tile)) e.toString(),
    };
    final choices = [
      for (final d in _catalogAllDevices())
        if (!taken.contains(d.id)) d,
    ];
    if (choices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Geen apparaten meer om toe te voegen')),
      );
      return;
    }
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final bottom = MediaQuery.paddingOf(ctx).bottom;
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  'Apparaat op tegel',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Blijft ook in de kamer of onder Algemeen staan.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              for (final d in choices)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  title: Text(d.name),
                  subtitle: Text(
                    [
                      _deviceTypeLabel(
                        d.type,
                        d.control == 'lutron'
                            ? DeviceBusCategory.lutron
                            : DeviceBusCategory.knx,
                      ),
                      d.where,
                    ].where((s) => s.isNotEmpty).join(' · '),
                  ),
                  onTap: () => Navigator.pop(ctx, d.id),
                ),
              SizedBox(height: 8 + bottom),
            ],
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    final ids = _tileDeviceIds(_houseSystemsList()[tileIndex]);
    if (!ids.contains(picked)) ids.add(picked);
    setState(() {});
  }

  void _addGlobalDevice(DeviceTypePick pick) {
    final id = 'dev-${_uuid.v4()}';
    final device = _defaultDevice(pick.type, id, bus: pick.bus);
    final scope = _activeVizBuildingId;
    if (scope != null) device['buildingId'] = scope;
    _globalDeviceList().add(device);
    _selectFocus(_Focus.globalDevice(_globalDeviceList().length - 1));
  }

  List<Map<String, dynamic>> _cameras() {
    final h = _house;
    if (h == null) return [];
    final c = h['cameras'];
    if (c is! List) {
      h['cameras'] = <Map<String, dynamic>>[];
    }
    return (h['cameras'] as List).cast<Map<String, dynamic>>();
  }

  List<Map<String, dynamic>> _intercoms() {
    final h = _house;
    if (h == null) return [];
    final c = h['intercoms'];
    if (c is! List) {
      h['intercoms'] = <Map<String, dynamic>>[];
    }
    return (h['intercoms'] as List).cast<Map<String, dynamic>>();
  }

  List<Map<String, dynamic>> _logsList() {
    final h = _house;
    if (h == null) return [];
    final c = h['logs'];
    if (c is! List) {
      h['logs'] = <Map<String, dynamic>>[];
    }
    return (h['logs'] as List).cast<Map<String, dynamic>>();
  }

  /// Verplaats intercoms uit kamers naar `intercoms` (zoals camera's).
  void _normalizeKnxAlarm() {
    final alarm = _house?['knxAlarm'];
    if (alarm is! Map) return;
    final ga = RegExp(r'^([0-9]{1,2})/([0-9]{1,2})/([0-9]{1,3})$');
    final sensors = alarm['sensors'];
    if (sensors is List) {
      alarm['sensors'] = [
        for (final s in sensors)
          if (s is Map && ga.hasMatch('${s['ga'] ?? ''}'.trim())) s,
      ];
    }
    final siren = '${alarm['sirenGa'] ?? ''}'.trim();
    if (siren.isEmpty) alarm.remove('sirenGa');
  }

  void _normalizeHouseIntercoms() {
    final h = _house;
    if (h == null) return;
    final list = _intercoms();
    final seen = list.map((c) => c['id'] as String).toSet();
    for (final floor in _floors()) {
      for (final room in (floor['rooms'] as List).cast<Map<String, dynamic>>()) {
        final devs = (room['devices'] as List?)?.cast<Map<String, dynamic>>() ??
            <Map<String, dynamic>>[];
        final next = <Map<String, dynamic>>[];
        for (final d in devs) {
          if (d['type'] == 'intercom') {
            final id = d['id'] as String?;
            if (id != null && !seen.contains(id)) {
              list.add(d);
              seen.add(id);
            }
          } else {
            next.add(d);
          }
        }
        room['devices'] = next;
      }
    }
  }

  void _addCamera() {
    final map = _defaultDevice('camera', 'dev-cam-${_uuid.v4()}');
    _cameras().add(map);
    _selectFocus(_Focus.cameraDetail(_cameras().length - 1));
  }

  static String _cameraListSubtitle(Map<String, dynamic> cam) {
    final o = cam['camera'];
    final rtsp = o is Map ? (o['rtsp'] as String?)?.trim() ?? '' : '';
    if (rtsp.isEmpty) return 'Nog geen stream-URL';
    final u = Uri.tryParse(rtsp);
    if (u != null && u.host.isNotEmpty) return u.host;
    return 'Stream ingesteld';
  }

  Widget _camerasInstallerPanel(BuildContext context) {
    final list = _cameras();
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(28, 8, 16, 0),
          child: LuxeInfoHeading(
            title: "Camera's",
            infoTitle: "Camera's",
            infoBody:
                'Voeg een camera toe met een naam en de stream-URL. '
                'Ze horen bij het hele huis, niet bij één kamer.',
          ),
        ),
        LuxeListCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                  child: Text(
                    'Nog geen camera\'s',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              for (var i = 0; i < list.length; i++) ...[
                if (i > 0) Divider(height: 1, color: LuxeColors.lineSoft),
                LuxeNavRow(
                  icon: Icons.videocam_outlined,
                  title: list[i]['name'] as String? ??
                      list[i]['id'] as String? ??
                      '',
                  subtitle: _cameraListSubtitle(list[i]),
                  selected: _sel.kind == _FocusKind.cameraDetail && _sel.ci == i,
                  trailing: _rowTrash(
                    tooltip: tr(context, 'Camera verwijderen'),
                    onPressed: () => _deleteCameraAt(i),
                  ),
                  onSecondaryTap: (pos) => _showDeviceClipboardMenu(
                    pos,
                    device: list[i],
                    onPaste: () => _pasteDeviceIntoList(
                      list,
                      afterIndex: i,
                      onPasted: (n) => _selectFocus(_Focus.cameraDetail(n)),
                    ),
                  ),
                  onTap: () => _selectFocus(_Focus.cameraDetail(i)),
                ),
              ],
              if (list.isNotEmpty)
                Divider(height: 1, color: LuxeColors.lineSoft),
              LuxeAddRow(
                label: tr(context, 'Camera toevoegen'),
                onTap: _addCamera,
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<_RoomDevRef> _audioDevicesInRooms() {
    final out = <_RoomDevRef>[];
    for (var fi = 0; fi < _floors().length; fi++) {
      final floor = _floors()[fi];
      final fn = (floor['name'] as String?) ?? floor['id'].toString();
      for (var ri = 0; ri < _roomList(fi).length; ri++) {
        final room = _roomList(fi)[ri];
        final rn = (room['name'] as String?) ?? room['id'].toString();
        final devs = _deviceList(fi, ri);
        for (var di = 0; di < devs.length; di++) {
          final t = devs[di]['type'] as String?;
          if (t == 'media_sonos' ||
              t == 'media_bluesound' ||
              t == 'media_heos') {
            out.add(_RoomDevRef(
              fi: fi,
              ri: ri,
              di: di,
              dev: devs[di],
              location: '$fn ? $rn',
            ));
          }
        }
      }
    }
    return out;
  }

  void _addIntercom() {
    final house = _house!;
    enableIntercomCalling(house);
    final groups = voipGroupMaps(house);
    if (groups.isEmpty) createBelgroep(house);
    final map = _defaultDevice('intercom', 'dev-ic-${_uuid.v4()}');
    final o = ensureIntercomMap(map);
    final g = voipGroupMaps(house);
    if (g.isNotEmpty) o['ringGroupId'] = g.first['id'];
    _intercoms().add(map);
    setState(() => _sel = _Focus.intercomDetail(_intercoms().length - 1));
  }

  Future<void> _pickRoomAndAddDevice(
      BuildContext context, DeviceTypePick pick) async {
    final fiList = <int>[];
    final riList = <int>[];
    final labels = <String>[];
    for (var fi = 0; fi < _floors().length; fi++) {
      final fn = (_floors()[fi]['name'] as String?) ?? '';
      for (var ri = 0; ri < _roomList(fi).length; ri++) {
        final rn = (_roomList(fi)[ri]['name'] as String?) ?? '';
        fiList.add(fi);
        riList.add(ri);
        labels.add('$fn ? $rn');
      }
    }
    if (labels.isEmpty) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(tr(context, 'Voeg eerst een verdieping en kamer toe.'))),
      );
      return;
    }
    final idx = await showModalBottomSheet<int>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          children: [
            const ListTile(title: Text('Kies kamer')),
            for (var i = 0; i < labels.length; i++)
              ListTile(
                title: Text(labels[i]),
                onTap: () => Navigator.pop(ctx, i),
              ),
          ],
        ),
      ),
    );
    if (idx == null || !context.mounted) return;
    final fi = fiList[idx];
    final ri = riList[idx];
    final id = 'dev-${_uuid.v4()}';
    _deviceList(fi, ri).add(_defaultDevice(pick.type, id, bus: pick.bus));
    final di = _deviceList(fi, ri).length - 1;
    _selectFocus(_Focus.device(fi, ri, di));
  }

  Widget _audioInstallerPanel(BuildContext context) {
    final rows = _audioDevicesInRooms();
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(28, 8, 16, 0),
          child: LuxeInfoHeading(
            title: 'Audio',
            infoTitle: 'Audio',
            infoBody: tr(context, 'Apparaten staan in de gekozen kamer. Tik om te bewerken.'),
          ),
        ),
        LuxeListCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                  child: Text(
                    'Nog geen Sonos, Bluesound of HEOS in kamers',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) Divider(height: 1, color: LuxeColors.lineSoft),
                LuxeNavRow(
                  icon: rows[i].dev['type'] == 'media_bluesound'
                      ? Icons.speaker_group_outlined
                      : rows[i].dev['type'] == 'media_heos'
                          ? Icons.speaker_phone_outlined
                          : Icons.speaker_outlined,
                  title: rows[i].dev['name'] as String? ??
                      rows[i].dev['id'] as String? ??
                      '',
                  subtitle: rows[i].location,
                  trailing: _rowTrash(
                    tooltip: tr(context, 'Apparaat verwijderen'),
                    onPressed: () => _deleteDeviceAt(
                      rows[i].fi,
                      rows[i].ri,
                      rows[i].di,
                    ),
                  ),
                  onTap: () => setState(
                    () => _sel = _Focus.device(rows[i].fi, rows[i].ri, rows[i].di),
                  ),
                ),
              ],
              if (rows.isNotEmpty)
                Divider(height: 1, color: LuxeColors.lineSoft),
              LuxeAddRow(
                label: 'Audio toevoegen',
                onTap: () async {
                  final pick = await showPickDeviceTypeSheet(
                    context,
                    lockBus: DeviceBusCategory.audio,
                  );
                  if (pick != null && context.mounted) {
                    await _pickRoomAndAddDevice(context, pick);
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _intercomsInstallerPanel(BuildContext context) {
    final list = _intercoms();
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        LuxeListCard(
          child: VoipInstallerSection(
            house: _house!,
            onChanged: () => setState(() {}),
            getToken: () async {
              if (widget.useCustomerSession) {
                return ref.read(authProvider).token;
              }
              return ref.read(installerAuthProvider).token;
            },
          ),
        ),
        LuxeListCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 8, 4),
                child: LuxeSectionTitle(
                  icon: Icons.sensor_door_outlined,
                  title: 'Deurstations',
                  trailing: LuxeInfoIconButton(
                    title: 'Deurstations',
                    body:
                        'Drie stappen per toestel:\n'
                        '1. Deurstation — SIP-account en camerastream zoals op '
                        'het fysieke toestel. SIP-adres = gebruiker@SIP-serveradres '
                        '(Archie PBX op deze Archie OS server).\n'
                        '2. Belgroep — welke tablets/telefoons overgaan.\n'
                        '3. Belknoppen — welk intern nummer elke knop belt.',
                  ),
                ),
              ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                  child: Text(
                    tr(
                      context,
                      'Nog geen deurstation. Voeg er één toe en vul de drie stappen in.',
                    ),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              for (var i = 0; i < list.length; i++) ...[
                if (i > 0) Divider(height: 1, color: LuxeColors.lineSoft),
                LuxeNavRow(
                  icon: Icons.notifications_outlined,
                  title: () {
                    final name = (list[i]['name'] as String?)?.trim();
                    if (name != null && name.isNotEmpty) return name;
                    return 'Intercom';
                  }(),
                  subtitle: () {
                    final o = list[i]['intercom'];
                    if (o is! Map) return 'Tik om in te stellen';
                    final rtsp = (o['rtsp'] as String?)?.trim() ?? '';
                    final groupId = (o['ringGroupId'] as String?)?.trim() ?? '';
                    String? groupName;
                    for (final g in voipGroupMaps(_house!)) {
                      if ('${g['id']}' == groupId) {
                        groupName = (g['name'] as String?)?.trim();
                        break;
                      }
                    }
                    if (rtsp.isEmpty) return 'Camerastream ontbreekt';
                    if (groupName != null && groupName.isNotEmpty) {
                      return groupName;
                    }
                    return 'Nog geen belgroep gekoppeld';
                  }(),
                  selected:
                      _sel.kind == _FocusKind.intercomDetail && _sel.ci == i,
                  onSecondaryTap: (pos) => _showDeviceClipboardMenu(
                    pos,
                    device: list[i],
                    onPaste: () => _pasteDeviceIntoList(
                      list,
                      afterIndex: i,
                      onPasted: (n) => _selectFocus(_Focus.intercomDetail(n)),
                    ),
                  ),
                  trailing: _rowTrash(
                    tooltip: tr(context, 'Intercom verwijderen'),
                    onPressed: () => _deleteIntercomAt(i),
                  ),
                  onTap: () => _selectFocus(_Focus.intercomDetail(i)),
                ),
              ],
              if (list.isNotEmpty)
                Divider(height: 1, color: LuxeColors.lineSoft),
              LuxeAddRow(
                label: tr(context, 'Intercom toevoegen'),
                onTap: _addIntercom,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Map<String, dynamic> _lutronLoadDevice({
    required String id,
    required String type,
    required String name,
    Map<String, dynamic>? extra,
  }) {
    return {
      'id': id,
      'name': name,
      'type': type,
      'control': 'lutron',
      'lutronIntegrationId': 1,
      if (extra != null) ...extra,
    };
  }

  Map<String, dynamic> _defaultDevice(
    String type,
    String id, {
    DeviceBusCategory bus = DeviceBusCategory.knx,
  }) {
    final lutronLoad = bus == DeviceBusCategory.lutron &&
        (type == 'light_switch' ||
            type == 'light_dimmer' ||
            type == 'rgbw_ww' ||
            type == 'shading');

    switch (type) {
      case 'light_switch':
        if (lutronLoad) {
          return _lutronLoadDevice(
            id: id,
            type: 'light_switch',
            name: 'Lutron lamp',
          );
        }
        return {
          'id': id,
          'name': 'Lamp',
          'type': 'light_switch',
          'ga': <String, dynamic>{},
        };
      case 'switch_actuator':
        return {
          'id': id,
          'name': 'Schakelaar',
          'type': 'switch_actuator',
          'icon': kSwitchActuatorDefaultIcon,
          'ga': <String, dynamic>{},
        };
      case 'light_dimmer':
        if (lutronLoad) {
          return _lutronLoadDevice(
            id: id,
            type: 'light_dimmer',
            name: 'Lutron dimlamp',
          );
        }
        return {
          'id': id,
          'name': 'Dimmer',
          'type': 'light_dimmer',
          'ga': <String, dynamic>{},
        };
      case 'rgbw_ww':
        if (lutronLoad) {
          return _lutronLoadDevice(
            id: id,
            type: 'rgbw_ww',
            name: 'Lutron kleur',
            extra: {
              'rgbwWw': {
                'mode': 'channels',
                'kelvinMin': 2200,
                'kelvinMax': 6500,
              },
            },
          );
        }
        return {
          'id': id,
          'name': 'RGBWW',
          'type': 'rgbw_ww',
          'rgbwWw': {'mode': 'channels'},
          'ga': <String, dynamic>{},
        };
      case 'shading':
        if (lutronLoad) {
          return _lutronLoadDevice(
            id: id,
            type: 'shading',
            name: 'Lutron gordijn',
            extra: {'subtype': 'blind'},
          );
        }
        return {
          'id': id,
          'name': 'Zonwering',
          'type': 'shading',
          'subtype': 'blind',
          'ga': <String, dynamic>{},
        };
      case 'position_actuator':
        return {
          'id': id,
          'name': 'Raam',
          'type': 'position_actuator',
          'ga': <String, dynamic>{},
        };
      case 'climate':
        return {
          'id': id,
          'name': 'Thermostaat',
          'type': 'climate',
          'ga': <String, dynamic>{},
          'climate': {
            'canHeat': true,
            'canCool': false,
            'userCanSwitchMode': false,
          },
        };
      case 'media_sonos':
        return {
          'id': id,
          'name': 'Sonos',
          'type': 'media_sonos',
          'sonos': {'host': '', 'port': 1400},
        };
      case 'media_bluesound':
        return {
          'id': id,
          'name': 'Bluesound',
          'type': 'media_bluesound',
          'bluesound': {'host': '192.168.1.50'},
        };
      case 'media_heos':
        return {
          'id': id,
          'name': 'HEOS',
          'type': 'media_heos',
          'heos': {'host': '', 'port': 1255, 'player': ''},
        };
      case 'camera':
        return {
          'id': id,
          'name': 'Camera',
          'type': 'camera',
          'camera': {'rtsp': ''},
        };
      case 'intercom':
        return {
          'id': id,
          'name': 'Voordeur',
          'type': 'intercom',
          'intercom': {
            'kind': 'other',
            'rtsp': '',
            'dtmfDigit': '#',
            'releaseMode': 'knx',
          },
        };
      case 'fireplace':
        return {
          'id': id,
          'name': 'Haard',
          'type': 'fireplace',
          'confirm': {
            'on': {
              'title': 'Weet u zeker dat u de haard aan wilt zetten?',
              'message':
                  'Let op: volg bij het gebruik van de haard altijd de '
                  'veiligheids- en bedieningsvoorschriften van de fabrikant.',
            },
          },
          'fireplace': {
            'controlMode': 'analog',
            'onOff': {'ga': '', 'statusGa': ''},
            'flame': {
              'ga': '',
              'levelDisplay': 'percent',
            },
          },
        };
      case 'ac':
        return {
          'id': id,
          'name': 'Airco',
          'type': 'ac',
          'ac': {
            'onOff': {'ga': ''},
            'setpoint': {'ga': '', 'min': 16, 'max': 30},
            'mode': {
              'ga': '',
              'options': defaultAcModeOptions
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList(),
            },
            'modeVisibility': Map<String, dynamic>.from(
              defaultAcModeVisibility,
            ),
          },
        };
      case 'fan':
        return {
          'id': id,
          'name': 'Ventilator',
          'type': 'fan',
          'fan': <String, dynamic>{},
        };
      case 'wtw':
        return {
          'id': id,
          'name': 'WTW',
          'type': 'wtw',
          'wtw': <String, dynamic>{},
        };
      case 'melding':
        return {
          'id': id,
          'name': 'Meldingen',
          'type': 'melding',
          'melding': {
            'items': <Map<String, dynamic>>[],
          },
        };
      case 'universal':
        return {
          'id': id,
          'name': 'Universeel paneel',
          'type': 'universal',
          'universal': {
            'icon': 'grid',
            'layout': 'buttons',
            'buttons': <Map<String, dynamic>>[],
          },
        };
      case 'lutron_homeworks':
        return {
          'id': id,
          'name': 'Lutron → KNX',
          'type': 'lutron_homeworks',
          'lutronHomeworks': <String, dynamic>{
            'zoneAddress': '',
            'bridgeHost': '',
            'telnet': <String, dynamic>{
              'enabled': false,
              'host': '',
              'port': 23,
              'username': '',
              'password': '',
              'postLoginCommands': <String>['#MONITORING,3,1'],
            },
            'buttonToKnx': <Map<String, dynamic>>[
              {
                'id': 'demo-1',
                'label': 'Voorbeeld knop',
                'integrationId': 1,
                'componentNumber': 1,
                'actionNumber': 3,
                'knx': <String, dynamic>{
                  'ga': '',
                  'role': 'bit',
                  'send': 'value',
                  'value': true,
                },
              },
            ],
          },
        };
      default:
        return {'id': id, 'name': 'Apparaat', 'type': type};
    }
  }

  void _addDevice(int fi, int ri, DeviceTypePick pick) {
    final id = 'dev-${_uuid.v4()}';
    _deviceList(fi, ri).add(_defaultDevice(pick.type, id, bus: pick.bus));
    _selectFocus(_Focus.device(fi, ri, _deviceList(fi, ri).length - 1));
  }

  Future<void> _copyDevice(Map<String, dynamic> device) async {
    try {
      _copiedDevice = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(device)) as Map<String, dynamic>,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Kopiëren mislukt: $e')),
      );
      return;
    }
    // Paint the paste buttons as "armed" even if system clipboard is blocked.
    if (mounted) setState(() {});
    try {
      await Clipboard.setData(ClipboardData(
        text: const JsonEncoder.withIndent('  ').convert(_copiedDevice),
      ));
    } catch (_) {
      // In-memory copy still works for paste within this editor session.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${device['name'] ?? device['id']} gekopieerd. '
          'Plakken-icoon of Ctrl+Shift+V om te plakken.',
        ),
      ),
    );
  }

  Future<bool> _loadPasteClipboard() async {
    if (_copiedDevice != null) return true;
    try {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text?.trim();
      if (text == null || text.isEmpty) return false;
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) {
        _copiedDevice = decoded;
        return true;
      }
      if (decoded is Map) {
        _copiedDevice = Map<String, dynamic>.from(decoded);
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> _pasteDeviceIntoList(
    List<Map<String, dynamic>> list, {
    int? afterIndex,
    void Function(int newIndex)? onPasted,
  }) async {
    if (!await _loadPasteClipboard()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr(context, 'Niets om te plakken — kopieer eerst een apparaat')),
        ),
      );
      return;
    }
    final clone = _cloneDeviceJson(_copiedDevice!, _uuid);
    final scope = _activeVizBuildingId;
    if (scope != null && identical(list, _globalDeviceList())) {
      clone['buildingId'] = scope;
    }
    final insertAt =
        afterIndex == null ? list.length : (afterIndex + 1).clamp(0, list.length);
    list.insert(insertAt, clone);
    if (!mounted) return;
    if (onPasted != null) {
      onPasted(insertAt);
    } else {
      setState(() {});
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${clone['name'] ?? clone['id']} geplakt')),
    );
  }

  Future<void> _showDeviceClipboardMenu(
    Offset global, {
    required Map<String, dynamic> device,
    required Future<void> Function() onPaste,
  }) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(global.dx, global.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: const [
        PopupMenuItem(value: 'copy', child: Text('Kopiëren')),
        PopupMenuItem(value: 'paste', child: Text('Plakken')),
      ],
    );
    if (!mounted || choice == null) return;
    if (choice == 'copy') {
      await _copyDevice(device);
    } else if (choice == 'paste') {
      await onPaste();
    }
  }

  Future<void> _pasteIntoRoom(int fi, int ri) {
    return _pasteDeviceIntoList(
      _deviceList(fi, ri),
      onPasted: (i) => _selectFocus(_Focus.device(fi, ri, i)),
    );
  }

  void _tryCopyFocusedDevice() {
    switch (_sel.kind) {
      case _FocusKind.device:
        _copyDevice(_deviceList(_sel.fi, _sel.ri)[_sel.di]);
      case _FocusKind.globalDevice:
        _copyDevice(_globalDeviceList()[_sel.di]);
      case _FocusKind.cameraDetail:
        _copyDevice(_cameras()[_sel.ci!]);
      case _FocusKind.intercomDetail:
        _copyDevice(_intercoms()[_sel.ci!]);
      default:
        break;
    }
  }

  Future<void> _tryPasteFocusedDevice() async {
    switch (_sel.kind) {
      case _FocusKind.device:
        await _pasteDeviceIntoList(
          _deviceList(_sel.fi, _sel.ri),
          afterIndex: _sel.di,
          onPasted: (i) => _selectFocus(_Focus.device(_sel.fi, _sel.ri, i)),
        );
      case _FocusKind.globalDevice:
        await _pasteDeviceIntoList(
          _globalDeviceList(),
          afterIndex: _sel.di,
          onPasted: (i) => _selectFocus(_Focus.globalDevice(i)),
        );
      case _FocusKind.room:
        await _pasteDeviceIntoList(
          _deviceList(_sel.fi, _sel.ri),
          onPasted: (i) => _selectFocus(_Focus.device(_sel.fi, _sel.ri, i)),
        );
      case _FocusKind.globalDevices:
        await _pasteDeviceIntoList(
          _globalDeviceList(),
          onPasted: (i) => _selectFocus(_Focus.globalDevice(i)),
        );
      case _FocusKind.cameraDetail:
        await _pasteDeviceIntoList(
          _cameras(),
          afterIndex: _sel.ci,
          onPasted: (i) => _selectFocus(_Focus.cameraDetail(i)),
        );
      case _FocusKind.intercomDetail:
        await _pasteDeviceIntoList(
          _intercoms(),
          afterIndex: _sel.ci,
          onPasted: (i) => _selectFocus(_Focus.intercomDetail(i)),
        );
      default:
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Open een kamer en tik op Plakken, of gebruik het plak-icoon bij de kamer.',
            ),
          ),
        );
    }
  }

  String _headerTitle(BuildContext context) {
    final wide = _isInstallerWide();
    if (!wide && _mobileShowDetail) return tr(context, _focusTitle(_sel));
    return tr(
      context,
      widget.useCustomerSession
          ? 'Technische configuratie'
          : 'Huisconfiguratie',
    );
  }

  String _focusTitle(_Focus sel) => switch (sel.kind) {
        _FocusKind.project => 'Project',
        _FocusKind.knx => 'KNX-gateway',
        _FocusKind.lutron => 'Lutron QSX/QS',
        _FocusKind.cameras => "Camera's",
        _FocusKind.cameraDetail => 'Camera',
        _FocusKind.audio => 'Audio',
        _FocusKind.intercoms => 'Intercom',
        _FocusKind.intercomDetail => 'Intercom',
        _FocusKind.users => 'Gebruikers',
        _FocusKind.user => 'Gebruiker',
        _FocusKind.logs => 'Logs / grafieken',
        _FocusKind.backup => 'Backup',
        _FocusKind.logics => 'Logica',
        _FocusKind.satel => 'Satel alarm',
        _FocusKind.knxAlarm => 'KNX-alarm',
        _FocusKind.energy => 'Energie',
        _FocusKind.floors => 'Kamergebonden devices',
        _FocusKind.floor => 'Verdieping',
        _FocusKind.room => 'Kamer',
        _FocusKind.device => 'Apparaat',
        _FocusKind.houseSystems => 'Custom systeemtegels',
        _FocusKind.buildings => 'Gebouw(en)',
        _FocusKind.globalDevices => 'Algemene devices',
        _FocusKind.globalDevice => 'Apparaat',
      };

  bool _stepBackInInstaller() {
    if (!_mobileShowDetail) return false;
    switch (_sel.kind) {
      case _FocusKind.device:
        _selectFocus(_Focus.room(_sel.fi, _sel.ri));
        return true;
      case _FocusKind.room:
        _selectFocus(_Focus.floor(_sel.fi));
        return true;
      case _FocusKind.floor:
        _selectFocus(const _Focus.floors());
        return true;
      case _FocusKind.globalDevice:
        _selectFocus(const _Focus.globalDevices());
        return true;
      case _FocusKind.houseSystems:
      case _FocusKind.globalDevices:
      case _FocusKind.buildings:
        if (_sel.ri >= 0) {
          _selectFocus(_Focus.buildings(fi: _sel.fi));
          return true;
        }
        if (_sel.fi >= 0) {
          _selectFocus(const _Focus.buildings());
          return true;
        }
        setState(() => _mobileShowDetail = false);
        return true;
      case _FocusKind.floors:
        setState(() => _mobileShowDetail = false);
        return true;
      default:
        setState(() => _mobileShowDetail = false);
        return true;
    }
  }

  Future<void> _onHeaderBack({required bool wide}) async {
    if (!wide && _stepBackInInstaller()) return;
    if (widget.useCustomerSession) {
      if (mounted) context.pop();
    } else {
      await ref.read(installerAuthProvider.notifier).logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Colors.transparent,
        body: LuxeBackdrop(
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (_loadErr != null || _house == null) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: LuxeBackdrop(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_loadErr ?? 'Onbekende fout'),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _load, child: Text(tr(context, 'Opnieuw'))),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final wide = _isInstallerWide();
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.keyC, control: true):
            _CopyInstallerDeviceIntent(),
        SingleActivator(LogicalKeyboardKey.keyV, control: true):
            _PasteInstallerDeviceIntent(),
        SingleActivator(LogicalKeyboardKey.keyC, meta: true):
            _CopyInstallerDeviceIntent(),
        SingleActivator(LogicalKeyboardKey.keyV, meta: true):
            _PasteInstallerDeviceIntent(),
        // Shift variants always copy/paste the device, even in a text field.
        SingleActivator(LogicalKeyboardKey.keyC, control: true, shift: true):
            _ForceCopyInstallerDeviceIntent(),
        SingleActivator(LogicalKeyboardKey.keyV, control: true, shift: true):
            _ForcePasteInstallerDeviceIntent(),
        SingleActivator(LogicalKeyboardKey.keyC, meta: true, shift: true):
            _ForceCopyInstallerDeviceIntent(),
        SingleActivator(LogicalKeyboardKey.keyV, meta: true, shift: true):
            _ForcePasteInstallerDeviceIntent(),
      },
      child: Actions(
        actions: {
          _CopyInstallerDeviceIntent:
              _UnlessEditingAction(_tryCopyFocusedDevice),
          _PasteInstallerDeviceIntent: _UnlessEditingAction(() {
            _tryPasteFocusedDevice();
          }),
          _ForceCopyInstallerDeviceIntent:
              _ForceDeviceClipboardAction(_tryCopyFocusedDevice),
          _ForcePasteInstallerDeviceIntent: _ForceDeviceClipboardAction(() {
            _tryPasteFocusedDevice();
          }),
        },
        child: Focus(
        autofocus: true,
        child: PopScope(
      canPop: wide || !_hasInstallerBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onHeaderBack(wide: wide);
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: LuxeBackdrop(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FunctionScreenHeader(
                onBack: () => _onHeaderBack(wide: wide),
                title: _headerTitle(context),
                // Zelfde breedte als LuxeListCard-tegels eronder.
                horizontalInset: LuxeListCard.hPad,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                      HeaderIconButton(
                        icon: Icons.refresh,
                        tooltip: tr(context, 'Herladen van server'),
                        onTap: _saving ? () {} : _load,
                      ),
                      const SizedBox(width: 6),
                      if (context.isPhone)
                        HeaderIconButton(
                          icon: Icons.check,
                          tooltip: tr(context, 'Opslaan'),
                          onTap: _saving ? () {} : _save,
                        )
                      else
                        FilledButton(
                          onPressed: _saving ? null : _save,
                          style: FilledButton.styleFrom(
                            backgroundColor: LuxeColors.ink,
                            foregroundColor: LuxeColors.onInk,
                            disabledBackgroundColor:
                                LuxeColors.ink.withValues(alpha: 0.28),
                            minimumSize: const Size(88, 48),
                            shape: const StadiumBorder(),
                          ),
                          child: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(tr(context, 'Opslaan')),
                        ),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (ctx, c) {
                    final isWide = _isInstallerWide(c.maxWidth);
                    final tree = _buildTree(ctx);
                    if (!isWide) {
                      if (_mobileShowDetail) return _buildDetail(ctx);
                      return tree;
                    }
                    if (_sel.kind == _FocusKind.buildings) {
                      return _waterfallWide(ctx, tree, _topologyMillerRow(ctx));
                    }
                    if (_isBuildingFocus) {
                      return _waterfallWide(ctx, tree, _deviceMillerRow(ctx));
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(width: 360, child: tree),
                        Expanded(child: _buildDetail(ctx)),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
        ),
      ),
      ),
    );
  }

  Widget _buildTree(BuildContext context) => _mainNavTree(context);

  Widget _navChapter(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 6),
      child: Text(
        tr(context, title).toUpperCase(),
        style: Theme.of(context).textTheme.labelLarge,
      ),
    );
  }

  Widget _navChapterCard({
    String? chapter,
    required List<Widget> rows,
  }) {
    return LuxeListCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (chapter != null) _navChapter(chapter),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: LuxeColors.lineSoft),
            rows[i],
          ],
        ],
      ),
    );
  }

  Widget _mainNavTree(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        _navChapterCard(
          rows: [
            LuxeNavRow(
              icon: Icons.home_work_outlined,
              title: 'Project',
              selected: _sel.kind == _FocusKind.project,
              onTap: () => _selectFocus(const _Focus.project()),
            ),
            LuxeNavRow(
              icon: Icons.people_outline,
              title: 'Gebruikers',
              selected: _sel.kind == _FocusKind.users ||
                  _sel.kind == _FocusKind.user,
              onTap: () => _selectFocus(const _Focus.users()),
            ),
          ],
        ),
        _navChapterCard(
          chapter: 'IP',
          rows: [
            LuxeNavRow(
              icon: Icons.hub_outlined,
              title: 'KNX-gateway',
              selected: _sel.kind == _FocusKind.knx,
              trailing: _IntegrationBadge(
                  enabled: (_house?['knx']?['enabled'] as bool?) != false &&
                      _house?['knx'] != null),
              onTap: () => _selectFocus(const _Focus.knx()),
            ),
            LuxeNavRow(
              icon: Icons.tune_outlined,
              title: 'Lutron QSX/QS',
              selected: _sel.kind == _FocusKind.lutron,
              trailing: _IntegrationBadge(
                  enabled: ((_house?['lutron']?['telnet']?['host'] as String?) ??
                          '')
                      .trim()
                      .isNotEmpty),
              onTap: () => _selectFocus(const _Focus.lutron()),
            ),
            LuxeNavRow(
              icon: Icons.notifications_outlined,
              title: 'Intercom',
              selected: _sel.kind == _FocusKind.intercoms ||
                  _sel.kind == _FocusKind.intercomDetail,
              trailing: _IntegrationBadge(
                  enabled: (_house?['voip']?['enabled'] as bool?) == true),
              onTap: () => _selectFocus(const _Focus.intercoms()),
            ),
            LuxeNavRow(
              icon: Icons.videocam_outlined,
              title: "Camera's",
              selected: _sel.kind == _FocusKind.cameras ||
                  _sel.kind == _FocusKind.cameraDetail,
              trailing: _IntegrationBadge(enabled: _cameras().isNotEmpty),
              onTap: () => _selectFocus(const _Focus.cameras()),
            ),
            LuxeNavRow(
              icon: Icons.speaker_group_outlined,
              title: 'Audio',
              selected: _sel.kind == _FocusKind.audio,
              trailing: _IntegrationBadge(
                  enabled: _audioDevicesInRooms().isNotEmpty),
              onTap: () => _selectFocus(const _Focus.audio()),
            ),
            LuxeNavRow(
              icon: Icons.security_outlined,
              title: tr(context, 'Satel alarm'),
              selected: _sel.kind == _FocusKind.satel,
              trailing: _IntegrationBadge(
                  enabled: (_house?['satel']?['enabled'] as bool?) == true),
              onTap: () => _selectFocus(const _Focus.satel()),
            ),
            LuxeNavRow(
              icon: Icons.sensors_outlined,
              title: tr(context, 'KNX-alarm'),
              selected: _sel.kind == _FocusKind.knxAlarm,
              trailing: _IntegrationBadge(
                  enabled: (_house?['knxAlarm']?['enabled'] as bool?) == true),
              onTap: () => _selectFocus(const _Focus.knxAlarm()),
            ),
            LuxeNavRow(
              icon: Icons.account_tree_outlined,
              title: 'Logica',
              subtitle: tr(context, 'Geavanceerd · met tijdschema\'s'),
              selected: _sel.kind == _FocusKind.logics,
              trailing: _IntegrationBadge(
                  enabled: ((_house?['logics'] as List?) ?? const []).isNotEmpty),
              onTap: () => _selectFocus(const _Focus.logics()),
            ),
          ],
        ),
        _navChapterCard(
          chapter: 'Visualisatie',
          rows: _visualizationNavRows(),
        ),
        _navChapterCard(
          chapter: 'Diagnose',
          rows: [
            LuxeNavRow(
              icon: Icons.show_chart_outlined,
              title: 'Logs / grafieken',
              selected: _sel.kind == _FocusKind.logs,
              onTap: () => _selectFocus(const _Focus.logs()),
            ),
            LuxeNavRow(
              icon: Icons.save_alt_outlined,
              title: 'Backup',
              selected: _sel.kind == _FocusKind.backup,
              onTap: () => _selectFocus(const _Focus.backup()),
            ),
          ],
        ),
      ],
    );
  }

  String _countLabel(int n, String one, String many) =>
      n == 1 ? '1 ${tr(context, one)}' : '$n ${tr(context, many)}';

  List<Widget> _visualizationNavRows() {
    return [
      LuxeNavRow(
        icon: Icons.home_work_outlined,
        title: tr(context, 'Gebouw(en)'),
        selected: _sel.kind == _FocusKind.buildings,
        onTap: () => _selectFocus(const _Focus.buildings()),
      ),
      ..._vizSectionRows(),
    ];
  }

  List<Widget> _vizSectionRows() {
    return [
      LuxeNavRow(
        icon: Icons.dashboard_outlined,
        title: 'Custom systeemtegels',
        selected: _sel.kind == _FocusKind.houseSystems,
        onTap: () => _selectFocus(const _Focus.houseSystems()),
      ),
      LuxeNavRow(
        icon: Icons.devices_other_outlined,
        title: 'Algemene devices',
        selected: _sel.kind == _FocusKind.globalDevices ||
            _sel.kind == _FocusKind.globalDevice,
        onTap: () => _selectFocus(const _Focus.globalDevices()),
      ),
      LuxeNavRow(
        icon: Icons.layers_outlined,
        title: 'Kamergebonden devices',
        selected: _isBuildingFocus,
        onTap: () => _selectFocus(const _Focus.floors()),
      ),
      LuxeNavRow(
        icon: Icons.electric_bolt_outlined,
        title: 'Energie',
        selected: _sel.kind == _FocusKind.energy,
        onTap: () => _selectFocus(const _Focus.energy()),
      ),
    ];
  }

  String _deviceRowSubtitle(Map<String, dynamic> d) {
    final type = d['type'] as String? ?? '';
    final bus = d['control'] == 'lutron'
        ? DeviceBusCategory.lutron
        : DeviceBusCategory.knx;
    return _deviceTypeLabel(type, bus);
  }

  Widget Function(Color color) _floorLeading(int fi) {
    final key = _floors()[fi]['icon'] as String?;
    return (color) => scopeFloorGlyph(key, size: 20, color: color);
  }

  String _namedOr(Map<String, dynamic> m, String fallback) {
    final n = (m['name'] as String?)?.trim();
    return (n != null && n.isNotEmpty) ? n : fallback;
  }

  Widget _floorsPathCard() {
    final building = _activeBuildingMap();
    final crumbs = <(String, VoidCallback, bool)>[
      (
        building == null ? 'Kamers' : _namedOr(building, 'Gebouw'),
        () => _selectFocus(const _Focus.floors()),
        _sel.kind == _FocusKind.floors,
      ),
    ];
    if (_sel.fi >= 0 &&
        (_sel.kind == _FocusKind.floor ||
            _sel.kind == _FocusKind.room ||
            _sel.kind == _FocusKind.device)) {
      crumbs.add((
        _namedOr(_floors()[_sel.fi], 'Verdieping'),
        () => _selectFocus(_Focus.floor(_sel.fi)),
        _sel.kind == _FocusKind.floor,
      ));
    }
    if (_sel.ri >= 0 &&
        (_sel.kind == _FocusKind.room || _sel.kind == _FocusKind.device)) {
      crumbs.add((
        _namedOr(_roomList(_sel.fi)[_sel.ri], 'Kamer'),
        () => _selectFocus(_Focus.room(_sel.fi, _sel.ri)),
        _sel.kind == _FocusKind.room,
      ));
    }
    return LuxeListCard(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (var i = 0; i < crumbs.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: LuxeColors.inkSoft,
                ),
              ),
            InkWell(
              onTap: crumbs[i].$3 ? null : crumbs[i].$2,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Text(
                  crumbs[i].$1,
                  style: TextStyle(
                    fontWeight:
                        crumbs[i].$3 ? FontWeight.w600 : FontWeight.w400,
                    color: crumbs[i].$3 ? LuxeColors.ink : LuxeColors.inkSoft,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _waterfallWide(BuildContext context, Widget tree, Widget columns) {
    return LayoutBuilder(
      builder: (ctx, c) {
        final navW = c.maxWidth >= 1600 ? 280.0 : 240.0;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: navW, child: tree),
            Expanded(flex: 3, child: columns),
            Expanded(flex: 2, child: _waterfallInspector(context)),
          ],
        );
      },
    );
  }

  Widget _millerColumns(BuildContext context, List<Widget> columns) {
    return LayoutBuilder(
      builder: (ctx, c) {
        const colMin = 300.0;
        if (c.maxWidth >= colMin * columns.length) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final col in columns) Expanded(child: col)],
          );
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final col in columns) SizedBox(width: colMin, height: c.maxHeight, child: col),
            ],
          ),
        );
      },
    );
  }

  Widget _millerColumn({
    required BuildContext context,
    required String title,
    required IconData icon,
    Widget? trailing,
    required List<Widget> children,
    String? emptyText,
    Widget? footer,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 0),
          child: LuxeSectionTitle(
            icon: icon,
            title: title,
            trailing: trailing,
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
            children: [
              if (children.isEmpty && emptyText != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                  child: Text(
                    emptyText,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: LuxeColors.inkSoft,
                        ),
                  ),
                ),
              ...children,
            ],
          ),
        ),
        if (footer != null) footer,
      ],
    );
  }

  Widget _deviceMillerRow(BuildContext context) {
    return _millerColumns(context, [
      _deviceBuildingsColumn(context),
      _millerFloorsColumn(context),
      _millerRoomsColumn(context),
      _millerDevicesColumn(context),
    ]);
  }

  Widget _deviceBuildingsColumn(BuildContext context) {
    final buildings = [
      for (final b in _buildingsSorted())
        if ((b['id'] as String?)?.isNotEmpty == true) b,
    ];
    final active = _activeVizBuildingId;
    return _millerColumn(
      context: context,
      title: 'Gebouw',
      icon: Icons.home_work_outlined,
      emptyText: buildings.isEmpty ? 'Nog geen gebouw' : null,
      children: [
        for (final b in buildings)
          LuxeNavRow(
            icon: Icons.home_work_outlined,
            leading: (color) => scopeBuildingGlyph(
              b['icon'] as String?,
              size: 20,
              color: color,
            ),
            title: _namedOr(b, 'Gebouw'),
            selectedTextMatchesIcon: true,
            selected: b['id'] == active,
            rounded: true,
            onTap: () => _setVizBuilding(b['id'] as String),
          ),
      ],
    );
  }

  Widget _millerFloorsColumn(BuildContext context) {
    final floors = _floors();
    final visible = <int>[
      for (var i = 0; i < floors.length; i++)
        if (_onActiveBuilding(floors[i])) i,
    ];
    return _millerColumn(
      context: context,
      title: 'Verdieping',
      icon: Icons.layers_outlined,
      emptyText: visible.isEmpty ? _emptyFloorLabel() : null,
      children: [
        if (visible.isEmpty)
          _plusUnderTrash(
            tooltip: tr(context, 'Verdieping toevoegen'),
            onPressed: _addFloor,
            rounded: true,
          )
        else
          for (final i in visible) ...[
            _floorDropRow(
              fi: i,
              selected: _sel.fi == i &&
                  (_sel.kind == _FocusKind.floor ||
                      _sel.kind == _FocusKind.room ||
                      _sel.kind == _FocusKind.device),
            ),
            if (i == visible.last)
              _plusUnderTrash(
                tooltip: tr(context, 'Verdieping toevoegen'),
                onPressed: _addFloor,
                rounded: true,
              ),
          ],
      ],
    );
  }

  Widget _millerRoomsColumn(BuildContext context) {
    final hasFloor = _sel.fi >= 0 &&
        (_sel.kind == _FocusKind.floor ||
            _sel.kind == _FocusKind.room ||
            _sel.kind == _FocusKind.device);
    if (!hasFloor) {
      return _millerColumn(
        context: context,
        title: 'Kamer',
        icon: Icons.meeting_room_outlined,
        emptyText: 'Kies een verdieping',
        children: const [],
      );
    }
    final fi = _sel.fi;
    final rooms = _roomList(fi);
    return _millerColumn(
      context: context,
      title: 'Kamer',
      icon: Icons.meeting_room_outlined,
      emptyText: rooms.isEmpty ? 'Nog geen kamer' : null,
      children: [
        if (rooms.isEmpty)
          _plusUnderTrash(
            tooltip: 'Kamer toevoegen',
            onPressed: () => _addRoom(fi),
            rounded: true,
          )
        else
          for (var ri = 0; ri < rooms.length; ri++) ...[
            _roomDropRow(
              fi: fi,
              ri: ri,
              rounded: true,
              selected: _sel.ri == ri &&
                  (_sel.kind == _FocusKind.room ||
                      _sel.kind == _FocusKind.device),
            ),
            if (ri == rooms.length - 1)
              _plusUnderTrash(
                tooltip: 'Kamer toevoegen',
                onPressed: () => _addRoom(fi),
                rounded: true,
              ),
          ],
      ],
    );
  }

  Widget _millerDevicesColumn(BuildContext context) {
    final hasRoom = _sel.ri >= 0 &&
        (_sel.kind == _FocusKind.room || _sel.kind == _FocusKind.device);
    if (!hasRoom) {
      return _millerColumn(
        context: context,
        title: 'Apparaat',
        icon: Icons.tune_outlined,
        emptyText: 'Kies een kamer',
        children: const [],
      );
    }
    final fi = _sel.fi;
    final ri = _sel.ri;
    final devices = _deviceList(fi, ri);
    return _millerColumn(
      context: context,
      title: 'Apparaat',
      icon: Icons.tune_outlined,
      trailing: _roomPasteButton(fi, ri),
      emptyText: null,
      children: [
        if (devices.isEmpty)
          _emptyRoomDeviceActions(fi, ri, rounded: true)
        else
          for (var di = 0; di < devices.length; di++) ...[
            _deviceDragRow(
              fi: fi,
              ri: ri,
              di: di,
              device: devices[di],
              rounded: true,
              selected: _sel.kind == _FocusKind.device && _sel.di == di,
            ),
            if (di == devices.length - 1)
              _plusUnderTrash(
                tooltip: tr(context, 'Apparaat toevoegen'),
                onPressed: () => _addDeviceFromPicker(fi, ri),
                rounded: true,
              ),
          ],
      ],
    );
  }

  Widget _topologyMillerRow(BuildContext context) {
    return _millerColumns(context, [
      _topologyBuildingsColumn(context),
      _topologyFloorsColumn(context),
      _topologyRoomsColumn(context),
    ]);
  }

  Widget _topologyBuildingsColumn(BuildContext context) {
    final buildings = [
      for (final b in _buildingsSorted())
        if ((b['id'] as String?)?.isNotEmpty == true) b,
    ];
    final active = _activeVizBuildingId;
    return _millerColumn(
      context: context,
      title: 'Gebouw',
      icon: Icons.home_work_outlined,
      emptyText: buildings.isEmpty ? 'Nog geen gebouw' : null,
      children: [
        if (buildings.isEmpty)
          _plusUnderTrash(
            tooltip: tr(context, 'Gebouw toevoegen'),
            onPressed: _addBuilding,
            rounded: true,
          )
        else
          for (var i = 0; i < buildings.length; i++) ...[
            LuxeNavRow(
              icon: Icons.home_work_outlined,
              title: _namedOr(buildings[i], 'Gebouw'),
              selectedTextMatchesIcon: true,
              selected: buildings[i]['id'] == active,
              rounded: true,
              trailing: _rowTrash(
                tooltip: tr(context, 'Gebouw verwijderen'),
                onPressed: () {
                  _setVizBuilding(buildings[i]['id'] as String);
                  _confirmDeleteActiveBuilding();
                },
              ),
              onTap: () {
                _setVizBuilding(buildings[i]['id'] as String);
                _selectFocus(const _Focus.buildings());
              },
            ),
            if (i == buildings.length - 1)
              _plusUnderTrash(
                tooltip: tr(context, 'Gebouw toevoegen'),
                onPressed: _addBuilding,
                rounded: true,
              ),
          ],
      ],
    );
  }

  Widget _topologyFloorsColumn(BuildContext context) {
    if (_activeVizBuildingId == null) {
      return _millerColumn(
        context: context,
        title: 'Verdieping',
        icon: Icons.layers_outlined,
        emptyText: 'Kies een gebouw',
        children: const [],
      );
    }
    final floors = _floors();
    final visible = <int>[
      for (var i = 0; i < floors.length; i++)
        if (_onActiveBuilding(floors[i])) i,
    ];
    return _millerColumn(
      context: context,
      title: 'Verdieping',
      icon: Icons.layers_outlined,
      emptyText: visible.isEmpty ? _emptyFloorLabel() : null,
      children: [
        if (visible.isEmpty)
          _plusUnderTrash(
            tooltip: tr(context, 'Verdieping toevoegen'),
            onPressed: _addFloor,
            rounded: true,
          )
        else
          for (final fi in visible) ...[
            LuxeNavRow(
              icon: Icons.layers_outlined,
              leading: _floorLeading(fi),
              title: _namedOr(floors[fi], 'Verdieping'),
              subtitle: _countLabel(_roomList(fi).length, 'kamer', 'kamers'),
              selectedTextMatchesIcon: true,
              selected: _sel.kind == _FocusKind.buildings && _sel.fi == fi,
              rounded: true,
              trailing: _rowTrash(
                tooltip: tr(context, 'Verdieping verwijderen'),
                onPressed: () => _deleteFloorAt(fi),
              ),
              onTap: () => _selectFocus(_Focus.buildings(fi: fi)),
            ),
            if (fi == visible.last)
              _plusUnderTrash(
                tooltip: tr(context, 'Verdieping toevoegen'),
                onPressed: _addFloor,
                rounded: true,
              ),
          ],
      ],
    );
  }

  Widget _topologyRoomsColumn(BuildContext context) {
    final hasFloor = _sel.kind == _FocusKind.buildings && _sel.fi >= 0;
    if (!hasFloor) {
      return _millerColumn(
        context: context,
        title: 'Kamer',
        icon: Icons.meeting_room_outlined,
        emptyText: 'Kies een verdieping',
        children: const [],
      );
    }
    final fi = _sel.fi;
    final rooms = _roomList(fi);
    return _millerColumn(
      context: context,
      title: 'Kamer',
      icon: Icons.meeting_room_outlined,
      emptyText: rooms.isEmpty ? 'Nog geen kamer' : null,
      children: [
        if (rooms.isEmpty)
          _plusUnderTrash(
            tooltip: 'Kamer toevoegen',
            onPressed: () => _addRoom(fi),
            rounded: true,
          )
        else
          for (var ri = 0; ri < rooms.length; ri++) ...[
            LuxeNavRow(
              icon: Icons.meeting_room_outlined,
              title: _namedOr(rooms[ri], 'Kamer'),
              selectedTextMatchesIcon: true,
              selected: _sel.fi == fi && _sel.ri == ri,
              rounded: true,
              trailing: _rowTrash(
                tooltip: tr(context, 'Kamer verwijderen'),
                compact: true,
                onPressed: () => _deleteRoomAt(fi, ri),
              ),
              onTap: () => _selectFocus(_Focus.buildings(fi: fi, ri: ri)),
            ),
            if (ri == rooms.length - 1)
              _plusUnderTrash(
                tooltip: 'Kamer toevoegen',
                onPressed: () => _addRoom(fi),
                rounded: true,
              ),
          ],
      ],
    );
  }

  Widget _waterfallInspector(BuildContext context) {
    switch (_sel.kind) {
      case _FocusKind.buildings:
        if (_sel.ri >= 0) return _topologyRoomCard();
        if (_sel.fi >= 0) {
          return ListView(
            padding: const EdgeInsets.only(bottom: 36),
            children: [_floorNameCard()],
          );
        }
        return ListView(
          padding: const EdgeInsets.only(bottom: 36),
          children: [_buildingSettingsCard()],
        );
      case _FocusKind.floors:
        return ListView(
          padding: const EdgeInsets.only(bottom: 36),
          children: [_buildingSettingsCard()],
        );
      case _FocusKind.floor:
        return ListView(
          padding: const EdgeInsets.only(bottom: 36),
          children: [_floorNameCard()],
        );
      case _FocusKind.room:
        return ListView(
          padding: const EdgeInsets.only(bottom: 36),
          children: [_roomFieldsCard()],
        );
      case _FocusKind.device:
        final device = _deviceList(_sel.fi, _sel.ri)[_sel.di];
        return _DeviceForm(
          device: device,
          house: _house!,
          headerActions: _deviceMoveHandle(
            _DeviceDrag(
              fi: _sel.fi,
              ri: _sel.ri,
              di: _sel.di,
              id: '${device['id'] ?? ''}',
            ),
            _namedOr(device, 'Apparaat'),
          ),
          onChanged: () => setState(() {}),
          onCopy: () => _copyDevice(device),
          onPaste: () => _pasteDeviceIntoList(
            _deviceList(_sel.fi, _sel.ri),
            afterIndex: _sel.di,
            onPasted: (i) => _selectFocus(_Focus.device(_sel.fi, _sel.ri, i)),
          ),
          getInstallerToken: () async {
            if (widget.useCustomerSession) {
              return ref.read(authProvider).token;
            }
            return ref.read(installerAuthProvider).token;
          },
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _topologyRoomCard() {
    final room = _roomList(_sel.fi)[_sel.ri];
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        LuxeListCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LuxeSectionTitle(
                icon: Icons.meeting_room_outlined,
                title: 'Kamer',
              ),
              _BoundStrField(
                'name',
                room,
                () => setState(() {}),
                labelOverride: 'Naam',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildingStructurePanel(BuildContext context) {
    final floors = _floors();
    final visible = <int>[
      for (var i = 0; i < floors.length; i++)
        if (_onActiveBuilding(floors[i])) i,
    ];
    final buildings = [
      for (final b in _buildingsSorted())
        if ((b['id'] as String?)?.isNotEmpty == true) b,
    ];
    final active = _activeVizBuildingId;
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        LuxeListCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (buildings.isEmpty)
                _plusUnderTrash(
                  tooltip: tr(context, 'Gebouw toevoegen'),
                  onPressed: _addBuilding,
                )
              else
                for (var i = 0; i < buildings.length; i++) ...[
                  LuxeNavRow(
                    icon: Icons.home_work_outlined,
                    title: _namedOr(buildings[i], 'Gebouw'),
                    selectedTextMatchesIcon: true,
                    selected: buildings[i]['id'] == active,
                    trailing: _rowTrash(
                      tooltip: tr(context, 'Gebouw verwijderen'),
                      onPressed: () {
                        _setVizBuilding(buildings[i]['id'] as String);
                        _confirmDeleteActiveBuilding();
                      },
                    ),
                    onTap: () {
                      _setVizBuilding(buildings[i]['id'] as String);
                      _selectFocus(const _Focus.buildings());
                    },
                  ),
                  if (i == buildings.length - 1)
                    _plusUnderTrash(
                      tooltip: tr(context, 'Gebouw toevoegen'),
                      onPressed: _addBuilding,
                    ),
                ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        _buildingSettingsCard(),
        const SizedBox(height: 16),
        if (visible.isEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
            child: Text(
              _emptyFloorLabel(),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: LuxeColors.inkSoft,
                  ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 22),
            child: _plusUnderTrash(
              tooltip: tr(context, 'Verdieping toevoegen'),
              onPressed: _addFloor,
            ),
          ),
        ],
        for (final fi in visible) ...[
          _floorStructureCard(fi, addFloor: fi == visible.last),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _floorsInstallerPanel(BuildContext context) {
    final floors = _floors();
    final visible = <int>[
      for (var i = 0; i < floors.length; i++)
        if (_onActiveBuilding(floors[i])) i,
    ];
    final buildings = [
      for (final b in _buildingsSorted())
        if ((b['id'] as String?)?.isNotEmpty == true) b,
    ];
    final active = _activeVizBuildingId;
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        if (buildings.isNotEmpty) ...[
          LuxeListCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < buildings.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: LuxeColors.lineSoft),
                  LuxeNavRow(
                    icon: Icons.home_work_outlined,
                    leading: (color) => scopeBuildingGlyph(
                      buildings[i]['icon'] as String?,
                      size: 20,
                      color: color,
                    ),
                    title: _namedOr(buildings[i], 'Gebouw'),
                    selectedTextMatchesIcon: true,
                    selected: buildings[i]['id'] == active,
                    onTap: () => _setVizBuilding(buildings[i]['id'] as String),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        LuxeListCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 8, 4),
                child: LuxeSectionTitle(
                  icon: Icons.layers_outlined,
                  title: 'Kamergebonden devices',
                  trailing: LuxeInfoIconButton(
                    title: 'Kamergebonden devices',
                    body:
                        'Eerst het gebouw, daarna een verdieping, een kamer en het apparaat.',
                  ),
                ),
              ),
              if (visible.isEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                  child: Text(
                    _emptyFloorLabel(),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                _plusUnderTrash(
                  tooltip: tr(context, 'Verdieping toevoegen'),
                  onPressed: _addFloor,
                ),
              ],
              for (final i in visible) ...[
                if (i != visible.first)
                  Divider(height: 1, color: LuxeColors.lineSoft),
                LuxeNavRow(
                  icon: Icons.layers_outlined,
                  leading: _floorLeading(i),
                  title: _namedOr(floors[i], 'Verdieping'),
                  subtitle: _countLabel(_roomList(i).length, 'kamer', 'kamers'),
                  selectedTextMatchesIcon: true,
                  selected: _sel.kind == _FocusKind.floor && _sel.fi == i,
                  trailing: _rowTrash(
                    tooltip: tr(context, 'Verdieping verwijderen'),
                    onPressed: () => _deleteFloorAt(i),
                  ),
                  onTap: () => _selectFocus(_Focus.floor(i)),
                ),
                if (i == visible.last)
                  _plusUnderTrash(
                    tooltip: tr(context, 'Verdieping toevoegen'),
                    onPressed: _addFloor,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _floorStructureCard(int fi, {bool addFloor = false}) {
    final floor = _floors()[fi];
    final rooms = _roomList(fi);
    final floorSelected =
        _sel.kind == _FocusKind.buildings && _sel.fi == fi && _sel.ri < 0;
    return LuxeListCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LuxeNavRow(
            icon: Icons.layers_outlined,
            leading: _floorLeading(fi),
            title: _namedOr(floor, 'Verdieping'),
            subtitle: _countLabel(rooms.length, 'kamer', 'kamers'),
            selectedTextMatchesIcon: true,
            selected: floorSelected,
            trailing: _rowTrash(
              tooltip: tr(context, 'Verdieping verwijderen'),
              onPressed: () => _deleteFloorAt(fi),
            ),
            onTap: () => _selectFocus(_Focus.buildings(fi: fi)),
          ),
          if (floorSelected)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _BoundStrField(
                    'name',
                    floor,
                    () => setState(() {}),
                    labelOverride: 'Naam',
                  ),
                  const SizedBox(height: 12),
                  ScopeIconField(
                    kind: ScopeIconKind.floor,
                    value: floor['icon'] as String?,
                    onChanged: (v) {
                      if (v == null) {
                        floor.remove('icon');
                      } else {
                        floor['icon'] = v;
                      }
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
          if (rooms.isEmpty)
            _plusUnderTrash(
              tooltip: 'Kamer toevoegen',
              onPressed: () => _addRoom(fi),
            ),
          for (var ri = 0; ri < rooms.length; ri++) ...[
            Divider(height: 1, color: LuxeColors.lineSoft),
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: LuxeNavRow(
                icon: Icons.meeting_room_outlined,
                title: _namedOr(rooms[ri], 'Kamer'),
                selected: _sel.kind == _FocusKind.buildings &&
                    _sel.fi == fi &&
                    _sel.ri == ri,
                trailing: _rowTrash(
                  tooltip: tr(context, 'Kamer verwijderen'),
                  onPressed: () => _deleteRoomAt(fi, ri),
                ),
                onTap: () => _selectFocus(_Focus.buildings(fi: fi, ri: ri)),
              ),
            ),
            if (_sel.kind == _FocusKind.buildings &&
                _sel.fi == fi &&
                _sel.ri == ri)
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 0, 16, 12),
                child: _BoundStrField(
                  'name',
                  rooms[ri],
                  () => setState(() {}),
                  labelOverride: 'Naam',
                ),
              ),
            if (ri == rooms.length - 1)
              _plusUnderTrash(
                tooltip: 'Kamer toevoegen',
                onPressed: () => _addRoom(fi),
              ),
          ],
          if (addFloor)
            _plusUnderTrash(
              tooltip: tr(context, 'Verdieping toevoegen'),
              onPressed: _addFloor,
            ),
        ],
      ),
    );
  }

  Widget _systemTileIconRow(String key, {bool expanded = false}) {
    final icon = universalIconData(key);
    final glyph = iconWidgetForData(
          icon,
          size: 18,
          color: LuxeColors.ink,
        ) ??
        Icon(icon, size: 18, color: LuxeColors.ink);
    final label = Text(
      tr(context, universalIconLabel(key)),
      overflow: TextOverflow.ellipsis,
    );
    return Row(
      children: [
        glyph,
        const SizedBox(width: 8),
        if (expanded) Expanded(child: label) else Flexible(child: label),
      ],
    );
  }

  Widget _houseSystemTileCard(BuildContext context, int i) {
    final tiles = _houseSystemsList();
    final tile = tiles[i];
    final iconKeys = kUniversalIconMap.keys.toList()..sort();
    final title = _namedOr(tile, 'Systeemtegel');
    return LuxeListCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: LuxeSectionTitle(
              icon: Icons.dashboard_outlined,
              title: title,
              trailing: IconButton(
                tooltip: tr(context, 'Tegel verwijderen'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _deleteHouseSystemTile(i),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
            child: DropdownButtonFormField<String>(
              key: ValueKey('sys-icon-${tile['id']}'),
              initialValue: iconKeys.contains(tile['icon'])
                  ? tile['icon'] as String
                  : 'grid',
              isExpanded: true,
              decoration: luxeFilledDecoration(hint: 'Icoon'),
              selectedItemBuilder: (context) => [
                for (final key in iconKeys)
                  _systemTileIconRow(key, expanded: true),
              ],
              items: [
                for (final key in iconKeys)
                  DropdownMenuItem(
                    value: key,
                    child: _systemTileIconRow(key),
                  ),
              ],
              onChanged: (v) {
                if (v == null) return;
                tile['icon'] = v;
                setState(() {});
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
            child: _BoundStrField(
              'name',
              tile,
              () => setState(() {}),
              key: ValueKey('sys-name-${tile['id']}'),
              labelOverride: 'Naam',
            ),
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
            title: Text(tr(context, 'Eerst alarm uitzetten')),
            subtitle: const Text(
              'Bij openen met alarm aan: naar alarmscherm, deur opent '
              'pas na uitschakelen met code. Uit = direct openen.',
            ),
            value: tile['confirmWhenArmed'] == true ||
                (tile['confirmWhenArmed'] == null &&
                    looksLikeDoorReleaseName(tile['name']?.toString())),
            onChanged: (v) {
              tile['confirmWhenArmed'] = v;
              setState(() {});
            },
          ),
          for (final rawId in List<dynamic>.from(_tileDeviceIds(tile)))
            Builder(
              builder: (context) {
                final id = rawId.toString();
                final info = _catalogDevice(id);
                final deviceTitle = info?.name ?? id;
                final sub = info == null
                    ? 'Apparaat ontbreekt'
                    : [
                        _deviceTypeLabel(
                          info.type,
                          info.control == 'lutron'
                              ? DeviceBusCategory.lutron
                              : DeviceBusCategory.knx,
                        ),
                        info.where,
                      ].where((s) => s.isNotEmpty).join(' · ');
                return Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.only(left: 8, right: 0),
                    title: Text(deviceTitle),
                    subtitle: Text(sub),
                    trailing: IconButton(
                      tooltip: tr(context, 'Van tegel halen'),
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _tileDeviceIds(tile).remove(rawId);
                        setState(() {});
                      },
                    ),
                  ),
                );
              },
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: LuxeAddRow(
              label: tr(context, 'Apparaat toevoegen'),
              onTap: () => _pickDeviceForSystemTile(i),
            ),
          ),
        ],
      ),
    );
  }

  Widget _houseSystemsInstallerPanel(BuildContext context) {
    final tiles = _houseSystemsList();
    final visibleTiles = <int>[
      for (var i = 0; i < tiles.length; i++)
        if (_onActiveBuilding(tiles[i])) i,
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        LuxeListCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 8, 4),
                child: LuxeSectionTitle(
                  icon: Icons.dashboard_outlined,
                  title: 'Custom systeemtegels',
                  trailing: LuxeInfoIconButton(
                    title: 'Custom systeemtegels',
                    body:
                        'Deze tegels komen onder Systemen op het startscherm. '
                        'Elke tegel hieronder is apart. Voeg met + apparaten toe '
                        '(ook universeel, ook uit een kamer). '
                        'Het apparaat blijft op de oude plek staan. '
                        'Tegelnaam met “deur/door/poort” (of een universeel '
                        'paneel) stuurt bij alarm naar het alarmscherm; de '
                        'deur opent pas na uitschakelen. Zet “Eerst alarm '
                        'uitzetten” uit om direct te openen.',
                  ),
                ),
              ),
              if (visibleTiles.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                  child: Text(
                    _activeVizBuildingId == null
                        ? 'Nog geen extra tegel. Vaste tegels (verlichting, ventilatie, …) '
                            'verschijnen vanzelf als er apparaten van dat type zijn.'
                        : 'Nog geen tegel in dit gebouw.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                )
              else
                const SizedBox(height: 8),
            ],
          ),
        ),
        for (final i in visibleTiles) ...[
          const SizedBox(height: 12),
          _houseSystemTileCard(context, i),
        ],
        const SizedBox(height: 12),
        LuxeListCard(
          padding: EdgeInsets.zero,
          child: LuxeAddRow(
            label: 'Tegel toevoegen',
            onTap: _addHouseSystemTile,
          ),
        ),
      ],
    );
  }

  Widget _globalDevicesInstallerPanel(BuildContext context) {
    final list = _globalDeviceList();
    final visible = <int>[
      for (var i = 0; i < list.length; i++)
        if (_onActiveBuilding(list[i])) i,
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        LuxeListCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 8, 4),
                child: LuxeSectionTitle(
                  icon: Icons.devices_other_outlined,
                  title: 'Algemene devices',
                  trailing: LuxeInfoIconButton(
                    title: 'Algemene devices',
                    body:
                        'Apparaten zonder kamer. Kies per apparaat de systeemtegel.',
                  ),
                ),
              ),
              if (visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                  child: Text(
                    _activeVizBuildingId == null
                        ? 'Nog geen algemeen apparaat'
                        : 'Nog geen apparaat in dit gebouw.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              for (final i in visible) ...[
                if (i != visible.first)
                  Divider(height: 1, color: LuxeColors.lineSoft),
                LuxeNavRow(
                  icon: Icons.devices_other_outlined,
                  title: _namedOr(list[i], 'Apparaat'),
                  subtitle: _globalDeviceSubtitle(list[i]),
                  selected:
                      _sel.kind == _FocusKind.globalDevice && _sel.di == i,
                  trailing: _rowTrash(
                    tooltip: tr(context, 'Apparaat verwijderen'),
                    onPressed: () => _deleteGlobalDeviceAt(i),
                  ),
                  onSecondaryTap: (pos) => _showDeviceClipboardMenu(
                    pos,
                    device: list[i],
                    onPaste: () => _pasteDeviceIntoList(
                      list,
                      afterIndex: i,
                      onPasted: (n) => _selectFocus(_Focus.globalDevice(n)),
                    ),
                  ),
                  onTap: () => _selectFocus(_Focus.globalDevice(i)),
                ),
              ],
              if (visible.isNotEmpty)
                Divider(height: 1, color: LuxeColors.lineSoft),
              LuxeAddRow(
                label: 'Toevoegen',
                onTap: () async {
                  final pick = await showPickGeneralDeviceTypeSheet(context);
                  if (!context.mounted) return;
                  if (pick != null) _addGlobalDevice(pick);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _globalDeviceSubtitle(Map<String, dynamic> d) {
    final type = _deviceRowSubtitle(d);
    final sid = (d['systemId'] as String?)?.trim();
    if (sid == null || sid.isEmpty) return type;
    for (final s in kHouseSystems) {
      if (s.slug == sid) {
        return '$type · ${displaySystemName(context, s.name, slug: s.slug)}';
      }
    }
    for (final t in _houseSystemsList()) {
      if (t['id'] == sid) {
        final n = (t['name'] as String?)?.trim();
        final label = n == null || n.isEmpty ? sid : n;
        return '$type · ${displaySystemName(context, label, slug: sid)}';
      }
    }
    return type;
  }

  Widget _roomDevicesCard(int fi, int ri) {
    final devices = _deviceList(fi, ri);
    return LuxeListCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: LuxeSectionTitle(
              icon: Icons.tune_outlined,
              title: 'Apparaten',
              trailing: _roomPasteButton(fi, ri),
            ),
          ),
          if (devices.isEmpty) _emptyRoomDeviceActions(fi, ri),
          for (var di = 0; di < devices.length; di++) ...[
            if (di > 0) Divider(height: 1, color: LuxeColors.lineSoft),
            _deviceDragRow(
              fi: fi,
              ri: ri,
              di: di,
              device: devices[di],
              rounded: false,
              selected: _sel.kind == _FocusKind.device &&
                  _sel.fi == fi &&
                  _sel.ri == ri &&
                  _sel.di == di,
            ),
            if (di == devices.length - 1)
              _plusUnderTrash(
                tooltip: tr(context, 'Apparaat toevoegen'),
                onPressed: () => _addDeviceFromPicker(fi, ri),
              ),
          ],
        ],
      ),
    );
  }

  Widget _floorNameCard() {
    final floor = _floors()[_sel.fi];
    return LuxeListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LuxeSectionTitle(
            icon: Icons.layers_outlined,
            title: 'Verdieping',
            trailing: LuxeInfoIconButton(
              title: 'Verdieping',
              body:
                  'Naam en icoon zoals op de balk. De lange streep is de begane grond; kelder zit eronder, de verdiepingen erboven.',
            ),
          ),
          _BoundStrField(
            'name',
            floor,
            () => setState(() {}),
            labelOverride: 'Naam',
          ),
          const SizedBox(height: 12),
          ScopeIconField(
            kind: ScopeIconKind.floor,
            value: floor['icon'] as String?,
            onChanged: (v) {
              if (v == null) {
                floor.remove('icon');
              } else {
                floor['icon'] = v;
              }
              setState(() {});
            },
          ),
        ],
      ),
    );
  }

  Widget _roomFieldsCard() {
    final fi = _sel.fi;
    final ri = _sel.ri;
    final room = _roomList(fi)[ri];
    return LuxeListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LuxeSectionTitle(
            icon: Icons.meeting_room_outlined,
            title: 'Kamer',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _roomPasteButton(fi, ri),
                const LuxeInfoIconButton(
                  title: 'Kamer',
                  body: 'Naam zoals in de app.',
                ),
              ],
            ),
          ),
          _BoundStrField(
            'name',
            room,
            () => setState(() {}),
            labelOverride: 'Naam',
          ),
        ],
      ),
    );
  }

  Widget _floorInstallerPanel(BuildContext context) {
    final fi = _sel.fi;
    final rooms = _roomList(fi);
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        _floorsPathCard(),
        _floorNameCard(),
        LuxeListCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 14, 4),
                child: LuxeSectionTitle(
                  icon: Icons.meeting_room_outlined,
                  title: 'Kamers',
                ),
              ),
              if (rooms.isEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                  child: Text(
                    'Nog geen kamer',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                _plusUnderTrash(
                  tooltip: 'Kamer toevoegen',
                  onPressed: () => _addRoom(fi),
                ),
              ],
              for (var ri = 0; ri < rooms.length; ri++) ...[
                if (ri > 0) Divider(height: 1, color: LuxeColors.lineSoft),
                _roomDropRow(
                  fi: fi,
                  ri: ri,
                  rounded: false,
                  selected: _sel.kind == _FocusKind.room &&
                      _sel.fi == fi &&
                      _sel.ri == ri,
                ),
                if (ri == rooms.length - 1)
                  _plusUnderTrash(
                    tooltip: 'Kamer toevoegen',
                    onPressed: () => _addRoom(fi),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _roomInstallerPanel(BuildContext context) {
    final fi = _sel.fi;
    final ri = _sel.ri;
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        _floorsPathCard(),
        _roomFieldsCard(),
        _roomDevicesCard(fi, ri),
      ],
    );
  }

  Widget _buildingSettingsCard() {
    final building = _activeBuildingMap();
    if (building == null) {
      return const LuxeListCard(
        child: Text(
          'Nog geen gebouw.',
        ),
      );
    }
    return LuxeListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LuxeSectionTitle(
            icon: Icons.home_work_outlined,
            title: 'Gebouw',
            trailing: LuxeInfoIconButton(
              title: 'Gebouw',
              body: 'Naam en icoon zoals op de balk in de app.',
            ),
          ),
          _BoundStrField('name', building, () => setState(() {}),
              labelOverride: 'Naam'),
          const SizedBox(height: 12),
          ScopeIconField(
            kind: ScopeIconKind.building,
            value: building['icon'] as String?,
            onChanged: (v) {
              if (v == null) {
                building.remove('icon');
              } else {
                building['icon'] = v;
              }
              setState(() {});
            },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _confirmDeleteActiveBuilding,
              icon: Icon(Icons.delete_outline, color: LuxeColors.danger),
              label: Text(
                tr(context, 'Gebouw verwijderen'),
                style: TextStyle(color: LuxeColors.danger),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _houseBackupPanel(BuildContext context) {
    final busy = _backupBusy;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(tr(context, 'Backup'), style: Theme.of(context).textTheme.titleLarge),
        if (busy) ...[
          const SizedBox(height: 16),
          const LinearProgressIndicator(),
        ],
        const SizedBox(height: 12),
        Text(
          tr(
            context,
            'Sla eerst alle wijzigingen op. De backup is versleuteld met een '
            'wachtwoord (AES-256) — zonder dat wachtwoord is het bestand onbruikbaar. '
            'Bewaar het wachtwoord apart van het bestand.',
          ),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: LuxeColors.inkSoft,
                height: 1.35,
              ),
        ),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: busy ? null : _downloadHouseBackup,
            icon: const Icon(Icons.lock_outline, size: 18),
            label: Text(tr(context, 'Versleutelde backup downloaden')),
          ),
        ),
        const SizedBox(height: 36),
        Text(tr(context, 'Backup inladen'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        Text(
          tr(
            context,
            'Zet een eerder opgeslagen configuratie terug. Bij een '
            'versleutelde backup vraagt de app om het wachtwoord. Oude '
            'onversleutelde .json-backups blijven werken.',
          ),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: LuxeColors.inkSoft,
                height: 1.35,
              ),
        ),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: busy ? null : _pickHouseRestore,
            icon: const Icon(Icons.upload_file_outlined, size: 18),
            label: Text(tr(context, 'Backup inladen')),
          ),
        ),
        const SizedBox(height: 36),
        Text(
          tr(context, 'Fabrieksinstellingen'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        Text(
          tr(
            context,
            'Wist kamers, apparaten, camera\'s, koppelingen, alarmconfig '
            '(incl. IP), catalogus én alle gebruikersaccounts. Daarna geldt '
            'weer admin / admin; u wordt uitgelogd en moet opnieuw inloggen '
            '(en het wachtwoord wijzigen).',
          ),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: LuxeColors.inkSoft,
                height: 1.35,
              ),
        ),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: busy ? null : _confirmFactoryReset,
            style: OutlinedButton.styleFrom(
              foregroundColor: LuxeColors.danger,
              side: BorderSide(
                color: LuxeColors.danger.withValues(alpha: 0.7),
              ),
            ),
            icon: const Icon(Icons.restart_alt, size: 18),
            label: Text(tr(context, 'Terug naar fabrieksinstellingen')),
          ),
        ),
      ],
    );
  }

  Future<bool> _confirmReplace(
    String title,
    String message,
    String confirm, {
    bool destructive = false,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, title)),
        content: Text(tr(ctx, message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr(ctx, 'Annuleren')),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: LuxeColors.danger,
                    foregroundColor: Colors.white,
                  )
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(ctx, confirm)),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _reloadReplacedHouse(String done) async {
    ref.invalidate(configProvider);
    setState(() => _sel = const _Focus.backup());
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(done)),
    );
  }

  /// Vraagt backup-wachtwoord. [confirm] = twee velden bij aanmaken.
  Future<String?> _askBackupPassword({required bool confirm}) async {
    final first = TextEditingController();
    final second = TextEditingController();
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(confirm ? 'Backup-wachtwoord' : 'Wachtwoord backup'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                confirm
                    ? 'Kies een sterk wachtwoord (min. 8 tekens). Zonder dit '
                        'wachtwoord kunt u de backup niet terugzetten.'
                    : 'Voer het wachtwoord van deze versleutelde backup in.',
                style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                      color: LuxeColors.inkSoft,
                      height: 1.35,
                    ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: first,
                obscureText: true,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Wachtwoord',
                ),
                onSubmitted: (_) {
                  if (!confirm) Navigator.pop(ctx, true);
                },
              ),
              if (confirm) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: second,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Herhaal wachtwoord',
                  ),
                  onSubmitted: (_) => Navigator.pop(ctx, true),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr(context, 'Annuleren')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(confirm ? 'Versleutelen' : 'Doorgaan'),
            ),
          ],
        ),
      );
      if (ok != true) return null;
      final a = first.text;
      if (a.length < 8) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(tr(context, 'Wachtwoord moet minstens 8 tekens zijn.')),
            ),
          );
        }
        return null;
      }
      if (confirm && a != second.text) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Wachtwoorden komen niet overeen.')),
          );
        }
        return null;
      }
      return a;
    } finally {
      first.dispose();
      second.dispose();
    }
  }

  Future<void> _downloadHouseBackup() async {
    final token = _currentToken();
    if (token == null) return;
    final password = await _askBackupPassword(confirm: true);
    if (password == null || !mounted) return;
    setState(() => _backupBusy = true);
    try {
      final bytes =
          await fetchInstallerHouseBackup(token, password: password);
      final day = DateTime.now().toIso8601String().substring(0, 10);
      final saved = await FilePicker.saveFile(
        fileName: 'house-$day.archie-bak.json',
        bytes: bytes,
        mimeType: 'application/json',
      );
      if (!mounted || saved == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Versleutelde backup opgeslagen.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'.replaceFirst('Bad state: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _pickHouseRestore() async {
    final token = _currentToken();
    if (token == null) return;
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (picked == null || !mounted) return;
    Uint8List bytes;
    try {
      bytes = await picked.readAsBytes();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Kon het bestand niet lezen.')),
      );
      return;
    }
    Map<String, dynamic> house;
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) throw const FormatException('geen object');
      house = decoded.map((k, v) => MapEntry(k.toString(), v));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Dit is geen huisbestand.')),
      );
      return;
    }
    final encrypted = isEncryptedHouseBackupMap(house);
    String? password;
    if (encrypted) {
      password = await _askBackupPassword(confirm: false);
      if (password == null || !mounted) return;
    }
    if (!mounted) return;
    final name = picked.name.trim().isEmpty ? 'dit bestand' : picked.name.trim();
    final ok = await _confirmReplace(
      'Backup inladen',
      'Weet u het zeker? De huidige configuratie wordt vervangen door $name. '
      'De inlogcodes uit dat bestand gaan gelden. '
      'Niet-opgeslagen wijzigingen in dit scherm gaan verloren.',
      'Inladen',
    );
    if (!ok || !mounted) return;
    setState(() => _backupBusy = true);
    try {
      await restoreInstallerHouse(token, house, password: password);
      if (!mounted) return;
      await _reloadReplacedHouse('Backup ingeladen.');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'.replaceFirst('Bad state: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _confirmFactoryReset() async {
    final token = _currentToken();
    if (token == null) return;
    final ok = await _confirmReplace(
      'Terug naar fabrieksinstellingen',
      'Weet u het zeker? Alle kamers, apparaten, camera\'s, koppelingen, '
      'alarmconfig (incl. IP/zones), catalogus én gebruikersaccounts worden '
      'gewist. Inloggen wordt weer admin / admin. U wordt daarna uitgelogd. '
      'Niet-opgeslagen wijzigingen gaan verloren. Download eerst een backup '
      'als u dit huis wilt bewaren.',
      'Wissen',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _backupBusy = true);
    try {
      await factoryResetInstallerHouse(token);
      if (!mounted) return;
      // Lokale Satel-cache (partities/IP-fallback) mag niet blijven hangen.
      final sp = await SharedPreferences.getInstance();
      await sp.remove('satel_partitions_v1');
      // Sessies zijn server-side ingetrokken; lokale tokens wissen.
      await ref.read(authProvider.notifier).logout();
      await ref.read(installerAuthProvider.notifier).logout();
      if (!mounted) return;
      context.go('/login');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'.replaceFirst('Bad state: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Widget _buildDetail(BuildContext context) {
    switch (_sel.kind) {
      case _FocusKind.project:
        return _ProjectForm(
          project: _ensureProject(),
          onChanged: () => setState(() {}),
          showAdminRestart: widget.useCustomerSession,
        );
      case _FocusKind.knx:
        return _KnxInstallerSection(
          knx: _ensureKnx(),
          sceneLearn: _ensureSceneLearn(),
          rooms: _sceneLearnRooms(),
          onChanged: () => setState(() {}),
          onImport: _importKnx,
          getToken: () async {
            if (widget.useCustomerSession) {
              return ref.read(authProvider).token;
            }
            return ref.read(installerAuthProvider).token;
          },
        );
      case _FocusKind.lutron:
        return _LutronInstallerSection(
          lutron: _ensureLutron(),
          house: _house!,
          onChanged: () => setState(() {}),
          getToken: () async {
            if (widget.useCustomerSession) {
              return ref.read(authProvider).token;
            }
            return ref.read(installerAuthProvider).token;
          },
        );
      case _FocusKind.cameras:
        return _camerasInstallerPanel(context);
      case _FocusKind.cameraDetail:
        return _DeviceForm(
          device: _cameras()[_sel.ci!],
          house: _house!,
          onChanged: () => setState(() {}),
          onCopy: () => _copyDevice(_cameras()[_sel.ci!]),
          onPaste: () => _pasteDeviceIntoList(
            _cameras(),
            afterIndex: _sel.ci,
            onPasted: (i) => _selectFocus(_Focus.cameraDetail(i)),
          ),
          getInstallerToken: () async {
            if (widget.useCustomerSession) {
              return ref.read(authProvider).token;
            }
            return ref.read(installerAuthProvider).token;
          },
          onDelete: () => _deleteCameraAt(_sel.ci!),
          leading: [
            _looseDeviceBuildingCard(_cameras()[_sel.ci!]),
          ],
        );
      case _FocusKind.audio:
        return _audioInstallerPanel(context);
      case _FocusKind.intercoms:
        return _intercomsInstallerPanel(context);
      case _FocusKind.intercomDetail:
        return _DeviceForm(
          device: _intercoms()[_sel.ci!],
          house: _house!,
          onChanged: () => setState(() {}),
          onCopy: () => _copyDevice(_intercoms()[_sel.ci!]),
          onPaste: () => _pasteDeviceIntoList(
            _intercoms(),
            afterIndex: _sel.ci,
            onPasted: (i) => _selectFocus(_Focus.intercomDetail(i)),
          ),
          getInstallerToken: () async {
            if (widget.useCustomerSession) {
              return ref.read(authProvider).token;
            }
            return ref.read(installerAuthProvider).token;
          },
          leading: [
            _looseDeviceBuildingCard(_intercoms()[_sel.ci!]),
          ],
        );
      case _FocusKind.users:
        return _usersPanel(context);
      case _FocusKind.user:
        return _userEditorPanel(context);
      case _FocusKind.backup:
        return _houseBackupPanel(context);
      case _FocusKind.logs:
        return _LogsInstallerPanel(
          logs: _logsList(),
          uuid: _uuid,
          onChanged: () => setState(() {}),
        );
      case _FocusKind.satel:
        return _SatelInstallerPanel(
          house: _house,
          onEnabledChanged: _syncHouseSatelEnabled,
          onPartitionsSaved: _syncHouseSatelPartitions,
        );
      case _FocusKind.knxAlarm:
        final house = _house;
        if (house == null) return const SizedBox.shrink();
        return KnxAlarmInstaller(
          house: house,
          onChanged: () {
            final alarm = house['knxAlarm'];
            final knxOn = alarm is Map && alarm['enabled'] == true;
            final satelOn = ref.read(satelEnabledProvider).value ?? false;
            if (knxOn && satelOn) {
              _syncHouseSatelEnabled(false);
              ref.read(satelEnabledProvider.notifier).setEnabled(false);
            }
            setState(() {});
          },
        );
      case _FocusKind.energy:
        return EnergyInstallerSection(
          energy: _ensureEnergy(),
          onChanged: () => setState(() {}),
        );
      case _FocusKind.logics:
        return LogicInstallerSection(
          house: _house!,
          onChanged: () => setState(() {}),
        );
      case _FocusKind.floors:
        return _floorsInstallerPanel(context);
      case _FocusKind.buildings:
        return _buildingStructurePanel(context);
      case _FocusKind.floor:
        return _floorInstallerPanel(context);
      case _FocusKind.room:
        return _roomInstallerPanel(context);
      case _FocusKind.houseSystems:
        return _houseSystemsInstallerPanel(context);
      case _FocusKind.globalDevices:
        return _globalDevicesInstallerPanel(context);
      case _FocusKind.device:
        final device = _deviceList(_sel.fi, _sel.ri)[_sel.di];
        return _DeviceForm(
          device: device,
          house: _house!,
          headerActions: _deviceMoveHandle(
            _DeviceDrag(
              fi: _sel.fi,
              ri: _sel.ri,
              di: _sel.di,
              id: '${device['id'] ?? ''}',
            ),
            _namedOr(device, 'Apparaat'),
          ),
          onChanged: () => setState(() {}),
          onCopy: () => _copyDevice(_deviceList(_sel.fi, _sel.ri)[_sel.di]),
          onPaste: () => _pasteDeviceIntoList(
            _deviceList(_sel.fi, _sel.ri),
            afterIndex: _sel.di,
            onPasted: (i) => _selectFocus(_Focus.device(_sel.fi, _sel.ri, i)),
          ),
          getInstallerToken: () async {
            if (widget.useCustomerSession) {
              return ref.read(authProvider).token;
            }
            return ref.read(installerAuthProvider).token;
          },
          leading: [
            _floorsPathCard(),
          ],
        );
      case _FocusKind.globalDevice:
        return _DeviceForm(
          device: _globalDeviceList()[_sel.di],
          house: _house!,
          onChanged: () => setState(() {}),
          onCopy: () => _copyDevice(_globalDeviceList()[_sel.di]),
          onPaste: () => _pasteDeviceIntoList(
            _globalDeviceList(),
            afterIndex: _sel.di,
            onPasted: (i) => _selectFocus(_Focus.globalDevice(i)),
          ),
          getInstallerToken: () async {
            if (widget.useCustomerSession) {
              return ref.read(authProvider).token;
            }
            return ref.read(installerAuthProvider).token;
          },
          showSystemTile: true,
        );
    }
  }

  List<Map<String, dynamic>> _buildingsList() {
    final h = _house;
    if (h == null) return const [];
    final raw = h['buildings'];
    if (raw is! List) return const [];
    return raw.cast<Map<String, dynamic>>();
  }

  List<Map<String, dynamic>> _ensureBuildings() {
    final h = _house;
    if (h == null) return [];
    if (h['buildings'] is! List) {
      h['buildings'] = <Map<String, dynamic>>[];
    }
    return (h['buildings'] as List).cast<Map<String, dynamic>>();
  }

  List<Map<String, dynamic>> _buildingsSorted() {
    final list = [..._buildingsList()];
    list.sort((a, b) =>
        ((a['order'] as int?) ?? 0).compareTo((b['order'] as int?) ?? 0));
    return list;
  }

  String? get _activeVizBuildingId {
    final buildings = _buildingsSorted();
    if (buildings.isEmpty) return null;
    final id = _vizBuildingId;
    if (id != null && id.isNotEmpty) {
      for (final b in buildings) {
        if (b['id'] == id) return id;
      }
    }
    for (final b in buildings) {
      final candidate = b['id'];
      if (candidate is String && candidate.isNotEmpty) return candidate;
    }
    return null;
  }

  Map<String, dynamic>? _activeBuildingMap() {
    final id = _activeVizBuildingId;
    if (id == null) return null;
    for (final b in _buildingsSorted()) {
      if (b['id'] == id) return b;
    }
    return null;
  }

  /// Leeg of onbekend gebouw hoort bij het eerste gebouw.
  bool _onActiveBuilding(Map<String, dynamic> entity) {
    final scope = _activeVizBuildingId;
    if (scope == null) return true;
    final buildings = _buildingsSorted();
    final ids = <String>{
      for (final b in buildings)
        if (b['id'] is String && (b['id'] as String).isNotEmpty)
          b['id'] as String,
    };
    final raw = (entity['buildingId'] as String?)?.trim() ?? '';
    if (raw.isNotEmpty && ids.contains(raw)) return raw == scope;
    return buildings.isNotEmpty && buildings.first['id'] == scope;
  }

  String _emptyFloorLabel() => _activeVizBuildingId == null
      ? 'Nog geen verdieping'
      : 'Nog geen verdieping in dit gebouw.';

  void _addBuilding() {
    final list = _ensureBuildings();
    final id = 'bld-${_uuid.v4()}';
    list.add({
      'id': id,
      'name': 'Nieuw gebouw',
      'order': list.length,
      'icon': 'house',
    });
    _vizBuildingId = id;
    _vizMenuEpoch++;
    _clampVizFocus();
    _selectFocus(const _Focus.buildings());
  }

  Future<void> _confirmDeleteActiveBuilding() async {
    final building = _activeBuildingMap();
    if (building == null || !mounted) return;
    final id = building['id'] as String? ?? '';
    if (id.isEmpty) return;
    final name = _namedOr(building, 'dit gebouw');
    final ok = await _confirmReplace(
      'Gebouw verwijderen',
      '$name verdwijnt uit de lijst. Verdiepingen, tegels en apparaten blijven staan.',
      'Verwijderen',
      destructive: true,
    );
    if (!ok || !mounted) return;
    _deleteBuildingId(id);
  }

  void _deleteBuildingAt(int index) {
    final list = _buildingsList();
    if (index < 0 || index >= list.length) return;
    final id = list[index]['id'];
    list.removeAt(index);
    if (id is String && id.isNotEmpty) {
      _stripBuildingId(id);
      if (_vizBuildingId == id) _vizBuildingId = null;
    }
    _clampVizFocus();
    setState(() => _vizMenuEpoch++);
  }

  void _deleteBuildingId(String id) {
    final index = _buildingsList().indexWhere((b) => b['id'] == id);
    if (index < 0) return;
    _deleteBuildingAt(index);
  }

  void _stripBuildingId(String id) {
    void walk(Object? node) {
      if (node is Map) {
        if (node['buildingId'] == id) node.remove('buildingId');
        for (final v in node.values) {
          walk(v);
        }
      } else if (node is List) {
        for (final v in node) {
          walk(v);
        }
      }
    }

    final h = _house;
    if (h == null) return;
    for (final key in const [
      'floors',
      'devices',
      'cameras',
      'intercoms',
      'houseSystems',
      'scenes',
    ]) {
      walk(h[key]);
    }
  }

  Widget _buildingDropdown(
    Map<String, dynamic> target, {
    required String emptyLabel,
    bool allowEmpty = true,
  }) {
    final buildings = _buildingsSorted();
    if (buildings.isEmpty) return const SizedBox.shrink();
    final ids = <String>[
      for (final b in buildings)
        if ((b['id'] as String?)?.isNotEmpty == true) b['id'] as String,
    ];
    if (ids.isEmpty) return const SizedBox.shrink();
    final current = target['buildingId'] as String?;
    var value = current != null && ids.contains(current) ? current : '';
    if (!allowEmpty && !ids.contains(value)) {
      value = ids.first;
      target['buildingId'] = value;
    }
    return DropdownButtonFormField<String>(
      key: ValueKey('bld-${target['id']}-$value-${ids.join(',')}'),
      initialValue: value,
      isExpanded: true,
      decoration: luxeFilledDecoration(hint: 'Gebouw'),
      items: [
        if (allowEmpty) DropdownMenuItem(value: '', child: Text(emptyLabel)),
        for (final b in buildings)
          if ((b['id'] as String?)?.isNotEmpty == true)
            DropdownMenuItem(
              value: b['id'] as String,
              child: Text(_namedOr(b, 'Gebouw')),
            ),
      ],
      onChanged: (v) {
        if (v == null || (v.isEmpty && allowEmpty)) {
          target.remove('buildingId');
        } else if (v.isNotEmpty) {
          target['buildingId'] = v;
        }
        setState(() {});
      },
    );
  }

  Widget _looseDeviceBuildingCard(Map<String, dynamic> device) {
    if (_buildingsList().isEmpty) return const SizedBox.shrink();
    return LuxeListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LuxeSectionTitle(
            icon: Icons.apartment_outlined,
            title: 'Gebouw',
            trailing: LuxeInfoIconButton(
              title: 'Gebouw',
              body:
                  'Camera\'s en intercoms horen bij het gekozen gebouw. '
                  'Leeg = het eerste gebouw.',
            ),
          ),
          _buildingDropdown(
            device,
            emptyLabel: 'Eerste gebouw (standaard)',
          ),
        ],
      ),
    );
  }

  bool _knxAlarmEnabled() {
    final alarm = _house?['knxAlarm'];
    return alarm is Map && alarm['enabled'] == true;
  }

  bool _userHasAlarmCode(Map<String, dynamic> user) {
    if (user['alarmPinSet'] == true) return true;
    final pin = user['alarmPin'];
    return pin is String && pin.isNotEmpty;
  }

  Widget _usersPanel(BuildContext context) {
    final list = _users();
    final knxAlarm = _knxAlarmEnabled();
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr(
                    context,
                    'Nieuwe gebruikers: vul een inlogcode in en kies Opslaan. '
                    'Bestaande: laat de inlogcode leeg om hem te houden.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: LuxeColors.inkSoft,
                      ),
                ),
              ),
              LuxeInfoIconButton(
                title: 'KNX-alarmcode',
                body: knxAlarm
                    ? 'KNX-alarm is vrijgegeven. De alarmcode stel je per '
                        'gebruiker in.'
                    : 'Een KNX-alarmcode instellen is mogelijk zodra '
                        'KNX-alarm is vrijgegeven.',
              ),
            ],
          ),
        ),
        LuxeListCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                  child: Text(
                    tr(context, 'Nog geen gebruikers'),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              for (var i = 0; i < list.length; i++) ...[
                if (i > 0) Divider(height: 1, color: LuxeColors.lineSoft),
                LuxeNavRow(
                  icon: isInstallerRole(list[i]['role'] as String?)
                      ? Icons.construction_outlined
                      : isSuperUserRole(list[i]['role'] as String?)
                          ? Icons.admin_panel_settings_outlined
                          : Icons.person_outline,
                  title: () {
                    final name = (list[i]['displayName'] as String?)?.trim();
                    final username = list[i]['username'] as String? ?? '';
                    if (name != null && name.isNotEmpty) return name;
                    return username.isEmpty ? 'Nieuwe gebruiker' : username;
                  }(),
                  subtitle: [
                    if ((list[i]['username'] as String?)?.isNotEmpty == true)
                      list[i]['username'],
                    roleLabel(list[i]['role'] as String?),
                    if (knxAlarm && _userHasAlarmCode(list[i])) 'Alarmcode',
                  ].join(' · '),
                  selected: _sel.kind == _FocusKind.user && _sel.fi == i,
                  trailing: LuxeOnOffSwitch(
                    value: list[i]['enabled'] != false,
                    onChanged: (v) {
                      list[i]['enabled'] = v;
                      setState(() {});
                    },
                  ),
                  onTap: () => _selectFocus(_Focus.user(i)),
                ),
              ],
              if (list.isNotEmpty)
                Divider(height: 1, color: LuxeColors.lineSoft),
              LuxeAddRow(
                label: tr(context, 'Gebruiker toevoegen'),
                onTap: _addUser,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _userEditorPanel(BuildContext context) {
    final list = _users();
    final i = _sel.fi;
    if (i < 0 || i >= list.length) {
      return Center(child: Text(tr(context, 'Selecteer een gebruiker.')));
    }
    return _InstallerUserForm(
      key: ValueKey(list[i]['id']),
      house: _house!,
      user: list[i],
      floors: aclFloorsFromHouseMaps(_floors()),
      extras: AclHouseExtras.fromHouseMap(_house!),
      onChanged: () => setState(() {}),
      onDelete: () {
        unbindSipFromUser(_house!, list[i]);
        list.removeAt(i);
        setState(() => _sel = const _Focus.users());
      },
    );
  }
}

class _InstallerUserForm extends StatefulWidget {
  const _InstallerUserForm({
    super.key,
    required this.house,
    required this.user,
    required this.floors,
    required this.extras,
    required this.onChanged,
    required this.onDelete,
  });

  final Map<String, dynamic> house;
  final Map<String, dynamic> user;
  final List<AclNavFloor> floors;
  final AclHouseExtras extras;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  @override
  State<_InstallerUserForm> createState() => _InstallerUserFormState();
}

class _InstallerUserFormState extends State<_InstallerUserForm> {
  late TextEditingController _password;
  late TextEditingController _alarmPin;

  @override
  void initState() {
    super.initState();
    _password = TextEditingController();
    _alarmPin = TextEditingController();
    final r = normalizeRole(widget.user['role'] as String?);
    widget.user['role'] = switch (r) {
      AppRole.installer => 'installer',
      AppRole.superuser => 'superuser',
      AppRole.user => 'user',
    };
    if (widget.user['enabled'] == null) widget.user['enabled'] = true;
  }

  @override
  void dispose() {
    _password.dispose();
    _alarmPin.dispose();
    super.dispose();
  }

  Map<String, dynamic> _ensureAccess() {
    final a = widget.user['access'];
    if (a is Map<String, dynamic>) return a;
    final m = <String, dynamic>{
      'floors': '*',
      'rooms': '*',
      'functions': '*',
      'devices': '*',
      'scenes': '*',
      'editScenes': true,
    };
    widget.user['access'] = m;
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    _ensureAccess();
    final roleRaw = u['role'] as String? ?? 'user';
    final role = normalizeRole(roleRaw);
    final roleValue = switch (role) {
      AppRole.installer => 'installer',
      AppRole.superuser => 'superuser',
      AppRole.user => 'user',
    };
    final alarm = widget.house['knxAlarm'];
    final knxAlarm = alarm is Map && alarm['enabled'] == true;
    final voipOn = ensureVoipMap(widget.house)['enabled'] == true;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(tr(context, 'Gebruiker'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 16),
        _BoundStrField('id', u, widget.onChanged),
        _BoundStrField(
          'username',
          u,
          widget.onChanged,
          labelOverride: 'Inlognaam',
          hintText: 'Uniek, waarmee deze persoon inlogt',
        ),
        _BoundStrField(
          'displayName',
          u,
          widget.onChanged,
          labelOverride: 'Weergavenaam',
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const LuxeFieldLabel('Rol'),
              DropdownButtonFormField<String>(
                initialValue: roleValue,
                decoration: luxeFilledDecoration(),
                items: [
                  DropdownMenuItem(
                    value: 'installer',
                    child: Text(tr(context, 'Installer')),
                  ),
                  DropdownMenuItem(
                    value: 'superuser',
                    child: Text(tr(context, 'Super user')),
                  ),
                  DropdownMenuItem(
                    value: 'user',
                    child: Text(tr(context, 'Gebruiker')),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) {
                    u['role'] = v;
                    widget.onChanged();
                    setState(() {});
                  }
                },
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LuxeFieldLabel(
                u['_new'] == true
                    ? 'Inlogcode'
                    : 'Nieuwe inlogcode (leeg = ongewijzigd)',
              ),
              TextField(
                controller: _password,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: luxeFilledDecoration(
                  hint: u['_new'] == true
                      ? tr(context, 'Minstens 8 tekens')
                      : '••••••••',
                  helper: u['_new'] == true
                      ? 'Verplicht bij een nieuw account.'
                      : 'Ingesteld. Nieuw invullen overschrijft de huidige code.',
                ),
                onChanged: (s) {
                  if (s.isEmpty) {
                    u.remove('password');
                  } else {
                    u['password'] = s;
                  }
                  widget.onChanged();
                },
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: LuxeLockedBlur(
            locked: !knxAlarm,
            reason: 'Instelbaar zodra KNX-alarm is vrijgegeven.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LuxeFieldLabel(
                  u['alarmPinSet'] == true
                      ? 'Alarmcode (leeg = ongewijzigd)'
                      : 'Alarmcode',
                ),
                TextField(
                  controller: _alarmPin,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(8),
                  ],
                  decoration: luxeFilledDecoration(
                    hint: u['alarmPinSet'] == true ? '••••••••' : null,
                    helper: u['alarmPinSet'] == true
                        ? 'Ingesteld. Leeg laten houdt de huidige code.'
                        : '4 tot 8 cijfers. Alleen voor het KNX-alarm.',
                  ),
                  onChanged: (s) {
                    if (s.isEmpty) {
                      u.remove('alarmPin');
                    } else {
                      u['alarmPin'] = s;
                    }
                    widget.onChanged();
                  },
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LuxeLockedBlur(
                locked: !voipOn,
                reason: 'Instelbaar zodra deurbel-oproepen aan staan bij Intercom.',
                child: LuxeSwitchRow(
                  title: 'Ontvangt deurbel-oproepen',
                  beforeSwitch: const LuxeInfoIconButton(
                    title: 'Deurbel-oproepen',
                    body:
                        'Automatisch gekoppeld aan het toestel van deze gebruiker. '
                        'Dit account gaat over als het in een belgroep staat. '
                        'Nummer en wachtwoord worden automatisch aangemaakt — '
                        'niet nodig op het toestel in te vullen.',
                  ),
                  value: sipEndpointForUser(widget.house, u) != null,
                  onChanged: voipOn
                      ? (v) {
                          if (v) {
                            bindSipToUser(widget.house, u);
                          } else {
                            unbindSipFromUser(widget.house, u);
                          }
                          widget.onChanged();
                          setState(() {});
                        }
                      : null,
                ),
              ),
              const SizedBox(height: 8),
              LuxeSwitchRow(
                title: 'Deur / poort openen toestaan',
                beforeSwitch: const LuxeInfoIconButton(
                  title: 'Deur / poort openen',
                  body:
                      'Toont de knop om de deur of poort te openen op dit account. '
                      'Uit = nooit, ook niet tijdens een gesprek via de server.',
                ),
                value: () {
                  final a = u['access'];
                  if (a is! Map) return false;
                  final v = a['canRelease'];
                  if (v == '*') return true;
                  if (v is List && v.isNotEmpty) return true;
                  return sipEndpointForUser(widget.house, u) != null &&
                      v == null;
                }(),
                onChanged: (on) {
                  final a = _ensureAccess();
                  a['canRelease'] = on ? '*' : <String>[];
                  widget.onChanged();
                  setState(() {});
                },
              ),
            ],
          ),
        ),
        if (role == AppRole.user) ...[
          const SizedBox(height: 16),
          Text(
            tr(context, 'Vrijgegeven toegang'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          UserAccessEditor(
            user: u,
            floors: widget.floors,
            extras: widget.extras,
            onChanged: () {
              widget.onChanged();
              setState(() {});
            },
          ),
        ],
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: widget.onDelete,
          icon: const Icon(Icons.delete_outline),
          label: Text(tr(context, 'Gebruiker verwijderen')),
          style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
        ),
      ],
    );
  }
}

class _ProjectForm extends ConsumerWidget {
  const _ProjectForm({
    required this.project,
    required this.onChanged,
    required this.showAdminRestart,
  });
  final Map<String, dynamic> project;
  final VoidCallback onChanged;
  final bool showAdminRestart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = project['location'];
    Map<String, dynamic> locMap;
    if (loc is Map<String, dynamic>) {
      locMap = loc;
    } else {
      locMap = <String, dynamic>{};
      project['location'] = locMap;
    }
    final auth = ref.watch(authProvider);
    final showRestart = showAdminRestart && auth.isAdmin;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(tr(context, 'Project'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 16),
        _BoundStrField('id', project, onChanged),
        _BoundStrField('name', project, onChanged),
        _BoundStrField('timezone', project, onChanged),
        const SizedBox(height: 12),
        Text(tr(context, 'Locatie (astro)'), style: Theme.of(context).textTheme.titleSmall),
        _BoundStrField('lat', locMap, onChanged, number: true),
        _BoundStrField('lon', locMap, onChanged, number: true),
        if (showRestart) ...[
          const SizedBox(height: 28),
          const RemoteEnrollCard(),
          const SizedBox(height: 16),
          const AdminServerUpdateCard(),
          const SizedBox(height: 16),
          const HostNetworkCard(),
          const SizedBox(height: 16),
          const AdminFullRestartCard(),
        ],
      ],
    );
  }
}

class _KnxInstallerSection extends StatefulWidget {
  const _KnxInstallerSection({
    required this.knx,
    required this.sceneLearn,
    required this.rooms,
    required this.onChanged,
    required this.getToken,
    required this.onImport,
  });

  final Map<String, dynamic> knx;
  final Map<String, dynamic> sceneLearn;
  final List<({String id, String label})> rooms;
  final VoidCallback onChanged;
  final Future<String?> Function() getToken;
  final VoidCallback onImport;

  @override
  State<_KnxInstallerSection> createState() => _KnxInstallerSectionState();
}

class _KnxInstallerSectionState extends State<_KnxInstallerSection> {
  Timer? _poll;
  InstallerKnxStatus? _status;
  String? _statusErr;
  bool _reconnectBusy = false;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) {
      _refreshStatus(silent: true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshStatus());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refreshStatus({bool silent = false}) async {
    final t = await widget.getToken();
    if (!mounted || t == null) return;
    try {
      final s = await fetchInstallerKnxStatus(t);
      if (!mounted) return;
      setState(() {
        _status = s;
        if (!silent) _statusErr = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (silent) return;
      setState(() => _statusErr = '$e');
    }
  }

  Future<void> _reconnect() async {
    final messenger = ScaffoldMessenger.of(context);
    final t = await widget.getToken();
    if (!context.mounted || t == null) return;
    setState(() => _reconnectBusy = true);
    try {
      await postInstallerKnxReconnect(t);
      if (!context.mounted) return;
      await _refreshStatus();
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('KNX-gateway opnieuw verbonden.')),
      );
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('$e'),
          backgroundColor: Colors.red.shade800,
        ),
      );
      await _refreshStatus();
    } finally {
      if (mounted) setState(() => _reconnectBusy = false);
    }
  }

  Color get _knxStatusColor {
    if (_status == null) return Colors.grey.shade400;
    if (_status!.simulate || _status!.reconnecting) return Colors.amber.shade700;
    if (_status!.connected) return Colors.green.shade600;
    return Colors.grey.shade500;
  }

  String get _knxStatusLine {
    if (_status == null) return _statusErr ?? 'Status laden…';
    if (_status!.simulate) {
      return 'Simulatie actief (${_status!.host}:${_status!.port})';
    }
    if (_status!.connected) {
      return 'Verbonden met ${_status!.host}:${_status!.port}';
    }
    if (_status!.reconnecting) {
      return 'Opnieuw verbinden met ${_status!.host}:${_status!.port}';
    }
    return 'Niet verbonden — backend: ${_status!.host}:${_status!.port}';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LuxeListCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LuxeSectionTitle(
                icon: Icons.settings_ethernet,
                title: 'KNX-gateway',
                trailing: LuxeInfoIconButton(
                  title: 'KNX-gateway',
                  body:
                      'Nieuw IP of poort? Eerst onderaan Opslaan, daarna Opnieuw verbinden.',
                ),
              ),
              Row(
                children: [
                  Icon(Icons.circle, size: 10, color: _knxStatusColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _knxStatusLine,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: LuxePrimaryButton(
                  label: tr(context, 'Opnieuw verbinden'),
                  icon: Icons.sync,
                  busy: _reconnectBusy,
                  onPressed: _reconnect,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _KnxForm(
            knx: widget.knx,
            sceneLearn: widget.sceneLearn,
            rooms: widget.rooms,
            onChanged: widget.onChanged,
            onImport: widget.onImport,
          ),
        ),
      ],
    );
  }
}

class _LutronInstallerSection extends StatefulWidget {
  const _LutronInstallerSection({
    required this.lutron,
    required this.house,
    required this.onChanged,
    required this.getToken,
  });

  final Map<String, dynamic> lutron;
  final Map<String, dynamic> house;
  final VoidCallback onChanged;
  final Future<String?> Function() getToken;

  @override
  State<_LutronInstallerSection> createState() => _LutronInstallerSectionState();
}

class _LutronInstallerSectionState extends State<_LutronInstallerSection> {
  Timer? _poll;
  InstallerLutronStatus? _status;
  String? _statusErr;
  bool _reconnectBusy = false;
  bool _pairBusy = false;
  List<LutronZoneInfo> _zones = const [];
  List<LutronButtonInfo> _buttons = const [];
  String? _zonesErr;
  bool _zonesLoaded = false;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) {
      _refreshStatus(silent: true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshStatus());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refreshStatus({bool silent = false}) async {
    final t = await widget.getToken();
    if (!mounted || t == null) return;
    try {
      final s = await fetchInstallerLutronStatus(t);
      if (!mounted) return;
      setState(() {
        _status = s;
        if (!silent) _statusErr = null;
      });
      if (s.leap && s.connected && !_zonesLoaded) {
        await _loadZones();
      }
    } catch (e) {
      if (!mounted || silent) return;
      setState(() => _statusErr = '$e');
    }
  }

  Future<void> _reconnect() async {
    final messenger = ScaffoldMessenger.of(context);
    final t = await widget.getToken();
    if (!context.mounted || t == null) return;
    setState(() => _reconnectBusy = true);
    try {
      await postInstallerLutronReconnect(t);
      if (!context.mounted) return;
      await _refreshStatus();
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Lutron opnieuw verbonden.')),
      );
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('$e'),
          backgroundColor: Colors.red.shade800,
        ),
      );
      await _refreshStatus();
    } finally {
      if (mounted) setState(() => _reconnectBusy = false);
    }
  }

  Future<void> _loadZones() async {
    final t = await widget.getToken();
    if (!mounted || t == null) return;
    try {
      final zones = await fetchInstallerLutronZones(t);
      List<LutronButtonInfo> buttons = const [];
      try {
        buttons = await fetchInstallerLutronButtons(t);
      } catch (_) {
        buttons = const [];
      }
      if (!mounted) return;
      setState(() {
        _zones = zones;
        _buttons = buttons;
        _zonesErr = null;
        _zonesLoaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _zonesErr = '$e'.replaceFirst('Bad state: ', '');
        _zonesLoaded = true;
      });
    }
  }

  Future<void> _pair() async {
    final messenger = ScaffoldMessenger.of(context);
    final t = await widget.getToken();
    if (!context.mounted || t == null) return;
    setState(() => _pairBusy = true);
    try {
      final tel = widget.lutron['telnet'];
      final host = tel is Map ? '${tel['host'] ?? ''}' : '${widget.lutron['bridgeHost'] ?? ''}';
      final status = await postInstallerLutronPair(t, host: host);
      if (!mounted) return;
      setState(() => _status = status);
      await _loadZones();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('QSX gekoppeld.')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('$e'.replaceFirst('Bad state: ', '')),
          backgroundColor: Colors.red.shade800,
        ),
      );
      await _refreshStatus();
    } finally {
      if (mounted) setState(() => _pairBusy = false);
    }
  }

  Future<void> _importZones() async {
    final added = await openLutronZoneImportPage(
      context: context,
      zones: _zones,
      house: widget.house,
    );
    if (!mounted || added == null) return;
    widget.onChanged();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added == 0
              ? 'Geen nieuwe zones. Ze staan al in het huis.'
              : '$added zones in het huis gezet. Sla op om ze te bewaren.',
        ),
      ),
    );
  }

  String _statusLine() {
    final status = _status;
    if (status == null) return _statusErr ?? 'Status laden…';
    if (status.leap) {
      if (status.connected) return 'QSX verbonden met ${status.host}';
      if (status.paired) {
        return 'Gekoppeld, geen verbinding met ${status.host}';
      }
      return status.lastError ??
          'Nog niet gekoppeld. Tik op Koppelen en druk daarna de knop op de processor in.';
    }
    if (status.connected) {
      return status.loggedIn
          ? 'Verbonden met ${status.host}:${status.port}'
          : 'Verbonden, login… (${status.host})';
    }
    final where = status.host.isNotEmpty
        ? '${status.host}:${status.port}'
        : 'host nog niet geconfigureerd';
    return 'Niet verbonden — $where';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LuxeListCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LuxeSectionTitle(
                icon: Icons.lightbulb_outline,
                title: 'Lutron QSX',
                trailing: LuxeInfoIconButton(
                  title: 'HomeWorks QSX',
                  body:
                      'Vul het IP-adres in en tik op Koppelen. Druk daarna de knop op de processor in tot het lampje knippert. Houd hem vast tot het lampje stopt.\n\n'
                      'Een knop zonder actie in Lutron Designer stuurt vaak niets. Geef de knop in Designer Dual action, dan komen druk en loslaten apart binnen.\n\n'
                      'Koppel dezelfde knop per moment: korte druk, loslaten, vasthouden, dubbele druk. Blijft de vinger 0,6 s liggen, dan telt dat als vasthouden. Een tweede druk binnen 0,45 s is een dubbele druk. Sla daarna op.',
                ),
              ),
              Row(
                children: [
                  Icon(
                    Icons.circle,
                    size: 10,
                    color: _status == null
                        ? Colors.grey.shade400
                        : (_status!.connected && _status!.loggedIn
                            ? Colors.green.shade600
                            : Colors.grey.shade500),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _statusLine(),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  LuxePrimaryButton(
                    label: tr(context, 'Opnieuw verbinden'),
                    icon: Icons.sync,
                    busy: _reconnectBusy,
                    onPressed: _reconnect,
                  ),
                  LuxePrimaryButton(
                    label: _pairBusy ? 'Druk nu op de knop…' : 'Koppelen',
                    icon: Icons.link,
                    busy: _pairBusy,
                    onPressed: _pair,
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: _LutronForm(
            lutron: widget.lutron,
            buttons: _buttons,
            paired: _status?.paired == true,
            canImportZones: _zones.isNotEmpty,
            zonesLoaded: _zonesLoaded,
            awaitingZones: _status?.connected == true && !_zonesLoaded,
            zonesErr: _zonesErr,
            onImportZones: _importZones,
            onChanged: widget.onChanged,
            getToken: widget.getToken,
          ),
        ),
      ],
    );
  }
}

class _LutronForm extends StatelessWidget {
  const _LutronForm({
    required this.lutron,
    required this.buttons,
    required this.paired,
    required this.canImportZones,
    required this.zonesLoaded,
    required this.awaitingZones,
    required this.zonesErr,
    required this.onImportZones,
    required this.onChanged,
    required this.getToken,
  });

  final Map<String, dynamic> lutron;
  final List<LutronButtonInfo> buttons;
  final Future<String?> Function() getToken;
  final bool paired;
  final bool canImportZones;
  final bool zonesLoaded;
  final bool awaitingZones;
  final String? zonesErr;
  final VoidCallback onImportZones;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final tel = lutron['telnet'];
    Map<String, dynamic> telm;
    if (tel is Map<String, dynamic>) {
      telm = tel;
    } else {
      telm = <String, dynamic>{
        'enabled': false,
        'host': '',
        'port': 23,
        'username': '',
        'password': '',
        'postLoginCommands': <String>['#MONITORING,3,1'],
      };
      lutron['telnet'] = telm;
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        LuxeListCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LuxeSectionTitle(
                icon: Icons.router_outlined,
                title: 'Processor',
              ),
              _BoundStrField(
                'host',
                telm,
                onChanged,
                labelOverride: 'IP-adres (verplicht)',
                hintText: tr(context, 'bijv. 192.168.1.50 (IP van de QSX/QS processor)'),
              ),
              if (paired)
                LuxePrimaryButton(
                  label: tr(context, 'Zones in het huis zetten'),
                  icon: Icons.playlist_add_outlined,
                  onPressed: canImportZones ? onImportZones : null,
                ),
              if (paired && (zonesLoaded && !canImportZones || awaitingZones)) ...[
                const SizedBox(height: 8),
                Text(
                  zonesLoaded && !canImportZones
                      ? zonesErr ?? 'Geen zones op de processor.'
                      : 'Zones worden uitgelezen…',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        if (paired) ...[
          LutronButtonToKnxListEditor(
            parent: lutron,
            buttons: buttons,
            framed: true,
            onChanged: onChanged,
          ),
          LutronButtonMonitorCard(buttons: buttons, getToken: getToken),
        ],
      ],
    );
  }
}

class _KnxForm extends StatelessWidget {
  const _KnxForm({
    required this.knx,
    required this.sceneLearn,
    required this.rooms,
    required this.onChanged,
    required this.onImport,
  });
  final Map<String, dynamic> knx;
  final Map<String, dynamic> sceneLearn;
  final List<({String id, String label})> rooms;
  final VoidCallback onChanged;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final enabled = knx['enabled'] != false;
    final gw = knx['gateway'];
    Map<String, dynamic> gwm;
    if (gw is Map<String, dynamic>) {
      gwm = gw;
    } else {
      gwm = {};
      knx['gateway'] = gwm;
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        LuxeListCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LuxeSectionTitle(
                icon: Icons.settings_ethernet_outlined,
                title: 'KNX-gateway',
                trailing: LuxeInfoIconButton(
                  title: 'KNX-gateway',
                  body:
                      'Verbinding met de KNX IP-interface of router.\n\n'
                      'Host: IP van de interface op het LAN.\n'
                      'Poort: meestal 3671.\n'
                      'Mode: tunneling (één interface) of routing (KNXnet/IP router).\n'
                      'Fysiek adres: het adres waarmee deze Archie OS server op de bus verschijnt '
                      '(zoals in ETS toegewezen).\n\n'
                      'Zet KNX uit als er geen bus is — de app start dan zonder '
                      'verbindingspogingen.',
                ),
              ),
              LuxeSwitchRow(
                title: 'KNX ingeschakeld',
                infoTitle: 'KNX in-/uitschakelen',
                infoBody:
                    'Uit: geen KNX-bus. De app start direct zonder '
                    'verbindingspogingen. Aan: gateway hieronder gebruiken.',
                value: enabled,
                onChanged: (v) {
                  knx['enabled'] = v;
                  onChanged();
                },
              ),
              if (enabled) ...[
                _BoundStrField(
                  'host',
                  gwm,
                  onChanged,
                  labelOverride: 'Host (IP)',
                  hintText: 'bijv. 192.168.1.10',
                ),
                _BoundStrField(
                  'port',
                  gwm,
                  onChanged,
                  number: true,
                  labelOverride: 'Poort',
                  hintText: '3671',
                ),
                _DropdownField(
                  label: 'Mode',
                  value: gwm['mode'] as String? ?? 'tunneling',
                  options: const ['tunneling', 'routing'],
                  onChanged: (v) {
                    gwm['mode'] = v;
                    onChanged();
                  },
                ),
                const SizedBox(height: 12),
                _BoundStrField(
                  'physicalAddress',
                  knx,
                  onChanged,
                  labelOverride: 'Fysiek adres (Archie OS server)',
                  hintText: '1.1.250',
                ),
              ],
            ],
          ),
        ),
        if (enabled) ...[
          LuxeListCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const LuxeSectionTitle(
                  icon: Icons.thermostat_outlined,
                  title: 'Weergave op bus',
                  trailing: LuxeInfoIconButton(
                    title: 'Weergave op bus',
                    body:
                        'Huis-brede groepadressen, niet gekoppeld aan een apparaat.\n\n'
                        'Buitentemperatuur (DPT 9.001): de Archie OS server leest dit adres '
                        '(bus → server). Pas daarna kun je op een wandtablet bij '
                        'Screensaver “Buitentemperatuur” kiezen.\n\n'
                        'Tijd (DPT 10.001) en datum (DPT 11.001): optioneel. '
                        'Als je een GA invult, stuurt de Archie OS server de serverklok '
                        '(tijdzone van het project, meestal via NTP) naar de bus '
                        '— tijd elke minuut, datum bij start en bij dagwissel. '
                        'Leeg laten = niet sturen.',
                  ),
                ),
                _BoundStrField(
                  'outdoorTemperatureGa',
                  knx,
                  onChanged,
                  labelOverride: 'Buitentemperatuur (GA)',
                  hintText: 'bijv. 4/1/10',
                  gaSearch: true,
                  gaDptHint: 'DPT9.001',
                  emptyMeansRemove: true,
                ),
                _BoundStrField(
                  'timeGa',
                  knx,
                  onChanged,
                  labelOverride: 'Tijd naar bus (GA, optioneel)',
                  hintText: tr(context, 'DPT 10.001 — server → KNX'),
                  gaSearch: true,
                  gaDptHint: 'DPT10.001',
                  emptyMeansRemove: true,
                ),
                _BoundStrField(
                  'dateGa',
                  knx,
                  onChanged,
                  labelOverride: 'Datum naar bus (GA, optioneel)',
                  hintText: tr(context, 'DPT 11.001 — server → KNX'),
                  gaSearch: true,
                  gaDptHint: 'DPT11.001',
                  emptyMeansRemove: true,
                ),
              ],
            ),
          ),
          LuxeListCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const LuxeSectionTitle(
                  icon: Icons.file_download_outlined,
                  title: 'Import',
                  trailing: LuxeInfoIconButton(
                    title: 'KNX-import',
                    body:
                        'Importeer een KNX Group Address XML (ETS-export of de Archie '
                        'Groepsadressentool). Devices worden vooral uit DPT + set/status-'
                        'paren en actuator-Description opgebouwd; de hoofdfuncties (verlichting, dimmers, zonwering, '
                        'klimaat) worden automatisch per verdieping en ruimte aangemaakt. Alle '
                        'groepsadressen komen ook in de zoekfunctie bij de GA-velden.\n\n'
                        'Gebruikt u de Archie Groepsadressentool? Zorg er dan voor dat u de XML '
                        'exporteert MET volledige groepsadresnamen (verdieping.ruimte, ruimtenaam, '
                        'devicenaam en objectnaam). Zonder volledige namen kunnen ruimtes en '
                        'apparaten niet betrouwbaar worden herkend.',
                  ),
                ),
                LuxePrimaryButton(
                  label: 'Importeer uit KNX (.xml)',
                  icon: Icons.file_download_outlined,
                  onPressed: onImport,
                ),
              ],
            ),
          ),
          LuxeListCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const LuxeSectionTitle(
                  icon: Icons.auto_awesome_outlined,
                  title: 'Zelf in te leren scene-knoppen',
                  trailing: LuxeInfoIconButton(
                    title: 'Zelf in te leren scene-knoppen',
                    body:
                        'Knoppen waarop de klant zelf een scene kan inleren '
                        '(Instellingen → KNX-scenes).\n\n'
                        'Per knop:\n'
                        '• Ruimte — waar de schakelaar hangt\n'
                        '• Fysiek adres — ETS-adres van de drukker (controle bij inlezen)\n'
                        '• Positie in de ruimte — bijv. “bij de deur”\n'
                        '• Knopnaam — bijv. “boven”\n'
                        '• Scenenaam — optioneel (avond, dag, sfeer)\n'
                        '• Scene-adres (GA) — DPT 18.001\n\n'
                        'De klant ziet alleen positie, knop en scenenaam — geen '
                        'adressen of scenenummers.\n\n'
                        'Meerdere schakelaars in één ruimte mogen hetzelfde groepsadres '
                        'delen. Bij inlezen checkt de Archie OS server het fysieke adres van de '
                        'drukker.\n\n'
                        'Scene opslaan in KNX werkt alleen als store/leren in ETS is vrijgegeven.',
                  ),
                ),
                _SceneAddressList(
                  sceneLearn: sceneLearn,
                  rooms: rooms,
                  onChanged: onChanged,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SceneAddressList extends StatelessWidget {
  const _SceneAddressList({
    required this.sceneLearn,
    required this.rooms,
    required this.onChanged,
  });
  final Map<String, dynamic> sceneLearn;
  final List<({String id, String label})> rooms;
  final VoidCallback onChanged;

  List<Map<String, dynamic>> _rows() {
    final raw = sceneLearn['addresses'];
    if (raw is! List) return const [];
    final out = <Map<String, dynamic>>[];
    for (final e in raw) {
      if (e is Map<String, dynamic>) {
        out.add(e);
      } else if (e is String && e.trim().isNotEmpty) {
        out.add({'ga': e.trim()});
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    if (sceneLearn['addresses'] is! List ||
        (sceneLearn['addresses'] as List).length != rows.length) {
      sceneLearn['addresses'] = rows;
    }
    final knownIds = {for (final r in rooms) r.id};
    final byRoom = <String, List<int>>{};
    for (var i = 0; i < rows.length; i++) {
      final rid = '${rows[i]['roomId'] ?? ''}'.trim();
      byRoom.putIfAbsent(rid, () => []).add(i);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final room in rooms)
          if (byRoom[room.id] != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 6),
              child: Text(
                room.label,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            for (final i in byRoom[room.id]!)
              _addressCard(context, rows, i, knownIds),
          ],
        if (byRoom[''] != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 6),
            child: Text(
              'Geen ruimte',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          for (final i in byRoom['']!)
            _addressCard(context, rows, i, knownIds),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () {
              final lastRoom = rows.isEmpty
                  ? ''
                  : '${rows.last['roomId'] ?? ''}'.trim();
              rows.add(<String, dynamic>{
                'ga': '',
                if (lastRoom.isNotEmpty) 'roomId': lastRoom,
              });
              sceneLearn['addresses'] = rows;
              onChanged();
            },
            icon: const Icon(Icons.add),
            label: Text(tr(context, 'Scene-knop toevoegen')),
          ),
        ),
      ],
    );
  }

  Widget _addressCard(
    BuildContext context,
    List<Map<String, dynamic>> rows,
    int i,
    Set<String> knownIds,
  ) {
    final row = rows[i];
    final border = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: LuxeColors.lineSoft),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.transparent,
        child: ExpansionTile(
          key: ObjectKey(row),
          initiallyExpanded: false,
          shape: border,
          collapsedShape: border,
          tilePadding: const EdgeInsets.only(left: 12, right: 4),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  _addressCardTitle(row),
                  style: Theme.of(context).textTheme.labelLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Verwijderen',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  rows.removeAt(i);
                  sceneLearn['addresses'] = rows;
                  onChanged();
                },
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          children: [
              _sceneRoomDropdown(row, knownIds),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: _BoundStrField(
                      'physicalAddress',
                      row,
                      onChanged,
                      labelOverride: 'Fysiek adres',
                      hintText: '1.1.15',
                      emptyMeansRemove: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: _BoundStrField(
                      'switchName',
                      row,
                      onChanged,
                      labelOverride: 'Positie in de ruimte',
                      hintText: tr(context, 'bij de deur, naast het bed, …'),
                      emptyMeansRemove: true,
                    ),
                  ),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _BoundStrField(
                      'buttonName',
                      row,
                      onChanged,
                      labelOverride: 'Knopnaam',
                      hintText: 'boven, links, …',
                      emptyMeansRemove: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _BoundStrField(
                      'name',
                      row,
                      onChanged,
                      labelOverride: 'Scenenaam (optioneel)',
                      hintText: 'avond, dag, sfeer, …',
                      emptyMeansRemove: true,
                    ),
                  ),
                ],
              ),
              _BoundStrField(
                'ga',
                row,
                onChanged,
                labelOverride: 'Scene-adres (GA)',
                gaSearch: true,
                gaDptHint: 'DPT18.001',
              ),
          ],
        ),
      ),
    );
  }

  String _addressCardTitle(Map<String, dynamic> row) {
    final sw = '${row['switchName'] ?? ''}'.trim();
    final btn = '${row['buttonName'] ?? ''}'.trim();
    final scene = '${row['name'] ?? ''}'.trim();
    final parts = <String>[
      if (sw.isNotEmpty) sw,
      if (btn.isNotEmpty) btn,
      if (scene.isNotEmpty) scene,
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
    final phys = '${row['physicalAddress'] ?? ''}'.trim();
    return phys.isEmpty ? 'Knop' : phys;
  }

  Widget _sceneRoomDropdown(
    Map<String, dynamic> row,
    Set<String> knownIds,
  ) {
    final current = '${row['roomId'] ?? ''}'.trim();
    final items = <DropdownMenuItem<String>>[
      DropdownMenuItem(value: '', child: Text('Kies ruimte')),
      for (final r in rooms)
        DropdownMenuItem(value: r.id, child: Text(r.label)),
    ];
    if (current.isNotEmpty && !knownIds.contains(current)) {
      items.add(DropdownMenuItem(value: current, child: Text(current)));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LuxeFieldLabel('Ruimte / kamer'),
          DropdownButtonFormField<String>(
            key: ValueKey('scene-room-$current-${rooms.length}'),
            initialValue: current,
            isExpanded: true,
            decoration: luxeFilledDecoration(),
            items: items,
            onChanged: (v) {
              final next = (v ?? '').trim();
              if (next.isEmpty) {
                row.remove('roomId');
              } else {
                row['roomId'] = next;
              }
              onChanged();
            },
          ),
        ],
      ),
    );
  }
}

/// Standaardnamen van een net toegevoegd apparaat. De eerste toetsaanslag
/// vervangt die naam in plaats van erachter te typen.
const freshDeviceNames = {
  'Lamp',
  'Dimmer',
  'RGBWW',
  'Zonwering',
  'Raam',
  'Thermostaat',
  'Sonos',
  'Bluesound',
  'Camera',
  'Voordeur',
  'Haard',
  'Airco',
  'Ventilator',
  'WTW',
  'Meldingen',
  'Universeel paneel',
  'Lutron lamp',
  'Lutron dimlamp',
  'Lutron kleur',
  'Lutron gordijn',
  'Lutron → KNX',
  'Apparaat',
};

class _BoundStrField extends StatefulWidget {
  const _BoundStrField(
    this.keyName,
    this.map,
    this.onNotify, {
    super.key,
    this.number = false,
    this.labelOverride,
    this.maxLines = 1,
    this.hintText,
    this.emptyMeansRemove = false,
    this.gaSearch = false,
    this.gaDptHint,
    this.selectAllWhileFresh = false,
  });
  final String keyName;
  final Map<String, dynamic> map;
  final VoidCallback onNotify;
  final bool number;
  final String? labelOverride;
  final int maxLines;
  final String? hintText;
  /// Voor optionele tekstvelden: leeg wissen verwijdert de sleutel uit JSON.
  final bool emptyMeansRemove;
  /// Toont een zoekknop die het geïmporteerde GA-adres opzoekt op naam/adres,
  /// en toont de bijbehorende groepsadresnaam onder het veld.
  final bool gaSearch;
  /// DPT-hint (bv. "DPT1.001") waarmee passende adressen bovenaan komen.
  final String? gaDptHint;
  /// Eerste klik selecteert de hele standaardnaam, zodat typen die vervangt.
  final bool selectAllWhileFresh;

  @override
  State<_BoundStrField> createState() => _BoundStrFieldState();
}

class _BoundStrFieldState extends State<_BoundStrField> {
  late TextEditingController _c;
  late final FocusNode _focus;
  late String _openedAs;
  bool _selectFresh = false;
  bool _freshArmed = false;

  String _initialText() {
    final v = widget.map[widget.keyName];
    if (v == null) return '';
    if (widget.number && v is num) return '$v';
    return '$v';
  }

  @override
  void initState() {
    super.initState();
    _openedAs = _initialText();
    _selectFresh = widget.selectAllWhileFresh &&
        freshDeviceNames.contains(_openedAs.trim());
    _c = TextEditingController(text: _openedAs);
    _focus = FocusNode();
    _focus.addListener(_onFocus);
  }

  void _onFocus() {
    if (!_focus.hasFocus || !_selectFresh || _c.text != _openedAs) return;
    _selectFreshText();
  }

  void _selectFreshText() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_selectFresh || _c.text != _openedAs) return;
      _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length);
    });
  }

  @override
  void didUpdateWidget(_BoundStrField old) {
    super.didUpdateWidget(old);
    final next = _initialText();
    if (_c.text != next) {
      _c.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _c.dispose();
    super.dispose();
  }

  bool get _gaSearchEnabled {
    if (widget.gaSearch) return true;
    return knxFieldLooksLikeGa(
      keyName: widget.keyName,
      label: widget.labelOverride,
    );
  }

  Future<void> _pickGa() async {
    final addr = await showGaSearchDialog(context, dptHint: widget.gaDptHint);
    if (addr == null || !mounted) return;
    _c.text = addr;
    widget.map[widget.keyName] = addr;
    widget.onNotify();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final gaSearch = _gaSearchEnabled;
    final resolvedName = gaSearch && _c.text.trim().isNotEmpty
        ? KnxGaCatalog.instance.nameFor(_c.text)
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LuxeFieldLabel(widget.labelOverride ?? widget.keyName),
          TextField(
            controller: _c,
            focusNode: _focus,
            obscureText: widget.keyName == 'password',
            enableSuggestions: widget.keyName != 'password',
            autocorrect: widget.keyName != 'password',
            onTap: () {
              if (!_selectFresh || _c.text != _openedAs) return;
              if (_freshArmed) {
                _selectFresh = false;
                return;
              }
              _freshArmed = true;
              _selectFreshText();
            },
            decoration: luxeFilledDecoration(
              hint: widget.hintText == null
                  ? null
                  : tr(context, widget.hintText!),
              helper: resolvedName,
              suffixIcon: gaSearch
                  ? IconButton(
                      icon: const Icon(Icons.search),
                      tooltip: tr(context, 'Groepsadres zoeken'),
                      onPressed: _pickGa,
                    )
                  : null,
            ),
            keyboardType: widget.number
                ? const TextInputType.numberWithOptions(decimal: true)
                : (widget.maxLines > 1
                    ? TextInputType.multiline
                    : TextInputType.url),
            maxLines: widget.keyName == 'password' ? 1 : widget.maxLines,
            inputFormatters: widget.number
                ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.-]'))]
                : null,
            onChanged: (s) {
          if (widget.number) {
            if (s.isEmpty) {
              widget.map.remove(widget.keyName);
            } else if (widget.keyName == 'order' ||
                widget.keyName == 'port' ||
                widget.keyName == 'pulseMs' ||
                widget.keyName == 'onPercent' ||
                widget.keyName == 'lutronIntegrationId' ||
                widget.keyName == 'lutronSlatIntegrationId') {
              widget.map[widget.keyName] =
                  int.tryParse(s) ?? widget.map[widget.keyName];
            } else {
              widget.map[widget.keyName] = double.tryParse(s) ?? widget.map[widget.keyName];
            }
          } else {
            if (widget.emptyMeansRemove && s.trim().isEmpty) {
              widget.map.remove(widget.keyName);
            } else {
              widget.map[widget.keyName] = s;
            }
          }
          if (s != _openedAs) _selectFresh = false;
          widget.onNotify();
          if (gaSearch) setState(() {});
            },
          ),
        ],
      ),
    );
  }
}

class _DropdownField extends StatelessWidget {
  const _DropdownField({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LuxeFieldLabel(label),
          DropdownButtonFormField<String>(
            initialValue: value,
            decoration: luxeFilledDecoration(),
            items: [
              for (final o in options)
                DropdownMenuItem(value: o, child: Text(o)),
            ],
            onChanged: (v) {
              if (v != null) onChanged(v);
            },
          ),
        ],
      ),
    );
  }
}

class _SonosProbeCard extends StatefulWidget {
  const _SonosProbeCard({required this.device, required this.getToken});

  final Map<String, dynamic> device;
  final Future<String?> Function() getToken;

  @override
  State<_SonosProbeCard> createState() => _SonosProbeCardState();
}

class _SonosProbeCardState extends State<_SonosProbeCard> {
  bool _busy = false;
  String? _lastResult;

  Future<void> _run() async {
    final messenger = ScaffoldMessenger.of(context);
    final t = await widget.getToken();
    if (!context.mounted || t == null) return;
    final sonos = widget.device['sonos'];
    String? host;
    var port = 1400;
    if (sonos is Map<String, dynamic>) {
      final h = sonos['host'];
      if (h is String) host = h;
      if (h != null && h is! String) host = '$h';
      final pr = sonos['port'];
      if (pr is int) {
        port = pr;
      } else if (pr != null) {
        port = int.tryParse('$pr') ?? 1400;
      }
    }
    if (host == null || host.trim().isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text('Vul eerst het IP-adres (host) in.')),
      );
      return;
    }
    setState(() {
      _busy = true;
      _lastResult = null;
    });
    try {
      final r = await postInstallerSonosProbe(t, host: host.trim(), port: port);
      if (!context.mounted) return;
      final okMsg =
          'Sonos bereikbaar: ${r.zoneName ?? "zone"} ? ${r.state ?? "?"}';
      final failMsg = 'Sonos: ${r.error ?? "onbekende fout"}';
      setState(() {
        _lastResult = r.ok ? okMsg : failMsg;
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(r.ok ? okMsg : failMsg),
          backgroundColor: r.ok ? null : Colors.red.shade800,
        ),
      );
    } catch (e) {
      if (context.mounted) {
        setState(() => _lastResult = '$e');
        messenger.showSnackBar(
          SnackBar(
            content: Text('$e'),
            backgroundColor: Colors.red.shade800,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Verbinding', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _run,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.speaker_outlined, size: 20),
            label: const Text('Test Sonos (UPnP / poort 1400)'),
          ),
          if (_lastResult != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _lastResult!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Tip: alleen het IP van deze Sonos-zone (of de coordinator van '
              'de groep). Firewall: TCP 1400 van deze server naar de speaker. '
              'Na IP-wijziging: Opslaan zodat de driver opnieuw wordt aangemaakt.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: Theme.of(context).hintColor,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeosProbeCard extends StatefulWidget {
  const _HeosProbeCard({required this.device, required this.getToken});

  final Map<String, dynamic> device;
  final Future<String?> Function() getToken;

  @override
  State<_HeosProbeCard> createState() => _HeosProbeCardState();
}

class _HeosProbeCardState extends State<_HeosProbeCard> {
  bool _busy = false;
  String? _lastResult;

  Future<void> _run() async {
    final messenger = ScaffoldMessenger.of(context);
    final t = await widget.getToken();
    if (!context.mounted || t == null) return;
    final heos = widget.device['heos'];
    String? host;
    var port = 1255;
    if (heos is Map<String, dynamic>) {
      final h = heos['host'];
      if (h is String) host = h;
      if (h != null && h is! String) host = '$h';
      final pr = heos['port'];
      if (pr is int) {
        port = pr;
      } else if (pr != null) {
        port = int.tryParse('$pr') ?? 1255;
      }
    }
    if (host == null || host.trim().isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text('Vul eerst het IP-adres (host) in.')),
      );
      return;
    }
    setState(() {
      _busy = true;
      _lastResult = null;
    });
    try {
      final r = await postInstallerHeosProbe(t, host: host.trim(), port: port);
      if (!context.mounted) return;
      final names = r.players ?? const <String>[];
      final okMsg = names.isEmpty
          ? 'HEOS bereikbaar (geen spelers gerapporteerd)'
          : 'HEOS bereikbaar: ${names.join(", ")}';
      final failMsg = 'HEOS: ${r.error ?? "onbekende fout"}';
      setState(() {
        _lastResult = r.ok ? okMsg : failMsg;
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(r.ok ? okMsg : failMsg),
          backgroundColor: r.ok ? null : Colors.red.shade800,
        ),
      );
    } catch (e) {
      if (context.mounted) {
        setState(() => _lastResult = '$e');
        messenger.showSnackBar(
          SnackBar(
            content: Text('$e'),
            backgroundColor: Colors.red.shade800,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Verbinding', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _run,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.speaker_phone_outlined, size: 20),
            label: const Text('Test HEOS (CLI / poort 1255)'),
          ),
          if (_lastResult != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _lastResult!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Tip: gebruik voor alle HEOS-zones hetzelfde stabiele (bekabelde) '
              'IP — één TCP-socket per woning. Firewall: TCP 1255. Veld "player" '
              'moet overeenkomen met de naam uit get_players. Na IP-wijziging: '
              'Opslaan zodat de driver opnieuw wordt aangemaakt.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: Theme.of(context).hintColor,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Installateur: type zonwering / icoon in klant-app.
class _ShadingSubtypeSection extends StatelessWidget {
  const _ShadingSubtypeSection({
    required this.device,
    required this.onChanged,
  });

  final Map<String, dynamic> device;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final current = ShadingSubtype.fromJson(device['subtype'] as String?);

    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LuxeInfoHeading(
            title: 'Type zonwering',
            infoTitle: 'Type zonwering',
            infoBody:
                'Bepaalt het icoon en de bediening in de app: '
                'open/dicht (gordijn, vitrage) of omhoog/omlaag '
                '(jaloezie, rolluik, screen).',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final st in ShadingSubtype.values)
                _ShadingSubtypeChip(
                  subtype: st,
                  selected: st == current,
                  onTap: () {
                    device['subtype'] = st.configValue;
                    onChanged();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ShadingSubtypeChip extends StatelessWidget {
  const _ShadingSubtypeChip({
    required this.subtype,
    required this.selected,
    required this.onTap,
  });

  final ShadingSubtype subtype;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 104,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? LuxeColors.brass : scheme.outlineVariant,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ShadingSubtypeGlyph(
                subtype: subtype,
                size: 28,
                color: selected
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 6),
              Text(
                subtype.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: selected ? scheme.onPrimaryContainer : null,
                      fontWeight: selected ? FontWeight.w600 : null,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Installateur: welke zonwering-bediening in de klant-app zichtbaar is.
class _ShadingUiSection extends StatelessWidget {
  const _ShadingUiSection({
    required this.device,
    required this.onChanged,
    this.title = 'Zichtbare bediening (klant-app)',
  });

  final Map<String, dynamic> device;
  final VoidCallback onChanged;
  final String title;

  Map<String, dynamic> _uiMap() => Map<String, dynamic>.from(
        (device['shadingUi'] as Map?)?.cast<String, dynamic>() ?? {},
      );

  void _setBool(String key, bool value) {
    final m = _uiMap();
    m[key] = value;
    device['shadingUi'] = m;
    onChanged();
  }

  void _clearUi() {
    device.remove('shadingUi');
    onChanged();
  }

  bool _get(String key, bool def) {
    final m = device['shadingUi'] as Map?;
    if (m == null) return def;
    final v = m[key];
    if (v is bool) return v;
    return def;
  }

  @override
  Widget build(BuildContext context) {
    final ga = (device['ga'] as Map?)?.cast<String, dynamic>() ?? {};
    final hasPos = ga['position'] != null;
    final hasStop = ga['stop_step'] != null;
    final hasSlat = ga['slat'] != null;
    final subtype = device['subtype'] as String? ?? 'blind';
    final isPositionActuator = device['type'] == 'position_actuator';
    final preferSlider = (device['slider'] as bool?) ?? true;
    final showSlatsLegacy = hasSlat &&
        (isPositionActuator || subtype == 'jalousie' || ga['slat'] != null);
    final defPosSlider = hasPos && preferSlider;

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LuxeInfoHeading(
            title: title,
            infoTitle: 'Zichtbare bediening',
            infoBody:
                'Kies welke knoppen en sliders in de app staan. '
                'Zonder eigen keuze toont de app wat de groepadressen toelaten. '
                'Lamellen stap zet het lamellen-adres telkens 5 procent bij of af.',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          if (hasPos)
            LuxeSwitchRow(
              title: 'Positie-slider',
              value: _get('showPositionSlider', defPosSlider),
              onChanged: (v) => _setBool('showPositionSlider', v),
            ),
          LuxeSwitchRow(
            title: 'Rij knoppen onder positie-slider (omhoog/stop/omlaag)',
            subtitle: tr(context, 'Alleen als de positie-slider aan staat'),
            value: _get('showMoveButtonsUnderSlider', defPosSlider && hasPos),
            onChanged: (hasPos && _get('showPositionSlider', defPosSlider))
                ? (v) => _setBool('showMoveButtonsUnderSlider', v)
                : null,
          ),
          LuxeSwitchRow(
            title: tr(context, 'Knop omhoog / open'),
            value: _get('showMoveUp', true),
            onChanged: (v) => _setBool('showMoveUp', v),
          ),
          LuxeSwitchRow(
            title: tr(context, 'Knop stop'),
            subtitle: hasStop ? null : tr(context, 'Geen stop_step-GA in config'),
            value: _get('showMoveStop', hasStop),
            onChanged: hasStop ? (v) => _setBool('showMoveStop', v) : null,
          ),
          LuxeSwitchRow(
            title: tr(context, 'Knop omlaag / dicht'),
            value: _get('showMoveDown', true),
            onChanged: (v) => _setBool('showMoveDown', v),
          ),
          LuxeSwitchRow(
            title: 'Lamellen-slider',
            value: _get('showSlatSlider', showSlatsLegacy),
            onChanged:
                showSlatsLegacy ? (v) => _setBool('showSlatSlider', v) : null,
          ),
          LuxeSwitchRow(
            title: 'Lamellen stap (+ / − 5 %)',
            subtitle: hasSlat ? null : tr(context, 'Geen slat-GA'),
            value: _get('showSlatStepButtons', false),
            onChanged: hasSlat ? (v) => _setBool('showSlatStepButtons', v) : null,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _clearUi,
              child: const Text('Herstel standaardweergave'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Optioneel: vaste % banden per vlamstand (alleen zinvol bij weergave Percent).
class _FireplaceStepRangesSection extends StatelessWidget {
  const _FireplaceStepRangesSection({
    required this.flame,
    required this.onChanged,
  });

  final Map<String, dynamic> flame;
  final VoidCallback onChanged;

  List<Map<String, dynamic>> _mutableRanges() {
    final list = flame['stepRanges'];
    if (list is! List) return <Map<String, dynamic>>[];
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < list.length; i++) {
      final e = list[i];
      if (e is Map<String, dynamic>) {
        out.add(e);
      } else if (e is Map) {
        final c = Map<String, dynamic>.from(
            e.map((k, v) => MapEntry(k.toString(), v)));
        list[i] = c;
        out.add(c);
      }
    }
    return out;
  }

  void _setBandCount(int n) {
    if (n != 3 && n != 4) return;
    var list = flame['stepRanges'];
    if (list is! List || list.isEmpty) {
      flame['stepRanges'] = _defaultAnalogStepRanges(count: n);
      flame['steps'] = n;
      return;
    }
    while (list.length < n) {
      final prev = list.last;
      var prevMax = 0;
      if (prev is Map) {
        prevMax = (prev['max'] as num?)?.round() ?? 0;
      }
      final min = prevMax >= 100 ? 100 : prevMax + 1;
      list.add(<String, dynamic>{
        'min': min,
        'max': 100,
        'write': 100,
      });
    }
    while (list.length > n) {
      list.removeLast();
    }
    flame['steps'] = n;
  }

  @override
  Widget build(BuildContext context) {
    void touchSteps() {
      final r = flame['stepRanges'];
      if (r is List && r.length >= 2) {
        flame['steps'] = r.length;
      }
    }

    void notifyRows() {
      touchSteps();
      onChanged();
    }

    final rows = _mutableRanges();
    final err = rows.length >= 3
        ? validateFireplaceStepRanges(rows)
        : 'Kies 3 of 4 standen.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Text(
          'Vlamstanden — knoppen in de app',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 4),
        Text(
          'Kies 3 of 4 standen. Per stand: min–max % op de bus (terugmelding) '
          'en optioneel het schrijf-% dat de knop stuurt. Geen overlap: het '
          'maximum van stap n moet strikt kleiner zijn dan het minimum van stap n+1.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
        ),
        const SizedBox(height: 8),
        Row(
            children: [
              Text('Aantal standen',
                  style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(width: 12),
              DropdownButton<int>(
                value: rows.length == 4 ? 4 : 3,
                items: const [
                  DropdownMenuItem(value: 3, child: Text('3 knoppen')),
                  DropdownMenuItem(value: 4, child: Text('4 knoppen')),
                ],
                onChanged: (n) {
                  if (n == null) return;
                  _setBandCount(n);
                  onChanged();
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          LuxeSwitchRow(
          title: 'Percentage verbergen op knoppen',
          subtitle: 
                'Verberg het %-bereik als sublabel op de vlamstand-knoppen.',
          value: flame['hideStepPercent'] == true,
          onChanged: (v) {
              if (v) {
                flame['hideStepPercent'] = true;
              } else {
                flame.remove('hideStepPercent');
              }
              onChanged();
            },
        ),
          const SizedBox(height: 12),
          for (var i = 0; i < rows.length; i++) ...[
            Text('Stap ${i + 1}', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            _BoundStrField(
              'label',
              rows[i],
              notifyRows,
              labelOverride: 'Naam van de stand (bijv. Laag)',
              emptyMeansRemove: true,
              key: ValueKey('fp-sr-lbl-$i-${rows.length}'),
            ),
            _BoundStrField(
              'min',
              rows[i],
              notifyRows,
              number: true,
              labelOverride: 'Minimum % (bus)',
              key: ValueKey('fp-sr-min-$i-${rows.length}'),
            ),
            _BoundStrField(
              'max',
              rows[i],
              notifyRows,
              number: true,
              labelOverride: 'Maximum % (bus)',
              key: ValueKey('fp-sr-max-$i-${rows.length}'),
            ),
            _BoundStrField(
              'write',
              rows[i],
              notifyRows,
              number: true,
              labelOverride: 'Schrijf-% (optioneel)',
              emptyMeansRemove: true,
              key: ValueKey('fp-sr-wr-$i-${rows.length}'),
            ),
            const SizedBox(height: 12),
          ],
          if (err != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                err,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                ),
              ),
            ),
      ],
    );
  }
}

/// Openhaard: geen JSON — KNX-configurateur kiest werking en vult GA’s in.
enum _FireplaceOpMode {
  analogFlame,
  analogSwitchOnly,
  discretePulses,
  planika,
}

List<Map<String, dynamic>> _defaultAnalogStepRanges({int count = 3}) {
  if (count == 4) {
    return [
      <String, dynamic>{'min': 1, 'max': 25, 'write': 20},
      <String, dynamic>{'min': 26, 'max': 50, 'write': 40},
      <String, dynamic>{'min': 51, 'max': 75, 'write': 60},
      <String, dynamic>{'min': 76, 'max': 100, 'write': 90},
    ];
  }
  return [
    <String, dynamic>{'min': 1, 'max': 33, 'write': 20},
    <String, dynamic>{'min': 34, 'max': 66, 'write': 50},
    <String, dynamic>{'min': 67, 'max': 100, 'write': 80},
  ];
}

void _ensureAnalogStands(Map<String, dynamic> flame) {
  final parsed = parseFireplaceStepRanges(flame);
  if (parsed != null && parsed.length >= 3 && parsed.length <= 4) return;
  flame['stepRanges'] = _defaultAnalogStepRanges();
  flame['steps'] = 3;
}

_FireplaceOpMode _fireplaceReadMode(Map<String, dynamic> fp) {
  if (fp['protocol'] == 'planika' ||
      (fp['controlMode'] == 'discrete' && fp['statusBits'] is Map)) {
    return _FireplaceOpMode.planika;
  }
  if (fp['controlMode'] == 'discrete') {
    return _FireplaceOpMode.discretePulses;
  }
  if (fp['protocol'] == 'analog_interface' || fp['flame'] is Map) {
    return _FireplaceOpMode.analogFlame;
  }
  return _FireplaceOpMode.analogSwitchOnly;
}

void _fireplaceStripPulseMs(Map<String, dynamic> fp) {
  final dl = fp['discreteLevel'];
  if (dl is! Map) return;
  for (final k in const ['on', 'off', 'up', 'down']) {
    final ch = dl[k];
    if (ch is Map) ch.remove('pulseMs');
  }
}

void _fireplaceApplyMode(Map<String, dynamic> fp, _FireplaceOpMode mode) {
  switch (mode) {
    case _FireplaceOpMode.analogFlame:
      fp['controlMode'] = 'analog';
      fp['protocol'] = 'analog_interface';
      fp.remove('discreteLevel');
      fp.remove('statusBits');
      _ensureOnOff(fp);
      final old = fp['flame'];
      final oldM = <String, dynamic>{};
      if (old is Map) {
        for (final e in old.entries) {
          oldM[e.key.toString()] = e.value;
        }
      }
      final flame = <String, dynamic>{
        'ga': '${oldM['ga'] ?? ''}'.trim(),
        'levelDisplay': (oldM['levelDisplay'] is String &&
                (oldM['levelDisplay'] as String).isNotEmpty)
            ? oldM['levelDisplay']
            : 'percent',
      };
      final steps = oldM['steps'];
      if (steps is int && steps >= 2 && steps <= 10) {
        flame['steps'] = steps;
      } else if (steps is num && steps >= 2 && steps <= 10) {
        flame['steps'] = steps.round();
      }
      final sr = oldM['stepRanges'];
      if (sr is List) flame['stepRanges'] = sr;
      if (oldM['hideStepPercent'] == true) {
        flame['hideStepPercent'] = true;
      }
      final onP = oldM['onPercent'];
      if (onP is num) {
        flame['onPercent'] = onP.round().clamp(0, 100);
      } else {
        flame['onPercent'] = 20;
      }
      _ensureAnalogStands(flame);
      fp['flame'] = flame;
      break;
    case _FireplaceOpMode.analogSwitchOnly:
      fp['controlMode'] = 'analog';
      fp.remove('discreteLevel');
      fp.remove('statusBits');
      fp.remove('protocol');
      fp.remove('flame');
      _ensureOnOff(fp);
      break;
    case _FireplaceOpMode.discretePulses:
      fp['controlMode'] = 'discrete';
      fp['protocol'] = 'mertik_gv60';
      fp.remove('flame');
      fp.remove('statusBits');
      fp['discreteLevel'] ??= <String, dynamic>{};
      _ensureOnOff(fp);
      break;
    case _FireplaceOpMode.planika:
      fp['controlMode'] = 'discrete';
      fp['protocol'] = 'planika';
      fp.remove('flame');
      fp.remove('onOff');
      fp['discreteLevel'] ??= <String, dynamic>{};
      fp['statusBits'] ??= <String, dynamic>{};
      _fireplaceStripPulseMs(fp);
      break;
  }
}

Map<String, dynamic> _ensureFireplaceMap(Map<String, dynamic> device) {
  final v = device['fireplace'];
  if (v is Map<String, dynamic>) return v;
  if (v is Map) {
    final c = Map<String, dynamic>.from(
        v.map((k, val) => MapEntry(k.toString(), val)));
    device['fireplace'] = c;
    return c;
  }
  final m = <String, dynamic>{
    'controlMode': 'analog',
    'onOff': <String, dynamic>{'ga': ''},
  };
  device['fireplace'] = m;
  return m;
}

Map<String, dynamic> _ensureOnOff(Map<String, dynamic> fp) {
  final o = fp['onOff'];
  if (o is Map<String, dynamic>) return o;
  if (o is Map) {
    final c = Map<String, dynamic>.from(
        o.map((k, val) => MapEntry(k.toString(), val)));
    fp['onOff'] = c;
    return c;
  }
  final m = <String, dynamic>{'ga': ''};
  fp['onOff'] = m;
  return m;
}

Map<String, dynamic> _ensureFlame(Map<String, dynamic> fp) {
  final f = fp['flame'];
  if (f is Map<String, dynamic>) return f;
  if (f is Map) {
    final c = Map<String, dynamic>.from(
        f.map((k, val) => MapEntry(k.toString(), val)));
    fp['flame'] = c;
    return c;
  }
  final m = <String, dynamic>{
    'ga': '',
    'levelDisplay': 'percent',
  };
  fp['flame'] = m;
  return m;
}

Map<String, dynamic> _ensureDiscreteLevel(Map<String, dynamic> fp) {
  final d = fp['discreteLevel'];
  if (d is Map<String, dynamic>) return d;
  if (d is Map) {
    final c = Map<String, dynamic>.from(
        d.map((k, val) => MapEntry(k.toString(), val)));
    fp['discreteLevel'] = c;
    return c;
  }
  final m = <String, dynamic>{};
  fp['discreteLevel'] = m;
  return m;
}

Map<String, dynamic> _ensurePulseChannel(
    Map<String, dynamic> discrete, String key) {
  final x = discrete[key];
  if (x is Map<String, dynamic>) return x;
  if (x is Map) {
    final c = Map<String, dynamic>.from(
        x.map((k, val) => MapEntry(k.toString(), val)));
    discrete[key] = c;
    return c;
  }
  final m = <String, dynamic>{'ga': ''};
  discrete[key] = m;
  return m;
}

Map<String, dynamic> _ensureStatusBits(Map<String, dynamic> fp) {
  final d = fp['statusBits'];
  if (d is Map<String, dynamic>) return d;
  if (d is Map) {
    final c = Map<String, dynamic>.from(
        d.map((k, val) => MapEntry(k.toString(), val)));
    fp['statusBits'] = c;
    return c;
  }
  final m = <String, dynamic>{};
  fp['statusBits'] = m;
  return m;
}

Map<String, dynamic> _ensureStatusBitGa(
    Map<String, dynamic> statusBits, String key) {
  final x = statusBits[key];
  if (x is Map<String, dynamic>) return x;
  if (x is Map) {
    final c = Map<String, dynamic>.from(
        x.map((k, val) => MapEntry(k.toString(), val)));
    statusBits[key] = c;
    return c;
  }
  final m = <String, dynamic>{'ga': ''};
  statusBits[key] = m;
  return m;
}

class _FireplaceInstallerSection extends StatelessWidget {
  const _FireplaceInstallerSection({
    super.key,
    required this.device,
    required this.onChanged,
  });

  final Map<String, dynamic> device;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final fp = _ensureFireplaceMap(device);
    final mode = _fireplaceReadMode(fp);
    final planika = mode == _FireplaceOpMode.planika;
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LuxeFieldLabel('Werking'),
        DropdownButtonFormField<_FireplaceOpMode>(
            key: ValueKey('fp-mode-${device['id']}-$mode'),
            decoration: luxeFilledDecoration(),
            initialValue: mode,
            items: const [
              DropdownMenuItem(
                value: _FireplaceOpMode.analogFlame,
                child: Text('Analoge interface 0–10 V / 0–3 V'),
              ),
              DropdownMenuItem(
                value: _FireplaceOpMode.analogSwitchOnly,
                child: Text('Alleen bit (aan/uit)'),
              ),
              DropdownMenuItem(
                value: _FireplaceOpMode.discretePulses,
                child: Text(
                    'Mertik GV60 (4× puls start/stop/omhoog/omlaag, geen status)'),
              ),
              DropdownMenuItem(
                value: _FireplaceOpMode.planika,
                child: Text('Planika (start/stop + 4× status)'),
              ),
            ],
            onChanged: (_FireplaceOpMode? next) {
              if (next == null) return;
              _fireplaceApplyMode(fp, next);
              onChanged();
            },
          ),
          if (mode == _FireplaceOpMode.analogFlame) ...[
            const SizedBox(height: 8),
            Text(
              'Analoge interface: aan/uit-bit plus vlam als DPT5 (0–100 % op de bus = '
              '0–10 V of 0–3 V). De gebruiker krijgt 3 of 4 standknoppen. Vul per '
              'stand de percentages in, plus het percentage bij aanzetten.',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
          ],
          if (planika) ...[
            const SizedBox(height: 8),
            Text(
              'Planika: 4 commando-GA’s (Aan/Uit/Omhoog/Omlaag) — de app '
              'schrijft alleen 1; de puls maakt KNX. Status alleen via de 4 '
              'contacten; geen aan/uit-adres. Working = aan. Combinaties: '
              'Error+Fuel = Bijvullen, Working+Ready = Wachten/Koelen.',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
          ],
          if (mode == _FireplaceOpMode.discretePulses) ...[
            const SizedBox(height: 8),
            Text(
              'Mertik GV60: 4 pulscontacten. De app stuurt 1 en daarna 0 '
              '(standaard 250 ms). Optioneel een aan/uit-statusadres voor de app.',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
          ],
          if (!planika) ...[
          const SizedBox(height: 20),
          Text('Aan / uit', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(
            'Schrijf-Groepadres (bit). Optioneel status voor terugmelding in de app.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final onOff = _ensureOnOff(fp);
              return Column(
                children: [
                  _BoundStrField(
                    'ga',
                    onOff,
                    onChanged,
                    labelOverride: 'Groepsadres schrijven (bit)',
                    hintText: 'bijv. 6/1/1',
                    key: ValueKey('fp-on-${device['id']}-ga'),
                  ),
                  _BoundStrField(
                    'statusGa',
                    onOff,
                    onChanged,
                    labelOverride: 'Groepsadres status (bit, optioneel)',
                    hintText: 'leeg = zelfde als schrijven',
                    emptyMeansRemove: true,
                    key: ValueKey('fp-on-${device['id']}-st'),
                  ),
                ],
              );
            },
          ),
          ],
          if (mode == _FireplaceOpMode.analogFlame) ...[
            const SizedBox(height: 20),
            Text(tr(context, 'Vlamsterkte (DPT5, 0–100 % op de bus)'),
                style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(
              'Eén groepsadres voor de vlam (DPT5, 0–100 % op de bus = 0–10 V of 0–3 V). '
              'De gekozen standknop is de status; er is geen apart statusadres.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Builder(
              builder: (context) {
                final flame = _ensureFlame(fp);
                _ensureAnalogStands(flame);
                if (flame['onPercent'] is! num) {
                  flame['onPercent'] = 20;
                }
                final ld = (flame['levelDisplay'] as String?) ?? 'percent';
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _BoundStrField(
                      'ga',
                      flame,
                      onChanged,
                      labelOverride: 'Groepsadres (byte 0–100 %)',
                      hintText: 'bijv. 6/2/1',
                      key: ValueKey('fp-fl-${device['id']}-ga'),
                    ),
                    _BoundStrField(
                      'onPercent',
                      flame,
                      onChanged,
                      number: true,
                      labelOverride: 'Percentage bij aanzetten (0–100)',
                      hintText: 'bijv. 20',
                      key: ValueKey('fp-fl-${device['id']}-onpct'),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Na het aan-bit schrijft de app dit percentage naar het '
                        'vlamadres (ontsteking). Daarna kiest de gebruiker een stand.',
                        style:
                            theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                      ),
                    ),
                    Builder(
                      builder: (context) {
                        final ldVal =
                            const {'percent', 'volt_10', 'volt_3'}.contains(ld)
                                ? ld
                                : 'percent';
                        return DropdownButtonFormField<String>(
                          key: ValueKey(
                              'fp-ld-${device['id']}-$ldVal-${flame['ga']}'),
                          decoration: const InputDecoration(
                            labelText: 'Weergave in de app',
                            border: OutlineInputBorder(),
                          ),
                          initialValue: ldVal,
                          items: const [
                            DropdownMenuItem(
                              value: 'percent',
                              child: Text('Percent (0–100 %)'),
                            ),
                            DropdownMenuItem(
                              value: 'volt_10',
                              child: Text('0–10 V (bus blijft 0–100 %)'),
                            ),
                            DropdownMenuItem(
                              value: 'volt_3',
                              child: Text('0–3 V (bus blijft 0–100 %)'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            flame['levelDisplay'] = v;
                            onChanged();
                          },
                        );
                      },
                    ),
                    _FireplaceStepRangesSection(
                      flame: flame,
                      onChanged: onChanged,
                    ),
                  ],
                );
              },
            ),
          ],
          if (mode == _FireplaceOpMode.discretePulses ||
              mode == _FireplaceOpMode.planika) ...[
            const SizedBox(height: 16),
            Text(
              planika
                  ? 'Commando’s — per functie één bit-GA. De app schrijft alleen 1; de puls maakt KNX.'
                  : 'Mertik GV60 — per functie één bit-GA. De app stuurt 1 en daarna 0. Pulsduur standaard 250 ms.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Builder(
              builder: (context) {
                final dl = _ensureDiscreteLevel(fp);
                Widget row(String key, String title) {
                  final ch = _ensurePulseChannel(dl, key);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.labelLarge),
                        _BoundStrField(
                          'ga',
                          ch,
                          onChanged,
                          labelOverride: planika
                              ? 'Groepsadres (schrijf 1)'
                              : 'Groepsadres (puls 1→0)',
                          key: ValueKey('fp-dl-${device['id']}-$key-ga'),
                        ),
                        if (!planika)
                          _BoundStrField(
                            'pulseMs',
                            ch,
                            onChanged,
                            number: true,
                            labelOverride: 'Pulsduur (ms, optioneel)',
                            emptyMeansRemove: true,
                            key: ValueKey('fp-dl-${device['id']}-$key-ms'),
                          ),
                      ],
                    ),
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    row('on', tr(context, 'Aan')),
                    row('off', tr(context, 'Uit')),
                    row('up', tr(context, 'Omhoog')),
                    row('down', tr(context, 'Omlaag')),
                  ],
                );
              },
            ),
          ],
          if (planika) ...[
            const SizedBox(height: 8),
            Text('Statuscontacten (bit)', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(
              'Planika-status. Combinaties: Error+Fuel = Bijvullen, '
              'Working+Ready = Wachten / Koelen.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Builder(
              builder: (context) {
                final sb = _ensureStatusBits(fp);
                Widget statusRow(String key, String title) {
                  final ch = _ensureStatusBitGa(sb, key);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.labelLarge),
                        _BoundStrField(
                          'ga',
                          ch,
                          onChanged,
                          labelOverride: 'Groepsadres (bit)',
                          key: ValueKey('fp-sb-${device['id']}-$key-ga'),
                        ),
                      ],
                    ),
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    statusRow('error', '1 · Error (fout)'),
                    statusRow('fuel', '2 · Fuel (geen brandstof)'),
                    statusRow('working', '3 · Working (bezig)'),
                    statusRow('ready', '4 · Ready (gereed)'),
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 8),
          Text(tr(context, 'Optioneel: veiligheidsslot'), style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(
            'Één bit-GA: als deze aan staat, kan de app de haard niet starten.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              Map<String, dynamic> lockMap;
              final rawLock = fp['safetyLockout'];
              if (rawLock is Map<String, dynamic>) {
                lockMap = rawLock;
              } else if (rawLock is Map) {
                lockMap = Map<String, dynamic>.from(
                    rawLock.map((k, v) => MapEntry(k.toString(), v)));
                fp['safetyLockout'] = lockMap;
              } else {
                lockMap = <String, dynamic>{};
                fp['safetyLockout'] = lockMap;
              }
              return _BoundStrField(
                'ga',
                lockMap,
                onChanged,
                labelOverride: 'Groepsadres veiligheidsslot (leeg = uit)',
                emptyMeansRemove: true,
                key: ValueKey('fp-lock-${device['id']}'),
              );
            },
          ),
      ],
    );
  }
}

/// KNX of Lutron per lamp/zonwering; bij Lutron alleen integration ID.
class _DeviceBusControlSection extends StatelessWidget {
  const _DeviceBusControlSection({
    required this.device,
    required this.onChanged,
    this.lutronOnly = false,
  });

  final Map<String, dynamic> device;
  final VoidCallback onChanged;
  /// Geen KNX/Lutron-keuze ? alleen Lutron output-ID (apparaat uit Lutron-menu).
  final bool lutronOnly;

  bool get _isLutron => device['control'] == 'lutron' || lutronOnly;

  void _setBus(String bus) {
    if (bus == 'lutron') {
      device['control'] = 'lutron';
      device.remove('lutronOutput');
      device['lutronIntegrationId'] ??= 1;
    } else {
      device.remove('control');
      device.remove('lutronIntegrationId');
      device.remove('lutronOutput');
    }
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            lutronOnly ? 'Lutron' : 'Besturing',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (!lutronOnly) ...[
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'knx', label: Text('KNX')),
                ButtonSegment(value: 'lutron', label: Text('Lutron')),
              ],
              selected: {_isLutron ? 'lutron' : 'knx'},
              onSelectionChanged: (s) => _setBus(s.first),
            ),
          ],
          if (_isLutron) ...[
            if (lutronOnly) const SizedBox(height: 8),
            const SizedBox(height: 16),
            Text(
              'Zone-id op de QSX. Na het koppelen staat het getal in de lijst '
              'onder Lutron QSX/QS. Niet het kamernummer en niet poort 8902.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            _BoundStrField(
              'lutronIntegrationId',
              device,
              onChanged,
              labelOverride: 'Zone-id',
              number: true,
            ),
            if (device['type'] == 'shading') ...[
              const SizedBox(height: 4),
              Text(
                'Voor jalousie/lamellen: vul ook het aparte zone-nummer voor lamelhoek in.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              _BoundStrField(
                'lutronSlatIntegrationId',
                device,
                onChanged,
                labelOverride: 'Lamellen zone-nummer (optioneel)',
                number: true,
                emptyMeansRemove: true,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _DeviceSystemTilePicker extends StatelessWidget {
  const _DeviceSystemTilePicker({
    required this.device,
    required this.house,
    required this.onChanged,
  });

  final Map<String, dynamic> device;
  final Map<String, dynamic> house;
  final VoidCallback onChanged;

  static const _auto = '__auto__';

  @override
  Widget build(BuildContext context) {
    final choices = <(String, String)>[
      for (final s in kHouseSystems)
        (s.slug, displaySystemName(context, s.name, slug: s.slug)),
    ];
    final custom = house['houseSystems'];
    if (custom is List) {
      for (final e in custom) {
        if (e is! Map) continue;
        final id = (e['id'] as String?)?.trim() ?? '';
        if (id.isEmpty) continue;
        final name = (e['name'] as String?)?.trim();
        final label = (name == null || name.isEmpty) ? id : name;
        choices.add((id, displaySystemName(context, label, slug: id)));
      }
    }
    final current = (device['systemId'] as String?)?.trim() ?? '';
    final value = current.isEmpty
        ? _auto
        : (choices.any((c) => c.$1 == current) ? current : _auto);

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LuxeFieldLabel('Systeemtegel'),
          DropdownButtonFormField<String>(
            key: ValueKey('dev-sys-${device['id']}'),
            initialValue: value,
            isExpanded: true,
            decoration: luxeFilledDecoration(
              helper:
                  'Op het startscherm onder Systemen. '
                  'Schakelaar (geen lamp) valt standaard onder Schakelen. '
                  'Universeel en extra tegels: kies hier een tegel.',
            ),
            items: [
              DropdownMenuItem(
                value: _auto,
                child: Text('Automatisch (op type)'),
              ),
              for (final c in choices)
                DropdownMenuItem(value: c.$1, child: Text(c.$2)),
            ],
            onChanged: (v) {
              if (v == null || v == _auto) {
                device.remove('systemId');
              } else {
                device['systemId'] = v;
              }
              onChanged();
            },
          ),
        ],
      ),
    );
  }
}

class _DeviceForm extends StatelessWidget {
  const _DeviceForm({
    required this.device,
    required this.house,
    required this.onChanged,
    this.onCopy,
    this.onPaste,
    this.headerActions,
    this.onDelete,
    this.getInstallerToken,
    this.leading = const [],
    this.showSystemTile = false,
  });
  final Map<String, dynamic> device;
  final Map<String, dynamic> house;
  final VoidCallback onChanged;
  final VoidCallback? onCopy;
  final VoidCallback? onPaste;
  final Widget? headerActions;
  final VoidCallback? onDelete;
  final Future<String?> Function()? getInstallerToken;
  final List<Widget> leading;
  final bool showSystemTile;

  @override
  Widget build(BuildContext context) {
    final type = device['type'] as String? ?? '';
    final typeLabel = _deviceTypeLabel(
      type,
      device['control'] == 'lutron'
          ? DeviceBusCategory.lutron
          : DeviceBusCategory.knx,
    );
    final lutronOnly =
        device['control'] == 'lutron' && !_deviceHasKnxGa(device);
    final showBus = type == 'light_switch' ||
        type == 'light_dimmer' ||
        type == 'rgbw_ww' ||
        type == 'shading';
    final knxLight = (type == 'light_switch' ||
            type == 'light_dimmer' ||
            type == 'switch_actuator') &&
        device['control'] != 'lutron';
    final shadingGa = type == 'position_actuator' ||
        (type == 'shading' && device['control'] != 'lutron');
    const typed = {
      'climate',
      'rgbw_ww',
      'shading',
      'position_actuator',
      'media_sonos',
      'media_bluesound',
      'media_heos',
      'camera',
      'intercom',
      'fireplace',
      'ac',
      'fan',
      'universal',
      'wtw',
      'melding',
      'lutron_homeworks',
    };
    final showTypeCard = knxLight || shadingGa || typed.contains(type);

    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 36),
      children: [
        ...leading,
        LuxeListCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LuxeSectionTitle(
                icon: _deviceFormIcon(type),
                title: 'Apparaat',
                subtitle: typeLabel,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (headerActions != null) headerActions!,
                    if (onDelete != null)
                      IconButton(
                        tooltip: 'Verwijderen',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: onDelete,
                      ),
                    if (onCopy != null)
                      IconButton(
                        tooltip: tr(context, 'Kopiëren (Ctrl+Shift+C)'),
                        icon: const Icon(Icons.copy_outlined),
                        onPressed: onCopy,
                      ),
                    IconButton(
                      tooltip:
                          'Plakken in deze kamer, onder dit apparaat (Ctrl+Shift+V)',
                      icon: const Icon(Icons.content_paste_outlined),
                      onPressed: onPaste,
                    ),
                  ],
                ),
              ),
              if (type != 'intercom')
                _BoundStrField(
                  'name',
                  device,
                  onChanged,
                  labelOverride: 'Naam',
                  selectAllWhileFresh: true,
                ),
              LuxeSwitchRow(
                title: tr(context, 'Toon als favoriet op het dashboard'),
                infoTitle: 'Favoriet',
                infoBody:
                    'Standaard voor alle gebruikers. Iedereen kan dit daarna '
                    'zelf aanpassen met de ster-knop.',
                value: device['favorite'] as bool? ?? false,
                onChanged: (v) {
                  device['favorite'] = v;
                  onChanged();
                },
              ),
              if (type == 'position_actuator')
                LuxeSwitchRow(
                  title: tr(context, 'Status inverteren'),
                  infoTitle: tr(context, 'Status inverteren'),
                  infoBody: tr(
                    context,
                    'Uit: 0% is open en 100% is dicht.\n\n'
                    'Aan: 0% is dicht en 100% is open. De status en de schuif volgen die stand.',
                  ),
                  value: device['invertPosition'] == true,
                  onChanged: (v) {
                    if (v) {
                      device['invertPosition'] = true;
                    } else {
                      device.remove('invertPosition');
                    }
                    onChanged();
                  },
                ),
              if (type == 'position_actuator')
                LuxeSwitchRow(
                  title: 'Toon bij Zonwering / gordijn',
                  infoTitle: 'Zonwering-tegel',
                  infoBody:
                      'Aan (standaard): zelfde tegel als zonwering, geen eigen '
                      'POSITIE-tegel.\n\n'
                      'Uit: verdwijnt uit die visualisatie — zet het dan op '
                      'een eigen systeemtegel.',
                  value: device['showInShading'] != false,
                  onChanged: (v) {
                    if (v) {
                      device.remove('showInShading');
                    } else {
                      device['showInShading'] = false;
                    }
                    onChanged();
                  },
                ),
              if (showSystemTile || type == 'position_actuator')
                _DeviceSystemTilePicker(
                  device: device,
                  house: house,
                  onChanged: onChanged,
                ),
            ],
          ),
        ),
        DeviceGaOffsetCard(device: device, onChanged: onChanged),
        if (showBus)
          LuxeListCard(
            child: _DeviceBusControlSection(
              device: device,
              onChanged: onChanged,
              lutronOnly: lutronOnly,
            ),
          ),
        if (showTypeCard && type != 'intercom')
        LuxeListCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LuxeSectionTitle(
                icon: Icons.tune_outlined,
                title: _deviceConfigTitle(type),
                trailing: LuxeInfoIconButton(
                  title: _deviceConfigTitle(type),
                  body: _deviceConfigInfoBody(type),
                ),
              ),
              if (type == 'switch_actuator')
                _SwitchActuatorIconSection(
                  device: device,
                  onChanged: onChanged,
                ),
              if (shadingGa)
                _ShadingLikeGaSection(device: device, onChanged: onChanged)
              else if (knxLight)
                _LightLikeGaSection(device: device, onChanged: onChanged),
              if (type == 'climate')
                ClimateInstallerSection(
                  key: ValueKey('${device['id']}-climate'),
                  device: device,
                  onChanged: onChanged,
                ),
              if (type == 'rgbw_ww')
                RgbwWwInstallerSection(
                  key: ValueKey('${device['id']}-rgbwWw'),
                  device: device,
                  onChanged: onChanged,
                ),
              if (type == 'shading') ...[
                _ShadingSubtypeSection(device: device, onChanged: onChanged),
                _ShadingUiSection(device: device, onChanged: onChanged),
              ],
              if (type == 'position_actuator')
                _ShadingUiSection(
                  device: device,
                  onChanged: onChanged,
                  title: 'Bediening in klant-app',
                ),
              if (type == 'media_sonos') ...[
                _NestedStringFields(
                  label: 'Sonos',
                  jsonKey: 'sonos',
                  device: device,
                  fields: const ['host', 'room'],
                  intFields: const {'port'},
                  onChanged: onChanged,
                ),
                if (getInstallerToken != null)
                  _SonosProbeCard(
                      device: device, getToken: getInstallerToken!),
                MediaKnxInstallerSection(
                  key: ValueKey('${device['id']}-media-knx'),
                  device: device,
                  onChanged: onChanged,
                ),
              ],
              if (type == 'media_bluesound') ...[
                _NestedStringFields(
                  label: 'Bluesound',
                  jsonKey: 'bluesound',
                  device: device,
                  fields: const ['host'],
                  intFields: const {'port'},
                  onChanged: onChanged,
                ),
                MediaKnxInstallerSection(
                  key: ValueKey('${device['id']}-media-knx'),
                  device: device,
                  onChanged: onChanged,
                ),
              ],
              if (type == 'media_heos') ...[
                _NestedStringFields(
                  label: 'HEOS',
                  jsonKey: 'heos',
                  device: device,
                  fields: const ['host', 'player'],
                  intFields: const {'port'},
                  onChanged: onChanged,
                ),
                if (getInstallerToken != null)
                  _HeosProbeCard(
                      device: device, getToken: getInstallerToken!),
                MediaKnxInstallerSection(
                  key: ValueKey('${device['id']}-media-knx'),
                  device: device,
                  onChanged: onChanged,
                ),
              ],
              if (type == 'camera')
                _CameraInstallerSection(
                    device: device, onChanged: onChanged),
              if (type == 'fireplace')
                _FireplaceInstallerSection(
                  key: ValueKey('${device['id']}-fireplace'),
                  device: device,
                  onChanged: onChanged,
                ),
              if (type == 'ac')
                AcInstallerSection(
                  key: ValueKey('${device['id']}-ac'),
                  device: device,
                  onChanged: onChanged,
                ),
              if (type == 'fan')
                FanInstallerSection(
                  key: ValueKey('${device['id']}-fan'),
                  device: device,
                  onChanged: onChanged,
                ),
              if (type == 'universal')
                UniversalPanelInstallerSection(
                  key: ValueKey('${device['id']}-universal'),
                  device: device,
                  onChanged: onChanged,
                ),
              if (type == 'wtw')
                WtwInstallerSection(
                  key: ValueKey('${device['id']}-wtw'),
                  device: device,
                  onChanged: onChanged,
                ),
              if (type == 'melding')
                MeldingInstallerSection(
                  key: ValueKey('${device['id']}-melding'),
                  device: device,
                  onChanged: onChanged,
                ),
              if (type == 'lutron_homeworks') ...[
                LutronButtonToKnxListEditor(
                  parent: _ensureChildMap(device, 'lutronHomeworks'),
                  onChanged: onChanged,
                ),
              ],
            ],
          ),
        ),
        if (type == 'intercom') ...[
          IntercomInstallerWizard(
            device: device,
            house: house,
            onChanged: onChanged,
            getToken: getInstallerToken,
          ),
          LuxeListCard(
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                title: const Text('Geavanceerd'),
                subtitle: const Text(
                  'Alleen als de deur niet met de toetsencode opengaat',
                ),
                children: [
                  _IntercomKnxExtras(
                    device: device,
                    onChanged: onChanged,
                    getToken: getInstallerToken,
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

IconData _deviceFormIcon(String type) => switch (type) {
      'light_switch' || 'light_dimmer' || 'rgbw_ww' =>
        Icons.lightbulb_outline,
      'switch_actuator' => Icons.power_outlined,
      'shading' => Icons.blinds_outlined,
      'position_actuator' => Icons.sensor_window_outlined,
      'climate' => Icons.thermostat_outlined,
      'fireplace' => Icons.local_fire_department_outlined,
      'ac' => Icons.ac_unit_outlined,
      'fan' => Icons.air,
      'universal' => Icons.grid_view_outlined,
      'wtw' => Icons.hvac_outlined,
      'melding' => Icons.announcement_outlined,
      'media_sonos' || 'media_bluesound' || 'media_heos' =>
        Icons.speaker_outlined,
      'camera' => Icons.videocam_outlined,
      'intercom' => Icons.notifications_outlined,
      'lutron_homeworks' => Icons.dialpad_outlined,
      _ => Icons.devices_outlined,
    };

String _deviceConfigTitle(String type) => switch (type) {
      'media_sonos' || 'media_bluesound' || 'media_heos' => 'Verbinding',
      'camera' => 'Beeld',
      'intercom' => 'Stream & koppeling',
      'lutron_homeworks' => 'Keypad → KNX',
      _ => 'Groepadressen & opties',
    };

/// Uitleg bij apparaat-config — altijd via het brass-i, niet als subtitel.
String _deviceConfigInfoBody(String type) => switch (type) {
      'light_switch' || 'light_dimmer' || 'switch_actuator' =>
        'Schrijf-GA verplicht, status optioneel. Zoek adressen in de '
            'geïmporteerde GA-catalogus.',
      'rgbw_ww' =>
        'Kies de stuurmodus en vul per kanaal de groepadressen in. '
            'Zoek elk adres in de catalogus.',
      'shading' || 'position_actuator' =>
        'Jaloezie-/positie-object: schrijf- en statusadressen, plus hoe het '
            'in de app zichtbaar is (zonweringtegel).',
      'wtw' =>
        'Kies eerst het type. Zehnder ComfoConnect: standen en boost als 1-bit '
            'met eigen status-GA. Boost-tijd: set-GA en status-set-GA '
            '(minuten in de app, seconden op de bus). De afteller loopt in de app.',
      'melding' =>
        'Melding is een alarmregel. Waarde toont een live meting, bijvoorbeeld '
            'temperatuur of CO₂. Regel toevoegen staat onder de lijst. '
            'Reset: 0 op hetzelfde groepsadres of 1 op een eigen adres. '
            'Zet in ETS cyclisch zenden op het meldingsadres.',
      'climate' || 'ac' || 'fan' || 'fireplace' =>
        'Vul per functie het groepadres in. Status-GA\'s zijn optioneel.',
      'universal' =>
        'Zelfde opbouw: label, groepadres, DPT/waarde — met zoeken in de catalogus.',
      'media_sonos' || 'media_bluesound' || 'media_heos' =>
        'Host en poort, plus optioneel KNX-drukknoppen voor play, volume en skip.',
      'camera' =>
        'Alleen de stream-URL is nodig — dezelfde link als in VLC.',
      'intercom' =>
        'RTSP/URL en optionele KNX-groepadressen voor bel of deuropener. '
            'SIP en belgroep stel je in de intercom-wizard in.',
      'lutron_homeworks' =>
        'Optionele extra mappings. Telnet staat onder de Lutron-processor.',
      _ => 'Type-specifieke instellingen voor dit apparaat.',
    };

/// Camera: naam staat in de apparaatkaart; hier alleen de stream-URL.
class _CameraInstallerSection extends ConsumerStatefulWidget {
  const _CameraInstallerSection({
    required this.device,
    required this.onChanged,
  });

  final Map<String, dynamic> device;
  final VoidCallback onChanged;

  @override
  ConsumerState<_CameraInstallerSection> createState() =>
      _CameraInstallerSectionState();
}

class _CameraInstallerSectionState extends ConsumerState<_CameraInstallerSection> {
  Map<String, dynamic> get _m {
    final o = widget.device['camera'];
    if (o is Map<String, dynamic>) return o;
    final m = <String, dynamic>{};
    widget.device['camera'] = m;
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _BoundStrField(
          'rtsp',
          m,
          () {
            // Directe camera-URL: oude "Forceer FFmpeg" (vaak van Synology)
            // uitzetten, anders blijft ffmpeg: op de stream hangen.
            final url = '${m['rtsp'] ?? ''}'.trim().toLowerCase();
            final syno = url.contains('syno:') && url.contains('/sms=');
            final nvr = url.contains('/streaming/channels/') ||
                url.contains('/cam/realmonitor') ||
                url.contains('/streaming/tracks/');
            if (!syno && !nvr && m['codec'] != 'h265') {
              m.remove('go2rtcFfmpeg');
            }
            widget.onChanged();
          },
          labelOverride: 'Stream-URL',
          maxLines: 3,
          hintText: tr(context, 'rtsp://gebruiker:wachtwoord@192.168.1.10:554/stream'),
        ),
        const SizedBox(height: 8),
        _CameraStreamProbePanel(
          rtsp: (m['rtsp'] as String?) ?? '',
          token: _installerToken(),
        ),
      ],
    );
  }

  String? _installerToken() {
    final auth = ref.read(authProvider);
    if (auth.token != null && auth.isAdmin) return auth.token;
    return ref.read(installerAuthProvider).token;
  }
}

class _CameraStreamProbePanel extends StatefulWidget {
  const _CameraStreamProbePanel({
    required this.rtsp,
    required this.token,
  });

  final String rtsp;
  final String? token;

  @override
  State<_CameraStreamProbePanel> createState() =>
      _CameraStreamProbePanelState();
}

class _CameraStreamProbePanelState extends State<_CameraStreamProbePanel> {
  InstallerCameraProbeSummary? _result;
  String? _err;
  bool _busy = false;

  Future<void> _run() async {
    final token = widget.token;
    if (token == null) return;
    if (widget.rtsp.trim().isEmpty) {
      setState(() => _err = 'Vul eerst de stream-URL in');
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
      _result = null;
    });
    try {
      final r = await postInstallerCameraProbe(
        token,
        rtsp: widget.rtsp.trim(),
      );
      if (!mounted) return;
      setState(() => _result = r);
    } catch (e) {
      if (!mounted) return;
      setState(() => _err = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final live = r?.live;
    String? status;
    Color? statusColor;
    if (live != null) {
      if (live.ok) {
        final res = live.width != null && live.height != null
            ? ' · ${live.width}×${live.height}'
            : '';
        status = 'Beeld OK$res';
      } else {
        status =
            'Geen beeld. Controleer de URL, gebruikersnaam en wachtwoord.';
        statusColor = Colors.red.shade700;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: _busy || widget.token == null ? null : _run,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.videocam_outlined, size: 18),
          label: Text(tr(context, 'Verbinding testen')),
        ),
        if (_err != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_err!, style: TextStyle(color: Colors.red.shade700)),
          ),
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              status,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: statusColor,
                  ),
            ),
          ),
      ],
    );
  }
}

class _RtspDeviceExtra extends StatelessWidget {
  const _RtspDeviceExtra({
    required this.device,
    required this.nestedKey,
    required this.includeRepublish,
    required this.onChanged,
  });

  final Map<String, dynamic> device;
  final String nestedKey;
  final bool includeRepublish;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final o = device[nestedKey];
    if (o is! Map<String, dynamic>) return const SizedBox.shrink();
    final m = o;
    final codecVal = m['codec'];
    final codecStr = codecVal is String ? codecVal : '';
    final hasCodec = codecStr.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Text(
            nestedKey == 'camera'
                ? 'Geavanceerd (meestal automatisch)'
                : 'Codec',
            style: Theme.of(context).textTheme.titleSmall),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<String>(
            initialValue: hasCodec ? codecStr : '__auto__',
            decoration: const InputDecoration(
              labelText: 'Video codec',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(
                value: '__auto__',
                child: Text('Standaard'),
              ),
              DropdownMenuItem(value: 'h264', child: Text('H.264')),
              DropdownMenuItem(value: 'h265', child: Text('H.265')),
            ],
            onChanged: (v) {
              if (v == null || v == '__auto__') {
                m.remove('codec');
              } else {
                m['codec'] = v;
              }
              onChanged();
            },
          ),
        ),
        if (includeRepublish)
          LuxeSwitchRow(
          title: tr(context, 'Stream opnieuw publiceren (go2rtc)'),
          subtitle: 
                'Standaard aan. Zet uit alleen als go2rtc deze stream niet mag opnemen.',
          value: m['republish'] != false,
          onChanged: (v) {
              if (v) {
                m.remove('republish');
              } else {
                m['republish'] = false;
              }
              onChanged();
            },
        ),
        if (nestedKey == 'camera')
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: Text(tr(context, 'Handmatige live-instellingen')),
              subtitle: const Text(
                  'Leeg = automatisch op basis van RTSP-url (Synology/NVR/camera)'),
              children: [
                LuxeSwitchRow(
          title: tr(context, 'Forceer FFmpeg voor live'),
          subtitle:
              'Alleen nuttig bij NVR-URL’s. Directe camera’s en Synology gaan native (sneller).',
          value: m['go2rtcFfmpeg'] == true,
          onChanged: (v) {
                    if (v) {
                      m['go2rtcFfmpeg'] = true;
                    } else {
                      m.remove('go2rtcFfmpeg');
                    }
                    onChanged();
                  },
        ),
                LuxeSwitchRow(
          title: tr(context, 'Forceer: geen audio op RTSP'),
          subtitle: 
                      'Helpt als WebRTC geen beeld geeft door audio op de stream',
          value: m['go2rtcVideoOnly'] == true,
          onChanged: (v) {
                    if (v) {
                      m['go2rtcVideoOnly'] = true;
                    } else {
                      m.remove('go2rtcVideoOnly');
                    }
                    onChanged();
                  },
        ),
                LuxeSwitchRow(
          title: 'go2rtc: backchannel uit (#backchannel=0)',
          subtitle: 
                      'Alleen bij glitchy NVR two-way-audio op RTSP',
          value: m['go2rtcBackchannel0'] == true,
          onChanged: (v) {
                    if (v) {
                      m['go2rtcBackchannel0'] = true;
                    } else {
                      m.remove('go2rtcBackchannel0');
                    }
                    onChanged();
                  },
        ),
              ],
            ),
          ),
        _SourcesCommaField(
          key: ValueKey('${device['id']}-$nestedKey-sources'),
          map: m,
          onChanged: onChanged,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Tip: gebruikersnaam en wachtwoord voor RTSP kunnen in de URL: '
            'rtsp://gebruiker:wachtwoord@192.168.1.10/stream',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

class _SourcesCommaField extends StatefulWidget {
  const _SourcesCommaField({super.key, required this.map, required this.onChanged});

  final Map<String, dynamic> map;
  final VoidCallback onChanged;

  @override
  State<_SourcesCommaField> createState() => _SourcesCommaFieldState();
}

class _SourcesCommaFieldState extends State<_SourcesCommaField> {
  late TextEditingController _c;

  @override
  void initState() {
    super.initState();
    final src = widget.map['sources'];
    final t = src is List ? src.map((e) => '$e').join(', ') : '';
    _c = TextEditingController(text: t);
  }

  @override
  void didUpdateWidget(_SourcesCommaField old) {
    super.didUpdateWidget(old);
    if (old.map != widget.map) {
      final src = widget.map['sources'];
      final t = src is List ? src.map((e) => '$e').join(', ') : '';
      if (_c.text != t) _c.text = t;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _commit(String s) {
    final parts = s
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      widget.map.remove('sources');
    } else {
      widget.map['sources'] = parts;
    }
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _c,
      decoration: const InputDecoration(
        labelText: 'Extra bronnen (kommagescheiden URL\'s)',
        border: OutlineInputBorder(),
        helperText: 'Optioneel: alternatieve streams. Sluit af met Enter om op te slaan.',
      ),
      onSubmitted: _commit,
      onEditingComplete: () => _commit(_c.text),
    );
  }
}

/// Stuurt de deuropener aan met de instellingen zoals ze nu in het formulier staan.
class _IntercomTestReleaseButton extends StatefulWidget {
  const _IntercomTestReleaseButton({
    required this.device,
    required this.getToken,
  });

  final Map<String, dynamic> device;
  final Future<String?> Function() getToken;

  @override
  State<_IntercomTestReleaseButton> createState() =>
      _IntercomTestReleaseButtonState();
}

class _IntercomTestReleaseButtonState
    extends State<_IntercomTestReleaseButton> {
  bool _busy = false;
  String? _status;
  bool _ok = false;

  Future<void> _run() async {
    final token = await widget.getToken();
    if (!mounted) return;
    if (token == null) {
      setState(() {
        _status = 'Niet ingelogd.';
        _ok = false;
      });
      return;
    }
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      await postInstallerTestRelease(token, device: widget.device);
      if (!mounted) return;
      setState(() {
        _status = 'Deuropener aangestuurd. Gaat de deur of poort open?';
        _ok = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = '$e'.replaceFirst('Bad state: ', '');
        _ok = false;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: _busy ? null : _run,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.lock_open, size: 18),
          label: const Text('Deur open testen'),
        ),
        if (_status != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _status!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: _ok ? null : Colors.red.shade700,
                  ),
            ),
          ),
      ],
    );
  }
}

class _IntercomKnxExtras extends StatelessWidget {
  const _IntercomKnxExtras({
    required this.device,
    required this.onChanged,
    this.getToken,
  });

  final Map<String, dynamic> device;
  final VoidCallback onChanged;
  final Future<String?> Function()? getToken;

  @override
  Widget build(BuildContext context) {
    final o = device['intercom'];
    if (o is! Map<String, dynamic>) return const SizedBox.shrink();
    final doorbell = _ensureChildMap(o, 'doorbell');
    final release = _ensureChildMap(o, 'release');
    final doorbird = _ensureChildMap(o, 'doorbird');
    final kind = (o['kind'] as String?) ?? 'doorbird';
    const kinds = <String, String>{
      'doorbird': 'DoorBird',
      'twoN': '2N',
      'axis': 'Axis',
      'mobotix': 'Mobotix',
      'siedle': 'Siedle (SIP-modellen)',
      'comelit': 'Comelit (SIP-modellen)',
      'unifi': 'UniFi (meestal geen SIP)',
      'other': 'Overig SIP',
      'sip': 'SIP (legacy)',
    };
    final doorMode = (o['releaseMode'] as String?) ?? 'knx';
    final doorViaDoorbird = doorMode == 'doorbird';
    final doorViaHttp = doorMode == 'http';
    final rawAspect = (o['aspect'] as String?)?.trim() ?? '';
    final aspectSel =
        rawAspect == '4:3' || rawAspect == '16:9' ? rawAspect : 'auto';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text('Merk', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: kinds.containsKey(kind) ? kind : 'other',
          decoration: luxeFilledDecoration(),
          items: [
            for (final e in kinds.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) {
            if (v == null) return;
            o['kind'] = v;
            if (v == 'doorbird') {
              final rel = o['release'];
              final hasGa = rel is Map &&
                  (rel['ga'] as String?)?.trim().isNotEmpty == true;
              if (!hasGa && o['releaseMode'] != 'http') {
                o['releaseMode'] = 'doorbird';
              }
            }
            applyDoorbirdRtspHints(o);
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        Text(
          'RTSP met /mpeg/media.amp (zoals DoorBird) wordt automatisch als DoorBird herkend — ook zonder dit veld.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w400,
                color: LuxeColors.inkSoft,
              ),
        ),
        const SizedBox(height: 20),
        Text('Deur of poort openen',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          'De toetsencode uit stap 1 blijft werken. Kies hier alleen een andere manier.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w400,
                color: LuxeColors.inkSoft,
              ),
        ),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment<String>(value: 'knx', label: Text('KNX')),
            ButtonSegment<String>(value: 'doorbird', label: Text('DoorBird')),
            ButtonSegment<String>(value: 'http', label: Text('Webadres')),
          ],
          emptySelectionAllowed: false,
          showSelectedIcon: false,
          selected: {
            doorViaDoorbird
                ? 'doorbird'
                : doorViaHttp
                    ? 'http'
                    : 'knx',
          },
          onSelectionChanged: (Set<String> next) {
            if (next.isEmpty) return;
            o['releaseMode'] = next.first;
            onChanged();
          },
        ),
        const SizedBox(height: 12),
        if (!doorViaDoorbird && !doorViaHttp) ...[
          _BoundStrField(
            'ga',
            release,
            onChanged,
            labelOverride: 'KNX-adres',
            key: ValueKey('rel-ga-${device['id']}'),
          ),
          _BoundStrField(
            'pulseMs',
            release,
            onChanged,
            number: true,
            labelOverride: 'Pulsduur (milliseconden)',
            key: ValueKey('rel-pulse-${device['id']}'),
          ),
        ],
        if (doorViaDoorbird) ...[
          Text(
            'Leeg laten als gebruiker en wachtwoord al in het camerastream-adres staan.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w400,
                  color: LuxeColors.inkSoft,
                ),
          ),
          const SizedBox(height: 8),
          _BoundStrField(
            'host',
            doorbird,
            onChanged,
            labelOverride: 'IP-adres',
            key: ValueKey('dbird-host-${device['id']}'),
          ),
          _BoundStrField(
            'username',
            doorbird,
            onChanged,
            labelOverride: 'Gebruikersnaam',
            key: ValueKey('dbird-user-${device['id']}'),
          ),
          _BoundStrField(
            'password',
            doorbird,
            onChanged,
            labelOverride: 'Wachtwoord',
            key: ValueKey('dbird-pass-${device['id']}'),
          ),
          const SizedBox(height: 12),
          Text(
            'Relais',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text(
            'Geef elk relais een naam en icoon. Bij twee relais vraagt de app welke je wilt openen.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w400,
                  color: LuxeColors.inkSoft,
                ),
          ),
          const SizedBox(height: 8),
          DoorbirdRelaysEditor(intercom: o, onChanged: onChanged),
        ],
        if (doorViaHttp)
          _BoundStrField(
            'url',
            _ensureChildMap(o, 'httpRelease'),
            onChanged,
            labelOverride: 'Webadres',
            hintText: 'http://gebruiker:wachtwoord@192.168.1.50/...',
            key: ValueKey('http-url-${device['id']}'),
          ),
        if (getToken != null) ...[
          const SizedBox(height: 12),
          _IntercomTestReleaseButton(device: device, getToken: getToken!),
        ],
        const SizedBox(height: 20),
        Text('Beeld', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment<String>(value: 'auto', label: Text('Automatisch')),
            ButtonSegment<String>(value: '16:9', label: Text('Breedbeeld')),
            ButtonSegment<String>(value: '4:3', label: Text('4:3')),
          ],
          emptySelectionAllowed: false,
          showSelectedIcon: false,
          selected: {aspectSel},
          onSelectionChanged: (next) {
            if (next.isEmpty) return;
            if (next.first == 'auto') {
              o.remove('aspect');
            } else {
              o['aspect'] = next.first;
            }
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: const Text('Technisch'),
            subtitle: const Text(
              'Poort, certificaat, codec en aanbel-link. Alleen als het standaard niet werkt.',
            ),
            children: [
              _BoundStrField(
                'ga',
                doorbell,
                onChanged,
                labelOverride: 'Deurbel op de KNX-bus (optioneel)',
                key: ValueKey('db-${device['id']}'),
              ),
              if (doorViaDoorbird) ...[
                _BoundStrField(
                  'port',
                  doorbird,
                  onChanged,
                  number: true,
                  labelOverride: 'Poort (leeg = 80)',
                  emptyMeansRemove: true,
                  key: ValueKey('dbird-port-${device['id']}'),
                ),
                LuxeSwitchRow(
                  title: tr(context, 'Beveiligde verbinding (HTTPS)'),
                  value: doorbird['useTls'] == true,
                  onChanged: (v) {
                    doorbird['useTls'] = v;
                    onChanged();
                  },
                ),
                if (doorbird['useTls'] == true)
                  LuxeSwitchRow(
                    title: 'Eigen certificaat toestaan',
                    value: doorbird['insecureTls'] != false,
                    onChanged: (v) {
                      doorbird['insecureTls'] = v;
                      onChanged();
                    },
                  ),
              ],
              if (doorViaHttp) ...[
                _BoundStrField(
                  'method',
                  _ensureChildMap(o, 'httpRelease'),
                  onChanged,
                  labelOverride: 'Methode (GET of POST)',
                  key: ValueKey('http-method-${device['id']}'),
                ),
                _BoundStrField(
                  'body',
                  _ensureChildMap(o, 'httpRelease'),
                  onChanged,
                  labelOverride: 'Inhoud bij POST (optioneel)',
                  emptyMeansRemove: true,
                  key: ValueKey('http-body-${device['id']}'),
                ),
              ],
              const SizedBox(height: 12),
              const LuxeInfoHeading(
                title: 'Aanbel-link',
                infoTitle: 'Aanbel-link',
                infoBody:
                    'Alleen als het toestel zelf moet melden dat er gebeld wordt. Bij SIP hoeft dit niet.',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 6),
              SelectableText(
                'http://<server>:4000/api/webhooks/ring/${device['id'] ?? '<id>'}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
              _BoundStrField(
                'webhookPasscode',
                o,
                onChanged,
                labelOverride: 'Code achter die link (optioneel)',
                emptyMeansRemove: true,
                key: ValueKey('webhook-pc-${device['id']}'),
              ),
              _BoundStrField(
                'path',
                o,
                onChanged,
                labelOverride: 'Pad in de stream-url',
                emptyMeansRemove: true,
                key: ValueKey('path-${device['id']}'),
              ),
              _RtspDeviceExtra(
                device: device,
                nestedKey: 'intercom',
                includeRepublish: false,
                onChanged: onChanged,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ShadingLikeGaSection extends StatelessWidget {
  const _ShadingLikeGaSection({
    required this.device,
    required this.onChanged,
  });

  final Map<String, dynamic> device;
  final VoidCallback onChanged;

  Map<String, dynamic> _gaMap() {
    final ga = device['ga'];
    if (ga is Map<String, dynamic>) return ga;
    final m = <String, dynamic>{};
    device['ga'] = m;
    return m;
  }

  static const _fields = <(String key, String label, bool optional)>[
    ('up_down', 'Omhoog / omlaag (schrijven)', false),
    ('stop_step', 'Stop / stap (schrijven)', true),
    ('position', 'Positie % (schrijven)', true),
    ('position_status', 'Positie % status (lezen)', true),
    ('slat', 'Lamellen / tilt (schrijven)', true),
    ('slat_status', 'Lamellen status (lezen)', true),
    ('moving', 'Beweging actief (lezen, DPT 1)', true),
  ];

  @override
  Widget build(BuildContext context) {
    final ga = _gaMap();
    final isPosition = device['type'] == 'position_actuator';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isPosition
              ? 'Zelfde KNX-object als zonwering: percentage positie, '
                  'omhoog/omlaag/stop. Status-GA\'s zijn optioneel maar '
                  'aanbevolen voor live weergave in de app.'
              : 'KNX jaloezie / zonwering: schrijf- en leesadressen.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        for (final (fieldKey, label, optional) in _fields)
          _BoundStrField(
            fieldKey,
            ga,
            onChanged,
            key: ValueKey('ga-${device['id']}-$fieldKey'),
            labelOverride: optional ? '$label (optioneel)' : label,
            emptyMeansRemove: optional,
            gaSearch: true,
            gaDptHint: _gaDptHint(fieldKey),
          ),
      ],
    );
  }
}

/// Expected DPT per ga role, used to float matching addresses to the top of
/// the GA search picker.
String? _gaDptHint(String role) {
  const m = {
    'switch': 'DPT1.001',
    'switch_status': 'DPT1.001',
    'dim_value': 'DPT5.001',
    'dim_status': 'DPT5.001',
    'up_down': 'DPT1.008',
    'stop_step': 'DPT1.007',
    'position': 'DPT5.001',
    'position_status': 'DPT5.001',
    'slat': 'DPT5.001',
    'slat_status': 'DPT5.001',
    'setpoint': 'DPT9.001',
    'setpoint_status': 'DPT9.001',
    'actual_temp': 'DPT9.001',
  };
  return m[role];
}

class _SwitchActuatorIconSection extends StatelessWidget {
  const _SwitchActuatorIconSection({
    required this.device,
    required this.onChanged,
  });
  final Map<String, dynamic> device;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final raw = (device['icon'] as String?)?.trim() ?? '';
    final current = kSwitchActuatorIconLabels.containsKey(raw)
        ? raw
        : kSwitchActuatorDefaultIcon;
    final entries = kSwitchActuatorIconLabels.entries.toList();
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LuxeInfoHeading(
            title: 'Icoon',
            infoTitle: 'Icoon schakelaar',
            infoBody:
                'Kies wat dit apparaat voorstelt (stekker, pomp, klep, …). '
                'Geen lamp — dat hoort bij Licht.',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in entries)
                _SwitchActuatorIconChip(
                  iconKey: e.key,
                  label: tr(context, e.value),
                  selected: e.key == current,
                  onTap: () {
                    device['icon'] = e.key;
                    onChanged();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SwitchActuatorIconChip extends StatelessWidget {
  const _SwitchActuatorIconChip({
    required this.iconKey,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String iconKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final data = universalIconData(iconKey);
    final color = selected ? LuxeColors.brass : LuxeColors.ink;
    final glyph = universalIconGlyph(iconKey, size: 18, color: color) ??
        iconWidgetForData(data, size: 18, color: color);
    return Material(
      color: selected
          ? LuxeColors.brass.withValues(alpha: 0.14)
          : LuxeColors.surfaceDim.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? LuxeColors.brass : LuxeColors.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              glyph ?? Icon(data, size: 18, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: color,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LightLikeGaSection extends StatelessWidget {
  const _LightLikeGaSection({required this.device, required this.onChanged});
  final Map<String, dynamic> device;
  final VoidCallback onChanged;

  Map<String, dynamic> _gaMap() {
    final ga = device['ga'];
    if (ga is Map<String, dynamic>) return ga;
    final m = <String, dynamic>{};
    device['ga'] = m;
    return m;
  }

  static const _switchFields = <(String key, String label, bool optional)>[
    ('switch', 'Aan / uit (schrijven)', false),
    ('switch_status', 'Aan / uit status (lezen)', true),
  ];

  static const _dimmerFields = <(String key, String label, bool optional)>[
    ('switch', 'Aan / uit (schrijven)', false),
    ('switch_status', 'Aan / uit status (lezen)', true),
    ('dim_value', 'Dimwaarde % (schrijven)', false),
    ('dim_status', 'Dimwaarde status (lezen)', true),
  ];

  @override
  Widget build(BuildContext context) {
    final ga = _gaMap();
    final fields = device['type'] == 'light_dimmer' ? _dimmerFields : _switchFields;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (fieldKey, label, optional) in fields)
          _BoundStrField(
            fieldKey,
            ga,
            onChanged,
            key: ValueKey('ga-${device['id']}-$fieldKey'),
            labelOverride: optional ? '$label (optioneel)' : label,
            emptyMeansRemove: optional,
            gaSearch: true,
            gaDptHint: _gaDptHint(fieldKey),
          ),
      ],
    );
  }
}

class _NestedStringFields extends StatelessWidget {
  const _NestedStringFields({
    required this.label,
    required this.jsonKey,
    required this.device,
    required this.fields,
    required this.onChanged,
    this.intFields = const {},
  });
  final String label;
  final String jsonKey;
  final Map<String, dynamic> device;
  final List<String> fields;
  final Set<String> intFields;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final o = device[jsonKey];
    Map<String, dynamic> m;
    if (o is Map<String, dynamic>) {
      m = o;
    } else {
      m = {};
      device[jsonKey] = m;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(label, style: Theme.of(context).textTheme.titleSmall),
        for (final f in fields)
          _BoundStrField(f, m, onChanged, number: intFields.contains(f)),
      ],
    );
  }
}

/// Installer panel to define custom graphs of arbitrary group addresses.
/// Thermostats are logged automatically; this is for everything else
/// (e.g. power meters, humidity, CO₂, water usage).
class _LogsInstallerPanel extends StatelessWidget {
  const _LogsInstallerPanel({
    required this.logs,
    required this.uuid,
    required this.onChanged,
  });

  final List<Map<String, dynamic>> logs;
  final Uuid uuid;
  final VoidCallback onChanged;

  void _addLog() {
    logs.add({
      'id': 'log-${uuid.v4().substring(0, 8)}',
      'name': 'Nieuwe grafiek',
      'visibleToUsers': false,
      'entries': <Map<String, dynamic>>[],
    });
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const LuxeInfoHeading(
          title: 'Logs / grafieken',
          infoTitle: 'Logs / grafieken',
          infoBody:
              'Maak grafieken van groepsadressen. Waarden worden op de server '
              'gelogd zodra ze veranderen (numerieke DPT\'s, ongeveer 90 dagen bewaard). '
              'Zet een grafiek aan voor gebruikers om hem onder Systemen, Grafieken '
              'te tonen.\n\n'
              'Thermostaten worden automatisch gelogd (gemeten en ingestelde '
              'temperatuur) en hoeven hier niet te worden toegevoegd.',
        ),
        const SizedBox(height: 20),
        if (logs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              tr(context, 'Nog geen eigen logs aangemaakt.'),
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Colors.black45),
            ),
          ),
        for (var i = 0; i < logs.length; i++)
          _LogCard(
            key: ObjectKey(logs[i]),
            log: logs[i],
            onChanged: onChanged,
            onDelete: () {
              logs.removeAt(i);
              onChanged();
            },
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _addLog,
            icon: const Icon(Icons.add),
            label: Text(tr(context, 'Log toevoegen')),
          ),
        ),
      ],
    );
  }
}

class _LogCard extends StatelessWidget {
  const _LogCard({
    super.key,
    required this.log,
    required this.onChanged,
    required this.onDelete,
  });

  final Map<String, dynamic> log;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  List<Map<String, dynamic>> _entries() {
    final e = log['entries'];
    if (e is! List) {
      log['entries'] = <Map<String, dynamic>>[];
    }
    return (log['entries'] as List).cast<Map<String, dynamic>>();
  }

  void _addEntry() {
    _entries().add({'ga': '', 'label': '', 'unit': ''});
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries();
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.show_chart_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    (log['name'] as String?)?.trim().isNotEmpty == true
                        ? log['name'] as String
                        : 'Log',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: tr(context, 'Log verwijderen'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: onDelete,
                ),
              ],
            ),
            const SizedBox(height: 8),
            _BoundStrField(
              'name',
              log,
              onChanged,
              labelOverride: 'Naam',
              hintText: 'bijv. Verbruik woonkamer',
            ),
            LuxeSwitchRow(
              title: tr(context, 'Zichtbaar voor gebruikers'),
              subtitle:
                  'Anders alleen in de technische configuratie en voor de installer.',
              value: log['visibleToUsers'] == true,
              onChanged: (v) {
                log['visibleToUsers'] = v;
                onChanged();
              },
            ),
            const SizedBox(height: 8),
            Text(
              'Groepsadressen',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Voeg minstens één groepsadres toe.',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: Colors.black45),
                ),
              ),
            for (var i = 0; i < entries.length; i++)
              _LogEntryRow(
                key: ObjectKey(entries[i]),
                index: i,
                entry: entries[i],
                onChanged: onChanged,
                onDelete: () {
                  entries.removeAt(i);
                  onChanged();
                },
              ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _addEntry,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Groepsadres toevoegen'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LogEntryRow extends StatelessWidget {
  const _LogEntryRow({
    super.key,
    required this.index,
    required this.entry,
    required this.onChanged,
    required this.onDelete,
  });

  final int index;
  final Map<String, dynamic> entry;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.black12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Adres ${index + 1}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              IconButton(
                tooltip: 'Verwijderen',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 18),
                onPressed: onDelete,
              ),
            ],
          ),
          _BoundStrField(
            'ga',
            entry,
            onChanged,
            labelOverride: 'Groepsadres',
            hintText: 'bijv. 3/1/5',
          ),
          _BoundStrField(
            'label',
            entry,
            onChanged,
            labelOverride: 'Naam in grafiek',
            hintText: 'bijv. Vermogen',
          ),
          _BoundStrField(
            'unit',
            entry,
            onChanged,
            labelOverride: 'Eenheid (optioneel)',
            hintText: '°C, %, W, kWh …',
            emptyMeansRemove: true,
          ),
        ],
      ),
    );
  }
}

/// Small pill shown in the sidebar to indicate whether an integration is
/// enabled or disabled, so the installer can see the status at a glance.
class _IntegrationBadge extends StatelessWidget {
  const _IntegrationBadge({required this.enabled});
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: enabled
            ? Colors.green.shade50
            : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: enabled
              ? Colors.green.shade300
              : Colors.grey.shade300,
        ),
      ),
      child: Text(
        enabled ? 'AAN' : 'UIT',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: enabled ? Colors.green.shade700 : Colors.grey.shade500,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Satel alarm installer panel
// ---------------------------------------------------------------------------

class _SatelInstallerPanel extends ConsumerWidget {
  const _SatelInstallerPanel({
    this.house,
    this.onEnabledChanged,
    this.onPartitionsSaved,
  });

  final Map<String, dynamic>? house;
  final ValueChanged<bool>? onEnabledChanged;
  final ValueChanged<List<SatelPartitionConfig>>? onPartitionsSaved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabledAsync = ref.watch(satelEnabledProvider);
    final enabled = enabledAsync.value ?? false;
    final loading = enabledAsync.isLoading;

    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 36),
      children: [
        LuxeListCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LuxeSectionTitle(
                icon: Icons.security_outlined,
                title: 'Satel alarm',
                trailing: LuxeInfoIconButton(
                  title: 'Satel',
                  body:
                      'Koppeling met een Satel INTEGRA via ETHM-1 / INT-ETHER. '
                      'Zet aan, vul IP-adres en poort in (standaard 7094). '
                      'Partities, zones én uitgangen (vaak deuren) kun je uitlezen; '
                      'kamers en bevestiging koppel je zelf.',
                ),
              ),
              if (loading)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else
                LuxeSwitchRow(
                  title: 'Integratie',
                  subtitle: tr(context, 'Aanzetten schakelt het KNX-alarm uit.'),
                  value: enabled,
                  onChanged: (v) async {
                    // Eerst in _house — anders blijft AAN-badge uit en wist
                    // header-Opslaan enabled weer uit house.json.
                    onEnabledChanged?.call(v);
                    final ok = await ref
                        .read(satelEnabledProvider.notifier)
                        .setEnabled(v);
                    if (!context.mounted) return;
                    if (!ok) {
                      onEnabledChanged?.call(!v);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            v
                                ? 'Satel aanzetten mislukt — opnieuw proberen.'
                                : 'Satel uitzetten mislukt — opnieuw proberen.',
                          ),
                          backgroundColor: Colors.red.shade800,
                        ),
                      );
                    }
                  },
                ),
              if (enabled) ...[
                const SizedBox(height: 8),
                _SatelConnectionCard(),
              ],
            ],
          ),
        ),
        if (enabled) ...[
          LuxeListCard(child: _SatelLiveStatus()),
          LuxeListCard(child: _SatelDiscoverCard()),
          LuxeListCard(
            child: _SatelPartitionsCard(onSaved: onPartitionsSaved),
          ),
          LuxeListCard(child: _SatelZonesCard(house: house)),
          LuxeListCard(child: _SatelOutputsCard(house: house)),
          LuxeListCard(child: _SatelEncryptionCard()),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// ETHM-1 / INT-ETHER connection
// ---------------------------------------------------------------------------

InputDecoration _satelCellDeco() => luxeFilledDecoration().copyWith(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    );

/// Rooms from the installer house being edited (incl. not-yet-saved rooms).
List<({String id, String label})> satelRoomOptionsFromHouse(
  Map<String, dynamic>? house,
) {
  if (house == null) return const [];
  final floors = house['floors'];
  if (floors is! List) return const [];
  final out = <({String id, String label})>[];
  for (final f in floors) {
    if (f is! Map) continue;
    final floorName = '${f['name'] ?? ''}'.trim();
    final rooms = f['rooms'];
    if (rooms is! List) continue;
    for (final r in rooms) {
      if (r is! Map) continue;
      final id = '${r['id'] ?? ''}'.trim();
      final name = '${r['name'] ?? ''}'.trim();
      if (id.isEmpty) continue;
      out.add((
        id: id,
        label: floorName.isEmpty ? name : '$name · $floorName',
      ));
    }
  }
  return out;
}

class _SatelTableHeader extends StatelessWidget {
  const _SatelTableHeader(this.cells);
  final List<({String label, int flex, double? width})> cells;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            if (cells[i].width != null)
              SizedBox(
                width: cells[i].width,
                child: Text(tr(context, cells[i].label), style: style),
              )
            else
              Expanded(
                flex: cells[i].flex,
                child: Text(tr(context, cells[i].label), style: style),
              ),
          ],
        ],
      ),
    );
  }
}

class _SatelConnectionCard extends ConsumerStatefulWidget {
  @override
  ConsumerState<_SatelConnectionCard> createState() =>
      _SatelConnectionCardState();
}

class _SatelConnectionCardState extends ConsumerState<_SatelConnectionCard> {
  final _hostCtrl = TextEditingController();
  final _portCtrl = TextEditingController();
  bool _loaded = false;
  bool _saving = false;
  String? _error;
  String? _success;

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  void _publishDraft() {
    final port = int.tryParse(_portCtrl.text.trim()) ?? 7094;
    ref.read(satelConnectionDraftProvider.notifier).set(
          SatelConnectionDraft(host: _hostCtrl.text.trim(), port: port),
        );
  }

  void _fillFrom(SatelServiceConfig? cfg) {
    if (_loaded) return;
    _hostCtrl.text = cfg?.host ?? '';
    _portCtrl.text = '${cfg?.port ?? 7094}';
    _loaded = true;
    _publishDraft();
  }

  Future<void> _save() async {
    final host = _hostCtrl.text.trim();
    if (host.isEmpty) {
      setState(() {
        _error = 'Vul het IP-adres van de ETHM-1 in.';
        _success = null;
      });
      return;
    }
    final port = int.tryParse(_portCtrl.text.trim()) ?? 0;
    if (port < 1 || port > 65535) {
      setState(() {
        _error = 'Poort moet tussen 1 en 65535 liggen (standaard 7094).';
        _success = null;
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _success = null;
    });
    _publishDraft();
    final token = ref.read(satelSessionTokenProvider);
    // Deze knop heet ook Opslaan en staat boven de knoptekst. Alleen het
    // ETHM-adres bewaren liet een gewijzigde paneelknop ongeschreven.
    final flushedParts = ref.read(satelPartitionsFlushProvider).flush?.call();
    final satelParts =
        flushedParts ?? ref.read(satelPartitionsDraftProvider);
    if (satelParts != null) {
      final partResult = await saveSatelPartitions(satelParts, token: token);
      if (!mounted) return;
      if (!partResult.ok) {
        setState(() {
          _saving = false;
          _error = partResult.error ?? 'Knoppen opslaan mislukt.';
          _success = null;
        });
        return;
      }
    }
    final result = await saveSatelConnection(
      host: host,
      port: port,
      token: token,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (result.ok) {
        _success = satelParts == null
            ? 'Opgeslagen. De koppeling wordt opnieuw opgezet.'
            : 'Opgeslagen. Koppeling en knoptekst zijn bewaard.';
        ref.invalidate(satelServiceConfigProvider);
        ref.invalidate(satelStatusProvider);
        ref.invalidate(satelMainConfigProvider);
      } else {
        _error = result.error ?? 'Opslaan mislukt.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cfgAsync = ref.watch(satelServiceConfigProvider);
    cfgAsync.whenData(_fillFrom);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LuxeSectionTitle(
          icon: Icons.lan_outlined,
          title: 'ETHM-1 / INT-ETHER',
          trailing: LuxeInfoIconButton(
            title: 'ETHM-1',
            body:
                'IP-adres van de ETHM-1 of INT-ETHER in hetzelfde netwerk als de Archie OS server. '
                'Integratiepoort is meestal 7094 (DLOADX: Integratie).',
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const LuxeFieldLabel('IP-adres'),
                  TextField(
                    controller: _hostCtrl,
                    keyboardType: TextInputType.url,
                    decoration: luxeFilledDecoration(),
                    onChanged: (_) => _publishDraft(),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 120,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const LuxeFieldLabel('Poort'),
                  TextField(
                    controller: _portCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    decoration: luxeFilledDecoration(),
                    onChanged: (_) => _publishDraft(),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!,
              style: TextStyle(color: LuxeColors.danger, fontSize: 12)),
        ],
        if (_success != null) ...[
          const SizedBox(height: 8),
          Text(_success!,
              style: TextStyle(color: LuxeColors.inkSoft, fontSize: 12)),
        ],
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: LuxePrimaryButton(
            label: 'Opslaan',
            icon: Icons.save_outlined,
            busy: _saving,
            onPressed: _save,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Panel name dump (DLOADX via ETHM-1 0xEE)
// ---------------------------------------------------------------------------

class _SatelDiscoverCard extends ConsumerStatefulWidget {
  @override
  ConsumerState<_SatelDiscoverCard> createState() => _SatelDiscoverCardState();
}

class _SatelDiscoverCardState extends ConsumerState<_SatelDiscoverCard> {
  bool _busy = false;
  String? _error;
  String? _ok;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _error = null;
      _ok = null;
    });
    final result =
        await discoverSatelPanel(token: ref.read(satelSessionTokenProvider));
    if (!mounted) return;
    if (!result.ok || result.data == null) {
      setState(() {
        _busy = false;
        _error = result.error ?? 'Uitlezen mislukt.';
      });
      return;
    }
    final data = result.data!;
    ref.read(satelDiscoverImportProvider.notifier).publish(data);
    setState(() {
      _busy = false;
      _ok =
          '${data.partitions.length} partities, ${data.zones.length} zones, '
          '${data.outputs.length} uitgangen. '
          'Druk op Opslaan (Partities, Zones of bovenin) om te bewaren.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final connected = ref.watch(satelStatusProvider).connected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LuxeSectionTitle(
          icon: Icons.download_outlined,
          title: 'Uitlezen alarmcentrale',
          trailing: LuxeInfoIconButton(
            title: 'Uitlezen alarmcentrale',
            body:
                'Haalt partities, zones en uitgangen tot het maximum van het '
                'paneel. Integra 64 tot 64, Integra 128 tot 128. Alleen wat in '
                'DLOADX echt in gebruik is: een zone met een eigen naam en '
                'een partitie, een uitgang met een functie. Fabrieksnamen '
                'zoals Zone 17 blijven weg. Type volgt uit de programmeernaam '
                '(PIR, MC, deur, …). Kamers koppel je zelf. Opnieuw uitlezen '
                'ruimt ghost-zones op; daarna één keer Opslaan '
                '(knoppen + zones + uitgangen).',
          ),
        ),
        if (!connected) ...[
          Text(
            'Eerst ETHM-1 verbinden (IP-adres opslaan). Kan tot een minuut duren.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: LuxePrimaryButton(
            label: _busy ? 'Uitlezen…' : 'Uitlezen alarmcentrale',
            icon: Icons.download_outlined,
            busy: _busy,
            onPressed: _run,
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!,
              style: TextStyle(color: LuxeColors.danger, fontSize: 12)),
        ],
        if (_ok != null) ...[
          const SizedBox(height: 8),
          Text(_ok!,
              style: TextStyle(color: LuxeColors.inkSoft, fontSize: 12)),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Partitions editor
// ---------------------------------------------------------------------------

class _SatelPartitionsCard extends ConsumerStatefulWidget {
  const _SatelPartitionsCard({this.onSaved});

  /// Keeps the parent house.json draft in sync so header Opslaan cannot
  /// overwrite a successful partition Opslaan with stale memory.
  final ValueChanged<List<SatelPartitionConfig>>? onSaved;

  @override
  ConsumerState<_SatelPartitionsCard> createState() =>
      _SatelPartitionsCardState();
}

class _SatelPartitionsCardState extends ConsumerState<_SatelPartitionsCard> {
  List<SatelPartitionConfig>? _local; // null = not yet loaded / editing
  bool _saving = false;
  bool _reloading = false;
  String? _error;
  String? _info;
  int _formEpoch = 0;
  int _appliedImportSeq = 0;
  int _loadGen = 0;
  final Map<int, GlobalKey<_PartitionEditorCardState>> _editorKeys = {};

  late final SatelPartitionsFlush _flushSlot;

  @override
  void initState() {
    super.initState();
    _flushSlot = ref.read(satelPartitionsFlushProvider);
    // Load after first frame so providers are ready.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    if (_flushSlot.flush == _flushAndPublish) _flushSlot.flush = null;
    super.dispose();
  }

  List<SatelPartitionConfig>? _flushAndPublish() {
    if (_local == null) return null;
    final snap = _flushEditors();
    _publishDraft(snap);
    return snap;
  }

  List<SatelPartitionConfig> _flushEditors() {
    final list = _local;
    if (list == null) return const [];
    return [
      for (final p in list)
        _editorKeys[p.number]?.currentState?.snapshot() ?? p,
    ];
  }

  bool _applyImport(SatelDiscoverResult data) {
    if (_local == null) return false;
    setState(() {
      _formEpoch++;
      _local = mergeImportedSatelPartitions(_local!, data.partitions);
      final names = data.partitions
          .map((p) => p.name.trim().isEmpty ? 'Partitie ${p.number}' : p.name.trim())
          .join(', ');
      _info =
          '${data.partitions.length} partities uit alarmcentrale'
          '${names.isEmpty ? '' : ' ($names)'}. '
          'Namen uit DLOADX zijn bijgewerkt; knoppen blijven staan. '
          'Nog Opslaan om te bewaren.';
      _error = null;
    });
    return true;
  }

  /// [fromServerOnly]: negeer tijdelijke uitlees-import (echte Herladen).
  Future<void> _load({bool fromServerOnly = false}) async {
    final gen = ++_loadGen;
    setState(() {
      _reloading = true;
      _error = null;
      _info = fromServerOnly ? 'Herladen…' : null;
    });
    try {
      if (fromServerOnly) {
        // Weg met tijdelijke uitlees-buffer — Herladen = wat op de server staat.
        ref.read(satelDiscoverImportProvider.notifier).clear();
        _appliedImportSeq = 0;
      }

      // Forceer verse HTTP: refresh i.p.v. cached FutureProvider-waarde.
      final mainFut = ref.refresh(satelMainConfigProvider.future);
      // Service hangt van main af — pas daarna refreshen.
      final mainCfg = await mainFut;
      if (!mounted || gen != _loadGen) return;
      final svc = await ref.refresh(satelServiceConfigProvider.future);
      if (!mounted || gen != _loadGen) return;

      final svcByNum = {
        for (final p in (svc?.partitions ?? const [])) p.number: p
      };

      final mainParts = mainCfg.partitions;
      final svcParts = svc?.partitions ?? const <SatelPartitionConfig>[];
      final base = mainParts.isNotEmpty
          ? mainParts
          : (svcParts.isEmpty || satelPartitionsArePlaceholder(svcParts)
              ? const <SatelPartitionConfig>[]
              : svcParts);

      var merged = base.map((p) {
        final svc = svcByNum[p.number];
        final name = satelSanitizedPartitionName(
          p.name,
          p.number,
          fallback: svc?.name,
        );
        return p.copyWith(
          name: name,
          armModes: pickSatelArmModes(
            main: p.armModes,
            service: svc?.armModes,
          ),
        );
      }).toList();

      if (!fromServerOnly) {
        final import = ref.read(satelDiscoverImportProvider);
        if (import != null) {
          merged = mergeImportedSatelPartitions(merged, import.data.partitions);
          _appliedImportSeq = import.seq;
        }
      }

      if (!mounted || gen != _loadGen) return;
      final info = merged.isEmpty
          ? (fromServerOnly
              ? 'Geen opgeslagen partities. Gebruik Uitlezen alarmcentrale, '
                  'daarna Opslaan.'
              : 'Geen partities. Gebruik Uitlezen alarmcentrale.')
          : (fromServerOnly
              ? (merged.length == 1
                  ? '1 partitie herladen van server.'
                  : '${merged.length} partities herladen van server.')
              : null);
      setState(() {
        _formEpoch++;
        _local = merged;
        _reloading = false;
        _info = info;
        _error = null;
      });
      ref.read(satelPartitionsDraftProvider.notifier).set(merged);
      if (fromServerOnly && mounted) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.showSnackBar(
          SnackBar(
            content: Text(info ?? 'Herladen klaar.'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (!mounted || gen != _loadGen) return;
      setState(() {
        _reloading = false;
        _error = 'Herladen mislukt: $e';
        _info = null;
      });
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.showSnackBar(
        SnackBar(
          content: Text('Herladen mislukt: $e'),
          duration: const Duration(seconds: 4),
        ),
      );
    } finally {
      // Superseded loads must not clear the winner's busy flag.
      if (mounted && gen == _loadGen && _reloading) {
        setState(() => _reloading = false);
      }
    }
  }

  void _publishDraft([List<SatelPartitionConfig>? list]) {
    final snap = list ?? _flushEditors();
    ref.read(satelPartitionsDraftProvider.notifier).set(snap);
  }

  Future<void> _save() async {
    if (_local == null) return;
    setState(() {
      _saving = true;
      _error = null;
      _info = null;
    });
    final token = ref.read(satelSessionTokenProvider);
    // Flush TextFields first — knoptekst must not be what gets persisted as name.
    final snapshot = _flushEditors();
    setState(() => _local = snapshot);
    _publishDraft(snapshot);
    final result = await saveSatelPartitions(snapshot, token: token);
    if (!mounted) return;
    if (!result.ok) {
      setState(() {
        _saving = false;
        _error = result.error ?? 'Onbekende fout';
      });
      return;
    }
    // Uitlees-buffer weg: Herladen moet daarna de opgeslagen server tonen.
    ref.read(satelDiscoverImportProvider.notifier).clear();
    _appliedImportSeq = 0;
    widget.onSaved?.call(snapshot);
    ref.invalidate(satelMainConfigProvider);
    ref.invalidate(satelServiceConfigProvider);
    // Same gesture: also persist zones + outputs (one Opslaan).
    ref.read(satelZonesSaveRequestProvider.notifier).bump();
    ref.read(satelOutputsSaveRequestProvider.notifier).bump();
    setState(() {
      _saving = false;
      final knoppen = [
        for (final p in snapshot)
          for (final m in p.armModes)
            if (m.name.trim().isNotEmpty) m.name.trim(),
      ].join(', ');
      _info = result.warning ??
          (knoppen.isEmpty
              ? (snapshot.length == 1
                  ? 'Opgeslagen (1 partitie + zones/uitgangen).'
                  : 'Opgeslagen (${snapshot.length} partities + zones/uitgangen).')
              : 'Opgeslagen. Knoptekst: $knoppen');
      _error = null;
    });
  }

  void _add() {
    setState(() {
      final next = (_local!.isEmpty
              ? 0
              : _local!.map((p) => p.number).reduce((a, b) => a > b ? a : b)) +
          1;
      if (next > 32) return;
      _local!.add(SatelPartitionConfig(
        number: next,
        name: 'Partitie $next',
        armModes: kDefaultSatelArmModes,
      ));
    });
  }

  void _remove(int i) {
    setState(() {
      final gone = _local![i].number;
      _local!.removeAt(i);
      for (var j = 0; j < _local!.length; j++) {
        final p = _local![j];
        if (p.followPartition == gone) {
          _local![j] = p.copyWith(visible: true, clearFollowPartition: true);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = _local;
    ref.read(satelPartitionsFlushProvider).flush = _flushAndPublish;

    ref.listen<int>(satelInstallerReloadProvider, (prev, next) {
      if (prev == null || prev == next) return;
      _load(fromServerOnly: true);
    });

    // Zones-Opslaan / header → zelfde pad als deze knop.
    ref.listen<int>(satelFullSaveRequestProvider, (prev, next) {
      if (prev == null || prev == next) return;
      if (_local == null || _saving || _reloading) return;
      _save();
    });

    ref.listen<SatelDiscoverImport?>(satelDiscoverImportProvider, (prev, next) {
      if (next == null || next.seq == _appliedImportSeq) return;
      if (_reloading || _saving) return;
      final seq = next.seq;
      final data = next.data;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Herladen may have cleared the buffer after this callback was queued.
        final current = ref.read(satelDiscoverImportProvider);
        if (current == null || current.seq != seq) return;
        if (_reloading || _saving) return;
        if (_applyImport(data)) {
          _appliedImportSeq = seq;
          _publishDraft();
        }
      });
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LuxeSectionTitle(
          icon: Icons.shield_outlined,
          title: 'Partities',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LuxeInfoIconButton(
                title: 'Partities & knoppen',
                body:
                    'Uitlezen haalt bloknamen uit de centrale en werkt ze bij. '
                    'Per partitie: knoptekst = label op het bedienpaneel, '
                    'gekoppeld aan Satel-modus 0–3 (DLOADX).\n'
                    'Uitschakelen verschijnt automatisch als de partitie aan '
                    'staat — die hoef je hier niet te configureren.\n'
                    'Elke Opslaan-knop (hier, bij Zones, of bovenin) bewaart '
                    'partities + knoppen + zones.\n'
                    'Met meerdere gebouwen: chips = waar de partitie zichtbaar '
                    'is (geen selectie = alle gebouwen).\n'
                    'Oog uit: de partitie verdwijnt uit de app, maar schakelt '
                    'mee met de gekozen hoofdpartitie (zelfde inschakelmodus). '
                    'Alarm en vertraging van de verborgen partitie verschijnen '
                    'op die hoofdpartitie.',
              ),
              if (list != null)
                TextButton.icon(
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(tr(context, 'Toevoegen')),
                  onPressed:
                      (_reloading || list.length >= 32) ? null : _add,
                ),
            ],
          ),
        ),
        if (list == null || (_reloading && list.isEmpty))
          Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (list.isEmpty)
          Text(
            'Geen partities. Gebruik Uitlezen alarmcentrale, daarna Opslaan.',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else ...[
          Text(
            'Knoptekst = naam op het bedienpaneel. Uitschakelen staat daar '
            'automatisch bij als iets is ingeschakeld.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: LuxeColors.inkSoft,
                ),
          ),
          if (ref.watch(configProvider).value?.usesBuildings == true) ...[
            const SizedBox(height: 4),
            Text(
              'Gebouw-chips: geen selectie = zichtbaar in alle gebouwen.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: LuxeColors.inkSoft,
                  ),
            ),
          ],
          const SizedBox(height: 12),
          ..._partitionEditors(
            list,
            buildings: () {
              final houseCfg = ref.watch(configProvider).value;
              if (houseCfg == null || !houseCfg.usesBuildings) {
                return const <Building>[];
              }
              return houseCfg.buildings;
            }(),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!,
              style: TextStyle(color: LuxeColors.danger, fontSize: 12)),
        ],
        if (_info != null) ...[
          const SizedBox(height: 8),
          Text(_info!,
              style: TextStyle(color: LuxeColors.inkSoft, fontSize: 12)),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            LuxePrimaryButton(
              label: 'Opslaan',
              icon: Icons.save_outlined,
              busy: _saving,
              onPressed:
                  (list == null || _saving || _reloading) ? null : _save,
            ),
            TextButton.icon(
              onPressed: _reloading || _saving
                  ? null
                  : () => _load(fromServerOnly: true),
              icon: _reloading
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh, size: 16),
              label: Text(
                tr(context, _reloading ? 'Herladen…' : 'Herladen'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _partitionEditors(
    List<SatelPartitionConfig> list, {
    required List<Building> buildings,
  }) {
    return [
      for (var i = 0; i < list.length; i++)
        Padding(
          key: ValueKey('satel-p-$_formEpoch-${list[i].number}-$i'),
          padding: const EdgeInsets.only(bottom: 14),
          child: _PartitionEditorCard(
            key: _editorKeys.putIfAbsent(
              list[i].number,
              () => GlobalKey<_PartitionEditorCardState>(),
            ),
            revision: _formEpoch,
            partition: list[i],
            siblings: list,
            buildings: buildings,
            enabled: !_reloading && !_saving,
            onChanged: (next) {
              final prevNum = _local![i].number;
              setState(() {
                _local![i] = next;
                if (next.number != prevNum) {
                  for (var j = 0; j < _local!.length; j++) {
                    if (j == i) continue;
                    final p = _local![j];
                    if (p.followPartition == prevNum) {
                      _local![j] = p.copyWith(followPartition: next.number);
                    }
                  }
                }
              });
              _publishDraft([
                for (var j = 0; j < _local!.length; j++)
                  if (j == i)
                    next
                  else
                    () {
                      final stored = _local![j];
                      final snap = _editorKeys[stored.number]
                              ?.currentState
                              ?.snapshot() ??
                          stored;
                      return snap.copyWith(
                        visible: stored.visible,
                        followPartition: stored.followPartition,
                        clearFollowPartition: stored.followPartition == null,
                      );
                    }(),
              ]);
            },
            onRemove: () {
              _remove(i);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _publishDraft();
              });
            },
          ),
        ),
    ];
  }
}

/// Eén partitie: nr/naam + configureerbare bedienpaneel-knoppen.
///
/// Uses [TextEditingController]s so knoptekst edits cannot leak into the
/// partitienaam (initialValue + rebuild used to mix those fields).
class _PartitionEditorCard extends StatefulWidget {
  const _PartitionEditorCard({
    super.key,
    required this.revision,
    required this.partition,
    required this.siblings,
    required this.buildings,
    required this.enabled,
    required this.onChanged,
    required this.onRemove,
  });

  /// Bumps on Herladen/Uitlezen — only then controllers re-sync from model.
  final int revision;
  final SatelPartitionConfig partition;
  final List<SatelPartitionConfig> siblings;
  /// Leeg als het huis geen multi-gebouw heeft.
  final List<Building> buildings;
  final bool enabled;
  final ValueChanged<SatelPartitionConfig> onChanged;
  final VoidCallback onRemove;

  @override
  State<_PartitionEditorCard> createState() => _PartitionEditorCardState();
}

class _PartitionEditorCardState extends State<_PartitionEditorCard> {
  late TextEditingController _numCtrl;
  late TextEditingController _nameCtrl;
  late List<TextEditingController> _btnCtrls;
  late List<int> _btnModes;
  late List<bool> _btnQuiet;
  int _syncedRevision = -1;

  SatelPartitionConfig get _p => widget.partition;

  @override
  void initState() {
    super.initState();
    _numCtrl = TextEditingController();
    _nameCtrl = TextEditingController();
    _btnCtrls = [];
    _btnModes = [];
    _btnQuiet = [];
    _syncFromPartition(force: true);
  }

  @override
  void didUpdateWidget(covariant _PartitionEditorCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision ||
        oldWidget.partition.number != widget.partition.number) {
      _syncFromPartition(force: true);
      return;
    }
    // Arm-mode list length changed (add/remove knop) — rebuild button ctrls
    // without touching the partition name controller.
    if (oldWidget.partition.armModes.length != _p.armModes.length) {
      _syncButtonsFromPartition();
    } else {
      for (var i = 0; i < _p.armModes.length && i < _btnModes.length; i++) {
        if (_btnModes[i] != _p.armModes[i].mode) {
          _btnModes[i] = _p.armModes[i].mode;
          if (_btnCtrls[i].text != _p.armModes[i].name) {
            _btnCtrls[i].text = _p.armModes[i].name;
          }
        }
        if (i < _btnQuiet.length &&
            _btnQuiet[i] != _p.armModes[i].quietExit) {
          _btnQuiet[i] = _p.armModes[i].quietExit;
        }
      }
    }
  }

  void _syncFromPartition({bool force = false}) {
    if (!force && _syncedRevision == widget.revision) return;
    _syncedRevision = widget.revision;
    _numCtrl.text = '${_p.number}';
    _nameCtrl.text = _p.name;
    _syncButtonsFromPartition();
  }

  void _syncButtonsFromPartition() {
    for (final c in _btnCtrls) {
      c.dispose();
    }
    _btnModes = [for (final m in _p.armModes) m.mode];
    _btnQuiet = [for (final m in _p.armModes) m.quietExit];
    _btnCtrls = [
      for (final m in _p.armModes) TextEditingController(text: m.name),
    ];
  }

  @override
  void dispose() {
    _numCtrl.dispose();
    _nameCtrl.dispose();
    for (final c in _btnCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  List<SatelArmMode> _modesFromCtrls() => [
        for (var i = 0; i < _btnCtrls.length; i++)
          SatelArmMode(
            mode: _btnModes[i],
            name: _btnCtrls[i].text,
            quietExit: i < _btnQuiet.length
                ? _btnQuiet[i]
                : satelArmModeDefaultQuietExit(_btnModes[i]),
          ),
      ];

  /// Flush text fields into a config snapshot (call before Opslaan).
  SatelPartitionConfig snapshot() {
    final n = int.tryParse(_numCtrl.text.trim());
    return SatelPartitionConfig(
      number: (n != null && n >= 1 && n <= 32) ? n : _p.number,
      name: _nameCtrl.text,
      armModes: _modesFromCtrls(),
      buildingIds: _p.buildingIds,
      visible: _p.visible,
      followPartition: _p.visible ? null : _p.followPartition,
    );
  }

  void _emit({
    int? number,
    String? name,
    List<SatelArmMode>? armModes,
    List<String>? buildingIds,
    bool? visible,
    int? followPartition,
    bool clearFollowPartition = false,
  }) {
    final nextVisible = visible ?? _p.visible;
    widget.onChanged(
      SatelPartitionConfig(
        number: number ?? _p.number,
        // Always take the name field — knoptekst must never replace it.
        name: name ?? _nameCtrl.text,
        armModes: armModes ?? _modesFromCtrls(),
        buildingIds: buildingIds ?? _p.buildingIds,
        visible: nextVisible,
        followPartition: nextVisible || clearFollowPartition
            ? null
            : (followPartition ?? _p.followPartition),
      ),
    );
  }

  List<SatelPartitionConfig> get _followTargets => [
        for (final p in widget.siblings)
          if (p.number != _p.number && p.visible) p,
      ];

  void _toggleVisible() {
    if (_p.visible) {
      final targets = _followTargets;
      if (targets.isEmpty) return;
      final follow = targets.any((p) => p.number == _p.followPartition)
          ? _p.followPartition
          : targets.first.number;
      _emit(visible: false, followPartition: follow);
      return;
    }
    _emit(visible: true, clearFollowPartition: true);
  }

  void _toggleBuilding(String id, bool on) {
    final next = [..._p.buildingIds];
    if (on) {
      if (!next.contains(id)) next.add(id);
    } else {
      next.remove(id);
    }
    _emit(buildingIds: next);
  }

  @override
  Widget build(BuildContext context) {
    final modes = _modesFromCtrls();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      decoration: BoxDecoration(
        color: LuxeColors.surfaceDim,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: LuxeColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 56,
                child: TextFormField(
                  controller: _numCtrl,
                  enabled: widget.enabled,
                  keyboardType: TextInputType.number,
                  decoration: _satelCellDeco().copyWith(labelText: 'Nr.'),
                  onChanged: (v) {
                    final n = int.tryParse(v);
                    if (n != null && n >= 1 && n <= 32) {
                      _emit(number: n);
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _nameCtrl,
                  enabled: widget.enabled,
                  decoration: _satelCellDeco().copyWith(
                    labelText: 'Partitienaam',
                  ),
                  onChanged: (v) => _emit(name: v),
                ),
              ),
              IconButton(
                tooltip: tr(
                  context,
                  _p.visible ? 'Zichtbaar in de app' : 'Verborgen in de app',
                ),
                icon: Icon(
                  _p.visible
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 18,
                ),
                color: _p.visible ? LuxeColors.inkSoft : LuxeColors.inkFaint,
                onPressed: !widget.enabled ||
                        (_p.visible && _followTargets.isEmpty)
                    ? null
                    : _toggleVisible,
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 18),
                color: LuxeColors.inkSoft,
                tooltip: tr(context, 'Partitie verwijderen'),
                onPressed: widget.enabled ? widget.onRemove : null,
              ),
            ],
          ),
          if (!_p.visible) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              key: ValueKey(
                'satel-follow-${_p.number}-${_p.followPartition}',
              ),
              initialValue: _followTargets.any((p) => p.number == _p.followPartition)
                  ? _p.followPartition
                  : null,
              isExpanded: true,
              decoration: _satelCellDeco().copyWith(
                labelText: tr(context, 'Koppel aan partitie'),
              ),
              items: [
                for (final p in _followTargets)
                  DropdownMenuItem(
                    value: p.number,
                    child: Text(
                      '${p.number} · ${p.name}',
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
              ],
              onChanged: !widget.enabled
                  ? null
                  : (v) {
                      if (v == null) return;
                      _emit(followPartition: v);
                    },
            ),
          ],
          if (widget.buildings.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final b in widget.buildings)
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      b.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    selected: _p.buildingIds.contains(b.id),
                    onSelected: !widget.enabled
                        ? null
                        : (on) => _toggleBuilding(b.id, on),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Text(
            'Knoppen bedienpaneel (los van de partitienaam)',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: LuxeColors.inkSoft,
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: 8),
          for (var j = 0; j < _btnCtrls.length; j++) ...[
            if (j > 0) const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _btnCtrls[j],
                    enabled: widget.enabled,
                    decoration: _satelCellDeco().copyWith(
                      labelText: tr(context, 'Knoptekst'),
                    ),
                    onChanged: (_) => _emit(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<int>(
                    key: ValueKey(
                      'satel-pmode-${_p.number}-$j-${_btnModes[j]}',
                    ),
                    initialValue: _btnModes[j],
                    isExpanded: true,
                    decoration: _satelCellDeco().copyWith(
                      labelText: tr(context, 'Satel-modus'),
                    ),
                    items: [
                      for (final n in [0, 1, 2, 3])
                        DropdownMenuItem(
                          value: n,
                          child: Text(
                            satelArmModeDescription(n),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                    ],
                    onChanged: !widget.enabled
                        ? null
                        : (v) {
                            if (v == null) return;
                            setState(() {
                              _btnModes[j] = v;
                              _btnQuiet[j] = satelArmModeDefaultQuietExit(v);
                              if (_btnCtrls[j].text.trim().isEmpty) {
                                _btnCtrls[j].text = satelArmModeDefaultName(v);
                              }
                            });
                            _emit();
                          },
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: (j < _btnQuiet.length && _btnQuiet[j])
                      ? 'Uitloop-piep uit'
                      : 'Uitloop-piep aan',
                  onPressed: !widget.enabled
                      ? null
                      : () {
                          setState(() {
                            _btnQuiet[j] = !(j < _btnQuiet.length &&
                                _btnQuiet[j]);
                          });
                          _emit();
                        },
                  icon: _QuietExitIcon(
                    muted: j < _btnQuiet.length && _btnQuiet[j],
                  ),
                ),
                if (_btnCtrls.length > 1)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 16),
                    color: LuxeColors.inkSoft,
                    tooltip: tr(context, 'Knop verwijderen'),
                    onPressed: !widget.enabled
                        ? null
                        : () {
                            final next = [...modes]..removeAt(j);
                            _emit(armModes: next);
                          },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: (!widget.enabled || modes.length >= 4)
                  ? null
                  : () {
                      final used = _btnModes.toSet();
                      final nextMode = [0, 1, 2, 3].firstWhere(
                        (n) => !used.contains(n),
                        orElse: () => 0,
                      );
                      _emit(armModes: [
                        ...modes,
                        SatelArmMode(
                          mode: nextMode,
                          name: satelArmModeDefaultName(nextMode),
                          quietExit: satelArmModeDefaultQuietExit(nextMode),
                        ),
                      ]);
                    },
              icon: const Icon(Icons.add, size: 16),
              label: Text(tr(context, 'Knop toevoegen')),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact volume icon; [muted] draws a diagonal strike (piep uit).
class _QuietExitIcon extends StatelessWidget {
  const _QuietExitIcon({required this.muted});
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final color = muted ? LuxeColors.inkFaint : LuxeColors.inkSoft;
    return SizedBox(
      width: 22,
      height: 22,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(Icons.volume_up_rounded, size: 20, color: color),
          if (muted)
            Transform.rotate(
              angle: -0.85,
              child: Container(
                width: 22,
                height: 1.75,
                decoration: BoxDecoration(
                  color: LuxeColors.inkSoft,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Zones / sensors card — couple each Satel zone to a sensor type + app room
// ---------------------------------------------------------------------------

class _SatelZonesCard extends ConsumerStatefulWidget {
  const _SatelZonesCard({this.house});

  final Map<String, dynamic>? house;

  @override
  ConsumerState<_SatelZonesCard> createState() => _SatelZonesCardState();
}

class _SatelZonesCardState extends ConsumerState<_SatelZonesCard> {
  List<SatelZoneMapping>? _local; // null = not yet loaded
  bool _saving = false;
  String? _error;
  int _formEpoch = 0;
  int _appliedImportSeq = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _mergeImport(SatelDiscoverResult data) {
    if (_local == null) return;
    setState(() {
      _formEpoch++;
      _local = mergeImportedSatelZones(_local!, data.zones);
    });
    _publishDraft();
  }

  void _publishDraft([List<SatelZoneMapping>? list]) {
    ref.read(satelZonesDraftProvider.notifier).set(list ?? _local);
  }

  Future<void> _load() async {
    ref.invalidate(satelServiceConfigProvider);
    setState(() => _error = null);
    final cfg = await ref.read(satelServiceConfigProvider.future);
    var list = List<SatelZoneMapping>.of(cfg?.zoneMappings ?? const []);
    final import = ref.read(satelDiscoverImportProvider);
    if (import != null) {
      list = mergeImportedSatelZones(list, import.data.zones);
      _appliedImportSeq = import.seq;
    }
    if (mounted) {
      setState(() {
        _formEpoch++;
        _local = list;
      });
      _publishDraft(list);
    }
  }

  /// Zelfde pad als Partities-Opslaan (knoppen + zones).
  void _requestFullSave() {
    _publishDraft();
    ref.read(satelFullSaveRequestProvider.notifier).bump();
  }

  /// Aangeroepen vanuit Partities-Opslaan (zonesSaveRequest).
  Future<void> _save() async {
    if (_local == null) return;
    setState(() { _saving = true; _error = null; });
    _publishDraft();
    final result = await saveSatelZones(
      _local!,
      token: ref.read(satelSessionTokenProvider),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!result.ok) {
      setState(() => _error = result.error ?? 'Onbekende fout');
    } else {
      ref.invalidate(satelServiceConfigProvider);
      ref.invalidate(satelStatusProvider);
    }
  }

  void _add() {
    setState(() {
      final next = (_local!.isEmpty
              ? 0
              : _local!.map((z) => z.zoneNumber).reduce((a, b) => a > b ? a : b)) +
          1;
      if (next > 256) return;
      _local!.add(SatelZoneMapping(
        zoneNumber: next,
        name: 'Zone $next',
        deviceType: 'magneetcontact',
      ));
    });
    _publishDraft();
  }

  void _remove(int i) {
    setState(() => _local!.removeAt(i));
    _publishDraft();
  }

  /// Flatten all rooms across floors into (id, label) options for the dropdown.
  List<({String id, String label})> _roomOptions(HouseConfig? cfg) {
    final fromHouse = satelRoomOptionsFromHouse(widget.house);
    if (fromHouse.isNotEmpty) return fromHouse;
    if (cfg == null) return const [];
    final out = <({String id, String label})>[];
    for (final f in cfg.floors) {
      for (final r in f.rooms) {
        out.add((id: r.id, label: '${r.name} · ${f.name}'));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final list = _local;
    final cfg = ref.watch(configProvider).value;
    final rooms = _roomOptions(cfg);
    final knownRoomIds = rooms.map((r) => r.id).toSet();

    ref.listen<int>(satelInstallerReloadProvider, (prev, next) {
      if (prev == null || prev == next) return;
      _load();
    });

    ref.listen<int>(satelZonesSaveRequestProvider, (prev, next) {
      if (prev == null || prev == next) return;
      if (_local == null || _saving) return;
      _save();
    });

    ref.listen<SatelDiscoverImport?>(satelDiscoverImportProvider, (prev, next) {
      if (next == null || next.seq == _appliedImportSeq) return;
      final seq = next.seq;
      final data = next.data;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final current = ref.read(satelDiscoverImportProvider);
        if (current == null || current.seq != seq) return;
        if (_local == null) return;
        _mergeImport(data);
        _appliedImportSeq = seq;
      });
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LuxeSectionTitle(
          icon: Icons.sensors_outlined,
          title: 'Zones',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LuxeInfoIconButton(
                title: 'Zones',
                body:
                    'Zonenummer zoals in DLOADX. Uitlezen neemt alleen zones '
                    'die in DLOADX in gebruik zijn: eigen naam en een partitie. '
                    'Fabrieksnamen zoals Zone 17 blijven weg, tot het paneelmaximum. '
                    'Integra 64 tot 64, Integra 128 tot 128. '
                    'Namen én type uit de programmeernaam (PIR, MC, deur, …). '
                    'Kamer koppel je zelf; kies Meldingen voor brand, water, '
                    'sabotage e.d. (zichtbaar onder Systeem → Meldingen). '
                    'Het oog bepaalt of de zone in de app zichtbaar is. '
                    'Opnieuw uitlezen + Opslaan ruimt extra slots op. '
                    'Opslaan bewaart ook partities/knoppen.',
              ),
              if (list != null)
                TextButton.icon(
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(tr(context, 'Toevoegen')),
                  onPressed: list.length < 256 ? _add : null,
                ),
            ],
          ),
        ),
        if (list == null)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (list.isEmpty)
          Text(tr(context, 'Geen zones.'), style: Theme.of(context).textTheme.bodySmall)
        else ...[
          const _SatelTableHeader([
            (label: 'Nr.', flex: 0, width: 56.0),
            (label: 'Naam', flex: 2, width: null),
            (label: 'Type', flex: 2, width: null),
            (label: 'Kamer', flex: 2, width: null),
            (label: '', flex: 0, width: 40.0),
            (label: '', flex: 0, width: 40.0),
          ]),
          ...List.generate(list.length, (i) {
            final z = list[i];
            final String? roomValue;
            if (satelZoneIsMeldingTarget(z.roomId, z.roomName)) {
              roomValue = kSatelMeldingenRoomId;
            } else if (z.roomId != null && z.roomId!.isNotEmpty) {
              roomValue = z.roomId;
            } else {
              roomValue = null;
            }
            return Padding(
              key: ValueKey('satel-z-$_formEpoch-${z.zoneNumber}-$i'),
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 56,
                    child: TextFormField(
                      initialValue: '${z.zoneNumber}',
                      keyboardType: TextInputType.number,
                      decoration: _satelCellDeco(),
                      onChanged: (v) {
                        final n = int.tryParse(v);
                        if (n != null && n >= 1 && n <= 256) {
                          setState(() =>
                              _local![i] = _local![i].copyWith(zoneNumber: n));
                          _publishDraft();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      initialValue: z.name,
                      decoration: _satelCellDeco(),
                      onChanged: (v) {
                        setState(() =>
                            _local![i] = _local![i].copyWith(name: v));
                        _publishDraft();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      initialValue: satelDeviceTypes.contains(z.deviceType)
                          ? z.deviceType
                          : satelDeviceTypes.first,
                      isExpanded: true,
                      decoration: _satelCellDeco(),
                      items: [
                        for (final t in satelDeviceTypes)
                          DropdownMenuItem(
                            value: t,
                            child: Text(satelDeviceTypeLabel(t),
                                overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _local![i] =
                              _local![i].copyWith(deviceType: v));
                          _publishDraft();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String?>(
                      initialValue: roomValue,
                      isExpanded: true,
                      decoration: _satelCellDeco(),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Geen kamer',
                              overflow: TextOverflow.ellipsis),
                        ),
                        const DropdownMenuItem<String?>(
                          value: kSatelMeldingenRoomId,
                          child: Text('Meldingen',
                              overflow: TextOverflow.ellipsis),
                        ),
                        for (final r in rooms)
                          DropdownMenuItem<String?>(
                            value: r.id,
                            child: Text(r.label,
                                overflow: TextOverflow.ellipsis),
                          ),
                        if (roomValue != null &&
                            roomValue != kSatelMeldingenRoomId &&
                            !knownRoomIds.contains(roomValue))
                          DropdownMenuItem<String?>(
                            value: roomValue,
                            child: Text(
                              z.roomName.trim().isEmpty
                                  ? roomValue
                                  : z.roomName,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        setState(() {
                          final cur = _local![i];
                          if (v == null) {
                            _local![i] = cur.copyWith(clearRoom: true);
                          } else if (v == kSatelMeldingenRoomId) {
                            _local![i] = cur.copyWith(
                              roomId: kSatelMeldingenRoomId,
                              roomName: kSatelMeldingenRoomName,
                            );
                          } else {
                            final hit = rooms.where((r) => r.id == v);
                            final label = hit.isEmpty
                                ? (cur.roomName.trim().isEmpty
                                    ? v
                                    : cur.roomName)
                                : hit.first.label;
                            final name = label.split(' · ').first;
                            _local![i] =
                                cur.copyWith(roomId: v, roomName: name);
                          }
                        });
                        _publishDraft();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: IconButton(
                      tooltip: tr(
                        context,
                        z.visible
                            ? 'Zichtbaar in de app'
                            : 'Verborgen in de app',
                      ),
                      icon: Icon(
                        z.visible
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 18,
                      ),
                      color: z.visible
                          ? LuxeColors.inkSoft
                          : LuxeColors.inkFaint,
                      onPressed: () {
                        setState(() => _local![i] =
                            _local![i].copyWith(visible: !z.visible));
                        _publishDraft();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      color: LuxeColors.inkSoft,
                      onPressed: () => _remove(i),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!,
              style: TextStyle(color: LuxeColors.danger, fontSize: 12)),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            LuxePrimaryButton(
              label: 'Opslaan',
              icon: Icons.save_outlined,
              busy: _saving,
              onPressed:
                  (list == null || _saving) ? null : _requestFullSave,
            ),
            TextButton(
              onPressed: list == null ? null : _load,
              child: Text(tr(context, 'Herladen')),
            ),
          ],
        ),
        Text(
          tr(
            context,
            'Zelfde Opslaan als bij Partities: knoppen + zones + uitgangen samen.',
          ),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: LuxeColors.inkSoft,
              ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Outputs / doors card — couple Satel outputs to rooms + confirm policy
// ---------------------------------------------------------------------------

class _SatelOutputsCard extends ConsumerStatefulWidget {
  const _SatelOutputsCard({this.house});

  final Map<String, dynamic>? house;

  @override
  ConsumerState<_SatelOutputsCard> createState() => _SatelOutputsCardState();
}

class _SatelOutputsCardState extends ConsumerState<_SatelOutputsCard> {
  List<SatelOutputMapping>? _local;
  bool _saving = false;
  String? _error;
  int _formEpoch = 0;
  int _appliedImportSeq = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _mergeImport(SatelDiscoverResult data) {
    if (_local == null) return;
    setState(() {
      _formEpoch++;
      _local = mergeImportedSatelOutputs(_local!, data.outputs);
    });
    _publishDraft();
  }

  void _publishDraft([List<SatelOutputMapping>? list]) {
    ref.read(satelOutputsDraftProvider.notifier).set(list ?? _local);
  }

  Future<void> _load() async {
    ref.invalidate(satelServiceConfigProvider);
    setState(() => _error = null);
    final cfg = await ref.read(satelServiceConfigProvider.future);
    var list = List<SatelOutputMapping>.of(cfg?.outputMappings ?? const []);
    final import = ref.read(satelDiscoverImportProvider);
    if (import != null) {
      list = mergeImportedSatelOutputs(list, import.data.outputs);
      _appliedImportSeq = import.seq;
    }
    if (mounted) {
      setState(() {
        _formEpoch++;
        _local = list;
      });
      _publishDraft(list);
    }
  }

  void _requestFullSave() {
    _publishDraft();
    ref.read(satelFullSaveRequestProvider.notifier).bump();
  }

  Future<void> _save() async {
    if (_local == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    _publishDraft();
    final result = await saveSatelOutputs(
      _local!,
      token: ref.read(satelSessionTokenProvider),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!result.ok) {
      setState(() => _error = result.error ?? 'Onbekende fout');
    } else {
      ref.invalidate(satelServiceConfigProvider);
      ref.invalidate(satelStatusProvider);
    }
  }

  void _add() {
    setState(() {
      final next = (_local!.isEmpty
              ? 0
              : _local!
                  .map((o) => o.outputNumber)
                  .reduce((a, b) => a > b ? a : b)) +
          1;
      if (next > 256) return;
      _local!.add(SatelOutputMapping(
        outputNumber: next,
        name: 'Uitgang $next',
        isDoor: true,
        confirmWhenArmed: true,
      ));
    });
    _publishDraft();
  }

  void _remove(int i) {
    setState(() => _local!.removeAt(i));
    _publishDraft();
  }

  List<({String id, String label})> _roomOptions(HouseConfig? cfg) {
    final fromHouse = satelRoomOptionsFromHouse(widget.house);
    if (fromHouse.isNotEmpty) return fromHouse;
    if (cfg == null) return const [];
    final out = <({String id, String label})>[];
    for (final f in cfg.floors) {
      for (final r in f.rooms) {
        out.add((id: r.id, label: '${r.name} · ${f.name}'));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final list = _local;
    final cfg = ref.watch(configProvider).value;
    final rooms = _roomOptions(cfg);
    final knownRoomIds = rooms.map((r) => r.id).toSet();

    ref.listen<int>(satelInstallerReloadProvider, (prev, next) {
      if (prev == null || prev == next) return;
      _load();
    });

    ref.listen<int>(satelOutputsSaveRequestProvider, (prev, next) {
      if (prev == null || prev == next) return;
      if (_local == null || _saving) return;
      _save();
    });

    ref.listen<SatelDiscoverImport?>(satelDiscoverImportProvider, (prev, next) {
      if (next == null || next.seq == _appliedImportSeq) return;
      final seq = next.seq;
      final data = next.data;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final current = ref.read(satelDiscoverImportProvider);
        if (current == null || current.seq != seq) return;
        if (_local == null) return;
        _mergeImport(data);
        _appliedImportSeq = seq;
      });
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LuxeSectionTitle(
          icon: Icons.sensor_door_outlined,
          title: 'Uitgangen / deuren',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LuxeInfoIconButton(
                title: 'Uitgangen',
                body:
                    'Uitgangsnummer zoals in DLOADX. Uitlezen neemt alleen '
                    'uitgangen met een ingestelde functie, tot het '
                    'paneelmaximum. Integra 128 tot 128. Functie niet gebruikt '
                    'blijft weg. '
                    'Functie 101 (deur/poort) '
                    'of een naam met “deur/poort/hek” wordt als deur '
                    'voorgesteld. Zet “Deur” aan en koppel een kamer. '
                    '“Alarm” = bij ingeschakeld alarm eerst uitzetten op het '
                    'alarmscherm; daarna opent de deur. “Altijd” = altijd '
                    'eerst bevestigen. Opslaan bewaart ook partities/zones.',
              ),
              if (list != null)
                TextButton.icon(
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(tr(context, 'Toevoegen')),
                  onPressed: list.length < 256 ? _add : null,
                ),
            ],
          ),
        ),
        if (list == null)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (list.isEmpty)
          Text(
            tr(
              context,
              'Geen uitgangen. Gebruik Uitlezen of voeg handmatig toe.',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          )
        else ...[
          const _SatelTableHeader([
            (label: 'Nr.', flex: 0, width: 56.0),
            (label: 'Naam', flex: 2, width: null),
            (label: 'Kamer', flex: 2, width: null),
            (label: 'Deur', flex: 0, width: 52.0),
            (label: 'Altijd', flex: 0, width: 56.0),
            (label: 'Alarm', flex: 0, width: 56.0),
            (label: '', flex: 0, width: 40.0),
          ]),
          ...List.generate(list.length, (i) {
            final o = list[i];
            final String? roomValue;
            if (o.roomId != null && o.roomId!.isNotEmpty) {
              roomValue = o.roomId;
            } else {
              roomValue = null;
            }
            return Padding(
              key: ValueKey('satel-o-$_formEpoch-${o.outputNumber}-$i'),
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 56,
                    child: TextFormField(
                      initialValue: '${o.outputNumber}',
                      keyboardType: TextInputType.number,
                      decoration: _satelCellDeco(),
                      onChanged: (v) {
                        final n = int.tryParse(v);
                        if (n != null && n >= 1 && n <= 256) {
                          setState(() =>
                              _local![i] = o.copyWith(outputNumber: n));
                          _publishDraft();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      initialValue: o.name,
                      decoration: _satelCellDeco(),
                      onChanged: (v) {
                        setState(() => _local![i] = o.copyWith(name: v));
                        _publishDraft();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String?>(
                      initialValue: roomValue,
                      isExpanded: true,
                      decoration: _satelCellDeco(),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Geen kamer',
                              overflow: TextOverflow.ellipsis),
                        ),
                        for (final r in rooms)
                          DropdownMenuItem<String?>(
                            value: r.id,
                            child: Text(r.label,
                                overflow: TextOverflow.ellipsis),
                          ),
                        if (roomValue != null &&
                            !knownRoomIds.contains(roomValue))
                          DropdownMenuItem<String?>(
                            value: roomValue,
                            child: Text(
                              o.roomName.trim().isEmpty
                                  ? roomValue
                                  : o.roomName,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        setState(() {
                          final cur = _local![i];
                          if (v == null) {
                            _local![i] = cur.copyWith(clearRoom: true);
                          } else {
                            final hit = rooms.where((r) => r.id == v);
                            final label = hit.isEmpty
                                ? (cur.roomName.trim().isEmpty
                                    ? v
                                    : cur.roomName)
                                : hit.first.label;
                            final name = label.split(' · ').first;
                            _local![i] =
                                cur.copyWith(roomId: v, roomName: name);
                          }
                        });
                        _publishDraft();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 52,
                    child: Checkbox(
                      value: o.isDoor,
                      onChanged: (v) {
                        setState(() =>
                            _local![i] = o.copyWith(isDoor: v ?? false));
                        _publishDraft();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    child: Checkbox(
                      value: o.confirmAlways,
                      onChanged: (v) {
                        setState(() => _local![i] =
                            o.copyWith(confirmAlways: v ?? false));
                        _publishDraft();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    child: Checkbox(
                      value: o.confirmWhenArmed,
                      onChanged: (v) {
                        setState(() => _local![i] =
                            o.copyWith(confirmWhenArmed: v ?? false));
                        _publishDraft();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      color: LuxeColors.inkSoft,
                      onPressed: () => _remove(i),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!,
              style: TextStyle(color: LuxeColors.danger, fontSize: 12)),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            LuxePrimaryButton(
              label: 'Opslaan',
              icon: Icons.save_outlined,
              busy: _saving,
              onPressed:
                  (list == null || _saving) ? null : _requestFullSave,
            ),
            TextButton(
              onPressed: list == null ? null : _load,
              child: Text(tr(context, 'Herladen')),
            ),
          ],
        ),
        Text(
          'Deur = tonen in kamer. Altijd = altijd bevestigen. '
          'Alarm = eerst alarmscherm; openen pas na uitschakelen.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: LuxeColors.inkSoft,
              ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Encryption (AES integration key) card — optional
// ---------------------------------------------------------------------------

class _SatelEncryptionCard extends ConsumerStatefulWidget {
  @override
  ConsumerState<_SatelEncryptionCard> createState() =>
      _SatelEncryptionCardState();
}

class _SatelEncryptionCardState extends ConsumerState<_SatelEncryptionCard> {
  final _keyCtrl = TextEditingController();
  bool _saving = false;
  String? _error;
  String? _success;

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveKey(String key) async {
    setState(() { _saving = true; _error = null; _success = null; });
    final result = await saveSatelEncryptionKey(
      key,
      token: ref.read(satelSessionTokenProvider),
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (result.ok) {
        _success = key.isEmpty
            ? 'Encryptie uitgeschakeld.'
            : 'Integratiesleutel opgeslagen.';
        _keyCtrl.clear();
        ref.invalidate(satelServiceConfigProvider);
      } else {
        _error = result.error ?? 'Opslaan mislukt.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cfgAsync = ref.watch(satelServiceConfigProvider);
    final hasEnc = cfgAsync.value?.hasEncryption ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LuxeSectionTitle(
          icon: Icons.lock_outline,
          title: 'Encryptie',
          trailing: LuxeInfoIconButton(
            title: 'Encryptie',
            body:
                'Alleen als in DLOADX versleutelde integratie aan staat. '
                'Zelfde sleutel als op het paneel. De sleutel zelf komt nooit '
                'terug uit de server; sterretjes betekenen “ingesteld”.',
          ),
        ),
        Text(
          hasEnc ? 'Ingesteld' : 'Uit',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: hasEnc ? const Color(0xFF4CAF50) : LuxeColors.inkSoft,
              ),
        ),
        const SizedBox(height: 12),
        const LuxeFieldLabel('Integratiesleutel'),
        TextField(
          controller: _keyCtrl,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: luxeFilledDecoration(
            hint: hasEnc ? '••••••••' : null,
            helper: hasEnc
                ? 'Ingesteld. Nieuw invullen overschrijft de huidige sleutel.'
                : null,
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!,
              style: TextStyle(color: LuxeColors.danger, fontSize: 13)),
        ],
        if (_success != null) ...[
          const SizedBox(height: 8),
          Text(_success!,
              style: TextStyle(color: LuxeColors.inkSoft, fontSize: 13)),
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            LuxePrimaryButton(
              label: 'Opslaan',
              icon: Icons.save_outlined,
              busy: _saving,
              onPressed: _saving
                  ? null
                  : () {
                      final k = _keyCtrl.text.trim();
                      if (k.isEmpty) {
                        setState(() {
                          _error = 'Vul een sleutel in.';
                          _success = null;
                        });
                        return;
                      }
                      _saveKey(k);
                    },
            ),
            if (hasEnc)
              TextButton.icon(
                icon: const Icon(Icons.lock_open_outlined, size: 16),
                label: Text(tr(context, 'Encryptie uit')),
                onPressed: _saving ? null : () => _saveKey(''),
              ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _SatelLiveStatus extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(satelStatusProvider);
    final connected = status.connected;
    final stateLabel = switch (status.worstState) {
      SatelPartitionState.fireAlarm => 'Brand!',
      SatelPartitionState.alarm => 'Inbraak!',
      SatelPartitionState.armed => 'Ingeschakeld',
      SatelPartitionState.exitDelay => 'Uitlooptijd',
      SatelPartitionState.entryDelay => 'Inlooptijd',
      _ => 'Uitgeschakeld',
    };
    final violated = status.allZones.where((z) => z.violated).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 10,
              height: 10,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: connected
                    ? const Color(0xFF4CAF50)
                    : LuxeColors.inkSoft,
              ),
            ),
            Text(
              connected ? 'Verbonden' : 'Geen verbinding',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(width: 20),
            Icon(Icons.shield_outlined, size: 15, color: LuxeColors.ink),
            const SizedBox(width: 6),
            Text(stateLabel, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
        if (violated.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: violated.map((z) {
              return Chip(
                label: Text(
                  z.room.trim().isEmpty ? z.name : '${z.room} · ${z.name}',
                  style: const TextStyle(fontSize: 11),
                ),
                backgroundColor:
                    LuxeColors.danger.withValues(alpha: 0.10),
                side: BorderSide(
                    color: LuxeColors.danger.withValues(alpha: 0.30)),
                padding: EdgeInsets.zero,
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}
