import 'package:archie_os/src/api.dart';
import 'package:archie_os/src/models.dart';
import 'package:archie_os/src/scene_entry.dart';
import 'package:flutter_test/flutter_test.dart';

Device twLamp({
  Map<String, String>? ga,
  Map<String, dynamic>? rgbwWw,
}) {
  return Device(
    id: 'tw1',
    name: 'TW lamp',
    type: DeviceType.rgbwWw,
    favorite: false,
    ga: ga ??
        const {
          'on': '1/1/1',
          'bright': '1/1/2',
          'cct': '1/1/3',
        },
    raw: {
      'rgbwWw': rgbwWw ??
          const {
            'mode': 'tunable_white',
            'twControl': 'cct_percent',
          },
    },
  );
}

void main() {
  test('cct_percent scene stores 25% brightness as 25, not as 64', () {
    final entry = RgbwWwEntry(
      device: twLamp(),
      mode: 'tunable_white',
      channels: const {'bright': 64, 'cct': 40},
      on: true,
    );
    final actions = entry.toActions();
    final bright = actions.firstWhere((a) => a.ga == '1/1/2');
    final cct = actions.firstWhere((a) => a.ga == '1/1/3');
    expect(bright.role, SceneRole.percent);
    expect(bright.value, 25);
    expect(cct.value, 40);
    expect(actions.any((a) => a.ga == '1/1/1'), isFalse);
    expect(bright.delayMs, isNull);
    expect(cct.delayMs, isNull);
  });

  test('huidige staat leest helderheid-status en blijft 25% na opslaan', () {
    final device = twLamp(
      ga: const {
        'on': '1/1/1',
        'on_status': '1/1/4',
        'bright': '1/1/2',
        'bright_status': '1/1/5',
        'cct': '1/1/3',
        'cct_status': '1/1/6',
      },
    );
    final snap = RgbwWwEntry(device: device, mode: 'tunable_white').snapshot(
      const BusState({
        '1/1/4': true,
        '1/1/5': 25,
        '1/1/6': 40,
      }),
    );
    expect(snap.on, isTrue);
    expect(snap.channels['cct'], 40);
    final bright = snap.toActions().firstWhere((a) => a.ga == '1/1/2');
    expect(bright.value, 25);

    final parsed = tryParseEntry(device, snap.toActions());
    expect(parsed, isA<RgbwWwEntry>());
    final again = (parsed as RgbwWwEntry).toActions();
    expect(again.firstWhere((a) => a.ga == '1/1/2').value, 25);
    expect(again.firstWhere((a) => a.ga == '1/1/3').value, 40);
  });

  test('kelvin scene gebruikt dim_value als helderheid-GA ontbreekt', () {
    final device = twLamp(
      ga: const {
        'dim_value': '2/1/2',
        'kelvin': '2/1/3',
      },
      rgbwWw: const {
        'mode': 'tunable_white',
        'twControl': 'kelvin',
      },
    );
    final entry = RgbwWwEntry(
      device: device,
      mode: 'tunable_white',
      channels: const {'bright': 128, 'kelvin': 3000},
      on: true,
    );
    final actions = entry.toActions();
    expect(actions.any((a) => a.ga == '2/1/2' && a.value == 128), isTrue);
    expect(actions.any((a) => a.ga == '2/1/3' && a.value == 3000), isTrue);
    final parsed = tryParseEntry(device, actions);
    expect(parsed, isA<RgbwWwEntry>());
    expect((parsed as RgbwWwEntry).channels['kelvin'], 3000);
  });
}
