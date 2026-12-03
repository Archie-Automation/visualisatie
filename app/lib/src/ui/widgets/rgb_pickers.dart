import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../theme.dart';

/// HSV-kleurenwiel (zelfde als op de rgbw-tegel).
class HsvWheelPicker extends StatefulWidget {
  const HsvWheelPicker({
    super.key,
    required this.hue,
    required this.saturation,
    required this.onChanged,
    required this.onChangeEnd,
    this.diameter = 200,
  });

  final double hue; // 0–360
  final double saturation; // 0–1
  final void Function(double hue, double sat) onChanged;
  final void Function(double hue, double sat) onChangeEnd;
  final double diameter;

  @override
  State<HsvWheelPicker> createState() => _HsvWheelPickerState();
}

class _HsvWheelPickerState extends State<HsvWheelPicker> {
  Offset? _down;
  bool _moved = false;

  void _handle(Offset local, bool isEnd) {
    final r = widget.diameter / 2;
    final dx = local.dx - r;
    final dy = local.dy - r;
    final dist = math.sqrt(dx * dx + dy * dy);
    final sat = (dist / r).clamp(0.0, 1.0);
    final angle = math.atan2(dy, dx);
    final hue = (angle * 180 / math.pi + 360) % 360;
    if (isEnd) {
      widget.onChangeEnd(hue, sat);
    } else {
      widget.onChanged(hue, sat);
    }
  }

  void _finish() {
    final down = _down;
    if (!_moved && down != null) {
      _handle(down, true);
    } else {
      widget.onChangeEnd(widget.hue, widget.saturation);
    }
    _down = null;
    _moved = false;
  }

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: <Type, GestureRecognizerFactory>{
        _WheelPanRecognizer:
            GestureRecognizerFactoryWithHandlers<_WheelPanRecognizer>(
          () => _WheelPanRecognizer(),
          (instance) {
            instance
              ..onDown = (d) {
                _moved = false;
                _down = d.localPosition;
                _handle(d.localPosition, false);
              }
              ..onStart = (d) {
                _moved = true;
                _handle(d.localPosition, false);
              }
              ..onUpdate = (d) {
                _moved = true;
                _handle(d.localPosition, false);
              }
              ..onEnd = (_) => _finish();
          },
        ),
      },
      child: CustomPaint(
        size: Size(widget.diameter, widget.diameter),
        painter: _HsvWheelPainter(
          hue: widget.hue,
          saturation: widget.saturation,
        ),
      ),
    );
  }
}

class _WheelPanRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _HsvWheelPainter extends CustomPainter {
  _HsvWheelPainter({required this.hue, required this.saturation});
  final double hue;
  final double saturation;

  static const _hueColors = [
    Color(0xFFFF0000),
    Color(0xFFFF8000),
    Color(0xFFFFFF00),
    Color(0xFF80FF00),
    Color(0xFF00FF00),
    Color(0xFF00FF80),
    Color(0xFF00FFFF),
    Color(0xFF0080FF),
    Color(0xFF0000FF),
    Color(0xFF8000FF),
    Color(0xFFFF00FF),
    Color(0xFFFF0080),
    Color(0xFFFF0000),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final center = Offset(r, r);
    final rect = Rect.fromCircle(center: center, radius: r);

    canvas.drawCircle(
      center,
      r,
      Paint()..shader = SweepGradient(colors: _hueColors).createShader(rect),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [Colors.white, Colors.white.withValues(alpha: 0)],
        ).createShader(rect),
    );
    canvas.drawCircle(
      center,
      r - 1,
      Paint()
        ..color = const Color(0x30000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    final angle = hue * math.pi / 180;
    final pickerPos = center +
        Offset(math.cos(angle) * saturation * r,
            math.sin(angle) * saturation * r);
    final indicatorColor =
        HSVColor.fromAHSV(1, hue, saturation, 1).toColor();

    canvas.drawCircle(pickerPos, 13, Paint()..color = Colors.white);
    canvas.drawCircle(pickerPos, 11, Paint()..color = indicatorColor);
    canvas.drawCircle(
      pickerPos,
      13,
      Paint()
        ..color = const Color(0x50000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_HsvWheelPainter old) =>
      hue != old.hue || saturation != old.saturation;
}

/// Gradientbalk (helderheid / CW–WW).
class LuxeGradientBar extends StatefulWidget {
  const LuxeGradientBar({
    super.key,
    required this.value,
    required this.colors,
    required this.onChanged,
    required this.onChangeEnd,
    this.label,
    this.thumbColor,
    this.height = 22,
  });

  final double value; // 0–1
  final List<Color> colors;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;
  final String? label;
  final Color? thumbColor;
  final double height;

  @override
  State<LuxeGradientBar> createState() => _LuxeGradientBarState();
}

class _LuxeGradientBarState extends State<LuxeGradientBar> {
  bool _dragging = false;

  void _tap(double x, double w, bool end) {
    final v = (x / w).clamp(0.0, 1.0);
    if (end) {
      widget.onChangeEnd(v);
    } else {
      widget.onChanged(v);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.label != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              widget.label!,
              style: TextStyle(
                color: LuxeColors.inkSoft,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
              ),
            ),
          ),
        LayoutBuilder(
          builder: (ctx, bc) {
            final w = bc.maxWidth;
            final h = widget.height;
            final thumbR = h / 2 + 2;
            final barLeft = thumbR;
            final barWidth = w - thumbR * 2;
            final thumbX = barLeft + widget.value * barWidth;

            return GestureDetector(
              onHorizontalDragStart: (_) => setState(() => _dragging = true),
              onHorizontalDragUpdate: (e) =>
                  _tap(e.localPosition.dx - barLeft, barWidth, false),
              onHorizontalDragEnd: (_) {
                setState(() => _dragging = false);
                widget.onChangeEnd(widget.value);
              },
              onTapDown: (e) =>
                  _tap(e.localPosition.dx - barLeft, barWidth, true),
              child: SizedBox(
                width: w,
                height: h + 8,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      left: barLeft,
                      width: barWidth,
                      child: Container(
                        height: h,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: widget.colors),
                          borderRadius: BorderRadius.circular(h / 2),
                          border: Border.all(
                            color: LuxeColors.line,
                            width: 0.5,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: thumbX - thumbR,
                      child: AnimatedContainer(
                        duration: _dragging
                            ? Duration.zero
                            : const Duration(milliseconds: 80),
                        width: thumbR * 2,
                        height: thumbR * 2,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.thumbColor ?? Colors.white,
                          border: Border.all(
                            color: LuxeColors.ink.withValues(alpha: 0.18),
                            width: 1.5,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x40000000),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
