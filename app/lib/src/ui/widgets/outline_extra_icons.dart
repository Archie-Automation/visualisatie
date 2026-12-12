import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'campfire_icon.dart';

/// Sentinels — render via [iconWidgetForData], niet [Icon].
const IconData aanwezigIconData = IconData(0xF005);
const IconData afwezigIconData = IconData(0xF006);
const IconData kerstboomIconData = IconData(0xF007);
const IconData reklamebordIconData = IconData(0xF008);
const IconData tuinverlichtingIconData = IconData(0xF009);

/// Jung-stijl: poppetje ín het huis.
class AanwezigIcon extends StatelessWidget {
  const AanwezigIcon({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _PresencePainter(color: color, inside: true),
        size: Size(size, size),
      );
}

/// Jung-stijl: poppetje náást het huis.
class AfwezigIcon extends StatelessWidget {
  const AfwezigIcon({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _PresencePainter(color: color, inside: false),
        size: Size(size, size),
      );
}

class KerstboomIcon extends StatelessWidget {
  const KerstboomIcon({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _KerstboomPainter(color),
        size: Size(size, size),
      );
}

class ReklamebordIcon extends StatelessWidget {
  const ReklamebordIcon({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _ReklamebordPainter(color),
        size: Size(size, size),
      );
}

class TuinverlichtingIcon extends StatelessWidget {
  const TuinverlichtingIcon({
    super.key,
    required this.size,
    required this.color,
  });

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _TuinverlichtingPainter(color),
        size: Size(size, size),
      );
}

Paint _pen(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

class _PresencePainter extends CustomPainter {
  _PresencePainter({required this.color, required this.inside});

  final Color color;
  final bool inside;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final stroke = materialOutlineStroke(s);
    final line = _pen(color, stroke);

    // Huis links (aanwezig) of iets smaller links (afwezig = ruimte voor poppetje).
    final houseLeft = inside ? s * 0.14 : s * 0.06;
    final houseRight = inside ? s * 0.86 : s * 0.58;
    final eaves = s * 0.10;
    final ridge = Offset((houseLeft + houseRight) / 2, s * 0.16);
    final wallTop = s * 0.42;
    final wallBottom = s * 0.90;

    final house = Path()
      ..moveTo(houseLeft - eaves * 0.15, wallTop)
      ..lineTo(ridge.dx, ridge.dy)
      ..lineTo(houseRight + eaves * 0.15, wallTop)
      ..lineTo(houseRight, wallTop)
      ..lineTo(houseRight, wallBottom)
      ..lineTo(houseLeft, wallBottom)
      ..lineTo(houseLeft, wallTop)
      ..close();
    canvas.drawPath(house, line);

    // Daklijn scherp houden.
    canvas.drawLine(
      Offset(houseLeft - eaves * 0.15, wallTop),
      ridge,
      line,
    );
    canvas.drawLine(
      ridge,
      Offset(houseRight + eaves * 0.15, wallTop),
      line,
    );

    void drawPerson(double cx, double headY, double scale) {
      final headR = s * 0.055 * scale;
      final bodyTop = headY + headR + s * 0.02;
      final bodyBottom = headY + s * 0.28 * scale;
      canvas.drawCircle(Offset(cx, headY), headR, line);
      canvas.drawLine(Offset(cx, bodyTop), Offset(cx, bodyBottom), line);
      // Armen
      canvas.drawLine(
        Offset(cx - s * 0.07 * scale, bodyTop + s * 0.06 * scale),
        Offset(cx + s * 0.07 * scale, bodyTop + s * 0.06 * scale),
        line,
      );
      // Benen
      canvas.drawLine(
        Offset(cx, bodyBottom),
        Offset(cx - s * 0.06 * scale, bodyBottom + s * 0.10 * scale),
        line,
      );
      canvas.drawLine(
        Offset(cx, bodyBottom),
        Offset(cx + s * 0.06 * scale, bodyBottom + s * 0.10 * scale),
        line,
      );
    }

    if (inside) {
      drawPerson((houseLeft + houseRight) / 2, s * 0.52, 1.0);
    } else {
      drawPerson(s * 0.78, s * 0.48, 1.05);
    }
  }

  @override
  bool shouldRepaint(covariant _PresencePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.inside != inside;
}

class _KerstboomPainter extends CustomPainter {
  _KerstboomPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final stroke = materialOutlineStroke(s);
    final line = _pen(color, stroke);

    // Stam
    canvas.drawLine(
      Offset(s * 0.50, s * 0.78),
      Offset(s * 0.50, s * 0.92),
      line,
    );
    canvas.drawLine(
      Offset(s * 0.40, s * 0.92),
      Offset(s * 0.60, s * 0.92),
      line,
    );

    Path tier(double topY, double bottomY, double halfW) {
      final midX = s * 0.50;
      return Path()
        ..moveTo(midX, topY)
        ..lineTo(midX + halfW, bottomY)
        ..lineTo(midX - halfW, bottomY)
        ..close();
    }

    canvas.drawPath(tier(s * 0.28, s * 0.48, s * 0.18), line);
    canvas.drawPath(tier(s * 0.40, s * 0.62, s * 0.26), line);
    canvas.drawPath(tier(s * 0.52, s * 0.78, s * 0.34), line);

    // Ster
    final starC = Offset(s * 0.50, s * 0.16);
    final outer = s * 0.08;
    final inner = s * 0.035;
    final star = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? outer : inner;
      final a = -math.pi / 2 + i * math.pi / 5;
      final p = Offset(starC.dx + math.cos(a) * r, starC.dy + math.sin(a) * r);
      if (i == 0) {
        star.moveTo(p.dx, p.dy);
      } else {
        star.lineTo(p.dx, p.dy);
      }
    }
    star.close();
    canvas.drawPath(star, line);

    // Bal-ornamenten
    final fill = Paint()..color = color;
    for (final p in [
      Offset(s * 0.42, s * 0.55),
      Offset(s * 0.58, s * 0.58),
      Offset(s * 0.48, s * 0.70),
    ]) {
      canvas.drawCircle(p, s * 0.025, fill);
    }
  }

  @override
  bool shouldRepaint(covariant _KerstboomPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ReklamebordPainter extends CustomPainter {
  _ReklamebordPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final stroke = materialOutlineStroke(s);
    final line = _pen(color, stroke);

    // Twee poten
    canvas.drawLine(Offset(s * 0.28, s * 0.55), Offset(s * 0.28, s * 0.92), line);
    canvas.drawLine(Offset(s * 0.72, s * 0.55), Offset(s * 0.72, s * 0.92), line);

    // Bord
    final board = RRect.fromRectAndRadius(
      Rect.fromLTRB(s * 0.12, s * 0.12, s * 0.88, s * 0.58),
      Radius.circular(s * 0.04),
    );
    canvas.drawRRect(board, line);

    // "Tekst"-strepen op het bord
    canvas.drawLine(Offset(s * 0.24, s * 0.28), Offset(s * 0.76, s * 0.28), line);
    canvas.drawLine(Offset(s * 0.30, s * 0.40), Offset(s * 0.70, s * 0.40), line);
  }

  @override
  bool shouldRepaint(covariant _ReklamebordPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _TuinverlichtingPainter extends CustomPainter {
  _TuinverlichtingPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final stroke = materialOutlineStroke(s);
    final line = _pen(color, stroke);

    // Paal
    canvas.drawLine(Offset(s * 0.50, s * 0.42), Offset(s * 0.50, s * 0.82), line);
    // Voetplaat
    canvas.drawLine(Offset(s * 0.34, s * 0.88), Offset(s * 0.66, s * 0.88), line);

    // Lampenkap (padverlichting)
    final shade = Path()
      ..moveTo(s * 0.28, s * 0.38)
      ..lineTo(s * 0.50, s * 0.14)
      ..lineTo(s * 0.72, s * 0.38)
      ..close();
    canvas.drawPath(shade, line);

    // Lichtbol onder de kap
    canvas.drawCircle(Offset(s * 0.50, s * 0.42), s * 0.07, line);

    // Lichtstralen
    canvas.drawLine(Offset(s * 0.18, s * 0.30), Offset(s * 0.28, s * 0.36), line);
    canvas.drawLine(Offset(s * 0.82, s * 0.30), Offset(s * 0.72, s * 0.36), line);
    canvas.drawLine(Offset(s * 0.50, s * 0.04), Offset(s * 0.50, s * 0.12), line);
  }

  @override
  bool shouldRepaint(covariant _TuinverlichtingPainter oldDelegate) =>
      oldDelegate.color != color;
}
