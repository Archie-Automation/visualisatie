/// Waarde-regel: toont de live KNX-waarde, geen alarm.
bool meldingItemIsValue(Map<String, dynamic> item) =>
    (item['kind'] as String? ?? '') == 'waarde';

/// Wanneer een meldingen-punt als actief telt op de KNX-bus.
///
/// [activeCompare]: `eq` (default), `gt`, `lt`, `gte`, `lte`.
/// 1-bit blijft 1/true, tenzij [activeValue] iets anders zet.
/// Waarde-regels zijn nooit een alarm.
bool meldingItemIsActive(Map<String, dynamic> item, dynamic busVal) {
  if (meldingItemIsValue(item)) return false;
  if (busVal == null) return false;
  final dpt = item['dpt'] as String? ?? '1.001';
  final activeVal = item['activeValue'];

  if (dpt.startsWith('1.')) {
    final target = activeVal ?? 1;
    if (busVal is bool) return busVal == (target == 1 || target == true);
    final n = num.tryParse(busVal.toString());
    final t = activeVal != null ? num.tryParse(activeVal.toString()) : 1;
    return n != null && t != null && n == t;
  }

  final n = num.tryParse(busVal.toString());
  if (n == null) return false;
  if (activeVal == null) return n != 0;
  final t = num.tryParse(activeVal.toString());
  if (t == null) return n != 0;

  return switch (item['activeCompare'] as String? ?? 'eq') {
    'gt' => n > t,
    'lt' => n < t,
    'gte' => n >= t,
    'lte' => n <= t,
    _ => n == t,
  };
}

/// Resetknop tonen: 0 op het meldingsadres, of 1 op een eigen reset-adres.
bool meldingItemCanReset(Map<String, dynamic> item) {
  if (meldingItemIsValue(item)) return false;
  final mode = item['resetMode'] as String? ?? '';
  if (mode == 'same_ga') {
    return (item['ga'] as String? ?? '').trim().isNotEmpty;
  }
  if (mode == 'reset_ga') {
    return (item['resetGa'] as String? ?? '').trim().isNotEmpty;
  }
  return false;
}

/// Notificatie naar de apps. Zonder vinkje: aan bij urgent, uit bij de rest.
bool meldingItemNotifies(Map<String, dynamic> item) {
  if (meldingItemIsValue(item)) return false;
  final flag = item['notify'];
  if (flag is bool) return flag;
  return (item['urgency'] as String? ?? '') == 'urgent';
}

/// Eenheid bij een DPT, leeg als de waarde geen vaste eenheid heeft.
String meldingDptUnit(String dpt) => switch (dpt) {
      '9.001' => '°C',
      '9.002' => 'K',
      '9.004' => 'lux',
      '9.005' || '14.068' => 'm/s',
      '9.006' => 'Pa',
      '9.007' || '5.001' => '%',
      '9.008' => 'ppm',
      '9.009' => 'm³/h',
      '9.020' => 'mV',
      '9.021' => 'mA',
      '14.019' => 'W',
      _ => '',
    };

/// Live weergave van een waarde-regel. [onLabel]/[offLabel] alleen voor 1-bit.
String formatMeldingValue(
  String dpt,
  dynamic raw, {
  String onLabel = 'Aan',
  String offLabel = 'Uit',
}) {
  if (raw == null) return '—';
  if (dpt.startsWith('1.')) {
    final on = raw == true || raw == 1 || raw.toString() == '1';
    return on ? onLabel : offLabel;
  }
  final n = num.tryParse(raw.toString().replaceAll(',', '.'));
  if (n == null) return raw.toString();
  final text = switch (dpt) {
    '9.001' || '9.002' || '9.007' || '5.001' => n.toStringAsFixed(1),
    '9.004' ||
    '9.008' ||
    '9.009' ||
    '7.001' ||
    '12.001' ||
    '13.001' =>
      n.round().toString(),
    _ => n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(1),
  };
  final unit = meldingDptUnit(dpt);
  return unit.isEmpty ? text : '$text $unit';
}

String meldingItemId(Map<String, dynamic> item) {
  final id = (item['id'] as String?)?.trim() ?? '';
  if (id.isNotEmpty) return id;
  return (item['ga'] as String? ?? '').trim();
}
