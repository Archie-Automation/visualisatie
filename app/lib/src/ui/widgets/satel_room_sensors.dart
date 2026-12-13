/// Satel zone-icoontjes in de kamerkop (naast favorieten).
/// Zelfde formaat als lamp/openhaard-status; rood oplichten bij overtreding.
library;

import 'package:flutter/material.dart';
import '../../tr.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../satel_api.dart';
import '../../theme.dart';
import '../alarm_screen.dart' show satelDeviceConfig;
import '../app_nav.dart';
import '../responsive.dart';

class SatelRoomHeaderSensors extends ConsumerWidget {
  const SatelRoomHeaderSensors({super.key, required this.roomId});

  final String roomId;

  /// Zelfde glyph-maat als dashboard room-activity (lamp / openhaard).
  static double glyphFor(BuildContext context) =>
      context.isPhone ? 24.0 : 28.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(satelStatusProvider);
    final zones = status.zonesForRoomId(roomId);
    if (zones.isEmpty) return const SizedBox.shrink();

    final phone = context.isPhone;
    final glyph = glyphFor(context);
    final badge = phone ? 28.0 : 34.0;
    final slot = phone ? 44.0 : 48.0;

    return GestureDetector(
      onTap: () => appOpen(context, '/alarm'),
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        height: slot,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (final z in zones)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: SizedBox(
                  width: badge,
                  height: badge,
                  child: Center(child: _SensorIcon(zone: z, size: glyph)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SensorIcon extends StatelessWidget {
  const _SensorIcon({required this.zone, required this.size});

  final SatelZone zone;
  final double size;

  static const _violate = Color(0xFFD64545);

  @override
  Widget build(BuildContext context) {
    final on = zone.violated;
    final cfg = satelDeviceConfig(zone.deviceType, on);

    return Tooltip(
      message: '${tr(context, zone.name)}: ${on ? tr(context, cfg.alertLabel) : 'OK'}',
      child: AnimatedScale(
        scale: on ? 1.08 : 1.0,
        duration: const Duration(milliseconds: 220),
        child: Icon(
          cfg.icon,
          size: size,
          // Actief = duidelijk zichtbaar (zoals lamp/openhaard-status).
          color: on ? _violate : LuxeColors.inkSoft.withValues(alpha: 0.55),
        ),
      ),
    );
  }
}
