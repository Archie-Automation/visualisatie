import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import '../ui/widgets/luxe_form.dart';

/// Installer: huisbrede soft-logica (NUC). Mutates [house]['logics'] in place.
class LogicInstallerSection extends StatefulWidget {
  const LogicInstallerSection({
    super.key,
    required this.house,
    required this.onChanged,
  });

  final Map<String, dynamic> house;
  final VoidCallback onChanged;

  @override
  State<LogicInstallerSection> createState() => _LogicInstallerSectionState();
}

class _LogicInstallerSectionState extends State<LogicInstallerSection> {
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
    for (final r in _logics) {
      r['description'] = describeHouseLogic(r, widget.house);
    }
    widget.onChanged();
    setState(() {});
  }

  Future<void> _edit(Map<String, dynamic> rule, {required bool isNew}) async {
    final draft = Map<String, dynamic>.from(
      rule.map((k, v) => MapEntry(k, _cloneJson(v))),
    );
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _LogicEditorPage(
          house: widget.house,
          logic: draft,
          isNew: isNew,
        ),
      ),
    );
    if (ok != true) return;
    draft['description'] = describeHouseLogic(draft, widget.house);
    if (isNew) {
      _logics.add(draft);
    } else {
      final i = _logics.indexWhere((e) => e['id'] == draft['id']);
      if (i >= 0) {
        _logics[i] = draft;
      }
    }
    _touch();
  }

  @override
  Widget build(BuildContext context) {
    final logics = _logics;
    return ListView(
      padding: const EdgeInsets.only(bottom: 36),
      children: [
        Text('Logica', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          'Koppel systemen met eenvoudige regels (als dit → dan dat). '
          'Werkt alleen terwijl de server online is — KNX, alarmpaneel en '
          'speakers blijven zelfstandig werken zonder de NUC.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: LuxeColors.inkSoft,
              ),
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () {
              final id =
                  'logic-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
              final rule = <String, dynamic>{
                'id': id,
                'enabled': true,
                'label': '',
                'description': '',
                'trigger': {
                  'kind': 'knx',
                  'ga': '',
                  'value': true,
                  'edge': 'to',
                },
                'conditions': <dynamic>[],
                'steps': [
                  {
                    'kind': 'knx',
                    'ga': '',
                    'role': 'switch',
                    'value': true,
                    'delayMs': 0,
                  },
                ],
                'cooldownSec': 2,
              };
              rule['description'] = describeHouseLogic(rule, widget.house);
              _edit(rule, isNew: true);
            },
            icon: const Icon(Icons.add),
            label: const Text('Logica toevoegen'),
          ),
        ),
        const SizedBox(height: 16),
        if (logics.isEmpty)
          Text(
            'Nog geen logica. Voeg een regel toe om bijvoorbeeld bij alarm '
            'of deurbel iets te schakelen.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        for (var i = 0; i < logics.length; i++)
          _LogicCard(
            logic: logics[i],
            onTap: () => _edit(logics[i], isNew: false),
            onToggle: (v) {
              logics[i]['enabled'] = v;
              _touch();
            },
            onDelete: () {
              logics.removeAt(i);
              _touch();
            },
          ),
      ],
    );
  }
}

class _LogicCard extends StatelessWidget {
  const _LogicCard({
    required this.logic,
    required this.onTap,
    required this.onToggle,
    required this.onDelete,
  });

  final Map<String, dynamic> logic;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final enabled = logic['enabled'] != false;
    final label = ('${logic['label'] ?? ''}').trim();
    final title = label.isEmpty ? 'Naamloze logica' : label;
    final desc = ('${logic['description'] ?? ''}').trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Opacity(
        opacity: enabled ? 1 : 0.55,
        child: Material(
          color: LuxeColors.surface.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: LuxeColors.lineSoft),
              ),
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
        ),
      ),
    );
  }
}

/* ---------------------------- editor page ---------------------------- */

enum _LogicPane { overview, when, conditions, steps }

class _LogicEditorPage extends StatefulWidget {
  const _LogicEditorPage({
    required this.house,
    required this.logic,
    required this.isNew,
  });

  final Map<String, dynamic> house;
  final Map<String, dynamic> logic;
  final bool isNew;

  @override
  State<_LogicEditorPage> createState() => _LogicEditorPageState();
}

class _LogicEditorPageState extends State<_LogicEditorPage> {
  _LogicPane _pane = _LogicPane.overview;
  late final TextEditingController _labelCtrl;

  @override
  void initState() {
    super.initState();
    _labelCtrl = TextEditingController(text: '${widget.logic['label'] ?? ''}');
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> get logic => widget.logic;

  Map<String, dynamic> get trigger {
    final t = logic['trigger'];
    if (t is Map<String, dynamic>) return t;
    if (t is Map) {
      final m = Map<String, dynamic>.from(t);
      logic['trigger'] = m;
      return m;
    }
    final m = <String, dynamic>{
      'kind': 'knx',
      'ga': '',
      'value': true,
      'edge': 'to',
    };
    logic['trigger'] = m;
    return m;
  }

  List<Map<String, dynamic>> get conditions {
    final raw = logic['conditions'];
    if (raw is! List) {
      final list = <Map<String, dynamic>>[];
      logic['conditions'] = list;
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
    logic['conditions'] = out;
    return out;
  }

  List<Map<String, dynamic>> get steps {
    final raw = logic['steps'];
    if (raw is! List) {
      final list = <Map<String, dynamic>>[
        {'kind': 'wait', 'delayMs': 0},
      ];
      logic['steps'] = list;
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
      out.add({'kind': 'wait', 'delayMs': 0});
    }
    logic['steps'] = out;
    return out;
  }

  void _bump() {
    logic['description'] = describeHouseLogic(logic, widget.house);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final desc = describeHouseLogic(logic, widget.house);
    return Scaffold(
      backgroundColor: LuxeColors.cream,
      appBar: AppBar(
        title: Text(widget.isNew ? 'Nieuwe logica' : 'Logica bewerken'),
        actions: [
          TextButton(
            onPressed: () {
              logic['description'] = desc;
              Navigator.pop(context, true);
            },
            child: const Text('Klaar'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
        children: [
          TextField(
            decoration: const InputDecoration(
              labelText: 'Naam (optioneel)',
              border: OutlineInputBorder(),
            ),
            controller: _labelCtrl,
            onChanged: (v) {
              logic['label'] = v;
              _bump();
            },
          ),
          const SizedBox(height: 12),
          LuxeListCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Omschrijving', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 6),
                Text(desc, style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 8),
                Text(
                  'Automatisch gegenereerd. Werkt alleen met online server.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: LuxeColors.inkSoft,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _NavTile(
            title: 'Wanneer',
            subtitle: _triggerSummary(trigger, widget.house),
            onTap: () => setState(() => _pane = _LogicPane.when),
          ),
          _NavTile(
            title: 'Alleen als',
            subtitle: conditions.isEmpty
                ? 'Geen extra voorwaarden'
                : '${conditions.length} voorwaarde(n)',
            onTap: () => setState(() => _pane = _LogicPane.conditions),
          ),
          _NavTile(
            title: 'Dan (stappen)',
            subtitle: '${steps.length} stap(pen)',
            onTap: () => setState(() => _pane = _LogicPane.steps),
          ),
          const SizedBox(height: 8),
          if (_pane == _LogicPane.when) _WhenEditor(trigger: trigger, onChanged: _bump),
          if (_pane == _LogicPane.conditions)
            _ConditionsEditor(
              conditions: conditions,
              onChanged: _bump,
            ),
          if (_pane == _LogicPane.steps)
            _StepsEditor(
              house: widget.house,
              steps: steps,
              onChanged: _bump,
            ),
        ],
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LuxeListCard(
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      ),
    );
  }
}

class _WhenEditor extends StatelessWidget {
  const _WhenEditor({required this.trigger, required this.onChanged});
  final Map<String, dynamic> trigger;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final kind = '${trigger['kind'] ?? 'knx'}';
    return LuxeListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Trigger', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: kind,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'knx', child: Text('KNX-groepsadres')),
              DropdownMenuItem(value: 'alarm', child: Text('Alarmstatus')),
              DropdownMenuItem(value: 'intercom', child: Text('Intercom-oproep')),
              DropdownMenuItem(value: 'media', child: Text('Media-commando')),
              DropdownMenuItem(value: 'time', child: Text('Kloktijd')),
              DropdownMenuItem(value: 'astro', child: Text('Zon (astro)')),
            ],
            onChanged: (v) {
              if (v == null) return;
              trigger
                ..clear()
                ..addAll(_defaultTrigger(v));
              onChanged();
            },
          ),
          const SizedBox(height: 12),
          if (kind == 'knx') ...[
            _StrField(
              label: 'Groepsadres',
              value: '${trigger['ga'] ?? ''}',
              onChanged: (v) {
                trigger['ga'] = v;
                onChanged();
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Alleen bij “aan” (1)'),
              value: trigger['value'] == true ||
                  trigger['value'] == 1 ||
                  trigger['value'] == '1',
              onChanged: (v) {
                trigger['value'] = v;
                trigger['edge'] = 'to';
                onChanged();
              },
            ),
          ],
          if (kind == 'alarm') ...[
            DropdownButtonFormField<String>(
              value: '${trigger['state'] ?? 'armed'}',
              decoration: const InputDecoration(
                labelText: 'Status',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'armed', child: Text('Ingeschakeld')),
                DropdownMenuItem(value: 'disarmed', child: Text('Uitgeschakeld')),
                DropdownMenuItem(value: 'alarm', child: Text('Alarm')),
              ],
              onChanged: (v) {
                if (v == null) return;
                trigger['state'] = v;
                onChanged();
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: '${trigger['source'] ?? 'any'}',
              decoration: const InputDecoration(
                labelText: 'Bron',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'any', child: Text('Satel of KNX-alarm')),
                DropdownMenuItem(value: 'satel', child: Text('Satel')),
                DropdownMenuItem(value: 'knxAlarm', child: Text('KNX-alarm')),
              ],
              onChanged: (v) {
                if (v == null) return;
                trigger['source'] = v;
                onChanged();
              },
            ),
            const SizedBox(height: 8),
            _StrField(
              label: 'Partitie (optioneel, nummer)',
              value: trigger['partition'] == null ? '' : '${trigger['partition']}',
              keyboard: TextInputType.number,
              onChanged: (v) {
                final n = int.tryParse(v.trim());
                if (n == null) {
                  trigger.remove('partition');
                } else {
                  trigger['partition'] = n;
                }
                onChanged();
              },
            ),
          ],
          if (kind == 'intercom')
            _StrField(
              label: 'Intercom-id (leeg = alle)',
              value: '${trigger['intercomId'] ?? ''}',
              onChanged: (v) {
                final t = v.trim();
                if (t.isEmpty) {
                  trigger.remove('intercomId');
                } else {
                  trigger['intercomId'] = t;
                }
                trigger['event'] = 'ring';
                onChanged();
              },
            ),
          if (kind == 'media') ...[
            _StrField(
              label: 'Device-id (leeg = alle media)',
              value: '${trigger['deviceId'] ?? ''}',
              onChanged: (v) {
                final t = v.trim();
                if (t.isEmpty) {
                  trigger.remove('deviceId');
                } else {
                  trigger['deviceId'] = t;
                }
                onChanged();
              },
            ),
            DropdownButtonFormField<String>(
              value: '${trigger['action'] ?? 'play'}',
              decoration: const InputDecoration(
                labelText: 'Commando',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'play', child: Text('Play')),
                DropdownMenuItem(value: 'pause', child: Text('Pauze')),
                DropdownMenuItem(value: 'stop', child: Text('Stop')),
                DropdownMenuItem(value: 'next', child: Text('Volgende')),
                DropdownMenuItem(value: 'previous', child: Text('Vorige')),
                DropdownMenuItem(value: 'mute', child: Text('Mute')),
                DropdownMenuItem(value: 'volume', child: Text('Volume')),
                DropdownMenuItem(value: 'preset', child: Text('Preset')),
              ],
              onChanged: (v) {
                if (v == null) return;
                trigger['action'] = v;
                onChanged();
              },
            ),
          ],
          if (kind == 'time') ...[
            _StrField(
              label: 'Tijd (HH:MM)',
              value: '${trigger['time'] ?? '18:00'}',
              onChanged: (v) {
                trigger['time'] = v.trim();
                onChanged();
              },
            ),
            const SizedBox(height: 8),
            Text('Dagen (ma–zo)', style: Theme.of(context).textTheme.bodySmall),
            _DaysEditor(
              days: _asDays(trigger['days']),
              onChanged: (d) {
                trigger['days'] = d;
                onChanged();
              },
            ),
          ],
          if (kind == 'astro') ...[
            DropdownButtonFormField<String>(
              value: '${trigger['event'] ?? 'sunset'}',
              decoration: const InputDecoration(
                labelText: 'Gebeurtenis',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'sunrise', child: Text('Zonsopgang')),
                DropdownMenuItem(value: 'sunset', child: Text('Zonsondergang')),
              ],
              onChanged: (v) {
                if (v == null) return;
                trigger['event'] = v;
                onChanged();
              },
            ),
            const SizedBox(height: 8),
            _StrField(
              label: 'Offset (minuten, negatief = eerder)',
              value: '${trigger['offsetMin'] ?? 0}',
              keyboard: TextInputType.number,
              onChanged: (v) {
                trigger['offsetMin'] = int.tryParse(v.trim()) ?? 0;
                onChanged();
              },
            ),
            _DaysEditor(
              days: _asDays(trigger['days']),
              onChanged: (d) {
                trigger['days'] = d;
                onChanged();
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _ConditionsEditor extends StatelessWidget {
  const _ConditionsEditor({
    required this.conditions,
    required this.onChanged,
  });
  final List<Map<String, dynamic>> conditions;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return LuxeListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Voorwaarden (allemaal én)',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < conditions.length; i++) ...[
            _ConditionRow(
              condition: conditions[i],
              onChanged: onChanged,
              onDelete: () {
                conditions.removeAt(i);
                onChanged();
              },
            ),
            const Divider(height: 24),
          ],
          OutlinedButton.icon(
            onPressed: () {
              conditions.add({
                'kind': 'alarm',
                'source': 'any',
                'state': 'armed',
              });
              onChanged();
            },
            icon: const Icon(Icons.add),
            label: const Text('Voorwaarde'),
          ),
        ],
      ),
    );
  }
}

class _ConditionRow extends StatelessWidget {
  const _ConditionRow({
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: kind,
                decoration: const InputDecoration(
                  labelText: 'Type',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'alarm', child: Text('Alarmstatus')),
                  DropdownMenuItem(value: 'timeWindow', child: Text('Tijdvenster')),
                  DropdownMenuItem(value: 'knxStatus', child: Text('KNX-status')),
                ],
                onChanged: (v) {
                  if (v == null) return;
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
          DropdownButtonFormField<String>(
            value: '${condition['state'] ?? 'armed'}',
            decoration: const InputDecoration(
              labelText: 'Moet zijn',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'armed', child: Text('Ingeschakeld')),
              DropdownMenuItem(value: 'disarmed', child: Text('Uitgeschakeld')),
              DropdownMenuItem(value: 'alarm', child: Text('In alarm')),
            ],
            onChanged: (v) {
              if (v == null) return;
              condition['state'] = v;
              onChanged();
            },
          ),
        ],
        if (kind == 'timeWindow') ...[
          _StrField(
            label: 'Van (HH:MM)',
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
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Moet “aan” zijn'),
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
    );
  }
}

class _StepsEditor extends StatelessWidget {
  const _StepsEditor({
    required this.house,
    required this.steps,
    required this.onChanged,
  });
  final Map<String, dynamic> house;
  final List<Map<String, dynamic>> steps;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final scenes = _sceneChoices(house);
    final media = _mediaChoices(house);
    return LuxeListCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Stappen (op volgorde)', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          for (var i = 0; i < steps.length; i++)
            _StepRow(
              index: i,
              step: steps[i],
              scenes: scenes,
              media: media,
              canUp: i > 0,
              canDown: i < steps.length - 1,
              onChanged: onChanged,
              onMove: (delta) {
                final j = i + delta;
                if (j < 0 || j >= steps.length) return;
                final tmp = steps[i];
                steps[i] = steps[j];
                steps[j] = tmp;
                onChanged();
              },
              onDelete: () {
                if (steps.length <= 1) return;
                steps.removeAt(i);
                onChanged();
              },
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () {
                  steps.add({
                    'kind': 'scene',
                    'sceneId': scenes.isNotEmpty ? scenes.first.id : '',
                    'delayMs': 0,
                  });
                  onChanged();
                },
                child: const Text('+ Scène'),
              ),
              OutlinedButton(
                onPressed: () {
                  steps.add({
                    'kind': 'knx',
                    'ga': '',
                    'role': 'switch',
                    'value': true,
                    'delayMs': 0,
                  });
                  onChanged();
                },
                child: const Text('+ KNX'),
              ),
              OutlinedButton(
                onPressed: () {
                  steps.add({
                    'kind': 'media',
                    'deviceId': media.isNotEmpty ? media.first.id : '',
                    'mediaKind': 'transport',
                    'action': 'pause',
                    'delayMs': 0,
                  });
                  onChanged();
                },
                child: const Text('+ Media'),
              ),
              OutlinedButton(
                onPressed: () {
                  steps.add({'kind': 'wait', 'delayMs': 2000});
                  onChanged();
                },
                child: const Text('+ Wachten'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.index,
    required this.step,
    required this.scenes,
    required this.media,
    required this.canUp,
    required this.canDown,
    required this.onChanged,
    required this.onMove,
    required this.onDelete,
  });

  final int index;
  final Map<String, dynamic> step;
  final List<({String id, String name})> scenes;
  final List<({String id, String name})> media;
  final bool canUp;
  final bool canDown;
  final VoidCallback onChanged;
  final ValueChanged<int> onMove;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final kind = '${step['kind'] ?? 'wait'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: LuxeColors.lineSoft),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('Stap ${index + 1}', style: Theme.of(context).textTheme.titleSmall),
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
            DropdownButtonFormField<String>(
              value: kind,
              decoration: const InputDecoration(
                labelText: 'Type',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'scene', child: Text('Scène')),
                DropdownMenuItem(value: 'knx', child: Text('KNX-schrijfactie')),
                DropdownMenuItem(value: 'media', child: Text('Media')),
                DropdownMenuItem(value: 'wait', child: Text('Wachten')),
              ],
              onChanged: (v) {
                if (v == null) return;
                step
                  ..clear()
                  ..addAll(_defaultStep(v, scenes, media));
                onChanged();
              },
            ),
            const SizedBox(height: 8),
            if (kind != 'wait')
              _StrField(
                label: 'Wacht vóór deze actie (seconden)',
                value: _msToSecField(step['delayMs']),
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (v) {
                  step['delayMs'] = _secToMs(v);
                  onChanged();
                },
              ),
            if (kind == 'wait')
              _StrField(
                label: 'Wacht (seconden)',
                value: _msToSecField(step['delayMs']),
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (v) {
                  step['delayMs'] = _secToMs(v);
                  onChanged();
                },
              ),
            if (kind == 'scene')
              DropdownButtonFormField<String>(
                value: scenes.any((s) => s.id == step['sceneId'])
                    ? '${step['sceneId']}'
                    : (scenes.isNotEmpty ? scenes.first.id : null),
                decoration: const InputDecoration(
                  labelText: 'Scène',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final s in scenes)
                    DropdownMenuItem(value: s.id, child: Text(s.name)),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  step['sceneId'] = v;
                  onChanged();
                },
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
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Aan (anders uit)'),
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
              DropdownButtonFormField<String>(
                value: media.any((m) => m.id == step['deviceId'])
                    ? '${step['deviceId']}'
                    : (media.isNotEmpty ? media.first.id : null),
                decoration: const InputDecoration(
                  labelText: 'Speler',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final m in media)
                    DropdownMenuItem(value: m.id, child: Text(m.name)),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  step['deviceId'] = v;
                  onChanged();
                },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: '${step['action'] ?? 'pause'}',
                decoration: const InputDecoration(
                  labelText: 'Actie',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'play', child: Text('Play')),
                  DropdownMenuItem(value: 'pause', child: Text('Pauze')),
                  DropdownMenuItem(value: 'stop', child: Text('Stop')),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  step['mediaKind'] = 'transport';
                  step['action'] = v;
                  onChanged();
                },
              ),
            ],
          ],
        ),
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

class _StrField extends StatelessWidget {
  const _StrField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.keyboard,
  });
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboard;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextFormField(
        key: ValueKey('$label-$value'),
        initialValue: value,
        keyboardType: keyboard,
        inputFormatters: keyboard == TextInputType.number
            ? [FilteringTextInputFormatter.digitsOnly]
            : null,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        onChanged: onChanged,
      ),
    );
  }
}

/* ------------------------------ helpers ------------------------------ */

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
    case 'alarm':
    default:
      return {'kind': 'alarm', 'source': 'any', 'state': 'armed'};
  }
}

Map<String, dynamic> _defaultStep(
  String kind,
  List<({String id, String name})> scenes,
  List<({String id, String name})> media,
) {
  switch (kind) {
    case 'scene':
      return {
        'kind': 'scene',
        'sceneId': scenes.isNotEmpty ? scenes.first.id : '',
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
    case 'wait':
    default:
      return {'kind': 'wait', 'delayMs': 2000};
  }
}

List<bool> _asDays(Object? raw) {
  if (raw is List && raw.length >= 7) {
    return [
      for (var i = 0; i < 7; i++) raw[i] == true,
    ];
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

String _triggerSummary(Map<String, dynamic> t, Map<String, dynamic> house) {
  return describeHouseLogic({
    'trigger': t,
    'conditions': const [],
    'steps': [
      {'kind': 'wait', 'delayMs': 0},
    ],
  }, house)
      .split(',')
      .first;
}

/// Mirrors backend `describeLogic` for live installer text.
String describeHouseLogic(
  Map<String, dynamic> rule,
  Map<String, dynamic> house,
) {
  final trigger = rule['trigger'];
  final when = trigger is Map
      ? _describeTrigger(Map<String, dynamic>.from(trigger), house)
      : 'Als iets gebeurt';
  final conds = <String>[];
  final rawConds = rule['conditions'];
  if (rawConds is List) {
    for (final c in rawConds) {
      if (c is Map) {
        final s = _describeCondition(Map<String, dynamic>.from(c));
        if (s.isNotEmpty) conds.add(s);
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
      final verb = st == 'armed'
          ? 'inschakelt'
          : st == 'disarmed'
              ? 'uitschakelt'
              : 'in alarm gaat';
      return 'Als het alarm $verb';
    case 'intercom':
      return 'Als deurbel overgaat';
    case 'media':
      return 'Als een mediaspeler een ${t['action'] ?? 'play'}-commando krijgt';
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
      if (st == 'armed') return 'het alarm aan staat';
      if (st == 'disarmed') return 'het alarm uit staat';
      return 'het alarm in alarm staat';
    case 'timeWindow':
      return 'het tussen ${c['from'] ?? '?'} en ${c['to'] ?? '?'} is';
    case 'knxStatus':
      return 'GA ${c['ga'] ?? '?'} gelijk is aan ${c['equals']}';
    default:
      return '';
  }
}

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
    } else if (kind == 'media') {
      final id = '${s['deviceId'] ?? ''}';
      final name = _mediaChoices(house)
          .where((e) => e.id == id)
          .map((e) => e.name)
          .cast<String?>()
          .firstWhere((_) => true, orElse: () => id);
      parts.add('$delay${s['action'] ?? 'play'} $name');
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
