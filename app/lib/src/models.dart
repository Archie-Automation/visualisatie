// Mirrors the backend house.json tree.

import 'package:flutter/material.dart';

import 'roles.dart';

enum DeviceType {
  lightSwitch,
  lightDimmer,
  /// KNX aan/uit zonder lamp-categorie (stekker, pomp, …).
  switchActuator,
  rgbwWw,
  shading,
  positionActuator,
  climate,
  mediaSonos,
  mediaBluesound,
  mediaHeos,
  camera,
  intercom,
  fireplace,
  ac,
  fan,
  universal,
  wtw,
  melding,
  lutronHomeworks,
  unknown;

  static DeviceType fromJson(String s) => switch (s) {
        'light_switch' => lightSwitch,
        'light_dimmer' => lightDimmer,
        'switch_actuator' => switchActuator,
        'rgbw_ww' => rgbwWw,
        'shading' => shading,
        'position_actuator' => positionActuator,
        'climate' => climate,
        'media_sonos' => mediaSonos,
        'media_bluesound' => mediaBluesound,
        'media_heos' => mediaHeos,
        'camera' => camera,
        'intercom' => intercom,
        'fireplace' => fireplace,
        'ac' => ac,
        'fan' => fan,
        'universal' => universal,
        'wtw' => wtw,
        'melding' => melding,
        'lutron_homeworks' => lutronHomeworks,
        _ => unknown,
      };

  bool get isMedia =>
      this == DeviceType.mediaSonos ||
      this == DeviceType.mediaBluesound ||
      this == DeviceType.mediaHeos;
}

/// Shading variants; controls icon, labels and UI behaviour.
enum ShadingSubtype {
  blind,
  roller,
  curtain,
  jalousie,
  screen,
  sheers,
  awning;

  static ShadingSubtype fromJson(String? s) => switch (s) {
        'roller' => roller,
        'curtain' => curtain,
        'jalousie' => jalousie,
        'screen' => screen,
        'sheers' => sheers,
        'awning' => awning,
        _ => blind,
      };

  /// Value stored in house.json `subtype`.
  String get configValue => name;

  String get label => switch (this) {
        blind => 'Rolluik',
        roller => 'Rolgordijn',
        curtain => 'Gordijn',
        jalousie => 'Jaloezie',
        screen => 'Screen',
        sheers => 'Vitrage',
        awning => 'Markies',
      };

  IconData get tileIcon => switch (this) {
        blind => Icons.door_sliding_outlined,
        roller => Icons.roller_shades_outlined,
        curtain => Icons.curtains_outlined,
        jalousie => Icons.blinds_closed_outlined,
        screen => Icons.texture_outlined,
        sheers => Icons.curtains,
        awning => Icons.wb_sunny_outlined,
      };

  /// Open/dicht-knoppen (horizontaal) i.p.v. omhoog/omlaag.
  bool get usesHorizontalOpenClose =>
      this == curtain || this == sheers;

  /// Horizontale positie-slider in popup.
  bool get usesHorizontalPositionSlider => usesHorizontalOpenClose;

  /// 3-state status-icoon i.p.v. percentage in tegelkop.
  bool get showsPositionStateIcon =>
      this == curtain ||
      this == jalousie ||
      this == sheers ||
      this == screen ||
      this == roller ||
      this == awning;

  /// Stijl van het custom status-icoon (open / half / dicht).
  ShadingPositionIconStyle get positionIconStyle => switch (this) {
        curtain => ShadingPositionIconStyle.curtain,
        sheers => ShadingPositionIconStyle.sheers,
        jalousie => ShadingPositionIconStyle.blinds,
        blind => ShadingPositionIconStyle.shutter,
        roller => ShadingPositionIconStyle.roller,
        screen => ShadingPositionIconStyle.screen,
        awning => ShadingPositionIconStyle.awning,
      };
}

enum ShadingPositionIconStyle {
  curtain,
  sheers,
  blinds,
  roller,
  awning,
  shutter,
  screen,
}

/// A single "are you sure?" prompt parsed from config. The value in config
/// can be a boolean, a plain string (shorthand for the message), or an
/// object `{ title, message, pin }`.
///
/// When [pin] is a 4-digit string the dialog switches to PIN-entry mode:
/// the user must type the correct code before the action is executed.
class ConfirmPrompt {
  final String? title;
  final String? message;
  /// Optional 4-digit PIN. When set the dialog shows digit inputs instead
  /// of a simple "Doorgaan / Annuleren" button pair.
  final String? pin;

  const ConfirmPrompt({this.title, this.message, this.pin});

  /// Standaard waarschuwing bij openhaard aanzetten (zonder custom config).
  static const fireplaceOn = ConfirmPrompt(
    title: 'Weet u zeker dat u de haard aan wilt zetten?',
    message: 'Let op: volg bij het gebruik van de haard altijd de '
        'veiligheids- en bedieningsvoorschriften van de fabrikant.',
  );

  static ConfirmPrompt? fromJson(Object? v) {
    if (v == null) return null;
    if (v is bool) return v ? const ConfirmPrompt() : null;
    if (v is String) return ConfirmPrompt(message: v);
    if (v is Map) {
      return ConfirmPrompt(
        title: v['title'] as String?,
        message: v['message'] as String?,
        pin: v['pin'] as String?,
      );
    }
    return null;
  }
}

class DeviceConfirm {
  final ConfirmPrompt? on;
  final ConfirmPrompt? off;
  final Map<String, ConfirmPrompt> actions;

  const DeviceConfirm({
    this.on,
    this.off,
    this.actions = const {},
  });

  static DeviceConfirm? fromJson(Object? v) {
    if (v is! Map) return null;
    final actionsRaw = (v['actions'] as Map?) ?? const {};
    final actions = <String, ConfirmPrompt>{};
    actionsRaw.forEach((k, val) {
      final p = ConfirmPrompt.fromJson(val);
      if (p != null) actions[k as String] = p;
    });
    return DeviceConfirm(
      on: ConfirmPrompt.fromJson(v['on']),
      off: ConfirmPrompt.fromJson(v['off']),
      actions: actions,
    );
  }
}

class Device {
  final String id;
  final String name;
  final DeviceType type;
  final bool favorite;
  final Map<String, String> ga;
  final Map<String, dynamic> raw;
  final DeviceConfirm? confirm;

  const Device({
    required this.id,
    required this.name,
    required this.type,
    required this.favorite,
    required this.ga,
    required this.raw,
    this.confirm,
  });

  /// Shading subtype (defaults to `blind`). Only meaningful for `shading`.
  ShadingSubtype get shadingSubtype =>
      ShadingSubtype.fromJson(raw['subtype'] as String?);

  /// Whether the UI should prefer a continuous slider over stepped buttons.
  /// Defaults to `true` for shading, `true` for fireplace/fan, otherwise
  /// whatever the config says.
  bool get preferSlider {
    final v = raw['slider'];
    if (v is bool) return v;
    return type == DeviceType.shading ||
        type == DeviceType.positionActuator ||
        type == DeviceType.fireplace ||
        type == DeviceType.fan;
  }

  /// Zelfde KNX-object als zonwering (up/down, positie %, lamellen).
  bool get usesPositionControl =>
      type == DeviceType.shading || type == DeviceType.positionActuator;

  /// Klep/raam hoort bij Zonwering / gordijn tenzij de installateur het uitzet.
  bool get showInShadingVisualization {
    if (type == DeviceType.shading) return true;
    if (type != DeviceType.positionActuator) return false;
    return raw['showInShading'] != false;
  }

  /// Positie-aansturing: bus 0% is dicht en 100% is open.
  bool get invertPositionStatus =>
      type == DeviceType.positionActuator && raw['invertPosition'] == true;

  /// Buspercentage naar de app-conventie: 0 = open, 100 = dicht.
  double positionClosedFromBus(double busPercent) {
    final bus = busPercent.clamp(0, 100).toDouble();
    if (!invertPositionStatus) return bus;
    return 100 - bus;
  }

  /// App-conventie (0 = open, 100 = dicht) terug naar het buspercentage.
  double positionBusFromClosed(double closedPercent) {
    final closed = closedPercent.clamp(0, 100).toDouble();
    if (!invertPositionStatus) return closed;
    return 100 - closed;
  }

  /// Klantstatus: dicht alleen "Gesloten", anders het open-percentage ervoor.
  String positionActuatorStatusLabel(double busPercent) {
    final closed = positionClosedFromBus(busPercent).round().clamp(0, 100);
    if (closed >= 100) return 'Gesloten';
    return '${100 - closed}% open';
  }

  /// `knx` (standaard) of `lutron` — direct Homeworks #OUTPUT i.p.v. KNX-GA.
  String get busControl {
    final s = (raw['control'] as String?)?.trim();
    if (s == null || s.isEmpty) return 'knx';
    return s;
  }

  bool get isLutronBusControl => busControl == 'lutron';

  Map<String, dynamic>? get lutronOutputMap {
    final o = raw['lutronOutput'];
    if (o is Map<String, dynamic>) return o;
    if (o is Map) return Map<String, dynamic>.from(o);
    return null;
  }

  bool get isLutronShade => type == DeviceType.shading && isLutronBusControl;

  int? get lutronIntegrationId {
    final v = raw['lutronIntegrationId'] ?? lutronOutputMap?['integrationId'];
    if (v is num) return v.toInt();
    return null;
  }

  /// Zelfde zone als de gordijnpositie, of een aparte lamelzone.
  int? get lutronSlatIntegrationId {
    final v = raw['lutronSlatIntegrationId'];
    if (v is num && v >= 1) return v.toInt();
    return null;
  }

  factory Device.fromJson(Map<String, dynamic> j) {
    final gaMap = (j['ga'] as Map?) ?? const {};
    return Device(
      id: j['id'] as String,
      name: j['name'] as String,
      type: DeviceType.fromJson(j['type'] as String),
      favorite: (j['favorite'] as bool?) ?? false,
      ga: gaMap.map((k, v) => MapEntry(k as String, v as String)),
      raw: Map<String, dynamic>.from(j),
      confirm: DeviceConfirm.fromJson(j['confirm']),
    );
  }

  /// Intercom flagged to appear on the Camera's page (view-only).
  bool get listedInCamerasOverview {
    if (type != DeviceType.intercom) return false;
    final o = raw['intercom'];
    return o is Map && o['showInCameras'] == true;
  }
}

/// Extra systeemtegel op het dashboard (naam + icoon).
class CustomHouseSystem {
  const CustomHouseSystem({
    required this.id,
    required this.name,
    this.icon = 'grid',
    this.deviceIds = const [],
    this.buildingId,
    this.confirmWhenArmed,
  });

  final String id;
  final String name;
  final String icon;
  /// Extra apparaten op deze tegel (naast type/`systemId`), mag overal vandaan.
  final List<String> deviceIds;

  /// KNX-deurbevestiging bij alarm. `null` = volg deurnaam-heuristiek.
  final bool? confirmWhenArmed;

  factory CustomHouseSystem.fromJson(Map<String, dynamic> j) {
    final icon = (j['icon'] as String? ?? 'grid').trim();
    final ids = <String>[];
    final raw = j['deviceIds'];
    if (raw is List) {
      for (final e in raw) {
        final id = e?.toString().trim() ?? '';
        if (id.isNotEmpty) ids.add(id);
      }
    }
    final cwa = j['confirmWhenArmed'];
    return CustomHouseSystem(
      id: (j['id'] as String? ?? '').trim(),
      name: (j['name'] as String? ?? '').trim(),
      icon: icon.isEmpty ? 'grid' : icon,
      deviceIds: ids,
      buildingId: _nonEmpty(j['buildingId']),
      confirmWhenArmed: cwa is bool ? cwa : null,
    );
  }

  /// Zet de tegel alleen op dit gebouw. Leeg = volgen waar de apparaten staan.
  final String? buildingId;
}

/* --------------------------------------------------------------------- */
/*  Scenes                                                               */
/* --------------------------------------------------------------------- */

/// A UI-friendly role enum, mapped 1:1 with the backend's scene roles.
enum SceneRole {
  switch_,
  dimValue,
  setpoint,
  position,
  sceneNumber,
  bit,
  byte,
  percent,
  temperature,
  rawBytes,
  rgb232,
  pulse;

  static SceneRole fromJson(String s) => switch (s) {
        'switch' => SceneRole.switch_,
        'dim_value' => SceneRole.dimValue,
        'setpoint' => SceneRole.setpoint,
        'position' => SceneRole.position,
        'scene_number' => SceneRole.sceneNumber,
        'bit' => SceneRole.bit,
        'byte' => SceneRole.byte,
        'percent' => SceneRole.percent,
        'temperature' => SceneRole.temperature,
        'raw_bytes' => SceneRole.rawBytes,
        'rgb232' => SceneRole.rgb232,
        'pulse' => SceneRole.pulse,
        _ => SceneRole.bit,
      };

  String toJson() => switch (this) {
        SceneRole.switch_ => 'switch',
        SceneRole.dimValue => 'dim_value',
        SceneRole.setpoint => 'setpoint',
        SceneRole.position => 'position',
        SceneRole.sceneNumber => 'scene_number',
        SceneRole.bit => 'bit',
        SceneRole.byte => 'byte',
        SceneRole.percent => 'percent',
        SceneRole.temperature => 'temperature',
        SceneRole.rawBytes => 'raw_bytes',
        SceneRole.rgb232 => 'rgb232',
        SceneRole.pulse => 'pulse',
      };

  /// Whether the role's value is a boolean rather than a number.
  bool get isBoolean => this == SceneRole.switch_ || this == SceneRole.bit;

  String get humanName => switch (this) {
        SceneRole.switch_ => 'Schakelen (bit)',
        SceneRole.dimValue => 'Dimmen (0–100%)',
        SceneRole.setpoint => 'Setpoint (°C)',
        SceneRole.position => 'Zonwering (0–100%)',
        SceneRole.sceneNumber => 'Scene nummer',
        SceneRole.bit => 'Bit (ruw)',
        SceneRole.byte => 'Byte (0–255)',
        SceneRole.percent => 'Percentage (0–100)',
        SceneRole.temperature => 'Temperatuur (°C)',
        SceneRole.rawBytes => 'Ruwe bytes (1–14)',
        SceneRole.rgb232 => 'RGB DPT 232',
        SceneRole.pulse => 'Puls (DPT1)',
      };
}

class SceneAction {
  final String ga;
  final SceneRole role;
  final Object value; // bool or num
  final int? delayMs;
  final int? pulseMs;

  const SceneAction({
    required this.ga,
    required this.role,
    required this.value,
    this.delayMs,
    this.pulseMs,
  });

  factory SceneAction.fromJson(Map<String, dynamic> j) => SceneAction(
        ga: j['ga'] as String,
        role: SceneRole.fromJson(j['role'] as String),
        value: j['value'] as Object,
        delayMs: (j['delayMs'] as num?)?.toInt(),
        pulseMs: (j['pulseMs'] as num?)?.toInt(),
      );

  Map<String, dynamic> toJson() => {
        'ga': ga,
        'role': role.toJson(),
        'value': value,
        if (delayMs != null) 'delayMs': delayMs,
        if (pulseMs != null) 'pulseMs': pulseMs,
      };

  SceneAction copyWith({
    String? ga,
    SceneRole? role,
    Object? value,
    int? delayMs,
    int? pulseMs,
  }) =>
      SceneAction(
        ga: ga ?? this.ga,
        role: role ?? this.role,
        value: value ?? this.value,
        delayMs: delayMs ?? this.delayMs,
        pulseMs: pulseMs ?? this.pulseMs,
      );
}

class SceneMediaAction {
  final String deviceId;
  final String kind;
  final String? action;
  final int? value;
  final bool? muted;
  final String? presetId;
  final String? presetName;
  final String? uri;
  final int? delayMs;

  const SceneMediaAction({
    required this.deviceId,
    required this.kind,
    this.action,
    this.value,
    this.muted,
    this.presetId,
    this.presetName,
    this.uri,
    this.delayMs,
  });

  factory SceneMediaAction.transport(
    String deviceId,
    String action, {
    int? delayMs,
  }) =>
      SceneMediaAction(
        deviceId: deviceId,
        kind: 'transport',
        action: action,
        delayMs: delayMs,
      );

  factory SceneMediaAction.volume(
    String deviceId,
    int value, {
    int? delayMs,
  }) =>
      SceneMediaAction(
        deviceId: deviceId,
        kind: 'volume',
        value: value.clamp(0, 100),
        delayMs: delayMs,
      );

  factory SceneMediaAction.mute(
    String deviceId,
    bool muted, {
    int? delayMs,
  }) =>
      SceneMediaAction(
        deviceId: deviceId,
        kind: 'mute',
        muted: muted,
        delayMs: delayMs,
      );

  factory SceneMediaAction.preset(
    String deviceId,
    String presetId, {
    String? name,
    String? uri,
    int? delayMs,
  }) =>
      SceneMediaAction(
        deviceId: deviceId,
        kind: 'preset',
        presetId: presetId,
        presetName: name,
        uri: uri,
        delayMs: delayMs,
      );

  factory SceneMediaAction.fromJson(Map<String, dynamic> j) => SceneMediaAction(
        deviceId: j['deviceId'] as String,
        kind: j['kind'] as String,
        action: j['action'] as String?,
        value: (j['value'] as num?)?.toInt(),
        muted: j['muted'] as bool?,
        presetId: j['presetId'] as String?,
        presetName: j['presetName'] as String?,
        uri: j['uri'] as String?,
        delayMs: (j['delayMs'] as num?)?.toInt(),
      );

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'kind': kind,
        if (action != null) 'action': action,
        if (value != null) 'value': value,
        if (muted != null) 'muted': muted,
        if (presetId != null) 'presetId': presetId,
        if (presetName != null) 'presetName': presetName,
        if (uri != null) 'uri': uri,
        if (delayMs != null) 'delayMs': delayMs,
      };
}

class Scene {
  final String id;
  final String name;
  final String? icon;
  final String? color;
  final List<SceneAction> actions;
  final List<SceneMediaAction> mediaActions;
  final String? knxGa;
  final int? knxNumber;
  final String? knxSrc;
  final String? knxSwitchName;
  final String? knxButtonName;
  final List<String> members;
  /// Gebouwen waar deze dashboard-scene zichtbaar is. Leeg = het eerste gebouw.
  final List<String> buildingIds;
  /// Oud enkelvoudig veld. Lezen blijft werken; opslaan gebruikt [buildingIds].
  final String? buildingId;

  const Scene({
    required this.id,
    required this.name,
    required this.actions,
    this.icon,
    this.color,
    this.mediaActions = const [],
    this.knxGa,
    this.knxNumber,
    this.knxSrc,
    this.knxSwitchName,
    this.knxButtonName,
    this.members = const [],
    this.buildingIds = const [],
    this.buildingId,
  });

  /// `buildingIds` wint. Anders het oude enkele `buildingId`.
  List<String> get effectiveBuildingIds {
    if (buildingIds.isNotEmpty) return buildingIds;
    final one = buildingId;
    if (one != null && one.isNotEmpty) return [one];
    return const [];
  }

  bool get isKnxHardware => knxGa != null && knxNumber != null;

  factory Scene.fromJson(Map<String, dynamic> j) {
    final knx = j['knx'];
    return Scene(
      id: j['id'] as String,
      name: j['name'] as String,
      icon: j['icon'] as String?,
      color: j['color'] as String?,
      actions: ((j['actions'] as List?) ?? const [])
          .map((a) => SceneAction.fromJson(a as Map<String, dynamic>))
          .toList(),
      mediaActions: ((j['mediaActions'] as List?) ?? const [])
          .map((a) => SceneMediaAction.fromJson(a as Map<String, dynamic>))
          .toList(),
      knxGa: knx is Map ? knx['ga'] as String? : null,
      knxNumber: knx is Map ? (knx['number'] as num?)?.toInt() : null,
      knxSrc: knx is Map ? (knx['src'] as String?)?.trim() : null,
      knxSwitchName: knx is Map ? (knx['switchName'] as String?)?.trim() : null,
      knxButtonName: knx is Map ? (knx['buttonName'] as String?)?.trim() : null,
      buildingIds: _stringList(j['buildingIds']),
      buildingId: _nonEmpty(j['buildingId']),
      members: ((j['members'] as List?) ?? const [])
          .map((e) => '$e')
          .where((e) => e.isNotEmpty)
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (icon != null) 'icon': icon,
        if (color != null) 'color': color,
        'actions': actions.map((a) => a.toJson()).toList(),
        if (mediaActions.isNotEmpty)
          'mediaActions': mediaActions.map((a) => a.toJson()).toList(),
        if (knxGa != null && knxNumber != null)
          'knx': {
            'ga': knxGa,
            'number': knxNumber,
            if (knxSrc != null && knxSrc!.isNotEmpty) 'src': knxSrc,
            if (knxSwitchName != null && knxSwitchName!.isNotEmpty)
              'switchName': knxSwitchName,
        if (knxButtonName != null && knxButtonName!.isNotEmpty)
          'buttonName': knxButtonName,
          },
        if (effectiveBuildingIds.isNotEmpty)
          'buildingIds': effectiveBuildingIds,
        if (effectiveBuildingIds.length == 1)
          'buildingId': effectiveBuildingIds.first,
        if (members.isNotEmpty) 'members': members,
      };

  Scene copyWith({
    String? name,
    String? icon,
    String? color,
    List<SceneAction>? actions,
    List<SceneMediaAction>? mediaActions,
    String? knxGa,
    int? knxNumber,
    String? knxSrc,
    String? knxSwitchName,
    String? knxButtonName,
    List<String>? members,
    List<String>? buildingIds,
    String? buildingId,
  }) =>
      Scene(
        id: id,
        name: name ?? this.name,
        icon: icon ?? this.icon,
        color: color ?? this.color,
        actions: actions ?? this.actions,
        mediaActions: mediaActions ?? this.mediaActions,
        knxGa: knxGa ?? this.knxGa,
        knxNumber: knxNumber ?? this.knxNumber,
        knxSrc: knxSrc ?? this.knxSrc,
        knxSwitchName: knxSwitchName ?? this.knxSwitchName,
        knxButtonName: knxButtonName ?? this.knxButtonName,
        members: members ?? this.members,
        buildingIds: buildingIds ?? this.buildingIds,
        buildingId: buildingIds != null ? null : (buildingId ?? this.buildingId),
      );
}

String? _nonEmpty(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}

List<String> _stringList(Object? raw) {
  if (raw is! List) return const [];
  final out = <String>[];
  for (final e in raw) {
    final id = _nonEmpty(e);
    if (id != null && !out.contains(id)) out.add(id);
  }
  return out;
}

/* --------------------------------------------------------------------- */
/*  Rooms / floors / config                                              */
/* --------------------------------------------------------------------- */

class Room {
  final String id;
  final String name;
  final String? icon;
  final String? cover;
  final List<Device> devices;
  final List<Scene> scenes;

  const Room({
    required this.id,
    required this.name,
    required this.devices,
    required this.scenes,
    this.icon,
    this.cover,
  });

  factory Room.fromJson(Map<String, dynamic> j) => Room(
        id: j['id'] as String,
        name: j['name'] as String,
        icon: j['icon'] as String?,
        cover: j['cover'] as String?,
        devices: ((j['devices'] as List?) ?? const [])
            .map((d) => Device.fromJson(d as Map<String, dynamic>))
            .toList(),
        scenes: ((j['scenes'] as List?) ?? const [])
            .map((s) => Scene.fromJson(s as Map<String, dynamic>))
            .toList(),
      );
}

class Building {
  final String id;
  final String name;
  final int order;
  final String? icon;

  const Building({
    required this.id,
    required this.name,
    required this.order,
    this.icon,
  });

  factory Building.fromJson(Map<String, dynamic> j) {
    final name = (j['name'] as String?)?.trim();
    return Building(
      id: (j['id'] as String? ?? '').trim(),
      name: (name == null || name.isEmpty) ? 'Gebouw' : name,
      order: (j['order'] as int?) ?? 0,
      icon: j['icon'] as String?,
    );
  }
}

class Floor {
  final String id;
  final String name;
  final int order;
  final String? icon;
  /// Leeg = het eerste gebouw, zodra er meerdere gebouwen zijn.
  final String? buildingId;
  final List<Room> rooms;

  const Floor({
    required this.id,
    required this.name,
    required this.order,
    required this.rooms,
    this.icon,
    this.buildingId,
  });

  factory Floor.fromJson(Map<String, dynamic> j) => Floor(
        id: j['id'] as String,
        name: j['name'] as String,
        order: (j['order'] as int?) ?? 0,
        icon: j['icon'] as String?,
        buildingId: _nonEmpty(j['buildingId']),
        rooms: ((j['rooms'] as List?) ?? const [])
            .map((r) => Room.fromJson(r as Map<String, dynamic>))
            .toList(),
      );
}

class CurrentUser {
  final String id;
  final String username;
  final String? displayName;
  final String role;
  final bool canEditScenes;
  final bool enabled;
  final DateTime? doorbellMutedUntil;

  const CurrentUser({
    required this.id,
    required this.username,
    required this.role,
    required this.canEditScenes,
    this.displayName,
    this.enabled = true,
    this.doorbellMutedUntil,
  });

  bool get isInstaller => isInstallerRole(role);
  bool get isSuperUser => isSuperUserRole(role);
  bool get isStaff => isStaffRole(role);
  bool get isAdmin => isInstaller;

  bool get doorbellSilent {
    final until = doorbellMutedUntil;
    if (until == null) return false;
    return until.isAfter(DateTime.now());
  }

  factory CurrentUser.fromJson(Map<String, dynamic> j) {
    final access = (j['access'] as Map?) ?? const {};
    final role = j['role'] as String? ?? 'user';
    final editRaw = access['editScenes'];
    final canEdit =
        isStaffRole(role) || (editRaw == null ? true : editRaw == true);
    final muteRaw = (j['doorbellMutedUntil'] as String?)?.trim();
    return CurrentUser(
      id: j['id'] as String,
      username: j['username'] as String,
      role: role,
      displayName: j['displayName'] as String?,
      canEditScenes: canEdit,
      enabled: j['enabled'] != false,
      doorbellMutedUntil:
          muteRaw == null || muteRaw.isEmpty ? null : DateTime.tryParse(muteRaw),
    );
  }
}

List<KnxSceneLearnAddress> _parseKnxSceneLearnAddresses(Map? sl) {
  final raw = sl?['addresses'];
  if (raw is! List) return const [];
  final out = <KnxSceneLearnAddress>[];
  for (final e in raw) {
    if (e is String) {
      final ga = e.trim();
      if (ga.isNotEmpty) out.add(KnxSceneLearnAddress(ga: ga));
      continue;
    }
    if (e is! Map) continue;
    final ga = '${e['ga'] ?? ''}'.trim();
    if (ga.isEmpty) continue;
    final name = '${e['name'] ?? ''}'.trim();
    final roomId = '${e['roomId'] ?? ''}'.trim();
    final switchName = '${e['switchName'] ?? ''}'.trim();
    final buttonName = '${e['buttonName'] ?? ''}'.trim();
    final physicalAddress = '${e['physicalAddress'] ?? ''}'.trim();
    out.add(KnxSceneLearnAddress(
      ga: ga,
      name: name.isEmpty ? null : name,
      roomId: roomId.isEmpty ? null : roomId,
      switchName: switchName.isEmpty ? null : switchName,
      buttonName: buttonName.isEmpty ? null : buttonName,
      physicalAddress: physicalAddress.isEmpty ? null : physicalAddress,
    ));
  }
  return out;
}

/// Scene-GA uit technische configuratie (`knxSceneLearn.addresses`).
class KnxSceneLearnAddress {
  final String ga;
  final String? name;
  final String? roomId;
  final String? switchName;
  final String? buttonName;
  final String? physicalAddress;

  const KnxSceneLearnAddress({
    required this.ga,
    this.name,
    this.roomId,
    this.switchName,
    this.buttonName,
    this.physicalAddress,
  });
}

/// Cached O(1) device-by-id lookup. Rebuilds when the config instance changes.
class _DeviceByIdCache {
  HouseConfig? _cfg;
  Map<String, Device> _map = const {};

  Device? lookup(HouseConfig cfg, String id) {
    if (!identical(_cfg, cfg)) {
      final m = <String, Device>{};
      for (final d in cfg.intercoms) { m[d.id] = d; }
      for (final d in cfg.cameras) { m[d.id] = d; }
      for (final d in cfg.allDevices) { m.putIfAbsent(d.id, () => d); }
      _map = m;
      _cfg = cfg;
    }
    return _map[id];
  }
}

final _deviceByIdCache = _DeviceByIdCache();

class HouseConfig {
  final String projectId;
  final String projectName;
  /// IANA timezone from `project.timezone` (astro / schedules).
  final String timezone;
  /// Project geo for sunrise/sunset (`project.location`).
  final double? locationLat;
  final double? locationLon;
  final List<Building> buildings;
  final List<Floor> floors;
  /// KNX/Lutron devices NOT placed in any room. Visible in Systemen and
  /// favourites, but not in the room navigator.
  final List<Device> globalDevices;
  /// Extra systeemtegels (naam + icoon), naast de vaste tegels per apparaattype.
  final List<CustomHouseSystem> customHouseSystems;
  final List<Device> cameras;
  final List<Device> intercoms;
  final List<Scene> scenes;
  final CurrentUser? me;
  /// Wandtablet idle / screensaver defaults uit house.json (`displayPanel`).
  final Map<String, dynamic>? displayPanelJson;
  /// `house.knx.outdoorTemperatureGa` — vereist voor screensaver buitentemp.
  final String? outdoorTemperatureGa;
  /// Optioneel: Archie OS server stuurt serverklok naar deze GAs (`house.knx.timeGa` / `dateGa`).
  final String? knxTimeGa;
  final String? knxDateGa;
  /// Satel / inbraakalarm aanwezig en aangezet in house.json.
  final bool satelEnabled;
  /// `house.knxAlarm.enabled` — KNX-alarm onder Systemen, naast of zonder Satel.
  final bool knxAlarmEnabled;
  /// `house.energy.enabled` — KNX-energiesnapshot onder Systemen.
  final bool energyEnabled;
  /// KNX-scene inlezen vanaf muurknop (installer/superuser).
  final bool knxSceneLearnEnabled;
  /// Scene-GAs die de installer heeft ingevuld (met optionele ruimte).
  final List<KnxSceneLearnAddress> knxSceneLearnAddresses;
  /// Huislogica, alleen naam en scene-ids. Nodig vóór een scene gewist wordt.
  final List<LogicSceneRef> logicSceneRefs;

  const HouseConfig({
    required this.projectId,
    required this.projectName,
    this.timezone = 'Europe/Amsterdam',
    this.locationLat,
    this.locationLon,
    this.buildings = const [],
    required this.floors,
    this.globalDevices = const [],
    this.customHouseSystems = const [],
    required this.cameras,
    required this.intercoms,
    required this.scenes,
    this.me,
    this.displayPanelJson,
    this.outdoorTemperatureGa,
    this.knxTimeGa,
    this.knxDateGa,
    this.satelEnabled = false,
    this.knxAlarmEnabled = false,
    this.energyEnabled = false,
    this.knxSceneLearnEnabled = false,
    this.knxSceneLearnAddresses = const [],
    this.logicSceneRefs = const [],
  });

  factory HouseConfig.fromJson(Map<String, dynamic> j) {
    final users = (j['users'] as List?) ?? const [];
    final me = users.isNotEmpty
        ? CurrentUser.fromJson(users.first as Map<String, dynamic>)
        : null;
    final project = (j['project'] as Map?) ?? const {};
    final loc = project['location'] as Map?;
    return HouseConfig(
      projectId: (project['id'] as String?) ?? '',
      projectName: (project['name'] as String?) ?? '',
      timezone: (project['timezone'] as String?) ?? 'Europe/Amsterdam',
      locationLat: (loc?['lat'] as num?)?.toDouble(),
      locationLon: (loc?['lon'] as num?)?.toDouble(),
      buildings: ((j['buildings'] as List?) ?? const [])
          .whereType<Map>()
          .map((b) => Building.fromJson(Map<String, dynamic>.from(b)))
          .where((b) => b.id.isNotEmpty)
          .toList()
        ..sort((a, b) => a.order.compareTo(b.order)),
      floors: ((j['floors'] as List?) ?? const [])
          .map((f) => Floor.fromJson(f as Map<String, dynamic>))
          .toList()
        ..sort((a, b) => a.order.compareTo(b.order)),
      globalDevices: ((j['devices'] as List?) ?? const [])
          .map((d) => Device.fromJson(d as Map<String, dynamic>))
          .toList(),
      customHouseSystems: ((j['houseSystems'] as List?) ?? const [])
          .map((s) => CustomHouseSystem.fromJson(s as Map<String, dynamic>))
          .where((s) => s.id.isNotEmpty && s.name.isNotEmpty)
          .toList(),
      cameras: ((j['cameras'] as List?) ?? const [])
          .map((d) => Device.fromJson(d as Map<String, dynamic>))
          .toList(),
      intercoms: ((j['intercoms'] as List?) ?? const [])
          .map((d) => Device.fromJson(d as Map<String, dynamic>))
          .toList(),
      scenes: ((j['scenes'] as List?) ?? const [])
          .map((s) => Scene.fromJson(s as Map<String, dynamic>))
          .toList(),
      me: me,
      displayPanelJson: j['displayPanel'] as Map<String, dynamic>?,
      outdoorTemperatureGa: () {
        final knx = j['knx'] as Map?;
        final fromKnx = (knx?['outdoorTemperatureGa'] as String?)?.trim();
        if (fromKnx != null && fromKnx.isNotEmpty) return fromKnx;
        final panel = j['displayPanel'] as Map?;
        final legacy = (panel?['temperatureGa'] as String?)?.trim();
        return (legacy != null && legacy.isNotEmpty) ? legacy : null;
      }(),
      knxTimeGa: () {
        final t = ((j['knx'] as Map?)?['timeGa'] as String?)?.trim();
        return (t != null && t.isNotEmpty) ? t : null;
      }(),
      knxDateGa: () {
        final t = ((j['knx'] as Map?)?['dateGa'] as String?)?.trim();
        return (t != null && t.isNotEmpty) ? t : null;
      }(),
      satelEnabled: (j['satel'] as Map?)?['enabled'] == true,
      knxAlarmEnabled: (j['knxAlarm'] as Map?)?['enabled'] == true,
      energyEnabled: (j['energy'] as Map?)?['enabled'] == true,
      knxSceneLearnEnabled: (j['knxSceneLearn'] as Map?)?['enabled'] == true,
      knxSceneLearnAddresses:
          _parseKnxSceneLearnAddresses(j['knxSceneLearn'] as Map?),
      logicSceneRefs: parseLogicSceneRefs(j['logics']),
    );
  }

  /// Vanaf twee gebouwen filtert het startscherm op het gekozen gebouw.
  bool get usesBuildings => buildings.length >= 2;

  /// Gebouw met de laagste `order`. Ongekoppelde verdiepingen en scenes horen hierbij.
  String? get defaultBuildingId =>
      buildings.isEmpty ? null : buildings.first.id;

  /// Bekend id blijft staan. Leeg of onbekend valt terug op [defaultBuildingId].
  /// Zonder meerdere gebouwen is het antwoord `null` (geen filter).
  String? resolveBuildingId(String? id) {
    if (!usesBuildings) return null;
    final trimmed = id?.trim() ?? '';
    if (trimmed.isNotEmpty) {
      for (final b in buildings) {
        if (b.id == trimmed) return b.id;
      }
    }
    return defaultBuildingId;
  }

  /// Query-parameter alleen als die een bestaand gebouw is én de kiezer aan staat.
  String? scopedBuildingId(String? id) {
    if (!usesBuildings) return null;
    final trimmed = id?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    for (final b in buildings) {
      if (b.id == trimmed) return b.id;
    }
    return null;
  }

  List<Floor> floorsIn(String? buildingId) {
    final scope = scopedBuildingId(buildingId);
    if (scope == null) return floors;
    return [
      for (final f in floors)
        if (resolveBuildingId(f.buildingId) == scope) f,
    ];
  }

  List<Scene> scenesIn(String? buildingId) {
    final scope = scopedBuildingId(buildingId);
    if (scope == null) return scenes;
    return [
      for (final s in scenes)
        if (sceneShowsIn(s, scope)) s,
    ];
  }

  /// Lege gebouwenlijst = alleen het eerste gebouw. Meerdere ids = in elk daarvan.
  bool sceneShowsIn(Scene scene, String scope) {
    final known = {for (final b in buildings) b.id};
    final ids = [
      for (final id in scene.effectiveBuildingIds)
        if (known.contains(id)) id,
    ];
    if (ids.isEmpty) return defaultBuildingId == scope;
    return ids.contains(scope);
  }

  /// Kamerapparaten volgen de verdieping. De rest gebruikt `buildingId` op het apparaat.
  bool deviceInBuilding(Device d, String? buildingId) {
    final scope = scopedBuildingId(buildingId);
    if (scope == null) return true;
    final floor = floorForDevice(d.id);
    final stored = floor != null ? floor.buildingId : _nonEmpty(d.raw['buildingId']);
    return resolveBuildingId(stored) == scope;
  }

  /// True als er minstens één scene-GA is ingevuld (Instellingen-tegel).
  bool get hasKnxSceneLearnAddresses => knxSceneLearnAddresses.isNotEmpty;

  /// Kamers waaraan een scene-GA is gekoppeld.
  Set<String> get knxSceneLearnRoomIds => {
        for (final a in knxSceneLearnAddresses)
          if (a.roomId != null && a.roomId!.isNotEmpty) a.roomId!,
      };

  /// All room-bound + global automation devices (no cameras/intercoms).
  Iterable<Device> get allDevices sync* {
    for (final f in floors) {
      for (final r in f.rooms) {
        yield* r.devices;
      }
    }
    yield* globalDevices;
  }

  /// Camera's-pagina: echte camera's plus deurbelcamera's met `showInCameras`.
  List<Device> get camerasOverview {
    final seen = <String>{};
    final out = <Device>[];
    for (final d in [...cameras, ...intercoms.where((d) => d.listedInCamerasOverview)]) {
      if (seen.add(d.id)) out.add(d);
    }
    return out;
  }

  Device? deviceById(String id) => _deviceByIdCache.lookup(this, id);

  /// Returns the [Room] that contains [deviceId], or `null` for global /
  /// camera / intercom devices.
  Room? roomForDevice(String deviceId) {
    for (final f in floors) {
      for (final r in f.rooms) {
        for (final d in r.devices) {
          if (d.id == deviceId) return r;
        }
      }
    }
    return null;
  }

  /// Returns the [Floor] that contains [deviceId] (via its room), or `null`.
  Floor? floorForDevice(String deviceId) {
    for (final f in floors) {
      for (final r in f.rooms) {
        for (final d in r.devices) {
          if (d.id == deviceId) return f;
        }
      }
    }
    return null;
  }

  /// Placement for lists, e.g. "Begane grond · Woonkamer". Null if not in a room.
  String? locationLabelForDevice(String deviceId) {
    final room = roomForDevice(deviceId);
    if (room == null) return null;
    final floor = floorForDevice(deviceId);
    if (floor != null) return '${floor.name} · ${room.name}';
    return room.name;
  }
}

/* --------------------------------------------------------------------- */
/*  Schedules                                                            */
/* --------------------------------------------------------------------- */

/// Seven booleans, Monday-first (ISO). `days[0]` = Monday … `days[6]` =
/// Sunday. Using a positional list (rather than a bitmask) keeps JSON
/// round-trips trivially readable.
typedef WeekdayMask = List<bool>;

/// Fallback Monday-to-Sunday mask (all true) — convenient default when
/// the user hasn't picked anything yet.
const WeekdayMask kAllDays = [true, true, true, true, true, true, true];

/// Guard used to bound astro triggers (e.g. "at sunset, but not before
/// 18:00" or "at sunrise, but not after sunrise+60min").
sealed class ScheduleGuard {
  const ScheduleGuard();

  Map<String, dynamic> toJson();

  static ScheduleGuard? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = raw['kind'];
    if (kind == 'time') return TimeGuard(time: raw['time'] as String);
    if (kind == 'astro') {
      return AstroGuard(
        event: AstroEvent.fromJson(raw['event'] as String),
        offsetMin: (raw['offsetMin'] as num?)?.toInt() ?? 0,
      );
    }
    return null;
  }
}

class TimeGuard extends ScheduleGuard {
  final String time; // "HH:MM"
  const TimeGuard({required this.time});
  @override
  Map<String, dynamic> toJson() => {'kind': 'time', 'time': time};
}

class AstroGuard extends ScheduleGuard {
  final AstroEvent event;
  final int offsetMin;
  const AstroGuard({required this.event, this.offsetMin = 0});
  @override
  Map<String, dynamic> toJson() => {
        'kind': 'astro',
        'event': event.toJson(),
        if (offsetMin != 0) 'offsetMin': offsetMin,
      };
}

enum AstroEvent {
  sunrise,
  sunset;

  String toJson() => name;
  static AstroEvent fromJson(String s) =>
      s == 'sunrise' ? AstroEvent.sunrise : AstroEvent.sunset;
  String get label => this == AstroEvent.sunrise ? 'Zonsopkomst' : 'Zonsondergang';
}

sealed class ScheduleTrigger {
  const ScheduleTrigger();

  WeekdayMask get days;
  Map<String, dynamic> toJson();

  static ScheduleTrigger fromJson(Map<String, dynamic> j) {
    final kind = j['kind'] as String;
    final days =
        (((j['days'] as List?) ?? kAllDays).map((e) => e == true).toList());
    while (days.length < 7) {
      days.add(false);
    }
    if (kind == 'time') {
      return TimeTrigger(
        time: j['time'] as String,
        days: days,
      );
    }
    return AstroTrigger(
      event: AstroEvent.fromJson(j['event'] as String),
      offsetMin: (j['offsetMin'] as num?)?.toInt() ?? 0,
      days: days,
      notBefore: ScheduleGuard.fromJson(j['notBefore']),
      notAfter: ScheduleGuard.fromJson(j['notAfter']),
    );
  }
}

class TimeTrigger extends ScheduleTrigger {
  final String time; // "HH:MM"
  @override
  final WeekdayMask days;
  const TimeTrigger({required this.time, required this.days});

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'time',
        'time': time,
        'days': days,
      };
}

class AstroTrigger extends ScheduleTrigger {
  final AstroEvent event;
  final int offsetMin;
  @override
  final WeekdayMask days;
  final ScheduleGuard? notBefore;
  final ScheduleGuard? notAfter;
  const AstroTrigger({
    required this.event,
    required this.days,
    this.offsetMin = 0,
    this.notBefore,
    this.notAfter,
  });

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'astro',
        'event': event.toJson(),
        if (offsetMin != 0) 'offsetMin': offsetMin,
        'days': days,
        if (notBefore != null) 'notBefore': notBefore!.toJson(),
        if (notAfter != null) 'notAfter': notAfter!.toJson(),
      };
}

sealed class ScheduleAction {
  const ScheduleAction();
  Map<String, dynamic> toJson();

  static ScheduleAction fromJson(Map<String, dynamic> j) {
    if (j['kind'] == 'scene') {
      return ScheduleSceneAction.fromJson(j);
    }
    if (j['kind'] == 'theme') {
      return ScheduleThemeAction(toLight: j['toLight'] == true);
    }
    final acts = ((j['actions'] as List?) ?? const [])
        .map((a) => SceneAction.fromJson(a as Map<String, dynamic>))
        .toList();
    return ScheduleActionsAction(actions: acts);
  }
}

class ScheduleSceneStep {
  final String sceneId;
  final int delayMs;
  const ScheduleSceneStep({required this.sceneId, this.delayMs = 0});

  factory ScheduleSceneStep.fromJson(Map<String, dynamic> j) =>
      ScheduleSceneStep(
        sceneId: j['sceneId'] as String,
        delayMs: (j['delayMs'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'sceneId': sceneId,
        if (delayMs > 0) 'delayMs': delayMs,
      };
}

class ScheduleSceneAction extends ScheduleAction {
  final String sceneId;
  final List<ScheduleSceneStep> steps;
  const ScheduleSceneAction({
    required this.sceneId,
    this.steps = const [],
  });

  List<ScheduleSceneStep> get effectiveSteps {
    if (steps.isNotEmpty) return steps;
    if (sceneId.isEmpty) return const [];
    return [ScheduleSceneStep(sceneId: sceneId)];
  }

  factory ScheduleSceneAction.fromJson(Map<String, dynamic> j) {
    final rawSteps = j['steps'];
    final parsed = <ScheduleSceneStep>[];
    if (rawSteps is List) {
      for (final s in rawSteps) {
        if (s is Map) {
          parsed.add(
            ScheduleSceneStep.fromJson(s.cast<String, dynamic>()),
          );
        }
      }
    }
    final id = (j['sceneId'] as String?) ??
        (parsed.isNotEmpty ? parsed.first.sceneId : '');
    return ScheduleSceneAction(
      sceneId: id,
      steps: parsed,
    );
  }

  @override
  Map<String, dynamic> toJson() {
    final eff = effectiveSteps;
    final first = eff.isNotEmpty ? eff.first.sceneId : sceneId;
    final needsSteps = eff.length > 1 || eff.any((s) => s.delayMs > 0);
    return {
      'kind': 'scene',
      'sceneId': first,
      if (needsSteps) 'steps': eff.map((s) => s.toJson()).toList(),
    };
  }
}

/// Local tablet Auto theme edge — never persisted to house schedules API.
class ScheduleThemeAction extends ScheduleAction {
  final bool toLight;
  const ScheduleThemeAction({required this.toLight});
  @override
  Map<String, dynamic> toJson() => {'kind': 'theme', 'toLight': toLight};
}

class ScheduleActionsAction extends ScheduleAction {
  final List<SceneAction> actions;
  const ScheduleActionsAction({required this.actions});
  @override
  Map<String, dynamic> toJson() => {
        'kind': 'actions',
        'actions': actions.map((a) => a.toJson()).toList(),
      };
}

sealed class ScheduleCondition {
  const ScheduleCondition();
  Map<String, dynamic> toJson();

  static ScheduleCondition? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = Map<String, dynamic>.from(raw);
    final kind = j['kind'] as String?;
    if (kind == 'logic') {
      return ScheduleLogicCondition(
        deviceId: j['deviceId'] as String? ?? '',
        buttonId: j['buttonId'] as String? ?? '',
        equals: j['equals'] == true,
      );
    }
    if (kind == 'device') {
      final acts = ((j['actions'] as List?) ?? const [])
          .whereType<Map>()
          .map((a) => SceneAction.fromJson(a.cast<String, dynamic>()))
          .toList();
      return ScheduleDeviceCondition(
        deviceId: j['deviceId'] as String? ?? '',
        actions: acts,
      );
    }
    return null;
  }
}

class ScheduleDeviceCondition extends ScheduleCondition {
  final String deviceId;
  final List<SceneAction> actions;
  const ScheduleDeviceCondition({
    required this.deviceId,
    required this.actions,
  });

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'device',
        'deviceId': deviceId,
        'actions': actions.map((a) => a.toJson()).toList(),
      };
}

class ScheduleLogicCondition extends ScheduleCondition {
  final String deviceId;
  final String buttonId;
  final bool equals;
  const ScheduleLogicCondition({
    required this.deviceId,
    required this.buttonId,
    required this.equals,
  });

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'logic',
        'deviceId': deviceId,
        'buttonId': buttonId,
        'equals': equals,
      };
}

class Schedule {
  final String id;
  final String name;
  final bool enabled;
  final ScheduleTrigger trigger;
  final ScheduleAction action;
  /// Einde actief venster; start = trigger van vandaag. Nodig voor catch-up.
  final ScheduleGuard? activeUntil;
  /// Bij aanzetten (false→true): vuur meteen als nu in [trigger, activeUntil).
  final bool catchUpOnEnable;
  final List<ScheduleCondition> conditions;
  final DateTime? lastRun;

  const Schedule({
    required this.id,
    required this.name,
    required this.enabled,
    required this.trigger,
    required this.action,
    this.activeUntil,
    this.catchUpOnEnable = false,
    this.conditions = const [],
    this.lastRun,
  });

  Schedule copyWith({
    String? name,
    bool? enabled,
    ScheduleTrigger? trigger,
    ScheduleAction? action,
    ScheduleGuard? activeUntil,
    bool? catchUpOnEnable,
    List<ScheduleCondition>? conditions,
    bool clearActiveUntil = false,
  }) =>
      Schedule(
        id: id,
        name: name ?? this.name,
        enabled: enabled ?? this.enabled,
        trigger: trigger ?? this.trigger,
        action: action ?? this.action,
        activeUntil:
            clearActiveUntil ? null : (activeUntil ?? this.activeUntil),
        catchUpOnEnable: catchUpOnEnable ?? this.catchUpOnEnable,
        conditions: conditions ?? this.conditions,
        lastRun: lastRun,
      );

  factory Schedule.fromJson(Map<String, dynamic> j) {
    final conds = <ScheduleCondition>[];
    for (final c in (j['conditions'] as List?) ?? const []) {
      final parsed = ScheduleCondition.fromJson(c);
      if (parsed != null) conds.add(parsed);
    }
    return Schedule(
        id: j['id'] as String,
        name: j['name'] as String,
        enabled: j['enabled'] == true,
        trigger: ScheduleTrigger.fromJson(
            (j['trigger'] as Map).cast<String, dynamic>()),
        action: ScheduleAction.fromJson(
            (j['action'] as Map).cast<String, dynamic>()),
        activeUntil: ScheduleGuard.fromJson(j['activeUntil']),
        catchUpOnEnable: j['catchUpOnEnable'] == true,
        conditions: conds,
        lastRun: j['lastRun'] is String
            ? DateTime.tryParse(j['lastRun'] as String)
            : null,
      );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'enabled': enabled,
        'trigger': trigger.toJson(),
        'action': action.toJson(),
        if (activeUntil != null) 'activeUntil': activeUntil!.toJson(),
        if (catchUpOnEnable) 'catchUpOnEnable': true,
        if (conditions.isNotEmpty)
          'conditions': conditions.map((c) => c.toJson()).toList(),
        if (lastRun != null) 'lastRun': lastRun!.toIso8601String(),
      };
}

/// Logica-regel, alleen de velden die een scene-verwijdering nodig heeft.
class LogicSceneRef {
  const LogicSceneRef({
    required this.name,
    required this.enabled,
    required this.sceneIds,
  });

  final String name;
  final bool enabled;
  final List<String> sceneIds;
}

List<LogicSceneRef> parseLogicSceneRefs(Object? raw) {
  if (raw is! List) return const [];
  final out = <LogicSceneRef>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final map = Map<String, dynamic>.from(item);
    final ids = <String>{};
    _collectLogicSceneIds(map, ids);
    if (ids.isEmpty) continue;
    final label = '${map['label'] ?? ''}'.trim();
    final description = '${map['description'] ?? ''}'.trim();
    final id = '${map['id'] ?? ''}'.trim();
    final name = label.isNotEmpty
        ? label
        : (description.isNotEmpty ? description : id);
    if (name.isEmpty) continue;
    out.add(LogicSceneRef(
      name: name,
      enabled: map['enabled'] != false,
      sceneIds: ids.toList(),
    ));
  }
  return out;
}

void _collectLogicSceneIds(Object? node, Set<String> out) {
  if (node is Map) {
    final id = node['sceneId'];
    if (id is String && id.trim().isNotEmpty) out.add(id.trim());
    for (final value in node.values) {
      _collectLogicSceneIds(value, out);
    }
    return;
  }
  if (node is List) {
    for (final value in node) {
      _collectLogicSceneIds(value, out);
    }
  }
}
