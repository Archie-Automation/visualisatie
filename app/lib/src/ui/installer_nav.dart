import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../api.dart';
import '../l10n_ext.dart';
import '../roles.dart';
import '../tr.dart';

/// Opens [/installer] for installers, otherwise explains why it is blocked.
void openTechnischeConfiguratie(BuildContext context, AuthState auth) {
  if (auth.isInstaller) {
    context.push('/installer');
    return;
  }
  final user = auth.username ?? '—';
  final rol = roleLabel(auth.effectiveRole, context.l10n);
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr(ctx, 'Installer-account nodig')),
      content: SingleChildScrollView(
        child: Text(
          tr(
            ctx,
            'De volledige opbouw van het huis (verdiepingen, kamers, KNX, IP-adressen, '
            'camera’s) staat in het scherm Technische configuratie. Dat mag alleen een '
            'installer. Super user beheert gebruikers via Instellingen → Gebruikers.\n\n'
            'U bent nu ingelogd als: {user}\n'
            'Rol: {role}\n\n'
            'Log uit en meld u aan met het installer-account. Bij een nieuw huis is '
            'dat eenmalig admin / admin; de app vraagt dan meteen een eigen wachtwoord.',
          ).replaceAll('{user}', user).replaceAll('{role}', rol),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(ctx.l10n.actionClose),
        ),
      ],
    ),
  );
}
