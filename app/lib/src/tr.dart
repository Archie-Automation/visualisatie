import 'package:flutter/widgets.dart';

import 'i18n_dict.dart';

/// Translate a remaining Dutch UI literal when locale is English.
/// Prefer [AppLocalizations] for new strings; this covers bulk installer/admin copy.
String tr(BuildContext context, String dutch) {
  final code = Localizations.localeOf(context).languageCode;
  if (code != 'en') return dutch;
  return kDutchToEnglish[dutch] ?? dutch;
}

/// Same as [tr] but for optional strings.
String? trOpt(BuildContext context, String? dutch) {
  if (dutch == null) return null;
  return tr(context, dutch);
}
