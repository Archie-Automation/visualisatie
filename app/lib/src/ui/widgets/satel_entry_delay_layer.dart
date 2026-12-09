/// Piept tijdens in-/uitloop zoals Satel-bediendelen (ook voor KNX-alarm),
/// en opent de alarmpagina bij inloop of alarm.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../alarm_panel_volume.dart';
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
  DateTime? _satelExitStarted;
  DateTime? _lastOpenAttempt;
  bool _openScheduled = false;
  /// Sticky mute for current exit cycle (incl. snelle laatste 10 s).
  bool _exitMuted = false;

  /// Satel: laatste 10 s uitloop = snelle korte piepen (cmd 0x10 / exitFinal).
  static const _exitFastTail = Duration(seconds: 10);
  /// Als het paneel geen exit_final stuurt: ga uit van 30 s uitloop → snel na 20 s.
  static const _assumedExit = Duration(seconds: 30);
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

  void _applyPanelVolume() {
    alarmDelaySetVolume(
      alarmPanelVolumeValue(ref.read(alarmPanelVolumeProvider)),
    );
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
    _applyPanelVolume();
    final satel = ref.read(satelStatusProvider);
    final knx = ref.read(knxAlarmStatusProvider);
    final knxOn = knx.enabled;
    final knxEntry = knxOn && knx.phase == 'entry';
    final knxExit = knxOn && knx.phase == 'exit';
    final knxAlarm = knxOn && knx.phase == 'alarm';
    final knxArmed = knxOn && knx.phase == 'armed';
    // KNX aanwezig: geen uitloop-piep (je blijft in huis).
    final knxQuietExit = knxExit && knx.mode == 'aanwezig';
    final satelEntry = satel.isEntryDelay;
    final satelAlarm =
        satel.isAlarm || satel.isFireAlarm;
    final needPanel = knxEntry || knxAlarm || satelEntry || satelAlarm;
    final worst = knxOn ? SatelPartitionState.disarmed : satel.worstState;
    final cfgParts =
        ref.read(satelServiceConfigProvider).value?.partitions ??
            ref.read(satelMainConfigProvider).value?.partitions ??
            const <SatelPartitionConfig>[];
    final lastArms = ref.read(satelLastArmModeProvider);
    final satelQuietExit = !knxOn &&
        satelStatusQuietExit(
          satel,
          cfgParts,
          lastArms: lastArms,
        );
    // exitFinal in de key: wissel slow→fast zonder fase-verandering te missen.
    // quiet mee in key zodat omschakelen piep ↔ stil opnieuw sync’t.
    final key = knxOn
        ? 'knx:${knx.phase}:${knx.mode ?? ''}:${knxQuietExit ? 'q' : 'n'}'
        : 'satel:${worst.name}:${satel.exitFinal}:${satelQuietExit ? 'q' : 'n'}';

    if (needPanel) {
      _ensureAlarmPageOpen();
    }

    if (key != _lastKey) {
      final prev = _lastKey;
      final prevPhase = prev == null
          ? null
          : (prev.startsWith('satel:exitDelay')
              ? 'exit'
              : prev.startsWith('satel:')
                  ? prev.split(':').skip(1).first
                  : prev.startsWith('knx:')
                      ? prev.split(':').skip(1).first
                      : prev);
      final sameExit = prev != null &&
          ((prev.startsWith('satel:exitDelay') &&
                  key.startsWith('satel:exitDelay')) ||
              (prev.startsWith('knx:exit') && key.startsWith('knx:exit')));
      _lastKey = key;

      if (!sameExit) {
        _fastTimer?.cancel();
        _fastTimer = null;
        _postAckTimer?.cancel();
        _postAckTimer = null;
        _trackedDeadline = null;
        if (!key.startsWith('satel:exitDelay') && !knxExit) {
          _satelExitStarted = null;
        }
        _exitPhase = null;
        alarmDelayStop();
      }

      if (knxEntry ||
          knxAlarm ||
          worst == SatelPartitionState.entryDelay ||
          worst == SatelPartitionState.alarm ||
          worst == SatelPartitionState.fireAlarm) {
        // Inloop + actief alarm/brand:zelfde urgente looping piep.
        alarmDelayEntry();
      } else if (knxExit) {
        if (knxQuietExit || _exitMuted) {
          _exitMuted = true;
          _clearExitSound();
        } else if (!sameExit) {
          _beginExit(
            expectedKey: key,
            deadline: _deadline(knx.deadlineMs),
            exitFinal: _deadlineInFinal(_deadline(knx.deadlineMs)),
          );
        }
      } else if (worst == SatelPartitionState.exitDelay) {
        if (satelQuietExit || _exitMuted) {
          // Aanwezig/Nacht-knop: stil — paneel telt nog wel uit.
          // Cancel arm-ack timer: die start anders alsnog slow/fast piep.
          _exitMuted = true;
          _clearExitSound();
        } else if (sameExit) {
          // Alleen exitFinal gewisseld → sync cadence.
          _syncSatelExitCountdown(satel);
        } else {
          _satelExitStarted = DateTime.now();
          _beginExit(
            expectedKey: key,
            deadline: satel.exitDeadline,
            exitFinal: satel.exitFinal,
          );
        }
      } else if (prev != null && _disarmed(prevPhase ?? prev, key)) {
        alarmDelayTriple();
      } else if (prev != null &&
          _armedAfterExit(prevPhase ?? prev, key)) {
        // Na stille aanwezig/nacht-uitloop: geen "armed"-piep.
        final prevQuiet = prev.endsWith(':q');
        if (!prevQuiet) alarmDelayArmed();
      } else if (prev != null &&
          _armedInstant(prevPhase ?? prev, key, knxArmed, worst)) {
        // Instant armed zonder uitloop — stil als knop quiet was.
        final quietArm = satel.partitions.any((p) {
          if (!p.isArmed) return false;
          return lastArms[p.number]?.quietExit == true;
        });
        if (!quietArm) alarmDelayTriple();
      }
    }

    final inExit = (!knxOn && worst == SatelPartitionState.exitDelay) || knxExit;
    if (!inExit) {
      _exitMuted = false;
    }

    // Stille uitloop: sticky mute — ook als quiet-detectie even wegvalt bij
    // exitFinal / snelle fase, mag _fastTimer niet alsnog piepen.
    if (satelQuietExit || knxQuietExit || (_exitMuted && inExit)) {
      _exitMuted = true;
      _clearExitSound();
      return;
    }

    // Niet tijdens de 3 korte arm-piepen de uitloop-loop al starten.
    if (_postAckTimer != null) return;

    if (!knxOn && worst == SatelPartitionState.exitDelay) {
      _syncSatelExitCountdown(satel);
    } else if (knxExit) {
      final deadline = _deadline(knx.deadlineMs);
      if (deadline != _trackedDeadline || _deadlineInFinal(deadline)) {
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
    final left = deadline.difference(DateTime.now());
    return !left.isNegative && left <= _exitFastTail;
  }

  bool _disarmed(String prev, String key) {
    final knxOff = key == 'knx:off' &&
        prev.startsWith('knx:') &&
        prev != 'knx:off';
    final satelOff = key.startsWith('satel:disarmed') &&
        (prev == 'exit' ||
            prev == 'armed' ||
            prev == 'entryDelay' ||
            prev == 'alarm' ||
            prev == 'fireAlarm' ||
            prev.startsWith('satel:exitDelay') ||
            prev.startsWith('satel:armed') ||
            prev.startsWith('satel:entryDelay') ||
            prev.startsWith('satel:alarm') ||
            prev.startsWith('satel:fireAlarm'));
    return knxOff || satelOff;
  }

  bool _armedAfterExit(String prev, String key) {
    return (prev == 'knx:exit' && key == 'knx:armed') ||
        ((prev == 'exit' || prev.startsWith('satel:exitDelay')) &&
            key.startsWith('satel:armed'));
  }

  bool _armedInstant(
    String prev,
    String key,
    bool knxArmed,
    SatelPartitionState worst,
  ) {
    final knx = knxArmed && prev == 'knx:off' && key == 'knx:armed';
    final satel = worst == SatelPartitionState.armed &&
        (prev == 'disarmed' || prev.startsWith('satel:disarmed')) &&
        key.startsWith('satel:armed');
    return knx || satel;
  }

  void _clearExitSound() {
    _postAckTimer?.cancel();
    _postAckTimer = null;
    _fastTimer?.cancel();
    _fastTimer = null;
    _exitPhase = null;
    alarmDelayStop();
  }

  /// Satel: bij starten inschakelen eerst 3 korte piepen, daarna uitloop-loop.
  void _beginExit({
    required String expectedKey,
    required DateTime? deadline,
    required bool exitFinal,
  }) {
    if (_exitMuted) {
      _clearExitSound();
      return;
    }
    alarmDelayTriple();
    _postAckTimer?.cancel();
    final exitPrefix = expectedKey.startsWith('satel:exitDelay')
        ? 'satel:exitDelay'
        : expectedKey.startsWith('knx:exit')
            ? 'knx:exit'
            : expectedKey;
    _postAckTimer = Timer(_afterArmAck, () {
      // Prefix: exitFinal in de key mag wisselen tijdens de 3 piepen.
      if (!mounted || _exitMuted) return;
      final now = _lastKey;
      if (now == null || !now.startsWith(exitPrefix)) return;
      // Quiet wisselde tijdens de 3 piepen → geen uitloop-loop.
      if (now.endsWith(':q')) return;
      final live = ref.read(satelStatusProvider);
      final knx = ref.read(knxAlarmStatusProvider);
      final liveFinal = exitPrefix.startsWith('satel:')
          ? live.exitFinal
          : _deadlineInFinal(_deadline(knx.deadlineMs));
      _startExit(
        deadline: deadline,
        exitFinal: exitFinal || liveFinal || _deadlineInFinal(deadline),
      );
    });
  }

  void _startExit({required DateTime? deadline, required bool exitFinal}) {
    if (_exitMuted) {
      _clearExitSound();
      return;
    }
    if (exitFinal) {
      _setExitPhase('fast');
      return;
    }
    _setExitPhase('slow');
    if (deadline != null) {
      _armExitFast(deadline, exitFinal: false);
    }
  }

  /// Live Integra: bij voorkeur paneel `exit_final` (cmd 0x10).
  /// Fallback: 30 s-uitloop aannemen → laatste 10 s snel (sommige panels
  /// sturen 0x10 niet betrouwbaar).
  void _syncSatelExitCountdown(SatelStatus status) {
    if (_exitMuted) {
      _clearExitSound();
      return;
    }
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

    _satelExitStarted ??= DateTime.now();
    final elapsed = DateTime.now().difference(_satelExitStarted!);
    final untilFast = _assumedExit - _exitFastTail;
    if (elapsed >= untilFast) {
      _setExitPhase('fast');
      return;
    }
    _setExitPhase('slow');
    _fastTimer?.cancel();
    _fastTimer = Timer(untilFast - elapsed, () {
      if (!mounted || _exitMuted) return;
      _setExitPhase('fast');
    });
  }

  void _armExitFast(DateTime? deadline, {required bool exitFinal}) {
    if (_exitMuted) {
      _clearExitSound();
      return;
    }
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
    _fastTimer = Timer(wait, () {
      if (!mounted || _exitMuted) return;
      _setExitPhase('fast');
    });
  }

  void _setExitPhase(String phase) {
    if (_exitMuted) return;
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
    // Quiet-flag van de net ingedrukte knop — opnieuw sync’en vóór/na status.
    ref.listen<Map<int, SatelLastArm>>(
      satelLastArmModeProvider,
      (_, __) => _sync(),
    );
    ref.listen<AsyncValue<double>>(alarmPanelVolumeProvider, (_, __) {
      _applyPanelVolume();
    });
    return widget.child;
  }
}
