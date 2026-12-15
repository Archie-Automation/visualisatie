import 'dart:async';

import 'package:flutter/material.dart';
import '../tr.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../installer/installer_api.dart';
import '../installer/logic_installer_section.dart';
import '../theme.dart';
import 'widgets/luxe_form.dart';

const _kAutomationAdvancedPref = 'settings.automation.advanced';

/// Loads / persists the Automatisering “Geavanceerd” switch.
Future<bool> loadAutomationAdvancedPref() async {
  final sp = await SharedPreferences.getInstance();
  return sp.getBool(_kAutomationAdvancedPref) ?? false;
}

Future<void> saveAutomationAdvancedPref(bool value) async {
  final sp = await SharedPreferences.getInstance();
  await sp.setBool(_kAutomationAdvancedPref, value);
}

/// Installer-only: edit `house.logics` from Instellingen → Automatisering.
/// Wijzigingen worden meteen opgeslagen (anders lijkt automatisering “dood”).
class SettingsAutomationLogicPanel extends ConsumerStatefulWidget {
  const SettingsAutomationLogicPanel({super.key});

  @override
  ConsumerState<SettingsAutomationLogicPanel> createState() =>
      _SettingsAutomationLogicPanelState();
}

class _SettingsAutomationLogicPanelState
    extends ConsumerState<SettingsAutomationLogicPanel> {
  Map<String, dynamic>? _house;
  String? _error;
  bool _loading = true;
  bool _saving = false;
  bool _pendingSave = false;
  int _saveGen = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = ref.read(authProvider).token;
      if (token == null || token.isEmpty) {
        throw StateError('Niet ingelogd');
      }
      final house = await fetchInstallerHouse(token);
      if (!mounted) return;
      setState(() {
        _house = house;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _schedulePersist() {
    unawaited(_persistLogics());
  }

  Future<void> _persistLogics({bool quiet = false}) async {
    final house = _house;
    if (house == null) return;
    if (_saving) {
      _pendingSave = true;
      return;
    }
    final gen = ++_saveGen;
    setState(() => _saving = true);
    try {
      final token = ref.read(authProvider).token;
      if (token == null || token.isEmpty) {
        throw StateError('Niet ingelogd');
      }
      // Snapshot logics before await — later edits go to _house and pending save.
      final logicsSnapshot = house['logics'];
      final fresh = await fetchInstallerHouse(token);
      if (!mounted || gen != _saveGen) return;
      fresh['logics'] = logicsSnapshot;
      final version = await putInstallerHouse(token, fresh);
      fresh['configVersion'] = version;
      if (!mounted || gen != _saveGen) return;
      // Keep in-memory logics if user edited during save; else take server copy.
      if (!_pendingSave) {
        setState(() {
          _house = fresh;
          _saving = false;
        });
      } else {
        setState(() => _saving = false);
      }
      if (!quiet && mounted && !_pendingSave) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: LuxeColors.ink,
            shape: const StadiumBorder(),
            content: Text(tr(context, 'Logica opgeslagen')),
          ),
        );
      }
    } catch (e) {
      if (!mounted || gen != _saveGen) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: LuxeColors.danger,
          shape: const StadiumBorder(),
          content: Text('Opslaan mislukt: $e'),
        ),
      );
    } finally {
      if (_pendingSave && mounted) {
        _pendingSave = false;
        unawaited(_persistLogics(quiet: true));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Logica laden mislukt: $_error',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _reload,
                child: Text(tr(context, 'Opnieuw')),
              ),
            ),
          ],
        ),
      );
    }
    final house = _house;
    if (house == null) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LogicInstallerSection(
          house: house,
          embedded: true,
          onChanged: () {
            setState(() {});
            _schedulePersist();
          },
        ),
        if (_saving)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Opslaan…',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: LuxeColors.inkSoft,
                  ),
            ),
          ),
      ],
    );
  }
}

/// Switch + conditional [SettingsAutomationLogicPanel] for installers.
class SettingsAutomationAdvancedBlock extends ConsumerStatefulWidget {
  const SettingsAutomationAdvancedBlock({super.key});

  @override
  ConsumerState<SettingsAutomationAdvancedBlock> createState() =>
      _SettingsAutomationAdvancedBlockState();
}

class _SettingsAutomationAdvancedBlockState
    extends ConsumerState<SettingsAutomationAdvancedBlock> {
  bool _advanced = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    loadAutomationAdvancedPref().then((v) {
      if (!mounted) return;
      setState(() {
        _advanced = v;
        _ready = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LuxeSwitchRow(
          title: 'Geavanceerd',
          subtitle: _advanced
              ? 'Logica: als dit → dan dat (o.a. tijdschema’s sturen).'
              : 'Uit — alleen eenvoudige tijdschema’s.',
          value: _advanced,
          onChanged: (v) async {
            setState(() => _advanced = v);
            await saveAutomationAdvancedPref(v);
          },
        ),
        if (_advanced) ...[
          const SizedBox(height: 12),
          const SettingsAutomationLogicPanel(),
        ],
      ],
    );
  }
}
