import 'package:flutter/material.dart';

import '../../theme.dart';
import '../responsive.dart';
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
    final side = sizeOf(context);
    final iconSize = DeviceCardScale.glyphSize(context);
    final radius = DeviceCardScale.iconRadius(context);
    final fill = LuxeChipChrome.tileFill(context, pressed: false);
    // Zelfde dikte als DeviceTileIconBadge (dimmer licht-icoon).
    const rimW = DeviceTileIconBadgeRim.width;

    final visual = LuxeRimBox(
      width: side,
      height: side,
      radius: radius,
      rimWidth: rimW,
      rimColor: LuxeChipChrome.border(context, pressed: false),
      fillColor: fill,
      shadows: const [
        BoxShadow(
          color: Color(0x14000000),
          blurRadius: 8,
          offset: Offset(0, 2),
        ),
      ],
      child: Center(
        child: Icon(icon, size: iconSize, color: LuxeColors.ink),
      ),
    );

    final target = hitSize;
    final button = target == null || target <= side
        ? visual
        : SizedBox(
            width: target,
            height: target,
            child: Align(
              alignment: Alignment.centerLeft,
              child: visual,
            ),
          );

    return Semantics(
      button: true,
      label: tooltip ?? 'Terug',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: button,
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
