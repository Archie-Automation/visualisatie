import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme.dart';

/// How much of the parent the camera frame may use.
/// 1 sizes the picture to the largest box that still fits, with no inset.
const kLiveVideoStageFactor = 1.0;

/// Full-bleed camera/intercom stage: fills the parent, clips to a rounded
/// frame, shadow outside the clip so the picture can run edge-to-edge.
class LiveVideoStage extends StatelessWidget {
  const LiveVideoStage({
    super.key,
    required this.child,
    this.heroTag,
    this.radius = 22,
  });

  final Widget child;
  final String? heroTag;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final stage = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: LuxeShadows.darkLift,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: child,
      ),
    );
    final tag = heroTag;
    if (tag == null) return stage;
    return Hero(tag: tag, child: stage);
  }
}

/// Rounded live frame: at most [factor] of the parent, sized to [aspectRatio]
/// so the picture is fully visible and not stretched or cropped.
///
/// Pass the stream's real ratio once it is known. A configured 16:9 box
/// around a different stream is what leaves the black bars.
class LiveVideoFittedStage extends StatelessWidget {
  const LiveVideoFittedStage({
    super.key,
    required this.aspectRatio,
    required this.child,
    this.heroTag,
    this.factor = kLiveVideoStageFactor,
  });

  final double aspectRatio;
  final Widget child;
  final String? heroTag;
  final double factor;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth * factor;
        final maxH = constraints.maxHeight * factor;
        final ar = aspectRatio > 0.1 ? aspectRatio : 16 / 9;
        var width = maxW;
        var height = width / ar;
        if (height > maxH) {
          height = maxH;
          width = height * ar;
        }
        return Center(
          child: SizedBox(
            width: width,
            height: height,
            child: LiveVideoStage(heroTag: heroTag, child: child),
          ),
        );
      },
    );
  }
}

/// Last committed frame ratio per camera. Reopening starts at this size
/// instead of the configured 16:9 and then growing when live starts.
final Map<Object, double> _cameraFrameAspect = {};

double? cachedCameraFrameAspect(Object id) => _cameraFrameAspect[id];

void rememberCameraFrameAspect(Object id, double aspect) {
  _cameraFrameAspect[id] = aspect;
}

void clearCameraFrameAspectCache() => _cameraFrameAspect.clear();

bool _plausibleFrameAspect(double aspect) =>
    aspect.isFinite && aspect >= 0.2 && aspect <= 5;

/// Snapshot + live in één frame.
///
/// Zonder cache: onzichtbaar tot de eerste echte JPEG/stream-meting, dan pas
/// tonen op die maat. Zo geen “klein → groot”-sprong tijdens laden. Met cache
/// meteen zichtbaar op de onthouden verhouding; latere metingen wijzigen de
/// layout niet meer.
class LiveVideoHuggingStage extends StatefulWidget {
  const LiveVideoHuggingStage({
    super.key,
    required this.fallbackAspect,
    required this.builder,
    this.identity,
    this.heroTag,
    this.factor = kLiveVideoStageFactor,
  });

  final double fallbackAspect;
  final Widget Function(ValueChanged<double> onIntrinsicAspect) builder;
  final Object? identity;
  final String? heroTag;
  final double factor;

  @override
  State<LiveVideoHuggingStage> createState() => _LiveVideoHuggingStageState();
}

class _LiveVideoHuggingStageState extends State<LiveVideoHuggingStage> {
  late double _aspect;
  bool _locked = false;
  bool _revealed = false;
  Timer? _revealDeadline;

  @override
  void initState() {
    super.initState();
    _resetForIdentity();
  }

  @override
  void dispose() {
    _revealDeadline?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant LiveVideoHuggingStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identity != widget.identity) {
      _resetForIdentity();
    }
  }

  void _resetForIdentity() {
    _revealDeadline?.cancel();
    _aspect = _initialAspect();
    final id = widget.identity;
    final cached = id != null && cachedCameraFrameAspect(id) != null;
    _locked = cached;
    _revealed = cached;
    if (!_revealed) {
      // Snapshot/stream kan uitblijven: toon fallback i.p.v. leeg te blijven.
      _revealDeadline = Timer(const Duration(milliseconds: 900), () {
        if (!mounted || _revealed) return;
        setState(() {
          _revealed = true;
          _locked = true;
        });
      });
    }
  }

  double _initialAspect() {
    final id = widget.identity;
    final cached = id == null ? null : cachedCameraFrameAspect(id);
    return cached ?? widget.fallbackAspect;
  }

  void _onIntrinsic(double aspect) {
    if (!_plausibleFrameAspect(aspect)) return;
    final id = widget.identity;
    if (id != null) rememberCameraFrameAspect(id, aspect);
    if (_locked) {
      if (!_revealed && mounted) {
        _revealDeadline?.cancel();
        setState(() => _revealed = true);
      }
      return;
    }
    _locked = true;
    _revealDeadline?.cancel();
    if (!mounted) return;
    setState(() {
      if ((aspect - _aspect).abs() >= 0.02) _aspect = aspect;
      _revealed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: _revealed ? 1 : 0,
      child: LiveVideoFittedStage(
        aspectRatio: _aspect,
        heroTag: widget.heroTag,
        factor: widget.factor,
        // Geen zwarte letterbox: cover vult het frame; achtergrond alleen als
        // er nog geen pixels zijn.
        child: ColoredBox(
          color: const Color(0xFF121212),
          child: widget.builder(_onIntrinsic),
        ),
      ),
    );
  }
}
