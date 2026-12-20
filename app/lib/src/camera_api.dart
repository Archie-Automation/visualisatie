import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'api.dart';
import 'demo/demo_session.dart';
import 'models.dart';

/// ----------------------------- Cameras -------------------------------
/// Passive, view-only. No microphone. Ever.

class CameraInfo {
  final String id;
  final String name;
  final String aspect;
  final String hlsUrl;
  final String webrtcUrl;
  final String whepUrl;
  final String snapshotUrl;

  const CameraInfo({
    required this.id,
    required this.name,
    required this.aspect,
    required this.hlsUrl,
    required this.webrtcUrl,
    required this.whepUrl,
    required this.snapshotUrl,
  });

  double get aspectRatio {
    final p = aspect.split(':');
    if (p.length != 2) return 16 / 9;
    final w = double.tryParse(p[0]) ?? 16;
    final h = double.tryParse(p[1]) ?? 9;
    if (h == 0) return 16 / 9;
    return w / h;
  }

  factory CameraInfo.fromJson(Map<String, dynamic> j) => CameraInfo(
        id: j['id'] as String,
        name: j['name'] as String,
        aspect: (j['aspect'] as String?) ?? '16:9',
        hlsUrl: (j['hls'] as String?) ?? '',
        webrtcUrl: (j['webrtc'] as String?) ?? '',
        whepUrl: (j['whep'] as String?) ?? '',
        snapshotUrl: (j['snapshot'] as String?) ?? '',
      );

  /// Uit de al geladen huisconfiguratie. Geen extra verzoek voordat de stream start.
  factory CameraInfo.fromDevice(Device d) {
    final raw = d.type == DeviceType.intercom ? d.raw['intercom'] : d.raw['camera'];
    final map = raw is Map ? raw : const <String, dynamic>{};
    final directHls = (map['directHls'] as String?)?.trim() ?? '';
    final aspect = (map['aspect'] as String?)?.trim() ?? '';
    return CameraInfo(
      id: d.id,
      name: d.name,
      aspect: aspect.contains(':') ? aspect : '16:9',
      hlsUrl: directHls.isNotEmpty
          ? directHls
          : '$apiBase/api/cameras/${d.id}/hls.m3u8',
      webrtcUrl: directHls.isEmpty ? 'app' : '',
      whepUrl: '',
      snapshotUrl: '$apiBase/api/cameras/${d.id}/snapshot',
    );
  }
}

final cameraInfoProvider =
    FutureProvider.family<CameraInfo, String>((ref, id) async {
  ref.keepAlive();
  final token = ref.watch(authProvider.select((a) => a.token));
  if (token == null) throw StateError('not authenticated');
  if (isDemoToken(token)) {
    final name = ref.read(configProvider).value?.deviceById(id)?.name ?? 'Camera';
    return CameraInfo(
      id: id,
      name: name,
      aspect: '16:9',
      hlsUrl: '',
      webrtcUrl: '',
      whepUrl: '',
      snapshotUrl: '',
    );
  }
  final res = await http.get(
    Uri.parse('$apiBase/api/cameras/$id'),
    headers: {'authorization': 'Bearer $token'},
  );
  if (res.statusCode != 200) {
    throw StateError('camera fetch failed: ${res.statusCode}');
  }
  return CameraInfo.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
});

/// Pre-warm go2rtc live producer before WebRTC/HLS (Synology SS cold-start).
Future<bool> warmCameraStream({
  required String cameraId,
  required String? token,
}) async {
  final res = await http
      .post(
        Uri.parse('$apiBase/api/cameras/$cameraId/warm'),
        headers: {'authorization': 'Bearer $token'},
      )
      .timeout(const Duration(seconds: 12));
  if (res.statusCode != 200) return false;
  final j = jsonDecode(res.body) as Map<String, dynamic>;
  return j['warmed'] == true;
}

/// Warm several cameras without blocking the UI (overview open / remote).
void prefetchCameraWarms({
  required Iterable<String> cameraIds,
  required String? token,
}) {
  if (token == null || token.isEmpty) return;
  for (final id in cameraIds) {
    if (id.isEmpty) continue;
    unawaited(warmCameraStream(cameraId: id, token: token).catchError((_) => false));
  }
}

Future<bool> warmIntercomStream({
  required String intercomId,
  required String? token,
}) async {
  final res = await http
      .post(
        Uri.parse('$apiBase/api/intercoms/$intercomId/warm'),
        headers: {'authorization': 'Bearer $token'},
      )
      .timeout(const Duration(seconds: 12));
  if (res.statusCode != 200) return false;
  final j = jsonDecode(res.body) as Map<String, dynamic>;
  return j['warmed'] == true;
}

/// ---------------------------- Intercoms -------------------------------
/// WebRTC with talk, optional door release.

class IntercomInfo {
  final String id;
  final String name;
  final String aspect;
  final String hlsUrl;
  final String webrtcUrl;
  final String snapshotUrl;
  final bool canRelease;

  const IntercomInfo({
    required this.id,
    required this.name,
    required this.aspect,
    required this.hlsUrl,
    required this.webrtcUrl,
    required this.snapshotUrl,
    required this.canRelease,
  });

  double get aspectRatio {
    final p = aspect.split(':');
    if (p.length != 2) return 4 / 3;
    final w = double.tryParse(p[0]) ?? 4;
    final h = double.tryParse(p[1]) ?? 3;
    if (h == 0) return 4 / 3;
    return w / h;
  }

  factory IntercomInfo.fromJson(Map<String, dynamic> j) {
    final id = j['id'] as String;
    // De server zet in `hls` het LAN-adres uit PUBLIC_API_BASE. De speler moet
    // de host van deze sessie gebruiken: op het cloudadres is het LAN-adres
    // onbereikbaar, en de HLS-cookie hoort bij de pagina die openstaat.
    return IntercomInfo(
      id: id,
      name: j['name'] as String,
      aspect: (j['aspect'] as String?) ?? '4:3',
      hlsUrl: '$apiBase/api/intercoms/$id/hls.m3u8',
      webrtcUrl: (j['webrtc'] as String?) ?? '',
      snapshotUrl: '$apiBase/api/intercoms/$id/snapshot',
      canRelease: (j['canRelease'] as bool?) ?? false,
    );
  }
}

final intercomInfoProvider =
    FutureProvider.family<IntercomInfo, String>((ref, id) async {
  final auth = ref.watch(authProvider);
  if (!auth.isAuthed) throw StateError('not authenticated');
  if (isDemoToken(auth.token)) {
    final name =
        ref.read(configProvider).value?.deviceById(id)?.name ?? 'Intercom';
    return IntercomInfo(
      id: id,
      name: name,
      aspect: '16:9',
      hlsUrl: '',
      webrtcUrl: '',
      snapshotUrl: '',
      canRelease: true,
    );
  }
  final res = await http.get(
    Uri.parse('$apiBase/api/intercoms/$id'),
    headers: {'authorization': 'Bearer ${auth.token}'},
  );
  if (res.statusCode != 200) {
    throw StateError('intercom fetch failed: ${res.statusCode}');
  }
  return IntercomInfo.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
});

class IntercomCapture {
  final String id;
  final String intercomId;
  final String name;
  final int ts;
  final String source;

  const IntercomCapture({
    required this.id,
    required this.intercomId,
    required this.name,
    required this.ts,
    required this.source,
  });

  DateTime get at => DateTime.fromMillisecondsSinceEpoch(ts);

  String get imageUrl => '$apiBase/api/intercoms/$intercomId/captures/$id';

  factory IntercomCapture.fromJson(Map<String, dynamic> j) => IntercomCapture(
        id: j['id'] as String,
        intercomId: j['intercomId'] as String,
        name: (j['name'] as String?) ?? '',
        ts: (j['ts'] as num).toInt(),
        source: (j['source'] as String?) ?? 'manual',
      );
}

final _demoCaptures = <String, List<IntercomCapture>>{};

final intercomCapturesProvider =
    FutureProvider.family<List<IntercomCapture>, String>((ref, id) async {
  final auth = ref.watch(authProvider);
  if (!auth.isAuthed) throw StateError('not authenticated');
  if (isDemoToken(auth.token)) {
    return List<IntercomCapture>.from(_demoCaptures[id] ?? const []);
  }
  final res = await http.get(
    Uri.parse('$apiBase/api/intercoms/$id/captures'),
    headers: {'authorization': 'Bearer ${auth.token}'},
  );
  if (res.statusCode != 200) {
    throw StateError('captures fetch failed: ${res.statusCode}');
  }
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  final list = (body['captures'] as List? ?? const [])
      .cast<Map<String, dynamic>>()
      .map(IntercomCapture.fromJson)
      .toList();
  return list;
});

Future<IntercomCapture> takeIntercomCapture({
  required String intercomId,
  required String? token,
}) async {
  if (isDemoToken(token)) {
    final cap = IntercomCapture(
      id: 'demo-cap-${DateTime.now().millisecondsSinceEpoch}',
      intercomId: intercomId,
      name: 'Voordeur',
      ts: DateTime.now().millisecondsSinceEpoch,
      source: 'manual',
    );
    _demoCaptures.putIfAbsent(intercomId, () => []).insert(0, cap);
    return cap;
  }
  final res = await http.post(
    Uri.parse('$apiBase/api/intercoms/$intercomId/captures'),
    headers: {'authorization': 'Bearer $token'},
  );
  if (res.statusCode != 200) {
    throw StateError('capture failed: ${res.statusCode}');
  }
  return IntercomCapture.fromJson(
    jsonDecode(res.body) as Map<String, dynamic>,
  );
}

Future<void> deleteIntercomCapture({
  required String intercomId,
  required String captureId,
  required String? token,
}) async {
  if (isDemoToken(token)) {
    _demoCaptures[intercomId]?.removeWhere((cap) => cap.id == captureId);
    return;
  }
  final res = await http.delete(
    Uri.parse('$apiBase/api/intercoms/$intercomId/captures/$captureId'),
    headers: {'authorization': 'Bearer $token'},
  );
  if (res.statusCode != 200) {
    throw StateError('capture delete failed: ${res.statusCode}');
  }
}

Future<Uint8List> fetchIntercomCaptureJpeg({
  required String url,
  required String? token,
}) async {
  final res = await http.get(
    Uri.parse(url),
    headers: {'authorization': 'Bearer $token'},
  );
  if (res.statusCode != 200) {
    throw StateError('capture image failed: ${res.statusCode}');
  }
  return res.bodyBytes;
}

/// Fires a door release on the server (KNX pulse / DoorBird / HTTP).
Future<void> releaseIntercomDoor({
  required String intercomId,
  required String? token,
  String? relay,
}) async {
  if (isDemoToken(token)) return;
  final body = <String, dynamic>{};
  final r = relay?.trim();
  if (r != null && r.isNotEmpty) body['relay'] = r;
  final res = await http.post(
    Uri.parse('$apiBase/api/intercoms/$intercomId/release'),
    headers: {
      'authorization': 'Bearer $token',
      'content-type': 'application/json',
    },
    body: body.isEmpty ? null : jsonEncode(body),
  );
  if (res.statusCode != 200) {
    // De server zegt waarom (DoorBird weigert, geen GA, time-out). Toon dat
    // in plaats van alleen de statuscode.
    String? reason;
    try {
      final body = jsonDecode(res.body);
      if (body is Map && body['error'] is String) {
        reason = (body['error'] as String).trim();
      }
    } catch (_) {}
    throw IntercomReleaseException(
      reason?.isNotEmpty == true
          ? reason!
          : 'Openen mislukt (HTTP ${res.statusCode}).',
    );
  }
}

/// Reden van de server waarom de deur of poort niet openging.
class IntercomReleaseException implements Exception {
  const IntercomReleaseException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Haalt de volledige SIP-configuratie op (inclusief wachtwoord) van de server.
/// Wordt gebruikt voor startup-registratie zodat de app inkomende SIP-oproepen
/// ontvangt ook als het intercom-scherm niet open is.
/// Geeft `null` terug als er geen SIP-config is voor dit intercom.
Future<Map<String, dynamic>?> fetchIntercomSipConfig({
  required String intercomId,
  required String token,
}) async {
  try {
    final res = await http.get(
      Uri.parse('$apiBase/api/intercoms/$intercomId/sip'),
      headers: {'authorization': 'Bearer $token'},
    );
    if (res.statusCode != 200) return null;
    final body = _deepCastMap(jsonDecode(res.body) as Map);
    return body['sip'] as Map<String, dynamic>?;
  } catch (_) {
    return null;
  }
}

class IntercomLineClaim {
  const IntercomLineClaim({
    required this.ok,
    this.target,
    this.error,
    this.state,
    this.mode,
  });
  final bool ok;
  final String? target;
  final String? error;
  final String? state;

  /// `callback`: de DoorBird belt dit scherm, niet andersom.
  final String? mode;
}

/// Of er al iemand met deze intercom praat of belt.
Future<String?> fetchIntercomLine({
  required String intercomId,
  required String token,
}) async {
  try {
    final res = await http.get(
      Uri.parse('$apiBase/api/intercoms/$intercomId/line'),
      headers: {'authorization': 'Bearer $token'},
    );
    if (res.statusCode != 200) return null;
    final body = jsonDecode(res.body);
    if (body is Map && body['state'] is String) return body['state'] as String;
  } catch (_) {}
  return null;
}

/// Reserveer de lijn en krijg het SIP-adres van de deur. 409 = al bezet.
Future<IntercomLineClaim> claimIntercomLine({
  required String intercomId,
  required String token,
}) async {
  try {
    final res = await http.post(
      Uri.parse('$apiBase/api/intercoms/$intercomId/line'),
      headers: {'authorization': 'Bearer $token'},
    );
    Map<String, dynamic> body = const {};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {}
    final mode = body['mode'] as String?;
    if (res.statusCode == 200 &&
        (body['target'] is String || mode == 'callback')) {
      return IntercomLineClaim(
        ok: true,
        target: body['target'] as String?,
        state: body['state'] as String?,
        mode: mode,
      );
    }
    return IntercomLineClaim(
      ok: false,
      error: body['error'] as String? ?? 'Er is al een gesprek.',
      state: body['state'] as String?,
    );
  } catch (_) {
    return const IntercomLineClaim(
      ok: false,
      error: 'De belcentrale is niet bereikbaar.',
    );
  }
}

Future<void> releaseIntercomLine({
  required String intercomId,
  required String token,
}) async {
  try {
    await http.post(
      Uri.parse('$apiBase/api/intercoms/$intercomId/line/release'),
      headers: {'authorization': 'Bearer $token'},
    );
  } catch (_) {}
}

/// SIP-inlog van de ingelogde gebruiker op de eigen PBX.
Future<Map<String, dynamic>?> fetchVoipMe({required String token}) async {
  try {
    final res = await http.get(
      Uri.parse('$apiBase/api/voip/me'),
      headers: {'authorization': 'Bearer $token'},
    );
    if (res.statusCode != 200) return null;
    return _deepCastMap(jsonDecode(res.body) as Map);
  } catch (_) {
    return null;
  }
}

Map<String, dynamic> _deepCastMap(Map raw) =>
    raw.map((k, v) => MapEntry(k as String, _deepCastValue(v)));

dynamic _deepCastValue(dynamic v) {
  if (v is Map) return _deepCastMap(v);
  if (v is List) return v.map(_deepCastValue).toList();
  return v;
}
