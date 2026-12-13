import 'package:flutter/material.dart';
import '../tr.dart';
import '../l10n_ext.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api.dart';
import '../sessions_api.dart';
import '../theme.dart';

/// Gekoppelde apparaten van één gebruiker, met "Afmelden" per apparaat.
/// [userId] null = de ingelogde gebruiker zelf.
class DeviceSessionsList extends ConsumerStatefulWidget {
  const DeviceSessionsList({super.key, this.userId, this.compact = false});
  final String? userId;
  /// Zonder kop en met minder witruimte (in de gebruikerseditor).
  final bool compact;

  @override
  ConsumerState<DeviceSessionsList> createState() => _DeviceSessionsListState();
}

class _DeviceSessionsListState extends ConsumerState<DeviceSessionsList> {
  List<DeviceSession>? _items;
  String? _err;
  String? _mySessionId;
  bool _loading = false;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant DeviceSessionsList old) {
    super.didUpdateWidget(old);
    if (old.userId != widget.userId) _load();
  }

  Future<void> _load() async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        fetchDeviceSessions(token: token, userId: widget.userId),
        storedSessionId(),
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0] as List<DeviceSession>;
        _mySessionId = results[1] as String?;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _err = '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _revoke(DeviceSession s) async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    final isMe = s.id == _mySessionId;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(
          context,
          isMe ? 'Dit apparaat afmelden?' : 'Apparaat afmelden?',
        )),
        content: Text(
          isMe
              ? tr(context, 'Je wordt op dit apparaat meteen uitgelogd.')
              : tr(
                  context,
                  '{device} wordt meteen uitgelogd. Het cloudadres op dat '
                  'apparaat gaat dicht tot een nieuwe koppellink.',
                ).replaceAll('{device}', tr(context, _label(s))),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(context, 'Afmelden')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy.add(s.id));
    try {
      final done = await revokeDeviceSession(token: token, id: s.id);
      if (!mounted) return;
      if (!done) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'Afmelden mislukt'))),
        );
        return;
      }
      if (isMe) {
        await ref.read(authProvider.notifier).logout();
        return;
      }
      setState(() => _items = _items?.where((x) => x.id != s.id).toList());
    } finally {
      if (mounted) setState(() => _busy.remove(s.id));
    }
  }

  static String _label(DeviceSession s) {
    switch (s.device.trim().toLowerCase()) {
      case 'android':
        return 'Android-app';
      case 'ios':
        return 'iOS-app';
      case 'browser':
        return 'Browser';
      case 'windows':
      case 'macos':
      case 'linux':
        return 'Computer';
      default:
        return s.device.trim().isEmpty ? 'Apparaat' : s.device.trim();
    }
  }

  static IconData _icon(DeviceSession s) {
    final d = s.device.toLowerCase();
    if (d.contains('ipad') || d.contains('tablet')) {
      return Icons.tablet_outlined;
    }
    if (d.contains('iphone') ||
        d.contains('telefoon') ||
        d == 'ios' ||
        d == 'android') {
      return Icons.phone_iphone_outlined;
    }
    if (d.contains('windows') ||
        d.contains('mac') ||
        d.contains('linux') ||
        d.contains('chromebook')) {
      return Icons.laptop_outlined;
    }
    if (d.contains('browser') ||
        d.contains('chrome') ||
        d.contains('safari') ||
        d.contains('edge') ||
        d.contains('firefox')) {
      return Icons.language_outlined;
    }
    return Icons.devices_other_outlined;
  }

  static String _ago(BuildContext context, DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 2) return tr(context, 'zojuist');
    if (d.inHours < 1) {
      return tr(context, '{n} min geleden')
          .replaceAll('{n}', '${d.inMinutes}');
    }
    if (d.inDays < 1) {
      return tr(context, '{n} uur geleden').replaceAll('{n}', '${d.inHours}');
    }
    if (d.inDays < 30) {
      return tr(context, '{n} dagen geleden').replaceAll('{n}', '${d.inDays}');
    }
    return '${t.day}-${t.month}-${t.year}';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final items = _items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.compact)
          Row(
            children: [
              Expanded(
                child: Text(tr(context, 'Gekoppelde apparaten'), style: t.titleMedium),
              ),
              IconButton(
                tooltip: tr(context, 'Vernieuwen'),
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh, size: 20),
              ),
            ],
          ),
        if (_loading && items == null)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_err != null)
          Text(_err!, style: TextStyle(color: LuxeColors.danger))
        else if (items == null || items.isEmpty)
          Text(
            widget.userId == null
                ? tr(
                    context,
                    'Alleen dit apparaat (ingelogd met wachtwoord vóór de koppelfunctie).',
                  )
                : tr(context, 'Nog geen apparaat gekoppeld.'),
            style: t.bodySmall?.copyWith(color: LuxeColors.inkSoft),
          )
        else
          for (final s in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(_icon(s), size: 20, color: LuxeColors.inkSoft),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(tr(context, _label(s)),
                                  style: t.bodyMedium,
                                  overflow: TextOverflow.ellipsis),
                            ),
                            if (s.id == _mySessionId) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: LuxeColors.ink,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  tr(context, 'dit apparaat'),
                                  style: t.labelSmall
                                      ?.copyWith(color: LuxeColors.onInk),
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          tr(
                            context,
                            'Actief {last} · gekoppeld {since}',
                          )
                              .replaceAll('{last}', _ago(context, s.lastUsedAt))
                              .replaceAll('{since}', _ago(context, s.createdAt)),
                          style: t.bodySmall
                              ?.copyWith(color: LuxeColors.inkSoft),
                        ),
                      ],
                    ),
                  ),
                  _busy.contains(s.id)
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          onPressed: () => _revoke(s),
                          style: TextButton.styleFrom(
                              foregroundColor: LuxeColors.danger),
                          child: Text(tr(context, 'Afmelden')),
                        ),
                ],
              ),
            ),
      ],
    );
  }
}
