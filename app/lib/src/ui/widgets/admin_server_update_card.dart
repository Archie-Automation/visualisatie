import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../tr.dart';
import '../../l10n_ext.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../api.dart';
import '../../full_app_restart.dart';
import '../../server_update.dart';
import '../../software_version.dart';
import '../../theme.dart';
import 'glass_card.dart';

/// Admin: pull GitHub + rebuild Docker via the host update-agent.
class AdminServerUpdateCard extends ConsumerStatefulWidget {
  const AdminServerUpdateCard({super.key});

  @override
  ConsumerState<AdminServerUpdateCard> createState() =>
      _AdminServerUpdateCardState();
}

class _AdminServerUpdateCardState extends ConsumerState<AdminServerUpdateCard> {
  bool _busy = false;
  String? _progress;
  String? _error;
  bool _togglingAutoUpdate = false;
  bool _togglingBeta = false;
  /// Until /api/version refetch finishes after a channel switch.
  String? _optimisticChannel;

  Future<void> _confirmAndUpdate() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(context, 'Server bijwerken?')),
        content: Text(
          tr(
            context,
            'De server haalt de software van GitHub en start opnieuw. '
            'Staat dezelfde versie er al, dan is dat in enkele seconden klaar. '
            'Een nieuwe versie duurt meestal 1–3 minuten. '
            'Huisconfiguratie en wachtwoorden blijven bewaard.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(context, 'Bijwerken')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final token = ref.read(authProvider).token;
    if (token == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _progress = tr(context, 'Update starten…');
    });
    late final ServerUpdateStatus result;
    try {
      final started = await postServerUpdate(token);
      result = await waitForServerUpdate(
        token: token,
        previousFinishedAt: started.finishedAt,
        onMessage: (m) {
          if (mounted) setState(() => _progress = m);
        },
      );
      if (result.isError) {
        throw StateError(
          result.message.isEmpty ? 'Update mislukt.' : result.message,
        );
      }
      await waitForBackendOnline(timeout: const Duration(minutes: 3));
      ref.invalidate(softwareVersionStatusProvider);
      if (!mounted) return;
      if (kIsWeb) {
        await fullAppRemountOrReload();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
          _error = e.toString().replaceFirst('Bad state: ', '');
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _progress = tr(
          context,
          result.message.trim().isEmpty ? 'Klaar.' : result.message,
        );
      });
    }
  }

  Future<void> _toggleAutoUpdate(bool enabled) async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    setState(() => _togglingAutoUpdate = true);
    try {
      final res = await http
          .put(
            Uri.parse('$apiBase/api/admin/auto-update'),
            headers: {
              'authorization': 'Bearer $token',
              'content-type': 'application/json',
            },
            body: jsonEncode({'enabled': enabled}),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) {
        throw StateError('Instelling opslaan mislukt (${res.statusCode})');
      }
      ref.invalidate(softwareVersionStatusProvider);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _togglingAutoUpdate = false);
    }
  }

  Future<void> _toggleBeta(bool enabled) async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    final next = enabled ? 'beta' : 'stable';
    setState(() {
      _togglingBeta = true;
      _optimisticChannel = next;
      _error = null;
    });
    try {
      final res = await http
          .put(
            Uri.parse('$apiBase/api/admin/update-channel'),
            headers: {
              'authorization': 'Bearer $token',
              'content-type': 'application/json',
            },
            body: jsonEncode({'channel': next}),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) {
        throw StateError('Instelling opslaan mislukt (${res.statusCode})');
      }
      // Wacht op een verse GitHub-check op het nieuwe kanaal — anders blijft
      // de kaart “laatste normale versie” tonen tot een latere poll.
      ref.invalidate(softwareVersionStatusProvider);
      await ref.read(softwareVersionStatusProvider.future);
    } catch (e) {
      if (mounted) {
        setState(() {
          _optimisticChannel = null;
          _error = e.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _togglingBeta = false;
          _optimisticChannel = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(softwareVersionStatusProvider).asData?.value;
    final su = status?.serverUpdate;
    final agentReady = su?.agentReady == true;
    final newer = status?.updateAvailable == true;
    final latest = status?.latest?.tag ?? status?.latest?.version;
    final running = status?.running.version;
    final autoUpdate = status?.autoUpdateEnabled ?? true;
    final channel = _optimisticChannel ?? status?.updateChannel ?? 'stable';
    final beta = channel == 'beta';
    final latestInfo = status?.latest;
    final ahead = status != null &&
        latestInfo != null &&
        status.running.compareTo(latestInfo.asVersion) > 0;

    String body;
    if (_error != null) {
      body = tr(context, _error!);
    } else if (_busy) {
      body = _progress ?? tr(context, 'Bezig…');
    } else if (!agentReady) {
      body = tr(
        context,
        'Nog niet beschikbaar. Eenmalig op de Archie OS server: sudo bash docker/install.sh. '
        'Daarna kun je vanaf deze app bijwerken.',
      );
    } else if (ahead) {
      body = tr(
        context,
        beta
            ? 'Deze server draait een nieuwere versie dan de beta. Er wordt niet teruggedraaid.'
            : 'Beta staat uit. Deze server draait een nieuwere versie dan de normale. Er wordt niet teruggedraaid.',
      );
    } else if (newer) {
      body = latest == null
          ? tr(context, 'Er is een nieuwere versie beschikbaar.')
          : tr(context, 'Er is een nieuwere versie ({v}).')
              .replaceAll('{v}', latest);
    } else {
      body = tr(
        context,
        beta
            ? 'Dit is de laatste beta.'
            : 'Dit is de laatste normale versie.',
      );
    }

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(24, 22, 20, 22),
      radius: 28,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_download_outlined,
                  color: LuxeColors.brassDeep, size: 22),
              const SizedBox(width: 10),
              Text(
                tr(context, 'SERVER BIJWERKEN'),
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(tr(context, 'SERVERVERSIE'), style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(
            running == null || running.isEmpty ? '…' : running,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (newer && latest != null && latest.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(tr(context, 'NIEUWE VERSIE'), style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(
              latest,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: LuxeColors.brassDeep,
                  ),
            ),
          ],
          const SizedBox(height: 12),
          Text(body, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: LuxeColors.ink,
                foregroundColor: LuxeColors.onInk,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: _busy
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                    )
                  : const Icon(Icons.system_update_alt_rounded),
              label: Text(
                _busy
                    ? tr(context, 'Bezig…')
                    : tr(
                        context,
                        newer ? 'Server bijwerken' : 'Opnieuw bouwen',
                      ),
              ),
              onPressed: _busy || !agentReady ? null : _confirmAndUpdate,
            ),
          ),
          const SizedBox(height: 18),
          const Divider(height: 1),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(context, 'AUTOMATISCHE UPDATES'),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        context,
                        autoUpdate
                            ? 'De app toont een melding wanneer er een nieuwe versie is.'
                            : 'Automatische updatemelding is uitgeschakeld.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _togglingAutoUpdate
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Switch(
                      value: autoUpdate,
                      activeThumbColor: LuxeColors.brassDeep,
                      onChanged: (v) => _toggleAutoUpdate(v),
                    ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(context, 'BETA-UPDATES'),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        context,
                        beta
                            ? 'Aan. Server bijwerken haalt testversies op.'
                            : 'Uit. Alleen de normale versie. Een nieuwe installatie staat uit.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _togglingBeta
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Switch(
                      value: beta,
                      activeThumbColor: LuxeColors.brassDeep,
                      onChanged: (v) => _toggleBeta(v),
                    ),
            ],
          ),
        ],
      ),
    );
  }
}
