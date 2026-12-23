/// Satel INTEGRA alarm integration — data models, polling provider, and
/// arm/disarm commands.
///
/// Normal traffic goes through the main backend proxy at `$apiBase/api/satel/…`
/// (auth required). The Python service itself stays on 127.0.0.1:8001.
///
/// Direct Python access (local satel-only debug):
///   flutter run --dart-define=SATEL_BASE=http://localhost:8001
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart'; // authProvider, apiBase
import 'demo/demo_session.dart';
import 'installer/installer_auth.dart';

/// Customer JWT if present, else installer-app JWT.
/// Satel UI lives in both the customer “Technische configuratie” and the
/// standalone installer — using only [authProvider] silently fails saves there.
final satelSessionTokenProvider = Provider<String?>((ref) {
  final customer = ref.watch(authProvider).token;
  if (customer != null && customer.isNotEmpty) return customer;
  final installer = ref.watch(installerAuthProvider).token;
  if (installer != null && installer.isNotEmpty) return installer;
  return null;
});

/// Wire from [main] so WS `config_changed` refreshes Satel on all devices.
void registerSatelConfigHooks() {
  onHouseConfigChanged = (ref) {
    ref.invalidate(satelEnabledProvider);
    ref.invalidate(satelMainConfigProvider);
    ref.invalidate(satelServiceConfigProvider);
  };
}

/// Live ETHM host/port from the connection editors (for header Opslaan).
class SatelConnectionDraft {
  const SatelConnectionDraft({required this.host, required this.port});
  final String host;
  final int port;
}

class _SatelConnectionDraftNotifier extends Notifier<SatelConnectionDraft?> {
  @override
  SatelConnectionDraft? build() => null;

  void set(SatelConnectionDraft? value) => state = value;
}

final satelConnectionDraftProvider =
    NotifierProvider<_SatelConnectionDraftNotifier, SatelConnectionDraft?>(
  _SatelConnectionDraftNotifier.new,
);

// ---------------------------------------------------------------------------
// Base URL
// ---------------------------------------------------------------------------

/// Base for Satel paths (`/satel/<op>`). Defaults to the authenticated
/// backend proxy; override with SATEL_BASE only for direct Python access.
String get satelBase {
  const override = String.fromEnvironment('SATEL_BASE');
  if (override.isNotEmpty) {
    return override.endsWith('/')
        ? override.substring(0, override.length - 1)
        : override;
  }
  return '$apiBase/api';
}

Map<String, String> _satelHeaders({String? token, bool jsonBody = false}) {
  final headers = <String, String>{};
  if (jsonBody) headers['content-type'] = 'application/json';
  if (token != null && token.isNotEmpty) {
    headers['authorization'] = 'Bearer $token';
  }
  return headers;
}

/// FastAPI `{detail}` when present; never throws on HTML/plain bodies.
String? _satelErrorDetail(String body) {
  if (body.isEmpty) return null;
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final detail = decoded['detail'];
      if (detail is String && detail.isNotEmpty) return detail;
    }
  } catch (_) {}
  return null;
}

// ---------------------------------------------------------------------------
// Models
// ---------------------------------------------------------------------------

class SatelZone {
  const SatelZone({
    required this.zoneNumber,
    required this.name,
    required this.room,
    required this.roomId,
    required this.deviceType,
    required this.violated,
    this.bypassed = false,
    this.partition,
    this.visible = true,
  });

  final int zoneNumber;
  final String name;
  final String room;
  final String? roomId;
  final String deviceType;
  final bool violated;
  final bool bypassed;

  /// Integra partition (1–32) from panel; null if unknown / not yet uitgelezen.
  final int? partition;

  /// False = installer hid this zone from the customer app.
  final bool visible;

  factory SatelZone.fromJson(Map<String, dynamic> j) => SatelZone(
        zoneNumber: (j['zone_number'] as num).toInt(),
        name: j['name'] as String,
        room: (j['room'] as String?) ?? '',
        roomId: j['room_id'] as String?,
        deviceType: j['device_type'] as String,
        violated: j['violated'] == true,
        bypassed: j['bypassed'] == true,
        partition: (j['partition'] as num?)?.toInt(),
        visible: j['visible'] != false,
      );
}

/// Sentinel room_id: zone hoort bij Systeem → Meldingen (niet bij een kamer).
const kSatelMeldingenRoomId = '__meldingen__';
const kSatelMeldingenRoomName = 'Meldingen';

bool satelZoneIsMeldingTarget(String? roomId, [String roomName = '']) =>
    roomId == kSatelMeldingenRoomId ||
    roomName.trim().toLowerCase() == 'meldingen';

/// Allowed Satel sensor device types (must match the Python DeviceType enum).
const satelDeviceTypes = <String>[
  'magneetcontact',
  'pir_beweging',
  'trilcontact',
  'glasbreuk',
  'rookmelder',
  'watermelder',
  'gasmelder',
  'paniekknop',
  'sabotage',
  'schakelen',
];

/// Human-readable label for a Satel device type (for dropdowns).
String satelDeviceTypeLabel(String type) => switch (type) {
      'magneetcontact' => 'Deur- / raamcontact',
      'pir_beweging'   => 'Bewegingsmelder',
      'trilcontact'    => 'Trilcontact',
      'glasbreuk'      => 'Glasbreukdetector',
      'rookmelder'     => 'Rookmelder',
      'watermelder'    => 'Watermelder',
      'gasmelder'      => 'Gasdetector',
      'paniekknop'     => 'Paniekknop',
      'sabotage'       => 'Sabotagecontact',
      'schakelen'      => 'Schakelen',
      _                => type,
    };

/// Urgency for Satel zones that live under Meldingen (dashboard chip / sirene).
String satelMeldingUrgency(String deviceType) => switch (deviceType) {
      'rookmelder' || 'paniekknop' || 'sabotage' || 'gasmelder' || 'watermelder' =>
        'urgent',
      'trilcontact' || 'glasbreuk' => 'belangrijk',
      _ => 'minder_belangrijk',
    };

/// Installer-configured mapping of a Satel zone to a sensor + room.
class SatelZoneMapping {
  const SatelZoneMapping({
    required this.zoneNumber,
    required this.name,
    required this.deviceType,
    this.roomId,
    this.roomName = '',
    this.partition,
    this.visible = true,
  });

  final int zoneNumber;
  final String name;
  final String deviceType;
  final String? roomId;
  final String roomName;

  /// Integra partition 1–32 from panel (0xEE type 5); null if unknown.
  final int? partition;

  /// Show this zone in rooms, meldingen and the customer alarm lists.
  final bool visible;

  SatelZoneMapping copyWith({
    int? zoneNumber,
    String? name,
    String? deviceType,
    String? roomId,
    String? roomName,
    int? partition,
    bool? visible,
    bool clearRoom = false,
    bool clearPartition = false,
  }) =>
      SatelZoneMapping(
        zoneNumber: zoneNumber ?? this.zoneNumber,
        name: name ?? this.name,
        deviceType: deviceType ?? this.deviceType,
        roomId: clearRoom ? null : (roomId ?? this.roomId),
        roomName: clearRoom ? '' : (roomName ?? this.roomName),
        partition: clearPartition ? null : (partition ?? this.partition),
        visible: visible ?? this.visible,
      );

  factory SatelZoneMapping.fromJson(Map<String, dynamic> j) => SatelZoneMapping(
        zoneNumber: (j['zone_number'] as num).toInt(),
        name: j['name'] as String? ?? '',
        deviceType: j['device_type'] as String? ?? 'magneetcontact',
        roomId: j['room_id'] as String?,
        roomName: j['room'] as String? ?? '',
        partition: (j['partition'] as num?)?.toInt(),
        visible: j['visible'] != false,
      );

  Map<String, dynamic> toJson() => {
        'zone_number': zoneNumber,
        'name': name,
        'room': roomName,
        'room_id': roomId,
        'device_type': deviceType,
        // Always send partition so a re-save after Uitlezen persists the link.
        'partition': partition,
        'visible': visible,
      };
}

class SatelRoom {
  const SatelRoom({
    required this.room,
    required this.violated,
    required this.sensors,
  });

  final String room;
  final bool violated;
  final List<SatelZone> sensors;

  factory SatelRoom.fromJson(Map<String, dynamic> j) => SatelRoom(
        room: j['room'] as String,
        violated: j['violated'] == true,
        sensors: ((j['sensors'] as List?) ?? [])
            .map((e) => SatelZone.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

/// Partition states returned by the Python backend.
enum SatelPartitionState {
  disarmed,
  armed,
  exitDelay,
  entryDelay,
  alarm,
  fireAlarm;

  static SatelPartitionState parse(String? s) => switch (s) {
        'Armed'       => SatelPartitionState.armed,
        'Exit_Delay'  => SatelPartitionState.exitDelay,
        'Entry_Delay' => SatelPartitionState.entryDelay,
        'Alarm'       => SatelPartitionState.alarm,
        'Fire_Alarm'  => SatelPartitionState.fireAlarm,
        _             => SatelPartitionState.disarmed,
      };
}

/// State of a single INTEGRA partition.
class SatelPartitionInfo {
  const SatelPartitionInfo({
    required this.number,
    required this.name,
    required this.state,
    this.exitFinal = false,
    this.armedMode,
  });

  final int number;
  final String name;
  final SatelPartitionState state;

  /// Panel exit countdown is in its last 10 seconds.
  final bool exitFinal;

  /// Panel arm mode 0–3 while armed / in exit; null when disarmed.
  final int? armedMode;

  bool get isDisarmed   => state == SatelPartitionState.disarmed;
  bool get isArmed      => state == SatelPartitionState.armed;
  bool get isEntryDelay => state == SatelPartitionState.entryDelay;
  bool get isExitDelay  => state == SatelPartitionState.exitDelay;
  bool get isAlarm      => state == SatelPartitionState.alarm;
  bool get isFireAlarm  => state == SatelPartitionState.fireAlarm;

  factory SatelPartitionInfo.fromJson(Map<String, dynamic> j) =>
      SatelPartitionInfo(
        number: (j['number'] as num).toInt(),
        name:   j['name'] as String,
        state:  SatelPartitionState.parse(j['state'] as String?),
        exitFinal: j['exit_final'] == true,
        armedMode: (j['armed_mode'] as num?)?.toInt(),
      );
}

/// A single arm mode (Satel mode 0-3) with an installer-chosen label.
class SatelArmMode {
  const SatelArmMode({
    required this.mode,
    required this.name,
    this.quietExit = false,
  });
  final int mode;
  final String name;

  /// App speelt geen uitloop-piepen (paneel-uitlooptijd blijft bestaan).
  final bool quietExit;

  factory SatelArmMode.fromJson(Map<String, dynamic> j) {
    final mode = (j['mode'] as num?)?.toInt() ?? 0;
    return SatelArmMode(
      mode: mode,
      name: satelArmModeMigratedName(
        mode,
        j['name'] as String? ?? satelArmModeDefaultName(mode),
      ),
      quietExit: j.containsKey('quiet_exit')
          ? j['quiet_exit'] == true
          : satelArmModeDefaultQuietExit(mode),
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode,
        'name': name,
        'quiet_exit': quietExit,
      };

  SatelArmMode copyWith({int? mode, String? name, bool? quietExit}) =>
      SatelArmMode(
        mode: mode ?? this.mode,
        name: name ?? this.name,
        quietExit: quietExit ?? this.quietExit,
      );
}

/// Standaard knoppen op het bedienpaneel (per partitie).
const kDefaultSatelArmModes = <SatelArmMode>[
  SatelArmMode(mode: 2, name: 'nachtmodus', quietExit: true),
  SatelArmMode(mode: 3, name: 'inschakelen zonder vertraging', quietExit: true),
  SatelArmMode(mode: 0, name: 'volledig inschakelen', quietExit: false),
];

/// Korte knopnaam voor Satel-modus 0–3.
String satelArmModeDefaultName(int mode) => switch (mode) {
      0 => 'volledig inschakelen',
      1 => 'gedeeltelijk inschakelen',
      2 => 'nachtmodus',
      3 => 'inschakelen zonder vertraging',
      _ => 'Modus $mode',
    };

/// Oude standaardlabels worden de nieuwe knopnamen. Eigen tekst blijft.
String satelArmModeMigratedName(int mode, String name) {
  final text = name.trim();
  const legacy = {
    0: 'afwezig',
    1: 'deel 1',
    2: 'aanwezig',
    3: 'nacht',
  };
  if (text.isEmpty || text.toLowerCase() == legacy[mode]) {
    return satelArmModeDefaultName(mode);
  }
  return text;
}

/// Nachtmodus (2) / zonder vertraging (3): standaard geen uitloop-piep.
bool satelArmModeDefaultQuietExit(int mode) => mode == 2 || mode == 3;

/// Standaard- of oude modusnaam. Eigen knoptekst hoort niet vertaald te worden.
bool satelArmModeNameIsFactory(String name) {
  const names = {
    'volledig inschakelen',
    'gedeeltelijk inschakelen',
    'nachtmodus',
    'inschakelen zonder vertraging',
    'afwezig',
    'deel 1',
    'aanwezig',
    'nacht',
  };
  return names.contains(name.trim().toLowerCase());
}

/// Uitleg voor de installateur (DLOADX-gedrag).
String satelArmModeDescription(int mode) => switch (mode) {
      0 => 'Mode 0 — volledig inschakelen',
      1 => 'Mode 1 — gedeeltelijk inschakelen',
      2 => 'Mode 2 — nachtmodus',
      3 =>
        'Mode 3 — inschakelen zonder vertraging '
        '(geen inlooptijd; uitlooptijd blijft)',
      _ => 'Mode $mode',
    };

/// True when every partition in exit-delay is a quiet arm mode.
///
/// [lastArms] is the mode (+ quiet flag) of the button the user just pressed.
/// That wins over config/panel lag so web, iPhone and Android stay muted for
/// the whole exit after Aanwezig/Nacht (or any knop with piep uit).
bool satelStatusQuietExit(
  SatelStatus status,
  List<SatelPartitionConfig> configs, {
  Map<int, SatelLastArm> lastArms = const {},
}) {
  final exiting = status.partitions.where((p) => p.isExitDelay).toList();
  if (exiting.isEmpty) return false;
  final byNum = {for (final c in configs) c.number: c};
  for (final p in exiting) {
    final last = lastArms[p.number];
    // Sticky: piep-uit knop blijft stil tot einde uitloop, ook als het paneel
    // later een andere armed_mode rapporteert (anders start de snelle fase wél).
    if (last != null && last.quietExit) continue;
    if (last != null && !last.quietExit) return false;
    final mode = p.armedMode;
    if (mode == null) return false;
    SatelArmMode? match;
    for (final m in byNum[p.number]?.armModes ?? const <SatelArmMode>[]) {
      if (m.mode == mode) {
        match = m;
        break;
      }
    }
    final quiet = match?.quietExit ?? satelArmModeDefaultQuietExit(mode);
    if (!quiet) return false;
  }
  return true;
}

/// Partition definition used by the Satel service config.
class SatelPartitionConfig {
  const SatelPartitionConfig({
    required this.number,
    required this.name,
    this.armModes = kDefaultSatelArmModes,
    this.buildingIds = const [],
    this.visible = true,
    this.followPartition,
  });
  final int number;
  final String name;
  final List<SatelArmMode> armModes;

  /// Leeg = zichtbaar in alle gebouwen. Anders alleen in deze ids.
  final List<String> buildingIds;

  /// Installateur: uit = niet als eigen pagina in de klant-app.
  final bool visible;

  /// Verborgen partitie schakelt mee met deze zichtbare partitie (1–32).
  final int? followPartition;

  SatelPartitionConfig copyWith({
    int? number,
    String? name,
    List<SatelArmMode>? armModes,
    List<String>? buildingIds,
    bool? visible,
    int? followPartition,
    bool clearFollowPartition = false,
  }) =>
      SatelPartitionConfig(
        number: number ?? this.number,
        name: name ?? this.name,
        armModes: armModes ?? this.armModes,
        buildingIds: buildingIds ?? this.buildingIds,
        visible: visible ?? this.visible,
        followPartition: clearFollowPartition
            ? null
            : (followPartition ?? this.followPartition),
      );

  factory SatelPartitionConfig.fromJson(Map<String, dynamic> j) {
    final modes = ((j['arm_modes'] as List?) ?? [])
        .map((e) => SatelArmMode.fromJson((e as Map).cast()))
        .toList();
    final rawBuildings = j['building_ids'] ?? j['buildingIds'];
    final buildingIds = <String>[
      if (rawBuildings is List)
        for (final e in rawBuildings)
          if ('$e'.trim().isNotEmpty) '$e'.trim(),
    ];
    final rawFollow = j['follow_partition'] ?? j['followPartition'];
    final follow = rawFollow is num ? rawFollow.toInt() : int.tryParse('$rawFollow');
    return SatelPartitionConfig(
      number: (j['number'] as num).toInt(),
      name:   j['name'] as String,
      armModes: modes.isEmpty ? kDefaultSatelArmModes : modes,
      buildingIds: buildingIds,
      visible: j['visible'] != false,
      followPartition:
          follow != null && follow >= 1 && follow <= 32 ? follow : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'number': number,
        'name': name,
        'arm_modes': armModes.map((m) => m.toJson()).toList(),
        if (buildingIds.isNotEmpty) 'building_ids': buildingIds,
        if (!visible) 'visible': false,
        if (followPartition != null) 'follow_partition': followPartition,
      };
}

/// UI-filter: geen scope of lege [buildingIds] → overal zichtbaar.
bool satelPartitionVisibleInBuilding(
  SatelPartitionConfig cfg,
  String? buildingScope,
) {
  if (buildingScope == null || buildingScope.isEmpty) return true;
  if (cfg.buildingIds.isEmpty) return true;
  return cfg.buildingIds.contains(buildingScope);
}

/// Worst partition state (dashboard chip / filters). Same priority as
/// [SatelStatus.worstState].
SatelPartitionState satelWorstPartitionState(
  Iterable<SatelPartitionInfo> partitions,
) {
  var hasFire = false;
  var hasAlarm = false;
  var hasEntry = false;
  var hasExit = false;
  var hasArmed = false;
  for (final p in partitions) {
    switch (p.state) {
      case SatelPartitionState.fireAlarm:
        hasFire = true;
      case SatelPartitionState.alarm:
        hasAlarm = true;
      case SatelPartitionState.entryDelay:
        hasEntry = true;
      case SatelPartitionState.exitDelay:
        hasExit = true;
      case SatelPartitionState.armed:
        hasArmed = true;
      case SatelPartitionState.disarmed:
        break;
    }
  }
  if (hasFire) return SatelPartitionState.fireAlarm;
  if (hasAlarm) return SatelPartitionState.alarm;
  if (hasEntry) return SatelPartitionState.entryDelay;
  if (hasExit) return SatelPartitionState.exitDelay;
  if (hasArmed) return SatelPartitionState.armed;
  return SatelPartitionState.disarmed;
}

/// Hoofdpartitie waar [cfg] aan hangt, of null als [cfg] zelf zichtbaar is.
///
/// Een verborgen partitie zonder geldige koppeling blijft zichtbaar, anders
/// kan niemand hem meer bedienen.
int? satelPartitionFollows(
  SatelPartitionConfig cfg,
  Map<int, SatelPartitionConfig> byNum,
) {
  if (cfg.visible) return null;
  final follow = cfg.followPartition;
  if (follow == null || follow == cfg.number) return null;
  final main = byNum[follow];
  if (main == null || !main.visible) return null;
  return follow;
}

/// Hoofdpartitie plus verborgen partities die daaraan gekoppeld zijn.
List<int> satelControlGroup(
  List<SatelPartitionConfig> configs,
  int mainNumber,
) {
  final byNum = {for (final c in configs) c.number: c};
  final out = <int>[mainNumber];
  for (final c in configs) {
    if (satelPartitionFollows(c, byNum) == mainNumber) out.add(c.number);
  }
  return out;
}

/// Zwaarste status van [members], met naam en nummer van [main].
SatelPartitionInfo satelFoldPartitionState(
  SatelPartitionInfo main,
  Iterable<SatelPartitionInfo> members,
) {
  final list = members.toList();
  if (list.isEmpty) return main;
  final worst = satelWorstPartitionState(list);
  SatelPartitionInfo? source;
  for (final p in list) {
    if (p.state == worst) {
      source = p;
      break;
    }
  }
  final exitFinal = list.any(
    (p) => p.state == SatelPartitionState.exitDelay && p.exitFinal,
  );
  return SatelPartitionInfo(
    number: main.number,
    name: main.name,
    state: worst,
    exitFinal: exitFinal,
    armedMode: source?.armedMode ?? main.armedMode,
  );
}

SatelPartitionInfo _liveOrDisarmed(
  Map<int, SatelPartitionInfo> liveByNum,
  SatelPartitionConfig cfg,
) {
  final live = liveByNum[cfg.number];
  if (live != null) {
    return SatelPartitionInfo(
      number: live.number,
      name: live.name,
      state: live.state,
      exitFinal: live.exitFinal,
      armedMode: live.armedMode,
    );
  }
  return SatelPartitionInfo(
    number: cfg.number,
    name: cfg.name,
    state: SatelPartitionState.disarmed,
  );
}

/// Klant-app: alleen zichtbare partities. Verborgen gekoppelde partities
/// tillen de status van hun hoofdpartitie op (alarm, inloop, uitloop, aan).
List<SatelPartitionInfo> satelDisplayPartitions(
  SatelStatus status,
  List<SatelPartitionConfig> configs,
) {
  if (configs.isEmpty) return List.of(status.partitions);
  final liveByNum = {for (final p in status.partitions) p.number: p};
  final byNum = {for (final c in configs) c.number: c};
  final out = <SatelPartitionInfo>[];
  for (final c in configs) {
    if (satelPartitionFollows(c, byNum) != null) continue;
    final members = [
      for (final n in satelControlGroup(configs, c.number))
        if (byNum[n] != null) _liveOrDisarmed(liveByNum, byNum[n]!),
    ];
    final main = members.isEmpty
        ? _liveOrDisarmed(liveByNum, c)
        : members.first;
    out.add(
      satelFoldPartitionState(
        SatelPartitionInfo(
          number: c.number,
          name: satelSanitizedPartitionName(c.name, c.number, fallback: main.name),
          state: main.state,
          exitFinal: main.exitFinal,
          armedMode: main.armedMode,
        ),
        members,
      ),
    );
  }
  return out;
}

/// Live partitions visible for [buildingScope] (empty buildingIds = overal).
///
/// When [configs] is empty, returns all live partitions (no filter).
/// Verborgen gekoppelde partities verschijnen niet apart; hun status zit
/// in de hoofdpartitie.
List<SatelPartitionInfo> satelPartitionsForBuilding(
  SatelStatus status,
  List<SatelPartitionConfig> configs,
  String? buildingScope,
) {
  if (configs.isEmpty) return List.of(status.partitions);
  final display = satelDisplayPartitions(status, configs);
  if (buildingScope == null || buildingScope.isEmpty) return display;
  final byNum = {for (final c in configs) c.number: c};
  return [
    for (final p in display)
      if (byNum[p.number] == null ||
          satelPartitionVisibleInBuilding(byNum[p.number]!, buildingScope))
        p,
  ];
}

/// Fouttekst als een verborgen partitie geen zichtbare hoofdpartitie heeft.
String? satelHiddenPartitionError(List<SatelPartitionConfig> partitions) {
  final byNum = {for (final p in partitions) p.number: p};
  for (final p in partitions) {
    if (p.visible) continue;
    if (satelPartitionFollows(p, byNum) == null) {
      return 'Een verborgen partitie moet gekoppeld zijn aan een zichtbare partitie.';
    }
  }
  return null;
}

/// Verborgen zones: alleen bij alarm, of als een open zone het inschakelen blokkeert.
bool satelZoneShownOnAlarmDock(
  SatelZone zone, {
  required bool alarmActive,
  required bool revealOpenHidden,
}) {
  if (zone.visible) return true;
  if (revealOpenHidden && zone.violated && !zone.bypassed) return true;
  if (alarmActive && (zone.violated || zone.bypassed)) return true;
  return false;
}

/// True when this building should show an Alarm chip for Satel.
///
/// Geen scope / geen building-filters → altijd. Anders alleen als er minstens
/// één partitie aan dit gebouw hangt (of globaal is).
bool satelAlarmChipVisibleInBuilding(
  List<SatelPartitionConfig> configs,
  String? buildingScope,
) {
  if (buildingScope == null || buildingScope.isEmpty) return true;
  if (configs.isEmpty) return true;
  final anyScoped = configs.any((c) => c.buildingIds.isNotEmpty);
  if (!anyScoped) return true;
  return configs.any((c) => satelPartitionVisibleInBuilding(c, buildingScope));
}

/// Installer-configured Satel output (often a door/gate release).
class SatelOutputMapping {
  const SatelOutputMapping({
    required this.outputNumber,
    required this.name,
    this.roomId,
    this.roomName = '',
    this.function = 0,
    this.isDoor = true,
    this.preferOpenDoor = false,
    this.confirmAlways = false,
    this.confirmWhenArmed = true,
  });

  final int outputNumber;
  final String name;
  final String? roomId;
  final String roomName;
  final int function;
  final bool isDoor;
  final bool preferOpenDoor;
  final bool confirmAlways;
  final bool confirmWhenArmed;

  SatelOutputMapping copyWith({
    int? outputNumber,
    String? name,
    String? roomId,
    String? roomName,
    int? function,
    bool? isDoor,
    bool? preferOpenDoor,
    bool? confirmAlways,
    bool? confirmWhenArmed,
    bool clearRoom = false,
  }) =>
      SatelOutputMapping(
        outputNumber: outputNumber ?? this.outputNumber,
        name: name ?? this.name,
        roomId: clearRoom ? null : (roomId ?? this.roomId),
        roomName: clearRoom ? '' : (roomName ?? this.roomName),
        function: function ?? this.function,
        isDoor: isDoor ?? this.isDoor,
        preferOpenDoor: preferOpenDoor ?? this.preferOpenDoor,
        confirmAlways: confirmAlways ?? this.confirmAlways,
        confirmWhenArmed: confirmWhenArmed ?? this.confirmWhenArmed,
      );

  factory SatelOutputMapping.fromJson(Map<String, dynamic> j) =>
      SatelOutputMapping(
        outputNumber: (j['output_number'] as num).toInt(),
        name: j['name'] as String? ?? '',
        roomId: j['room_id'] as String?,
        roomName: j['room'] as String? ?? '',
        function: (j['function'] as num?)?.toInt() ?? 0,
        isDoor: j['is_door'] != false,
        preferOpenDoor: j['prefer_open_door'] == true,
        confirmAlways: j['confirm_always'] == true,
        confirmWhenArmed: j['confirm_when_armed'] != false,
      );

  Map<String, dynamic> toJson() => {
        'output_number': outputNumber,
        'name': name,
        'room': roomName,
        'room_id': roomId,
        'function': function,
        'is_door': isDoor,
        'prefer_open_door': preferOpenDoor,
        'confirm_always': confirmAlways,
        'confirm_when_armed': confirmWhenArmed,
      };
}

/// Runtime door exposed via GET /satel/status.
class SatelDoor {
  const SatelDoor({
    required this.outputNumber,
    required this.name,
    required this.room,
    this.roomId,
    this.function = 0,
    this.confirmAlways = false,
    this.confirmWhenArmed = true,
  });

  final int outputNumber;
  final String name;
  final String room;
  final String? roomId;
  final int function;
  final bool confirmAlways;
  final bool confirmWhenArmed;

  factory SatelDoor.fromJson(Map<String, dynamic> j) => SatelDoor(
        outputNumber: (j['output_number'] as num).toInt(),
        name: j['name'] as String? ?? '',
        room: j['room'] as String? ?? '',
        roomId: j['room_id'] as String?,
        function: (j['function'] as num?)?.toInt() ?? 0,
        confirmAlways: j['confirm_always'] == true,
        confirmWhenArmed: j['confirm_when_armed'] != false,
      );
}

/// One-shot dump of DLOADX names from GET /satel/discover.
class SatelDiscoverResult {
  const SatelDiscoverResult({
    required this.partitions,
    required this.zones,
    this.outputs = const [],
  });

  final List<SatelPartitionConfig> partitions;
  final List<SatelZoneMapping> zones;
  final List<SatelOutputMapping> outputs;

  factory SatelDiscoverResult.fromJson(Map<String, dynamic> j) =>
      SatelDiscoverResult(
        partitions: ((j['partitions'] as List?) ?? [])
            .map((e) => SatelPartitionConfig.fromJson((e as Map).cast()))
            .toList(),
        zones: ((j['zone_mapping'] as List?) ?? [])
            .map((e) => SatelZoneMapping.fromJson((e as Map).cast()))
            .toList(),
        outputs: ((j['output_mapping'] as List?) ?? [])
            .map((e) => SatelOutputMapping.fromJson((e as Map).cast()))
            .toList(),
      );
}

/// Latest panel dump waiting to be merged into the installer editors.
class SatelDiscoverImport {
  const SatelDiscoverImport({required this.seq, required this.data});
  final int seq;
  final SatelDiscoverResult data;
}

class SatelDiscoverImportNotifier extends Notifier<SatelDiscoverImport?> {
  @override
  SatelDiscoverImport? build() => null;

  void publish(SatelDiscoverResult data) {
    state = SatelDiscoverImport(seq: (state?.seq ?? 0) + 1, data: data);
  }

  /// Drop pending panel dump (after Opslaan, or before echte Herladen).
  void clear() => state = null;
}

final satelDiscoverImportProvider =
    NotifierProvider<SatelDiscoverImportNotifier, SatelDiscoverImport?>(
        SatelDiscoverImportNotifier.new);

/// Bumped when the house editor reloads from server — Satel cards must follow.
class SatelInstallerReloadNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final satelInstallerReloadProvider =
    NotifierProvider<SatelInstallerReloadNotifier, int>(
        SatelInstallerReloadNotifier.new);

/// Bumped after Partities Opslaan so Zones can persist in the same gesture.
class SatelZonesSaveRequestNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final satelZonesSaveRequestProvider =
    NotifierProvider<SatelZonesSaveRequestNotifier, int>(
        SatelZonesSaveRequestNotifier.new);

/// Bumped by any Satel "Opslaan" (zones / header) → Partities card saves both.
class SatelFullSaveRequestNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final satelFullSaveRequestProvider =
    NotifierProvider<SatelFullSaveRequestNotifier, int>(
        SatelFullSaveRequestNotifier.new);

/// Live draft from the Partities editors (incl. knoppen) for header Opslaan.
class SatelPartitionsDraftNotifier
    extends Notifier<List<SatelPartitionConfig>?> {
  @override
  List<SatelPartitionConfig>? build() => null;

  void set(List<SatelPartitionConfig>? value) => state = value;
}

final satelPartitionsDraftProvider =
    NotifierProvider<SatelPartitionsDraftNotifier, List<SatelPartitionConfig>?>(
        SatelPartitionsDraftNotifier.new);

/// Header-Opslaan leest de knoptekst uit de editors, niet uit een oude draft.
class SatelPartitionsFlush {
  List<SatelPartitionConfig>? Function()? flush;
}

final satelPartitionsFlushProvider = Provider<SatelPartitionsFlush>(
  (ref) => SatelPartitionsFlush(),
);

/// Live draft from the Outputs/deuren editors for header Opslaan.
class SatelOutputsDraftNotifier extends Notifier<List<SatelOutputMapping>?> {
  @override
  List<SatelOutputMapping>? build() => null;

  void set(List<SatelOutputMapping>? value) => state = value;
}

final satelOutputsDraftProvider =
    NotifierProvider<SatelOutputsDraftNotifier, List<SatelOutputMapping>?>(
        SatelOutputsDraftNotifier.new);

/// Bumped after Partities Opslaan so Outputs can persist in the same gesture.
class SatelOutputsSaveRequestNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final satelOutputsSaveRequestProvider =
    NotifierProvider<SatelOutputsSaveRequestNotifier, int>(
        SatelOutputsSaveRequestNotifier.new);

/// Live draft from the Zones editors for header Opslaan.
class SatelZonesDraftNotifier extends Notifier<List<SatelZoneMapping>?> {
  @override
  List<SatelZoneMapping>? build() => null;

  void set(List<SatelZoneMapping>? value) => state = value;
}

final satelZonesDraftProvider =
    NotifierProvider<SatelZonesDraftNotifier, List<SatelZoneMapping>?>(
        SatelZonesDraftNotifier.new);

bool _armModesEqual(List<SatelArmMode> a, List<SatelArmMode> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].mode != b[i].mode ||
        a[i].name.trim() != b[i].name.trim() ||
        a[i].quietExit != b[i].quietExit) {
      return false;
    }
  }
  return true;
}

bool _isDefaultArmModes(List<SatelArmMode> modes) =>
    _armModesEqual(modes, kDefaultSatelArmModes);

/// Pick arm modes when merging house.json + Satel service.
///
/// Oude house.json mist `arm_modes` → Flutter vult defaults. Als de Satel-
/// dienst wél aangepaste knoppen heeft (Nacht), die behouden tot house is
/// opgeslagen. Daarna is house.json leidend.
///
/// Bij service-migratie: mode 2/3 krijgen default quiet als de dienst nog
/// `quiet_exit: false` dumpte (Pydantic-default vóór house-save).
List<SatelArmMode> pickSatelArmModes({
  required List<SatelArmMode> main,
  List<SatelArmMode>? service,
}) {
  if (service == null || service.isEmpty) return main;
  if (_armModesEqual(main, service)) return main;
  if (_isDefaultArmModes(main) && !_isDefaultArmModes(service)) {
    return [
      for (final m in service)
        SatelArmMode(
          mode: m.mode,
          name: m.name,
          quietExit: m.quietExit || satelArmModeDefaultQuietExit(m.mode),
        ),
    ];
  }
  return main;
}

/// First-run default from the Python schema — treat as empty for import.
bool satelPartitionsArePlaceholder(List<SatelPartitionConfig> partitions) =>
    partitions.length == 1 &&
    partitions.first.number == 1 &&
    partitions.first.name == 'Geheel huis';

/// True when [name] is empty, a factory default, or looks like a knoptekst
/// accidentally stored as partition name (Aanwezig/Afwezig/…).
bool satelPartitionNameIsGeneric(String name, int number) {
  final t = name.trim().toLowerCase();
  if (t.isEmpty) return true;
  if (t == 'geheel huis') return true;
  if (t == 'partitie $number' || t == 'partition $number') return true;
  if (RegExp(r'^partitie\s*\d+$').hasMatch(t)) return true;
  // Arm-mode button labels must never stick as partition titles.
  const knopLabels = {
    'aanwezig',
    'afwezig',
    'nacht',
    'deel 1',
    'deel 2',
    'volledig',
    'volledig inschakelen',
    'gedeeltelijk inschakelen',
    'nachtmodus',
    'inschakelen zonder vertraging',
    'modus 0',
    'modus 1',
    'modus 2',
    'modus 3',
  };
  return knopLabels.contains(t);
}

/// Drop knoptekst that leaked into [name]; keep a real DLOADX / installer label.
String satelSanitizedPartitionName(String name, int number, {String? fallback}) {
  final primary = name.trim();
  if (!satelPartitionNameIsGeneric(primary, number)) return primary;
  final alt = fallback?.trim();
  if (alt != null &&
      alt.isNotEmpty &&
      !satelPartitionNameIsGeneric(alt, number)) {
    return alt;
  }
  return 'Partitie $number';
}

/// Merge a panel dump into the installer list.
///
/// Panel names win — that is what Uitlezen is for (Woning/Kantoor from DLOADX).
/// Existing arm-mode knoppen blijven; nieuwe partities krijgen defaults.
/// Lege paneelnaam: behoud bestaande, tenzij die generic/corrupt is.
List<SatelPartitionConfig> mergeImportedSatelPartitions(
  List<SatelPartitionConfig> existing,
  List<SatelPartitionConfig> discovered,
) {
  if (discovered.isEmpty) return List.of(existing);
  if (existing.isEmpty || satelPartitionsArePlaceholder(existing)) {
    return [
      for (final p in discovered)
        SatelPartitionConfig(
          number: p.number,
          name: p.name.trim().isEmpty ? 'Partitie ${p.number}' : p.name.trim(),
          armModes: kDefaultSatelArmModes,
        ),
    ];
  }
  final prevByNum = {for (final p in existing) p.number: p};
  final out = <SatelPartitionConfig>[];
  final seen = <int>{};
  for (final d in discovered) {
    seen.add(d.number);
    final prev = prevByNum[d.number];
    final panelName = d.name.trim();
    if (prev == null) {
      out.add(SatelPartitionConfig(
        number: d.number,
        name: panelName.isEmpty ? 'Partitie ${d.number}' : panelName,
        armModes: kDefaultSatelArmModes,
      ));
      continue;
    }
    final String name;
    if (panelName.isNotEmpty) {
      name = panelName;
    } else if (satelPartitionNameIsGeneric(prev.name, prev.number)) {
      name = 'Partitie ${d.number}';
    } else {
      name = prev.name;
    }
    out.add(prev.copyWith(name: name));
  }
  for (final p in existing) {
    if (seen.add(p.number)) out.add(p);
  }
  out.sort((a, b) => a.number.compareTo(b.number));
  return out;
}

/// Sync installer zones to a panel dump: keep room links for matching
/// numbers, refresh name/type from the panel, drop slots the panel no
/// longer reports (e.g. ghost zones beyond physical capacity).
List<SatelZoneMapping> mergeImportedSatelZones(
  List<SatelZoneMapping> existing,
  List<SatelZoneMapping> discovered,
) {
  if (discovered.isEmpty) return List.of(existing);
  if (existing.isEmpty) return List.of(discovered);
  final prevByNum = {for (final z in existing) z.zoneNumber: z};
  final out = <SatelZoneMapping>[];
  for (final d in discovered) {
    final prev = prevByNum[d.zoneNumber];
    out.add(
      prev == null
          ? d
          : d.copyWith(
              roomId: prev.roomId,
              roomName: prev.roomName,
              visible: prev.visible,
              // Panel partition wins when present; else keep previous.
              partition: d.partition ?? prev.partition,
            ),
    );
  }
  out.sort((a, b) => a.zoneNumber.compareTo(b.zoneNumber));
  return out;
}

/// Sync installer outputs to a panel dump: keep room + confirm flags,
/// refresh name/function from the panel, drop vanished slots.
List<SatelOutputMapping> mergeImportedSatelOutputs(
  List<SatelOutputMapping> existing,
  List<SatelOutputMapping> discovered,
) {
  if (discovered.isEmpty) return List.of(existing);
  if (existing.isEmpty) return List.of(discovered);
  final prevByNum = {for (final o in existing) o.outputNumber: o};
  final out = <SatelOutputMapping>[];
  for (final d in discovered) {
    final prev = prevByNum[d.outputNumber];
    out.add(
      prev == null
          ? d
          : d.copyWith(
              roomId: prev.roomId,
              roomName: prev.roomName,
              // Keep installer door/confirm choices; panel may suggest door.
              isDoor: prev.isDoor || d.isDoor,
              preferOpenDoor: prev.preferOpenDoor || d.preferOpenDoor,
              confirmAlways: prev.confirmAlways,
              confirmWhenArmed: prev.confirmWhenArmed,
              function: d.function != 0 ? d.function : prev.function,
            ),
    );
  }
  out.sort((a, b) => a.outputNumber.compareTo(b.outputNumber));
  return out;
}

/// Result of GET /satel/config — includes has_pin flag (actual PIN never returned).
class SatelServiceConfig {
  const SatelServiceConfig({
    required this.host,
    required this.port,
    required this.partitions,
    required this.hasPin,
    this.hasEncryption = false,
    this.zoneMappings = const [],
    this.outputMappings = const [],
  });

  final String host;
  final int port;
  final List<SatelPartitionConfig> partitions;
  final bool hasPin;
  final bool hasEncryption;
  final List<SatelZoneMapping> zoneMappings;
  final List<SatelOutputMapping> outputMappings;

  factory SatelServiceConfig.fromJson(Map<String, dynamic> j) =>
      SatelServiceConfig(
        host:       j['host'] as String? ?? '',
        port:       (j['port'] as num?)?.toInt() ?? 7094,
        partitions: ((j['partitions'] as List?) ?? [])
            .map((e) => SatelPartitionConfig.fromJson((e as Map).cast()))
            .toList(),
        hasPin:     j['has_pin'] as bool? ?? false,
        hasEncryption: j['has_encryption'] as bool? ?? false,
        zoneMappings: ((j['zone_mapping'] as List?) ?? [])
            .map((e) => SatelZoneMapping.fromJson((e as Map).cast()))
            .toList(),
        outputMappings: ((j['output_mapping'] as List?) ?? [])
            .map((e) => SatelOutputMapping.fromJson((e as Map).cast()))
            .toList(),
      );
}

class SatelStatus {
  const SatelStatus({
    required this.connected,
    required this.partitions,
    required this.rooms,
    required this.allZones,
    this.doors = const [],
    this.exitDeadline,
  });

  final bool connected;
  final List<SatelPartitionInfo> partitions;
  final List<SatelRoom> rooms;
  final List<SatelZone> allZones;
  final List<SatelDoor> doors;

  /// When the demo (or a known timer) will leave exit delay. Null on a live
  /// panel; that path uses [SatelPartitionInfo.exitFinal] instead.
  final DateTime? exitDeadline;

  bool get exitFinal =>
      partitions.any((p) => p.isExitDelay && p.exitFinal);

  /// Worst state across all partitions (for the dashboard chip animation).
  /// Priority: brand > inbraak > inloop > uitloop > ingeschakeld > uit.
  SatelPartitionState get worstState => satelWorstPartitionState(partitions);

  // Convenience getters derived from worstState.
  bool get isEntryDelay => worstState == SatelPartitionState.entryDelay;
  bool get isExitDelay  => worstState == SatelPartitionState.exitDelay;
  bool get isArmed      => worstState == SatelPartitionState.armed;
  bool get isDisarmed   => worstState == SatelPartitionState.disarmed;
  bool get isAlarm      => worstState == SatelPartitionState.alarm;
  bool get isFireAlarm  => worstState == SatelPartitionState.fireAlarm;

  /// Namen van partities in [state], voor de alarm-chip (i.p.v. generiek "Aan").
  String partitionNamesInState(SatelPartitionState state) {
    final names = partitions
        .where((p) => p.state == state)
        .map((p) => p.name.trim())
        .where((n) => n.isNotEmpty)
        .toList();
    return names.join(', ');
  }

  /// Zones coupled to a room, matched on the stable app room id.
  List<SatelZone> zonesForRoomId(String roomId) => allZones
      .where((z) => z.visible && z.roomId == roomId)
      .toList();

  /// Zones gekoppeld aan Systeem → Meldingen (brand, water, sabotage, …).
  List<SatelZone> zonesForMeldingen() => allZones
      .where((z) => z.visible && satelZoneIsMeldingTarget(z.roomId, z.room))
      .toList();

  /// Customer alarm lists: hidden zones stay off until alarm or a failed arm.
  List<SatelZone> get zonesForAlarmUi =>
      allZones.where((z) => z.visible).toList();

  /// Deuren gekoppeld aan een kamer (stable room id).
  List<SatelDoor> doorsForRoomId(String roomId) =>
      doors.where((d) => d.roomId == roomId).toList();

  /// True when any monitored partition is armed / exit / entry / alarm.
  bool get anyPartitionSecured => partitions.any((p) =>
      p.state == SatelPartitionState.armed ||
      p.state == SatelPartitionState.exitDelay ||
      p.state == SatelPartitionState.entryDelay ||
      p.state == SatelPartitionState.alarm ||
      p.state == SatelPartitionState.fireAlarm);

  factory SatelStatus.fromJson(Map<String, dynamic> j) => SatelStatus(
        connected: j['connected'] == true,
        partitions: ((j['partitions'] as List?) ?? [])
            .map((e) => SatelPartitionInfo.fromJson(
                (e as Map).cast<String, dynamic>()))
            .toList(),
        rooms: ((j['rooms'] as List?) ?? [])
            .map((e) => SatelRoom.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        allZones: ((j['all_zones'] as List?) ?? [])
            .map((e) => SatelZone.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        doors: ((j['doors'] as List?) ?? [])
            .map((e) => SatelDoor.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );

  /// Empty placeholder used before the first successful poll.
  static const empty = SatelStatus(
    connected: false,
    partitions: [],
    rooms: [],
    allZones: [],
    doors: [],
  );
}

// ---------------------------------------------------------------------------
// Main-backend satel config (enabled + partitions) — server-side, all devices
// ---------------------------------------------------------------------------

class _SatelMainConfig {
  const _SatelMainConfig({required this.enabled, required this.partitions});
  final bool enabled;
  final List<SatelPartitionConfig> partitions;

  factory _SatelMainConfig.fromJson(Map<String, dynamic> j) => _SatelMainConfig(
        enabled: j['enabled'] as bool? ?? false,
        partitions: ((j['partitions'] as List?) ?? [])
            .map((e) => SatelPartitionConfig.fromJson((e as Map).cast()))
            .toList(),
      );
}

/// Fetches satel config (enabled + partitions) from the MAIN backend
/// (`house.json`). Auth required — same as POST.
///
/// Failures throw (do not invent empty partitions) so Herladen can surface
/// a real error instead of silently wiping the editor.
final satelMainConfigProvider = FutureProvider<_SatelMainConfig>((ref) async {
  final token = ref.watch(satelSessionTokenProvider);
  if (token == null || token.isEmpty) {
    return const _SatelMainConfig(enabled: false, partitions: []);
  }
  final res = await http
      .get(
        Uri.parse('$apiBase/api/satel-config'),
        headers: {'authorization': 'Bearer $token'},
      )
      .timeout(const Duration(seconds: 5));
  if (res.statusCode == 200) {
    return _SatelMainConfig.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>);
  }
  throw Exception('Satel-config laden mislukt (HTTP ${res.statusCode}).');
});

Future<({bool ok, String? error})> _patchSatelMainConfig({
  bool? enabled,
  List<SatelPartitionConfig>? partitions,
  String? token,
}) async {
  try {
    final headers = <String, String>{'content-type': 'application/json'};
    if (token != null && token.isNotEmpty) {
      headers['authorization'] = 'Bearer $token';
    }
    final body = <String, dynamic>{};
    if (enabled != null) body['enabled'] = enabled;
    if (partitions != null) {
      // house.json is source of truth for names AND bedienpaneel-knoppen.
      body['partitions'] = partitions.map((p) => p.toJson()).toList();
    }
    final res = await http
        .post(Uri.parse('$apiBase/api/satel-config'),
            headers: headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 6));
    if (res.statusCode == 204 || res.statusCode == 200) {
      return (ok: true, error: null);
    }
    return (
      ok: false,
      error: _satelErrorDetail(res.body) ?? 'HTTP ${res.statusCode}',
    );
  } catch (e) {
    return (ok: false, error: e.toString());
  }
}

// ---------------------------------------------------------------------------
// Enable/disable toggle (persisted in SharedPreferences)
// ---------------------------------------------------------------------------

/// Whether the Satel integration is enabled.
/// Reads from the main backend (house.json) so all devices share the same setting.
final satelEnabledProvider =
    AsyncNotifierProvider<SatelEnabledNotifier, bool>(SatelEnabledNotifier.new);

class SatelEnabledNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    final token = ref.watch(satelSessionTokenProvider);
    if (token == null) return false;
    if (isDemoToken(token)) return true;
    try {
      final res = await http
          .get(
            Uri.parse('$apiBase/api/satel-config'),
            headers: {'authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body['enabled'] as bool? ?? false;
      }
    } catch (_) {}
    return false;
  }

  /// Returns false when house.json write failed (caller should revert UI).
  Future<bool> setEnabled(bool value) async {
    // Optimistic update — UI reacts instantly.
    state = AsyncValue.data(value);
    // Persist to backend and refresh the shared config cache.
    final result = await _patchSatelMainConfig(
        enabled: value, token: ref.read(satelSessionTokenProvider));
    if (!result.ok) {
      // Revert optimistic flip when house.json write failed.
      state = AsyncValue.data(!value);
      return false;
    }
    ref.invalidate(satelMainConfigProvider);
    // Keep optimistic state — do NOT call invalidateSelf() to avoid reset.
    return true;
  }
}

// ---------------------------------------------------------------------------
// Status provider — never loading, always holds the last known value.
// ---------------------------------------------------------------------------

/// Last arm button pressed in the app (mode + quiet) per partition.
class SatelLastArm {
  const SatelLastArm({required this.mode, required this.quietExit});
  final int mode;
  final bool quietExit;
}

/// Partition → last arm chosen in the app (exit-delay quiet fallback).
class SatelLastArmModeNotifier extends Notifier<Map<int, SatelLastArm>> {
  @override
  Map<int, SatelLastArm> build() => {};

  void setArm(int partition, {required int mode, required bool quietExit}) {
    state = {
      ...state,
      partition: SatelLastArm(mode: mode, quietExit: quietExit),
    };
  }

  void clear(int partition) {
    if (!state.containsKey(partition)) return;
    final next = Map<int, SatelLastArm>.from(state)..remove(partition);
    state = next;
  }
}

final satelLastArmModeProvider =
    NotifierProvider<SatelLastArmModeNotifier, Map<int, SatelLastArm>>(
        SatelLastArmModeNotifier.new);

/// Live [SatelStatus]. Unlike a StreamProvider this never enters a "loading"
/// state: toggling enabled updates the value synchronously so the UI reacts
/// immediately. Polls the Satel service while the integration is enabled.
final satelStatusProvider =
    NotifierProvider<_SatelStatusNotifier, SatelStatus>(
        _SatelStatusNotifier.new);

class _SatelStatusNotifier extends Notifier<SatelStatus> {
  Timer? _pollTimer;
  bool _pollInFlight = false;
  bool _pollAgain = false;
  void Function()? _demoListener;

  void _bindDemoAlarm() {
    _unbindDemoAlarm();
    void onChange() {
      state = DemoAlarm.instance.status;
    }

    _demoListener = onChange;
    DemoAlarm.instance.listen(onChange);
  }

  void _unbindDemoAlarm() {
    final listener = _demoListener;
    if (listener == null) return;
    DemoAlarm.instance.unlisten(listener);
    _demoListener = null;
  }

  @override
  SatelStatus build() {
    final enabled = ref.watch(satelEnabledProvider).value ?? false;
    final token   = ref.watch(satelSessionTokenProvider);

    // Cancel any running poll immediately (before deciding whether to restart).
    _pollTimer?.cancel();
    _pollTimer = null;
    ref.onDispose(() {
      _pollTimer?.cancel();
      _pollTimer = null;
      _unbindDemoAlarm();
    });

    // ── Disabled: stop polling. ──────────────────────────────────────────
    if (!enabled) {
      _unbindDemoAlarm();
      return SatelStatus.empty;
    }

    if (isDemoToken(token)) {
      _bindDemoAlarm();
      return DemoAlarm.instance.status;
    }
    _unbindDemoAlarm();

    // ── Live: start periodic polling (sneller tijdens uitloop). ─────────
    _poll(token);
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 400),
      (_) => _poll(token),
    );

    // Return last known value so there is no loading-flash on rebuild.
    try {
      return state;
    } catch (_) {
      return SatelStatus.empty; // first call: state not yet set
    }
  }

  /// Force one status fetch (e.g. right after arm/disarm).
  Future<void> refresh() => _poll(ref.read(satelSessionTokenProvider));

  Future<void> _poll(String? token) async {
    if (_pollInFlight) {
      _pollAgain = true;
      return;
    }
    _pollInFlight = true;
    try {
      do {
        _pollAgain = false;
        try {
          final res = await http
              .get(
                Uri.parse('$satelBase/satel/status'),
                headers: _satelHeaders(token: token),
              )
              .timeout(const Duration(seconds: 4));
          if (res.statusCode == 200) {
            state = SatelStatus.fromJson(
                jsonDecode(res.body) as Map<String, dynamic>);
          }
        } catch (_) {
          // Keep last good value on transient errors.
        }
      } while (_pollAgain);
    } finally {
      _pollInFlight = false;
    }
  }
}

// ---------------------------------------------------------------------------
// Arm / Disarm commands
// ---------------------------------------------------------------------------

/// [pin] is the user's arm/disarm code entered on screen.
/// If omitted, the backend falls back to the server-side stored PIN.
Future<({bool ok, String? error})> satelArm(
    int partition, {int mode = 0, String? pin, String? token}) async {
  if (isDemoToken(token)) return DemoAlarm.instance.tryArm(pin: pin);
  return _satelAction('/satel/arm', partition,
      mode: mode, pin: pin, token: token);
}

Future<({bool ok, String? error})> satelDisarm(
    int partition, {String? pin, String? token}) async {
  if (isDemoToken(token)) return DemoAlarm.instance.tryDisarm(pin: pin);
  return _satelAction('/satel/disarm', partition, pin: pin, token: token);
}

/// Force-arm (ETHM 0xA0–0xA3) after panel refused with open zones (0xEF 0x11).
Future<({bool ok, String? error})> satelForceArm(
    int partition, {int mode = 0, String? pin, String? token}) async {
  if (isDemoToken(token)) {
    return DemoAlarm.instance.tryArm(pin: pin);
  }
  return _satelAction('/satel/force-arm', partition,
      mode: mode, pin: pin, token: token);
}

/// Clear alarm siren without disarming (ETHM 0x85).
Future<({bool ok, String? error})> satelClearAlarm(
    int partition, {String? pin, String? token}) async {
  if (isDemoToken(token)) {
    return DemoAlarm.instance.tryClearAlarm(pin: pin);
  }
  return _satelAction('/satel/clear-alarm', partition, pin: pin, token: token);
}

Future<({bool ok, String? error})> _satelAction(
  String path,
  int partition, {
  int? mode,
  String? pin,
  String? token,
}) async {
  try {
    final body = <String, dynamic>{'partition': partition};
    if (mode != null) body['mode'] = mode;
    if (pin != null && pin.isNotEmpty) body['pin'] = pin;
    final res = await http
        .post(
          Uri.parse('$satelBase$path'),
          headers: _satelHeaders(token: token, jsonBody: true),
          body: jsonEncode(body),
        )
        // Bridge allows 10s; keep under that but above Python action follow-up.
        .timeout(const Duration(seconds: 8));
    if (res.statusCode == 204) return (ok: true, error: null);
    // 401 = paneel weigerde de code. 403 = app-rechten — niet als foute PIN tonen.
    if (res.statusCode == 401) {
      return (
        ok: false,
        error: _satelErrorDetail(res.body) ?? 'Ongeldige code.',
      );
    }
    if (res.statusCode == 403) {
      return (
        ok: false,
        error: _satelErrorDetail(res.body) ?? 'Geen toegang tot het alarm.',
      );
    }
    if (res.statusCode == 409) {
      return (
        ok: false,
        error: _satelErrorDetail(res.body) ?? 'Actie geweigerd door de centrale.',
      );
    }
    if (res.statusCode == 422) {
      return (
        ok: false,
        error: _satelErrorDetail(res.body) ?? 'Ongeldige of ontbrekende code.',
      );
    }
    return (
      ok: false,
      error: _satelErrorDetail(res.body) ?? 'Actie mislukt.',
    );
  } catch (e) {
    return (ok: false, error: 'Verbinding met alarm mislukt.');
  }
}

/// Bypass (or unbypass) one or more zones on the panel.
Future<({bool ok, String? error})> satelBypass(
    List<int> zones, {required bool bypass, String? pin, String? token}) async {
  if (isDemoToken(token)) {
    return DemoAlarm.instance.tryBypass(zones, bypass: bypass, pin: pin);
  }
  try {
    final body = <String, dynamic>{'zones': zones, 'bypass': bypass};
    if (pin != null && pin.isNotEmpty) body['pin'] = pin;
    final res = await http
        .post(
          Uri.parse('$satelBase/satel/bypass'),
          headers: _satelHeaders(token: token, jsonBody: true),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 6));
    if (res.statusCode == 204) return (ok: true, error: null);
    return (
      ok: false,
      error: _satelErrorDetail(res.body) ?? 'HTTP ${res.statusCode}',
    );
  } catch (e) {
    return (ok: false, error: e.toString());
  }
}

// ---------------------------------------------------------------------------
// Service config provider (/satel/config)
// ---------------------------------------------------------------------------

const _kCachedPartitionsKey = 'satel_partitions_v1';

/// Fetches partition list + has_pin flag.
/// Priority: (1) Satel Python service  (2) main backend house.json  (3) local cache.
final satelServiceConfigProvider =
    FutureProvider<SatelServiceConfig?>((ref) async {
  final token = ref.watch(satelSessionTokenProvider);
  if (isDemoToken(token)) {
    return const SatelServiceConfig(
      host: '',
      port: 0,
      partitions: [
        SatelPartitionConfig(
          number: 1,
          name: 'Woning',
          // Zelfde knoppen/quiet-defaults als live.
          armModes: kDefaultSatelArmModes,
        ),
      ],
      hasPin: true,
    );
  }
  // Always load main-backend partitions — these are shared across all devices
  // and survive Docker rebuilds (house.json). Satel service may be empty after
  // an update until it is re-seeded.
  final mainCfg = await ref.watch(satelMainConfigProvider.future);

  try {
    // Live host/PIN/zones via authenticated backend → Python proxy.
    final res = await http
        .get(
          Uri.parse('$satelBase/satel/config'),
          headers: _satelHeaders(token: token),
        )
        .timeout(const Duration(seconds: 6));
    if (res.statusCode == 200) {
      final cfg = SatelServiceConfig.fromJson(
          jsonDecode(res.body) as Map<String, dynamic>);
      final svcParts = cfg.partitions;
      final mainParts = mainCfg.partitions;
      // house.json is source of truth for number/name/arm_modes. Fall back to
      // the Satel service when house still has factory defaults only.
      // Treat the Python default ("Geheel huis") as empty.
      final List<SatelPartitionConfig> parts;
      if (mainParts.isNotEmpty &&
          (svcParts.isEmpty || satelPartitionsArePlaceholder(svcParts))) {
        parts = mainParts;
      } else if (mainParts.isNotEmpty) {
        final byNum = {for (final p in svcParts) p.number: p};
        parts = mainParts.map((p) {
          final svc = byNum[p.number];
          return p.copyWith(
            armModes: pickSatelArmModes(
              main: p.armModes,
              service: svc?.armModes,
            ),
          );
        }).toList();
      } else {
        parts = svcParts;
      }
      return SatelServiceConfig(
        host: cfg.host,
        port: cfg.port,
        partitions: parts,
        hasPin: cfg.hasPin,
        hasEncryption: cfg.hasEncryption,
        zoneMappings: cfg.zoneMappings,
        outputMappings: cfg.outputMappings,
      );
    }
  } catch (_) {}

  // Satel Python service offline — return main-backend config.
  if (mainCfg.partitions.isNotEmpty) {
    return SatelServiceConfig(
      host: '', port: 7094,
      partitions: mainCfg.partitions,
      hasPin: false,
    );
  }

  // Final fallback: device-local cache (legacy).
  return await _loadCachedConfig();
});

/// Load the last-known partition list from SharedPreferences.
Future<SatelServiceConfig?> _loadCachedConfig() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw   = prefs.getString(_kCachedPartitionsKey);
    if (raw == null) return null;
    final parts = (jsonDecode(raw) as List)
        .map((e) => SatelPartitionConfig.fromJson((e as Map).cast()))
        .toList();
    return SatelServiceConfig(
      host: '', port: 7094, partitions: parts, hasPin: false);
  } catch (_) {
    return null;
  }
}


/// Save updated partition list to BOTH the main backend (house.json) AND
/// the Satel Python service. house.json is source of truth for names + knoppen.
///
/// When house.json succeeds but the Satel service fails/times out, returns
/// [ok]=true with a [warning] — knoppen staan wél in house.json en komen terug
/// via seed/Herladen; de live dienst heeft ze dan nog niet.
Future<({bool ok, String? error, String? warning})> saveSatelPartitions(
    List<SatelPartitionConfig> partitions, {String? token}) async {
  // Never persist knoptekst (Aanwezig/Afwezig) as a partition title.
  // Knopnamen migreren zodat house.json dezelfde tekst heeft als de editor.
  final clean = [
    for (final p in partitions)
      p.copyWith(
        name: satelSanitizedPartitionName(p.name, p.number),
        armModes: [
          for (final m in p.armModes)
            SatelArmMode(
              mode: m.mode,
              name: satelArmModeMigratedName(m.mode, m.name),
              quietExit: m.quietExit,
            ),
        ],
      ),
  ];
  final hiddenError = satelHiddenPartitionError(clean);
  if (hiddenError != null) {
    return (ok: false, error: hiddenError, warning: null);
  }

  // 1. Save to main backend — shared across devices / updates (incl. arm_modes).
  final main = await _patchSatelMainConfig(
      partitions: clean, token: token);
  if (!main.ok) {
    return (
      ok: false,
      error: main.error ?? 'Opslaan in house.json mislukt.',
      warning: null,
    );
  }

  // Verify round-trip: knoppen must actually be in house.json.
  try {
    final check = await http
        .get(
          Uri.parse('$apiBase/api/satel-config'),
          headers: _satelHeaders(token: token),
        )
        .timeout(const Duration(seconds: 5));
    if (check.statusCode == 200) {
      final body = jsonDecode(check.body) as Map<String, dynamic>;
      // Ruwe arm_modes: fromJson vult defaults als de knoppen ontbreken,
      // en dan lijkt een ongewijzigde standaardknop wél opgeslagen.
      final rawParts = (body['partitions'] as List?) ?? const [];
      final rawByNum = <int, Map<String, dynamic>>{};
      for (final item in rawParts) {
        if (item is! Map) continue;
        final row = item.cast<String, dynamic>();
        final n = (row['number'] as num?)?.toInt();
        if (n != null) rawByNum[n] = row;
      }
      for (final want in clean) {
        final raw = rawByNum[want.number];
        final rawModes = raw?['arm_modes'];
        final gotModes = <SatelArmMode>[
          if (rawModes is List)
            for (final item in rawModes)
              if (item is Map)
                SatelArmMode.fromJson(item.cast<String, dynamic>()),
        ];
        if (raw == null ||
            rawModes is! List ||
            rawModes.isEmpty ||
            !_armModesEqual(gotModes, want.armModes)) {
          return (
            ok: false,
            error:
                'Opslaan leek te lukken, maar knoppen van partitie '
                '${want.number} staan niet in house.json. Opnieuw proberen.',
            warning: null,
          );
        }
        final visible = raw['visible'] != false;
        final followRaw = raw['follow_partition'] ?? raw['followPartition'];
        final follow = followRaw is num
            ? followRaw.toInt()
            : int.tryParse('$followRaw');
        final followPartition =
            follow != null && follow >= 1 && follow <= 32 ? follow : null;
        if (visible != want.visible || followPartition != want.followPartition) {
          return (
            ok: false,
            error:
                'Opslaan leek te lukken, maar zichtbaarheid van partitie '
                '${want.number} staat niet in house.json. Opnieuw proberen.',
            warning: null,
          );
        }
      }
    }
  } catch (_) {
    // Network blip on verify — house write already returned 2xx; continue.
  }

  // 2. Also push to the Satel Python service (live status list + knoppen).
  try {
    final res = await http
        .post(
          Uri.parse('$satelBase/satel/config'),
          headers: _satelHeaders(token: token, jsonBody: true),
          body: jsonEncode({
            'host': 'keep',
            'partitions': clean.map((p) => p.toJson()).toList(),
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 204 && res.statusCode != 200) {
      return (
        ok: true,
        error: null,
        warning: _satelErrorDetail(res.body) ??
            'Opgeslagen in house.json. Satel-dienst weigerde live-update '
                '(HTTP ${res.statusCode}) — opnieuw Opslaan.',
      );
    }
  } catch (e) {
    return (
      ok: true,
      error: null,
      warning:
          'Opgeslagen in house.json. Satel-dienst reageerde niet op tijd — '
          'Herladen of opnieuw Opslaan voor live knoppen.',
    );
  }

  return (ok: true, error: null, warning: null);
}

/// ETHM-1 / INT-ETHER address. Other config fields are left as-is.
Future<({bool ok, String? error})> saveSatelConnection({
  required String host,
  required int port,
  String? token,
}) async {
  try {
    final res = await http
        .post(
          Uri.parse('$satelBase/satel/config'),
          headers: _satelHeaders(token: token, jsonBody: true),
          body: jsonEncode({'host': host.trim(), 'port': port}),
        )
        .timeout(const Duration(seconds: 6));
    if (res.statusCode == 204) return (ok: true, error: null);
    return (
      ok: false,
      error: _satelErrorDetail(res.body) ?? 'HTTP ${res.statusCode}',
    );
  } catch (e) {
    return (ok: false, error: e.toString());
  }
}

/// Save the zone → sensor → room mapping to the Satel service.
/// Sends `host: 'keep'` so the service preserves host/partitions/PIN.
Future<({bool ok, String? error})> saveSatelZones(
    List<SatelZoneMapping> zones, {String? token}) async {
  try {
    final res = await http
        .post(
          Uri.parse('$satelBase/satel/config'),
          headers: _satelHeaders(token: token, jsonBody: true),
          body: jsonEncode({
            'host': 'keep',
            'zone_mapping': zones.map((z) => z.toJson()).toList(),
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 204) {
      return (
        ok: false,
        error: _satelErrorDetail(res.body) ?? 'HTTP ${res.statusCode}',
      );
    }
    // Round-trip: a later outputs-save used to rewrite stale zone rooms.
    try {
      final check = await http
          .get(
            Uri.parse('$satelBase/satel/config'),
            headers: _satelHeaders(token: token),
          )
          .timeout(const Duration(seconds: 6));
      if (check.statusCode == 200) {
        final saved = SatelServiceConfig.fromJson(
                jsonDecode(check.body) as Map<String, dynamic>)
            .zoneMappings;
        final byNum = {for (final z in saved) z.zoneNumber: z};
        for (final want in zones) {
          final got = byNum[want.zoneNumber];
          if (got == null ||
              got.roomId != want.roomId ||
              got.visible != want.visible) {
            return (
              ok: false,
              error:
                  'Opslaan leek te lukken, maar zone ${want.zoneNumber} '
                  'staat niet goed in de alarmdienst. Opnieuw proberen.',
            );
          }
        }
      }
    } catch (_) {
      // Network blip on verify — write already returned 204.
    }
    return (ok: true, error: null);
  } catch (e) {
    return (ok: false, error: e.toString());
  }
}

/// Save output → door → room mapping to the Satel service.
Future<({bool ok, String? error})> saveSatelOutputs(
    List<SatelOutputMapping> outputs, {String? token}) async {
  try {
    final res = await http
        .post(
          Uri.parse('$satelBase/satel/config'),
          headers: _satelHeaders(token: token, jsonBody: true),
          body: jsonEncode({
            'host': 'keep',
            'output_mapping': outputs.map((o) => o.toJson()).toList(),
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 204) return (ok: true, error: null);
    return (
      ok: false,
      error: _satelErrorDetail(res.body) ?? 'HTTP ${res.statusCode}',
    );
  } catch (e) {
    return (ok: false, error: e.toString());
  }
}

/// Open a mapped Satel door/gate output.
///
/// When [confirmed] is false the server may reply `needs_confirm` if the
/// output requires confirmation (always, or while armed).
Future<({bool ok, bool needsConfirm, String? reason, bool alarmActive, String? error})>
    openSatelDoor(
  int outputNumber, {
  String? token,
  String? pin,
  bool confirmed = false,
}) async {
  try {
    final res = await http
        .post(
          Uri.parse('$satelBase/satel/open-door'),
          headers: _satelHeaders(token: token, jsonBody: true),
          body: jsonEncode({
            'output': outputNumber,
            'confirmed': confirmed,
            if (pin != null && pin.isNotEmpty) 'pin': pin,
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 200) {
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      return (
        ok: j['ok'] == true,
        needsConfirm: j['needs_confirm'] == true,
        reason: j['reason'] as String?,
        alarmActive: j['alarm_active'] == true,
        error: null,
      );
    }
    return (
      ok: false,
      needsConfirm: false,
      reason: null,
      alarmActive: false,
      error: _satelErrorDetail(res.body) ?? 'HTTP ${res.statusCode}',
    );
  } catch (e) {
    return (
      ok: false,
      needsConfirm: false,
      reason: null,
      alarmActive: false,
      error: e.toString(),
    );
  }
}

/// Set or clear the AES integration key on the Satel service.
/// Pass an empty string to disable encryption (plain-text connection).
/// The key is write-only: the server never returns it via the API.
Future<({bool ok, String? error})> saveSatelEncryptionKey(
    String key, {String? token}) async {
  try {
    final res = await http
        .post(
          Uri.parse('$satelBase/satel/config'),
          headers: _satelHeaders(token: token, jsonBody: true),
          body: jsonEncode({'host': 'keep', 'integration_key': key}),
        )
        .timeout(const Duration(seconds: 6));
    if (res.statusCode == 204) return (ok: true, error: null);
    return (
      ok: false,
      error: _satelErrorDetail(res.body) ?? 'HTTP ${res.statusCode}',
    );
  } catch (e) {
    return (ok: false, error: e.toString());
  }
}

/// Read partition + zone names from the panel. Does not save.
Future<({bool ok, String? error, SatelDiscoverResult? data})>
    discoverSatelPanel({String? token}) async {
  try {
    final res = await http
        .get(
          Uri.parse('$satelBase/satel/discover'),
          headers: _satelHeaders(token: token),
        )
        .timeout(const Duration(seconds: 180));
    if (res.statusCode == 200) {
      return (
        ok: true,
        error: null,
        data: SatelDiscoverResult.fromJson(
            jsonDecode(res.body) as Map<String, dynamic>),
      );
    }
    return (
      ok: false,
      error: _satelErrorDetail(res.body) ?? 'HTTP ${res.statusCode}',
      data: null,
    );
  } catch (e) {
    return (ok: false, error: e.toString(), data: null);
  }
}

/// Set or overwrite the stored arm/disarm PIN on the server.
/// The PIN is write-only: the server never returns it via the API.
Future<({bool ok, String? error})> saveSatelPin(
    String pin, {String? token}) async {
  try {
    final res = await http
        .post(
          Uri.parse('$satelBase/satel/pin'),
          headers: _satelHeaders(token: token, jsonBody: true),
          body: jsonEncode({'pin': pin}),
        )
        .timeout(const Duration(seconds: 6));
    if (res.statusCode == 204) return (ok: true, error: null);
    return (
      ok: false,
      error: _satelErrorDetail(res.body) ?? 'HTTP ${res.statusCode}',
    );
  } catch (e) {
    return (ok: false, error: e.toString());
  }
}

// ---------------------------------------------------------------------------
// Demo-alarm — zelfde scherm, geen Satel-paneel
// ---------------------------------------------------------------------------

class DemoAlarm {
  DemoAlarm._();
  static final instance = DemoAlarm._();

  final List<void Function()> _listeners = [];
  Timer? _armTimer;
  DateTime? _exitDeadline;
  SatelPartitionState _partition = SatelPartitionState.disarmed;
  final Set<int> _bypassed = {};

  SatelStatus status = demoAlarmStatus(
    SatelPartitionState.disarmed,
    bypassed: const {},
  );

  void listen(void Function() fn) => _listeners.add(fn);

  void unlisten(void Function() fn) => _listeners.remove(fn);

  void reset() {
    _armTimer?.cancel();
    _armTimer = null;
    _exitDeadline = null;
    _partition = SatelPartitionState.disarmed;
    _bypassed.clear();
    _emit();
  }

  ({bool ok, String? error}) tryArm({String? pin, bool skipPin = false}) {
    final error = _checkPin(pin, skip: skipPin);
    if (error != null) return (ok: false, error: error);
    _armTimer?.cancel();
    _partition = SatelPartitionState.exitDelay;
    _exitDeadline = DateTime.now().add(kDemoExitDelay);
    _emit();
    _armTimer = Timer(kDemoExitDelay, () {
      if (_partition != SatelPartitionState.exitDelay) return;
      _partition = SatelPartitionState.armed;
      _exitDeadline = null;
      _emit();
    });
    return (ok: true, error: null);
  }

  ({bool ok, String? error}) tryDisarm({String? pin, bool skipPin = false}) {
    final error = _checkPin(pin, skip: skipPin);
    if (error != null) return (ok: false, error: error);
    _armTimer?.cancel();
    _armTimer = null;
    _exitDeadline = null;
    _partition = SatelPartitionState.disarmed;
    _emit();
    return (ok: true, error: null);
  }

  ({bool ok, String? error}) tryClearAlarm({String? pin, bool skipPin = false}) {
    final error = _checkPin(pin, skip: skipPin);
    if (error != null) return (ok: false, error: error);
    if (_partition == SatelPartitionState.alarm ||
        _partition == SatelPartitionState.fireAlarm) {
      _partition = SatelPartitionState.armed;
      _emit();
    }
    return (ok: true, error: null);
  }

  ({bool ok, String? error}) tryBypass(
    List<int> zones, {
    required bool bypass,
    String? pin,
  }) {
    if (pin != null && pin.isNotEmpty && pin != kDemoPin) {
      return (ok: false, error: 'Onjuiste code. Democode is $kDemoPin.');
    }
    // Zelfde Satel-regel: alleen bij uitgeschakelde partitie.
    if (_partition != SatelPartitionState.disarmed) {
      return (
        ok: false,
        error: bypass
            ? 'Overbruggen kan alleen als het alarm uit staat.'
            : 'Herstellen kan alleen als het alarm uit staat.',
      );
    }
    for (final zone in zones) {
      if (bypass) {
        _bypassed.add(zone);
      } else {
        _bypassed.remove(zone);
      }
    }
    _emit();
    return (ok: true, error: null);
  }

  String? _checkPin(String? pin, {required bool skip}) {
    if (skip || pin == kDemoPin) return null;
    return 'Onjuiste code. Democode is $kDemoPin.';
  }

  void _emit() {
    status = demoAlarmStatus(
      _partition,
      bypassed: _bypassed,
      exitDeadline:
          _partition == SatelPartitionState.exitDelay ? _exitDeadline : null,
    );
    for (final listener in List<void Function()>.of(_listeners)) {
      listener();
    }
  }
}

/// Zelfde uitlooplengte als de aanname in [SatelEntryDelayLayer] (~30 s,
/// waarvan de laatste 10 s snelle piepen) — anders springt demo meteen naar
/// de snelle fase en klinkt het anders dan live Satel.
const kDemoExitDelay = Duration(seconds: 30);

SatelStatus demoAlarmStatus(
  SatelPartitionState partition, {
  required Set<int> bypassed,
  DateTime? exitDeadline,
}) {
  SatelZone zone(
    int number,
    String name,
    String room,
    String roomId,
    String type, {
    bool violated = false,
  }) {
    return SatelZone(
      zoneNumber: number,
      name: name,
      room: room,
      roomId: roomId,
      deviceType: type,
      violated: violated && !bypassed.contains(number),
      bypassed: bypassed.contains(number),
      // Zonder partition denkt de UI dat Uitlezen+Opslaan nog moet.
      partition: 1,
    );
  }

  // Zone-roomId's matchen de demowoning (= gesanitizede house.json).
  final zones = [
    zone(1, 'Beweging woonkamer', 'Woonkamer', 'room-living', 'pir_beweging'),
    zone(2, 'Raam keuken', 'Keuken', 'room-kitchen', 'magneetcontact'),
    zone(3, 'Voordeur', 'Hal', 'room-hall', 'magneetcontact'),
    zone(4, 'Raam master', 'Master Bedroom', 'room-master', 'magneetcontact'),
    zone(5, 'Beweging hal', 'Hal', 'room-hall', 'pir_beweging'),
    zone(
      6,
      'Raam slaapkamer voor',
      'Slaapkamer voor',
      'rm-14102114-516a-40cc-9446-c12eb823327b',
      'magneetcontact',
    ),
    zone(
      7,
      'Raam slaapkamer achter',
      'Slaapkamer achter',
      'rm-268e7d26-b37c-422f-9f68-2e02fbcff842',
      'magneetcontact',
    ),
  ];

  final byRoom = <String, List<SatelZone>>{};
  for (final item in zones) {
    byRoom.putIfAbsent(item.room, () => []).add(item);
  }

  final inExit = partition == SatelPartitionState.exitDelay;
  final exitFinal = inExit &&
      exitDeadline != null &&
      !exitDeadline.difference(DateTime.now()).isNegative &&
      exitDeadline.difference(DateTime.now()) <= const Duration(seconds: 10);

  return SatelStatus(
    connected: true,
    partitions: [
      SatelPartitionInfo(
        number: 1,
        name: 'Woning',
        state: partition,
        exitFinal: exitFinal,
      ),
    ],
    rooms: [
      for (final entry in byRoom.entries)
        SatelRoom(
          room: entry.key,
          violated: entry.value.any((item) => item.violated),
          sensors: entry.value,
        ),
    ],
    allZones: zones,
    exitDeadline: exitDeadline,
  );
}

