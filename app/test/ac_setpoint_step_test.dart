import 'package:archie_os/src/device_control_specs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('airco-stap is 0,1 0,5 of 1, anders 0,5', () {
    expect(acSetpointStep(0.1), 0.1);
    expect(acSetpointStep(0.5), 0.5);
    expect(acSetpointStep(1), 1);
    expect(acSetpointStep(null), 0.5);
    expect(acSetpointStep(0.2), 0.5);
  });

  test('min-knop met stap 1 gaat een hele graad omlaag', () {
    const spec = SetpointSpec(min: 16, max: 30, step: 1);
    expect(spec.snap(23 - spec.step), 22);
    expect(spec.snap(23.1 - spec.step), 22);
  });
}
