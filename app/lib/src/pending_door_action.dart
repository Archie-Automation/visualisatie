/// Pending deur-actie: bij actief alarm eerst naar /alarm, daarna uitvoeren.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';
import 'door_release.dart';
import 'knx_alarm.dart';
import 'satel_api.dart';
import 'ui/app_nav.dart';

sealed class PendingDoorAction {
  const PendingDoorAction({required this.label});

  /// Korte naam voor de banner op het alarmscherm.
  final String label;

  Future<({bool ok, String? error})> execute(WidgetRef ref);
}

class PendingSatelDoorOpen extends PendingDoorAction {
  const PendingSatelDoorOpen({
    required this.outputNumber,
    required super.label,
    this.pin,
  });

  final int outputNumber;
  final String? pin;

  @override
  Future<({bool ok, String? error})> execute(WidgetRef ref) async {
    final r = await openSatelDoor(
      outputNumber,
      token: ref.read(satelSessionTokenProvider),
      pin: pin,
      confirmed: true,
    );
    if (r.ok) return (ok: true, error: null);
    return (ok: false, error: r.error ?? r.reason ?? 'Deur openen mislukt.');
  }
}

class PendingKnxLightOn extends PendingDoorAction {
  const PendingKnxLightOn({
    required this.deviceId,
    required super.label,
  });

  final String deviceId;

  @override
  Future<({bool ok, String? error})> execute(WidgetRef ref) async {
    await ref.read(busProvider.notifier).send({
      'kind': 'light.switch',
      'deviceId': deviceId,
      'on': true,
    });
    return (ok: true, error: null);
  }
}

class PendingKnxUniversalPress extends PendingDoorAction {
  const PendingKnxUniversalPress({
    required this.deviceId,
    required this.buttonId,
    required super.label,
    this.on,
    this.long = false,
  });

  final String deviceId;
  final String buttonId;
  final bool? on;
  final bool long;

  @override
  Future<({bool ok, String? error})> execute(WidgetRef ref) async {
    await ref.read(busProvider.notifier).send({
      'kind': 'universal.press',
      'deviceId': deviceId,
      'buttonId': buttonId,
      if (on != null) 'on': on,
      if (long) 'long': true,
    });
    return (ok: true, error: null);
  }
}

class PendingDoorActionNotifier extends Notifier<PendingDoorAction?> {
  @override
  PendingDoorAction? build() => null;

  void set(PendingDoorAction action) => state = action;

  PendingDoorAction? take() {
    final cur = state;
    state = null;
    return cur;
  }

  void clear() => state = null;
}

final pendingDoorActionProvider =
    NotifierProvider<PendingDoorActionNotifier, PendingDoorAction?>(
  PendingDoorActionNotifier.new,
);

/// Bij actief alarm: bewaar actie en open alarmscherm. Anders meteen uitvoeren.
Future<({bool ok, String? error})> runDoorOrDisarmFirst(
  BuildContext context,
  WidgetRef ref, {
  required PendingDoorAction action,
  required bool requireDisarmWhenArmed,
}) async {
  if (requireDisarmWhenArmed &&
      houseAlarmIsSecured(
        satel: ref.read(satelStatusProvider),
        knx: ref.read(knxAlarmStatusProvider),
      )) {
    ref.read(pendingDoorActionProvider.notifier).set(action);
    if (context.mounted) appOpen(context, '/alarm');
    return (ok: true, error: null);
  }
  return action.execute(ref);
}

/// Na geslaagd uitschakelen: deur-actie uitvoeren als het huis vrij is.
///
/// Doet niets als de pending-actie ondertussen is geannuleerd (terug / Annuleren).
Future<void> fulfillPendingDoorAfterDisarm(
  BuildContext context,
  WidgetRef ref,
) async {
  final pending = ref.read(pendingDoorActionProvider);
  if (pending == null) return;
  // Zelfde instantie: annuleren tijdens refresh mag de actie niet alsnog triggeren.
  final expected = pending;

  try {
    await ref.read(satelStatusProvider.notifier).refresh();
  } catch (_) {}

  if (!context.mounted) return;
  if (!identical(ref.read(pendingDoorActionProvider), expected)) return;

  if (houseAlarmIsSecured(
    satel: ref.read(satelStatusProvider),
    knx: ref.read(knxAlarmStatusProvider),
  )) {
    // Andere partitie nog aan — wacht op volgende uitschakeling.
    return;
  }

  final action = ref.read(pendingDoorActionProvider.notifier).take();
  if (action == null || !identical(action, expected)) return;

  final result = await action.execute(ref);
  if (!context.mounted) return;
  if (!result.ok) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.error ?? 'Deur openen mislukt.'),
        backgroundColor: Colors.red.shade800,
      ),
    );
    return;
  }
  appBack(context);
}
