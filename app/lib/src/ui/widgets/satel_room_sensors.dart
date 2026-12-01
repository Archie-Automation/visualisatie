/// Satel zone-icoontjes in de kamerkop (naast favorieten).
/// Grijs in rust; rood bij overtreding. Tik opent het alarmpaneel.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../satel_api.dart';
import '../../theme.dart';
import '../alarm_screen.dart' show satelDeviceConfig;
import '../app_nav.dart';

class SatelRoomHeaderSensors extends ConsumerWidget {
  const SatelRoomHeaderSensors({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(satelStatusProvider);
    final zones = status.zonesForRoomId(roomId);
    if (zones.isEmpty) return const SizedBox.shrink();

    final isPhone = MediaQuery.sizeOf(context).shortestSide < 600;

    return GestureDetector(
      onTap: () => appOpen(context, '/alarm'),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.only(right: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final z in zones) ...[
              _SensorIcon(zone: z, compact: isPhone),
              const SizedBox(width: 4),
            ],
          ],
        ),
      ),
    );
  }
}

class _SensorIcon extends StatelessWidget {
  const _SensorIcon({required this.zone, required this.compact});

  final SatelZone zone;
  final bool compact;

  static const _violate = Color(0xFFD64545);

  @override
  Widget build(BuildContext context) {
    final cfg = satelDeviceConfig(zone.deviceType, zone.violated);
    final on = zone.violated;
    final size = compact ? 22.0 : 24.0;
    final iconSize = compact ? 14.0 : 16.0;

    return Tooltip(
      message: '${zone.name}: ${on ? cfg.alertLabel : 'OK'}',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? _violate.withValues(alpha: 0.14) : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          border: on
              ? Border.all(color: _violate.withValues(alpha: 0.45), width: 1)
              : null,
        ),
        child: Icon(
          cfg.icon,
          size: iconSize,
          color: on ? _violate : LuxeColors.inkFaint,
        ),
      ),
    );
  }
}
