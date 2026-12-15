import 'dart:math' as math;

import '../log_api.dart';
import '../models.dart';
import 'demo_house.dart';

/// Thermostaat-logs voor de demowoning (geen server).
List<LogInfo> demoLogsList(HouseConfig cfg) {
  final out = <LogInfo>[];
  for (final d in cfg.allDevices) {
    if (d.type != DeviceType.climate) continue;
    final ga = d.ga;
    final actual = ga['actual_temp'];
    final setpoint = ga['setpoint_status'] ?? ga['setpoint'];
    final mode = ga['hvac_mode_status'] ?? ga['hvac_mode'];
    final series = <LogSeriesInfo>[
      if (actual != null && actual.isNotEmpty)
        LogSeriesInfo(ga: actual, label: 'Gemeten', unit: '°C', role: 'measured'),
      if (setpoint != null && setpoint.isNotEmpty)
        LogSeriesInfo(
          ga: setpoint,
          label: 'Ingesteld',
          unit: '°C',
          role: 'setpoint',
        ),
      if (mode != null && mode.isNotEmpty)
        LogSeriesInfo(ga: mode, label: 'Modus', role: 'mode'),
    ];
    if (series.isEmpty) continue;
    out.add(LogInfo(
      id: 'thermostat-${d.id}',
      name: d.name,
      kind: 'thermostat',
      series: series,
    ));
  }
  return out;
}

/// Synthetische geschiedenis voor demo-thermostaatgrafieken.
LogData? demoLogHistory({
  required String id,
  required int fromMs,
  required int toMs,
  required int maxPoints,
}) {
  if (!id.startsWith('thermostat-')) return null;
  final deviceId = id.substring('thermostat-'.length);
  final cfg = demoHouse.config;
  Device? device;
  for (final d in cfg.allDevices) {
    if (d.id == deviceId) {
      device = d;
      break;
    }
  }
  if (device == null || device.type != DeviceType.climate) return null;

  LogInfo? info;
  for (final l in demoLogsList(cfg)) {
    if (l.id == id) {
      info = l;
      break;
    }
  }
  if (info == null) return null;

  final bus = demoHouse.bus;
  final spGa = device.ga['setpoint_status'] ?? device.ga['setpoint'];
  final actGa = device.ga['actual_temp'];
  final modeGa = device.ga['hvac_mode_status'] ?? device.ga['hvac_mode'];
  final setpoint = _asDouble(bus[spGa ?? '']) ?? 21.0;
  final actualNow = _asDouble(bus[actGa ?? '']) ?? (setpoint - 0.4);
  final heating = () {
    final m = bus[modeGa ?? ''];
    if (m is num) return m >= 0.5;
    if (m is bool) return m;
    if (m is String) {
      final s = m.toLowerCase();
      if (s == '0' || s == 'false' || s == 'cool') return false;
      if (s == '1' || s == 'true' || s == 'heat') return true;
    }
    return true;
  }();

  final span = math.max(1, toMs - fromMs);
  final steps = math.min(maxPoints.clamp(24, 400), 240);
  final stepMs = span / steps;

  final measured = <LogPoint>[];
  final setpoints = <LogPoint>[];
  final modes = <LogPoint>[];

  // Deterministische “ademhaling” rond setpoint — zelfde curve bij zelfde window.
  final seed = deviceId.hashCode ^ (fromMs ~/ (15 * 60 * 1000));
  final rnd = math.Random(seed);

  var temp = actualNow;
  for (var i = 0; i <= steps; i++) {
    final ts = (fromMs + (i * stepMs)).round();
    final t = i / steps;
    // Dagelijkse golf + kleine ruis; trekt naar setpoint.
    final diurnal = math.sin(t * math.pi * 2 + seed * 0.01) * 0.55;
    final noise = (rnd.nextDouble() - 0.5) * 0.18;
    final pull = (setpoint - temp) * 0.08;
    temp = (temp + pull + diurnal * 0.04 + noise).clamp(16.0, 28.0);
    measured.add(LogPoint(ts, double.parse(temp.toStringAsFixed(2))));
  }

  // Setpoint als hold-stappen (paar veranderingen in het venster).
  final spChanges = <LogPoint>[
    LogPoint(fromMs, setpoint),
  ];
  if (span >= 6 * 3600 * 1000) {
    final mid = fromMs + span ~/ 3;
    final mid2 = fromMs + (2 * span) ~/ 3;
    spChanges.add(LogPoint(mid, setpoint + (heating ? 0.5 : -0.5)));
    spChanges.add(LogPoint(mid2, setpoint));
  }
  setpoints.addAll(spChanges);

  modes.add(LogPoint(fromMs, heating ? 1.0 : 0.0));
  if (span >= 24 * 3600 * 1000) {
    // Korte koel/verwarm-wisseling in lange vensters.
    final flip = fromMs + span ~/ 2;
    modes.add(LogPoint(flip, heating ? 0.0 : 1.0));
    modes.add(LogPoint(flip + span ~/ 5, heating ? 1.0 : 0.0));
  }

  final seriesOut = <LogSeriesData>[];
  for (final s in info.series) {
    final pts = switch (s.role) {
      'measured' => measured,
      'setpoint' => setpoints,
      'mode' => modes,
      _ => const <LogPoint>[],
    };
    seriesOut.add(LogSeriesData(
      ga: s.ga,
      label: s.label,
      unit: s.unit,
      role: s.role,
      points: pts,
    ));
  }

  return LogData(
    id: id,
    name: info.name,
    kind: 'thermostat',
    fromMs: fromMs,
    toMs: toMs,
    series: seriesOut,
  );
}

double? _asDouble(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}
