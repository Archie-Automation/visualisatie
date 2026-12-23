import 'package:archie_os/src/ac_fan_speed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('waarde tussen van en tot hoort bij die stand', () {
    final stand1 = {'label': '1', 'value': 33, 'min': 0, 'max': 33};
    expect(acFanOptionMatches(stand1, 0), isTrue);
    expect(acFanOptionMatches(stand1, 33), isTrue);
    expect(acFanOptionMatches(stand1, 34), isFalse);
  });

  test('zonder bereik telt alleen de exacte schrijfwaarde', () {
    final stand = {'label': '1', 'value': 1};
    expect(acFanOptionMatches(stand, 1), isTrue);
    expect(acFanOptionMatches(stand, 33), isFalse);
  });

  test('scène neemt de schrijfwaarde van de gevonden stand', () {
    final options = defaultAcFanOptions();
    expect(acFanSceneValue(options, 20), 33);
    expect(acFanSceneValue(options, 0), 0);
    expect(acFanSceneValue(options, 100), 100);
  });
}
