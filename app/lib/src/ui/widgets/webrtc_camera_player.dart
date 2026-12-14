import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;

import '../../api.dart';
import '../../media_ice.dart';
import '../../theme.dart';

/// View-only WebRTC player for surveillance cameras.
class WebRTCCameraPlayer extends ConsumerStatefulWidget {
  const WebRTCCameraPlayer({
    super.key,
    required this.signallingPath,
    required this.aspectRatio,
    this.fit = BoxFit.cover,
    this.showLiveBadge = true,
    this.muted = true,
    this.videoOnly = false,
    this.expand = false,
    this.opaqueBackground = true,
    this.connectTimeout = const Duration(seconds: 25),
    this.maxAttempts = 5,
    this.onFailed,
    this.onConnected,
    this.onLive,
    this.onIntrinsicAspect,
  });

  final String signallingPath;
  final double aspectRatio;
  final BoxFit fit;
  final bool showLiveBadge;
  final bool muted;
  final bool videoOnly;
  /// Fill the parent instead of locking to [aspectRatio].
  final bool expand;
  /// When false, no black fill/spinner — intended over a snapshot poster.
  final bool opaqueBackground;
  final Duration connectTimeout;
  final int maxAttempts;
  final VoidCallback? onFailed;
  final VoidCallback? onConnected;
  /// Fires once inbound frames are advancing (real motion, not just ICE).
  final VoidCallback? onLive;
  /// Real frame width/height. Used to drop the black bars around [fit].
  final ValueChanged<double>? onIntrinsicAspect;

  @override
  ConsumerState<WebRTCCameraPlayer> createState() =>
      _WebRTCCameraPlayerState();
}

class _WebRTCCameraPlayerState extends ConsumerState<WebRTCCameraPlayer> {
  final RTCVideoRenderer _renderer = RTCVideoRenderer();
  RTCPeerConnection? _pc;
  String? _error;
  bool _connected = false;
  Timer? _connectTimeout;
  Timer? _iceWatchdog;
  Timer? _firstFrameTimeout;
  Timer? _framesWatchdog;
  bool _failedNotified = false;
  int _attempt = 0;
  bool _rendererReady = false;
  bool _videoSized = false;
  Timer? _stableTimer;
  DateTime? _firstPlausibleAt;
  int _stableToken = 0;
  int? _lastFramesDecoded;
  DateTime? _lastFramesAdvanceAt;
  bool _framesMoving = false;

  static const _retryDelay = Duration(seconds: 2);
  static const _framesStallLimit = Duration(seconds: 4);

  @override
  void initState() {
    super.initState();
    _renderer.onResize = _scheduleStable;
    _renderer.onFirstFrameRendered = _scheduleStable;
    _start();
  }

  /// Android meldt eerst een vierkant of een te kleine texture. RTCVideoView
  /// tekent die meteen en verspringt als de echte maat volgt. Pas schilderen
  /// als breedte, hoogte en rotatie even blijven.
  void _scheduleStable() {
    if (!mounted || _videoSized) return;
    final v = _renderer.value;
    final w = v.width;
    final h = v.height;
    if (w < 64 || h < 64) return;
    final rot = v.rotation;
    final swapped = rot == 90 || rot == 270;
    final dw = swapped ? h : w;
    final dh = swapped ? w : h;
    final aspect = dw / dh;
    if (!aspect.isFinite || aspect < 0.2 || aspect > 5) return;
    _firstPlausibleAt ??= DateTime.now();
    final waited = DateTime.now().difference(_firstPlausibleAt!);
    final token = ++_stableToken;
    _stableTimer?.cancel();
    final delay = waited >= const Duration(milliseconds: 800)
        ? Duration.zero
        : const Duration(milliseconds: 150);
    _stableTimer = Timer(delay, () => _commitStable(token, w, h, rot));
  }

  void _commitStable(int token, double w, double h, int rot) {
    if (!mounted || token != _stableToken || _videoSized) return;
    final v = _renderer.value;
    if (v.width != w || v.height != h || v.rotation != rot) return;
    if (!v.renderVideo || _renderer.textureId == null) {
      final waited = DateTime.now().difference(
        _firstPlausibleAt ?? DateTime.now(),
      );
      // Geen bruikbare texture → HLS-fallback i.p.v. stil op de poster blijven.
      if (waited >= const Duration(seconds: 3)) {
        _notifyFailed('geen videobeeld', allowRetry: false);
        return;
      }
      _stableTimer = Timer(
        const Duration(milliseconds: 50),
        () => _commitStable(token, w, h, rot),
      );
      return;
    }
    final swapped = rot == 90 || rot == 270;
    final dw = swapped ? h : w;
    final dh = swapped ? w : h;
    final aspect = dw / dh;
    if (!aspect.isFinite || aspect < 0.2 || aspect > 5) return;
    _videoSized = true;
    widget.onIntrinsicAspect?.call(aspect);
    setState(() {});
  }

  void _armFirstFrameTimeout() {
    _firstFrameTimeout?.cancel();
    _firstFrameTimeout = Timer(const Duration(seconds: 5), () {
      if (!mounted || _failedNotified) return;
      // Sized zonder bewegende frames telt ook als mislukking.
      if (_videoSized && _framesMoving) return;
      _notifyFailed('geen videobeeld', allowRetry: false);
    });
  }

  /// RTCVideoView kan “groot genoeg” zijn zonder dat er frames binnenkomen.
  /// Zonder stijgende framesDecoded blijft de JPEG-poster zichtbaar.
  void _armFramesWatchdog(RTCPeerConnection pc) {
    _framesWatchdog?.cancel();
    _lastFramesDecoded = null;
    _lastFramesAdvanceAt = DateTime.now();
    _framesWatchdog = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted || _failedNotified || pc != _pc) return;
      try {
        final reports = await pc.getStats();
        var frames = _bestInboundFrames(reports);
        final now = DateTime.now();
        if (_lastFramesDecoded == null || frames > _lastFramesDecoded!) {
          final advanced =
              _lastFramesDecoded != null && frames > _lastFramesDecoded!;
          _lastFramesDecoded = frames;
          _lastFramesAdvanceAt = now;
          if (frames > 0) _firstFrameTimeout?.cancel();
          if (advanced && !_framesMoving && mounted) {
            setState(() => _framesMoving = true);
            widget.onLive?.call();
          }
          return;
        }
        final stalled = now.difference(_lastFramesAdvanceAt ?? now);
        // Geen enkel frame na connect, of stilgevallen stream → HLS.
        if (stalled >= _framesStallLimit) {
          _notifyFailed('geen videobeeld', allowRetry: false);
        }
      } catch (_) {
        // Stats niet beschikbaar: laat first-frame / ICE timeouts beslissen.
      }
    });
  }

  int _bestInboundFrames(List<StatsReport> reports) {
    var best = 0;
    for (final r in reports) {
      final type = '${r.type}'.toLowerCase();
      if (!type.contains('inbound') && !type.contains('track')) continue;
      final values = r.values;
      for (final key in const [
        'framesDecoded',
        'framesReceived',
        'framesAssembled',
        'keyFramesDecoded',
      ]) {
        final v = values[key];
        if (v is num && v.round() > best) best = v.round();
      }
    }
    return best;
  }

  @override
  void didUpdateWidget(covariant WebRTCCameraPlayer old) {
    super.didUpdateWidget(old);
    if (old.signallingPath != widget.signallingPath) {
      _attempt = 0;
      _videoSized = false;
      _firstPlausibleAt = null;
      _stableTimer?.cancel();
      _stableToken++;
      _restart();
    }
  }

  Future<void> _restart() async {
    _connectTimeout?.cancel();
    _iceWatchdog?.cancel();
    _firstFrameTimeout?.cancel();
    _framesWatchdog?.cancel();
    await _teardown();
    if (!mounted) return;
    setState(() {
      _connected = false;
      _videoSized = false;
      _error = null;
      _failedNotified = false;
      _lastFramesDecoded = null;
      _lastFramesAdvanceAt = null;
      _framesMoving = false;
      _firstPlausibleAt = null;
    });
    await _start();
  }

  void _notifyFailed(String message, {bool allowRetry = true}) {
    // Track binnen, maar geen pixels: meteen HLS, geen WebRTC-retries.
    if (allowRetry && _attempt + 1 < widget.maxAttempts) {
      _attempt++;
      Future<void>.delayed(_retryDelay, () {
        if (mounted) _restart();
      });
      return;
    }
    if (_failedNotified) return;
    _failedNotified = true;
    _connectTimeout?.cancel();
    _iceWatchdog?.cancel();
    _firstFrameTimeout?.cancel();
    _framesWatchdog?.cancel();
    if (!mounted) return;
    setState(() => _error = message);
    widget.onFailed?.call();
  }

  void _armConnectTimeout() {
    _connectTimeout?.cancel();
    _connectTimeout = Timer(widget.connectTimeout, () {
      if (!mounted || _connected) return;
      _notifyFailed('live stream timeout');
    });
  }

  void _armIceWatchdog(RTCPeerConnection pc) {
    _iceWatchdog?.cancel();
    _iceWatchdog = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || pc != _pc) return;
      final ice = pc.iceConnectionState;
      if (ice == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        _notifyFailed('WebRTC ICE mislukt');
      } else if (_connected &&
          (ice == RTCIceConnectionState.RTCIceConnectionStateDisconnected ||
              ice ==
                  RTCIceConnectionState.RTCIceConnectionStateClosed)) {
        _notifyFailed('verbinding verbroken');
      }
    });
  }

  Future<void> _start() async {
    _armConnectTimeout();
    try {
      if (!_rendererReady) {
        await _renderer.initialize();
        _rendererReady = true;
      }
      final iceServers = iceServersNow(token: ref.read(authProvider).token);
      final pc = await createPeerConnection({
        'iceServers': iceServers,
        'sdpSemantics': 'unified-plan',
        'bundlePolicy': 'max-bundle',
      });
      _pc = pc;
      _armIceWatchdog(pc);

      pc.onTrack = (e) {
        if (e.track.kind == 'video' && e.streams.isNotEmpty) {
          _renderer.srcObject = e.streams.first;
          if (!mounted) return;
          _connectTimeout?.cancel();
          setState(() => _connected = true);
          widget.onConnected?.call();
          _armFirstFrameTimeout();
          _armFramesWatchdog(pc);
          _scheduleStable();
        }
      };
      pc.onConnectionState = (s) {
        if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          if (_connected) {
            _notifyFailed('verbinding verbroken');
          } else {
            _notifyFailed('verbinding mislukt');
          }
        }
      };

      if (!widget.videoOnly) {
        await pc.addTransceiver(
          kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
          init:
              RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
        );
      }
      await pc.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
      );

      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);

      final auth = ref.read(authProvider);
      final resp = await http.post(
        Uri.parse('$apiBase/api/${widget.signallingPath}/webrtc'),
        headers: {
          'content-type': 'application/json',
          'authorization': 'Bearer ${auth.token}',
        },
        body: jsonEncode({'type': 'offer', 'sdp': offer.sdp}),
      );
      if (resp.statusCode != 200) {
        throw StateError('signalling http ${resp.statusCode}: ${resp.body}');
      }
      final answer = jsonDecode(resp.body) as Map<String, dynamic>;
      await pc.setRemoteDescription(
        RTCSessionDescription(answer['sdp'] as String, answer['type'] as String),
      );
    } catch (e) {
      _notifyFailed('$e');
    }
  }

  Future<void> _teardown() async {
    _connectTimeout?.cancel();
    _iceWatchdog?.cancel();
    _firstFrameTimeout?.cancel();
    _framesWatchdog?.cancel();
    final pc = _pc;
    _pc = null;
    try {
      if (mounted) {
        _renderer.srcObject = null;
      }
    } finally {
      try {
        await pc?.close();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _connectTimeout?.cancel();
    _iceWatchdog?.cancel();
    _firstFrameTimeout?.cancel();
    _framesWatchdog?.cancel();
    _stableTimer?.cancel();
    _renderer.onResize = null;
    _renderer.onFirstFrameRendered = null;
    try {
      _renderer.srcObject = null;
    } catch (_) {}
    final pc = _pc;
    _pc = null;
    unawaited(() async {
      try {
        await pc?.close();
      } catch (_) {}
    }());
    _renderer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stack = Stack(
      fit: StackFit.expand,
      children: [
        if (widget.opaqueBackground) Container(color: Colors.black),
        // Zelfde pad als intercom: RTCVideoView (niet losse Texture).
        // Texture bleef op sommige Android-panelen op één stil frame hangen.
        if (_videoSized)
          RTCVideoView(
            _renderer,
            objectFit: widget.fit == BoxFit.contain
                ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
                : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            mirror: false,
          ),
        if (widget.opaqueBackground && !_connected && _error == null)
          Center(
            child: SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: LuxeColors.brass,
              ),
            ),
          ),
        if (widget.opaqueBackground && _error != null)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.videocam_off_outlined,
                      color: Colors.white54, size: 32),
                  const SizedBox(height: 8),
                  Text(_error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white54, fontSize: 12)),
                ],
              ),
            ),
          ),
        if (widget.showLiveBadge && _framesMoving)
          const Positioned(
            top: 10,
            left: 10,
            child: _LiveBadge(),
          ),
      ],
    );
    if (widget.expand) return stack;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: widget.aspectRatio,
        child: stack,
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(30),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _PulseDot(color: Color(0xFFE44B4B)),
            SizedBox(width: 6),
            Text('LIVE',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  letterSpacing: 1.8,
                  fontWeight: FontWeight.w600,
                )),
          ],
        ),
      );
}

class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color});
  final Color color;
  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween<double>(begin: 0.4, end: 1).animate(_c),
        child: Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
        ),
      );
}
