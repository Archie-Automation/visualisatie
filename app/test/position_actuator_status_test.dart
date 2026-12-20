import 'package:flutter_test/flutter_test.dart';

import 'package:archie_os/src/models.dart';

Device _actuator({bool invert = false}) => Device(
      id: 'raam-1',
      name: 'Raam',
      type: DeviceType.positionActuator,
      favorite: false,
      ga: const {'position': '1/1/1'},
      raw: invert ? const {'invertPosition': true} : const {},
    );

void main() {
  test('closed shows only Gesloten, otherwise open percent first', () {
    final device = _actuator();
    expect(device.positionActuatorStatusLabel(100), 'Gesloten');
    expect(device.positionActuatorStatusLabel(99.6), 'Gesloten');
    expect(device.positionActuatorStatusLabel(65), '35% open');
    expect(device.positionActuatorStatusLabel(0), '100% open');
  });

  test('invert treats bus 0 as closed and bus 35 as 35% open', () {
    final device = _actuator(invert: true);
    expect(device.positionActuatorStatusLabel(0), 'Gesloten');
    expect(device.positionActuatorStatusLabel(0.4), 'Gesloten');
    expect(device.positionActuatorStatusLabel(35), '35% open');
    expect(device.positionActuatorStatusLabel(100), '100% open');
    expect(device.positionClosedFromBus(35), 65);
    expect(device.positionBusFromClosed(65), 35);
  });

  test('shading ignores the invert flag', () {
    const shade = Device(
      id: 'doek-1',
      name: 'Doek',
      type: DeviceType.shading,
      favorite: false,
      ga: {'position': '1/1/2'},
      raw: {'invertPosition': true},
    );
    expect(shade.invertPositionStatus, isFalse);
    expect(shade.positionClosedFromBus(40), 40);
  });
}
