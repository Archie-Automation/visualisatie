import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../tr.dart';
import 'package:flutter/services.dart';

import '../media_api.dart';
import '../models.dart';
import '../scene_entry.dart';
import '../theme.dart';
import '../ui/widgets/back_pill.dart';
import '../ui/widgets/confirm_dialog.dart';
import '../ui/widgets/glass_card.dart';
import '../ui/widgets/luxe_form.dart';
import '../ui/widgets/scene_entry_tiles.dart';

/// Installer: huisbrede soft-logica (Archie OS server). Mutates [house]['logics'] in place.
class LogicInstallerSection extends StatefulWidget {
  const LogicInstallerSection({
    super.key,
    required this.house,
    required this.onChanged,
    /// In Instellingen → Automatisering: geen eigen scroll, compacte kop.
    this.embedded = false,
  });

  final Map<String, dynamic> house;
  final VoidCallback onChanged;
  final bool embedded;

  @override
  State<LogicInstallerSection> createState() => _LogicInstallerSectionState();
}

class _LogicInstallerSectionState extends State<LogicInstallerSection> {
  @override
  void initState() {
    super.initState();
    // Oude opgeslagen “ingesloten”-teksten e.d. herschrijven + doorgeven.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_refreshDescriptions()) widget.onChanged();
    });
  }

  List<Map<String, dynamic>> get _logics {
    final raw = widget.house['logics'];
    if (raw is! List) {
      final list = <Map<String, dynamic>>[];
      widget.house['logics'] = list;
      return list;
    }
    final out = <Map<String, dynamic>>[];
    for (final e in raw) {
      if (e is Map<String, dynamic>) {
        out.add(e);
      } else if (e is Map) {
        out.add(Map<String, dynamic>.from(e));
      }
    }
    widget.house['logics'] = out;
    return out;
  }

  void _touch() {
    _refreshDescriptions();
    widget.onChanged();
    setState(() {});
  }

  /// Verse NL-tekst. Returns true als er iets wijzigde.
  bool _refreshDescriptions() {
    var changed = false;
    for (final r in _logics) {
      final next = describeHouseLogic(r, widget.house);
      if (r['description'] != next) {
        r['description'] = next;
        changed = true;
      }
    }
    return changed;
  }

  Future<void> _openSheet(Map<String, dynamic> logic, {required bool isNew}) async {
    final draft = _deepCopyMap(logic);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HouseLogicEditorSheet(
        house: widget.house,
        logic: draft,
        isNew: isNew,
      ),
    );
    if (saved != true) return;
    draft['description'] = describeHouseLogic(draft, widget.house);
    if (isNew) {
      _logics.add(draft);
    } else {
      final i = _logics.indexWhere((e) => e['id'] == draft['id']);
      if (i >= 0) _logics[i] = draft;
    }
    _touch();
  }

  void _addLogic() {
    final id =
        'logic-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    final rule = <String, dynamic>{
      'id': id,
      'enabled': true,
      'label': '',
      'description': '',
      'trigger': {
        'kind': 'alarm',
        'source': 'any',
        'state': 'armed',
      },
      'conditionsEnabled': false,
      'conditions': <dynamic>[],
      'steps': [
        {
          'kind': 'scene',
          'sceneId': '',
          'delayMs': 0,
        },
      ],
      'cooldownSec': 2,
      'runOnRestart': true,
    };
    rule['description'] = describeHouseLogic(rule, widget.house);
    _openSheet(rule, isNew: true);
  }

  @override
  Widget build(BuildContext context) {
    final logics = _logics;
    final embedded = widget.embedded;
    final children = <Widget>[
      if (!embedded) ...[
        Text(tr(context, 'Logica'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
      ],
      Text(
        tr(
          context,
          embedded
              ? 'Regels (als dit → dan dat), o.a. tijdschema’s aan/uit. '
                  'Alleen terwijl de server online is.'
              : 'Koppel systemen met eenvoudige regels (als dit → dan dat). '
                  'Gebruik dit samen met tijdschema’s (Instellingen → '
                  'Automatisering) voor aanwezigheid e.d. '
                  'Werkt alleen terwijl de server online is.',
        ),
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: LuxeColors.inkSoft,
            ),
      ),
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: _addLogic,
          icon: const Icon(Icons.add),
          label: Text(tr(context, 'Logica toevoegen')),
        ),
      ),
      const SizedBox(height: 16),
      if (logics.isEmpty)
        Text(
          'Nog geen logica. Voorbeeld: alarm aan → zet tijdschema aan.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      for (var i = 0; i < logics.length; i++)
        _LogicSummaryCard(
          logic: logics[i],
          house: widget.house,
          onTap: () => _openSheet(logics[i], isNew: false),
          onToggle: (v) {
            logics[i]['enabled'] = v;
            _touch();
          },
          onRestart: (v) {
            logics[i]['runOnRestart'] = v;
            _touch();
          },
          onDelete: () {
            logics.removeAt(i);
            _touch();
          },
        ),
    ];
    if (embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: children,
    );
  }
}

class _LogicSummaryCard extends StatelessWidget {
  const _LogicSummaryCard({
    required this.logic,
    required this.house,
    required this.onTap,
    required this.onToggle,
    required this.onRestart,
    required this.onDelete,
  });

  final Map<String, dynamic> logic;
  final Map<String, dynamic> house;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  final ValueChanged<bool> onRestart;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final enabled = logic['enabled'] != false;
    final label = ('${logic['label'] ?? ''}').trim();
    final title = label.isEmpty ? 'Naamloze logica' : label;
    final desc = describeHouseLogic(logic, house).trim();
    final runOnRestart = logic['runOnRestart'] != false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Opacity(
        opacity: enabled ? 1 : 0.55,
        child: Material(
          color: LuxeColors.surface.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: LuxeColors.lineSoft),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 0, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              if (desc.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  desc,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ],
                          ),
                        ),
                        LuxeOnOffSwitch(value: enabled, onChanged: onToggle),
                        IconButton(
                          tooltip: 'Verwijderen',
                          onPressed: onDelete,
                          icon: const Icon(Icons.delete_outline, size: 20),
                        ),
                      ],
                    ),
                  ),
                ),
                CheckboxListTile(
                  value: runOnRestart,
                  onChanged: (v) => onRestart(v ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: const EdgeInsets.only(left: 4, right: 8),
                  dense: true,
                  title: Text(
                    tr(
                      context,
                      'Ook starten na herstart als de voorwaarde al klopt',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/* ============================ editor sheet ============================ */

enum _LogicPane { overview, name, when, conditions, steps }

class _HouseLogicEditorSheet extends StatefulWidget {
  const _HouseLogicEditorSheet({
    required this.house,
    required this.logic,
    required this.isNew,
  });

  final Map<String, dynamic> house;
  final Map<String, dynamic> logic;
  final bool isNew;

  @override
  State<_HouseLogicEditorSheet> createState() => _HouseLogicEditorSheetState();
}

class _HouseLogicEditorSheetState extends State<_HouseLogicEditorSheet> {
  late Map<String, dynamic> _draft;
  _LogicPane _pane = _LogicPane.overview;
  int _triggerEditIndex = 0;

  static const _createSteps = [
    _LogicPane.name,
    _LogicPane.when,
    _LogicPane.conditions,
    _LogicPane.steps,
  ];

  @override
  void initState() {
    super.initState();
    _draft = _deepCopyMap(widget.logic);
    _normalizeTriggers();
    if (widget.isNew) _pane = _LogicPane.name;
  }

  void _normalizeTriggers() {
    final list = <Map<String, dynamic>>[];
    final raw = _draft['triggers'];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map<String, dynamic>) {
          list.add(e);
        } else if (e is Map) {
          list.add(Map<String, dynamic>.from(e));
        }
      }
    }
    if (list.isEmpty) {
      final t = _draft['trigger'];
      if (t is Map<String, dynamic>) {
        list.add(t);
      } else if (t is Map) {
        list.add(Map<String, dynamic>.from(t));
      } else {
        list.add(_defaultTrigger('alarm'));
      }
    }
    _draft['triggers'] = list;
    _draft['trigger'] = list.first;
    if (_triggerEditIndex >= list.length) _triggerEditIndex = 0;
  }

  List<Map<String, dynamic>> get triggers {
    _normalizeTriggers();
    return (_draft['triggers'] as List).cast<Map<String, dynamic>>();
  }

  Map<String, dynamic> get trigger {
    final list = triggers;
    final i = _triggerEditIndex.clamp(0, list.length - 1);
    return list[i];
  }

  void _syncPrimaryTrigger() {
    final list = triggers;
    if (list.isNotEmpty) _draft['trigger'] = list.first;
  }

  List<Map<String, dynamic>> get conditions {
    final raw = _draft['conditions'];
    if (raw is! List) {
      final list = <Map<String, dynamic>>[];
      _draft['conditions'] = list;
      return list;
    }
    final out = <Map<String, dynamic>>[];
    for (final e in raw) {
      if (e is Map<String, dynamic>) {
        out.add(e);
      } else if (e is Map) {
        out.add(Map<String, dynamic>.from(e));
      }
    }
    _draft['conditions'] = out;
    return out;
  }

  List<Map<String, dynamic>> get steps {
    final raw = _draft['steps'];
    if (raw is! List) {
      final list = <Map<String, dynamic>>[
        {'kind': 'scene', 'sceneId': '', 'delayMs': 0},
      ];
      _draft['steps'] = list;
      return list;
    }
    final out = <Map<String, dynamic>>[];
    for (final e in raw) {
      if (e is Map<String, dynamic>) {
        out.add(e);
      } else if (e is Map) {
        out.add(Map<String, dynamic>.from(e));
      }
    }
    if (out.isEmpty) {
      out.add({'kind': 'scene', 'sceneId': '', 'delayMs': 0});
    }
    _draft['steps'] = out;
    return out;
  }

  void _setLabel(String v) {
    // Geen setState: anders verliest het tekstveld focus bij elk teken.
    final t = v.trim();
    if (t.isEmpty) {
      _draft.remove('label');
    } else {
      _draft['label'] = t;
    }
  }

  /// Alleen-als staat standaard uit (false/ontbreekt).
  bool get conditionsEnabled => _draft['conditionsEnabled'] == true;

  void _setConditionsEnabled(bool on) {
    setState(() => _draft['conditionsEnabled'] = on);
  }

  /// Ontbrekend veld = aan, zodat bestaande logica hetzelfde blijft starten.
  bool get runOnRestart => _draft['runOnRestart'] != false;

  void _setRunOnRestart(bool on) {
    setState(() => _draft['runOnRestart'] = on);
  }

  void _save() {
    _normalizeTriggers();
    _syncPrimaryTrigger();
    _normalizeScheduleSteps();
    _draft['runOnRestart'] = runOnRestart;
    _draft['description'] = describeHouseLogic(_draft, widget.house);
    widget.logic
      ..clear()
      ..addAll(_draft);
    Navigator.of(context).pop(true);
  }

  void _normalizeScheduleSteps() {
    final choices = _scheduleChoices(widget.house);
    var hasOn = false;
    var hasOff = false;
    for (final step in steps) {
      if ('${step['kind']}' != 'schedule') continue;
      final id = '${step['scheduleId'] ?? ''}'.trim();
      if (choices.isEmpty) {
        step['scheduleId'] = '';
      } else if (!choices.any((s) => s.id == id)) {
        step['scheduleId'] = choices.first.id;
      } else {
        step['scheduleId'] = id;
      }
      step['enabled'] = step['enabled'] == true;
      if (step['enabled'] == true) {
        hasOn = true;
      } else {
        hasOff = true;
      }
    }
    // Alleen-uitzet-regel: forceer alarm-start naar “uitgeschakeld”.
    if (hasOff && !hasOn) {
      for (final t in triggers) {
        if ('${t['kind']}' != 'alarm') continue;
        if ('${t['state']}' == 'disarmed') continue;
        t['state'] = 'disarmed';
      }
      _syncPrimaryTrigger();
    }
  }

  bool get _isCreate => widget.isNew;
  bool get _atRoot =>
      (!_isCreate && _pane == _LogicPane.overview) ||
      (_isCreate && _pane == _LogicPane.name);

  String? _paneError(_LogicPane pane) {
    switch (pane) {
      case _LogicPane.overview:
        return null;
      case _LogicPane.name:
        final n = ('${_draft['label'] ?? ''}').trim();
        return n.isEmpty ? 'Vul een naam in.' : null;
      case _LogicPane.when:
        if (triggers.isEmpty) return 'Voeg minstens één start toe.';
        for (final t in triggers) {
          switch ('${t['kind']}') {
            case 'knx':
              if (('${t['ga'] ?? ''}').trim().isEmpty) {
                return 'Vul een groepsadres in.';
              }
            case 'time':
              if (!RegExp(r'^\d{2}:\d{2}$').hasMatch('${t['time'] ?? ''}')) {
                return 'Vul een geldige tijd in (HH:MM).';
              }
            default:
              break;
          }
        }
        return null;
      case _LogicPane.conditions:
        return null;
      case _LogicPane.steps:
        if (steps.isEmpty) return 'Voeg minstens één stap toe.';
        final scheduleIds = {
          for (final s in _scheduleChoices(widget.house)) s.id,
        };
        var hasScheduleOff = false;
        for (final step in steps) {
          if ('${step['kind']}' == 'device') {
            final id = '${step['deviceId'] ?? ''}'.trim();
            final actions = step['actions'];
            if (id.isEmpty || actions is! List || actions.isEmpty) {
              return 'Kies een apparaat en een stand bij elke apparaatstap.';
            }
            continue;
          }
          if ('${step['kind']}' != 'schedule') continue;
          final id = '${step['scheduleId'] ?? ''}'.trim();
          if (id.isEmpty || !scheduleIds.contains(id)) {
            return 'Kies een tijdschema bij elke “tijdschema aan/uit”-stap.';
          }
          if (step['enabled'] != true) hasScheduleOff = true;
        }
        if (hasScheduleOff) {
          final ok = triggers.any((t) {
            if ('${t['kind']}' != 'alarm') return false;
            return '${t['state']}' == 'disarmed';
          });
          if (!ok) {
            return 'Voor “tijdschema uitzetten” moet de start '
                '“Alarm gaat uit” zijn.';
          }
        }
        return null;
    }
  }

  void _openPane(_LogicPane pane) => setState(() => _pane = pane);

  void _back() {
    if (_isCreate) {
      final i = _createSteps.indexOf(_pane);
      if (i <= 0) {
        Navigator.of(context).pop(false);
        return;
      }
      setState(() => _pane = _createSteps[i - 1]);
      return;
    }
    setState(() => _pane = _LogicPane.overview);
  }

  void _next() {
    final err = _paneError(_pane);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: LuxeColors.danger,
          behavior: SnackBarBehavior.floating,
          shape: const StadiumBorder(),
          content: Text(err),
        ),
      );
      return;
    }
    if (_isCreate) {
      final i = _createSteps.indexOf(_pane);
      if (i >= _createSteps.length - 1) {
        _save();
        return;
      }
      setState(() => _pane = _createSteps[i + 1]);
      return;
    }
    setState(() => _pane = _LogicPane.overview);
  }

  String _nameSummary() {
    final n = ('${_draft['label'] ?? ''}').trim();
    return n.isEmpty ? 'Geen naam' : n;
  }

  String _whenSummary() {
    final list = triggers;
    if (list.length <= 1) {
      return _triggerKindLabel('${list.first['kind'] ?? 'alarm'}');
    }
    return '${list.length} starts (óf)';
  }

  String _conditionsSummary() {
    if (!conditionsEnabled) return 'Uit — altijd uitvoeren bij trigger';
    if (conditions.isEmpty) return 'Aan — nog geen voorwaarden';
    return '${conditions.length} voorwaarde(n)';
  }

  String _stepsSummary() => '${steps.length} stap(pen)';

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.92,
      minChildSize: 0.55,
      maxChildSize: 0.98,
      builder: (context, scrollCtl) {
        return Container(
          decoration: BoxDecoration(
            color: LuxeColors.cream,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Column(
            children: [
              _buildHeader(context),
              Expanded(child: _buildBody(scrollCtl)),
              _buildFooter(),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context) {
    final name = ('${_draft['label'] ?? ''}').trim();
    final (title, infoTitle, infoBody) = switch (_pane) {
      _LogicPane.overview => (
          name.isEmpty ? 'Logica' : name,
          'Logica',
          'Naam, wanneer, voorwaarden en stappen.\n'
              'Werkt alleen terwijl de server online is.',
        ),
      _LogicPane.name => (
          'Naam',
          'Naam',
          'Hoe deze logica in de lijst heet.',
        ),
      _LogicPane.when => (
          'Wanneer',
          'Wanneer',
          'Kies welk systeem de regel start: alarm, intercom, media, '
              'klok, zon of een KNX-groepsadres.',
        ),
      _LogicPane.conditions => (
          'Alleen als',
          'Alleen als',
          'Extra voorwaarden die allemaal waar moeten zijn (én). '
              'Leeg = altijd uitvoeren bij de trigger.',
        ),
      _LogicPane.steps => (
          'Dan',
          'Dan',
          'Acties op volgorde: scène, apparaat, KNX, media of wachten. '
              'Per stap kun je een vertraging zetten.',
        ),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
      child: SizedBox(
        height: HeaderIconButton.size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: HeaderIconButton.size + 8,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: LuxeColors.ink,
                        height: 1.25,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  LuxeInfoIconButton(title: infoTitle, body: infoBody),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: BackPill(
                onTap: () {
                  if (_atRoot) {
                    Navigator.of(context).pop(false);
                    return;
                  }
                  _back();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(ScrollController scrollCtl) {
    return switch (_pane) {
      _LogicPane.overview => _overviewPane(scrollCtl),
      _LogicPane.name => _namePane(scrollCtl),
      _LogicPane.when => _whenPane(scrollCtl),
      _LogicPane.conditions => _conditionsPane(scrollCtl),
      _LogicPane.steps => _stepsPane(scrollCtl),
    };
  }

  Widget _overviewPane(ScrollController ctl) {
    final desc = describeHouseLogic(_draft, widget.house);
    return ListView(
      controller: ctl,
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
      children: [
        GlassCard(
          radius: 16,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Text(
            desc,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          radius: 16,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _SettingRow(
                title: 'Naam',
                subtitle: _nameSummary(),
                done: _paneError(_LogicPane.name) == null,
                onTap: () => _openPane(_LogicPane.name),
              ),
              Divider(height: 1, indent: 16, color: LuxeColors.lineSoft),
              _SettingRow(
                title: 'Wanneer',
                subtitle: _whenSummary(),
                done: _paneError(_LogicPane.when) == null,
                onTap: () => _openPane(_LogicPane.when),
              ),
              Divider(height: 1, indent: 16, color: LuxeColors.lineSoft),
              _SettingRow(
                title: tr(context, 'Alleen als'),
                subtitle: _conditionsSummary(),
                done: true,
                trailing: Switch.adaptive(
                  value: conditionsEnabled,
                  onChanged: _setConditionsEnabled,
                ),
                onTap: () => _openPane(_LogicPane.conditions),
              ),
              Divider(height: 1, indent: 16, color: LuxeColors.lineSoft),
              _SettingRow(
                title: 'Dan',
                subtitle: _stepsSummary(),
                done: _paneError(_LogicPane.steps) == null,
                onTap: () => _openPane(_LogicPane.steps),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          radius: 16,
          padding: EdgeInsets.zero,
          child: Material(
            type: MaterialType.transparency,
            child: CheckboxListTile(
              value: runOnRestart,
              onChanged: (v) => _setRunOnRestart(v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                tr(
                  context,
                  'Ook starten na herstart als de voorwaarde al klopt',
                ),
              ),
              subtitle: Text(
                tr(
                  context,
                  'Uit: de eerste alarmstatus of KNX-stand na een herstart of update start deze logica niet. Latere echte wijzigingen wel.',
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Werkt alleen terwijl de server online is.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: LuxeColors.inkSoft,
              ),
        ),
      ],
    );
  }

  Widget _namePane(ScrollController ctl) {
    return ListView(
      controller: ctl,
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      children: [
        _StrField(
          label: 'Naam',
          value: '${_draft['label'] ?? ''}',
          onChanged: _setLabel,
        ),
      ],
    );
  }

  Widget _whenPane(ScrollController ctl) {
    final list = triggers;
    final edit = _triggerEditIndex.clamp(0, list.length - 1);
    final kind = '${list[edit]['kind'] ?? 'alarm'}';
    final media = _mediaChoices(widget.house);
    final intercoms = _intercomChoices(widget.house);
    return ListView(
      controller: ctl,
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
      children: [
        Text(
          'Eén of meer starts (óf). Bijv. zonsondergang of alarm '
          'inschakelen — voorwaarden bepalen of het echt mag.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < list.length; i++) ...[
          Material(
            color: i == edit
                ? LuxeColors.brassSoft.withValues(alpha: 0.45)
                : LuxeColors.surface.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _triggerEditIndex = i),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        i == 0
                            ? _triggerKindLabel('${list[i]['kind'] ?? ''}')
                            : 'óf ${_triggerKindLabel('${list[i]['kind'] ?? ''}')}',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    if (list.length > 1)
                      IconButton(
                        tooltip: tr(context, 'Start verwijderen'),
                        onPressed: () => setState(() {
                          list.removeAt(i);
                          _draft['triggers'] = list;
                          if (_triggerEditIndex >= list.length) {
                            _triggerEditIndex = list.length - 1;
                          }
                          _syncPrimaryTrigger();
                        }),
                        icon: const Icon(Icons.delete_outline, size: 20),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (list.length < 8)
          OutlinedButton.icon(
            onPressed: () => setState(() {
              list.add(_defaultTrigger('alarm'));
              _draft['triggers'] = list;
              _triggerEditIndex = list.length - 1;
              _syncPrimaryTrigger();
            }),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Of ook starten bij…'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              shape: const StadiumBorder(),
            ),
          ),
        const SizedBox(height: 16),
        Text(
          'Type voor deze start',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        ..._triggerKinds.map((opt) {
          final selected = kind == opt.id;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: selected
                  ? LuxeColors.brassSoft.withValues(alpha: 0.45)
                  : LuxeColors.surface.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  setState(() {
                    final t = list[edit];
                    t
                      ..clear()
                      ..addAll(_defaultTrigger(opt.id));
                    _syncPrimaryTrigger();
                  });
                },
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: selected ? LuxeColors.brass : LuxeColors.lineSoft,
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        opt.icon,
                        size: 22,
                        color: selected ? LuxeColors.brassDeep : LuxeColors.ink,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              opt.title,
                              style: Theme.of(context).textTheme.bodyLarge,
                            ),
                            Text(
                              opt.subtitle,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (selected)
                        Icon(Icons.check_rounded,
                            color: LuxeColors.brassDeep, size: 20),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
        const SizedBox(height: 16),
        Text('Details', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        if (kind == 'alarm') ...[
          _SelectField(
            label: 'Status',
            value: '${trigger['state'] ?? 'armed'}',
            options: const {
              'armed': 'Alarm gaat aan',
              'exit': 'Uitloop begint',
              'entry': 'Inloop begint',
              'disarmed': 'Alarm gaat uit',
              'alarm': 'Inbraakalarm',
            },
            onChanged: (v) => setState(() => trigger['state'] = v),
          ),
          const SizedBox(height: 8),
          _SelectField(
            label: 'Bron',
            value: '${trigger['source'] ?? 'any'}',
            options: const {
              'any': 'Satel of KNX-alarm',
              'satel': 'Satel',
              'knxAlarm': 'KNX-alarm',
            },
            onChanged: (v) => setState(() => trigger['source'] = v),
          ),
          const SizedBox(height: 8),
          _StrField(
            label: tr(context, 'Partitie (optioneel, nummer)'),
            value:
                trigger['partition'] == null ? '' : '${trigger['partition']}',
            keyboard: TextInputType.number,
            onChanged: (v) {
              setState(() {
                final n = int.tryParse(v.trim());
                if (n == null) {
                  trigger.remove('partition');
                } else {
                  trigger['partition'] = n;
                }
              });
            },
          ),
        ],
        if (kind == 'intercom') ...[
          if (intercoms.isEmpty)
            Text(
              'Geen intercoms in de configuratie. Vul optioneel een id in.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (intercoms.isNotEmpty)
            _SelectField(
              label: 'Intercom',
              value: intercoms.any((e) => e.id == trigger['intercomId'])
                  ? '${trigger['intercomId']}'
                  : '',
              options: {
                '': 'Alle intercoms',
                for (final i in intercoms) i.id: i.name,
              },
              onChanged: (v) => setState(() {
                if (v.isEmpty) {
                  trigger.remove('intercomId');
                } else {
                  trigger['intercomId'] = v;
                }
                trigger['event'] = 'ring';
              }),
            ),
        ],
        if (kind == 'media') ...[
          if (media.isEmpty)
            Text(
              'Geen mediaspelers gevonden. Vul optioneel een device-id in.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (media.isNotEmpty)
            _SelectField(
              label: 'Speler',
              value: media.any((e) => e.id == trigger['deviceId'])
                  ? '${trigger['deviceId']}'
                  : '',
              options: {
                '': 'Alle mediaspelers',
                for (final m in media) m.id: m.name,
              },
              onChanged: (v) => setState(() {
                if (v.isEmpty) {
                  trigger.remove('deviceId');
                } else {
                  trigger['deviceId'] = v;
                }
              }),
            ),
          const SizedBox(height: 8),
          _SelectField(
            label: 'Commando',
            value: '${trigger['action'] ?? 'play'}',
            options: const {
              'play': 'Play',
              'pause': 'Pauze',
              'stop': 'Stop',
              'next': 'Volgende',
              'previous': 'Vorige',
              'mute': 'Mute',
              'volume': 'Volume',
              'preset': 'Preset',
            },
            onChanged: (v) => setState(() => trigger['action'] = v),
          ),
        ],
        if (kind == 'heos')
          _HeosTriggerFields(
            house: widget.house,
            trigger: trigger,
            onChanged: () => setState(_syncPrimaryTrigger),
          ),
        if (kind == 'time') ...[
          _StrField(
            label: 'Tijd (HH:MM)',
            value: '${trigger['time'] ?? '18:00'}',
            onChanged: (v) => setState(() => trigger['time'] = v.trim()),
          ),
          const SizedBox(height: 8),
          Text('Dagen', style: Theme.of(context).textTheme.bodySmall),
          _DaysEditor(
            days: _asDays(trigger['days']),
            onChanged: (d) => setState(() => trigger['days'] = d),
          ),
        ],
        if (kind == 'astro') ...[
          _SelectField(
            label: 'Gebeurtenis',
            value: '${trigger['event'] ?? 'sunset'}',
            options: const {
              'sunrise': 'Zonsopgang',
              'sunset': 'Zonsondergang',
            },
            onChanged: (v) => setState(() => trigger['event'] = v),
          ),
          const SizedBox(height: 8),
          _StrField(
            label: 'Offset (minuten, negatief = eerder)',
            value: '${trigger['offsetMin'] ?? 0}',
            keyboard: TextInputType.number,
            signedNumber: true,
            onChanged: (v) => setState(
              () => trigger['offsetMin'] = int.tryParse(v.trim()) ?? 0,
            ),
          ),
          _DaysEditor(
            days: _asDays(trigger['days']),
            onChanged: (d) => setState(() => trigger['days'] = d),
          ),
        ],
        if (kind == 'knx') ...[
          _StrField(
            label: 'Groepsadres',
            value: '${trigger['ga'] ?? ''}',
            onChanged: (v) => setState(() => trigger['ga'] = v),
          ),
          LuxeSwitchRow(
            title: tr(context, 'Alleen bij “aan” (1)'),
            subtitle: tr(context, 'Uit = elke wijziging op dit adres.'),
            value: trigger['value'] == true ||
                trigger['value'] == 1 ||
                trigger['value'] == '1',
            onChanged: (v) => setState(() {
              trigger['value'] = v;
              trigger['edge'] = 'to';
            }),
          ),
        ],
      ],
    );
  }

  Widget _conditionsPane(ScrollController ctl) {
    final on = conditionsEnabled;
    return ListView(
      controller: ctl,
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
      children: [
        LuxeSwitchRow(
          title: tr(context, 'Alleen als (voorwaarden)'),
          subtitle: on
              ? 'Regel start alleen als alle voorwaarden waar zijn.'
              : 'Uit — regel start bij elke trigger, zonder extra check.',
          value: on,
          onChanged: _setConditionsEnabled,
        ),
        const SizedBox(height: 12),
        if (!on)
          Text(
            'Schakel aan om extra voorwaarden toe te voegen '
            '(bijv. alarm aan én het is donker).',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: LuxeColors.inkSoft,
                ),
          ),
        if (on) ...[
          Text(
            'Alle voorwaarden moeten waar zijn (én).',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < conditions.length; i++) ...[
            _ConditionCard(
              condition: conditions[i],
              onChanged: () => setState(() {}),
              onDelete: () => setState(() => conditions.removeAt(i)),
            ),
            const SizedBox(height: 10),
          ],
          OutlinedButton.icon(
            onPressed: () => setState(() {
              conditions.add(_defaultCondition('alarm'));
            }),
            icon: const Icon(Icons.add_rounded),
            label: Text(tr(context, 'Voorwaarde toevoegen')),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              shape: const StadiumBorder(),
            ),
          ),
        ],
      ],
    );
  }

  Widget _stepsPane(ScrollController ctl) {
    final scenes = _sceneChoices(widget.house);
    final media = _mediaChoices(widget.house);
    final schedules = _scheduleChoices(widget.house);
    return ListView(
      controller: ctl,
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
      children: [
        Text(
          'Acties achter elkaar. Vertraging = wachten vóór die stap.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _StepCard(
              index: i,
              step: steps[i],
              house: widget.house,
              scenes: scenes,
              media: media,
              schedules: schedules,
              triggers: triggers,
              onPickDevice: () => _pickDeviceForStep(i),
              canUp: i > 0,
              canDown: i < steps.length - 1,
              onChanged: () => setState(() {}),
              onMove: (delta) {
                final j = i + delta;
                if (j < 0 || j >= steps.length) return;
                setState(() {
                  final tmp = steps[i];
                  steps[i] = steps[j];
                  steps[j] = tmp;
                });
              },
              onDelete: () {
                if (steps.length <= 1) return;
                setState(() => steps.removeAt(i));
              },
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              onPressed: () => setState(() {
                steps.add({
                  'kind': 'scene',
                  'sceneId': scenes.isNotEmpty ? scenes.first.id : '',
                  'delayMs': 0,
                });
              }),
              child: Text(tr(context, '+ Scène')),
            ),
            OutlinedButton(
              onPressed: _addDeviceSteps,
              child: Text(tr(context, '+ Apparaat')),
            ),
            OutlinedButton(
              onPressed: () => setState(() {
                steps.add({
                  'kind': 'knx',
                  'ga': '',
                  'role': 'switch',
                  'value': true,
                  'delayMs': 0,
                });
              }),
              child: const Text('+ KNX'),
            ),
            OutlinedButton(
              onPressed: () => setState(() {
                steps.add({
                  'kind': 'media',
                  'deviceId': media.isNotEmpty ? media.first.id : '',
                  'mediaKind': 'transport',
                  'action': 'pause',
                  'delayMs': 0,
                });
              }),
              child: const Text('+ Media'),
            ),
            OutlinedButton(
              onPressed: () => setState(() {
                steps.add({'kind': 'wait', 'delayMs': 2000});
              }),
              child: const Text('+ Wachten'),
            ),
            OutlinedButton(
              onPressed: () => setState(() {
                steps.add(_defaultStep('schedule', scenes, media, schedules));
              }),
              child: Text(tr(context, '+ Tijdschema')),
            ),
          ],
        ),
        if (_isCreate) ...[
          const SizedBox(height: 16),
          CheckboxListTile(
            value: runOnRestart,
            onChanged: (v) => _setRunOnRestart(v ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: Text(
              tr(
                context,
                'Ook starten na herstart als de voorwaarde al klopt',
              ),
            ),
            subtitle: Text(
              tr(
                context,
                'Uit: de eerste alarmstatus of KNX-stand na een herstart of update start deze logica niet. Latere echte wijzigingen wel.',
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<List<Device>?> _pickLogicDevices() async {
    final cfg = _logicHouseConfig(widget.house);
    if (cfg == null) {
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr(context, 'Kan de apparatenlijst niet laden.')),
        ),
      );
      return null;
    }
    return pickDevicesForScene(
      context,
      config: cfg,
      excludeIds: const {},
      knxActionsOnly: true,
    );
  }

  Future<void> _addDeviceSteps() async {
    final picked = await _pickLogicDevices();
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() {
      for (final device in picked) {
        final step = _logicDeviceStepMap(device);
        if ((step['actions'] as List).isEmpty) continue;
        steps.add(step);
      }
    });
  }

  Future<void> _pickDeviceForStep(int index) async {
    final picked = await _pickLogicDevices();
    if (picked == null || picked.isEmpty || !mounted) return;
    if (index < 0 || index >= steps.length) return;
    final delay = (steps[index]['delayMs'] as num?)?.toInt() ?? 0;
    setState(() {
      final first = _logicDeviceStepMap(picked.first, delayMs: delay);
      if ((first['actions'] as List).isEmpty) return;
      steps[index] = first;
      for (var i = 1; i < picked.length; i++) {
        final extra = _logicDeviceStepMap(picked[i]);
        if ((extra['actions'] as List).isEmpty) continue;
        steps.insert(index + i, extra);
      }
    });
  }

  Widget _buildFooter() {
    if (_isCreate) {
      final last = _pane == _createSteps.last;
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 18),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _back,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                ),
                child: Text(tr(context, 'Terug')),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: FilledButton(
                onPressed: _next,
                style: FilledButton.styleFrom(
                  backgroundColor: LuxeColors.ink,
                  foregroundColor: LuxeColors.onInk,
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  tr(context, last ? 'Opslaan' : 'Volgende'),
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (_pane != _LogicPane.overview) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 18),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _back,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                ),
                child: Text(tr(context, 'Terug')),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: FilledButton(
                onPressed: _next,
                style: FilledButton.styleFrom(
                  backgroundColor: LuxeColors.ink,
                  foregroundColor: LuxeColors.onInk,
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                ),
                child: const Text('OK'),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 18),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                shape: const StadiumBorder(),
              ),
              child: Text(tr(context, 'Annuleren')),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: FilledButton(
              onPressed: _save,
              style: FilledButton.styleFrom(
                backgroundColor: LuxeColors.ink,
                foregroundColor: LuxeColors.onInk,
                minimumSize: const Size.fromHeight(52),
                shape: const StadiumBorder(),
              ),
              child: Text(tr(context, 'Opslaan')),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.done = false,
    this.trailing,
  });
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool done;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (trailing != null) trailing!,
            if (done && trailing == null)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(Icons.check_rounded,
                    size: 18, color: LuxeColors.brassDeep),
              ),
            Icon(Icons.chevron_right_rounded,
                size: 20, color: LuxeColors.inkSoft),
          ],
        ),
      ),
    );
  }
}

class _ConditionCard extends StatelessWidget {
  const _ConditionCard({
    required this.condition,
    required this.onChanged,
    required this.onDelete,
  });
  final Map<String, dynamic> condition;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final kind = '${condition['kind'] ?? 'alarm'}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: LuxeColors.lineSoft),
        color: LuxeColors.surface.withValues(alpha: 0.85),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _SelectField(
                  label: 'Type',
                  value: kind,
                  options: const {
                    'alarm': 'Alarmstatus',
                    'astro': 'Donker / licht (zon)',
                    'timeWindow': 'Tijdvenster',
                    'knxStatus': 'KNX-status',
                  },
                  onChanged: (v) {
                    condition
                      ..clear()
                      ..addAll(_defaultCondition(v));
                    onChanged();
                  },
                ),
              ),
              IconButton(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (kind == 'alarm') ...[
            _SelectField(
              label: 'Moet zijn',
              value: '${condition['state'] ?? 'armed'}',
              options: const {
                'armed': 'Alarm staat aan',
                'exit': 'In uitloop',
                'entry': 'In inloop',
                'disarmed': 'Alarm staat uit',
                'alarm': 'In alarm',
              },
              onChanged: (v) {
                condition['state'] = v;
                if (v != 'armed' && v != 'exit') {
                  condition.remove('armMode');
                  condition.remove('knxMode');
                }
                if (v == 'exit') {
                  condition.remove('knxMode');
                }
                onChanged();
              },
            ),
            const SizedBox(height: 8),
            _SelectField(
              label: 'Bron',
              value: '${condition['source'] ?? 'any'}',
              options: const {
                'any': 'Satel of KNX-alarm',
                'satel': 'Satel',
                'knxAlarm': 'KNX-alarm',
              },
              onChanged: (v) {
                condition['source'] = v;
                if (v == 'knxAlarm') condition.remove('armMode');
                if (v == 'satel') condition.remove('knxMode');
                onChanged();
              },
            ),
            const SizedBox(height: 8),
            _StrField(
              label: tr(context, 'Partitie (optioneel, nummer)'),
              value: condition['partition'] == null
                  ? ''
                  : '${condition['partition']}',
              keyboard: TextInputType.number,
              onChanged: (v) {
                final n = int.tryParse(v.trim());
                if (n == null) {
                  condition.remove('partition');
                } else {
                  condition['partition'] = n;
                }
                onChanged();
              },
            ),
            if ('${condition['state'] ?? 'armed'}' == 'armed' ||
                '${condition['state']}' == 'exit') ...[
              if ('${condition['source'] ?? 'any'}' != 'knxAlarm') ...[
                const SizedBox(height: 8),
                _SelectField(
                  label: tr(context, 'Satel-modus (optioneel)'),
                  value: condition['armMode'] == null
                      ? ''
                      : '${condition['armMode']}',
                  options: const {
                    '': 'Elke modus',
                    '0': 'volledig inschakelen',
                    '1': 'gedeeltelijk inschakelen',
                    '2': 'nachtmodus',
                    '3': 'inschakelen zonder vertraging',
                  },
                  onChanged: (v) {
                    if (v.isEmpty) {
                      condition.remove('armMode');
                    } else {
                      condition['armMode'] = int.tryParse(v) ?? 0;
                    }
                    onChanged();
                  },
                ),
              ],
              if ('${condition['state'] ?? 'armed'}' == 'armed' &&
                  '${condition['source'] ?? 'any'}' != 'satel') ...[
                const SizedBox(height: 8),
                _SelectField(
                  label: tr(context, 'KNX-modus (optioneel)'),
                  value: '${condition['knxMode'] ?? ''}',
                  options: const {
                    '': 'Elke modus',
                    'aanwezig': 'Aanwezig',
                    'afwezig': 'Afwezig',
                  },
                  onChanged: (v) {
                    if (v.isEmpty) {
                      condition.remove('knxMode');
                    } else {
                      condition['knxMode'] = v;
                    }
                    onChanged();
                  },
                ),
              ],
            ],
          ],
          if (kind == 'astro') ...[
            _SelectField(
              label: 'Moet zijn',
              value: '${condition['phase'] ?? 'dark'}',
              options: const {
                'dark': 'Donker (na zonsondergang)',
                'light': 'Licht (na zonsopgang)',
              },
              onChanged: (v) {
                condition['phase'] = v;
                onChanged();
              },
            ),
            _StrField(
              label: 'Offset (minuten, negatief = eerder)',
              value: '${condition['offsetMin'] ?? 0}',
              keyboard: TextInputType.number,
              signedNumber: true,
              onChanged: (v) {
                condition['offsetMin'] = int.tryParse(v.trim()) ?? 0;
                onChanged();
              },
            ),
          ],
          if (kind == 'timeWindow') ...[
            _StrField(
              label: tr(context, 'Van (HH:MM)'),
              value: '${condition['from'] ?? '18:00'}',
              onChanged: (v) {
                condition['from'] = v.trim();
                onChanged();
              },
            ),
            _StrField(
              label: 'Tot (HH:MM)',
              value: '${condition['to'] ?? '06:00'}',
              onChanged: (v) {
                condition['to'] = v.trim();
                onChanged();
              },
            ),
          ],
          if (kind == 'knxStatus') ...[
            _StrField(
              label: 'Groepsadres',
              value: '${condition['ga'] ?? ''}',
              onChanged: (v) {
                condition['ga'] = v.trim();
                onChanged();
              },
            ),
            LuxeSwitchRow(
              title: 'Moet “aan” zijn',
              value: condition['equals'] == true ||
                  condition['equals'] == 1 ||
                  condition['equals'] == '1',
              onChanged: (v) {
                condition['equals'] = v;
                onChanged();
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.index,
    required this.step,
    required this.house,
    required this.scenes,
    required this.media,
    required this.schedules,
    required this.triggers,
    required this.canUp,
    required this.canDown,
    required this.onChanged,
    required this.onMove,
    required this.onDelete,
    required this.onPickDevice,
  });

  final int index;
  final Map<String, dynamic> step;
  final Map<String, dynamic> house;
  final List<({String id, String name})> scenes;
  final List<({String id, String name})> media;
  final List<({String id, String name})> schedules;
  final List<Map<String, dynamic>> triggers;
  final bool canUp;
  final bool canDown;
  final VoidCallback onChanged;
  final ValueChanged<int> onMove;
  final VoidCallback onDelete;
  final VoidCallback onPickDevice;

  @override
  Widget build(BuildContext context) {
    final kind = '${step['kind'] ?? 'wait'}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: LuxeColors.lineSoft),
        color: LuxeColors.surface.withValues(alpha: 0.85),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Stap ${index + 1}',
                  style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              IconButton(
                onPressed: canUp ? () => onMove(-1) : null,
                icon: const Icon(Icons.arrow_upward, size: 18),
              ),
              IconButton(
                onPressed: canDown ? () => onMove(1) : null,
                icon: const Icon(Icons.arrow_downward, size: 18),
              ),
              IconButton(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, size: 18),
              ),
            ],
          ),
          _SelectField(
            label: 'Type',
            value: kind,
            options: const {
              'scene': 'Scène',
              'device': 'Apparaat',
              'knx': 'KNX-schrijfactie',
              'media': 'Media',
              'wait': 'Wachten',
              'schedule': 'Tijdschema aan/uit',
            },
            onChanged: (v) {
              step
                ..clear()
                ..addAll(_defaultStep(v, scenes, media, schedules));
              onChanged();
            },
          ),
          const SizedBox(height: 8),
          _StrField(
            label: kind == 'wait'
                ? 'Wacht (seconden)'
                : 'Wacht vóór deze actie (seconden)',
            value: _msToSecField(step['delayMs']),
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (v) {
              step['delayMs'] = _secToMs(v);
              onChanged();
            },
          ),
          if (kind == 'scene')
            _SelectField(
              label: tr(context, 'Scène'),
              value: scenes.any((s) => s.id == step['sceneId'])
                  ? '${step['sceneId']}'
                  : (scenes.isNotEmpty ? scenes.first.id : ''),
              options: {
                for (final s in scenes) s.id: s.name,
              },
              onChanged: (v) {
                step['sceneId'] = v;
                onChanged();
              },
            ),
          if (kind == 'device')
            _LogicDeviceStepBody(
              house: house,
              step: step,
              onPickDevice: onPickDevice,
              onChanged: onChanged,
            ),
          if (kind == 'knx') ...[
            _StrField(
              label: 'Groepsadres',
              value: '${step['ga'] ?? ''}',
              onChanged: (v) {
                step['ga'] = v.trim();
                onChanged();
              },
            ),
            LuxeSwitchRow(
              title: 'Aan (anders uit)',
              value: step['value'] == true ||
                  step['value'] == 1 ||
                  step['value'] == '1',
              onChanged: (v) {
                step['role'] = 'switch';
                step['value'] = v;
                onChanged();
              },
            ),
          ],
          if (kind == 'media') ...[
            _SelectField(
              label: 'Speler',
              value: media.any((m) => m.id == step['deviceId'])
                  ? '${step['deviceId']}'
                  : (media.isNotEmpty ? media.first.id : ''),
              options: {
                for (final m in media) m.id: m.name,
              },
              onChanged: (v) {
                step['deviceId'] = v;
                onChanged();
              },
            ),
            const SizedBox(height: 8),
            _SelectField(
              label: 'Actie',
              value: step['mediaKind'] == 'ungroup'
                  ? 'ungroup'
                  : '${step['action'] ?? 'pause'}',
              options: const {
                'play': 'Play',
                'pause': 'Pauze',
                'stop': 'Stop',
                'ungroup': 'Zones ontkoppelen',
              },
              onChanged: (v) {
                if (v == 'ungroup') {
                  step['mediaKind'] = 'ungroup';
                  step.remove('action');
                } else {
                  step['mediaKind'] = 'transport';
                  step['action'] = v;
                }
                onChanged();
              },
            ),
          ],
          if (kind == 'schedule') ...[
            if (schedules.isEmpty)
              Text(
                'Geen tijdschema\'s. Maak er eerst een in Instellingen → Automatisering.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (schedules.isNotEmpty) ...[
              Builder(
                builder: (context) {
                  final raw = '${step['scheduleId'] ?? ''}'.trim();
                  final id = schedules.any((s) => s.id == raw)
                      ? raw
                      : schedules.first.id;
                  if (step['scheduleId'] != id) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (step['scheduleId'] == id) return;
                      step['scheduleId'] = id;
                      onChanged();
                    });
                  }
                  return _SelectField(
                    label: 'Tijdschema',
                    value: id,
                    options: {
                      for (final s in schedules) s.id: s.name,
                    },
                    onChanged: (v) {
                      step['scheduleId'] = v;
                      onChanged();
                    },
                  );
                },
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: LuxeFieldLabel('Bij deze trigger'),
              ),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment<bool>(
                    value: true,
                    label: Text('Aanzetten'),
                  ),
                  ButtonSegment<bool>(
                    value: false,
                    label: Text('Uitzetten'),
                  ),
                ],
                selected: {step['enabled'] == true},
                onSelectionChanged: (s) {
                  final on = s.first;
                  step['enabled'] = on;
                  // Uitzetten zonder “alarm uit”-start faalt stil — zet hem goed.
                  if (!on) {
                    for (final t in triggers) {
                      if ('${t['kind']}' != 'alarm') continue;
                      if ('${t['state']}' != 'disarmed') {
                        t['state'] = 'disarmed';
                      }
                    }
                  }
                  onChanged();
                },
              ),
              const SizedBox(height: 8),
              Text(
                step['enabled'] == true
                    ? 'Zet het schema aan (met “inhalen” desnoods meteen). '
                        'Uitzetten regel je zelf in een aparte logica '
                        '(bijv. start “Alarm gaat uit” → Uitzetten).'
                    : 'Zet het schema uit. Start hoort bijv. “Alarm gaat uit” '
                        'te zijn (niet “Alarm gaat aan”).',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: LuxeColors.inkSoft,
                    ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _SelectField extends StatelessWidget {
  const _SelectField({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final String label;
  final String value;
  final Map<String, String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final keys = options.keys.toList();
    final current =
        keys.contains(value) ? value : (keys.isNotEmpty ? keys.first : '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LuxeFieldLabel(label),
          InputDecorator(
            decoration: luxeFilledDecoration(),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: current.isEmpty ? null : current,
                items: [
                  for (final e in options.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) {
                  if (v != null) onChanged(v);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DaysEditor extends StatelessWidget {
  const _DaysEditor({required this.days, required this.onChanged});
  final List<bool> days;
  final ValueChanged<List<bool>> onChanged;

  static const _labels = ['Ma', 'Di', 'Wo', 'Do', 'Vr', 'Za', 'Zo'];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      children: [
        for (var i = 0; i < 7; i++)
          FilterChip(
            label: Text(_labels[i]),
            selected: days[i],
            onSelected: (v) {
              final next = List<bool>.from(days);
              next[i] = v;
              onChanged(next);
            },
          ),
      ],
    );
  }
}

class _StrField extends StatefulWidget {
  const _StrField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.keyboard,
    this.signedNumber = false,
  });
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboard;
  /// Allow leading minus when [keyboard] is number (offsets).
  final bool signedNumber;

  @override
  State<_StrField> createState() => _StrFieldState();
}

class _StrFieldState extends State<_StrField> {
  late final TextEditingController _ctl;

  @override
  void initState() {
    super.initState();
    _ctl = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(covariant _StrField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Alleen syncen als de parent de waarde extern wijzigt (niet tijdens typen).
    if (widget.value != oldWidget.value && widget.value != _ctl.text) {
      _ctl.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LuxeFieldLabel(widget.label),
          TextFormField(
            controller: _ctl,
            keyboardType: widget.keyboard,
            inputFormatters: widget.keyboard == TextInputType.number
                ? [
                    FilteringTextInputFormatter.allow(
                      widget.signedNumber
                          ? RegExp(r'^-?\d*')
                          : RegExp(r'^\d*'),
                    ),
                  ]
                : null,
            decoration: luxeFilledDecoration(),
            onChanged: widget.onChanged,
          ),
        ],
      ),
    );
  }
}

/* ------------------------------ trigger kinds ------------------------------ */

class _TriggerKindOpt {
  const _TriggerKindOpt({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
  });
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
}

const _triggerKinds = [
  _TriggerKindOpt(
    id: 'alarm',
    title: 'Alarmstatus',
    subtitle: 'Satel of KNX-alarm schakelt of gaat in alarm',
    icon: Icons.security_outlined,
  ),
  _TriggerKindOpt(
    id: 'intercom',
    title: 'Intercom',
    subtitle: 'Deurbel / oproep start',
    icon: Icons.doorbell_outlined,
  ),
  _TriggerKindOpt(
    id: 'media',
    title: 'Media',
    subtitle: 'Play, pauze, stop, … op een speler',
    icon: Icons.speaker_outlined,
  ),
  _TriggerKindOpt(
    id: 'heos',
    title: 'Denon-activiteit',
    subtitle: 'Tv kijken, film kijken, ook via de afstandsbediening',
    icon: Icons.tv_outlined,
  ),
  _TriggerKindOpt(
    id: 'time',
    title: 'Kloktijd',
    subtitle: 'Elke dag of op gekozen weekdagen',
    icon: Icons.schedule_outlined,
  ),
  _TriggerKindOpt(
    id: 'astro',
    title: 'Zon',
    subtitle: 'Zonsopgang of zonsondergang',
    icon: Icons.wb_twilight_outlined,
  ),
  _TriggerKindOpt(
    id: 'knx',
    title: 'KNX-groepsadres',
    subtitle: 'Telegram op een groepsadres',
    icon: Icons.hub_outlined,
  ),
];

String _triggerKindLabel(String kind) {
  for (final o in _triggerKinds) {
    if (o.id == kind) return o.title;
  }
  return kind;
}

/* ------------------------------ helpers ------------------------------ */

Map<String, dynamic> _deepCopyMap(Map<String, dynamic> src) {
  final out = <String, dynamic>{};
  for (final e in src.entries) {
    out[e.key] = _cloneJson(e.value);
  }
  return out;
}

Object? _cloneJson(Object? v) {
  if (v is Map) {
    return v.map((k, val) => MapEntry(k, _cloneJson(val)));
  }
  if (v is List) return v.map(_cloneJson).toList();
  return v;
}

Map<String, dynamic> _defaultTrigger(String kind) {
  switch (kind) {
    case 'alarm':
      return {'kind': 'alarm', 'source': 'any', 'state': 'armed'};
    case 'intercom':
      return {'kind': 'intercom', 'event': 'ring'};
    case 'media':
      return {'kind': 'media', 'action': 'play'};
    case 'heos':
      return {'kind': 'heos', 'deviceId': '', 'activity': 'quick:1'};
    case 'time':
      return {
        'kind': 'time',
        'time': '18:00',
        'days': [true, true, true, true, true, true, true],
      };
    case 'astro':
      return {
        'kind': 'astro',
        'event': 'sunset',
        'offsetMin': 0,
        'days': [true, true, true, true, true, true, true],
      };
    case 'knx':
    default:
      return {'kind': 'knx', 'ga': '', 'value': true, 'edge': 'to'};
  }
}

Map<String, dynamic> _defaultCondition(String kind) {
  switch (kind) {
    case 'timeWindow':
      return {'kind': 'timeWindow', 'from': '18:00', 'to': '06:00'};
    case 'knxStatus':
      return {'kind': 'knxStatus', 'ga': '', 'equals': true};
    case 'astro':
      return {'kind': 'astro', 'phase': 'dark', 'offsetMin': 0};
    case 'alarm':
    default:
      return {'kind': 'alarm', 'source': 'any', 'state': 'armed'};
  }
}

Map<String, dynamic> _defaultStep(
  String kind,
  List<({String id, String name})> scenes,
  List<({String id, String name})> media, [
  List<({String id, String name})> schedules = const [],
]) {
  switch (kind) {
    case 'scene':
      return {
        'kind': 'scene',
        'sceneId': scenes.isNotEmpty ? scenes.first.id : '',
        'delayMs': 0,
      };
    case 'device':
      return {
        'kind': 'device',
        'deviceId': '',
        'actions': <Map<String, dynamic>>[],
        'delayMs': 0,
      };
    case 'knx':
      return {
        'kind': 'knx',
        'ga': '',
        'role': 'switch',
        'value': true,
        'delayMs': 0,
      };
    case 'media':
      return {
        'kind': 'media',
        'deviceId': media.isNotEmpty ? media.first.id : '',
        'mediaKind': 'transport',
        'action': 'pause',
        'delayMs': 0,
      };
    case 'schedule':
      return {
        'kind': 'schedule',
        'scheduleId': schedules.isNotEmpty ? schedules.first.id : '',
        'enabled': true,
        'delayMs': 0,
      };
    case 'wait':
    default:
      return {'kind': 'wait', 'delayMs': 2000};
  }
}

List<({String id, String name})> _scheduleChoices(Map<String, dynamic> house) {
  final out = <({String id, String name})>[];
  final raw = house['schedules'];
  if (raw is! List) return out;
  for (final e in raw) {
    if (e is! Map) continue;
    final id = '${e['id'] ?? ''}'.trim();
    if (id.isEmpty) continue;
    final name = '${e['name'] ?? id}'.trim();
    out.add((id: id, name: name.isEmpty ? id : name));
  }
  return out;
}

List<bool> _asDays(Object? raw) {
  if (raw is List && raw.length >= 7) {
    return [for (var i = 0; i < 7; i++) raw[i] == true];
  }
  return [true, true, true, true, true, true, true];
}

String _msToSecField(Object? ms) {
  final n = (ms is num) ? ms.toDouble() : 0.0;
  final s = n / 1000.0;
  if (s == s.roundToDouble()) return '${s.toInt()}';
  return s.toStringAsFixed(1);
}

int _secToMs(String raw) {
  final s = double.tryParse(raw.trim().replaceAll(',', '.')) ?? 0;
  return (s * 1000).round().clamp(0, 300000);
}

List<({String id, String name})> _sceneChoices(Map<String, dynamic> house) {
  final out = <({String id, String name})>[];
  void add(Object? raw) {
    if (raw is! List) return;
    for (final e in raw) {
      if (e is! Map) continue;
      final id = '${e['id'] ?? ''}'.trim();
      final name = '${e['name'] ?? id}'.trim();
      if (id.isEmpty) continue;
      out.add((id: id, name: name.isEmpty ? id : name));
    }
  }

  add(house['scenes']);
  final floors = house['floors'];
  if (floors is List) {
    for (final f in floors) {
      if (f is! Map) continue;
      final rooms = f['rooms'];
      if (rooms is! List) continue;
      for (final r in rooms) {
        if (r is! Map) continue;
        add(r['scenes']);
      }
    }
  }
  return out;
}

List<({String id, String name})> _heosChoices(Map<String, dynamic> house) {
  return [
    for (final m in _mediaChoices(house))
      if (_deviceType(house, m.id) == 'media_heos') m,
  ];
}

String _deviceType(Map<String, dynamic> house, String id) {
  String? found;
  void consider(Object? raw) {
    if (found != null || raw is! List) return;
    for (final e in raw) {
      if (e is! Map) continue;
      if ('${e['id'] ?? ''}' == id) {
        found = '${e['type'] ?? ''}';
        return;
      }
    }
  }

  consider(house['devices']);
  final floors = house['floors'];
  if (floors is List) {
    for (final f in floors) {
      if (f is! Map) continue;
      final rooms = f['rooms'];
      if (rooms is! List) continue;
      for (final r in rooms) {
        if (r is! Map) continue;
        consider(r['devices']);
      }
    }
  }
  return found ?? '';
}

class _HeosTriggerFields extends ConsumerWidget {
  const _HeosTriggerFields({
    required this.house,
    required this.trigger,
    required this.onChanged,
  });

  final Map<String, dynamic> house;
  final Map<String, dynamic> trigger;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final players = _heosChoices(house);
    if (players.isEmpty) {
      return Text(
        'Geen HEOS-speler gevonden. Voeg eerst de Denon toe.',
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    final rawId = '${trigger['deviceId'] ?? ''}'.trim();
    final deviceId =
        players.any((p) => p.id == rawId) ? rawId : players.first.id;
    if (rawId != deviceId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if ('${trigger['deviceId'] ?? ''}' == deviceId) return;
        trigger['deviceId'] = deviceId;
        onChanged();
      });
    }
    final live = ref.watch(mediaStateProvider)[deviceId];
    final activities = live?.activities ?? const <MediaActivity>[];
    final options = <String, String>{
      for (final a in activities) a.id: a.name,
      for (final p in live?.presets ?? const <MediaPreset>[])
        if (p.id.startsWith('input:')) p.id: p.name,
    };
    if (options.isEmpty) {
      options.addAll({
        for (var i = 1; i <= 6; i++) 'quick:$i': 'Quick Select $i',
        'input:inputs/tvaudio': 'TV Audio',
        'input:inputs/bluray': 'Blu-ray',
        'input:inputs/hdmi_arc_1': 'HDMI ARC',
      });
    }
    final rawActivity = '${trigger['activity'] ?? ''}'.trim();
    final activity =
        options.containsKey(rawActivity) ? rawActivity : options.keys.first;
    if (rawActivity != activity) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if ('${trigger['activity'] ?? ''}' == activity) return;
        trigger['activity'] = activity;
        onChanged();
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SelectField(
          label: 'Denon',
          value: deviceId,
          options: {for (final p in players) p.id: p.name},
          onChanged: (v) {
            trigger['deviceId'] = v;
            onChanged();
          },
        ),
        _SelectField(
          label: 'Activiteit',
          value: activity,
          options: options,
          onChanged: (v) {
            trigger['activity'] = v;
            onChanged();
          },
        ),
        Text(
          'Start in de app, op de Denon of via de tv-afstandsbediening. '
          'De acties volgen zodra de Denon deze activiteit meldt.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

List<({String id, String name})> _mediaChoices(Map<String, dynamic> house) {
  final out = <({String id, String name})>[];
  void consider(Object? raw) {
    if (raw is! List) return;
    for (final e in raw) {
      if (e is! Map) continue;
      final type = '${e['type'] ?? ''}';
      if (type != 'media_sonos' &&
          type != 'media_bluesound' &&
          type != 'media_heos') {
        continue;
      }
      final id = '${e['id'] ?? ''}'.trim();
      final name = '${e['name'] ?? id}'.trim();
      if (id.isEmpty) continue;
      out.add((id: id, name: name.isEmpty ? id : name));
    }
  }

  consider(house['devices']);
  final floors = house['floors'];
  if (floors is List) {
    for (final f in floors) {
      if (f is! Map) continue;
      final rooms = f['rooms'];
      if (rooms is! List) continue;
      for (final r in rooms) {
        if (r is! Map) continue;
        consider(r['devices']);
      }
    }
  }
  return out;
}

List<({String id, String name})> _intercomChoices(Map<String, dynamic> house) {
  final out = <({String id, String name})>[];
  final raw = house['intercoms'];
  if (raw is! List) return out;
  for (final e in raw) {
    if (e is! Map) continue;
    final id = '${e['id'] ?? ''}'.trim();
    final name = '${e['name'] ?? id}'.trim();
    if (id.isEmpty) continue;
    out.add((id: id, name: name.isEmpty ? id : name));
  }
  return out;
}

/// Mirrors backend `describeLogic` for live installer text.
String describeHouseLogic(
  Map<String, dynamic> rule,
  Map<String, dynamic> house,
) {
  final starts = <Map<String, dynamic>>[];
  final rawTriggers = rule['triggers'];
  if (rawTriggers is List) {
    for (final t in rawTriggers) {
      if (t is Map) starts.add(Map<String, dynamic>.from(t));
    }
  }
  if (starts.isEmpty) {
    final trigger = rule['trigger'];
    if (trigger is Map) starts.add(Map<String, dynamic>.from(trigger));
  }
  final when = starts.isEmpty
      ? 'Als iets gebeurt'
      : starts.length == 1
          ? _describeTrigger(starts.first, house)
          : starts.map((t) => _describeTrigger(t, house)).join(', of ');
  final conds = <String>[];
  if (rule['conditionsEnabled'] == true) {
    final rawConds = rule['conditions'];
    if (rawConds is List) {
      for (final c in rawConds) {
        if (c is Map) {
          final s = _describeCondition(Map<String, dynamic>.from(c));
          if (s.isNotEmpty) conds.add(s);
        }
      }
    }
  }
  final stepsRaw = rule['steps'];
  final steps = <Map<String, dynamic>>[];
  if (stepsRaw is List) {
    for (final s in stepsRaw) {
      if (s is Map) steps.add(Map<String, dynamic>.from(s));
    }
  }
  final then = _describeSteps(steps, house);
  if (conds.isNotEmpty) {
    return '$when, alleen als ${conds.join(' en ')}, $then';
  }
  return '$when, $then';
}

String _describeTrigger(Map<String, dynamic> t, Map<String, dynamic> house) {
  switch ('${t['kind']}') {
    case 'knx':
      final ga = '${t['ga'] ?? '?'}';
      final v = t['value'];
      final on = v == true || v == 1 || v == '1';
      final off = v == false || v == 0 || v == '0';
      if (on) return 'Als groepsadres $ga aan gaat';
      if (off) return 'Als groepsadres $ga uit gaat';
      return 'Als groepsadres $ga verandert';
    case 'alarm':
      final st = '${t['state'] ?? 'armed'}';
      final verb = switch (st) {
        'disarmed' => 'uit gaat',
        'alarm' => 'in alarm gaat',
        'exit' => 'uitloop begint',
        'entry' => 'inloop begint',
        _ => 'aan gaat',
      };
      return 'Als het alarm $verb';
    case 'intercom':
      final id = '${t['intercomId'] ?? ''}'.trim();
      if (id.isEmpty) return 'Als deurbel overgaat';
      final name = _intercomChoices(house)
          .where((e) => e.id == id)
          .map((e) => e.name)
          .cast<String?>()
          .firstWhere((_) => true, orElse: () => id);
      return 'Als deurbel $name overgaat';
    case 'media':
      final id = '${t['deviceId'] ?? ''}'.trim();
      final act = '${t['action'] ?? 'play'}';
      if (id.isEmpty) return 'Als een mediaspeler een $act-commando krijgt';
      final name = _mediaChoices(house)
          .where((e) => e.id == id)
          .map((e) => e.name)
          .cast<String?>()
          .firstWhere((_) => true, orElse: () => id);
      return 'Als $name een $act-commando krijgt';
    case 'heos':
      final id = '${t['deviceId'] ?? ''}'.trim();
      final activity = '${t['activity'] ?? ''}'.trim();
      final name = _mediaChoices(house)
          .where((e) => e.id == id)
          .map((e) => e.name)
          .cast<String?>()
          .firstWhere((_) => true, orElse: () => id);
      return 'Als $name $activity start';
    case 'time':
      return 'Elke dag om ${t['time'] ?? '??:??'}';
    case 'astro':
      final ev = t['event'] == 'sunrise' ? 'zonsopgang' : 'zonsondergang';
      return 'Elke dag bij $ev';
    default:
      return 'Als iets gebeurt';
  }
}

String _describeCondition(Map<String, dynamic> c) {
  switch ('${c['kind']}') {
    case 'alarm':
      final st = '${c['state'] ?? 'armed'}';
      if (st == 'disarmed') return 'het alarm uit is';
      if (st == 'alarm') return 'het alarm in alarm is';
      if (st == 'exit') return 'het alarm in uitloop is';
      if (st == 'entry') return 'het alarm in inloop is';
      final bits = <String>[];
      final arm = c['armMode'];
      if (arm is int || (arm is num)) {
        bits.add(_satelArmModeNl((arm as num).toInt()));
      }
      final knx = '${c['knxMode'] ?? ''}'.trim();
      if (knx.isNotEmpty) bits.add('KNX $knx');
      if (bits.isEmpty) return 'het alarm aan is';
      return 'het alarm aan is (${bits.join(', ')})';
    case 'astro':
      final off = c['offsetMin'];
      final o = off is num ? off.toInt() : 0;
      final offTxt = o == 0
          ? ''
          : o > 0
              ? ' ($o min later)'
              : ' (${o.abs()} min eerder)';
      return c['phase'] == 'light'
          ? 'het licht is$offTxt'
          : 'het donker is$offTxt';
    case 'timeWindow':
      return 'het tussen ${c['from'] ?? '?'} en ${c['to'] ?? '?'} is';
    case 'knxStatus':
      return 'GA ${c['ga'] ?? '?'} gelijk is aan ${c['equals']}';
    default:
      return '';
  }
}

String _satelArmModeNl(int mode) => switch (mode) {
      0 => 'volledig inschakelen',
      1 => 'gedeeltelijk inschakelen',
      2 => 'nachtmodus',
      3 => 'inschakelen zonder vertraging',
      _ => 'modus $mode',
    };

String _describeSteps(
  List<Map<String, dynamic>> steps,
  Map<String, dynamic> house,
) {
  if (steps.isEmpty) return 'doe niets';
  final parts = <String>[];
  for (final s in steps) {
    final kind = '${s['kind']}';
    if (kind == 'wait') {
      final ms = (s['delayMs'] as num?)?.toInt() ?? 0;
      parts.add('wacht ${_fmtSec(ms)}');
      continue;
    }
    final ms = (s['delayMs'] as num?)?.toInt() ?? 0;
    final delay = ms > 0 ? 'na ${_fmtSec(ms)} ' : '';
    if (kind == 'scene') {
      final id = '${s['sceneId'] ?? ''}';
      final name = _sceneChoices(house)
          .where((e) => e.id == id)
          .map((e) => e.name)
          .cast<String?>()
          .firstWhere((_) => true, orElse: () => id);
      parts.add('${delay}start scène $name');
    } else if (kind == 'knx') {
      parts.add('${delay}schrijf ${s['ga'] ?? '?'}');
    } else if (kind == 'device') {
      parts.add('$delay${_describeDeviceStep(s, house)}');
    } else if (kind == 'media') {
      final id = '${s['deviceId'] ?? ''}';
      final name = _mediaChoices(house)
          .where((e) => e.id == id)
          .map((e) => e.name)
          .cast<String?>()
          .firstWhere((_) => true, orElse: () => id);
      final action = s['mediaKind'] == 'ungroup'
          ? 'ontkoppel'
          : '${s['action'] ?? 'play'}';
      parts.add('$delay$action $name');
    } else if (kind == 'schedule') {
      final id = '${s['scheduleId'] ?? ''}';
      final name = _scheduleChoices(house)
          .where((e) => e.id == id)
          .map((e) => e.name)
          .cast<String?>()
          .firstWhere((_) => true, orElse: () => id);
      final on = s['enabled'] == true;
      parts.add(
        '$delay${on ? 'zet tijdschema aan' : 'zet tijdschema uit'} ($name)',
      );
    }
  }
  if (parts.length == 1) return parts.first;
  if (parts.length == 2) return '${parts[0]} en ${parts[1]}';
  return '${parts.sublist(0, parts.length - 1).join(', ')} en ${parts.last}';
}

String _fmtSec(int ms) {
  if (ms < 1000) return '$ms ms';
  final s = ms / 1000.0;
  if (s == s.roundToDouble()) return '${s.toInt()} seconden';
  return '${s.toStringAsFixed(1)} seconden';
}

HouseConfig? _logicHouseConfig(Map<String, dynamic> house) {
  try {
    return HouseConfig.fromJson(house);
  } catch (_) {
    return null;
  }
}

Map<String, dynamic> _logicDeviceStepMap(Device device, {int delayMs = 0}) {
  final entry = device.defaultSceneEntry()?.withDelayMs(0);
  final actions = entry == null ? const <SceneAction>[] : entry.toActions();
  return {
    'kind': 'device',
    'deviceId': device.id,
    'actions': [for (final action in actions) action.toJson()],
    'delayMs': delayMs,
  };
}

List<SceneAction> _logicStepActions(Map<String, dynamic> step) {
  final raw = step['actions'];
  if (raw is! List) return const [];
  final out = <SceneAction>[];
  for (final item in raw) {
    if (item is! Map) continue;
    try {
      out.add(SceneAction.fromJson(Map<String, dynamic>.from(item)));
    } catch (_) {}
  }
  return out;
}

Device? _logicDeviceById(HouseConfig cfg, String id) {
  for (final device in cfg.allDevices) {
    if (device.id == id) return device;
  }
  return null;
}

String _describeDeviceStep(
  Map<String, dynamic> step,
  Map<String, dynamic> house,
) {
  final id = '${step['deviceId'] ?? ''}'.trim();
  final cfg = _logicHouseConfig(house);
  final device = cfg == null || id.isEmpty ? null : _logicDeviceById(cfg, id);
  final name = device?.name ?? (id.isEmpty ? 'apparaat' : id);
  final actions = _logicStepActions(step);
  for (final action in actions) {
    if (action.role == SceneRole.dimValue && action.value is num) {
      return 'zet $name op ${(action.value as num).toInt()}%';
    }
  }
  for (final action in actions) {
    if (action.role == SceneRole.position && action.value is num) {
      return 'zet $name op ${(action.value as num).toInt()}%';
    }
  }
  for (final action in actions) {
    if (action.role != SceneRole.switch_) continue;
    final on = action.value == true || action.value == 1 || action.value == '1';
    return on ? 'zet $name aan' : 'zet $name uit';
  }
  return 'zet $name';
}

class _LogicDeviceStepBody extends StatelessWidget {
  const _LogicDeviceStepBody({
    required this.house,
    required this.step,
    required this.onPickDevice,
    required this.onChanged,
  });

  final Map<String, dynamic> house;
  final Map<String, dynamic> step;
  final VoidCallback onPickDevice;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final id = '${step['deviceId'] ?? ''}'.trim();
    final cfg = _logicHouseConfig(house);
    final device = cfg == null || id.isEmpty ? null : _logicDeviceById(cfg, id);
    SceneEntry? entry;
    if (device != null) {
      final parsed = tryParseEntry(device, _logicStepActions(step));
      final fallback = parsed ?? device.defaultSceneEntry();
      if (fallback != null && fallback is! MediaEntry) {
        entry = fallback.withDelayMs(0);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        if (entry == null)
          Text(
            id.isEmpty
                ? tr(context, 'Kies een apparaat en zet de stand.')
                : tr(context, 'Apparaat ontbreekt'),
            style: Theme.of(context).textTheme.bodyMedium,
          )
        else ...[
          Text(
            entry.device.name,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text(
            entry.summary(),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: LuxeColors.inkSoft,
                ),
          ),
          const SizedBox(height: 8),
          SceneEntryControls(
            entry: entry,
            onChanged: (next) {
              step['deviceId'] = next.device.id;
              step['actions'] = [
                for (final action in next.withDelayMs(0).toActions())
                  action.toJson(),
              ];
              onChanged();
            },
          ),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: onPickDevice,
            child: Text(
              tr(
                context,
                entry == null ? 'Kies apparaat' : 'Ander apparaat',
              ),
            ),
          ),
        ),
      ],
    );
  }
}
