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

/// Sticky header: fully transparent (page honeycomb shows through) with a
/// rounded rim around the bar. No fill — only the frame marks it as pinned.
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
    final top = MediaQuery.paddingOf(context).top;
    final hPad = context.isPhone ? 8.0 : 12.0;
    final radius = context.isPhone ? 18.0 : 22.0;
    final rim = isDark
        ? p.line
        : LuxeBorders.solid(p.ink.withValues(alpha: 0.22));

    Widget surface = Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        // Frame only — empty fill so LuxeBackdrop honeycomb stays visible.
        Positioned(
          left: hPad,
          right: hPad,
          top: top + 4,
          bottom: 6,
          child: IgnorePointer(
            child: LuxeRimBox(
              radius: radius,
              rimWidth: 1.25,
              rimColor: rim,
              fillColor: Colors.transparent,
              child: const SizedBox.expand(),
            ),
          ),
        ),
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
