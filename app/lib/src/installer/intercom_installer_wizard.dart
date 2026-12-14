import 'package:flutter/material.dart';
import '../tr.dart';
import 'package:flutter/services.dart';

import '../intercom/intercom_release_ui.dart';
import '../theme.dart';
import '../ui/widgets/confirm_dialog.dart';
import '../ui/widgets/gate_icon.dart';
import '../ui/widgets/luxe_form.dart';
import 'installer_api.dart';
import 'intercom_sip_config.dart';
import 'voip_installer_section.dart';

/// Three-step intercom setup for integrators without SIP knowledge.
class IntercomInstallerWizard extends StatelessWidget {
  const IntercomInstallerWizard({
    super.key,
    required this.device,
    required this.house,
    required this.onChanged,
    this.getToken,
  });

  final Map<String, dynamic> device;
  final Map<String, dynamic> house;
  final VoidCallback onChanged;
  final Future<String?> Function()? getToken;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntercomDeviceSetupCard(
          device: device,
          house: house,
          onChanged: onChanged,
          getToken: getToken,
        ),
        BelgroepSetupCard(
          house: house,
          onChanged: onChanged,
          getToken: getToken,
          intercomId: '${device['id']}',
        ),
        IntercomActionMappingCard(
          device: device,
          house: house,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _StepTitle extends StatelessWidget {
  const _StepTitle({
    required this.step,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final int step;
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final split = splitTitleInfo(trailing);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: LuxeColors.brass.withValues(alpha: 0.16),
              border: Border.all(
                color: LuxeColors.brass.withValues(alpha: 0.45),
              ),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$step',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: LuxeColors.brassDeep,
                  ),
            ),
          ),
          const SizedBox(width: 10),
          Icon(icon, color: LuxeColors.ink, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title.toUpperCase(),
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    if (split.info != null) ...[
                      const SizedBox(width: 2),
                      split.info!,
                    ],
                  ],
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w400,
                          color: LuxeColors.inkSoft,
                        ),
                  ),
                ],
              ],
            ),
          ),
          if (split.actions != null) ...[
            const SizedBox(width: 8),
            split.actions!,
          ],
        ],
      ),
    );
  }
}

class IntercomDeviceSetupCard extends StatelessWidget {
  const IntercomDeviceSetupCard({
    super.key,
    required this.device,
    required this.house,
    required this.onChanged,
    this.getToken,
  });

  final Map<String, dynamic> device;
  final Map<String, dynamic> house;
  final VoidCallback onChanged;
  final Future<String?> Function()? getToken;

  @override
  Widget build(BuildContext context) {
    final o = ensureIntercomMap(device);
    final name = (device['name'] as String?) ?? '';
    final sipUser = (o['sipExt'] as String?) ?? '';
    final sipPass = (o['sipPassword'] as String?) ?? '';
    final rtsp = (o['rtsp'] as String?) ?? '';
    final dtmf = (o['dtmfDigit'] as String?) ?? defaultDtmfDigit;
    final kind = (o['kind'] as String?) ?? 'other';
    final doorbird = intercomLooksLikeDoorbird(o) ||
        o['releaseMode'] == 'doorbird' ||
        kind == 'doorbird';
    final taken = usedSipExts(
      house,
      exceptIntercomId: '${device['id']}',
    );
    final own = sipUser.trim();
    final clash = own.isNotEmpty && taken.contains(own);

    return LuxeListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _StepTitle(
            step: 1,
            icon: Icons.notifications_outlined,
            title: 'Deurstation',
            trailing: LuxeInfoIconButton(
              title: 'Deurstation',
              body:
                  'Vul in wat op het fysieke toestel staat (2N, DoorBird, Axis).\n\n'
                  'SIP-gebruiker + wachtwoord = account van het deurstation op '
                  'de Archie PBX. Het volledige SIP-adres is '
                  'gebruiker@SIP-serveradres (serveradres stel je bovenaan in '
                  'bij Intercom).\n\n'
                  'Tablets en telefoons krijgen automatisch een eigen account '
                  'via de belgroep — die hoef je hier niet over te nemen.\n\n'
                  'Camerastream (RTSP) = hetzelfde adres als in VLC.\n\n'
                  'Merk bepaalt beeld (o.a. DoorBird) en deuropener. Een RTSP-pad '
                  'met /mpeg/media.amp zet merk automatisch op DoorBird.',
            ),
          ),
          _WizardTextField(
            label: tr(context, 'Naam intercom'),
            value: name,
            hint: 'Voordeur',
            errorText: validateIntercomName(name),
            onChanged: (s) {
              device['name'] = s;
              onChanged();
            },
          ),
          _WizardTextField(
            label: tr(context, 'SIP-gebruiker'),
            value: sipUser,
            hint: tr(context, 'Zoals op het deurstation'),
            tooltip:
                'Accountnaam van het deurstation op de Archie PBX '
                '(vaak onder SIP/Telefoon in de webinterface).\n\n'
                'Volledig SIP-adres = deze gebruiker + @ + SIP-serveradres, '
                'bijv. deur@192.168.1.10.',
            errorText: clash
                ? 'Dit account is al in gebruik. Kies hetzelfde als op het toestel, maar uniek in dit huis.'
                : validateIntercomSipUser(sipUser),
            onChanged: (s) {
              o['sipExt'] = s.trim();
              onChanged();
            },
          ),
          _WizardTextField(
            label: tr(context, 'SIP-wachtwoord'),
            value: sipPass,
            hint: tr(context, 'Zoals op het deurstation'),
            tooltip:
                'Wachtwoord van het SIP-account op het deurstation — niet '
                'per se het wachtwoord van de webinterface.',
            obscure: true,
            errorText: validateIntercomSipPassword(sipPass),
            onChanged: (s) {
              o['sipPassword'] = s;
              onChanged();
            },
          ),
          if (sipUser.trim().isNotEmpty && voipSipHost(house).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const LuxeFieldLabel(
                    'SIP-adres',
                    tooltip:
                        'Volledig adres op de Archie PBX: '
                        'SIP-gebruiker@SIP-serveradres. Dit programmeer je '
                        'op het deurstation als registrar/account.',
                  ),
                  SelectableText(
                    '${sipUser.trim()}@${voipSipHost(house)}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontFamily: 'monospace',
                          letterSpacing: 0.2,
                        ),
                  ),
                ],
              ),
            ),
          _WizardTextField(
            label: 'Camerastream (RTSP)',
            value: rtsp,
            hint: 'rtsp://...',
            tooltip:
                'Live beeld van de deurbelcamera. Begint met rtsp:// of rtsps://. '
                'Zelfde link als in VLC.',
            maxLines: 3,
            errorText: validateRtspUrl(rtsp),
            onChanged: (s) {
              o['rtsp'] = s.trim();
              applyDoorbirdRtspHints(o);
              onChanged();
            },
          ),
          const SizedBox(height: 4),
          _RtspTestButton(rtsp: rtsp, getToken: getToken),
          const SizedBox(height: 8),
          const LuxeFieldLabel(
            'Merk',
            tooltip:
                'Bepaalt beeld (o.a. DoorBird zonder backchannel) en deuropener. '
                'Een RTSP-pad met /mpeg/media.amp zet dit automatisch op DoorBird.',
          ),
          DropdownButtonFormField<String>(
            initialValue: _intercomKinds.containsKey(kind) ? kind : 'other',
            decoration: luxeFilledDecoration(),
            items: [
              for (final e in _intercomKinds.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) {
              if (v == null) return;
              o['kind'] = v;
              if (v == 'doorbird') {
                final rel = o['release'];
                final hasGa = rel is Map &&
                    (rel['ga'] as String?)?.trim().isNotEmpty == true;
                if (!hasGa && o['releaseMode'] != 'http') {
                  o['releaseMode'] = 'doorbird';
                }
              }
              onChanged();
            },
          ),
          const SizedBox(height: 8),
          LuxeSwitchRow(
            title: tr(context, 'Toon bij Camera\'s'),
            infoTitle: tr(context, 'Camera\'s'),
            infoBody:
                'Live beeld van deze deurbel ook op de Camera\'s-pagina. '
                'Alleen kijken, geen microfoon.',
            value: o['showInCameras'] == true,
            onChanged: (v) {
              o['showInCameras'] = v;
              onChanged();
            },
          ),
          const SizedBox(height: 16),
          _WizardTextField(
            label: tr(context, 'Deuropen-code (DTMF)'),
            value: dtmf,
            hint: defaultDtmfDigit,
            tooltip:
                'Toets die tijdens het gesprek naar het deurstation gaat om '
                'het slot te openen. Meestal #. Eén teken: 0–9, #, * of A–D.',
            errorText: validateDtmfDigit(dtmf),
            inputFormatters: [
              LengthLimitingTextInputFormatter(1),
              FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Da-d#*]')),
            ],
            onChanged: (s) {
              final t = s.trim();
              o['dtmfDigit'] = t.isEmpty ? defaultDtmfDigit : t;
              onChanged();
            },
          ),
          const SizedBox(height: 16),
          LuxeFieldLabel(
            'Open-knop',
            tooltip: doorbird
                ? 'Naam en icoon per DoorBird-relais. Bij twee relais vraagt '
                    'de app welke je wilt openen.'
                : 'Icoon in de app: deur, poort of garage.',
          ),
          const SizedBox(height: 4),
          if (doorbird)
            DoorbirdRelaysEditor(intercom: o, onChanged: onChanged)
          else
            ReleaseGlyphPicker(
              value: intercomReleaseGlyph(o),
              onChanged: (g) {
                if (g == 'door') {
                  o.remove('releaseGlyph');
                } else {
                  o['releaseGlyph'] = g;
                }
                onChanged();
              },
            ),
        ],
      ),
    );
  }
}

const _intercomKinds = <String, String>{
  'doorbird': 'DoorBird',
  'twoN': '2N',
  'axis': 'Axis',
  'mobotix': 'Mobotix',
  'siedle': 'Siedle (SIP-modellen)',
  'comelit': 'Comelit (SIP-modellen)',
  'unifi': 'UniFi (meestal geen SIP)',
  'other': 'Overig SIP',
  'sip': 'SIP (legacy)',
};

/// Zet kind/releaseMode als de RTSP-URL een DoorBird-pad is.
void applyDoorbirdRtspHints(Map<String, dynamic> o) {
  if (!looksLikeDoorbirdRtsp(o['rtsp'] as String?)) return;
  final kind = o['kind'] as String?;
  if (kind == null || kind == 'other' || kind == 'sip') {
    o['kind'] = 'doorbird';
  }
  final rel = o['release'];
  final hasGa =
      rel is Map && (rel['ga'] as String?)?.trim().isNotEmpty == true;
  if (!hasGa && o['releaseMode'] != 'http') {
    o['releaseMode'] = 'doorbird';
  }
}

class ReleaseGlyphPicker extends StatelessWidget {
  const ReleaseGlyphPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: SegmentedButton<String>(
        segments: [
          const ButtonSegment<String>(
            value: 'door',
            label: Text('Deur'),
            icon: Icon(Icons.door_front_door_outlined, size: 18),
          ),
          ButtonSegment<String>(
            value: 'gate',
            label: const Text('Poort'),
            icon: Builder(
              builder: (context) => GateIcon(
                size: 18,
                color: IconTheme.of(context).color ?? LuxeColors.ink,
              ),
            ),
          ),
          const ButtonSegment<String>(
            value: 'garage',
            label: Text('Garage'),
            icon: Icon(Icons.garage_outlined, size: 18),
          ),
        ],
        emptySelectionAllowed: false,
        showSelectedIcon: false,
        selected: {value == 'gate' || value == 'garage' ? value : 'door'},
        onSelectionChanged: (next) {
          if (next.isEmpty) return;
          onChanged(next.first);
        },
      ),
    );
  }
}

class DoorbirdRelaysEditor extends StatelessWidget {
  const DoorbirdRelaysEditor({
    super.key,
    required this.intercom,
    required this.onChanged,
  });

  final Map<String, dynamic> intercom;
  final VoidCallback onChanged;

  Map<String, dynamic> get _db {
    final raw = intercom['doorbird'];
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      final m = Map<String, dynamic>.from(raw);
      intercom['doorbird'] = m;
      return m;
    }
    final m = <String, dynamic>{};
    intercom['doorbird'] = m;
    return m;
  }

  List<Map<String, dynamic>> _relays() {
    final db = _db;
    final listed = db['relays'];
    if (listed is List && listed.isNotEmpty) {
      return [
        for (final row in listed)
          if (row is Map) Map<String, dynamic>.from(row),
      ];
    }
    final legacy = '${db['relay'] ?? '1'}'.trim();
    final glyph = intercomReleaseGlyph(intercom);
    return [
      {
        'id': legacy.isEmpty ? '1' : legacy,
        'name': glyph == 'garage'
            ? 'Garage'
            : glyph == 'gate'
                ? 'Poort'
                : 'Deur',
        if (glyph != 'door') 'glyph': glyph,
      },
    ];
  }

  void _write(List<Map<String, dynamic>> relays) {
    final db = _db;
    db['relays'] = relays;
    db['relay'] = relays.isNotEmpty ? '${relays.first['id']}' : '1';
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final relays = _relays();
    if (relays.isEmpty) {
      relays.add({'id': '1', 'name': 'Deur'});
    }
    final dual = relays.length >= 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DoorbirdRelayRow(
          title: 'Relais 1',
          relay: relays[0],
          onChanged: () {
            final next = [...relays];
            next[0] = relays[0];
            _write(next.take(dual ? 2 : 1).toList());
          },
        ),
        const SizedBox(height: 8),
        LuxeSwitchRow(
          title: 'Tweede relais',
          subtitle: tr(context, 'Bij openen vraagt de app welk relais.'),
          value: dual,
          onChanged: (v) {
            if (v) {
              final second = relays.length >= 2
                  ? relays[1]
                  : <String, dynamic>{
                      'id': '2',
                      'name': 'Garage',
                      'glyph': 'garage',
                    };
              _write([relays[0], second]);
            } else {
              _write([relays[0]]);
            }
          },
        ),
        if (dual) ...[
          const SizedBox(height: 8),
          _DoorbirdRelayRow(
            title: 'Relais 2',
            relay: relays[1],
            onChanged: () {
              _write([relays[0], relays[1]]);
            },
          ),
        ],
      ],
    );
  }
}

class _DoorbirdRelayRow extends StatelessWidget {
  const _DoorbirdRelayRow({
    required this.title,
    required this.relay,
    required this.onChanged,
  });

  final String title;
  final Map<String, dynamic> relay;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final glyph = relay['glyph'] == 'gate' || relay['glyph'] == 'garage'
        ? relay['glyph'] as String
        : 'door';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 6),
        _WizardTextField(
          label: 'Naam',
          value: '${relay['name'] ?? ''}',
          hint: title == 'Relais 2' ? 'Garage' : 'Voordeur',
          onChanged: (s) {
            relay['name'] = s;
            onChanged();
          },
        ),
        _WizardTextField(
          label: 'Relaisnummer (DoorBird r=)',
          value: '${relay['id'] ?? ''}',
          hint: title == 'Relais 2' ? '2' : '1',
          onChanged: (s) {
            final t = s.trim();
            relay['id'] = t.isEmpty ? (title == 'Relais 2' ? '2' : '1') : t;
            onChanged();
          },
        ),
        ReleaseGlyphPicker(
          value: glyph,
          onChanged: (g) {
            if (g == 'door') {
              relay.remove('glyph');
            } else {
              relay['glyph'] = g;
            }
            onChanged();
          },
        ),
      ],
    );
  }
}

String _belgroepSipAddress(
  Map<String, dynamic> house,
  Map<String, dynamic> group,
) {
  final ext = ((group['ext'] as String?) ?? '').trim();
  final host = voipSipHost(house);
  if (ext.isEmpty) return '';
  if (host.isEmpty) return ext;
  return '$ext@$host';
}

class BelgroepSetupCard extends StatelessWidget {
  const BelgroepSetupCard({
    super.key,
    required this.house,
    required this.onChanged,
    this.getToken,
    this.intercomId = '',
  });

  final Map<String, dynamic> house;
  final VoidCallback onChanged;
  final Future<String?> Function()? getToken;
  final String intercomId;

  @override
  Widget build(BuildContext context) {
    final groups = voipGroupMaps(house);
    final users = houseUserMaps(house);
    return LuxeListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _StepTitle(
            step: 2,
            icon: Icons.groups_outlined,
            title: 'Belgroep',
            trailing: LuxeInfoIconButton(
              title: 'Belgroep',
              body:
                  'Welke tablets en telefoons overgaan bij aanbellen.\n\n'
                  'Een belgroep rinkelt tegelijk; wie als eerste opneemt, stopt '
                  'de rest.\n\n'
                  'Voeg eerst gebruikers toe onder Gebruikers. Vink hier aan '
                  'welke accounts overgaan — die krijgen automatisch een '
                  'SIP-account op de Archie PBX. Log op het tablet/telefoon '
                  'in met die gebruiker.\n\n'
                  'Afringduur = hoe lang het rinkelt als niemand opneemt.\n\n'
                  'Intern nummer van de groep programmeer je op de belknop '
                  'van het deurstation (stap 3).',
            ),
          ),
          if (users.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Nog geen gebruikers — voeg die toe onder Gebruikers.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Nog geen belgroep — voeg er één toe.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          for (var i = 0; i < groups.length; i++)
            _BelgroepEditor(
              key: ValueKey(groups[i]['id']),
              house: house,
              group: groups[i],
              canDelete: true,
              onChanged: onChanged,
              getToken: getToken,
              intercomId: intercomId,
              onDelete: () {
                deleteBelgroep(house, '${groups[i]['id']}');
                onChanged();
              },
            ),
          LuxeAddRow(
            label: 'Belgroep toevoegen',
            onTap: () {
              createBelgroep(house);
              onChanged();
            },
          ),
        ],
      ),
    );
  }
}

class _BelgroepEditor extends StatelessWidget {
  const _BelgroepEditor({
    super.key,
    required this.house,
    required this.group,
    required this.canDelete,
    required this.onChanged,
    required this.onDelete,
    this.getToken,
    this.intercomId = '',
  });

  final Map<String, dynamic> house;
  final Map<String, dynamic> group;
  final bool canDelete;
  final VoidCallback onChanged;
  final VoidCallback onDelete;
  final Future<String?> Function()? getToken;
  final String intercomId;

  @override
  Widget build(BuildContext context) {
    final users = houseUserMaps(house);
    final members = (group['memberIds'] is List)
        ? (group['memberIds'] as List).map((e) => '$e').toSet()
        : <String>{};
    final timeout = '${belgroepTimeoutSec(group)}';
    final selectedCount = users.where((u) {
      final ep = sipEndpointForUser(house, u);
      return ep != null && members.contains('${ep['id']}');
    }).length;

    return LuxeInsetCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _WizardTextField(
                  label: tr(context, 'Naam groep'),
                  value: (group['name'] as String?) ?? '',
                  hint: defaultBelgroepName,
                  errorText: ((group['name'] as String?) ?? '').trim().isEmpty
                      ? 'Vul een groepsnaam in.'
                      : null,
                  onChanged: (s) {
                    group['name'] = s;
                    onChanged();
                  },
                ),
              ),
              IconButton(
                tooltip: tr(context, 'Belgroep verwijderen'),
                onPressed: canDelete ? onDelete : null,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          _WizardTextField(
            label: 'Afringduur (seconden)',
            value: timeout,
            hint: '$defaultRingTimeoutSec',
            tooltip:
                'Hoe lang tablets en telefoons overgaan als niemand opneemt.',
            errorText: validateRingTimeout(timeout),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (s) {
              setBelgroepTimeoutSec(group, s);
              onChanged();
            },
          ),
          if (((group['ext'] as String?) ?? '').trim().isNotEmpty) ...[
            const LuxeFieldLabel(
              'Intern nummer (belgroep)',
              tooltip:
                  'Dit nummer programmeer je op de belknop van het deurstation '
                  '(stap 3). Het SIP-adres is nummer@SIP-serveradres.',
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SelectableText(
                _belgroepSipAddress(house, group),
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontFamily: 'monospace',
                    ),
              ),
            ),
          ],
          const LuxeFieldLabel(
            'Doeltoestellen',
            tooltip:
                'Vink elk tablet of telefoon aan dat moet overgaan. '
                'Het toestel hoort bij de gebruiker die erop is ingelogd.',
          ),
          if (users.isEmpty)
            Text(
              'Geen gebruikers om te kiezen.',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else if (selectedCount > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '$selectedCount toestel${selectedCount == 1 ? '' : 'len'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 4),
          for (final u in users)
            _UserDeviceTile(
              house: house,
              user: u,
              selected: () {
                final ep = sipEndpointForUser(house, u);
                return ep != null && members.contains('${ep['id']}');
              }(),
              onChanged: (v) {
                enableIntercomCalling(house);
                if (v) {
                  bindSipToUser(house, u);
                  final ep = sipEndpointForUser(house, u);
                  final list = (group['memberIds'] is List)
                      ? List<dynamic>.from(group['memberIds'] as List)
                      : <dynamic>[];
                  if (ep != null && !list.contains(ep['id'])) {
                    list.add(ep['id']);
                  }
                  group['memberIds'] = list;
                } else {
                  final ep = sipEndpointForUser(house, u);
                  final list = (group['memberIds'] is List)
                      ? List<dynamic>.from(group['memberIds'] as List)
                      : <dynamic>[];
                  if (ep != null) list.remove(ep['id']);
                  group['memberIds'] = list;
                }
                onChanged();
              },
            ),
          const SizedBox(height: 8),
          _BelgroepTestRingButton(
            groupId: '${group['id'] ?? ''}',
            intercomId: intercomId,
            getToken: getToken,
            enabled: selectedCount > 0 && intercomId.trim().isNotEmpty,
          ),
        ],
      ),
    );
  }
}

class _UserDeviceTile extends StatelessWidget {
  const _UserDeviceTile({
    required this.house,
    required this.user,
    required this.selected,
    required this.onChanged,
  });

  final Map<String, dynamic> house;
  final Map<String, dynamic> user;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final ep = sipEndpointForUser(house, user);
    final type = (ep?['type'] as String?) ?? '';
    final typeLabel = switch (type) {
      'panel' => 'Tablet',
      'phone' => 'Telefoon',
      'app' => 'App',
      _ => 'Tablet of telefoon',
    };
    return CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(userSipLabel(user)),
      subtitle: Text(
        selected ? typeLabel : 'Wordt automatisch gekoppeld',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      value: selected,
      activeColor: LuxeColors.brassDeep,
      onChanged: (v) => onChanged(v == true),
    );
  }
}

class IntercomActionMappingCard extends StatelessWidget {
  const IntercomActionMappingCard({
    super.key,
    required this.device,
    required this.house,
    required this.onChanged,
  });

  final Map<String, dynamic> device;
  final Map<String, dynamic> house;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final o = ensureIntercomMap(device);
    final groups = voipGroupMaps(house);
    final extra = extraRingButtonMaps(o);
    final canAdd = groups.length > usedRingGroupIds(o).length &&
        extra.length < maxExtraRingButtons;

    return LuxeListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _StepTitle(
            step: 3,
            icon: Icons.alt_route_outlined,
            title: 'Koppeling belknoppen',
            trailing: LuxeInfoIconButton(
              title: 'Belknoppen',
              body:
                  'Elke knop op het deurstation belt een belgroep via SIP '
                  '(Archie PBX). Deur open blijft hetzelfde.\n\n'
                  'Geen KNX-drukker: op 2N, DoorBird of Axis programmeer je per '
                  'knop het intern nummer van de belgroep '
                  '(nummer@SIP-serveradres).\n\n'
                  'Knop 1 is de hoofdbel. Extra knoppen (praktijk, poort) krijgen '
                  'een andere belgroep; camera en slot blijven van dit toestel.',
            ),
          ),
          if (groups.isEmpty)
            Text(
              'Maak eerst een belgroep in stap 2.',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else ...[
            _RingButtonRow(
              button: 1,
              house: house,
              groups: groups,
              deviceId: '${device['id']}',
              selectedId: (o['ringGroupId'] as String?)?.trim(),
              usedElsewhere: {
                for (final b in extra)
                  if ((b['ringGroupId'] as String?)?.trim().isNotEmpty == true)
                    (b['ringGroupId'] as String).trim(),
              },
              onSelect: (v) {
                if (v == null || v.isEmpty) {
                  o.remove('ringGroupId');
                } else {
                  o['ringGroupId'] = v;
                }
                onChanged();
              },
            ),
            for (var i = 0; i < extra.length; i++) ...[
              const SizedBox(height: 16),
              _RingButtonRow(
                button: i + 2,
                house: house,
                groups: groups,
                deviceId: '${device['id']}-x$i',
                selectedId: (extra[i]['ringGroupId'] as String?)?.trim(),
                usedElsewhere: usedRingGroupIds(o)
                  ..remove((extra[i]['ringGroupId'] as String?)?.trim() ?? ''),
                onSelect: (v) {
                  if (v == null || v.isEmpty) {
                    extra[i].remove('ringGroupId');
                  } else {
                    extra[i]['ringGroupId'] = v;
                  }
                  onChanged();
                },
                onRemove: () {
                  removeExtraRingButton(o, i);
                  onChanged();
                },
              ),
            ],
            if (canAdd)
              LuxeAddRow(
                label: 'Belknop toevoegen',
                onTap: () {
                  if (addExtraRingButton(o, groups)) onChanged();
                },
              )
            else if (groups.length <= 1)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Voor knop 2 maak je in stap 2 een tweede belgroep '
                  '(bijvoorbeeld Praktijk).',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _RingButtonRow extends StatelessWidget {
  const _RingButtonRow({
    required this.button,
    required this.house,
    required this.groups,
    required this.deviceId,
    required this.selectedId,
    required this.usedElsewhere,
    required this.onSelect,
    this.onRemove,
  });

  final int button;
  final Map<String, dynamic> house;
  final List<Map<String, dynamic>> groups;
  final String deviceId;
  final String? selectedId;
  final Set<String> usedElsewhere;
  final ValueChanged<String?> onSelect;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final selectable = [
      for (final g in groups)
        if ('${g['id']}' == (selectedId ?? '') ||
            !usedElsewhere.contains('${g['id']}'))
          g,
    ];
    final valid = selectable.any((g) => '${g['id']}' == (selectedId ?? ''))
        ? selectedId
        : null;
    final group = ringGroupMap(groups, valid);
    final err = button == 1
        ? validateRingGroupId(valid, groups)
        : (valid == null || valid.isEmpty)
            ? 'Kies een belgroep.'
            : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: LuxeFieldLabel(
                tr(context, 'Als belknop {n} wordt ingedrukt')
                    .replaceAll('{n}', '$button'),
                tooltip: button == 1
                    ? tr(
                        context,
                        'De fysieke belknop op het deurstation. '
                        'Geen KNX-knop — dit is de knop op 2N, DoorBird of Axis.',
                      )
                    : tr(
                        context,
                        'Programmeer deze knop op het deurstation met het nummer hieronder.',
                      ),
              ),
            ),
            if (onRemove != null)
              IconButton(
                tooltip: tr(context, 'Belknop {n} verwijderen')
                    .replaceAll('{n}', '$button'),
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        DropdownButtonFormField<String>(
          key: ValueKey('ring-$deviceId-$button-$valid'),
          initialValue: valid,
          decoration: luxeFilledDecoration(
            hint: tr(context, 'Kies een belgroep'),
            helper: err ?? doorButtonDialHint(house, group),
            helperMaxLines: 3,
          ),
          items: [
            for (final g in selectable)
              DropdownMenuItem(
                value: '${g['id']}',
                child: Text(groupDisplayName(g)),
              ),
          ],
          onChanged: onSelect,
        ),
      ],
    );
  }
}

class _BelgroepTestRingButton extends StatefulWidget {
  const _BelgroepTestRingButton({
    required this.groupId,
    required this.intercomId,
    required this.enabled,
    this.getToken,
  });

  final String groupId;
  final String intercomId;
  final bool enabled;
  final Future<String?> Function()? getToken;

  @override
  State<_BelgroepTestRingButton> createState() =>
      _BelgroepTestRingButtonState();
}

class _BelgroepTestRingButtonState extends State<_BelgroepTestRingButton> {
  bool _busy = false;
  String? _status;
  Color? _statusColor;

  Future<void> _run() async {
    if (!widget.enabled) {
      setState(() {
        _status = widget.intercomId.trim().isEmpty
            ? 'Geen intercom om te testen.'
            : 'Vink eerst minstens één toestel aan en sla op.';
        _statusColor = Colors.red.shade700;
      });
      return;
    }
    final token = await widget.getToken?.call();
    if (!mounted) return;
    if (token == null) {
      setState(() {
        _status = 'Niet ingelogd — kan de oproep niet starten.';
        _statusColor = Colors.red.shade700;
      });
      return;
    }
    setState(() {
      _busy = true;
      _status = null;
      _statusColor = null;
    });
    try {
      final r = await postInstallerVoipTestRing(
        token,
        groupId: widget.groupId,
        intercomId: widget.intercomId,
      );
      if (!mounted) return;
      if (r.sip) {
        setState(() {
          _status =
              'Oproep gestart. Tablets, telefoons en het paneel moeten overgaan.';
          _statusColor = null;
        });
      } else {
        setState(() {
          _status = r.error ??
              'Paneel toont de oproep; SIP-rinkelen is niet gestart.';
          _statusColor = Colors.orange.shade800;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = '$e';
        _statusColor = Colors.red.shade700;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: _busy ? null : _run,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.ring_volume_outlined, size: 18),
          label: const Text('Oproep testen'),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Vanaf de laptop: alle panelen en telefoons in deze groep gaan over. '
            'Sla eerst op als je de groep net hebt gewijzigd.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (_status != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _status!,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: _statusColor,
                  ),
            ),
          ),
      ],
    );
  }
}

class _RtspTestButton extends StatefulWidget {
  const _RtspTestButton({required this.rtsp, this.getToken});

  final String rtsp;
  final Future<String?> Function()? getToken;

  @override
  State<_RtspTestButton> createState() => _RtspTestButtonState();
}

class _RtspTestButtonState extends State<_RtspTestButton> {
  bool _busy = false;
  String? _status;
  Color? _statusColor;

  Future<void> _run() async {
    final formatErr = validateRtspUrl(widget.rtsp);
    if (formatErr != null) {
      setState(() {
        _status = formatErr;
        _statusColor = Colors.red.shade700;
      });
      return;
    }
    final token = await widget.getToken?.call();
    if (!mounted) return;
    if (token == null) {
      setState(() {
        _status = 'Niet ingelogd — kan de stream niet testen.';
        _statusColor = Colors.red.shade700;
      });
      return;
    }
    setState(() {
      _busy = true;
      _status = null;
      _statusColor = null;
    });
    try {
      final r = await postInstallerCameraProbe(token, rtsp: widget.rtsp.trim());
      if (!mounted) return;
      final live = r.live;
      if (live.ok) {
        final res = live.width != null && live.height != null
            ? ' · ${live.width}×${live.height}'
            : '';
        setState(() {
          _status = 'Beeld OK$res';
          _statusColor = null;
        });
      } else {
        setState(() {
          _status =
              'Geen beeld. Controleer de URL, gebruikersnaam en wachtwoord.';
          _statusColor = Colors.red.shade700;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = '$e';
        _statusColor = Colors.red.shade700;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: _busy ? null : _run,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.videocam_outlined, size: 18),
          label: const Text('Camerastream testen'),
        ),
        if (_status != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _status!,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: _statusColor,
                  ),
            ),
          ),
      ],
    );
  }
}

class _WizardTextField extends StatefulWidget {
  const _WizardTextField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
    this.tooltip,
    this.errorText,
    this.obscure = false,
    this.maxLines = 1,
    this.keyboardType,
    this.inputFormatters,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final String? hint;
  final String? tooltip;
  final String? errorText;
  final bool obscure;
  final int maxLines;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  @override
  State<_WizardTextField> createState() => _WizardTextFieldState();
}

class _WizardTextFieldState extends State<_WizardTextField> {
  late final TextEditingController _c;
  late bool _hide;

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: widget.value);
    _hide = widget.obscure;
  }

  @override
  void didUpdateWidget(covariant _WizardTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _c.text != widget.value) {
      _c.text = widget.value;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String? get _shownError {
    if (widget.errorText == null) return null;
    if (_c.text.trim().isEmpty &&
        (widget.label == 'SIP-gebruiker / account' ||
            widget.label == 'SIP-wachtwoord' ||
            widget.label == 'Camerastream (RTSP)')) {
      return null;
    }
    return widget.errorText;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LuxeFieldLabel(widget.label, tooltip: widget.tooltip),
          TextField(
            controller: _c,
            obscureText: widget.obscure && _hide,
            maxLines: widget.obscure ? 1 : widget.maxLines,
            keyboardType: widget.keyboardType ??
                (widget.maxLines > 1
                    ? TextInputType.multiline
                    : TextInputType.text),
            inputFormatters: widget.inputFormatters,
            decoration: luxeFilledDecoration(
              hint: widget.hint,
              helper: _shownError,
              helperMaxLines: 3,
              suffixIcon: widget.obscure
                  ? IconButton(
                      tooltip: _hide ? 'Tonen' : 'Verbergen',
                      icon: Icon(
                        _hide
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 20,
                      ),
                      onPressed: () => setState(() => _hide = !_hide),
                    )
                  : null,
            ),
            onChanged: (s) {
              widget.onChanged(s);
              setState(() {});
            },
          ),
        ],
      ),
    );
  }
}
