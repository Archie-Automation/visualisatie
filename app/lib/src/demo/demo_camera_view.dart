import 'package:flutter/material.dart';

/// Stilstaand demobeeld. Geen stream — wel een herkenbare camera-/intercomweergave.
class DemoCameraView extends StatelessWidget {
  const DemoCameraView({
    super.key,
    required this.label,
    required this.seed,
    this.expand = false,
    this.aspectRatio = 16 / 9,
    this.doorStation = false,
    this.radius = 18,
  });

  final String label;
  final String seed;
  final bool expand;
  final double aspectRatio;

  /// Deuropname van een intercom, in plaats van het getekende camerabeeld.
  final bool doorStation;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final view = DecoratedBox(
      decoration: BoxDecoration(gradient: _gradient(seed)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (doorStation)
            Image.asset(
              'assets/images/demo_intercom.jpg',
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) =>
                  CustomPaint(painter: _DemoScenePainter(seed.hashCode, door: true)),
            )
          else
            CustomPaint(painter: _DemoScenePainter(seed.hashCode)),
          // Lichte scanlines → CCTV-feel
          const Positioned.fill(child: _Scanlines()),
          Positioned(
            left: 12,
            top: 10,
            child: Text(
              _timestamp(seed),
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
                shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
              ),
            ),
          ),
          Positioned(
            left: 12,
            bottom: 12,
            right: 12,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 13,
                shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
              ),
            ),
          ),
          const Positioned(
            top: 10,
            right: 10,
            child: _DemoChip(),
          ),
        ],
      ),
    );
    final frame = expand
        ? view
        : AspectRatio(aspectRatio: aspectRatio, child: view);
    if (radius <= 0) return frame;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: frame,
    );
  }
}

String _timestamp(String seed) {
  final now = DateTime.now();
  final h = now.hour.toString().padLeft(2, '0');
  final m = now.minute.toString().padLeft(2, '0');
  final s = ((seed.hashCode.abs() % 50) + now.second % 10)
      .toString()
      .padLeft(2, '0');
  return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}  $h:$m:$s';
}

class _Scanlines extends StatelessWidget {
  const _Scanlines();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(painter: _ScanlinePainter()),
    );
  }
}

class _ScanlinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0x14000000);
    for (var y = 0.0; y < size.height; y += 3) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _DemoChip extends StatelessWidget {
  const _DemoChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(30),
      ),
      child: const Text(
        'DEMO',
        style: TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

LinearGradient _gradient(String seed) {
  final n = seed.hashCode.abs();
  final hues = <List<Color>>[
    [const Color(0xFF1C2838), const Color(0xFF3D5A4C)],
    [const Color(0xFF243044), const Color(0xFF6A5340)],
    [const Color(0xFF1A2430), const Color(0xFF3E4E68)],
    [const Color(0xFF2A241C), const Color(0xFF4E5A3A)],
    [const Color(0xFF1E2430), const Color(0xFF4A5568)],
  ];
  final pair = hues[n % hues.length];
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: pair,
  );
}

enum _SceneKind { garden, driveway, facade, door }

class _DemoScenePainter extends CustomPainter {
  _DemoScenePainter(this.salt, {this.door = false});
  final int salt;
  final bool door;

  _SceneKind get _kind {
    if (door) return _SceneKind.door;
    return _SceneKind.values[salt.abs() % (_SceneKind.values.length - 1)];
  }

  @override
  void paint(Canvas canvas, Size size) {
    switch (_kind) {
      case _SceneKind.garden:
        _paintGarden(canvas, size);
      case _SceneKind.driveway:
        _paintDriveway(canvas, size);
      case _SceneKind.facade:
        _paintFacade(canvas, size);
      case _SceneKind.door:
        _paintDoor(canvas, size);
    }
  }

  void _paintSky(Canvas canvas, Size size, Color top, Color bottom) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ).createShader(rect),
    );
  }

  void _paintGarden(Canvas canvas, Size size) {
    _paintSky(canvas, size, const Color(0xFF6FA8C9), const Color(0xFFB8D4E8));
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.55, size.width, size.height * 0.45),
      Paint()..color = const Color(0xFF3F6B3A),
    );
    // Hedge
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width * 0.05,
          size.height * 0.48,
          size.width * 0.9,
          size.height * 0.12,
        ),
        const Radius.circular(8),
      ),
      Paint()..color = const Color(0xFF2F5230),
    );
    // Patio
    canvas.drawRect(
      Rect.fromLTWH(
        size.width * 0.2,
        size.height * 0.7,
        size.width * 0.6,
        size.height * 0.22,
      ),
      Paint()..color = const Color(0xFF9A8F7A),
    );
    _tree(canvas, size, 0.18, 0.52);
    _tree(canvas, size, 0.82, 0.5);
  }

  void _paintDriveway(Canvas canvas, Size size) {
    _paintSky(canvas, size, const Color(0xFF7A90A8), const Color(0xFFC5D0DC));
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.5, size.width, size.height * 0.5),
      Paint()..color = const Color(0xFF5A5E62),
    );
    // Drive lanes
    final lane = Paint()
      ..color = const Color(0xFFE8E4D8)
      ..strokeWidth = 3;
    canvas.drawLine(
      Offset(size.width * 0.48, size.height * 0.55),
      Offset(size.width * 0.48, size.height),
      lane,
    );
    // Garage block
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width * 0.55,
          size.height * 0.28,
          size.width * 0.35,
          size.height * 0.32,
        ),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFFD9D2C5),
    );
    canvas.drawRect(
      Rect.fromLTWH(
        size.width * 0.58,
        size.height * 0.38,
        size.width * 0.29,
        size.height * 0.2,
      ),
      Paint()..color = const Color(0xFF3A3A3A),
    );
  }

  void _paintFacade(Canvas canvas, Size size) {
    _paintSky(canvas, size, const Color(0xFF8AA4BC), const Color(0xFFD2DEE8));
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.7, size.width, size.height * 0.3),
      Paint()..color = const Color(0xFF6B7268),
    );
    final wall = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width * 0.12,
        size.height * 0.22,
        size.width * 0.76,
        size.height * 0.55,
      ),
      const Radius.circular(3),
    );
    canvas.drawRRect(wall, Paint()..color = const Color(0xFFE6DCC8));
    final glass = Paint()..color = const Color(0xFF7EA8C4);
    for (var i = 0; i < 3; i++) {
      canvas.drawRect(
        Rect.fromLTWH(
          size.width * (0.2 + i * 0.22),
          size.height * 0.34,
          size.width * 0.14,
          size.height * 0.16,
        ),
        glass,
      );
    }
  }

  void _paintDoor(Canvas canvas, Size size) {
    _paintSky(canvas, size, const Color(0xFF5C6B7A), const Color(0xFFA8B4C0));
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.65, size.width, size.height * 0.35),
      Paint()..color = const Color(0xFF4A4E52),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width * 0.28,
          size.height * 0.18,
          size.width * 0.44,
          size.height * 0.55,
        ),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF2C241C),
    );
    canvas.drawCircle(
      Offset(size.width * 0.62, size.height * 0.48),
      size.width * 0.025,
      Paint()..color = const Color(0xFFC9A227),
    );
  }

  void _tree(Canvas canvas, Size size, double x, double y) {
    canvas.drawCircle(
      Offset(size.width * x, size.height * y),
      size.height * 0.1,
      Paint()..color = const Color(0xFF2F4A38),
    );
    canvas.drawRect(
      Rect.fromLTWH(
        size.width * x - size.width * 0.015,
        size.height * y,
        size.width * 0.03,
        size.height * 0.14,
      ),
      Paint()..color = const Color(0xFF5A4030),
    );
  }

  @override
  bool shouldRepaint(covariant _DemoScenePainter oldDelegate) =>
      oldDelegate.salt != salt || oldDelegate.door != door;
}
