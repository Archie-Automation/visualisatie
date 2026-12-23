import 'package:archie_os/src/melding_active.dart';
import 'package:archie_os/src/satel_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('waarde-regel is nooit een alarm en stuurt geen melding', () {
    final item = {
      'kind': 'waarde',
      'dpt': '1.001',
      'urgency': 'urgent',
      'notify': true,
      'ga': '1/1/1',
      'resetMode': 'same_ga',
    };
    expect(meldingItemIsValue(item), isTrue);
    expect(meldingItemIsActive(item, true), isFalse);
    expect(meldingItemNotifies(item), isFalse);
    expect(meldingItemCanReset(item), isFalse);
  });

  test('alarmregel blijft actief bij bit 1', () {
    final item = {'dpt': '1.001', 'urgency': 'urgent'};
    expect(meldingItemIsValue(item), isFalse);
    expect(meldingItemIsActive(item, true), isTrue);
    expect(meldingItemNotifies(item), isTrue);
  });

  test('temperatuur en CO2 krijgen eenheid', () {
    expect(formatMeldingValue('9.001', 21.44), '21.4 °C');
    expect(formatMeldingValue('9.008', 812.2), '812 ppm');
    expect(formatMeldingValue('9.001', null), '—');
  });

  test('eigen knoptekst is geen fabrieksnaam', () {
    expect(satelArmModeNameIsFactory('volledig inschakelen'), isTrue);
    expect(satelArmModeNameIsFactory('Afwezig'), isTrue);
    expect(satelArmModeNameIsFactory('Avondstand'), isFalse);
  });

  test('knoptekst Afwezig blijft staan', () {
    expect(satelArmModeMigratedName(0, 'Afwezig'), 'Afwezig');
    expect(satelArmModeMigratedName(2, 'Aanwezig'), 'Aanwezig');
    expect(satelArmModeMigratedName(0, '  '), 'volledig inschakelen');
  });
}
