import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../api.dart' show apiBase;
import 'knx_ga_catalog.dart';

Future<Map<String, dynamic>> fetchInstallerHouse(String token) async {
  final res = await http.get(
    Uri.parse('$apiBase/api/installer/house'),
    headers: {'authorization': 'Bearer $token'},
  );
  if (res.statusCode != 200) {
    throw StateError('Installateur-config ophalen mislukt (${res.statusCode})');
  }
  // Deep-cast ensures all nested Maps are Map<String, dynamic>, not
  // Map<String, String> — the Flutter web DDC runtime can narrow the type
  // when all values in a JSON object happen to be strings, which causes
  // runtime type errors when we later write non-string values.
  return _deepCastMap(jsonDecode(res.body) as Map);
}

Map<String, dynamic> _deepCastMap(Map raw) {
  return raw.map((k, v) => MapEntry(k as String, _deepCastValue(v)));
}

dynamic _deepCastValue(dynamic v) {
  if (v is Map) return _deepCastMap(v);
  if (v is List) return v.map(_deepCastValue).toList();
  return v;
}

/// Versleutelde house-backup (AES-GCM). Bevat hashes/device-wachtwoorden encrypted.
Future<Uint8List> fetchInstallerHouseBackup(
  String token, {
  required String password,
}) async {
  final res = await http.post(
    Uri.parse('$apiBase/api/installer/house/backup'),
    headers: {
      'content-type': 'application/json',
      'authorization': 'Bearer $token',
    },
    body: jsonEncode({'password': password}),
  );
  if (res.statusCode != 200) {
    _throwInstallerFailure(res, 'Backup ophalen mislukt');
  }
  return res.bodyBytes;
}

bool isEncryptedHouseBackupMap(Map<String, dynamic> m) =>
    m['format'] == 'archie-house-backup' && m['v'] == 1;

Never _throwInstallerFailure(http.Response res, String fallback) {
  Map<String, dynamic> body = {};
  if (res.body.isNotEmpty) {
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) {
        body = decoded.map((k, v) => MapEntry(k.toString(), v));
      }
    } catch (_) {
      throw StateError('$fallback (${res.statusCode})');
    }
  }
  final err = body['error'] as String?;
  final issues = body['issues'];
  if (issues is List) {
    throw StateError('Validatiefout:\n${issues.join('\n')}');
  }
  throw StateError(err ?? '$fallback (${res.statusCode})');
}

/// Replace the on-disk house with a previously downloaded backup.
/// [password] verplicht bij versleutelde envelope; optioneel bij oude plaintext.
Future<void> restoreInstallerHouse(
  String token,
  Map<String, dynamic> house, {
  String? password,
}) async {
  final body = Map<String, dynamic>.from(house);
  if (password != null && password.isNotEmpty) {
    body['password'] = password;
  }
  final res = await http.post(
    Uri.parse('$apiBase/api/installer/house/restore'),
    headers: {
      'content-type': 'application/json',
      'authorization': 'Bearer $token',
    },
    body: jsonEncode(body),
  );
  if (res.statusCode != 200) {
    _throwInstallerFailure(res, 'Backup inladen mislukt');
  }
}

/// Lege installatie + fabrieksinlog (admin/admin tot wachtwoordwijziging).
Future<void> factoryResetInstallerHouse(String token) async {
  final res = await http.post(
    Uri.parse('$apiBase/api/installer/house/factory-reset'),
    headers: {'authorization': 'Bearer $token'},
  );
  if (res.statusCode != 200) {
    _throwInstallerFailure(res, 'Fabrieksinstellingen mislukt');
  }
}

Future<int> putInstallerHouse(String token, Map<String, dynamic> house) async {
  // Meestal faalt dit op een stale configVersion (andere save / Gebruikers /
  // logica heeft de teller al opgehoogd). Eén rebase+retry voorkomt
  // "Bad state: version conflict" zonder de editor te verliezen.
  final payload = Map<String, dynamic>.from(house);
  for (var attempt = 0; attempt < 2; attempt++) {
    final res = await http.put(
      Uri.parse('$apiBase/api/installer/house'),
      headers: {
        'content-type': 'application/json',
        'authorization': 'Bearer $token',
      },
      body: jsonEncode(payload),
    );
    if (res.statusCode == 200) {
      final out = jsonDecode(res.body) as Map<String, dynamic>;
      final version = (out['version'] as num?)?.toInt() ?? 0;
      house['configVersion'] = version;
      return version;
    }
    Map<String, dynamic> body = {};
    if (res.body.isNotEmpty) {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) {
        body = decoded.map((k, v) => MapEntry(k.toString(), v));
      }
    }
    final issues = body['issues'];
    if (issues is List) {
      throw StateError('Validatiefout:\n${issues.join('\n')}');
    }
    if (res.statusCode == 409 && attempt == 0) {
      final serverVersion = body['version'];
      if (serverVersion is num) {
        payload['configVersion'] = serverVersion.toInt();
        continue;
      }
    }
    final msg = (body['message'] as String?)?.trim();
    final err = (body['error'] as String?)?.trim();
    if (res.statusCode == 409) {
      throw StateError(
        (msg != null && msg.isNotEmpty)
            ? msg
            : 'Huisconfig is elders gewijzigd — herlaad en probeer opnieuw.',
      );
    }
    throw StateError(
      (msg != null && msg.isNotEmpty)
          ? msg
          : (err != null && err.isNotEmpty)
              ? err
              : 'Opslaan mislukt (${res.statusCode})',
    );
  }
  throw StateError('Opslaan mislukt');
}

/// Parse a KNX Group Address XML (ETS or Archie Groepsadressentool) on the
/// backend. Returns the raw preview map (floors proposal + catalog + warnings).
/// The backend also persists the GA catalog as a side effect.
Future<Map<String, dynamic>> importKnxXml(String token, String xml) async {
  final res = await http.post(
    Uri.parse('$apiBase/api/installer/import-knx'),
    headers: {
      'content-type': 'application/json',
      'authorization': 'Bearer $token',
    },
    body: jsonEncode({'xml': xml}),
  );
  if (res.statusCode != 200) {
    final body =
        res.body.isNotEmpty ? jsonDecode(res.body) as Map<String, dynamic> : {};
    throw StateError(body['error'] as String? ?? 'Import mislukt (${res.statusCode})');
  }
  return jsonDecode(res.body) as Map<String, dynamic>;
}

/// Fetch the persisted GA catalog and load it into [KnxGaCatalog]. Silently
/// no-ops when nothing has been imported yet.
Future<void> loadKnxGaCatalog(String token) async {
  try {
    final res = await http.get(
      Uri.parse('$apiBase/api/installer/knx-ga'),
      headers: {'authorization': 'Bearer $token'},
    );
    if (res.statusCode != 200) return;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final raw = (body['catalog'] as List?) ?? const [];
    KnxGaCatalog.instance.setEntries(
      raw
          .whereType<Map>()
          .map((m) => KnxGaEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
    );
  } catch (_) {
    // Non-fatal: GA search just stays empty.
  }
}

/// Live KNX tunnel state from the backend (installer only).
class InstallerKnxStatus {
  const InstallerKnxStatus({
    required this.connected,
    required this.simulate,
    required this.host,
    required this.port,
    this.reconnecting = false,
  });

  final bool connected;
  final bool simulate;
  final String host;
  final int port;
  final bool reconnecting;

  factory InstallerKnxStatus.fromJson(Map<String, dynamic> j) {
    return InstallerKnxStatus(
      connected: j['connected'] == true,
      simulate: j['simulate'] == true,
      host: j['host'] as String? ?? '',
      port: (j['port'] as num?)?.toInt() ?? 3671,
      reconnecting: j['reconnecting'] == true,
    );
  }
}

Future<InstallerKnxStatus> fetchInstallerKnxStatus(String token) async {
  final res = await http.get(
    Uri.parse('$apiBase/api/installer/knx-status'),
    headers: {'authorization': 'Bearer $token'},
  );
  if (res.statusCode != 200) {
    throw StateError('KNX-status ophalen mislukt (${res.statusCode})');
  }
  return InstallerKnxStatus.fromJson(
    jsonDecode(res.body) as Map<String, dynamic>,
  );
}

class InstallerLutronStatus {
  const InstallerLutronStatus({
    required this.connected,
    required this.loggedIn,
    required this.host,
    required this.port,
    this.lastError,
    this.protocol = 'telnet',
    this.paired = false,
  });

  final bool connected;
  final bool loggedIn;
  final String host;
  final int port;
  final String? lastError;
  /// `leap` voor HomeWorks QSX, `telnet` voor oudere QS.
  final String protocol;
  final bool paired;

  bool get leap => protocol == 'leap';

  factory InstallerLutronStatus.fromJson(Map<String, dynamic> j) {
    return InstallerLutronStatus(
      connected: j['connected'] == true,
      loggedIn: j['loggedIn'] == true,
      host: j['host'] as String? ?? '',
      port: (j['port'] as num?)?.toInt() ?? 23,
      lastError: j['lastError'] as String?,
      protocol: j['protocol'] as String? ?? 'telnet',
      paired: j['paired'] == true,
    );
  }
}

class LutronButtonInfo {
  const LutronButtonInfo({
    required this.id,
    required this.name,
    required this.buttonNumber,
    this.deviceName = '',
  });

  final int id;
  final String name;
  final int buttonNumber;
  final String deviceName;

  factory LutronButtonInfo.fromJson(Map<String, dynamic> j) {
    return LutronButtonInfo(
      id: (j['id'] as num?)?.toInt() ?? 0,
      name: j['name'] as String? ?? '',
      buttonNumber: (j['buttonNumber'] as num?)?.toInt() ?? 0,
      deviceName: j['deviceName'] as String? ?? '',
    );
  }
}

class LutronZoneInfo {
  const LutronZoneInfo({
    required this.id,
    required this.name,
    required this.controlType,
    required this.area,
  });

  final int id;
  final String name;
  final String controlType;
  final String area;

  factory LutronZoneInfo.fromJson(Map<String, dynamic> j) {
    return LutronZoneInfo(
      id: (j['id'] as num?)?.toInt() ?? 0,
      name: j['name'] as String? ?? '',
      controlType: j['controlType'] as String? ?? '',
      area: j['area'] as String? ?? '',
    );
  }
}

Future<InstallerLutronStatus> fetchInstallerLutronStatus(String token) async {
  final res = await http.get(
    Uri.parse('$apiBase/api/installer/lutron-status'),
    headers: {'authorization': 'Bearer $token'},
  );
  if (res.statusCode != 200) {
    throw StateError('Lutron-status ophalen mislukt (${res.statusCode})');
  }
  return InstallerLutronStatus.fromJson(
    jsonDecode(res.body) as Map<String, dynamic>,
  );
}

Future<InstallerLutronStatus> postInstallerLutronPair(
  String token, {
  String host = '',
}) async {
  final res = await http
      .post(
        Uri.parse('$apiBase/api/installer/lutron-pair'),
        headers: {
          'authorization': 'Bearer $token',
          'content-type': 'application/json',
        },
        body: jsonEncode({'host': host.trim()}),
      )
      .timeout(const Duration(seconds: 170));
  final dynamic raw =
      res.body.isNotEmpty ? jsonDecode(res.body) : <String, dynamic>{};
  final body = Map<String, dynamic>.from(raw as Map);
  if (res.statusCode != 200) {
    throw StateError(body['error'] as String? ?? 'Koppelen mislukt');
  }
  return InstallerLutronStatus.fromJson(body);
}

Future<List<LutronButtonInfo>> fetchInstallerLutronButtons(String token) async {
  final res = await http
      .get(
        Uri.parse('$apiBase/api/installer/lutron-buttons'),
        headers: {'authorization': 'Bearer $token'},
      )
      .timeout(const Duration(seconds: 90));
  final dynamic raw =
      res.body.isNotEmpty ? jsonDecode(res.body) : <String, dynamic>{};
  final body = Map<String, dynamic>.from(raw as Map);
  if (res.statusCode != 200) {
    throw StateError(body['error'] as String? ?? 'Knoppen ophalen mislukt');
  }
  final list = body['buttons'];
  if (list is! List) return const [];
  return [
    for (final item in list)
      if (item is Map)
        LutronButtonInfo.fromJson(Map<String, dynamic>.from(item)),
  ];
}

/// Eén regel in de knopmonitor. [fromProcessor] = ruw van de QSX, anders hoe
/// de server het las en welke koppelingen afgingen.
class LutronMonitorEvent {
  const LutronMonitorEvent({
    required this.seq,
    required this.at,
    required this.button,
    required this.fromProcessor,
    required this.action,
    required this.fired,
    this.error,
  });

  final int seq;
  final DateTime at;
  final int button;
  final bool fromProcessor;
  final int action;
  final List<String> fired;
  final String? error;

  factory LutronMonitorEvent.fromJson(Map<String, dynamic> j) {
    final fired = j['fired'];
    return LutronMonitorEvent(
      seq: (j['seq'] as num?)?.toInt() ?? 0,
      at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
      button: (j['button'] as num?)?.toInt() ?? 0,
      fromProcessor: j['source'] == 'processor',
      action: (j['action'] as num?)?.toInt() ?? 0,
      fired: fired is List ? [for (final f in fired) '$f'] : const [],
      error: j['error'] as String?,
    );
  }
}

Future<({int seq, List<LutronMonitorEvent> events})> fetchInstallerLutronMonitor(
  String token, {
  required int since,
  int? button,
}) async {
  final query = {
    'since': '$since',
    if (button != null) 'button': '$button',
  };
  final res = await http
      .get(
        Uri.parse('$apiBase/api/installer/lutron-monitor')
            .replace(queryParameters: query),
        headers: {'authorization': 'Bearer $token'},
      )
      .timeout(const Duration(seconds: 8));
  if (res.statusCode != 200) {
    throw StateError('Knopmonitor ophalen mislukt (${res.statusCode})');
  }
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  final list = body['events'];
  return (
    seq: (body['seq'] as num?)?.toInt() ?? since,
    events: [
      if (list is List)
        for (final item in list)
          if (item is Map)
            LutronMonitorEvent.fromJson(Map<String, dynamic>.from(item)),
    ],
  );
}

Future<List<LutronZoneInfo>> fetchInstallerLutronZones(String token) async {
  final res = await http
      .get(
        Uri.parse('$apiBase/api/installer/lutron-zones'),
        headers: {'authorization': 'Bearer $token'},
      )
      .timeout(const Duration(seconds: 20));
  final dynamic raw =
      res.body.isNotEmpty ? jsonDecode(res.body) : <String, dynamic>{};
  final body = Map<String, dynamic>.from(raw as Map);
  if (res.statusCode != 200) {
    throw StateError(body['error'] as String? ?? 'Zones ophalen mislukt');
  }
  final list = body['zones'];
  if (list is! List) return const [];
  return [
    for (final item in list)
      if (item is Map)
        LutronZoneInfo.fromJson(Map<String, dynamic>.from(item)),
  ];
}

Future<InstallerLutronStatus> postInstallerLutronReconnect(String token) async {
  final res = await http.post(
    Uri.parse('$apiBase/api/installer/lutron-reconnect'),
    headers: {'authorization': 'Bearer $token'},
  );
  final dynamic raw =
      res.body.isNotEmpty ? jsonDecode(res.body) : <String, dynamic>{};
  final body = Map<String, dynamic>.from(raw as Map);
  if (res.statusCode != 200) {
    throw StateError(body['error'] as String? ?? 'Opnieuw verbinden mislukt');
  }
  return InstallerLutronStatus.fromJson(body);
}

Future<InstallerKnxStatus> postInstallerKnxReconnect(String token) async {
  final res = await http.post(
    Uri.parse('$apiBase/api/installer/knx-reconnect'),
    headers: {'authorization': 'Bearer $token'},
  );
  final dynamic raw =
      res.body.isNotEmpty ? jsonDecode(res.body) : <String, dynamic>{};
  final body = Map<String, dynamic>.from(raw as Map);
  if (res.statusCode != 200) {
    final err = body['error'] as String? ?? 'Opnieuw verbinden mislukt';
    throw StateError(err);
  }
  return InstallerKnxStatus.fromJson(body);
}

class InstallerSonosProbeResult {
  const InstallerSonosProbeResult({
    required this.ok,
    this.zoneName,
    this.state,
    this.error,
  });

  final bool ok;
  final String? zoneName;
  final String? state;
  final String? error;
}

Future<InstallerSonosProbeResult> postInstallerSonosProbe(
  String token, {
  required String host,
  int port = 1400,
}) async {
  final res = await http.post(
    Uri.parse('$apiBase/api/installer/sonos-probe'),
    headers: {
      'content-type': 'application/json',
      'authorization': 'Bearer $token',
    },
    body: jsonEncode({'host': host, 'port': port}),
  );
  if (res.statusCode != 200) {
    throw StateError('Sonos-test mislukt (HTTP ${res.statusCode})');
  }
  final raw =
      res.body.isNotEmpty ? jsonDecode(res.body) : <String, dynamic>{};
  final body = Map<String, dynamic>.from(raw as Map);
  return InstallerSonosProbeResult(
    ok: body['ok'] == true,
    zoneName: body['zoneName'] as String?,
    state: body['state'] as String?,
    error: body['error'] as String?,
  );
}

class InstallerHeosProbeResult {
  const InstallerHeosProbeResult({
    required this.ok,
    this.players,
    this.error,
  });

  final bool ok;
  final List<String>? players;
  final String? error;
}

Future<InstallerHeosProbeResult> postInstallerHeosProbe(
  String token, {
  required String host,
  int port = 1255,
}) async {
  final res = await http.post(
    Uri.parse('$apiBase/api/installer/heos-probe'),
    headers: {
      'content-type': 'application/json',
      'authorization': 'Bearer $token',
    },
    body: jsonEncode({'host': host, 'port': port}),
  );
  if (res.statusCode != 200) {
    throw StateError('HEOS-test mislukt (HTTP ${res.statusCode})');
  }
  final raw =
      res.body.isNotEmpty ? jsonDecode(res.body) : <String, dynamic>{};
  final body = Map<String, dynamic>.from(raw as Map);
  final playersRaw = body['players'];
  return InstallerHeosProbeResult(
    ok: body['ok'] == true,
    players: playersRaw is List
        ? playersRaw.map((e) => '$e').toList()
        : null,
    error: body['error'] as String?,
  );
}

class InstallerCameraProbeResult {
  const InstallerCameraProbeResult({
    required this.ok,
    required this.role,
    required this.latencyMs,
    required this.profileLabel,
    this.width,
    this.height,
    this.error,
  });

  final bool ok;
  final String role;
  final int latencyMs;
  final String profileLabel;
  final int? width;
  final int? height;
  final String? error;

  factory InstallerCameraProbeResult.fromJson(Map<String, dynamic> j) {
    return InstallerCameraProbeResult(
      ok: j['ok'] == true,
      role: j['role'] as String? ?? 'live',
      latencyMs: (j['latencyMs'] as num?)?.toInt() ?? 0,
      profileLabel: j['profileLabel'] as String? ?? '',
      width: (j['width'] as num?)?.toInt(),
      height: (j['height'] as num?)?.toInt(),
      error: j['error'] as String?,
    );
  }
}

class InstallerCameraProbeSummary {
  const InstallerCameraProbeSummary({
    required this.live,
    required this.recommended,
    this.preview,
  });

  final InstallerCameraProbeResult live;
  final InstallerCameraProbeResult? preview;
  final InstallerCameraProbeRecommended recommended;

  factory InstallerCameraProbeSummary.fromJson(Map<String, dynamic> j) {
    final rec = j['recommended'] as Map<String, dynamic>? ?? {};
    return InstallerCameraProbeSummary(
      live: InstallerCameraProbeResult.fromJson(
        Map<String, dynamic>.from(j['live'] as Map? ?? {}),
      ),
      preview: j['preview'] != null
          ? InstallerCameraProbeResult.fromJson(
              Map<String, dynamic>.from(j['preview'] as Map),
            )
          : null,
      recommended: InstallerCameraProbeRecommended.fromJson(rec),
    );
  }
}

class InstallerCameraProbeRecommended {
  const InstallerCameraProbeRecommended({
    required this.go2rtcFfmpeg,
    required this.go2rtcVideoOnly,
  });

  final bool go2rtcFfmpeg;
  final bool go2rtcVideoOnly;

  factory InstallerCameraProbeRecommended.fromJson(Map<String, dynamic> j) {
    return InstallerCameraProbeRecommended(
      go2rtcFfmpeg: j['go2rtcFfmpeg'] == true,
      go2rtcVideoOnly: j['go2rtcVideoOnly'] != false,
    );
  }
}

Future<InstallerCameraProbeSummary> postInstallerCameraProbe(
  String token, {
  required String rtsp,
  String previewRtsp = '',
  String codec = '',
}) async {
  final res = await http.post(
    Uri.parse('$apiBase/api/installer/camera-probe'),
    headers: {
      'content-type': 'application/json',
      'authorization': 'Bearer $token',
    },
    body: jsonEncode({
      'rtsp': rtsp,
      if (previewRtsp.isNotEmpty) 'previewRtsp': previewRtsp,
      if (codec.isNotEmpty) 'codec': codec,
    }),
  );
  if (res.statusCode != 200) {
    throw StateError('Camera-test mislukt (HTTP ${res.statusCode})');
  }
  return InstallerCameraProbeSummary.fromJson(
    Map<String, dynamic>.from(jsonDecode(res.body) as Map),
  );
}

/// Deuropener testen met de (niet-opgeslagen) intercom uit het formulier.
Future<void> postInstallerTestRelease(
  String token, {
  required Map<String, dynamic> device,
}) async {
  final res = await http.post(
    Uri.parse('$apiBase/api/installer/intercoms/test-release'),
    headers: {
      'content-type': 'application/json',
      'authorization': 'Bearer $token',
    },
    body: jsonEncode({'device': device}),
  );
  if (res.statusCode == 200) return;
  String? msg;
  try {
    msg = (jsonDecode(res.body) as Map)['error'] as String?;
  } catch (_) {}
  throw StateError(msg ?? 'Deur-test mislukt (HTTP ${res.statusCode})');
}

class InstallerVoipTestRingResult {
  const InstallerVoipTestRingResult({
    required this.overlay,
    required this.sip,
    this.error,
  });

  final bool overlay;
  final bool sip;
  final String? error;
}

Future<InstallerVoipTestRingResult> postInstallerVoipTestRing(
  String token, {
  required String groupId,
  required String intercomId,
}) async {
  final res = await http.post(
    Uri.parse('$apiBase/api/installer/voip/test-ring'),
    headers: {
      'content-type': 'application/json',
      'authorization': 'Bearer $token',
    },
    body: jsonEncode({
      'groupId': groupId,
      'intercomId': intercomId,
    }),
  );
  Map<String, dynamic> body = {};
  if (res.body.isNotEmpty) {
    try {
      body = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
    } catch (_) {}
  }
  if (res.statusCode != 200) {
    throw StateError(
      body['error'] as String? ??
          'Oproep-test mislukt (HTTP ${res.statusCode})',
    );
  }
  return InstallerVoipTestRingResult(
    overlay: body['overlay'] == true,
    sip: body['sip'] == true,
    error: body['error'] as String?,
  );
}
