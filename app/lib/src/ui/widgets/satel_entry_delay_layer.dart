/// Piept tijdens in- en uitloop zoals Satel-bediendelen, en opent de
/// alarmpagina bij inloop of alarm. Geen eigen scherm: dezelfde route als
/// Systemen → Alarm.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../inactivity_controller.dart';
import '../../knx_alarm.dart';
import '../../proximity_wake.dart';
import '../../satel_api.dart';
import 'alarm_delay_sound.dart';

class SatelEntryDelayLayer extends ConsumerStatefulWidget {
  const SatelEntryDelayLayer({
    super.key,
    required this.router,
    required this.child,
  });

  /// Expliciet: in [MaterialApp.router] `builder` vindt `GoRouter.maybeOf`
  /// de router niet, waardoor inloop stil faalde.
  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<SatelEntryDelayLayer> createState() =>
      _SatelEntryDelayLayerState();
}

class _SatelEntryDelayLayerState extends ConsumerState<SatelEntryDelayLayer> {
  Timer? _fastTimer;
  String? _lastKey;
  String? _exitPhase; // 'slow' | 'fast'
  DateTime? _trackedDeadline;
  DateTime? _panelDeadline;
  DateTime? _lastOpenAttempt;
  bool _openScheduled = false;

  /// Satel: laatste 10 s uitloop = snelle korte piepen (cmd 0x10 / exitFinal).
  static const _exitFastTail = Duration(seconds: 10);
  static const _reopenEvery = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    alarmDelayPrepare();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync();
    });
  }

  @override
  void dispose() {
    _fastTimer?.cancel();
    alarmDelayStop();
    super.dispose();
  }

  /// Zelfde bestemming als Systemen → Alarm. `go` i.p.v. `push`: forceert het
  /// paneel ook als een eerdere navigatie tijdens de listen faalde (Android).
  void _ensureAlarmPageOpen() {
    if (!mounted) return;
    final uri = widget.router.state.uri;
    if (uri.path == '/alarm' ||
        uri.path == '/splash' ||
        uri.path == '/login' ||
        uri.path == '/wachtwoord') {
      return;
    }
    final now = DateTime.now();
    if (_lastOpenAttempt != null &&
        now.difference(_lastOpenAttempt!) < _reopenEvery) {
      return;
    }
    if (_openScheduled) return;
    _openScheduled = true;
    _lastOpenAttempt = now;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openScheduled = false;
      if (!mounted) return;
      final router = widget.router;
      final here = router.state.uri;
      if (here.path == '/alarm' ||
          here.path == '/splash' ||
          here.path == '/login' ||
          here.path == '/wachtwoord') {
        return;
      }
      final from =
          here.hasQuery ? '${here.path}?${here.query}' : here.path;
      final dest = Uri(
        path: '/alarm',
        queryParameters: {'from': from.isEmpty ? '/' : from},
      ).toString();
      router.go(dest);
      HapticFeedback.mediumImpact();
      ProximityWake.wakeScreen();
      ref.read(inactivityControllerProvider.notifier).hideScreensaver();
      ref.read(inactivityControllerProvider.notifier).registerActivity();
    });
  }

  void _sync() {
    final satel = ref.read(satelStatusProvider);
    final knx = ref.read(knxAlarmStatusProvider);
    final knxOn = knx.enabled;
    final knxEntry = knxOn && knx.phase == 'entry';
    final knxExit = knxOn && knx.phase == 'exit';
    final knxAlarm = knxOn && knx.phase == 'alarm';
    final satelEntry = satel.isEntryDelay;
    final needPanel = knxEntry || knxAlarm || satelEntry;
    final worst = knxOn ? SatelPartitionState.disarmed : satel.worstState;
    final key = knxOn ? 'knx:${knx.phase}' : 'satel:${worst.name}';

    // Zolang inloop/alarm actief is: paneel open houden / opnieuw forceren.
    if (needPanel) {
      _ensureAlarmPageOpen();
    }

    if (key != _lastKey) {
      final prev = _lastKey;
      _lastKey = key;

      _fastTimer?.cancel();
      _fastTimer = null;
      _trackedDeadline = null;
      _panelDeadline = null;
      _exitPhase = null;
      alarmDelayStop();

      if (knxEntry) {
        // KNX heeft geen Satel-entry-patroon; zelfde inloop-piep gebruiken.
        alarmDelayEntry();
      } else if (knxExit) {
        _startExit(deadline: _deadline(knx.deadlineMs), exitFinal: false);
      } else if (worst == SatelPartitionState.entryDelay) {
        alarmDelayEntry();
      } else if (worst == SatelPartitionState.exitDelay) {
        _startExit(
          deadline: satel.exitDeadline,
          exitFinal: satel.exitFinal,
        );
      } else if (prev != null &&
          key == 'knx:off' &&
          prev.startsWith('knx:') &&
          prev != 'knx:off') {
        alarmDelayTriple();
      } else if (prev != null && _turnedOff(prev, key)) {
        // Satel bediendeel: 3 korte piepen bij uitschakelen / alarm wissen.
        alarmDelayTriple();
      } else if (prev != null && _armedAfterExit(prev, key)) {
        // Einde uitloop: 1 lange piep (zoals Satel).
        alarmDelayArmed();
      }
    }

    if (!knxOn && worst == SatelPartitionState.exitDelay) {
      _syncExitCountdown(satel);
    } else if (knxExit) {
      final deadline = _deadline(knx.deadlineMs);
      if (deadline != _trackedDeadline) {
        _armExitFast(deadline, exitFinal: false);
      }
    }
  }

  DateTime? _deadline(int? ms) =>
      ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);

  bool _turnedOff(String prev, String key) {
    return key == 'satel:disarmed' &&
        prev.startsWith('satel:') &&
        prev != 'satel:disarmed';
  }

  bool _armedAfterExit(String prev, String key) {
    return (prev == 'knx:exit' && key == 'knx:armed') ||
        (prev == 'satel:exitDelay' && key == 'satel:armed');
  }

  void _startExit({required DateTime? deadline, required bool exitFinal}) {
    if (exitFinal) {
      _setExitPhase('fast');
      return;
    }
    _setExitPhase('slow');
    _armExitFast(deadline, exitFinal: false);
  }

  void _syncExitCountdown(SatelStatus status) {
    if (status.worstState != SatelPartitionState.exitDelay) return;

    // Paneel meldt zelf de laatste 10 s (0x10) — dat is leidend.
    if (status.exitFinal) {
      _setExitPhase('fast');
      return;
    }

    if (status.exitDeadline != null) {
      if (status.exitDeadline != _trackedDeadline) {
        _armExitFast(status.exitDeadline, exitFinal: false);
      }
      return;
    }

    // Geen deadline van de backend: als exitFinal nog niet komt, schat 8 s.
    if (_panelDeadline == null) {
      _panelDeadline = DateTime.now().add(const Duration(seconds: 8));
      _armExitFast(_panelDeadline, exitFinal: false);
    }
  }

  void _armExitFast(DateTime? deadline, {required bool exitFinal}) {
    _fastTimer?.cancel();
    _fastTimer = null;
    _trackedDeadline = deadline;

    if (exitFinal) {
      _setExitPhase('fast');
      return;
    }
    if (deadline == null) {
      _setExitPhase('slow');
      return;
    }

    final wait = deadline.difference(DateTime.now()) - _exitFastTail;
    if (wait <= Duration.zero) {
      _setExitPhase('fast');
      return;
    }
    _setExitPhase('slow');
    _fastTimer = Timer(wait, () => _setExitPhase('fast'));
  }

  void _setExitPhase(String phase) {
    if (_exitPhase == phase) return;
    _exitPhase = phase;
    if (phase == 'fast') {
      alarmDelayExitFast();
    } else {
      alarmDelayExitSlow();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SatelStatus>(satelStatusProvider, (_, __) => _sync());
    ref.listen<KnxAlarmStatus>(knxAlarmStatusProvider, (_, __) => _sync());
    return widget.child;
  }
}
