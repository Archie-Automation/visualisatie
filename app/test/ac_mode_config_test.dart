import 'package:archie_os/src/ac_mode_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('standaard aircomodus volgt DPT 20.105', () {
    int valueOf(String icon) => defaultAcModeOptions
        .firstWhere((o) => o['icon'] == icon)['value'] as int;

    expect(valueOf('auto'), 0);
    expect(valueOf('flame'), 1);
    expect(valueOf('snow'), 3);
    expect(valueOf('fan'), 9);
    expect(valueOf('drop'), 14);
  });

  test('koelen en verwarmen komen uit de optiewaarde, niet uit 1 en 2', () {
    expect(acHvacModeValue(defaultAcModeOptions, heat: false), 3);
    expect(acHvacModeValue(defaultAcModeOptions, heat: true), 1);
  });
}
