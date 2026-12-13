import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../tr.dart';
import 'device_card_scale.dart';
import 'device_tile_shell.dart';

/// Shared chrome for header icon buttons (back, refresh, …).
///
/// Uses a plain [GestureDetector] (no InkWell / Tooltip) so the first
/// touch on wall tablets and phones registers immediately.
class HeaderIconButton extends StatelessWidget {
  const HeaderIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.hitSize,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  /// Tikvlak groter dan het getekende vak. Het icoon en de rand blijven [size].
  final double? hitSize;

  /// Zelfde maat/radius/rand als het licht-icoon op een dimmertegel.
  static double sizeOf(BuildContext context) =>
      DeviceCardScale.iconBadgeSize(context);

  /// Layout-constant (phone/tablet gelijk aan [DeviceCardScale.buttonSize]).
  static const double size = 56;

  @override
  Widget build(BuildContext context) {
    final wanted = sizeOf(context);
    final iconSize = DeviceCardScale.glyphSize(context);
    final radius = DeviceCardScale.iconRadius(context);
    final fill = LuxeChipChrome.tileFill(context, pressed: false);
    // Zelfde dikte als DeviceTileIconBadge (dimmer licht-icoon).
    const rimW = DeviceTileIconBadgeRim.width;
    final rimColor = LuxeChipChrome.border(context, pressed: false);

    return Semantics(
      button: true,
      label: tr(context, tooltip ?? 'Terug'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Nooit platdrukken tot een rechthoek: side = min(wanted, maxW, maxH).
          var side = wanted;
          if (constraints.maxWidth.isFinite) {
            side = math.min(side, constraints.maxWidth);
          }
          if (constraints.maxHeight.isFinite) {
            side = math.min(side, constraints.maxHeight);
          }

          final visual = LuxeRimBox(
            width: side,
            height: side,
            radius: math.min(radius, side / 2),
            rimWidth: rimW,
            rimColor: rimColor,
            fillColor: fill,
            shadows: const [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
            child: Center(
              child: Icon(
                icon,
                size: math.min(iconSize, side * 0.45),
                color: LuxeColors.ink,
              ),
            ),
          );

          final target = hitSize;
          final button = target == null || target <= side
              ? visual
              : SizedBox(
                  width: math.min(
                    target,
                    constraints.maxWidth.isFinite
                        ? constraints.maxWidth
                        : target,
                  ),
                  height: math.min(
                    target,
                    constraints.maxHeight.isFinite
                        ? constraints.maxHeight
                        : target,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: visual,
                  ),
                );

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: button,
          );
        },
      ),
    );
  }
}

/// Back control — shared by room, category and log headers.
class BackPill extends StatelessWidget {
  const BackPill({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HeaderIconButton(
      icon: Icons.arrow_back_ios_new,
      onTap: onTap,
      tooltip: 'Terug',
      // Getekende knop = dimmer-icoon (56). Extra tikruimte eromheen.
      hitSize: 72,
    );
  }
}
