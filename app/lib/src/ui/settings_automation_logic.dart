import 'package:flutter/material.dart';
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
  bool _dirty = false;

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
        _dirty = false;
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

  Future<void> _save() async {
    final house = _house;
    if (house == null || _saving) return;
    setState(() => _saving = true);
    try {
      final token = ref.read(authProvider).token;
      if (token == null || token.isEmpty) {
        throw StateError('Niet ingelogd');
      }
      // Refetch so we don't overwrite unrelated house edits from another tab.
      final fresh = await fetchInstallerHouse(token);
      fresh['logics'] = house['logics'];
      await putInstallerHouse(token, fresh);
      if (!mounted) return;
      setState(() {
        _house = fresh;
        _dirty = false;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: LuxeColors.ink,
          shape: const StadiumBorder(),
          content: const Text('Logica opgeslagen'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: LuxeColors.danger,
          shape: const StadiumBorder(),
          content: Text('Opslaan mislukt: $e'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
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
                child: const Text('Opnieuw'),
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
          onChanged: () => setState(() => _dirty = true),
        ),
        if (_dirty) ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Opslaan…' : 'Logica opslaan'),
            ),
          ),
        ],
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
