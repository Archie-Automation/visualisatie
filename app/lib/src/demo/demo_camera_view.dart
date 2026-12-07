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
        const ColoredBox(color: Color(0xFF1A2430)),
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

