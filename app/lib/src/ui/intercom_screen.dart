import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../l10n_ext.dart';
import '../tr.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../api.dart';
import '../camera_api.dart';
import '../demo/demo_session.dart';
import '../inactivity_controller.dart';
import '../installer/intercom_sip_config.dart';
import '../intercom/intercom_controller.dart';
import '../intercom/intercom_release_ui.dart';
import '../intercom/intercom_sip_providers.dart';
import '../intercom/intercom_sip_types.dart';
import '../theme.dart';
import 'app_nav.dart';
import 'responsive.dart';
import 'responsive_platform.dart' as platform;
import 'widgets/camera_snapshot.dart';
import 'widgets/camera_stream_body.dart';
import 'widgets/confirm_dialog.dart';
import 'widgets/function_screen_header.dart';
import 'widgets/intercom_capture_overlay.dart';
import 'widgets/intercom_player.dart';
import 'widgets/live_video_stage.dart';
import 'widgets/luxe_backdrop.dart';

class IntercomScreen extends ConsumerStatefulWidget {
  const IntercomScreen({super.key, required this.intercomId});
  final String intercomId;

  @override
  ConsumerState<IntercomScreen> createState() => _IntercomScreenState();
}

class _IntercomScreenState extends ConsumerState<IntercomScreen> {
  bool _releasing = false;
  bool _opened = false;
  Timer? _openedTimer;
  bool _sipUaStarted = false;
  bool _sipDiscoveryScheduled = false;
  bool _closing = false;
  bool _inConversation = false;
  bool _lineFetched = false;
  bool _claimed = false;
  String? _notice;
  bool _callWasLive = false;
  bool _hungUp = false;
  Timer? _homeTimer;
  bool _homeQueued = false;

  bool _isRinging({
    required IntercomRing? ring,
    required IntercomSipPhase sipPhase,
  }) {
    if (ring != null &&
        ring.intercomId == widget.intercomId &&
        !ring.answeredElsewhere) {
      return true;
    }
    return sipPhase == IntercomSipPhase.ringing;
  }

  void _snack(String message) {
    setState(() => _notice = message);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _ensureLine() {
    if (_lineFetched) return;
    _lineFetched = true;
    final token = ref.read(authProvider).token;
    if (token == null) return;
    unawaited(
      fetchIntercomLine(intercomId: widget.intercomId, token: token).then((s) {
        if (s == null) return;
        ref.read(intercomLineProvider.notifier).setLine(widget.intercomId, s);
      }),
    );
  }

  Future<void> _releaseClaim() async {
    if (!_claimed) return;
    _claimed = false;
    final token = ref.read(authProvider).token;
    if (token == null) return;
    await releaseIntercomLine(intercomId: widget.intercomId, token: token);
  }

  Future<void> _answer(IntercomController sip) async {
    if (isDemoToken(ref.read(authProvider).token)) {
      ref.read(intercomRingProvider.notifier).clear();
      _snack('Opgenomen. In de demo is er geen audioverbinding.');
      return;
    }
    if (_hungUp) {
      _homeTimer?.cancel();
      _homeTimer = null;
      setState(() => _hungUp = false);
    }
    if (_inConversation || sip.phase == IntercomSipPhase.inCall) return;
    if (sip.phase == IntercomSipPhase.ringing) {
      setState(() => _inConversation = true);
      debugPrint('[SIP] UI opnemen fase=${sip.phase.name}');
      await sip.answerCall();
      ref.read(intercomRingProvider.notifier).clear();
      return;
    }
    if (kIsWeb) {
      _snack(
        'Praten en luisteren kan in de browser niet. Het paneel belt wel mee.',
      );
      return;
    }
    final token = ref.read(authProvider).token;
    if (token == null) return;
    // Arm vóór het verzoek: de DoorBird kan al bellen voordat het antwoord
    // van de server binnen is.
    sip.armMonitorAnswer();
    final claim = await claimIntercomLine(
      intercomId: widget.intercomId,
      token: token,
    );
    if (!mounted) {
      sip.disarmMonitorAnswer();
      return;
    }
    final callback = claim.mode == 'callback';
    if (!claim.ok ||
        (!callback && (claim.target == null || claim.target!.isEmpty))) {
      sip.disarmMonitorAnswer();
      final line = claim.state;
      if (line != null && line.isNotEmpty) {
        ref.read(intercomLineProvider.notifier).setLine(widget.intercomId, line);
      }
      _snack(claim.error ?? 'Er is al een gesprek.');
      return;
    }
    setState(() {
      _inConversation = true;
      _notice = null;
    });
    _claimed = true;
    if (callback) return;
    sip.disarmMonitorAnswer();
    final err = await sip.placeCall(claim.target!);
    if (!mounted) return;
    if (err != null) {
      await _releaseClaim();
      setState(() => _inConversation = false);
      _snack(err);
    }
  }

  bool _callStillLive() {
    if (_inConversation) return true;
    final sip = ref.read(intercomSipControllerProvider);
    final ring = ref.read(intercomRingProvider);
    return sip.phase == IntercomSipPhase.ringing ||
        sip.phase == IntercomSipPhase.inCall ||
        (ring != null &&
            ring.intercomId == widget.intercomId &&
            !ring.answeredElsewhere);
  }

  void _goHomeNow() {
    if (_closing) return;
    _closing = true;
    _homeTimer?.cancel();
    _homeTimer = null;
    if (!mounted) return;
    context.go('/');
  }

  void _markHungUp() {
    if (!mounted) return;
    setState(() {
      _hungUp = true;
      _inConversation = false;
      _notice = null;
    });
  }

  /// Nieuwe oproep (paneel belt de intercom, of de intercom belt het paneel)
  /// stopt de lopende terugkeer. Na dat gesprek begint de wachttijd opnieuw.
  void _holdHomeForLiveCall({required bool sipLive, required bool ringLive}) {
    if (!sipLive && !ringLive) return;
    _callWasLive = true;
    if (_homeTimer == null && !_hungUp) return;
    _homeTimer?.cancel();
    _homeTimer = null;
    _hungUp = false;
  }

  /// Na ophangen het beeld nog even laten staan, dan pas het beginscherm.
  void _scheduleHome() {
    if (_homeTimer != null || _closing) return;
    _markHungUp();
    ref.read(inactivityControllerProvider.notifier).registerActivity();
    _homeTimer = Timer(const Duration(seconds: 20), () {
      _homeTimer = null;
      if (!mounted || _closing) return;
      if (_callStillLive()) return;
      unawaited(_releaseClaim());
      final ringNow = ref.read(intercomRingProvider);
      if (ringNow != null && ringNow.intercomId == widget.intercomId) {
        ref.read(intercomRingProvider.notifier).clear();
      }
      _goHomeNow();
    });
  }

  void _queueHome() {
    if (_homeQueued || _homeTimer != null || _closing) return;
    _homeQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _homeQueued = false;
      if (!mounted || _closing || _homeTimer != null) return;
      if (_callStillLive()) return;
      _scheduleHome();
    });
  }

  void _cancel(IntercomController sip) {
    if (_homeTimer != null) {
      _goHomeNow();
      return;
    }
    if (_closing) return;
    final live = _callWasLive ||
        _inConversation ||
        sip.phase == IntercomSipPhase.inCall ||
        sip.phase == IntercomSipPhase.ringing;
    sip.disarmMonitorAnswer();
    unawaited(_releaseClaim());
    if (sip.phase == IntercomSipPhase.ringing) {
      sip.declineCall();
    } else if (sip.phase == IntercomSipPhase.inCall) {
      sip.hangup();
    }
    ref.read(intercomRingProvider.notifier).clear();
    if (!live) {
      _closing = true;
      if (mounted) appBack(context);
      return;
    }
    _scheduleHome();
  }

  void _ensureSipUaFromConfig() {
    if (_sipUaStarted) return;
    final cfg = ref.read(configProvider).value;
    if (cfg == null) return;
    final device = cfg.deviceById(widget.intercomId);
    if (device == null) return;
    final ic = device.raw['intercom'];
    if (ic is! Map) return;
    final kind = ic['kind'] as String?;
    if (kind != 'sip') return;
    _sipUaStarted = true;
    ref.read(intercomSipControllerProvider).startFromHouseIntercom(
          intercomId: widget.intercomId,
          houseIntercom: Map<String, dynamic>.from(ic),
        );
  }

  @override
  void dispose() {
    _openedTimer?.cancel();
    _homeTimer?.cancel();
    super.dispose();
  }

  void _flashOpened() {
    _openedTimer?.cancel();
    setState(() => _opened = true);
    _openedTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _opened = false);
    });
  }

  Future<void> _release(IntercomInfo i, IntercomController sip) async {
    if (_releasing) return;

    // Surface an "are you sure?" prompt if the config requests one.
    final cfg = ref.read(configProvider).value;
    final device = cfg?.deviceById(i.id);
    final prompt = device?.confirm?.actions['release'];
    final ok = await maybeConfirm(context, prompt);
    if (!ok || !mounted) return;

    final rawMap = device?.raw['intercom'];
    final intercomRaw = rawMap is Map
        ? Map<String, dynamic>.from(rawMap)
        : null;
    final relays = doorbirdRelaysFromIntercom(intercomRaw);
    String? relayId;
    if (relays.length >= 2) {
      final chosen = await pickDoorbirdRelay(
        context: context,
        relays: relays,
      );
      if (chosen == null || !mounted) return;
      relayId = chosen.id;
    } else if (relays.length == 1) {
      relayId = relays.first.id;
    }

    setState(() => _releasing = true);
    try {
      if (isDemoToken(ref.read(authProvider).token)) {
        if (mounted) _flashOpened();
        return;
      }
      final raw = device?.raw['intercom'];
      final digit = raw is Map
          ? ((raw['dtmfDigit'] as String?)?.trim().isNotEmpty == true
              ? (raw['dtmfDigit'] as String).trim()
              : defaultDtmfDigit)
          : defaultDtmfDigit;
      final viaSip = sip.sendDtmf(digit);
      try {
        final auth = ref.read(authProvider);
        await releaseIntercomDoor(
          intercomId: i.id,
          token: auth.token,
          relay: relayId,
        );
      } catch (e) {
        if (!viaSip) rethrow;
      }
      if (!mounted) return;
      _flashOpened();
    } catch (e) {
      if (!mounted) return;
      final reason = e is IntercomReleaseException ? e.message : '$e';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Openen mislukt: $reason'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
        ),
      );
    } finally {
      if (mounted) setState(() => _releasing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(intercomInfoProvider(widget.intercomId));
    final ring = ref.watch(intercomRingProvider);
    final sip = ref.watch(intercomSipControllerProvider);

    return ListenableBuilder(
      listenable: sip,
      builder: (context, _) {
        final inTalk = sip.phase == IntercomSipPhase.inCall ||
            (_inConversation && sip.phase == IntercomSipPhase.ringing);
        final waiting = !inTalk;
        final ringing =
            waiting && _isRinging(ring: ring, sipPhase: sip.phase);
        final line = ref.watch(intercomLineProvider)[widget.intercomId];
        final taken = waiting &&
            !_inConversation &&
            !_claimed &&
            sip.phase != IntercomSipPhase.ringing &&
            (line == 'busy' || line == 'dialing');
        final failed = sip.dialError;
        if (failed != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || sip.dialError != failed) return;
            sip.clearDialError();
            setState(() => _inConversation = false);
            // Geen statusregel meer: de reden alleen nog als melding onderin.
            _snack(failed);
            unawaited(_releaseClaim());
          });
        }
        final sipLive = sip.phase == IntercomSipPhase.ringing ||
            sip.phase == IntercomSipPhase.inCall;
        final ringLive = ring != null &&
            ring.intercomId == widget.intercomId &&
            !ring.answeredElsewhere;
        final placing = _inConversation &&
            !sipLive &&
            !_callWasLive &&
            _notice == null &&
            sip.dialError == null;
        _holdHomeForLiveCall(sipLive: sipLive, ringLive: ringLive);
        final sessionOver = _callWasLive ||
            (ring != null &&
                ring.intercomId == widget.intercomId &&
                ring.answeredElsewhere);
        final otherDoor = ring != null &&
            ring.intercomId != widget.intercomId &&
            !ring.answeredElsewhere;
        if (!_closing &&
            sessionOver &&
            !sipLive &&
            !ringLive &&
            !placing &&
            !otherDoor) {
          _queueHome();
        }

        final title = info.maybeWhen(
          data: (i) => tr(context, i.name),
          orElse: () => tr(context, 'Intercom'),
        );
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: LuxeBackdrop(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FunctionScreenHeader(
                  onBack: () => _cancel(sip),
                  title: title,
                  subtitle: 'Intercom',
                ),
                Expanded(
                  child: info.when(
          loading: () => Center(
            child: CircularProgressIndicator(color: LuxeColors.brass),
          ),
          error: (e, _) => Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text('Kan intercom niet laden:\n$e',
                  style: TextStyle(color: LuxeColors.inkSoft),
                  textAlign: TextAlign.center),
            ),
          ),
          data: (i) {
            if (!_sipDiscoveryScheduled) {
              _sipDiscoveryScheduled = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _ensureSipUaFromConfig();
                _ensureLine();
              });
            }
            final phone = context.isPhone;
            // Foto maken/archief is voor wandtablets. Op iPhone (native of
            // Safari/PWA-web) verbergen — niet op Android-telefoon of iPad.
            final isIphone = platform.isIphoneWebUserAgent ||
                (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);
            final showPhotoActions = !isIphone;
            final icRaw = ref.read(configProvider).value?.deviceById(i.id)?.raw['intercom'];
            final intercomRaw = icRaw is Map
                ? Map<String, dynamic>.from(icRaw)
                : null;
            final showRelease = intercomShowsDoorButton(
              canRelease: i.canRelease,
              sipInCall: sip.phase == IntercomSipPhase.inCall,
              intercomRaw: intercomRaw,
            );
            // SIP-gesprek (bellen of opgenomen): geluid via Asterisk,
            // go2rtc alleen beeld. Anders claimt de UI "spreken" zonder mic.
            final sipLive = sip.phase == IntercomSipPhase.ringing ||
                sip.phase == IntercomSipPhase.inCall;
            final relays = doorbirdRelaysFromIntercom(intercomRaw);
            // Icoon volgt ingestelde poort/garage (relais of releaseGlyph).
            final primaryGlyph = () {
              if (relays.length == 1) return relays.first.glyph;
              if (relays.length >= 2) {
                final g = relays.first.glyph;
                if (relays.every((r) => r.glyph == g)) return g;
              }
              return intercomReleaseGlyph(intercomRaw);
            }();
            final releaseIcon =
                _opened ? Icons.check_rounded : Icons.door_front_door_outlined;
            final releaseMark = _opened
                ? null
                : (double size, Color color) => intercomReleaseGlyphIcon(
                      glyph: primaryGlyph,
                      size: size,
                      color: color,
                    );
            final releaseLabel = tr(
              context,
              relays.length >= 2
                  ? 'OPENEN'
                  : intercomReleaseActionLabel(intercomRaw),
            );
            final hPad = phone ? 12.0 : 16.0;
            final stagePad = EdgeInsets.fromLTRB(hPad, 4, hPad, 8);
            return IntercomCaptureScope(
              intercomId: i.id,
              builder: (context, cap) => Column(
              children: [
                Expanded(
                  child: Padding(
                    padding: stagePad,
                    child: LiveVideoFittedStage(
                      aspectRatio: i.aspectRatio,
                      factor: _kIntercomStageFactor,
                      heroTag: 'intercom-${i.id}',
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (waiting || sipLive)
                            // Zelfde pad als Camera's: poster blijft staan,
                            // WebRTC eerst, HLS-fallback. Geen snapshot weghalen
                            // bij "connected" (dat maakte een zwart scherm).
                            CameraLivePlayer(
                              info: CameraInfo(
                                id: i.id,
                                name: i.name,
                                aspect: i.aspect,
                                hlsUrl: i.hlsUrl.isNotEmpty
                                    ? i.hlsUrl
                                    : '$apiBase/api/intercoms/${i.id}/hls.m3u8',
                                webrtcUrl: i.webrtcUrl.isNotEmpty
                                    ? i.webrtcUrl
                                    : 'app',
                                whepUrl: '',
                                snapshotUrl: i.snapshotUrl,
                              ),
                              fit: BoxFit.contain,
                              expand: true,
                              snapshotKind: SnapshotKind.intercom,
                              signallingPath: 'intercoms/${i.id}',
                              hlsUrlOverride: i.hlsUrl.isNotEmpty
                                  ? i.hlsUrl
                                  : '$apiBase/api/intercoms/${i.id}/hls.m3u8',
                            )
                          else
                            IntercomPlayer(
                              intercomId: i.id,
                              aspectRatio: i.aspectRatio,
                              talking: true,
                              fit: BoxFit.contain,
                              expand: true,
                            ),
                          cap.flash,
                          if (isDemoToken(ref.read(authProvider).token) &&
                              !ringing)
                            Positioned(
                              right: 12,
                              bottom: 12,
                              child: Material(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(24),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(24),
                                  onTap: () {
                                    ref
                                        .read(intercomRingProvider.notifier)
                                        .push(IntercomRing(
                                          intercomId: i.id,
                                          name: i.name,
                                          ts: DateTime.now()
                                              .millisecondsSinceEpoch,
                                          timeoutSec: 25,
                                        ));
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    child: Text(
                                      tr(context, 'Simuleer deurbel'),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 28),
                  child: Center(
                    child: FractionallySizedBox(
                      widthFactor: _kIntercomStageFactor,
                      child: SizedBox(
                        width: double.infinity,
                        child: LuxeRimBox(
                          radius: 28,
                          rimWidth: 1.25,
                          fillColor: LuxeColors.surface.withValues(
                            alpha: Theme.of(context).brightness ==
                                    Brightness.dark
                                ? 0.28
                                : 0.18,
                          ),
                          rimColor: Theme.of(context).brightness ==
                                  Brightness.dark
                              ? LuxeColors.line
                              : LuxeBorders.solid(
                                  LuxeColors.ink.withValues(alpha: 0.22),
                                ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 20),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final callCount = 2 + (showRelease ? 1 : 0);
                              final count = phone || !showPhotoActions
                                  ? callCount
                                  : callCount + 2;
                              final diameter =
                                  ((constraints.maxWidth / count) - 8)
                                      .clamp(48.0, 72.0);
                              final photos = showPhotoActions
                                  ? [
                                      _ActionButton(
                                        icon: Icons.photo_camera_outlined,
                                        label: tr(context, 'FOTO'),
                                        diameter: diameter,
                                        loading: cap.busy,
                                        onTap: cap.takePhoto,
                                      ),
                                      _ActionButton(
                                        icon: Icons.photo_library_outlined,
                                        label: tr(context, "FOTO'S"),
                                        diameter: diameter,
                                        onTap: cap.openPhotos,
                                      ),
                                    ]
                                  : const <_ActionButton>[];
                              final calls = <Widget>[
                                Expanded(
                                  child: _ActionButton(
                                    icon: Icons.call_end_rounded,
                                    label: _hungUp ? context.l10n.intercomHungUp : context.l10n.intercomHangUp,
                                    accent: _kCallHangup,
                                    diameter: diameter,
                                    shake: ringing,
                                    onTap: () => _cancel(sip),
                                  ),
                                ),
                                // Altijd aanwezig: tijdens het gesprek vaag,
                                // zodat de andere knoppen niet verspringen.
                                Expanded(
                                  child: _ActionButton(
                                    icon: taken
                                        ? Icons.phone_locked_outlined
                                        : Icons.call_rounded,
                                    label: taken ? context.l10n.intercomBusy : context.l10n.intercomAnswer,
                                    accent: taken ? null : _kCallAnswer,
                                    diameter: diameter,
                                    shake: ringing && !taken,
                                    disabled: !waiting,
                                    onTap: taken
                                        ? () => _snack(
                                              'Er is al een gesprek op deze intercom.',
                                            )
                                        : () => _answer(sip),
                                  ),
                                ),
                                if (!phone && showPhotoActions)
                                  for (final photo in photos)
                                    Expanded(child: photo),
                                if (showRelease)
                                  Expanded(
                                    child: _ActionButton(
                                      icon: releaseIcon,
                                      mark: releaseMark,
                                      label: releaseLabel,
                                      diameter: diameter,
                                      loading: _releasing,
                                      onTap: () => _release(i, sip),
                                    ),
                                  ),
                              ];
                              // Geen statusregel: de knoppen zelf tonen de
                              // toestand (OPGEHANGEN, vage OPNEMEN).
                              return Column(
                                children: [
                                  Row(children: calls),
                                  if (phone && showPhotoActions) ...[
                                    const SizedBox(height: 14),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        for (final photo in photos) ...[
                                          photo,
                                          if (photo != photos.last)
                                            const SizedBox(width: 28),
                                        ],
                                      ],
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            );
          },
        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AlarmShake extends StatefulWidget {
  const _AlarmShake({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;

  @override
  State<_AlarmShake> createState() => _AlarmShakeState();
}

class _AlarmShakeState extends State<_AlarmShake>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _AlarmShake oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.enabled && _c.isAnimating) {
      _c.stop();
      _c.reset();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = _c.value;
        // One left-right wobble, then rest until the cycle repeats.
        var x = 0.0;
        if (t < 0.32) {
          final u = t / 0.32;
          x = -math.sin(u * 2 * math.pi);
        }
        return Transform.translate(
          offset: Offset(x * 4.5, 0),
          child: Transform.rotate(
            angle: x * 0.08,
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Ruimer dan het camerabeeld op de camera-pagina. De verhouding blijft
/// die van de stream; alleen de maximale tegel groeit.
const _kIntercomStageFactor = 0.9;
/// Alleen ophangen en opnemen krijgen een tint. Gedempt, zodat ze bij de
/// rest van de app blijven en geen volle telefoonkleuren worden.
const _kCallHangup = Color(0xFFB56A6A);
const _kCallAnswer = Color(0xFF6E8F78);

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent,
    this.mark,
    this.diameter = 72,
    this.loading = false,
    this.shake = false,
    this.disabled = false,
  });
  final IconData icon;
  final Widget Function(double size, Color color)? mark;
  final String label;
  /// Subtiele tint voor ophangen en opnemen. Leeg = gewone app-knop.
  final Color? accent;
  final VoidCallback onTap;
  final double diameter;
  final bool loading;
  final bool shake;

  /// Blijft op zijn plek staan maar is vaag en reageert niet (bijv. OPNEMEN
  /// tijdens een gesprek). Zo verspringen de andere knoppen niet.
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    if (disabled) {
      return Opacity(
        opacity: 0.32,
        child: IgnorePointer(
          child: _ActionButton(
            icon: icon,
            label: label,
            onTap: () {},
            accent: accent,
            mark: mark,
            diameter: diameter,
          ),
        ),
      );
    }
    final fill = LuxeChipChrome.tileFill(context, pressed: false);
    final tint = accent;
    final iconColor = tint ?? LuxeColors.ink;
    final circle = GestureDetector(
      onTap: loading ? null : onTap,
      child: LuxeRimBox(
        width: diameter,
        height: diameter,
        radius: diameter / 2,
        rimWidth: 1.25,
        rimColor: tint == null
            ? LuxeChipChrome.border(context, pressed: false)
            : tint.withValues(alpha: 0.72),
        fillColor: tint == null
            ? fill
            : Color.alphaBlend(tint.withValues(alpha: 0.20), fill),
        shadows: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
        child: loading
            ? Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: iconColor,
                  ),
                ),
              )
            : (mark != null
                ? Center(child: mark!(diameter * 0.42, iconColor))
                : Icon(icon, color: iconColor, size: diameter * 0.42)),
      ),
    );
    return Column(
      children: [
        _AlarmShake(enabled: shake && !loading, child: circle),
        const SizedBox(height: 12),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                color: LuxeColors.inkSoft,
                fontSize: 10,
                letterSpacing: 2.2,
                fontWeight: FontWeight.w700,
              )),
        ),
      ],
    );
  }
}
