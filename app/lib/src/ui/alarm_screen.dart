/// Dedicated alarm page: partition status, Arm/Disarm buttons, and zones.
///
/// User types a code on the keypad; arm/disarm/force/clear send that PIN
/// (server-stored PIN is only a backend fallback).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import '../l10n_ext.dart';
import '../tr.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api.dart';
import '../demo/demo_session.dart';
import '../knx_alarm.dart';
import '../knx_alarm_api.dart';
import '../pending_door_action.dart';
import '../satel_api.dart';
import '../theme.dart';
import 'app_nav.dart';
import 'responsive.dart';
import 'widgets/alarm_delay_sound.dart';
import 'widgets/alarm_keypad.dart';
import 'widgets/back_pill.dart';
import 'widgets/function_screen_header.dart';
import 'widgets/luxe_backdrop.dart';

class AlarmScreen extends ConsumerStatefulWidget {
  const AlarmScreen({super.key, this.buildingId});

  /// Actief gebouw (query); null = geen filter / heel huis.
  final String? buildingId;

  @override
  ConsumerState<AlarmScreen> createState() => _AlarmScreenState();
}

class _AlarmScreenState extends ConsumerState<AlarmScreen> {
  @override
  void dispose() {
    // Weg zonder uitschakelen → pending deur nooit later alsnog uitvoeren.
    ref.read(pendingDoorActionProvider.notifier).clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LuxeBackdrop(
        child: _AlarmChooser(buildingId: widget.buildingId),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Body
// ---------------------------------------------------------------------------

class _AlarmChooser extends ConsumerStatefulWidget {
  const _AlarmChooser({this.buildingId});
  final String? buildingId;

  @override
  ConsumerState<_AlarmChooser> createState() => _AlarmChooserState();
}

class _AlarmChooserState extends ConsumerState<_AlarmChooser> {
  @override
  void initState() {
    super.initState();
    Future<void>(() async {
      final raw = await fetchKnxAlarm(ref.read(authProvider).token);
      if (!mounted || raw == null) return;
      ref.read(knxAlarmStatusProvider.notifier).apply(raw);
    });
  }

  @override
  Widget build(BuildContext context) {
    final knx = ref.watch(knxAlarmStatusProvider);
    if (knx.enabled) return const _KnxAlarmPage();
    return _AlarmBody(buildingId: widget.buildingId);
  }
}

class _KnxAlarmPage extends ConsumerStatefulWidget {
  const _KnxAlarmPage();

  @override
  ConsumerState<_KnxAlarmPage> createState() => _KnxAlarmPageState();
}

class _KnxAlarmPageState extends ConsumerState<_KnxAlarmPage> {
  String _pin = '';
  bool _busy = false;
  String? _feedback;
  Timer? _tick;
  String? _greeting;
  Timer? _greetTimer;
  DateTime? _lockUntil;
  int _failStreak = 0;

  static const _minPin = 4;
  static const _maxPin = 8;
  static const _greetFor = Duration(seconds: 6);
  static const _lockAfterFails = 5;
  static const _lockFor = Duration(seconds: 60);

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _greetTimer?.cancel();
    super.dispose();
  }

  void _greet(String? name) {
    _greetTimer?.cancel();
    final hello = alarmGreeting(DateTime.now());
    final who = name?.trim() ?? '';
    setState(() => _greeting = who.isEmpty ? hello : '$hello, $who');
    _greetTimer = Timer(_greetFor, () {
      if (mounted) setState(() => _greeting = null);
    });
  }

  int? _secondsLeft(int? deadlineMs) {
    if (deadlineMs == null) return null;
    final left = ((deadlineMs - DateTime.now().millisecondsSinceEpoch) / 1000)
        .ceil();
    return left < 0 ? 0 : left;
  }

  bool get _locked {
    final until = _lockUntil;
    return until != null && until.isAfter(DateTime.now());
  }

  Future<({bool ok, String? message, Map<String, dynamic>? status})?> _run(
    Future<({bool ok, String? message, Map<String, dynamic>? status})> call,
  ) async {
    if (_locked) {
      setState(() => _feedback = 'Te veel foute codes. Wacht even.');
      return null;
    }
    setState(() {
      _busy = true;
      _feedback = null;
    });
    final result = await call;
    if (!mounted) return null;
    if (result.status != null) {
      ref.read(knxAlarmStatusProvider.notifier).apply(result.status!);
    }
    setState(() {
      _busy = false;
      _pin = '';
      if (result.ok) {
        _failStreak = 0;
        _lockUntil = null;
        _feedback = null;
      } else {
        final msg = result.message ?? 'Mislukt.';
        final looksBadPin = msg.toLowerCase().contains('code') ||
            msg.toLowerCase().contains('pin');
        if (looksBadPin) {
          _failStreak += 1;
          if (_failStreak >= _lockAfterFails) {
            _failStreak = 0;
            _lockUntil = DateTime.now().add(_lockFor);
            _feedback = 'Te vaak een verkeerde code. Wacht een minuut.';
          } else {
            _feedback = msg;
          }
        } else {
          _feedback = msg;
        }
      }
    });
    if (result.ok) HapticFeedback.lightImpact();
    return result;
  }

  Future<void> _armKnx(String mode) async {
    if (_pin.length < _minPin || _busy || _locked) return;
    await _run(knxAlarmArm(mode, _pin, ref.read(authProvider).token));
  }

  Future<void> _disarmKnx() async {
    if (_pin.length < _minPin || _busy || _locked) return;
    final result =
        await _run(knxAlarmDisarm(_pin, ref.read(authProvider).token));
    if (result != null && result.ok && mounted) {
      _greet(result.status?['by'] as String?);
      await fulfillPendingDoorAfterDisarm(context, ref);
    }
  }

  Future<void> _bypass(SatelZone zone) async {
    if (_busy || _locked) return;
    if (_pin.length < _minPin) {
      setState(() => _feedback = 'Code nodig om te overbruggen.');
      return;
    }
    final id = zone.roomId;
    if (id == null || id.isEmpty) return;
    await _run(knxAlarmBypass(
      id: id,
      bypass: !zone.bypassed,
      pin: _pin,
      token: ref.read(authProvider).token,
    ));
  }

  Future<void> _bypassAll(List<SatelZone> zones) async {
    if (_busy || zones.isEmpty) return;
    final status = ref.read(knxAlarmStatusProvider);
    if (status.phase != 'off' && _pin.length < _minPin) {
      setState(() => _feedback =
          'Code nodig om te overbruggen terwijl het alarm aan staat.');
      return;
    }
    final pin = _pin;
    final token = ref.read(authProvider).token;
    for (final zone in zones) {
      final id = zone.roomId;
      if (id == null || id.isEmpty) continue;
      await _run(knxAlarmBypass(
        id: id,
        bypass: true,
        pin: pin,
        token: token,
      ));
      if (!mounted) return;
    }
  }

  SatelPartitionState _stateFor(String phase) => switch (phase) {
        'exit' => SatelPartitionState.exitDelay,
        'entry' => SatelPartitionState.entryDelay,
        'armed' => SatelPartitionState.armed,
        'alarm' => SatelPartitionState.alarm,
        _ => SatelPartitionState.disarmed,
      };

  String _statusTitle(KnxAlarmStatus status, int? left) {
    switch (status.phase) {
      case 'entry':
        return left != null ? 'Inlooptijd · ${left}s' : 'Inlooptijd';
      case 'exit':
        return left != null ? 'Uitlooptijd · ${left}s' : 'Uitlooptijd';
      case 'alarm':
        return 'Inbraak!';
      case 'armed':
        return switch (status.mode) {
          'aanwezig' => 'Ingeschakeld · Aanwezig',
          'afwezig' => 'Ingeschakeld · Afwezig',
          _ => 'Ingeschakeld',
        };
      default:
        if (!status.pinSet) return 'Nog geen code';
        return 'Uitgeschakeld';
    }
  }

  String _statusSubtitle(KnxAlarmStatus status) {
    if (status.phase == 'off' && _greeting != null) return _greeting!;
    return 'Alarm';
  }

  SatelStatus _zones(KnxAlarmStatus status) {
    final zones = <SatelZone>[
      for (var i = 0; i < status.sensors.length; i++)
        SatelZone(
          zoneNumber: i + 1,
          name: status.sensors[i].name.isEmpty
              ? status.sensors[i].ga
              : status.sensors[i].name,
          room: status.sensors[i].inloop ? 'Inloop' : '',
          roomId: status.sensors[i].id,
          deviceType: status.sensors[i].kind.isEmpty
              ? 'magneetcontact'
              : status.sensors[i].kind,
          violated: status.sensors[i].open && !status.sensors[i].bypassed,
          bypassed: status.sensors[i].bypassed,
        ),
    ];
    return SatelStatus(
      connected: true,
      partitions: const [],
      rooms: const [],
      allZones: zones,
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(knxAlarmStatusProvider);
    final left = _secondsLeft(status.deadlineMs);
    final partition = SatelPartitionInfo(
      number: 1,
      name: 'Alarm',
      state: _stateFor(status.phase),
    );
    final hp = context.hPad;
    final off = status.phase == 'off';
    final pendingDoor = ref.watch(pendingDoorActionProvider);
    return Column(
      children: [
        FunctionScreenHeader(
          onBack: () => appBack(context),
          title: context.l10n.alarmTitle,
          horizontalInset: hp,
        ),
        if (pendingDoor != null)
          _PendingDoorBanner(
            label: pendingDoor.label,
            pad: hp,
            onCancel: () =>
                ref.read(pendingDoorActionProvider.notifier).clear(),
          ),
        Expanded(
          child: SafeArea(
            top: false,
            bottom: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: hp),
              child: Column(
                children: [
                  const SizedBox(height: 20),
                  _StatusCard(
                    partition: partition,
                    title: _statusTitle(status, left),
                    subtitle: _statusSubtitle(status),
                  ),
                  const SizedBox(height: 28),
                  AlarmPinSection(
                    pin: _pin,
                    busy: _busy,
                    feedback: _feedback,
                    canConfirm: _pin.length >= _minPin,
                    onDigit: (d) {
                      if (_pin.length >= _maxPin) return;
                      setState(() {
                        _pin += d;
                        _feedback = null;
                      });
                    },
                    onBackspace: () {
                      if (_pin.isEmpty) return;
                      setState(() => _pin = _pin.substring(0, _pin.length - 1));
                    },
                    actions: off
                        ? [
                            AlarmConfirmAction(
                              label: context.l10n.alarmPresent,
                              onPressed: () => _armKnx('aanwezig'),
                            ),
                            AlarmConfirmAction(
                              label: context.l10n.alarmAway,
                              onPressed: () => _armKnx('afwezig'),
                            ),
                          ]
                        : [
                            AlarmConfirmAction(
                              label: context.l10n.alarmDisarm,
                              onPressed: _disarmKnx,
                            ),
                          ],
                  ),
                  const SizedBox(height: 20),
                  _ZoneDock(
                    status: _zones(status),
                    busy: _busy,
                    onToggleBypass: _bypass,
                    onBypassAll: _bypassAll,
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AlarmBody extends ConsumerStatefulWidget {
  const _AlarmBody({this.buildingId});
  final String? buildingId;

  @override
  ConsumerState<_AlarmBody> createState() => _AlarmBodyState();
}

class _ForceArmOffer {
  const _ForceArmOffer({
    required this.partition,
    required this.mode,
    required this.pin,
    required this.pending,
  });
  final SatelPartitionInfo partition;
  final SatelArmMode mode;
  final String pin;
  /// Partities die het paneel nog weigerde (open zones), inclusief gekoppelde.
  final List<int> pending;
}

class _AlarmBodyState extends ConsumerState<_AlarmBody> {
  String _pin = '';
  bool _busy = false;
  String? _feedback;
  /// Na 0x11: één keer «Toch inschakelen» tonen (zelfde mode + code).
  _ForceArmOffer? _forceOffer;
  /// Laatst gekozen inschakelmodus (per partitienummer).
  final Map<int, String> _lastArmModeName = {};
  late final PageController _pageCtrl;
  int _pageIndex = 0;

  static const int _minPinLen = 4;
  static const int _maxPinLen = 8;

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _digit(String d) {
    if (_pin.length >= _maxPinLen) return;
    setState(() {
      _pin += d;
      _feedback = null;
      _forceOffer = null;
    });
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _forceOffer = null;
    });
  }

  static bool _isForceArmableError(String? raw) {
    final lower = (raw ?? '').toLowerCase();
    // Exacte 0xEF 0x11-tekst uit satel/app.py — geen brede "storing"-match.
    return lower.contains('open zones') || lower.contains('open zone');
  }

  List<SatelPartitionConfig> _cfgPartitions() {
    final mainParts =
        ref.read(satelMainConfigProvider).value?.partitions ?? const [];
    final svcParts =
        ref.read(satelServiceConfigProvider).value?.partitions ?? const [];
    return mainParts.isNotEmpty ? mainParts : svcParts;
  }

  /// Installer-config + live state; gefilterd op gebouw (actieve alarmen blijven).
  /// Verborgen partities krijgen geen eigen pagina; hun status zit in de
  /// gekoppelde hoofdpartitie.
  List<SatelPartitionInfo> _resolvedPartitions(SatelStatus status) {
    final liveByNum = {for (final p in status.partitions) p.number: p};
    final svcParts =
        ref.read(satelServiceConfigProvider).value?.partitions ?? const [];
    final cfg = _cfgPartitions();
    final house = ref.read(configProvider).value;
    final scope = house?.scopedBuildingId(widget.buildingId);

    if (cfg.isEmpty) return List.of(status.partitions);

    final svcByNum = {for (final p in svcParts) p.number: p};
    final cfgByNum = {for (final c in cfg) c.number: c};
    final seen = <int>{};
    final out = <SatelPartitionInfo>[];
    for (final c in cfg) {
      if (satelPartitionFollows(c, cfgByNum) != null) {
        seen.add(c.number);
        continue;
      }
      final group = satelControlGroup(cfg, c.number);
      seen.addAll(group);
      final members = <SatelPartitionInfo>[
        for (final n in group)
          liveByNum[n] ??
              SatelPartitionInfo(
                number: n,
                name: cfgByNum[n]?.name ?? c.name,
                state: SatelPartitionState.disarmed,
              ),
      ];
      final urgent = members.any(
        (p) =>
            p.isEntryDelay || p.isExitDelay || p.isAlarm || p.isFireAlarm,
      );
      if (!urgent && !satelPartitionVisibleInBuilding(c, scope)) {
        continue;
      }
      final live = liveByNum[c.number];
      final name = satelSanitizedPartitionName(
        c.name,
        c.number,
        fallback: svcByNum[c.number]?.name ?? live?.name,
      );
      final main = live != null
          ? SatelPartitionInfo(
              number: live.number,
              name: name,
              state: live.state,
              exitFinal: live.exitFinal,
              armedMode: live.armedMode,
            )
          : SatelPartitionInfo(
              number: c.number,
              name: name,
              state: SatelPartitionState.disarmed,
            );
      out.add(satelFoldPartitionState(main, members));
    }
    // Geen "ghost" partities van de centrale die niet in de installer-config
    // staan — behalve bij lopend alarm/vertraging.
    for (final p in status.partitions) {
      if (!seen.add(p.number)) continue;
      final urgent = p.isEntryDelay ||
          p.isExitDelay ||
          p.isAlarm ||
          p.isFireAlarm;
      if (!urgent) continue;
      final c = cfgByNum[p.number];
      if (c != null && !satelPartitionVisibleInBuilding(c, scope)) {
        continue;
      }
      out.add(p);
    }
    return out;
  }

  List<SatelArmMode> _armModesFor(int number) {
    final svc = ref.read(satelServiceConfigProvider).value;
    if (svc != null) {
      for (final p in svc.partitions) {
        if (p.number == number && p.armModes.isNotEmpty) return p.armModes;
      }
    }
    final main = ref.read(satelMainConfigProvider).value;
    if (main != null) {
      for (final p in main.partitions) {
        if (p.number == number && p.armModes.isNotEmpty) return p.armModes;
      }
    }
    return kDefaultSatelArmModes;
  }

  Future<void> _armMode(
    SatelArmMode mode,
    SatelPartitionInfo partition,
  ) async {
    if (_pin.length < _minPinLen) return;
    if (!(partition.isDisarmed || partition.isExitDelay)) {
      setState(() => _feedback = 'Dit blok is al ingeschakeld.');
      return;
    }
    final pin = _pin;
    final token = ref.read(authProvider).token;
    final group = satelControlGroup(_cfgPartitions(), partition.number);
    final live = {
      for (final p in ref.read(satelStatusProvider).partitions) p.number: p,
    };
    setState(() {
      _lastArmModeName[partition.number] = mode.name;
      _forceOffer = null;
      _busy = true;
      _feedback = null;
    });
    // Remember button quiet flag before HTTP so web/iPhone/Android mute
    // as soon as exit delay starts — no wait for armed_mode / config merge.
    for (final n in group) {
      ref.read(satelLastArmModeProvider.notifier).setArm(
            n,
            mode: mode.mode,
            quietExit: mode.quietExit,
          );
    }
    if (mode.quietExit) alarmDelayStop();
    final pendingForce = <int>[];
    String? hardError;
    for (final n in group) {
      final st = live[n];
      if (st != null && !(st.isDisarmed || st.isExitDelay)) continue;
      final result = await satelArm(
        n,
        mode: mode.mode,
        pin: pin,
        token: token,
      );
      if (!mounted) return;
      if (result.ok) continue;
      if (_isForceArmableError(result.error)) {
        pendingForce.add(n);
        continue;
      }
      hardError = result.error;
      break;
    }
    if (!mounted) return;
    if (hardError == null && pendingForce.isEmpty) {
      setState(() {
        _busy = false;
        _pin = '';
        _feedback = null;
        _forceOffer = null;
      });
      HapticFeedback.lightImpact();
      unawaited(ref.read(satelStatusProvider.notifier).refresh());
      return;
    }
    for (final n in group) {
      if (pendingForce.contains(n) || hardError != null) {
        ref.read(satelLastArmModeProvider.notifier).clear(n);
      }
    }
    if (hardError == null && pendingForce.isNotEmpty) {
      // Code bewaren — gebruiker kan meteen «Toch inschakelen» kiezen.
      setState(() {
        _busy = false;
        _forceOffer = _ForceArmOffer(
          partition: partition,
          mode: mode,
          pin: pin,
          pending: pendingForce,
        );
        _feedback =
            'Open zones of storing. Los het op, of kies Toch inschakelen.';
      });
      HapticFeedback.heavyImpact();
      unawaited(ref.read(satelStatusProvider.notifier).refresh());
      return;
    }
    setState(() {
      _busy = false;
      _pin = '';
      _forceOffer = null;
      _feedback = _friendlySatelError(hardError);
    });
    HapticFeedback.heavyImpact();
    unawaited(ref.read(satelStatusProvider.notifier).refresh());
  }

  Future<void> _forceArmOffer() async {
    final offer = _forceOffer;
    if (offer == null || _busy) return;
    final token = ref.read(authProvider).token;
    setState(() {
      _lastArmModeName[offer.partition.number] = offer.mode.name;
      _busy = true;
      _feedback = null;
    });
    for (final n in offer.pending) {
      ref.read(satelLastArmModeProvider.notifier).setArm(
            n,
            mode: offer.mode.mode,
            quietExit: offer.mode.quietExit,
          );
    }
    if (offer.mode.quietExit) alarmDelayStop();
    final ok = await _runAction(
      () async {
        for (final n in offer.pending) {
          final result = await satelForceArm(
            n,
            mode: offer.mode.mode,
            pin: offer.pin,
            token: token,
          );
          if (!result.ok) return result;
        }
        return (ok: true, error: null);
      },
      clearForceOffer: true,
    );
    if (!ok) {
      for (final n in offer.pending) {
        ref.read(satelLastArmModeProvider.notifier).clear(n);
      }
      return;
    }
    if (mounted) {
      unawaited(ref.read(satelStatusProvider.notifier).refresh());
    }
  }

  Future<void> _disarmPartition(SatelPartitionInfo partition) async {
    if (_pin.length < _minPinLen) return;
    if (partition.isDisarmed) {
      setState(() => _feedback = 'Dit blok is al uitgeschakeld.');
      return;
    }
    final pin = _pin;
    final token = ref.read(authProvider).token;
    final group = satelControlGroup(_cfgPartitions(), partition.number);
    final ok = await _runAction(() async {
      for (final n in group) {
        // Ook al lijkt een gekoppelde partitie uit: uitschakelen moet de
        // hele groep raken, anders blijft een verborgen blok aan.
        final result = await satelDisarm(n, pin: pin, token: token);
        if (!result.ok) return result;
      }
      return (ok: true, error: null);
    });
    if (ok && mounted) {
      setState(() {
        for (final n in group) {
          _lastArmModeName.remove(n);
        }
      });
      for (final n in group) {
        ref.read(satelLastArmModeProvider.notifier).clear(n);
      }
      // Panel often already disarmed while HTTP was still waiting; don't keep
      // Exit_Delay audio until the next poll happens to clear state.
      alarmDelayStop();
      unawaited(ref.read(satelStatusProvider.notifier).refresh());
      await fulfillPendingDoorAfterDisarm(context, ref);
    }
  }

  Future<void> _clearAlarm(SatelPartitionInfo partition) async {
    if (_pin.length < _minPinLen) return;
    if (!(partition.isAlarm || partition.isFireAlarm)) return;
    final pin = _pin;
    final token = ref.read(authProvider).token;
    final group = satelControlGroup(_cfgPartitions(), partition.number);
    final live = {
      for (final p in ref.read(satelStatusProvider).partitions) p.number: p,
    };
    final ok = await _runAction(() async {
      var any = false;
      for (final n in group) {
        final st = live[n];
        if (st == null || !(st.isAlarm || st.isFireAlarm)) continue;
        any = true;
        final result = await satelClearAlarm(n, pin: pin, token: token);
        if (!result.ok) return result;
      }
      // Gevouwen status kan alarm tonen terwijl live nog niet binnen is.
      if (!any) {
        return satelClearAlarm(partition.number, pin: pin, token: token);
      }
      return (ok: true, error: null);
    });
    if (ok && mounted) {
      unawaited(ref.read(satelStatusProvider.notifier).refresh());
    }
  }

  String? _armModeLabel(SatelPartitionInfo p) {
    // Gekozen knop wint: paneel rapporteert soms kort mode 2 (Aanwezig)
    // vóór mode 3 (Nacht) tijdens/na uitloop.
    final last = ref.watch(satelLastArmModeProvider)[p.number];
    if (last != null && (p.isExitDelay || p.isArmed)) {
      final named = _lastArmModeName[p.number];
      if (named != null && named.isNotEmpty) return named;
      for (final m in _armModesFor(p.number)) {
        if (m.mode == last.mode) return m.name;
      }
      return satelArmModeDefaultName(last.mode);
    }
    final mode = p.armedMode;
    if (mode != null) {
      for (final m in _armModesFor(p.number)) {
        if (m.mode == mode) return m.name;
      }
      return satelArmModeDefaultName(mode);
    }
    return _lastArmModeName[p.number];
  }

  void _syncLastArmWithStatus(SatelStatus status) {
    final last = ref.read(satelLastArmModeProvider);
    if (last.isEmpty && _lastArmModeName.isEmpty) return;
    for (final p in status.partitions) {
      if (!p.isDisarmed) continue;
      if (_lastArmModeName.containsKey(p.number)) {
        _lastArmModeName.remove(p.number);
      }
      if (last.containsKey(p.number)) {
        ref.read(satelLastArmModeProvider.notifier).clear(p.number);
      }
    }
  }

  String _statusTitle(SatelPartitionInfo p) {
    final modeLabel = _armModeLabel(p);
    return switch (p.state) {
      SatelPartitionState.fireAlarm => 'Brand!',
      SatelPartitionState.alarm => 'Inbraak!',
      SatelPartitionState.entryDelay => 'Inlooptijd',
      SatelPartitionState.exitDelay =>
        modeLabel == null ? 'Uitlooptijd' : 'Uitlooptijd · $modeLabel',
      SatelPartitionState.armed =>
        modeLabel == null ? 'Ingeschakeld' : 'Ingeschakeld · $modeLabel',
      SatelPartitionState.disarmed => 'Uitgeschakeld',
    };
  }

  Future<bool> _runAction(
    Future<({bool ok, String? error})> Function() action, {
    bool clearForceOffer = true,
  }) async {
    setState(() {
      _busy = true;
      _feedback = null;
      if (clearForceOffer) _forceOffer = null;
    });
    final result = await action();
    if (!mounted) return false;
    setState(() {
      _busy = false;
      // Code legen (veiligheid); multi-partitie gebruikt lokale `pin` in caller.
      _pin = '';
      _feedback = result.ok ? null : _friendlySatelError(result.error);
      if (clearForceOffer) _forceOffer = null;
    });
    if (result.ok) {
      HapticFeedback.lightImpact();
    } else {
      HapticFeedback.heavyImpact();
    }
    return result.ok;
  }

  /// Serverteksten die niet kloppen bij intoetsen op het paneel.
  static String _friendlySatelError(String? raw) {
    final e = (raw ?? '').trim();
    if (e.isEmpty) return 'Actie mislukt.';
    final lower = e.toLowerCase();
    if (lower.contains('geen toegang')) {
      return e;
    }
    if (lower.contains('geen alarmcode beschikbaar') ||
        lower.contains('sla een code op')) {
      return e;
    }
    if (lower.contains('ongeldige code') ||
        lower.contains('verkeerde code') ||
        lower.contains('wrong code') ||
        lower.contains('user code not found')) {
      return 'Verkeerde code. Probeer opnieuw.';
    }
    if (lower.contains('ontbrekende code') ||
        lower.contains('code opgegeven') ||
        lower.contains('technische configuratie')) {
      return 'Verkeerde code. Probeer opnieuw.';
    }
    if (lower.contains('not connected') ||
        lower.contains('niet verbonden') ||
        lower.contains('502')) {
      return 'Geen verbinding met de alarmcentrale.';
    }
    return e;
  }

  Future<void> _toggleBypass(
    SatelZone zone, {
    required bool partitionDisarmed,
  }) {
    if (!partitionDisarmed) return Future.value();
    return _bypassZones(
      [zone],
      bypass: !zone.bypassed,
      partitionDisarmed: partitionDisarmed,
    );
  }

  Future<void> _bypassZones(
    List<SatelZone> zones, {
    required bool bypass,
    required bool partitionDisarmed,
  }) async {
    if (_busy || zones.isEmpty || !partitionDisarmed) return;
    final pin = _pin.isNotEmpty ? _pin : null;
    final token = ref.read(authProvider).token;
    setState(() {
      _busy = true;
      _feedback = null;
      _forceOffer = null;
    });
    final result = await satelBypass(
      zones.map((z) => z.zoneNumber).toList(),
      bypass: bypass,
      pin: pin,
      token: token,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _feedback = result.ok
          ? null
          : _friendlySatelError(
              result.error ??
                  (bypass ? 'Overbruggen mislukt.' : 'Herstellen mislukt.'),
            );
    });
    if (result.ok) HapticFeedback.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(satelStatusProvider);
    ref.watch(satelMainConfigProvider);
    ref.watch(satelServiceConfigProvider);
    // Keypad/uit-schakelen: sticky knoplabel opruimen.
    ref.listen<SatelStatus>(satelStatusProvider, (_, next) {
      _syncLastArmWithStatus(next);
    });
    final partitions = _resolvedPartitions(status);
    final hp = context.hPad;
    final pageCount = partitions.isEmpty ? 1 : partitions.length;
    if (_pageIndex >= pageCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _pageIndex = pageCount - 1);
        if (_pageCtrl.hasClients) {
          _pageCtrl.jumpToPage(_pageIndex);
        }
      });
    }
    final current = partitions.isEmpty
        ? const SatelPartitionInfo(
            number: 1,
            name: 'Alarm',
            state: SatelPartitionState.disarmed,
          )
        : partitions[_pageIndex.clamp(0, partitions.length - 1)];
    final modes = partitions.isEmpty
        ? kDefaultSatelArmModes
        : _armModesFor(current.number);
    final multi = partitions.length > 1;
    final demo = isDemoToken(ref.read(authProvider).token);

    final onPrev = multi && _pageIndex > 0
        ? () => _pageCtrl.previousPage(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
            )
        : null;
    final onNext = multi && _pageIndex < partitions.length - 1
        ? () => _pageCtrl.nextPage(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
            )
        : null;

    final pendingDoor = ref.watch(pendingDoorActionProvider);
    return Column(
      children: [
        FunctionScreenHeader(
          onBack: () => appBack(context),
          title: tr(context, current.name),
          subtitle: demo
              ? '${tr(context, 'Democode')} $kDemoPin'
              : null,
          // Zelfde breedte/start als het statusvenster eronder.
          horizontalInset: hp,
          titleBar: multi
              ? _PartitionTitleBar(
                  name: current.name,
                  onPrev: onPrev,
                  onNext: onNext,
                )
              : null,
        ),
        if (pendingDoor != null)
          _PendingDoorBanner(
            label: pendingDoor.label,
            pad: hp,
            onCancel: () =>
                ref.read(pendingDoorActionProvider.notifier).clear(),
          ),
        Expanded(
          child: SafeArea(
            top: false,
            bottom: false,
            child: PageView.builder(
              controller: _pageCtrl,
              itemCount: pageCount,
              onPageChanged: (i) {
                setState(() {
                  _pageIndex = i;
                  _feedback = null;
                });
              },
              itemBuilder: (context, i) {
                final p = partitions.isEmpty
                    ? current
                    : partitions[i];
                final pageModes =
                    partitions.isEmpty ? modes : _armModesFor(p.number);
                final pageCanArm = p.isDisarmed || p.isExitDelay;
                final pageCanDisarm = !p.isDisarmed;
                final pageCanEditBypass = p.isDisarmed;
                final pageCanClearAlarm = p.isAlarm || p.isFireAlarm;
                final forceForPage = _forceOffer != null &&
                    _forceOffer!.partition.number == p.number;
                return SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: hp),
                  child: Column(
                    children: [
                      const SizedBox(height: 12),
                      _StatusCard(
                        partition: p,
                        title: _statusTitle(p),
                        subtitle: p.name,
                      ),
                      const SizedBox(height: 28),
                      AlarmPinSection(
                        pin: _pin,
                        busy: _busy,
                        feedback: _feedback,
                        canConfirm: _pin.length >= _minPinLen || forceForPage,
                        onDigit: _digit,
                        onBackspace: _backspace,
                        actions: [
                          if (pageCanArm)
                            for (final m in pageModes)
                              AlarmConfirmAction(
                                label: satelArmModeNameIsFactory(m.name)
                                    ? tr(context, m.name)
                                    : m.name,
                                onPressed: () => _armMode(m, p),
                              ),
                          if (forceForPage)
                            AlarmConfirmAction(
                              label: context.l10n.alarmArmAnyway,
                              secondary: true,
                              onPressed: _forceArmOffer,
                            ),
                          if (pageCanDisarm)
                            AlarmConfirmAction(
                              label: context.l10n.alarmDisarm,
                              onPressed: () => _disarmPartition(p),
                            ),
                          if (pageCanClearAlarm)
                            AlarmConfirmAction(
                              label: context.l10n.alarmClear,
                              secondary: true,
                              onPressed: () => _clearAlarm(p),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      _ZoneDock(
                        key: ValueKey('satel-zones-${p.number}'),
                        status: status,
                        partitionNumber: p.number,
                        partitionNumbers:
                            satelControlGroup(_cfgPartitions(), p.number),
                        alarmActive: p.isAlarm || p.isFireAlarm,
                        revealOpenHidden: forceForPage,
                        busy: _busy,
                        canEditBypass: pageCanEditBypass,
                        onToggleBypass: (z) => _toggleBypass(
                          z,
                          partitionDisarmed: pageCanEditBypass,
                        ),
                        onBypassAll: (zones) => _bypassZones(
                          zones,
                          bypass: true,
                          partitionDisarmed: pageCanEditBypass,
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Zones that belong to [partitionNumber].
///
/// Unassigned zones (partition == null) are hidden when any zone already has
/// a partition — never show another block's sensors on this page.
List<SatelZone> satelZonesForPartition(List<SatelZone> all, int partitionNumber) {
  return satelZonesForPartitions(all, [partitionNumber]);
}

/// Zones of a visible partition plus the hidden partitions linked to it.
List<SatelZone> satelZonesForPartitions(
  List<SatelZone> all,
  Iterable<int> partitionNumbers,
) {
  final want = partitionNumbers.toSet();
  return [
    for (final z in all)
      if (z.partition != null && want.contains(z.partition)) z,
  ];
}

/// True when the panel dump has not yet stored zone→partition links.
bool satelZonesNeedPartitionLink(List<SatelZone> all) =>
    all.isNotEmpty && all.every((z) => z.partition == null);

/// One rounded bar: prev · partition name · next.
class _PartitionTitleBar extends StatelessWidget {
  const _PartitionTitleBar({
    required this.name,
    this.onPrev,
    this.onNext,
  });

  final String name;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  static const double _height = 40;
  static const double _radius = 12;

  @override
  Widget build(BuildContext context) {
    final isPhone = context.isPhone;
    final titleFont = isPhone ? 16.0 : 18.0;
    final fill = LuxeChipChrome.tileFill(context, pressed: false);
    final rim = LuxeChipChrome.border(context, pressed: false);

    return Align(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: isPhone ? 168 : 200,
          maxWidth: isPhone ? 260 : 340,
        ),
        child: LuxeRimBox(
          height: _height,
          radius: _radius,
          rimWidth: 1.25,
          rimColor: rim,
          fillColor: fill,
          shadows: const [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
          child: Row(
            children: [
              _PartitionBarChevron(
                icon: Icons.arrow_back_ios_new_rounded,
                onPressed: onPrev,
                tooltip: context.l10n.alarmPrevPartition,
              ),
              Expanded(
                child: Text(
                  tr(context, name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: titleFont,
                    fontWeight: FontWeight.w700,
                    color: LuxeColors.ink,
                    height: 1.2,
                  ),
                ),
              ),
              _PartitionBarChevron(
                icon: Icons.arrow_forward_ios_rounded,
                onPressed: onNext,
                tooltip: context.l10n.alarmNextPartition,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PartitionBarChevron extends StatelessWidget {
  const _PartitionBarChevron({
    required this.icon,
    required this.tooltip,
    this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final color = enabled
        ? LuxeColors.ink
        : LuxeColors.inkSoft.withValues(alpha: 0.35);
    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(
            child: Icon(icon, size: 16, color: color),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pending deur na uitschakelen
// ---------------------------------------------------------------------------

class _PendingDoorBanner extends StatelessWidget {
  const _PendingDoorBanner({
    required this.label,
    required this.pad,
    required this.onCancel,
  });

  final String label;
  final double pad;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 8, pad, 0),
      child: Material(
        color: LuxeColors.brass.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.sensor_door_outlined, color: LuxeColors.brass),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr(context, 'Schakel het alarm uit om {name} te openen.')
                      .replaceAll('{name}', tr(context, label)),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              TextButton(
                onPressed: onCancel,
                child: Text(context.l10n.actionCancel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Status card (één venster bovenin)
// ---------------------------------------------------------------------------

/// Begroeting op het display na uitschakelen.
String alarmGreeting(DateTime now) {
  final h = now.hour;
  if (h < 6) return 'Goedenacht';
  if (h < 12) return 'Goedemorgen';
  if (h < 18) return 'Goedemiddag';
  return 'Goedenavond';
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.partition,
    required this.title,
    required this.subtitle,
  });

  final SatelPartitionInfo partition;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cfg = _stateConfig(partition.state, dark: dark);
    // Zelfde chrome als sticky header / systeemtegels.
    final fill = LuxeChipChrome.tileFill(context, pressed: false);
    final rim = LuxeChipChrome.border(context, pressed: false);
    final discFill = Color.alphaBlend(
      cfg.color.withValues(alpha: dark ? 0.28 : 0.14),
      fill,
    );
    final discRim = LuxeBorders.solid(
      cfg.color.withValues(alpha: dark ? 0.75 : 0.50),
    );
    final phone = context.isPhone;
    // Telefoon: icoon op dezelfde kolom als de terugknop, tekst op het midden van de kaart.
    final iconBox = phone ? HeaderIconButton.size : 52.0;
    final iconGlyph = phone ? 22.0 : 26.0;
    final pad = phone
        ? const EdgeInsets.fromLTRB(12, 16, 12, 16)
        : const EdgeInsets.fromLTRB(18, 20, 22, 20);

    final icon = Container(
      width: iconBox,
      height: iconBox,
      decoration: BoxDecoration(
        color: discFill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: discRim),
      ),
      child: Icon(cfg.icon, color: cfg.color, size: iconGlyph),
    );

    final labels = AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      layoutBuilder: (current, previous) => Stack(
        alignment: phone ? Alignment.center : Alignment.centerLeft,
        children: [...previous, if (current != null) current],
      ),
      child: Column(
        key: ValueKey('$title|$subtitle'),
        crossAxisAlignment:
            phone ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, title),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: phone ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: LuxeColors.ink,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            tr(context, subtitle),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: phone ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontSize: 12,
              color: LuxeColors.inkSoft,
            ),
          ),
        ],
      ),
    );

    final body = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!phone) ColoredBox(color: cfg.color, child: const SizedBox(width: 5)),
          Expanded(
            child: Padding(
              padding: pad,
              child: phone
                  ? ConstrainedBox(
                      constraints: BoxConstraints(minHeight: iconBox),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Padding(
                            // Zelfde ruimte links en rechts, zodat de tekst
                            // op het kaartmidden blijft en het icoon vrijhoudt.
                            padding: EdgeInsets.symmetric(horizontal: iconBox + 8),
                            child: labels,
                          ),
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            child: Center(child: icon),
                          ),
                        ],
                      ),
                    )
                  : Row(
                      children: [
                        icon,
                        const SizedBox(width: 16),
                        Expanded(child: labels),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );

    return LuxeRimBox(
      radius: 22,
      rimWidth: 1.25,
      fillColor: fill,
      rimColor: rim,
      shadows: LuxeShadows.chip(context),
      child: phone
          ? Stack(
              children: [
                body,
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: ColoredBox(
                    color: cfg.color,
                    child: const SizedBox(width: 5),
                  ),
                ),
              ],
            )
          : body,
    );
  }
}


// ---------------------------------------------------------------------------
// State helper
// ---------------------------------------------------------------------------

class _StateCfg {
  const _StateCfg(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;
}

_StateCfg _stateConfig(SatelPartitionState s, {required bool dark}) =>
    switch (s) {
      SatelPartitionState.disarmed => _StateCfg(
          'Uitgeschakeld',
          Icons.lock_open_outlined,
          dark ? const Color(0xFF8FCB9B) : const Color(0xFF2C5A40),
        ),
      SatelPartitionState.armed => _StateCfg(
          'Ingeschakeld',
          Icons.security_outlined,
          dark ? const Color(0xFFFF8A8A) : const Color(0xFF9B2E2E),
        ),
      SatelPartitionState.exitDelay => _StateCfg(
          'Uitlooptijd…',
          Icons.directions_run_rounded,
          dark ? const Color(0xFFFFB074) : const Color(0xFFB45A1F),
        ),
      SatelPartitionState.entryDelay => _StateCfg(
          'Inlooptijd!',
          Icons.warning_amber_rounded,
          dark ? const Color(0xFFFF8A8A) : const Color(0xFF9B2E2E),
        ),
      SatelPartitionState.alarm => _StateCfg(
          'Inbraak!',
          Icons.notifications_active_rounded,
          dark ? const Color(0xFFFF6B6B) : const Color(0xFFB71C1C),
        ),
      SatelPartitionState.fireAlarm => _StateCfg(
          'Brand!',
          Icons.local_fire_department_rounded,
          dark ? const Color(0xFFFF8A50) : const Color(0xFFC62828),
        ),
    };

// ---------------------------------------------------------------------------
// Zone dock — always at the bottom of the alarm panel
// ---------------------------------------------------------------------------

class _ZoneDock extends StatefulWidget {
  const _ZoneDock({
    super.key,
    required this.status,
    required this.busy,
    required this.onToggleBypass,
    required this.onBypassAll,
    this.partitionNumber,
    this.partitionNumbers,
    this.alarmActive = false,
    this.revealOpenHidden = false,
    this.canEditBypass = true,
  });

  final SatelStatus status;
  final int? partitionNumber;
  /// Hoofdpartitie plus gekoppelde verborgen partities. Null = [partitionNumber].
  final List<int>? partitionNumbers;
  final bool alarmActive;
  /// Open verborgen zones tonen als inschakelen daarop strandde.
  final bool revealOpenHidden;
  final bool busy;
  /// Satel: bypass/unbypass alleen bij uitgeschakelde partitie.
  final bool canEditBypass;
  final void Function(SatelZone zone) onToggleBypass;
  final void Function(List<SatelZone> zones) onBypassAll;

  @override
  State<_ZoneDock> createState() => _ZoneDockState();
}

class _ZoneDockState extends State<_ZoneDock> {
  bool _expanded = false;
  bool _showAll = false;

  static const _alert = Color(0xFFD64545);

  @override
  Widget build(BuildContext context) {
    final raw = widget.status.allZones;
    final all = [
      for (final z in raw)
        if (satelZoneShownOnAlarmDock(
          z,
          alarmActive: widget.alarmActive,
          revealOpenHidden: widget.revealOpenHidden,
        ))
          z,
    ];
    final needLink = widget.partitionNumber != null &&
        satelZonesNeedPartitionLink(raw);
    final group = widget.partitionNumbers ??
        (widget.partitionNumber == null
            ? const <int>[]
            : <int>[widget.partitionNumber!]);
    final zones = widget.partitionNumber == null
        ? all
        : (needLink
            ? const <SatelZone>[]
            : satelZonesForPartitions(all, group));
    final bypassed = zones.where((z) => z.bypassed).toList();
    // Bij armed: alleen overbrugde zones ter info. Bij alarm ook de
    // overtreding, anders blijft een verborgen zone onzichtbaar.
    final violated = (widget.canEditBypass || widget.alarmActive)
        ? zones.where((z) => z.violated && !z.bypassed).toList()
        : const <SatelZone>[];
    final hasIssue = violated.isNotEmpty || bypassed.isNotEmpty || needLink;
    final phone = context.isPhone;
    final maxH = MediaQuery.sizeOf(context).height * (phone ? 0.28 : 0.34);

    // Idle: nothing to report — no dock chrome.
    if (!hasIssue && !_expanded) {
      return const SizedBox.shrink();
    }

    // Zelfde breedte als AlarmPinSection — geen footer-balk.
    const panelMaxW = 320.0;

    return Align(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: panelMaxW),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _compactChip(violated, bypassed, needLink, zones),
            if (_expanded) ...[
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxH),
                child: ListView(
                  shrinkWrap: true,
                  physics: const ClampingScrollPhysics(),
                  padding: EdgeInsets.zero,
                  children: [
                    if (needLink)
                      const _EmptyZones(
                        label:
                            'Zones opnieuw Uitlezen + Opslaan nodig '
                            '(partitie-koppeling ontbreekt)',
                      )
                    else ...[
                      if (widget.canEditBypass && violated.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _BypassAllButton(
                            enabled: !widget.busy,
                            onTap: () => widget.onBypassAll(violated),
                          ),
                        ),
                      if (violated.isNotEmpty) ...[
                        _SectionLabel(
                          'In overtreding',
                          count: violated.length,
                          color: _alert,
                        ),
                        const SizedBox(height: 6),
                        for (final z in violated) ...[
                          _ZoneRow(
                            zone: z,
                            busy: widget.busy,
                            showBypassAction: widget.canEditBypass,
                            onToggleBypass: widget.onToggleBypass,
                          ),
                          const SizedBox(height: 6),
                        ],
                      ],
                      if (bypassed.isNotEmpty) ...[
                        if (violated.isNotEmpty) const SizedBox(height: 8),
                        _SectionLabel(
                          'Overbrugd',
                          count: bypassed.length,
                        ),
                        const SizedBox(height: 6),
                        for (final z in bypassed) ...[
                          _ZoneRow(
                            zone: z,
                            busy: widget.busy,
                            showBypassAction: widget.canEditBypass,
                            onToggleBypass: widget.onToggleBypass,
                          ),
                          const SizedBox(height: 6),
                        ],
                      ],
                      if (widget.canEditBypass && _showAll) ...[
                        const SizedBox(height: 8),
                        ..._buildGrouped(
                          zones
                              .where((z) => !z.violated && !z.bypassed)
                              .toList(),
                          showBypassAction: widget.canEditBypass,
                        ),
                      ],
                      if (widget.canEditBypass && zones.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () =>
                                setState(() => _showAll = !_showAll),
                            child: Text(
                              _showAll
                                  ? 'Verberg overige'
                                  : 'Alle zones (${zones.length})',
                            ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _compactChip(
    List<SatelZone> violated,
    List<SatelZone> bypassed,
    bool needLink,
    List<SatelZone> zones,
  ) {
    final parts = <String>[];
    if (needLink) {
      parts.add('Zones opnieuw uitlezen');
    } else {
      if (violated.isNotEmpty) {
        parts.add(violated.length == 1
            ? '1 in overtreding'
            : '${violated.length} in overtreding');
      }
      if (bypassed.isNotEmpty) {
        parts.add(bypassed.length == 1
            ? '1 overbrugd'
            : '${bypassed.length} overbrugd');
      }
      if (parts.isEmpty) {
        parts.add(zones.isEmpty ? 'Geen zones' : 'Zones');
      }
    }
    final alert = violated.isNotEmpty || needLink;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() {
          _expanded = !_expanded;
          if (!_expanded) _showAll = false;
        }),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: alert
                ? _alert.withValues(alpha: 0.14)
                : LuxeColors.ink.withValues(alpha: 0.04),
            border: Border.all(
              color: alert
                  ? _alert.withValues(alpha: 0.45)
                  : LuxeColors.ink.withValues(alpha: 0.10),
            ),
          ),
          child: Row(
            children: [
              Icon(
                alert
                    ? Icons.warning_amber_rounded
                    : bypassed.isNotEmpty
                        ? Icons.remove_circle_outline_rounded
                        : Icons.sensors_outlined,
                size: 18,
                color: alert ? _alert : LuxeColors.inkSoft,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  parts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: alert ? _alert : LuxeColors.inkSoft,
                  ),
                ),
              ),
              Icon(
                _expanded
                    ? Icons.keyboard_arrow_down_rounded
                    : Icons.keyboard_arrow_up_rounded,
                size: 20,
                color: alert ? _alert : LuxeColors.inkSoft,
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildGrouped(
    List<SatelZone> zones, {
    required bool showBypassAction,
  }) {
    if (zones.isEmpty) return const [];
    final byRoom = <String, List<SatelZone>>{};
    for (final z in zones) {
      (byRoom[z.room.isEmpty ? 'Overig' : z.room] ??= []).add(z);
    }
    return [
      _SectionLabel('Overige zones', count: zones.length),
      const SizedBox(height: 6),
      for (final entry in byRoom.entries) ...[
        _RoomGroupHeader(room: entry.key),
        const SizedBox(height: 6),
        for (final z in entry.value) ...[
          _ZoneRow(
            zone: z,
            busy: widget.busy,
            showBypassAction: showBypassAction,
            onToggleBypass: widget.onToggleBypass,
          ),
          const SizedBox(height: 6),
        ],
      ],
    ];
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label, {this.count, this.color});
  final String label;
  final int? count;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? LuxeColors.inkFaint;
    return Row(
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.6,
            color: c,
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 8),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: c,
            ),
          ),
        ],
      ],
    );
  }
}

class _BypassAllButton extends StatelessWidget {
  const _BypassAllButton({required this.enabled, required this.onTap});
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = LuxeColors.ink;
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: Material(
        color: LuxeColors.surfaceDim,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: enabled ? onTap : null,
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: enabled ? LuxeColors.brass : LuxeColors.line,
                width: enabled ? 2 : 1,
              ),
            ),
            child: Text(
              'Alles overbruggen',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: enabled ? color : LuxeColors.inkSoft,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyZones extends StatelessWidget {
  const _EmptyZones({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.check_circle_outline_rounded,
              size: 16, color: LuxeColors.inkFaint),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(color: LuxeColors.inkFaint, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _RoomGroupHeader extends StatelessWidget {
  const _RoomGroupHeader({required this.room});
  final String room;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2, top: 4),
      child: Text(
        room.toUpperCase(),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.8,
          color: LuxeColors.inkFaint,
        ),
      ),
    );
  }
}

class _ZoneRow extends StatelessWidget {
  const _ZoneRow({
    required this.zone,
    required this.onToggleBypass,
    this.busy = false,
    this.showBypassAction = true,
  });
  final SatelZone zone;
  final void Function(SatelZone zone) onToggleBypass;
  final bool busy;
  final bool showBypassAction;

  @override
  Widget build(BuildContext context) {
    final cfg = satelDeviceConfig(zone.deviceType, zone.violated);
    final actionLabel = zone.bypassed ? 'Herstel' : 'Overbrug';
    final actionColor = zone.bypassed ? LuxeColors.ink : cfg.color;
    final room = zone.room.trim();
    final statusColor = zone.bypassed
        ? LuxeColors.inkSoft
        : zone.violated
            ? cfg.color
            : LuxeColors.inkSoft;

    return Container(
      padding: EdgeInsets.fromLTRB(12, 8, showBypassAction ? 8 : 12, 8),
      decoration: BoxDecoration(
        color: zone.bypassed
            ? LuxeColors.surfaceDim
            : zone.violated
                ? cfg.color.withValues(alpha: 0.10)
                : LuxeColors.surfaceDim,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: zone.bypassed
              ? LuxeColors.line
              : zone.violated
                  ? cfg.color.withValues(alpha: 0.35)
                  : LuxeColors.line,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: zone.bypassed
                  ? LuxeColors.ink.withValues(alpha: 0.06)
                  : cfg.color.withValues(alpha: zone.violated ? 0.15 : 0.07),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              zone.bypassed
                  ? Icons.remove_circle_outline_rounded
                  : cfg.icon,
              size: 18,
              color: zone.bypassed ? LuxeColors.inkSoft : cfg.color,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  zone.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: LuxeColors.ink,
                  ),
                ),
                Text(
                  [
                    if (room.isNotEmpty) room,
                    zone.bypassed
                        ? 'overbrugd'
                        : zone.violated
                            ? cfg.alertLabel
                            : cfg.label,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight:
                        zone.bypassed ? FontWeight.w600 : FontWeight.w400,
                    color: statusColor,
                  ),
                ),
              ],
            ),
          ),
          if (showBypassAction) ...[
            const SizedBox(width: 8),
            Material(
              color: actionColor.withValues(alpha: zone.bypassed ? 0.08 : 0.22),
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: busy ? null : () => onToggleBypass(zone),
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(minWidth: 96, minHeight: 40),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Center(
                      child: Text(
                        actionLabel,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: busy
                              ? actionColor.withValues(alpha: 0.4)
                              : actionColor,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Device type → icon / colour / label
// ---------------------------------------------------------------------------

class _DeviceCfg {
  const _DeviceCfg(this.icon, this.color, this.label, this.alertLabel);
  final IconData icon;
  final Color color;
  final String label;
  final String alertLabel;
}

_DeviceCfg satelDeviceConfig(String type, bool violated) {
  const red    = Color(0xFFD64545);
  const orange = Color(0xFFE07A3F);
  const blue   = Color(0xFF5BA7E0);
  final muted  = LuxeColors.inkSoft;

  return switch (type) {
    'magneetcontact' => _DeviceCfg(
        Icons.sensor_door_outlined, violated ? red : muted,
        'Deur- / raamcontact', 'Open'),
    'pir_beweging' => _DeviceCfg(
        Icons.directions_run_rounded, violated ? red : muted,
        'Bewegingsmelder', 'Beweging'),
    'trilcontact' => _DeviceCfg(
        Icons.vibration_rounded, violated ? orange : muted,
        'Trilcontact', 'Trilling'),
    'glasbreuk' => _DeviceCfg(
        Icons.broken_image_outlined, violated ? orange : muted,
        'Glasbreukdetector', 'Glasbreuk'),
    'rookmelder' => _DeviceCfg(
        Icons.local_fire_department_outlined, violated ? red : muted,
        'Rookmelder', 'Rook!'),
    'watermelder' => _DeviceCfg(
        Icons.water_damage_outlined, violated ? blue : muted,
        'Watermelder', 'Water!'),
    'gasmelder' => _DeviceCfg(
        Icons.masks_outlined, violated ? orange : muted,
        'Gasdetector', 'Gas!'),
    'paniekknop' => _DeviceCfg(
        Icons.warning_amber_rounded, violated ? red : muted,
        'Paniekknop', 'Alarm!'),
    'sabotage' => _DeviceCfg(
        Icons.gpp_bad_outlined, violated ? red : muted,
        'Sabotagecontact', 'Sabotage!'),
    'schakelen' => _DeviceCfg(
        Icons.toggle_on_outlined, violated ? blue : muted,
        'Schakelen', 'Aan'),
    _ => _DeviceCfg(
        Icons.sensors_outlined, violated ? orange : muted,
        type, 'Actief'),
  };
}
