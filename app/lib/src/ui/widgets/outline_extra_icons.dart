import 'package:flutter/material.dart';

import 'campfire_icon.dart';

/// Sentinels — render via [iconWidgetForData], niet [Icon].
const IconData aanwezigIconData = IconData(0xF005);
const IconData afwezigIconData = IconData(0xF006);
const IconData kerstboomIconData = IconData(0xF007);
const IconData reklamebordIconData = IconData(0xF008);
const IconData tuinverlichtingIconData = IconData(0xF009);

/// Aanwezig: huis met vink —zelfde outline-taal als scope/gate.
class AanwezigIcon extends StatelessWidget {
  const AanwezigIcon({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _AanwezigPainter(color),
        size: Size.square(size),
      );
}

/// Afwezig: huis met open deur — geen stick figures.
class AfwezigIcon extends StatelessWidget {
  const AfwezigIcon({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _AfwezigPainter(color),
        size: Size.square(size),
      );
}

class KerstboomIcon extends StatelessWidget {
  const KerstboomIcon({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _KerstboomPainter(color),
        size: Size.square(size),
      );
}

class ReklamebordIcon extends StatelessWidget {
  const ReklamebordIcon({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _ReklamebordPainter(color),
        size: Size.square(size),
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
        size: Size.square(size),
      );
}

Paint _stroke(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

/// Gedeelde 24-unit helpers (zelfde raster als [GateIcon] / BuildingIcon).
mixin _Grid24 {
  void line(
    Canvas canvas,
    Paint paint,
    double u,
    double x1,
    double y1,
    double x2,
    double y2,
  ) {
    canvas.drawLine(Offset(x1 * u, y1 * u), Offset(x2 * u, y2 * u), paint);
  }

  void poly(
    Canvas canvas,
    Paint paint,
    double u,
    List<Offset> pts, {
    bool close = false,
  }) {
    if (pts.isEmpty) return;
    final path = Path()..moveTo(pts.first.dx * u, pts.first.dy * u);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx * u, pts[i].dy * u);
    }
    if (close) path.close();
    canvas.drawPath(path, paint);
  }
}

class _AanwezigPainter extends CustomPainter with _Grid24 {
  _AanwezigPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final pen = _stroke(color, materialOutlineStroke(size.width));

    // Huis
    poly(canvas, pen, u, const [
      Offset(4, 11),
      Offset(12, 4),
      Offset(20, 11),
    ]);
    line(canvas, pen, u, 6, 11, 6, 20.5);
    line(canvas, pen, u, 18, 11, 18, 20.5);
    line(canvas, pen, u, 6, 20.5, 18, 20.5);

    // Deur
    line(canvas, pen, u, 10.2, 14.5, 10.2, 20.5);
    line(canvas, pen, u, 13.8, 14.5, 13.8, 20.5);
    line(canvas, pen, u, 10.2, 14.5, 13.8, 14.5);

    // Vink (aanwezig)
    poly(canvas, pen, u, const [
      Offset(8.2, 9.4),
      Offset(10.4, 11.4),
      Offset(15.6, 7.2),
    ]);
  }

  @override
  bool shouldRepaint(covariant _AanwezigPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _AfwezigPainter extends CustomPainter with _Grid24 {
  _AfwezigPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final pen = _stroke(color, materialOutlineStroke(size.width));

    // Huis
    poly(canvas, pen, u, const [
      Offset(3.5, 11),
      Offset(11.5, 4),
      Offset(19.5, 11),
    ]);
    line(canvas, pen, u, 5.5, 11, 5.5, 20.5);
    line(canvas, pen, u, 17.5, 11, 17.5, 20.5);
    line(canvas, pen, u, 5.5, 20.5, 17.5, 20.5);

    // Open deur (naar buiten geklapt)
    line(canvas, pen, u, 9.8, 14.2, 9.8, 20.5);
    poly(canvas, pen, u, const [
      Offset(9.8, 14.2),
      Offset(14.6, 13.2),
      Offset(14.6, 20.5),
      Offset(9.8, 20.5),
    ]);

    // Pijl naar buiten
    line(canvas, pen, u, 15.2, 8.2, 21.2, 8.2);
    poly(canvas, pen, u, const [
      Offset(19.0, 6.2),
      Offset(21.4, 8.2),
      Offset(19.0, 10.2),
    ]);
  }

  @override
  bool shouldRepaint(covariant _AfwezigPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _KerstboomPainter extends CustomPainter with _Grid24 {
  _KerstboomPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final pen = _stroke(color, materialOutlineStroke(size.width));

    // Drie outline-lagen
    poly(canvas, pen, u, const [
      Offset(12, 5.5),
      Offset(16.2, 11.2),
      Offset(7.8, 11.2),
    ], close: true);
    poly(canvas, pen, u, const [
      Offset(12, 9.5),
      Offset(17.6, 15.4),
      Offset(6.4, 15.4),
    ], close: true);
    poly(canvas, pen, u, const [
      Offset(12, 13.4),
      Offset(19.0, 19.6),
      Offset(5.0, 19.6),
    ], close: true);

    // Stam
    line(canvas, pen, u, 12, 19.6, 12, 21.6);
    line(canvas, pen, u, 10.2, 21.6, 13.8, 21.6);

    // Eenvoudige top-diamant (geen ster-ballonnen)
    poly(canvas, pen, u, const [
      Offset(12, 2.4),
      Offset(13.4, 4.0),
      Offset(12, 5.5),
      Offset(10.6, 4.0),
    ], close: true);
  }

  @override
  bool shouldRepaint(covariant _KerstboomPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ReklamebordPainter extends CustomPainter with _Grid24 {
  _ReklamebordPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final pen = _stroke(color, materialOutlineStroke(size.width));

    // Poten
    line(canvas, pen, u, 7.5, 14.5, 7.5, 21.4);
    line(canvas, pen, u, 16.5, 14.5, 16.5, 21.4);

    // Bord
    final board = RRect.fromRectAndRadius(
      Rect.fromLTRB(4.2 * u, 3.6 * u, 19.8 * u, 14.5 * u),
      Radius.circular(1.4 * u),
    );
    canvas.drawRRect(board, pen);

    // Één content-streep (Material-achtig, niet “tekstregels”)
    line(canvas, pen, u, 7.2, 9.0, 16.8, 9.0);
  }

  @override
  bool shouldRepaint(covariant _ReklamebordPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _TuinverlichtingPainter extends CustomPainter with _Grid24 {
  _TuinverlichtingPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final pen = _stroke(color, materialOutlineStroke(size.width));

    // Paal + voet
    line(canvas, pen, u, 12, 12.5, 12, 20.2);
    line(canvas, pen, u, 8.6, 21.2, 15.4, 21.2);

    // Lanternenkop (rechthoek + kap) — geen stralen
    final head = RRect.fromRectAndRadius(
      Rect.fromLTRB(8.4 * u, 6.8 * u, 15.6 * u, 12.5 * u),
      Radius.circular(1.1 * u),
    );
    canvas.drawRRect(head, pen);
    poly(canvas, pen, u, const [
      Offset(7.6, 6.8),
      Offset(12, 3.4),
      Offset(16.4, 6.8),
    ]);
  }

  @override
  bool shouldRepaint(covariant _TuinverlichtingPainter oldDelegate) =>
      oldDelegate.color != color;
}
