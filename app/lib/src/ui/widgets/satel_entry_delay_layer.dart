/// Piept tijdens in-/uitloop zoals Satel-bediendelen (ook voor KNX-alarm),
/// en opent de alarmpagina bij inloop of alarm.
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
  Timer? _postAckTimer;
  String? _lastKey;
  String? _exitPhase; // 'slow' | 'fast'
  DateTime? _trackedDeadline;
  DateTime? _panelDeadline;
  DateTime? _lastOpenAttempt;
  bool _openScheduled = false;

  /// Satel: laatste 10 s uitloop = snelle korte piepen.
  static const _exitFastTail = Duration(seconds: 10);
  /// Na 3 korte piepen (arm-start) even wachten voor de uitloop-loop.
  static const _afterArmAck = Duration(milliseconds: 520);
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
    _postAckTimer?.cancel();
    alarmDelayStop();
    super.dispose();
  }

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
    final knxArmed = knxOn && knx.phase == 'armed';
    final satelEntry = satel.isEntryDelay;
    final needPanel = knxEntry || knxAlarm || satelEntry;
    final worst = knxOn ? SatelPartitionState.disarmed : satel.worstState;
    final key = knxOn ? 'knx:${knx.phase}' : 'satel:${worst.name}';

    if (needPanel) {
      _ensureAlarmPageOpen();
    }

    if (key != _lastKey) {
      final prev = _lastKey;
      _lastKey = key;

      _fastTimer?.cancel();
      _fastTimer = null;
      _postAckTimer?.cancel();
      _postAckTimer = null;
      _trackedDeadline = null;
      _panelDeadline = null;
      _exitPhase = null;
      alarmDelayStop();

      // Zelfde Satel-cadans voor KNX én Integra.
      if (knxEntry || worst == SatelPartitionState.entryDelay) {
        alarmDelayEntry();
      } else if (knxExit) {
        _beginExit(
          expectedKey: key,
          deadline: _deadline(knx.deadlineMs),
          exitFinal: _deadlineInFinal(_deadline(knx.deadlineMs)),
        );
      } else if (worst == SatelPartitionState.exitDelay) {
        _beginExit(
          expectedKey: key,
          deadline: satel.exitDeadline,
          exitFinal: satel.exitFinal,
        );
      } else if (prev != null && _disarmed(prev, key)) {
        // Uitschakelen / alarm wissen: 3 korte piepen.
        alarmDelayTriple();
      } else if (prev != null && _armedAfterExit(prev, key)) {
        // Einde uitloop: 1 lange piep.
        alarmDelayArmed();
      } else if (prev != null && _armedInstant(prev, key, knxArmed, worst)) {
        // Direct inschakelen (geen uitloop): 3 korte piepen.
        alarmDelayTriple();
      }
    }

    // Niet tijdens de 3 korte arm-piepen de uitloop-loop al starten.
    if (_postAckTimer != null) {
      return;
    }
    if (!knxOn && worst == SatelPartitionState.exitDelay) {
      _syncSatelExitCountdown(satel);
    } else if (knxExit) {
      final deadline = _deadline(knx.deadlineMs);
      if (deadline != _trackedDeadline) {
        _armExitFast(
          deadline,
          exitFinal: _deadlineInFinal(deadline),
        );
      }
    }
  }

  DateTime? _deadline(int? ms) =>
      ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);

  bool _deadlineInFinal(DateTime? deadline) {
    if (deadline == null) return false;
    return !deadline.difference(DateTime.now()).isNegative &&
        deadline.difference(DateTime.now()) <= _exitFastTail;
  }

  bool _disarmed(String prev, String key) {
    final knxOff = key == 'knx:off' &&
        prev.startsWith('knx:') &&
        prev != 'knx:off';
    final satelOff = key == 'satel:disarmed' &&
        prev.startsWith('satel:') &&
        prev != 'satel:disarmed';
    return knxOff || satelOff;
  }

  bool _armedAfterExit(String prev, String key) {
    return (prev == 'knx:exit' && key == 'knx:armed') ||
        (prev == 'satel:exitDelay' && key == 'satel:armed');
  }

  bool _armedInstant(
    String prev,
    String key,
    bool knxArmed,
    SatelPartitionState worst,
  ) {
    final knx = knxArmed && prev == 'knx:off' && key == 'knx:armed';
    final satel = worst == SatelPartitionState.armed &&
        prev == 'satel:disarmed' &&
        key == 'satel:armed';
    return knx || satel;
  }

  /// Satel: bij starten inschakelen eerst 3 korte piepen, daarna uitloop-loop.
  void _beginExit({
    required String expectedKey,
    required DateTime? deadline,
    required bool exitFinal,
  }) {
    alarmDelayTriple();
    _postAckTimer?.cancel();
    _postAckTimer = Timer(_afterArmAck, () {
      if (!mounted || _lastKey != expectedKey) return;
      _startExit(
        deadline: deadline,
        exitFinal: exitFinal || _deadlineInFinal(deadline),
      );
    });
  }

  void _startExit({required DateTime? deadline, required bool exitFinal}) {
    if (exitFinal) {
      _setExitPhase('fast');
      return;
    }
    _setExitPhase('slow');
    _armExitFast(deadline, exitFinal: false);
  }

  void _syncSatelExitCountdown(SatelStatus status) {
    if (status.worstState != SatelPartitionState.exitDelay) return;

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
