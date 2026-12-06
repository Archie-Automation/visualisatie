import 'package:archie_os/src/demo/demo_bus.dart';
import 'package:archie_os/src/demo/demo_house.dart';
import 'package:archie_os/src/demo/demo_schedules.dart';
import 'package:archie_os/src/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('demowoning mirrors live house buildings and rooms', () {
    final house = demoHouse.config;
    expect(house.usesBuildings, isTrue);
    expect(
      house.buildings.map((b) => b.name),
      ['Woning', 'Gastenverblijf'],
    );
    expect(house.floors.length, greaterThanOrEqualTo(5));

    final woningFloors = house.floorsIn(house.buildings.first.id);
    expect(
      woningFloors.map((f) => f.name).toList(),
      containsAll(['Begane Grond', '1e Verdieping', '2e Verdieping']),
    );
    final guestFloors = house.floorsIn(house.buildings[1].id);
    expect(guestFloors, isNotEmpty);
    expect(
      guestFloors.expand((f) => f.rooms).map((r) => r.name),
      containsAll(['Woonruimte', 'Slaapkamer']),
    );

    expect(house.projectName, 'Archie');
    expect(house.energyEnabled, isTrue);
    expect(demoHouse.energy.housePowerW, 2000);
    expect(house.cameras, hasLength(3));
    expect(house.intercoms, hasLength(1));
    expect(house.satelEnabled, isTrue);
    expect(demoHouse.mediaIds, isNotEmpty);
    expect(demoHouse.bus.length, greaterThan(20));
    expect(
      house.allDevices.any((d) => d.name == 'Afzuigkap'),
      isFalse,
    );
    expect(demoOutdoorSchedules(), isNotEmpty);
  });

  test('demo light switch patches bus without network', () {
    final cfg = demoHouse.config;
    final light = cfg.allDevices.firstWhere(
      (d) =>
          d.type == DeviceType.lightSwitch || d.type == DeviceType.lightDimmer,
    );
    final patches = demoCommandPatches(cfg, demoHouse.bus, {
      'kind': 'light.switch',
      'deviceId': light.id,
      'on': true,
    });
    expect(patches.values, isNotEmpty);
    expect(patches.values.any((v) => v == true || v == 100), isTrue);
  });

  test('demo lights each have a unique switch GA', () {
    final lights = demoHouse.config.allDevices.where(
      (d) =>
          d.type == DeviceType.lightSwitch ||
          d.type == DeviceType.lightDimmer ||
          d.type == DeviceType.switchActuator,
    );
    final seen = <String>{};
    for (final d in lights) {
      final sw = d.ga['switch'];
      expect(sw, isNotNull, reason: '${d.id} ${d.name}');
      expect(seen.contains(sw), isFalse, reason: 'shared $sw on ${d.name}');
      seen.add(sw!);
    }
    expect(seen.length, greaterThan(10));
  });

  test('demo fireplace discrete and rgbw channel patch', () {
    final cfg = demoHouse.config;
    expect(demoHouse.discreteFireplaceIds, isNotEmpty);
    final fpId = demoHouse.discreteFireplaceIds.first;
    final fpPatches = demoCommandPatches(cfg, demoHouse.bus, {
      'kind': 'fireplace.discrete',
      'deviceId': fpId,
      'action': 'on',
    });
    expect(fpPatches, isNotEmpty);

    final rgb = cfg.allDevices.where((d) => d.type == DeviceType.rgbwWw);
    if (rgb.isEmpty) return;
    final device = rgb.first;
    final channel = ['r', 'g', 'b', 'w', 'ww', 'cw']
        .firstWhere((k) => device.ga[k] != null, orElse: () => '');
    if (channel.isEmpty) return;
    final rgbPatches = demoCommandPatches(cfg, demoHouse.bus, {
      'kind': 'rgbw_ww.channel',
      'deviceId': device.id,
      'channel': channel,
      'value': 200,
    });
    expect(rgbPatches[device.ga[channel]], 200);
  });
}
