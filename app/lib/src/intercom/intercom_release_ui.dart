import 'package:flutter/material.dart';
import '../tr.dart';

import '../theme.dart';
import '../ui/widgets/gate_icon.dart';

/// Of de knop Deur open op het intercomscherm hoort.
///
/// De server zet [canRelease] als KNX/HTTP/DoorBird-API écht kan.
/// Daarnaast: tijdens een SIP-gesprek (DTMF), of als het een ingestelde
/// DoorBird is — HTTP open-door werkt zonder gesprek.
bool intercomShowsDoorButton({
  required bool canRelease,
  required bool sipInCall,
  Map<String, dynamic>? intercomRaw,
}) {
  if (canRelease || sipInCall) return true;
  if (intercomRaw == null) return false;
  if (intercomRaw['kind'] == 'doorbird') return true;
  if (intercomRaw['releaseMode'] == 'doorbird') return true;
  final db = intercomRaw['doorbird'];
  if (db is Map && (db['host'] as String?)?.trim().isNotEmpty == true) {
    return true;
  }
  if (looksLikeDoorbirdRtsp(intercomRaw['rtsp'] as String?)) return true;
  return false;
}

bool looksLikeDoorbirdRtsp(String? rtsp) {
  final s = (rtsp ?? '').trim().toLowerCase();
  if (s.isEmpty) return false;
  return s.contains('/mpeg/media.amp');
}

/// RTSP-pad of merk → DoorBird-gedrag (beeld zonder backchannel, HTTP-relais).
bool intercomLooksLikeDoorbird(Map<String, dynamic>? intercomRaw) {
  if (intercomRaw == null) return false;
  final kind = intercomRaw['kind'] as String?;
  if (kind == 'doorbird') return true;
  if (kind != null && kind != 'other' && kind != 'sip') return false;
  if (intercomRaw['releaseMode'] == 'doorbird') return true;
  final db = intercomRaw['doorbird'];
  if (db is Map && (db['host'] as String?)?.trim().isNotEmpty == true) {
    return true;
  }
  return looksLikeDoorbirdRtsp(intercomRaw['rtsp'] as String?);
}

/// `door` | `gate` | `garage`.
String intercomReleaseGlyph(Map<String, dynamic>? intercomRaw) {
  final g = intercomRaw?['releaseGlyph'];
  if (g == 'gate' || g == 'garage') return g as String;
  return 'door';
}

bool intercomReleaseIsGate(Map<String, dynamic>? intercomRaw) =>
    intercomReleaseGlyph(intercomRaw) == 'gate';

bool intercomReleaseIsGarage(Map<String, dynamic>? intercomRaw) =>
    intercomReleaseGlyph(intercomRaw) == 'garage';

String intercomReleaseActionLabelForGlyph(String glyph) {
  switch (glyph) {
    case 'gate':
      return 'POORT OPEN';
    case 'garage':
      return 'GARAGE OPEN';
    default:
      return 'DEUR OPEN';
  }
}

/// Opschrift onder de open-knop (enkel relais / niet-DoorBird).
String intercomReleaseActionLabel(Map<String, dynamic>? intercomRaw) {
  final relays = doorbirdRelaysFromIntercom(intercomRaw);
  if (relays.length == 1) {
    final n = relays.first.name.trim();
    if (n.isNotEmpty) return '${n.toUpperCase()} OPEN';
    return intercomReleaseActionLabelForGlyph(relays.first.glyph);
  }
  return intercomReleaseActionLabelForGlyph(intercomReleaseGlyph(intercomRaw));
}

class DoorbirdRelayOption {
  const DoorbirdRelayOption({
    required this.id,
    required this.name,
    this.glyph = 'door',
  });

  final String id;
  final String name;
  final String glyph;

  String get actionLabel {
    final n = name.trim();
    if (n.isNotEmpty) return '${n.toUpperCase()} OPEN';
    return intercomReleaseActionLabelForGlyph(glyph);
  }
}

String _defaultRelayName(String id, String glyph) {
  if (glyph == 'gate') return 'Poort';
  if (glyph == 'garage') return 'Garage';
  if (id == '2') return 'Relais 2';
  return 'Deur';
}

/// Benoemde DoorBird-relais uit house.json (max 2).
List<DoorbirdRelayOption> doorbirdRelaysFromIntercom(
  Map<String, dynamic>? intercomRaw,
) {
  if (intercomRaw == null) return const [];
  if (!intercomLooksLikeDoorbird(intercomRaw) &&
      intercomRaw['releaseMode'] != 'doorbird') {
    // Alleen DoorBird-API gebruikt `r=`; anders geen keuze.
    final db = intercomRaw['doorbird'];
    final hasRelays = db is Map && db['relays'] is List;
    if (!hasRelays) return const [];
  }

  final db = intercomRaw['doorbird'];
  final fallbackGlyph = intercomReleaseGlyph(intercomRaw);
  if (db is Map) {
    final listed = db['relays'];
    if (listed is List && listed.isNotEmpty) {
      final out = <DoorbirdRelayOption>[];
      for (final row in listed) {
        if (row is! Map) continue;
        final id = '${row['id'] ?? ''}'.trim();
        if (id.isEmpty) continue;
        final glyphRaw = row['glyph'];
        final glyph = glyphRaw == 'gate' || glyphRaw == 'garage'
            ? glyphRaw as String
            : fallbackGlyph;
        final name = '${row['name'] ?? ''}'.trim();
        out.add(DoorbirdRelayOption(
          id: id,
          name: name.isEmpty ? _defaultRelayName(id, glyph) : name,
          glyph: glyph,
        ));
        if (out.length >= 2) break;
      }
      if (out.isNotEmpty) return out;
    }
    final legacy = '${db['relay'] ?? ''}'.trim();
    if (legacy.isNotEmpty) {
      return [
        DoorbirdRelayOption(
          id: legacy,
          name: _defaultRelayName(legacy, fallbackGlyph),
          glyph: fallbackGlyph,
        ),
      ];
    }
  }

  if (intercomLooksLikeDoorbird(intercomRaw) ||
      intercomRaw['releaseMode'] == 'doorbird') {
    return [
      DoorbirdRelayOption(
        id: '1',
        name: _defaultRelayName('1', fallbackGlyph),
        glyph: fallbackGlyph,
      ),
    ];
  }
  return const [];
}

Widget intercomReleaseGlyphIcon({
  required String glyph,
  required double size,
  required Color color,
}) {
  switch (glyph) {
    case 'gate':
      return GateIcon(size: size, color: color);
    case 'garage':
      return Icon(Icons.garage_outlined, size: size, color: color);
    default:
      return Icon(Icons.door_front_door_outlined, size: size, color: color);
  }
}

/// Dialog: welk relais bedienen?
Future<DoorbirdRelayOption?> pickDoorbirdRelay({
  required BuildContext context,
  required List<DoorbirdRelayOption> relays,
}) {
  return showModalBottomSheet<DoorbirdRelayOption>(
    context: context,
    backgroundColor: LuxeColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Wat wil je openen?',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              for (final r in relays) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: intercomReleaseGlyphIcon(
                    glyph: r.glyph,
                    size: 28,
                    color: LuxeColors.ink,
                  ),
                  title: Text(r.name),
                  onTap: () => Navigator.pop(ctx, r),
                ),
              ],
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr(context, 'Annuleren')),
              ),
            ],
          ),
        ),
      );
    },
  );
}
