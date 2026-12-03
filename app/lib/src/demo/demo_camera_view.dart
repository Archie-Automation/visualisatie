import 'package:flutter/material.dart';

/// Stilstaand demobeeld: echte JPEG-stills (zoals intercom), geen stream.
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

  /// Deuropname van een intercom.
  final bool doorStation;
  final double radius;

  static String assetFor({
    required String seed,
    required String label,
    required bool doorStation,
  }) {
    if (doorStation) return 'assets/images/demo_intercom.jpg';
    final key = '${seed.toLowerCase()} ${label.toLowerCase()}';
    if (key.contains('garage') || key.contains('oprit')) {
      return 'assets/images/demo_cam_garage.jpg';
    }
    if (key.contains('voor') || key.contains('deur') || key.contains('entree')) {
      return 'assets/images/demo_cam_voordeur.jpg';
    }
    if (key.contains('tuin') || key.contains('achter')) {
      return 'assets/images/demo_cam_achtertuin.jpg';
    }
    // Stabiele fallback per camera-id.
    final n = seed.hashCode.abs() % 3;
    return switch (n) {
      0 => 'assets/images/demo_cam_achtertuin.jpg',
      1 => 'assets/images/demo_cam_voordeur.jpg',
      _ => 'assets/images/demo_cam_garage.jpg',
    };
  }

  @override
  Widget build(BuildContext context) {
    final asset = assetFor(
      seed: seed,
      label: label,
      doorStation: doorStation,
    );
    final view = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: const Color(0xFF1A2430)),
        Image.asset(
          asset,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => const ColoredBox(
            color: Color(0xFF1A2430),
            child: Center(
              child: Icon(Icons.videocam_outlined, color: Colors.white54, size: 36),
            ),
          ),
        ),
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
