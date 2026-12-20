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

  // Deterministisch per venster, zodat dezelfde periode dezelfde curve geeft.
  final seed = deviceId.hashCode ^ (fromMs ~/ (15 * 60 * 1000));
  final rnd = math.Random(seed);

  double setpointAt(int ts) {
    // Het laatste stuk volgt de stand die de thermostaat nu toont.
    if (span < 6 * 3600 * 1000 || toMs - ts <= 90 * 60 * 1000) {
      return setpoint;
    }
    final hour = DateTime.fromMillisecondsSinceEpoch(ts).hour;
    final night = hour >= 23 || hour < 6;
    if (!night) return setpoint;
    return heating ? setpoint - 1.0 : setpoint + 1.0;
  }

  double? lastSp;
  for (var i = 0; i <= steps; i++) {
    final ts = (fromMs + (i * stepMs)).round().clamp(fromMs, toMs);
    final sp = setpointAt(ts);
    if (lastSp == null || (sp - lastSp).abs() > 0.01) {
      setpoints.add(LogPoint(ts, sp));
      lastSp = sp;
    }
  }
  if (setpoints.isEmpty || setpoints.last.value != setpoint) {
    setpoints.add(LogPoint(toMs, setpoint));
  }

  // Kamer volgt het setpoint met traagheid. Verwarmen loopt van onderaf op,
  // koelen zakt van bovenaf naar de ingestelde temperatuur.
  const tauMs = 40 * 60 * 1000;
  final firstSp = setpoints.first.value;
  var temp = heating ? firstSp - 0.7 : firstSp + 0.7;
  for (var i = 0; i <= steps; i++) {
    final ts = (fromMs + (i * stepMs)).round().clamp(fromMs, toMs);
    final sp = setpointAt(ts);
    if (i > 0) {
      final alpha = 1 - math.exp(-stepMs / tauMs);
      temp += (sp - temp) * alpha;
      temp += (rnd.nextDouble() - 0.5) * 0.05;
    }
    measured.add(LogPoint(ts, temp));
  }

  // Eindigen op de gemeten temperatuur van de tegel, zonder de vorm te knikken.
  if (measured.isNotEmpty) {
    final shift = actualNow - measured.last.value;
    for (var i = 0; i < measured.length; i++) {
      final value = (measured[i].value + shift).clamp(5.0, 35.0);
      measured[i] = LogPoint(
        measured[i].ts,
        double.parse(value.toStringAsFixed(2)),
      );
    }
  }

  modes.add(LogPoint(fromMs, heating ? 1.0 : 0.0));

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
