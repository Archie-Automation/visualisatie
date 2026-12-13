/// Satel deur-/poorttegels in een kamer (uitgangen gemapt als deur).
library;

import 'package:flutter/material.dart';
import '../../tr.dart';
import '../../l10n_ext.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../pending_door_action.dart';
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

  Future<bool> _confirmAlways() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(context, widget.door.name)),
        content: const Text('Weet u zeker dat u deze deur wilt openen?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Openen'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<String?> _askPin() async {
    final ctrl = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Alarmcode'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Code om de deur te openen',
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Openen'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (pin == null || pin.isEmpty) return null;
    return pin;
  }

  Future<void> _open({String? pin}) async {
    if (_busy) return;

    if (widget.door.confirmAlways) {
      final ok = await _confirmAlways();
      if (!ok || !mounted) return;
    }

    final action = PendingSatelDoorOpen(
      outputNumber: widget.door.outputNumber,
      label: widget.door.name,
      pin: pin,
    );

    setState(() => _busy = true);
    final result = await runDoorOrDisarmFirst(
      context,
      ref,
      action: action,
      requireDisarmWhenArmed: widget.door.confirmWhenArmed,
    );
    if (!mounted) return;
    setState(() => _busy = false);

    // Doorgestuurd naar alarmscherm — klaar.
    if (ref.read(pendingDoorActionProvider) != null) return;

    if (result.ok) return;

    final err = (result.error ?? '').toLowerCase();
    final needsPin = err.contains('alarmcode') ||
        err.contains('ongeldige') ||
        err.contains('ontbrekende') ||
        err.contains('code');
    if (needsPin && pin == null) {
      final entered = await _askPin();
      if (entered != null && mounted) {
        await _open(pin: entered);
      }
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.error ?? 'Deur openen mislukt.'),
        backgroundColor: Colors.red.shade800,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final door = widget.door;
    return Material(
      color: LuxeColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: _busy ? null : () => _open(),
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
                      tr(context, door.name),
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
