/// Satel deur-/poorttegels in een kamer (uitgangen gemapt als deur).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../satel_api.dart';
import '../../theme.dart';

/// Tappable door tiles for Satel outputs assigned to [roomId].
class SatelRoomDoors extends ConsumerWidget {
  const SatelRoomDoors({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(satelStatusProvider);
    final doors = status.doorsForRoomId(roomId);
    if (doors.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final door in doors) ...[
          _SatelDoorTile(door: door),
          const SizedBox(height: 18),
        ],
      ],
    );
  }
}

class _SatelDoorTile extends ConsumerStatefulWidget {
  const _SatelDoorTile({required this.door});

  final SatelDoor door;

  @override
  ConsumerState<_SatelDoorTile> createState() => _SatelDoorTileState();
}

class _SatelDoorTileState extends ConsumerState<_SatelDoorTile> {
  bool _busy = false;

  Future<void> _open({required bool confirmed}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final result = await openSatelDoor(
      widget.door.outputNumber,
      token: ref.read(satelSessionTokenProvider),
      confirmed: confirmed,
    );
    if (!mounted) return;

    if (result.needsConfirm) {
      setState(() => _busy = false);
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(widget.door.name),
          content: Text(
            result.reason ??
                (result.alarmActive
                    ? 'Het alarm staat aan. Weet u zeker dat u deze deur wilt openen?'
                    : 'Weet u zeker dat u deze deur wilt openen?'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annuleren'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Openen'),
            ),
          ],
        ),
      );
      if (ok == true && mounted) {
        await _open(confirmed: true);
      }
      return;
    }

    setState(() => _busy = false);
    if (!result.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.error ?? 'Deur openen mislukt.'),
          backgroundColor: Colors.red.shade800,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final door = widget.door;
    return Material(
      color: LuxeColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: _busy ? null : () => _open(confirmed: false),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(
            children: [
              Icon(
                Icons.sensor_door_outlined,
                size: 28,
                color: LuxeColors.ink.withValues(alpha: 0.85),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      door.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      'Deur openen',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: LuxeColors.inkSoft,
                          ),
                    ),
                  ],
                ),
              ),
              if (_busy)
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  Icons.lock_open_rounded,
                  color: LuxeColors.inkSoft.withValues(alpha: 0.7),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
