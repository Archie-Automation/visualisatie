import 'package:archie_os/l10n/app_localizations.dart';

/// Built-in system tile ids stay Dutch for routing/order keys.
/// Use this only for on-screen labels.
String localizedBuiltinSystemName(String name, AppLocalizations l10n) {
  return switch (name) {
    'Favorieten' => l10n.dashFavorites,
    'Alarm' => l10n.dashAlarm,
    'Energie' => l10n.dashEnergy,
    'Grafieken' => l10n.dashCharts,
    _ => name,
  };
}

String timeGreeting(AppLocalizations l10n, [DateTime? at]) {
  final hour = (at ?? DateTime.now()).hour;
  if (hour < 5) return l10n.greetingNight;
  if (hour < 12) return l10n.greetingMorning;
  if (hour < 18) return l10n.greetingAfternoon;
  if (hour < 23) return l10n.greetingEvening;
  return l10n.greetingNight;
}
