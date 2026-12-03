import 'package:archie_os/src/demo/demo_bus.dart';
import 'package:archie_os/src/demo/demo_house.dart';
import 'package:archie_os/src/demo/demo_schedules.dart';
import 'package:archie_os/src/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('demowoning mirrors sanitized house.json layout', () {
    final house = demoHouse.config;
    expect(
      house.floors.map((floor) => floor.name),
      ['Begane Grond', '1e Verdieping', '2e Verdieping'],
    );
    expect(
      house.floors[0].rooms.map((room) => room.name),
      ['Woonkamer', 'Keuken', 'Hal'],
    );
    expect(house.floors[1].rooms.map((room) => room.name), ['Master Bedroom']);
    expect(
      house.floors[2].rooms.map((room) => room.name),
      ['Slaapkamer voor', 'Slaapkamer achter'],
    );

    final living = house.floors[0].rooms[0];
    expect(
      living.devices.where((device) => device.type == DeviceType.fireplace),
      hasLength(1),
    );
    expect(
      living.devices.where((device) => device.type == DeviceType.shading).length,
      greaterThanOrEqualTo(1),
    );
    expect(house.projectName, 'Archie');
    expect(house.energyEnabled, isTrue);
    expect(demoHouse.energy.housePowerW, 2000);
    expect(demoHouse.energy.gridPowerW, -800);
    expect(demoHouse.energy.todayImportKwh, 3.6);
    expect(
      demoHouse.energy.exportPriceEurPerKwh,
      isNot(demoHouse.energy.importPriceEurPerKwh),
    );
    expect(
      house.allDevices
          .where((device) => device.type == DeviceType.wtw)
          .map((d) => d.name),
      ['WTW'],
    );
    expect(house.cameras, hasLength(3));
    expect(house.intercoms, hasLength(1));
    expect(house.satelEnabled, isTrue);
    expect(demoHouse.mediaIds, isNotEmpty);
    expect(demoHouse.discreteFireplaceIds, isNotEmpty);
    expect(demoHouse.bus.length, greaterThan(20));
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

  test('demo fireplace discrete and rgbw channel patch', () {
    final cfg = demoHouse.config;
    final fpId = demoHouse.discreteFireplaceIds.first;
    final fpPatches = demoCommandPatches(cfg, demoHouse.bus, {
      'kind': 'fireplace.discrete',
      'deviceId': fpId,
      'action': 'on',
    });
    expect(fpPatches, isNotEmpty);

    final rgb = cfg.allDevices.firstWhere((d) => d.type == DeviceType.rgbwWw);
    final rgbPatches = demoCommandPatches(cfg, demoHouse.bus, {
      'kind': 'rgbw_ww.channel',
      'deviceId': rgb.id,
      'channel': 'r',
      'value': 200,
    });
    expect(rgbPatches[rgb.ga['r']], 200);
  });
}
