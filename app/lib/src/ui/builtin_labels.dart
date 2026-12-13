import 'package:archie_os/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';

import '../l10n_ext.dart';
import '../roles.dart';
import '../tr.dart';

/// Built-in system tile ids stay Dutch for routing/order keys.
/// Use this only for on-screen labels.
String localizedBuiltinSystemName(String name, AppLocalizations l10n) {
  return switch (name) {
    'Favorieten' => l10n.dashFavorites,
    'Alarm' => l10n.dashAlarm,
    'Energie' => l10n.dashEnergy,
    'Grafieken' => l10n.dashCharts,
    'Verlichting' => l10n.fnLighting,
    'Schakelen' => l10n.fnSwitching,
    'Klimaat' => l10n.fnClimate,
    'Zonwering' => l10n.fnShading,
    'Ventilatie' => l10n.fnVentilation,
    'Openhaard' => l10n.fnFireplace,
    "Camera's" => l10n.fnCameras,
    'Intercom' => l10n.fnIntercom,
    'Audio' => l10n.fnAudio,
    'Meldingen' => l10n.fnNotifications,
    'Diverse' => l10n.fnMisc,
    _ => name,
  };
}

String? _labelForSystemSlug(String slug, AppLocalizations l10n) {
  switch (slug) {
    case 'favorieten':
      return l10n.dashFavorites;
    case 'grafieken':
      return l10n.dashCharts;
    case 'energie':
      return l10n.dashEnergy;
    case 'alarm':
      return l10n.dashAlarm;
  }
  for (final f in kHouseFunctionDefs) {
    if (f.slug == slug) return houseFunctionLabel(slug, l10n);
  }
  return null;
}

/// Standaard-systemen via l10n. Zelf aangemaakte namen: NL→EN-dict als die
/// bestaat, anders de naam van de programmeur (bij voorkeur Engels).
String displaySystemName(
  BuildContext context,
  String name, {
  String? slug,
}) {
  final l10n = context.l10n;
  final fromSlug =
      slug != null && slug.isNotEmpty ? _labelForSystemSlug(slug, l10n) : null;
  if (fromSlug != null) return fromSlug;
  final fromName = localizedBuiltinSystemName(name, l10n);
  if (fromName != name) return fromName;
  return tr(context, name);
}

String timeGreeting(AppLocalizations l10n, [DateTime? at]) {
  final hour = (at ?? DateTime.now()).hour;
  if (hour < 5) return l10n.greetingNight;
  if (hour < 12) return l10n.greetingMorning;
  if (hour < 18) return l10n.greetingAfternoon;
  if (hour < 23) return l10n.greetingEvening;
  return l10n.greetingNight;
}
