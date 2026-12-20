import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'demo/demo_session.dart';

/// Soort apparaat-sessie op de Archie OS server. Paneel mag geen uitnodigingen maken.
enum SessionKind {
  phone,
  panel,
  web;

  static SessionKind? tryParse(String? raw) {
    switch (raw?.trim()) {
      case 'phone':
        return SessionKind.phone;
      case 'panel':
        return SessionKind.panel;
      case 'web':
        return SessionKind.web;
      default:
        return null;
    }
  }

  String get apiValue => name;
}

const _prefsKindKey = 'session_kind';

Future<SessionKind?> _localKind() async {
  final sp = await SharedPreferences.getInstance();
  return SessionKind.tryParse(sp.getString(_prefsKindKey));
}

Future<SessionKind> _storeLocalKind(SessionKind kind) async {
  final sp = await SharedPreferences.getInstance();
  await sp.setString(_prefsKindKey, kind.apiValue);
  return kind;
}

Future<SessionKind?> fetchMySessionKind(String token) async {
  if (isDemoToken(token)) {
    return await _localKind() ?? SessionKind.panel;
  }
  final res = await http
      .get(
        Uri.parse('$apiBase/api/auth/sessions/me'),
        headers: {'authorization': 'Bearer $token'},
      )
      .timeout(const Duration(seconds: 8));
  if (res.statusCode != 200) return null;
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  final session = body['session'] as Map<String, dynamic>?;
  return SessionKind.tryParse(session?['kind'] as String?);
}

Future<SessionKind> setMySessionKind({
  required String token,
  required SessionKind kind,
}) async {
  if (isDemoToken(token)) {
    return _storeLocalKind(kind);
  }
  final res = await http
      .put(
        Uri.parse('$apiBase/api/auth/sessions/me/kind'),
        headers: {
          'authorization': 'Bearer $token',
          'content-type': 'application/json',
        },
        body: jsonEncode({'kind': kind.apiValue}),
      )
      .timeout(const Duration(seconds: 8));
  if (res.statusCode != 200) {
    var msg = 'instellen mislukt (${res.statusCode})';
    try {
      final e = jsonDecode(res.body) as Map<String, dynamic>;
      final m = e['message'] ?? e['error'];
      if (m is String && m.isNotEmpty) msg = m;
    } catch (_) {}
    throw StateError(msg);
  }
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  final parsed = SessionKind.tryParse(body['kind'] as String?) ?? kind;
  return _storeLocalKind(parsed);
}
