import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tokens/secrets: encrypted store op native, SharedPreferences op web.
class TokenStore {
  TokenStore._();

  // v11+: encryptedSharedPreferences is weg; default = RSA-OAEP + AES-GCM.
  static const _secure = FlutterSecureStorage(
    aOptions: AndroidOptions(),
  );

  static const _keys = ['token', 'refresh_token', 'session_id'];

  static Future<String?> read(String key) async {
    if (kIsWeb) {
      final sp = await SharedPreferences.getInstance();
      return sp.getString(key);
    }
    final v = await _secure.read(key: key);
    if (v != null && v.isNotEmpty) return v;
    // Migratie: oude SharedPreferences-token eenmalig overzetten.
    final sp = await SharedPreferences.getInstance();
    final legacy = sp.getString(key);
    if (legacy != null && legacy.isNotEmpty) {
      await _secure.write(key: key, value: legacy);
      await sp.remove(key);
      return legacy;
    }
    return null;
  }

  static Future<void> write(String key, String value) async {
    if (kIsWeb) {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(key, value);
      return;
    }
    await _secure.write(key: key, value: value);
    // Oude plaintext-kopie weg.
    final sp = await SharedPreferences.getInstance();
    await sp.remove(key);
  }

  static Future<void> remove(String key) async {
    if (kIsWeb) {
      final sp = await SharedPreferences.getInstance();
      await sp.remove(key);
      return;
    }
    await _secure.delete(key: key);
    final sp = await SharedPreferences.getInstance();
    await sp.remove(key);
  }

  static Future<void> clearSessionSecrets() async {
    for (final k in _keys) {
      await remove(k);
    }
  }
}
