import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../api.dart';
import '../../theme.dart';

/// A lean, luxe HLS player. Autoplays, chases the live edge on stall,
/// muted by default for inline previews. Tap-to-unmute when [interactive].
class CameraPlayer extends ConsumerStatefulWidget {
  const CameraPlayer({
    super.key,
    required this.hlsUrl,
    required this.aspectRatio,
    this.muted = true,
    this.fit = BoxFit.cover,
    this.interactive = false,
    this.showLiveBadge = true,
    this.expand = false,
    this.poster = false,
    this.onIntrinsicAspect,
    this.onFailed,
  });

  final String hlsUrl;
  final double aspectRatio;
  final bool muted;
  final BoxFit fit;
  final bool interactive;
  final bool showLiveBadge;
  /// Fill the parent instead of locking to [aspectRatio].
  final bool expand;
  /// Geen zwart vlak tot het beeld er is, zodat een still eronder zichtbaar blijft.
  final bool poster;
  /// Real frame width/height once the HLS picture is ready.
  final ValueChanged<double>? onIntrinsicAspect;
  /// Poster-modus verbergt fouten; parent kan dan iets anders tonen.
  final VoidCallback? onFailed;

  @override
  ConsumerState<CameraPlayer> createState() => _CameraPlayerState();
}

class _CameraPlayerState extends ConsumerState<CameraPlayer> {
  VideoPlayerController? _ctrl;
  bool _ready = false;
  String? _err;
  Size? _frozenSize;
  late bool _muted;
  Timer? _liveChase;
  Timer? _readyTimeout;
  Duration _lastPosition = Duration.zero;
  int _stallTicks = 0;
  bool _failedNotified = false;

  @override
  void initState() {
    super.initState();
    _muted = widget.muted;
    _armReadyTimeout();
    _init();
  }

  void _armReadyTimeout() {
    _readyTimeout?.cancel();
    // De server wacht tot het eerste HLS-segment een keyframe heeft.
    // Die wacht plus het eerste segment moet binnen deze tijd passen.
    _readyTimeout = Timer(const Duration(seconds: 20), () {
      if (!mounted || _failedNotified) return;
      if (_frozenSize != null && _ready && (_ctrl?.value.isPlaying ?? false)) {
        return;
      }
      _notifyFailed();
    });
  }

  void _notifyFailed() {
    if (_failedNotified) return;
    _failedNotified = true;
    _readyTimeout?.cancel();
    widget.onFailed?.call();
  }

  Map<String, String> _authHeaders() {
    final token = ref.read(authProvider).token;
    if (token == null) return const {};
    return {'authorization': 'Bearer $token'};
  }

  Future<void> _init() async {
    try {
      final c = VideoPlayerController.networkUrl(
        Uri.parse(widget.hlsUrl),
        httpHeaders: _authHeaders(),
        videoPlayerOptions: VideoPlayerOptions(
          allowBackgroundPlayback: false,
          mixWithOthers: true,
        ),
      );
      await c.initialize();
      await c.setLooping(false);
      await c.setVolume(_muted ? 0 : 1);
      c.addListener(_onVideoValue);
      await c.play();
      if (!mounted) {
        c.removeListener(_onVideoValue);
        await c.dispose();
        return;
      }
      _ctrl = c;
      _captureSize(c);
      setState(() => _ready = true);
      if (_frozenSize != null) _readyTimeout?.cancel();
      _startLiveChase(c);
    } catch (e) {
      if (!mounted) return;
      setState(() => _err = '$e');
      _notifyFailed();
    }
  }

  void _captureSize(VideoPlayerController c) {
    if (_frozenSize != null) return;
    final size = c.value.size;
    if (size.width < 64 || size.height < 64) return;
    _frozenSize = size;
    _readyTimeout?.cancel();
    _reportAspect(size);
  }

  void _onVideoValue() {
    final c = _ctrl;
    if (c == null || _frozenSize != null) return;
    _captureSize(c);
    if (_frozenSize != null && mounted) setState(() {});
  }

  void _reportAspect(Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final aspect = size.width / size.height;
    if (!aspect.isFinite || aspect < 0.2 || aspect > 5) return;
    widget.onIntrinsicAspect?.call(aspect);
  }

  void _startLiveChase(VideoPlayerController c) {
    _liveChase?.cancel();
    _liveChase = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!mounted || _ctrl != c || !c.value.isInitialized) return;
      final pos = c.value.position;
      final dur = c.value.duration;

      // Detect stall: position unchanged while supposedly playing.
      if (c.value.isPlaying && pos == _lastPosition) {
        _stallTicks++;
      } else {
        _stallTicks = 0;
      }
      _lastPosition = pos;

      if (dur.inMilliseconds <= 0) return;

      final lag = dur - pos;
      if (lag > const Duration(seconds: 6) || _stallTicks >= 2) {
        final target = dur - const Duration(seconds: 2);
        if (target > Duration.zero) {
          await c.seekTo(target);
          _stallTicks = 0;
          if (!c.value.isPlaying) await c.play();
        } else if (_stallTicks >= 4) {
          // Live HLS zonder bruikbare duration die toch stilstaat.
          _notifyFailed();
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant CameraPlayer old) {
    super.didUpdateWidget(old);
    if (old.hlsUrl != widget.hlsUrl) {
      _liveChase?.cancel();
      _readyTimeout?.cancel();
      _ctrl?.removeListener(_onVideoValue);
      _ctrl?.dispose();
      _ctrl = null;
      _ready = false;
      _frozenSize = null;
      _err = null;
      _stallTicks = 0;
      _lastPosition = Duration.zero;
      _failedNotified = false;
      _armReadyTimeout();
      _init();
    }
  }

  @override
  void dispose() {
    _liveChase?.cancel();
    _readyTimeout?.cancel();
    _ctrl?.removeListener(_onVideoValue);
    _ctrl?.dispose();
    super.dispose();
  }

  void _toggleMute() {
    if (_ctrl == null) return;
    setState(() => _muted = !_muted);
    _ctrl!.setVolume(_muted ? 0 : 1);
  }

  @override
  Widget build(BuildContext context) {
    final stack = Stack(
      fit: StackFit.expand,
      children: [
        if (!widget.poster) Container(color: Colors.black),
        if (_ready && _ctrl != null && _frozenSize != null)
          FittedBox(
            fit: widget.fit,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: _frozenSize!.width,
              height: _frozenSize!.height,
              child: VideoPlayer(_ctrl!),
            ),
          )
        else if (_err != null && !widget.poster)
          Center(
            child: Icon(Icons.videocam_off_outlined,
                color: Colors.white54, size: 32),
          )
        else if (!_ready && !widget.poster)
          Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: LuxeColors.brass,
              ),
            ),
          ),
        if (widget.showLiveBadge && _ready)
          const Positioned(
            top: 10,
            left: 10,
            child: _LiveBadge(),
          ),
        if (widget.interactive)
          Positioned(
            bottom: 10,
            right: 10,
            child: _MuteButton(muted: _muted, onTap: _toggleMute),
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
            _PulseDot(),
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
  const _PulseDot();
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
          decoration: const BoxDecoration(
            color: Color(0xFFE44B4B),
            shape: BoxShape.circle,
          ),
        ),
      );
}

class _MuteButton extends StatelessWidget {
  const _MuteButton({required this.muted, required this.onTap});
  final bool muted;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(
            color: Colors.black54,
            shape: BoxShape.circle,
          ),
          child: Icon(
            muted ? Icons.volume_off : Icons.volume_up,
            color: Colors.white,
            size: 18,
          ),
        ),
      );
}
