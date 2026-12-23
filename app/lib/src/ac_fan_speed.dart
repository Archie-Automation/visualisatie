/// Airco-ventilator: status hoort bij een stand als de KNX-waarde in het bereik ligt.
///
/// [min] en [max] zijn inclusief. Ontbreekt het bereik, dan telt alleen de
/// exacte [value], zoals oude configuraties.
bool acFanOptionMatches(Map<dynamic, dynamic> option, num? busValue) {
  if (busValue == null) return false;
  final min = option['min'];
  final max = option['max'];
  if (min is num && max is num) {
    final lo = min <= max ? min : max;
    final hi = min <= max ? max : min;
    return busValue >= lo && busValue <= hi;
  }
  final exact = option['value'];
  if (exact is! num) return false;
  return busValue.round() == exact.round();
}

/// Schrijfwaarde van de stand die bij [busValue] hoort.
/// Geen treffer: de ruwe buswaarde, zodat een scène niets verzint.
int? acFanSceneValue(List<dynamic>? options, num? busValue) {
  if (busValue == null) return null;
  if (options != null) {
    for (final item in options) {
      if (item is! Map) continue;
      if (!acFanOptionMatches(item, busValue)) continue;
      final value = item['value'];
      if (value is num) return value.round();
    }
  }
  return busValue.round();
}

/// Standaardstanden voor een nieuwe airco. De programmeur past Van/Tot aan.
List<Map<String, dynamic>> defaultAcFanOptions() => [
      {'label': 'Auto', 'value': 0, 'min': 0, 'max': 0},
      {'label': '1', 'value': 33, 'min': 1, 'max': 33},
      {'label': '2', 'value': 66, 'min': 34, 'max': 66},
      {'label': '3', 'value': 100, 'min': 67, 'max': 100},
    ];
