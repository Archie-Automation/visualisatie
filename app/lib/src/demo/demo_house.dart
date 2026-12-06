import 'dart:convert';

import '../energy_state.dart';
import '../models.dart';
import 'demo_house_json.dart';

/// Vast demohuis = gesanitizede kopie van `config/house.json`.
/// Alleen buswaarden veranderen; er gaat niets het netwerk op.
class DemoHouseData {
  DemoHouseData({
    required this.config,
    required this.bus,
    required this.mediaIds,
    required this.livingMediaId,
    required this.wtwId,
    required this.issuedGas,
    required this.energy,
    required this.discreteFireplaceIds,
  });

  final HouseConfig config;
  final Map<String, dynamic> bus;
  final List<String> mediaIds;
  final String livingMediaId;
  final String wtwId;
  final int issuedGas;
  final EnergySnapshot energy;
  final List<String> discreteFireplaceIds;
}

DemoHouseData? _cached;

DemoHouseData get demoHouse => _cached ??= _build();

/// Demo prices for the current local day. The euro totals live on [demoHouse].
EnergySnapshot demoEnergyNow() {
  final now = DateTime.now();
  final day = DateTime(now.year, now.month, now.day);
  return demoHouse.energy.copyWith(
    priceHours: [
      for (var h = 0; h < 24; h++)
        EnergyPriceHour(
          fromMs: day.add(Duration(hours: h)).millisecondsSinceEpoch,
          tillMs: day.add(Duration(hours: h + 1)).millisecondsSinceEpoch,
          importEur: h >= 7 && h < 21 ? 0.31 : 0.24,
          exportEur: 0.08,
        ),
    ],
  );
}

DemoHouseData _build() {
  final root = jsonDecode(kDemoHouseJson) as Map<String, dynamic>;
  final config = HouseConfig.fromJson(root);
  final bus = <String, dynamic>{};
  final discreteFireplaces = <String>[];

  void put(String? ga, dynamic value) {
    if (ga == null || ga.isEmpty) return;
    bus.putIfAbsent(ga, () => value);
  }

  void putMapGa(Object? node, dynamic value, {String key = 'ga'}) {
    if (node is! Map) return;
    put(node[key] as String?, value);
    put(node['statusGa'] as String?, value);
  }

  void seedDevice(Device d) {
    switch (d.type) {
      case DeviceType.lightSwitch:
      case DeviceType.switchActuator:
        final on = d.name.toLowerCase().contains('sfeer') ||
            d.name.toLowerCase().contains('spot');
        put(d.ga['switch'], on);
        put(d.ga['switch_status'], on);
        put(d.ga['on'], on);
      case DeviceType.lightDimmer:
        final on = d.favorite || d.name.toLowerCase().contains('sfeer');
        final pct = on ? 40 : 0;
        put(d.ga['switch'], on);
        put(d.ga['switch_status'], on);
        put(d.ga['dim_value'], pct);
        put(d.ga['dim_status'], pct);
      case DeviceType.rgbwWw:
        for (final k in ['r', 'g', 'b', 'w', 'ww', 'cw', 'on', 'bright']) {
          put(d.ga[k], k == 'on' ? false : 0);
        }
        put(d.ga['rgb232'], {'red': 0, 'green': 0, 'blue': 0});
        put(d.ga['composite'], <int>[]);
      case DeviceType.shading:
      case DeviceType.positionActuator:
        put(d.ga['position'], 0);
        put(d.ga['position_status'], 0);
        put(d.ga['slat'], 50);
        put(d.ga['slat_status'], 50);
        put(d.ga['moving'], false);
        put(d.ga['up_down'], false);
        put(d.ga['stop'], false);
      case DeviceType.climate:
        put(d.ga['setpoint'], 21.0);
        put(d.ga['setpoint_status'], 21.0);
        put(d.ga['actual_temp'], 20.6);
        put(d.ga['hvac_mode'], true);
        put(d.ga['hvac_mode_status'], true);
        put(d.ga['heat_demand'], false);
        put(d.ga['cool_demand'], false);
        put(d.ga['mode'], 1);
        put(d.ga['mode_status'], 1);
      case DeviceType.fireplace:
        final fp = d.raw['fireplace'];
        if (fp is! Map) break;
        final discrete = fp['controlMode'] == 'discrete';
        if (discrete) discreteFireplaces.add(d.id);
        putMapGa(fp['onOff'], false);
        putMapGa(fp['flame'], 0);
        putMapGa(fp['safetyLockout'], false);
        final dl = fp['discreteLevel'];
        if (dl is Map) {
          for (final key in ['on', 'off', 'up', 'down']) {
            putMapGa(dl[key], false);
          }
        }
      case DeviceType.ac:
        final ac = d.raw['ac'];
        if (ac is! Map) break;
        putMapGa(ac['onOff'], false);
        putMapGa(ac['setpoint'], 21.0);
        putMapGa(ac['mode'], 1);
        putMapGa(ac['fanSpeed'], 1);
        putMapGa(ac['actualTemp'], 21.2);
      case DeviceType.fan:
        final fan = d.raw['fan'];
        if (fan is Map) {
          putMapGa(fan['onOff'], false);
          putMapGa(fan['speed'], 0);
          putMapGa(fan['oscillate'], false);
          putMapGa(fan['direction'], false);
          final mv = fan['mv'];
          if (mv is Map) {
            for (final v in mv.values) {
              putMapGa(v, false);
            }
          }
        }
        put(d.ga['switch'], false);
        put(d.ga['switch_status'], false);
        put(d.ga['speed'], 0);
        put(d.ga['speed_status'], 0);
      case DeviceType.universal:
        final uni = d.raw['universal'];
        if (uni is! Map) break;
        final buttons = uni['buttons'];
        if (buttons is List) {
          for (final b in buttons) {
            if (b is! Map) continue;
            put(b['statusGa'] as String?, false);
            final action = b['action'];
            if (action is Map) put(action['ga'] as String?, false);
            final actionOff = b['actionOff'];
            if (actionOff is Map) put(actionOff['ga'] as String?, false);
          }
        }
        final level = uni['level'];
        if (level is Map) {
          put(level['ga'] as String?, 0);
          put(level['statusGa'] as String?, 0);
        }
      case DeviceType.wtw:
        final wtw = d.raw['wtw'];
        final z = wtw is Map ? wtw['zehnder'] : null;
        if (z is Map) {
          put(z['faultGa'] as String?, false);
          put(z['filterGa'] as String?, false);
          put(z['filterDaysGa'] as String?, 42);
          put(z['boostTimeGa'] as String?, 0);
          put(z['boostTimeStatusGa'] as String?, 0);
          for (final id in [
            'away',
            'stand1',
            'stand2',
            'stand3',
            'auto',
            'boost',
          ]) {
            put(z['${id}StatusGa'] as String?, id == 'auto');
            put(z['${id}Ga'] as String?, false);
          }
        }
      case DeviceType.melding:
        final m = d.raw['melding'];
        final items = m is Map ? m['items'] : null;
        if (items is List) {
          for (final item in items) {
            if (item is! Map) continue;
            put(item['ga'] as String?, false);
            put(item['resetGa'] as String?, false);
          }
        }
      case DeviceType.mediaSonos:
      case DeviceType.mediaBluesound:
      case DeviceType.mediaHeos:
      case DeviceType.camera:
      case DeviceType.intercom:
      case DeviceType.lutronHomeworks:
      case DeviceType.unknown:
        break;
    }

    // Catch-all: any remaining GA keys get a safe default.
    for (final e in d.ga.entries) {
      final k = e.key.toLowerCase();
      if (bus.containsKey(e.value)) continue;
      if (k.contains('temp') || k.contains('setpoint') || k.contains('celsius')) {
        put(e.value, 21.0);
      } else if (k.contains('percent') ||
          k.contains('dim') ||
          k.contains('position') ||
          k.contains('speed') ||
          k.contains('slat') ||
          k.contains('flame')) {
        put(e.value, 0);
      } else {
        put(e.value, false);
      }
    }
  }

  for (final d in config.allDevices) {
    seedDevice(d);
  }

  // Energy GAs from injected block.
  final energy = root['energy'];
  if (energy is Map) {
    final knx = energy['knx'];
    if (knx is Map) {
      put(knx['gridPowerGa'] as String?, -800);
      put(knx['solarPowerGa'] as String?, 3200);
      put(knx['housePowerGa'] as String?, 2000);
      put(knx['importEnergyGa'] as String?, 12450.2);
      put(knx['exportEnergyGa'] as String?, 3102.4);
      put(knx['solarEnergyGa'] as String?, 8420.5);
      put(knx['gasGa'] as String?, 842.4);
      put(knx['batteryPowerGa'] as String?, -400);
      put(knx['batterySocGa'] as String?, 76);
    }
  }

  // Scene action GAs (pulse/switch targets) so scene runner never hits null.
  for (final scene in config.scenes) {
    for (final a in scene.actions) {
      if (bus.containsKey(a.ga)) continue;
      final v = a.value;
      bus[a.ga] = v is bool || v is num ? v : false;
    }
  }

  final mediaIds = [
    for (final d in config.allDevices)
      if (d.type == DeviceType.mediaSonos ||
          d.type == DeviceType.mediaBluesound ||
          d.type == DeviceType.mediaHeos)
        d.id,
  ];
  final livingMediaId = mediaIds.isEmpty
      ? ''
      : mediaIds.firstWhere(
          (id) => id.toLowerCase().contains('living') ||
              (config.deviceById(id)?.name.toLowerCase().contains('woon') ??
                  false),
          orElse: () => mediaIds.first,
        );
  final wtw = config.allDevices.where((d) => d.type == DeviceType.wtw);
  final wtwId = wtw.isEmpty ? '' : wtw.first.id;

  const energySnap = EnergySnapshot(
    enabled: true,
    gridPowerW: -800,
    solarPowerW: 3200,
    batteryPowerW: -400,
    batterySoc: 76,
    housePowerW: 2000,
    importEnergyKwh: 12450.2,
    exportEnergyKwh: 3102.4,
    solarEnergyKwh: 8420.5,
    gasM3: 842.4,
    todayImportKwh: 3.6,
    todayExportKwh: 8.1,
    todaySolarKwh: 14.2,
    todayGasM3: 0.8,
    todayCostEur: 1.04,
    todayFeedInEur: 0.65,
    todayNetEur: 0.39,
    todayGasCostEur: 0.96,
    importPriceEurPerKwh: 0.266,
    exportPriceEurPerKwh: 0.08,
    gasPriceEurPerM3: 1.246,
    tempoEurPerHour: -0.064,
  );

  return DemoHouseData(
    config: config,
    bus: bus,
    mediaIds: mediaIds,
    livingMediaId: livingMediaId,
    wtwId: wtwId,
    issuedGas: bus.length,
    energy: energySnap,
    discreteFireplaceIds: discreteFireplaces,
  );
}
