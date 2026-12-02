import 'package:flutter/material.dart';

import '../../theme.dart';
import '../responsive.dart';
import 'honeycomb_pattern.dart';

/// Page canvas only (gradient + honeycomb). No child — used by [LuxeBackdrop]
/// and by sticky headers so they match the page instead of a flat bar.
class LuxeCanvas extends StatelessWidget {
  const LuxeCanvas({super.key, this.dark = false, this.compact = false});

  final bool dark;

  /// Sticky bars: same gradient, no extra washes / honeycomb. Painting a
  /// full hex grid in a 92px pinned header every scroll frame is wasted.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final useDark = dark || brightness == Brightness.dark;
    final p = Theme.of(context).extension<LuxePalette>() ??
        (useDark ? LuxePalette.dark : LuxePalette.light);

    final phoneLight = !useDark && context.isPhone;
    final cheap = compact || context.isPhone;
    final cream = phoneLight ? LuxePalette.phoneCream : p.cream;
    final creamLight = phoneLight ? LuxePalette.phoneCreamLight : p.creamLight;
    final creamDeep = phoneLight ? LuxePalette.phoneCreamDeep : p.creamDeep;
    final brassWash = useDark ? 0.14 : (phoneLight ? 0.02 : 0.055);
    final glowWash = useDark ? 0.12 : (phoneLight ? 0.015 : 0.04);
    // Donker: verticale diepte in dezelfde tint. De oude diagonaal begon
    // op creamLight (#383834) en legde een lichte hoek over het veld.
    final canvasColors = useDark
        ? const <Color>[
            Color(0xFF161614),
            Color(0xFF0A0A09),
            Color(0xFF050504),
          ]
        : <Color>[creamLight, cream, creamDeep];
    final canvasBegin = useDark ? Alignment.topCenter : Alignment.topLeft;
    final canvasEnd = useDark ? Alignment.bottomCenter : Alignment.bottomRight;

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: creamDeep),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: canvasBegin,
                end: canvasEnd,
                colors: canvasColors,
                stops: const [0.0, 0.55, 1.0],
              ),
            ),
          ),
        ),
        if (!cheap) ...[
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.centerRight,
                  colors: [
                    p.brass.withValues(alpha: brassWash),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomRight,
                  end: Alignment.center,
                  colors: [
                    p.brassGlow.withValues(alpha: glowWash),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.transparent,
                    Colors.transparent,
                    Colors.black.withValues(alpha: useDark ? 0.28 : 0.10),
                  ],
                  stops: const [0.0, 0.18, 0.78, 1.0],
                ),
              ),
            ),
          ),
        ],
        if (!compact)
          IgnorePointer(
            child: HoneycombPattern.ambient(context, dark: useDark),
          ),
      ],
    );
  }
}

/// Sticky header fill: same field colour as the page canvas — no frosted
/// bar, hairline, or top-gradient strip. Stays pinned; just doesn’t “chrome”.
class StickyHeaderSurface extends StatelessWidget {
  const StickyHeaderSurface({
    super.key,
    required this.child,
    this.height,
    this.boxShadow,
  });

  final Widget child;
  final double? height;
  final List<BoxShadow>? boxShadow;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = Theme.of(context).extension<LuxePalette>() ??
        (isDark ? LuxePalette.dark : LuxePalette.light);
    final phoneLight = !isDark && context.isPhone;
    // Midden-canvas tint (niet de lichtere top van de page-gradient) —
    // die top-strip was precies de opvallende “donkere band”.
    final field = phoneLight ? LuxePalette.phoneCream : p.cream;

    Widget surface = Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.hardEdge,
      children: [
        ColoredBox(color: field),
        child,
      ],
    );

    if (boxShadow != null && boxShadow!.isNotEmpty) {
      surface = DecoratedBox(
        decoration: BoxDecoration(boxShadow: boxShadow),
        child: surface,
      );
    }

    return Material(
      color: Colors.transparent,
      child: SizedBox(
        height: height,
        child: surface,
      ),
    );
  }
}

/// Ambient backdrop. Follows the active light/dark palette.
///
/// Uses **linear** washes only — stacked radial gradients produce visible
/// circular banding on Impeller / wall-tablet panels, and are expensive to
/// repaint under scroll.
class LuxeBackdrop extends StatelessWidget {
  const LuxeBackdrop({
    super.key,
    required this.child,
    this.dark = false,
  });

  final Widget child;
  /// Force the dark ambient treatment (camera / intercom), ignoring theme.
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          LuxeCanvas(dark: dark),
          child,
        ],
      ),
    );
  }
}
