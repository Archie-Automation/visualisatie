import 'package:archie_os/src/models.dart';
import 'package:archie_os/src/scene_entry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const device = Device(
    id: 'd1',
    name: 'Spot',
    type: DeviceType.lightDimmer,
    favorite: false,
    ga: {
      'switch': '1/1/1',
      'dim_value': '1/1/2',
    },
    raw: {},
  );

  test('dimmer scene zet alleen de dimwaarde, geen schakelbit', () {
    final on = LightDimmerEntry(device: device, on: true, percent: 40);
    final onActions = on.toActions();
    expect(onActions, hasLength(1));
    expect(onActions.single.ga, '1/1/2');
    expect(onActions.single.role, SceneRole.dimValue);
    expect(onActions.single.value, 40);

    final off = LightDimmerEntry(device: device, on: false, percent: 0);
    final offActions = off.toActions();
    expect(offActions, hasLength(1));
    expect(offActions.single.ga, '1/1/2');
    expect(offActions.single.value, 0);
  });
}
