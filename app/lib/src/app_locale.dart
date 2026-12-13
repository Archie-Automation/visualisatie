import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kAppLocale = 'archie_app_locale';

/// Persisted UI language: null = follow device, otherwise `nl` / `en`.
class AppLocaleController extends Notifier<Locale?> {
  @override
  Locale? build() {
    Future.microtask(_restore);
    return null;
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kAppLocale);
    if (raw == 'nl' || raw == 'en') {
      state = Locale(raw!);
    } else {
      state = null;
    }
  }

  /// `null` = systeemtaal (met fallback NL in [MaterialApp]).
  Future<void> setLocale(Locale? locale) async {
    state = locale;
    final prefs = await SharedPreferences.getInstance();
    if (locale == null) {
      await prefs.remove(_kAppLocale);
    } else {
      await prefs.setString(_kAppLocale, locale.languageCode);
    }
  }
}

final appLocaleProvider =
    NotifierProvider<AppLocaleController, Locale?>(AppLocaleController.new);
