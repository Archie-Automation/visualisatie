import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api.dart';
import '../theme.dart';
import 'device_sessions_list.dart';
import 'widgets/glass_card.dart';

/// Instellingen → Apparaten: eigen sessies intrekken.
/// Nieuwe telefoon uitnodigen gebeurt alleen via Gebruikers (staff).
class PairingSection extends ConsumerWidget {
  const PairingSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final t = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
      child: GlassCard(
        radius: 16,
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              auth.isStaff
                  ? 'Nieuwe telefoon of tablet? Open Gebruikers, kies de '
                      'persoon en tik op Uitnodigen. Alleen de eigenaar of '
                      'installer mag dat (ook vanaf een wandpaneel).'
                  : 'Alleen de eigenaar of installer kan een apparaat '
                      'uitnodigen. Vraag hen om een uitnodiging voor jouw '
                      'account. Hier zie je welke apparaten nu bij jou horen.',
              style: t.bodyMedium?.copyWith(color: LuxeColors.inkSoft, height: 1.35),
            ),
            const SizedBox(height: 18),
            const Divider(height: 1),
            const SizedBox(height: 14),
            Text('Jouw apparaten', style: t.titleSmall),
            const SizedBox(height: 8),
            const DeviceSessionsList(),
          ],
        ),
      ),
    );
  }
}
