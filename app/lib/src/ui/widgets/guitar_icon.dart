import 'package:flutter/material.dart';

import 'campfire_icon.dart';

/// Sentinel — render via [iconWidgetForData], niet [Icon].
const IconData guitarIconData = IconData(0xF00A);

/// Akoestische gitaar, Material-outline gewicht (zelfde taal als gate/heater).
class GuitarIcon extends StatelessWidget {
  const GuitarIcon({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _GuitarPainter(color),
    );
  }
}

class _GuitarPainter extends CustomPainter {
  _GuitarPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final stroke = materialOutlineStroke(size.width);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Body: twee overlappende ovalen (onder + boven), licht schuin.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(10.2 * u, 15.6 * u),
        width: 11.2 * u,
        height: 10.4 * u,
      ),
      pen,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(11.4 * u, 10.8 * u),
        width: 8.6 * u,
        height: 7.2 * u,
      ),
      pen,
    );

    // Klankgat
    canvas.drawCircle(Offset(11.0 * u, 13.2 * u), 1.55 * u, pen);

    // Brug
    canvas.drawLine(
      Offset(8.4 * u, 17.6 * u),
      Offset(13.6 * u, 17.6 * u),
      pen,
    );

    // Hals
    canvas.drawLine(
      Offset(14.6 * u, 8.6 * u),
      Offset(19.2 * u, 4.0 * u),
      pen,
    );
    canvas.drawLine(
      Offset(15.6 * u, 9.4 * u),
      Offset(20.2 * u, 4.8 * u),
      pen,
    );

    // Kop / stemmechanieken (eenvoudige kopplaat)
    final head = Path()
      ..moveTo(18.6 * u, 3.2 * u)
      ..lineTo(21.4 * u, 2.4 * u)
      ..lineTo(22.0 * u, 4.6 * u)
      ..lineTo(19.4 * u, 5.2 * u)
      ..close();
    canvas.drawPath(head, pen);
  }

  @override
  bool shouldRepaint(covariant _GuitarPainter oldDelegate) =>
      oldDelegate.color != color;
}
