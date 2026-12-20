import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import '../tr.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../api.dart';
import '../ui/widgets/confirm_dialog.dart';
import '../ui/widgets/luxe_form.dart';

Map<String, dynamic> ensureVoipMap(Map<String, dynamic> house) {
  final v = house['voip'];
  if (v is Map<String, dynamic>) return v;
  if (v is Map) {
    final m = Map<String, dynamic>.from(v);
    house['voip'] = m;
    return m;
  }
  final m = <String, dynamic>{
    'enabled': false,
    'endpoints': <Map<String, dynamic>>[],
    'groups': <Map<String, dynamic>>[],
  };
  house['voip'] = m;
  return m;
}

String randomVoipPassword() {
  final r = Random.secure();
  final b = List<int>.generate(12, (_) => r.nextInt(256));
  return base64UrlEncode(b).replaceAll('=', '');
}

List<Map<String, dynamic>> houseUserMaps(Map<String, dynamic> house) {
  final raw = house['users'];
  if (raw is! List) return [];
  return [
    for (final u in raw)
      if (u is Map<String, dynamic>) u else if (u is Map) Map<String, dynamic>.from(u),
  ];
}

List<Map<String, dynamic>> voipEndpointMaps(Map<String, dynamic> house) {
  final raw = ensureVoipMap(house)['endpoints'];
  if (raw is! List) {
    ensureVoipMap(house)['endpoints'] = <Map<String, dynamic>>[];
    return ensureVoipMap(house)['endpoints'] as List<Map<String, dynamic>>;
  }
  return raw.cast<Map<String, dynamic>>();
}

List<Map<String, dynamic>> voipGroupMaps(Map<String, dynamic> house) {
  final raw = ensureVoipMap(house)['groups'];
  if (raw is! List) {
    ensureVoipMap(house)['groups'] = <Map<String, dynamic>>[];
    return ensureVoipMap(house)['groups'] as List<Map<String, dynamic>>;
  }
  return raw.cast<Map<String, dynamic>>();
}

String voipSipHost(Map<String, dynamic> house) {
  return ((ensureVoipMap(house)['host'] as String?) ?? '').trim();
}

int voipSipPort(Map<String, dynamic> house) {
  final p = ensureVoipMap(house)['sipPort'];
  if (p is int && p > 0) return p;
  if (p is num) return p.toInt();
  return 5060;
}

bool isLoopbackSipHost(String host) {
  final x = host.trim().toLowerCase();
  return x.isEmpty ||
      x == 'localhost' ||
      x == '127.0.0.1' ||
      x == '::1' ||
      x == '[::1]';
}

void setVoipSipHost(Map<String, dynamic> house, String value) {
  final t = value.trim();
  final v = ensureVoipMap(house);
  if (t.isEmpty) {
    v.remove('host');
  } else {
    v['host'] = t;
  }
}

String sipClientLoginText({
  required String host,
  required int port,
  required String ext,
  required String password,
}) {
  final server = host.isEmpty ? '(zet SIP-serveradres)' : host;
  final extOut = ext.isEmpty ? '(nog geen nummer)' : ext;
  final uri = host.isEmpty || ext.isEmpty ? '' : 'sip:$extOut@$server';
  return 'server=$server\n'
      'port=$port\n'
      'ext=$extOut\n'
      'user=$extOut\n'
      'pass=$password'
      '${uri.isEmpty ? '' : '\nuri=$uri'}';
}

Set<String> usedSipExts(
  Map<String, dynamic> house, {
  String? exceptEndpointId,
  String? exceptIntercomId,
}) {
  final used = <String>{};
  for (final ep in voipEndpointMaps(house)) {
    if (exceptEndpointId != null && '${ep['id']}' == exceptEndpointId) continue;
    final e = (ep['ext'] as String?)?.trim() ?? '';
    if (e.isNotEmpty) used.add(e);
  }
  for (final g in voipGroupMaps(house)) {
    final e = (g['ext'] as String?)?.trim() ?? '';
    if (e.isNotEmpty) used.add(e);
  }
  final raw = house['intercoms'];
  if (raw is List) {
    for (final ic in raw) {
      if (ic is! Map) continue;
      if (exceptIntercomId != null && '${ic['id']}' == exceptIntercomId) {
        continue;
      }
      final o = ic['intercom'];
      if (o is! Map) continue;
      final e = (o['sipExt'] as String?)?.trim() ?? '';
      if (e.isNotEmpty) used.add(e);
    }
  }
  return used;
}

String nextSipExt(Map<String, dynamic> house, {String? exceptEndpointId}) {
  final used = usedSipExts(house, exceptEndpointId: exceptEndpointId);
  var n = 201;
  while (used.contains('$n')) {
    n += 1;
  }
  return '$n';
}

void ensureSipAccountSecrets(Map<String, dynamic> house, Map<String, dynamic> ep) {
  if ((ep['ext'] as String?)?.trim().isEmpty ?? true) {
    ep['ext'] = nextSipExt(house, exceptEndpointId: '${ep['id']}');
  }
  if ((ep['password'] as String?)?.trim().isEmpty ?? true) {
    ep['password'] = randomVoipPassword();
  }
}

/// Per-user SIP number + password. Host is house-level; URI is derived.
class VoipSipAccountFields extends StatefulWidget {
  const VoipSipAccountFields({
    super.key,
    required this.house,
    required this.ep,
    required this.onChanged,
    this.includeHost = false,
  });

  final Map<String, dynamic> house;
  final Map<String, dynamic> ep;
  final VoidCallback onChanged;
  final bool includeHost;

  @override
  State<VoipSipAccountFields> createState() => _VoipSipAccountFieldsState();
}

class _VoipSipAccountFieldsState extends State<VoipSipAccountFields> {
  @override
  void initState() {
    super.initState();
    _fillIfMissing();
  }

  @override
  void didUpdateWidget(covariant VoipSipAccountFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ep != widget.ep) _fillIfMissing();
  }

  void _fillIfMissing() {
    final extEmpty = (widget.ep['ext'] as String?)?.trim().isEmpty ?? true;
    final pwEmpty = (widget.ep['password'] as String?)?.trim().isEmpty ?? true;
    if (!extEmpty && !pwEmpty) return;
    ensureSipAccountSecrets(widget.house, widget.ep);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onChanged();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ext = (widget.ep['ext'] as String?) ?? '';
    final host = voipSipHost(widget.house);
    final port = voipSipPort(widget.house);
    final taken = usedSipExts(widget.house, exceptEndpointId: '${widget.ep['id']}');
    final extClash = ext.trim().isNotEmpty && taken.contains(ext.trim());
    final uri = host.isNotEmpty && ext.trim().isNotEmpty
        ? '$ext@$host'
        : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.includeHost) ...[
          VoipSipHostField(house: widget.house, onChanged: widget.onChanged),
          const SizedBox(height: 8),
        ],
        const LuxeFieldLabel(
          'SIP-nummer',
          tooltip:
              'Intern nummer op de Archie PBX. Het volledige SIP-adres is '
              'nummer@SIP-serveradres.',
        ),
        _VoipLine(
          label: 'bijv. 201',
          value: ext,
          helper: extClash ? 'Dit nummer is al in gebruik.' : null,
          onChanged: (s) {
            widget.ep['ext'] = s.trim();
            widget.onChanged();
          },
        ),
        const LuxeFieldLabel(
          'SIP-wachtwoord',
          tooltip: 'Wachtwoord van dit account op de Archie PBX.',
        ),
        _VoipLine(
          label: 'Wachtwoord',
          value: (widget.ep['password'] as String?) ?? '',
          obscure: true,
          onChanged: (s) {
            widget.ep['password'] = s;
            widget.onChanged();
          },
        ),
        if (uri.isNotEmpty) ...[
          const LuxeFieldLabel(
            'SIP-adres',
            tooltip:
                'Volledig adres: nummer@SIP-serveradres. Dit zet je op het '
                'deurstation of gebruik je om te controleren of de app goed '
                'geregistreerd is op de Archie PBX.',
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SelectableText(
              uri,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontFamily: 'monospace',
                    letterSpacing: 0.2,
                  ),
            ),
          ),
        ],
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(
              text: sipClientLoginText(
                host: host,
                port: port,
                ext: ext,
                password: (widget.ep['password'] as String?) ?? '',
              ),
            ));
          },
          icon: const Icon(Icons.copy, size: 16),
          label: Text(tr(context, 'Kopieer inlog')),
        ),
        TextButton(
          onPressed: () {
            widget.ep['password'] = randomVoipPassword();
            widget.onChanged();
          },
          child: Text(tr(context, 'Nieuw wachtwoord')),
        ),
      ],
    );
  }
}

/// House-level registrar (Archie PBX op de Archie OS server).
class VoipSipHostField extends StatelessWidget {
  const VoipSipHostField({
    super.key,
    required this.house,
    required this.onChanged,
    this.helper,
  });

  final Map<String, dynamic> house;
  final VoidCallback onChanged;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LuxeFieldLabel(
          'SIP-serveradres',
          tooltip:
              'Dit is het adres van de Archie PBX op deze Archie OS server — het LAN-IP '
              'waar deurstations en apps zich als SIP-client registreren.\n\n'
              'Voorbeeld: 192.168.1.10\n\n'
              'Een volledig SIP-adres van een toestel is dan '
              'nummer@dit-adres (bijv. 201@192.168.1.10).',
        ),
        _VoipLine(
          label: 'bijv. 192.168.1.10',
          value: voipSipHost(house),
          helper: helper,
          helperMaxLines: 2,
          onChanged: (s) {
            setVoipSipHost(house, s);
            onChanged();
          },
        ),
      ],
    );
  }
}

String userSipLabel(Map<String, dynamic> u) {
  final dn = (u['displayName'] as String?)?.trim() ?? '';
  final un = (u['username'] as String?)?.trim() ?? '';
  if (dn.isNotEmpty && un.isNotEmpty && dn != un) return '$dn ($un)';
  if (dn.isNotEmpty) return dn;
  if (un.isNotEmpty) return un;
  return '${u['id']}';
}

Set<String> sipTakenUserIds(Map<String, dynamic> house) {
  return {
    for (final ep in voipEndpointMaps(house))
      if ((ep['userId'] as String?)?.trim().isNotEmpty == true)
        (ep['userId'] as String).trim(),
  };
}

Map<String, dynamic>? sipEndpointForUser(
  Map<String, dynamic> house,
  Map<String, dynamic> user,
) {
  final uid = '${user['id']}';
  final sid = (user['sipEndpointId'] as String?)?.trim();
  for (final ep in voipEndpointMaps(house)) {
    if (ep['userId'] == uid) return ep;
    if (sid != null && sid.isNotEmpty && ep['id'] == sid) return ep;
  }
  return null;
}

/// Paneel dat overgaat mag de deur openen, tenzij de installer dat al uitzette.
void grantDoorReleaseIfUnset(Map<String, dynamic> user) {
  final a = user['access'];
  if (a is Map) {
    if (a['canRelease'] != null) return;
    a['canRelease'] = '*';
    return;
  }
  user['access'] = <String, dynamic>{
    'floors': '*',
    'rooms': '*',
    'functions': '*',
    'devices': '*',
    'scenes': '*',
    'canRelease': '*',
    'editScenes': true,
  };
}

void bindSipToUser(
  Map<String, dynamic> house,
  Map<String, dynamic> user,
) {
  final existing = sipEndpointForUser(house, user);
  if (existing != null) {
    user['sipEndpointId'] = existing['id'];
    existing['userId'] = user['id'];
    grantDoorReleaseIfUnset(user);
    return;
  }
  final uid = '${user['id']}';
  var id = 'ep-$uid';
  final endpoints = voipEndpointMaps(house);
  if (endpoints.any((e) => e['id'] == id)) {
    id = 'ep-${DateTime.now().microsecondsSinceEpoch}';
  }
  final ep = <String, dynamic>{
    'id': id,
    'userId': uid,
    'name': userSipLabel(user),
    'type': 'panel',
    'ext': nextSipExt(house),
    'password': randomVoipPassword(),
  };
  endpoints.add(ep);
  user['sipEndpointId'] = id;
  grantDoorReleaseIfUnset(user);
  final groups = voipGroupMaps(house);
  if (groups.isNotEmpty) {
    final m = groups.first['memberIds'];
    if (m is List && !m.contains(id)) m.add(id);
  }
}

void unbindSipFromUser(Map<String, dynamic> house, Map<String, dynamic> user) {
  final uid = '${user['id']}';
  final sid = (user['sipEndpointId'] as String?)?.trim();
  final endpoints = voipEndpointMaps(house);
  final removed = <dynamic>[];
  endpoints.removeWhere((e) {
    final hit = e['userId'] == uid || (sid != null && e['id'] == sid);
    if (hit) removed.add(e['id']);
    return hit;
  });
  user.remove('sipEndpointId');
  for (final g in voipGroupMaps(house)) {
    final m = g['memberIds'];
    if (m is List) m.removeWhere((id) => removed.contains(id));
  }
}

void reassignSipEndpoint(
  Map<String, dynamic> house,
  Map<String, dynamic> ep,
  Map<String, dynamic> newUser,
) {
  final newId = '${newUser['id']}';
  if (ep['userId'] == newId) return;
  for (final u in houseUserMaps(house)) {
    if (u['sipEndpointId'] == ep['id']) u.remove('sipEndpointId');
  }
  unbindSipFromUser(house, newUser);
  ep['userId'] = newId;
  newUser['sipEndpointId'] = ep['id'];
}

/// Indoor SIP stays automatic. This card only toggles calling on/off.
class VoipInstallerSection extends StatefulWidget {
  const VoipInstallerSection({
    super.key,
    required this.house,
    required this.onChanged,
    required this.getToken,
  });

  final Map<String, dynamic> house;
  final VoidCallback onChanged;
  final Future<String?> Function() getToken;

  @override
  State<VoipInstallerSection> createState() => _VoipInstallerSectionState();
}

class _VoipInstallerSectionState extends State<VoipInstallerSection> {
  Map<String, dynamic>? _status;
  String? _statusErr;

  Map<String, dynamic> get _voip => ensureVoipMap(widget.house);

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    try {
      final token = await widget.getToken();
      if (token == null) return;
      final res = await http.get(
        Uri.parse('$apiBase/api/voip/status'),
        headers: {'authorization': 'Bearer $token'},
      );
      if (!mounted) return;
      if (res.statusCode != 200) {
        setState(() => _statusErr = 'Status ${res.statusCode}');
        return;
      }
      setState(() {
        _status = jsonDecode(res.body) as Map<String, dynamic>;
        _statusErr = null;
      });
      // Sync bij status: leeg of ander LAN-IP na verhuizing.
      _syncHostFromStatus(force: false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusErr = '$e');
    }
  }

  bool _isPrivateLanIp(String host) {
    final h = host.trim().toLowerCase();
    if (RegExp(r'^10\.\d{1,3}\.\d{1,3}\.\d{1,3}$').hasMatch(h)) return true;
    if (RegExp(r'^192\.168\.\d{1,3}\.\d{1,3}$').hasMatch(h)) return true;
    if (RegExp(r'^172\.(1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3}$').hasMatch(h)) {
      return true;
    }
    return false;
  }

  void _syncHostFromStatus({required bool force}) {
    final suggested = (_status?['suggestedHost'] as String?)?.trim() ?? '';
    if (isLoopbackSipHost(suggested)) return;
    final current = voipSipHost(widget.house);
    if (!force) {
      if (current.isEmpty) {
        // nieuw / factory: vul eenmalig
      } else if (!_isPrivateLanIp(current)) {
        // hostname of publiek IP: met rust laten
        return;
      } else if (current == suggested) {
        return;
      }
      // privé-IP ≠ live LAN → verhuizing: herschrijven
    }
    setVoipSipHost(widget.house, suggested);
    widget.onChanged();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _voip['enabled'] == true;
    final ami = _status?['amiUp'] == true;
    final host = voipSipHost(widget.house);
    final suggested = (_status?['suggestedHost'] as String?)?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LuxeSectionTitle(
          icon: Icons.notifications_outlined,
          title: 'Intercom',
          trailing: LuxeInfoIconButton(
            title: 'Archie PBX (intercom)',
            body:
                'De Archie OS server draait een eigen SIP-centrale (Archie PBX).\n\n'
                'SIP-serveradres = IP van deze Archie OS server op het LAN '
                '(waar deurstations en apps zich registreren).\n\n'
                'SIP-adres van een toestel = nummer@serveradres, '
                'bijvoorbeeld 201@192.168.1.10.\n\n'
                'Zet oproepen aan om belknoppen naar tablets/telefoons te '
                'sturen. Elke gebruiker in een belgroep krijgt automatisch '
                'een account. Zet uit bij alleen beeld of KNX-deur, zonder gesprek.\n\n'
                'Na fabrieksreset of verhuizing: “Opnieuw detecteren”.',
          ),
        ),
        LuxeSwitchRow(
          title: tr(context, 'Deurbel-oproepen naar tablets en telefoons'),
          infoTitle: 'Oproepen',
          infoBody: enabled
              ? 'Aan: toestellen in een belgroep gaan over bij aanbellen.'
              : 'Uit: alleen live beeld en deuropener, geen gesprek.',
          value: enabled,
          onChanged: (v) {
            _voip['enabled'] = v;
            widget.onChanged();
            if (v) _syncHostFromStatus(force: true);
          },
        ),
        if (enabled) ...[
          VoipSipHostField(
            house: widget.house,
            onChanged: widget.onChanged,
            helper: suggested.isNotEmpty && suggested != host
                ? 'Gedetecteerd: $suggested'
                : null,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              LuxePrimaryButton(
                label: ami ? 'Server bereikbaar' : tr(context, 'Verbinding controleren'),
                icon: Icons.refresh,
                onPressed: _refreshStatus,
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await _refreshStatus();
                  _syncHostFromStatus(force: true);
                },
                icon: const Icon(Icons.wifi_find, size: 18),
                label: Text(tr(context, 'Opnieuw detecteren')),
              ),
            ],
          ),
          if (_statusErr != null)
            Text(
              _statusErr!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ],
    );
  }
}

class _VoipLine extends StatefulWidget {
  const _VoipLine({
    required this.label,
    required this.value,
    required this.onChanged,
    this.helper,
    this.helperMaxLines = 2,
    this.obscure = false,
  });
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final String? helper;
  final int helperMaxLines;
  final bool obscure;

  @override
  State<_VoipLine> createState() => _VoipLineState();
}

class _VoipLineState extends State<_VoipLine> {
  late final TextEditingController _c;
  late bool _hide;

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: widget.value);
    _hide = widget.obscure;
  }

  @override
  void didUpdateWidget(covariant _VoipLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _c.text != widget.value) {
      _c.text = widget.value;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasValue = widget.value.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: _c,
        obscureText: widget.obscure && _hide,
        enableSuggestions: !widget.obscure,
        autocorrect: !widget.obscure,
        decoration: luxeFilledDecoration(
          hint: widget.obscure && hasValue && _c.text.isEmpty
              ? '••••••••'
              : widget.label,
          helper: widget.helper ??
              (widget.obscure && hasValue
                  ? 'Ingevuld (${widget.value.length} tekens).'
                  : null),
          helperMaxLines: widget.helperMaxLines,
          suffixIcon: widget.obscure
              ? IconButton(
                  tooltip: _hide ? 'Tonen' : 'Verbergen',
                  icon: Icon(
                    _hide
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 20,
                  ),
                  onPressed: () => setState(() => _hide = !_hide),
                )
              : null,
        ),
        onChanged: widget.onChanged,
      ),
    );
  }
}
