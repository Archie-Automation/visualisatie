import 'package:archie_os/src/demo/demo_house.dart';
import 'package:archie_os/src/demo/demo_logs.dart';
import 'package:archie_os/src/log_api.dart';
import 'package:flutter_test/flutter_test.dart';

LogSeriesData _series(LogData data, String role) =>
    data.series.firstWhere((s) => s.role == role);

double _setpointAt(List<LogPoint> steps, int ts) {
  var value = steps.first.value;
  for (final p in steps) {
    if (p.ts > ts) break;
    value = p.value;
  }
  return value;
}

void main() {
  test('demo measured temperature approaches the active setpoint', () {
    final device = demoHouse.config.allDevices
        .firstWhere((d) => d.id == 'dev-living-thermostat');
    final actualGa = device.ga['actual_temp']!;
    final actualNow = (demoHouse.bus[actualGa] as num).toDouble();

    final toMs = DateTime(2026, 12, 20, 18, 0).millisecondsSinceEpoch;
    final fromMs = toMs - 24 * 3600 * 1000;
    final data = demoLogHistory(
      id: 'thermostat-${device.id}',
      fromMs: fromMs,
      toMs: toMs,
      maxPoints: 400,
    )!;

    final measured = _series(data, 'measured').points;
    final setpoints = _series(data, 'setpoint').points;
    expect(measured, isNotEmpty);
    expect(measured.last.value, closeTo(actualNow, 0.02));
    expect(setpoints.last.value, 21.0);

    // Na een setpointwissel wordt het verschil met de ingestelde temperatuur kleiner.
    var checkedApproach = false;
    for (var i = 1; i < setpoints.length; i++) {
      final changeAt = setpoints[i].ts;
      final target = setpoints[i].value;
      final before = measured.where((p) => p.ts <= changeAt).toList();
      final later = measured
          .where((p) => p.ts >= changeAt + 2 * 3600 * 1000)
          .toList();
      if (before.isEmpty || later.isEmpty) continue;
      final errBefore = (before.last.value - target).abs();
      final errLater = (later.first.value - target).abs();
      expect(errLater, lessThan(errBefore));
      checkedApproach = true;
    }
    expect(checkedApproach, isTrue);

    // Geen losse ruislijn: gemeten blijft in de buurt van het actieve setpoint.
    for (final p in measured) {
      final sp = _setpointAt(setpoints, p.ts);
      expect((p.value - sp).abs(), lessThan(1.6));
    }
  });
}
