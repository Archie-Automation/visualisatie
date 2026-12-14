import 'dart:async';

import 'package:archie_os/l10n/app_localizations.dart';
import '../l10n_ext.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../tr.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../app_locale.dart';
import '../demo/demo_session.dart';
import '../display_panel_config.dart';
import '../kiosk_mode.dart';
import '../proximity_wake.dart';
import '../alarm_panel_volume.dart';
import '../doorbell_ringer.dart';
import '../push_service.dart';
import '../session_kind_api.dart';
import 'widgets/alarm_delay_sound.dart';
import '../media_api.dart';
import '../models.dart';
import '../roles.dart';
import '../screen_clean.dart';
import '../schedule_api.dart';
import '../software_version.dart';
import '../theme.dart';
import '../theme_mode.dart';
import '../theme_auto_schedule.dart';
import '../user_api.dart';
import 'app_nav.dart';
import 'responsive.dart';
import 'schedule_editor_sheet.dart';
import 'settings_automation_logic.dart';
import 'knx_scene_learn_section.dart';
import 'pairing_section.dart';
import 'users_admin_section.dart';
import 'widgets/back_pill.dart';
import 'widgets/confirm_dialog.dart';
import 'widgets/function_screen_header.dart';
import 'widgets/glass_card.dart';
import 'widgets/luxe_backdrop.dart';
import 'widgets/luxe_form.dart';
import 'house_switch_section.dart';
import 'installer_nav.dart';

enum _SettingsTopic {
  houses,
  appearance,
  doorbell,
  schedules,
  pairing,
  tablet,
  spotify,
  knxScenes,
  users,
}

/// Customer-facing settings: menu first, then one function at a time.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  _SettingsTopic? _topic;

  ThemeData _settingsTheme(ThemeData base) {
    final t = base.textTheme;
    return base.copyWith(
      textTheme: t.copyWith(
        titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w500),
        titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w500),
        bodyLarge: t.bodyLarge?.copyWith(fontWeight: FontWeight.w400),
        bodyMedium: t.bodyMedium?.copyWith(fontWeight: FontWeight.w400),
        bodySmall: t.bodySmall?.copyWith(fontWeight: FontWeight.w400),
        labelLarge: t.labelLarge?.copyWith(
          fontWeight: FontWeight.w500,
          letterSpacing: 1.05,
        ),
        labelMedium: t.labelMedium?.copyWith(fontWeight: FontWeight.w500),
      ),
      listTileTheme: const ListTileThemeData(
        dense: true,
        visualDensity: VisualDensity.compact,
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(isDense: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfgAsync = ref.watch(configProvider);
    final schedAsync = ref.watch(schedulesProvider);
    final auth = ref.watch(authProvider);

    return PopScope(
      canPop: _topic == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _topic = null);
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: LuxeBackdrop(
          child: cfgAsync.when(
            loading: () => Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('$e')),
            data: (cfg) {
              final hideStaffTopic = !auth.isStaff &&
                  (_topic == _SettingsTopic.spotify ||
                      _topic == _SettingsTopic.knxScenes ||
                      _topic == _SettingsTopic.users);
              final hideKnxTopic = _topic == _SettingsTopic.knxScenes &&
                  !cfg.hasKnxSceneLearnAddresses;
              final showMenu = _topic == null ||
                  hideStaffTopic ||
                  hideKnxTopic ||
                  (_topic == _SettingsTopic.tablet &&
                      !wallTabletDeviceSettingsApply);
              return Theme(
                data: _settingsTheme(Theme.of(context)),
                child: showMenu ? _menu(auth, cfg) : _detail(cfg, schedAsync, auth),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _menu(AuthState auth, HouseConfig cfg) {
    return SafeArea(
      child: ListView(
        physics: const ClampingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.only(bottom: 36),
        children: [
          _header(auth),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                LuxeListCard.hPad, 4, LuxeListCard.hPad, 12),
            child: GlassCard(
              radius: 16,
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  if (!kIsWeb) ...[
                    _SettingsMenuTile(
                      icon: Icons.home_work_outlined,
                      title: context.l10n.settingsHouses,
                      subtitle: cfg.projectName.trim().isEmpty
                          ? tr(context, 'Wisselen tussen servers')
                          : cfg.projectName,
                      onTap: () =>
                          setState(() => _topic = _SettingsTopic.houses),
                    ),
                    Divider(height: 1, indent: 50, color: LuxeColors.lineSoft),
                  ],
                  Builder(
                    builder: (context) {
                      final l10n = AppLocalizations.of(context)!;
                      return _SettingsMenuTile(
                        icon: Icons.palette_outlined,
                        title: l10n.settingsAppearanceMenuTitle,
                        subtitle: l10n.settingsAppearanceMenuSubtitle,
                        onTap: () =>
                            setState(() => _topic = _SettingsTopic.appearance),
                      );
                    },
                  ),
                  Divider(height: 1, indent: 50, color: LuxeColors.lineSoft),
                  if (!wallTabletDeviceSettingsApply) ...[
                    _SettingsMenuTile(
                      icon: Icons.notifications_off_outlined,
                      title: context.l10n.settingsDoorbell,
                      subtitle: context.l10n.settingsDoorbellSubtitle,
                      onTap: () =>
                          setState(() => _topic = _SettingsTopic.doorbell),
                    ),
                    Divider(height: 1, indent: 50, color: LuxeColors.lineSoft),
                  ],
                  _SettingsMenuTile(
                    icon: Icons.schedule_outlined,
                    title: context.l10n.settingsAutomation,
                    subtitle: context.l10n.settingsAutomationSubtitle,
                    onTap: () =>
                        setState(() => _topic = _SettingsTopic.schedules),
                  ),
                  Divider(height: 1, indent: 50, color: LuxeColors.lineSoft),
                  _SettingsMenuTile(
                    icon: Icons.devices_outlined,
                    title: context.l10n.settingsDevices,
                    subtitle: auth.isStaff
                        ? context.l10n.settingsDevicesSubtitleStaff
                        : context.l10n.settingsDevicesSubtitleUser,
                    onTap: () =>
                        setState(() => _topic = _SettingsTopic.pairing),
                  ),
                  if (wallTabletDeviceSettingsApply ||
                      isDemoToken(auth.token)) ...[
                    if (wallTabletDeviceSettingsApply) ...[
                      Divider(height: 1, indent: 50, color: LuxeColors.lineSoft),
                      const _KioskModeTile(),
                    ],
                    Divider(height: 1, indent: 50, color: LuxeColors.lineSoft),
                    _SettingsMenuTile(
                      icon: Icons.cleaning_services_outlined,
                      title: context.l10n.settingsScreenClean,
                      subtitle: context.l10n.settingsScreenCleanSubtitle,
                      showChevron: false,
                      onTap: () => openScreenClean(context, ref),
                    ),
                    Divider(height: 1, indent: 50, color: LuxeColors.lineSoft),
                    _SettingsMenuTile(
                      icon: Icons.tablet_android_outlined,
                      title: context.l10n.settingsWallTablet,
                      subtitle: context.l10n.settingsWallTabletSubtitle,
                      onTap: () =>
                          setState(() => _topic = _SettingsTopic.tablet),
                    ),
                  ],
                  if (auth.isStaff &&
                      !wallTabletDeviceSettingsApply &&
                      !isDemoToken(auth.token)) ...[
                    Divider(height: 1, indent: 50, color: LuxeColors.lineSoft),
                    _SettingsMenuTile(
                      icon: Icons.library_music_outlined,
                      title: context.l10n.settingsSpotify,
                      subtitle: context.l10n.settingsSpotifySubtitle,
                      onTap: () =>
                          setState(() => _topic = _SettingsTopic.spotify),
                    ),
                    if (cfg.hasKnxSceneLearnAddresses) ...[
                      Divider(height: 1, indent: 50, color: LuxeColors.lineSoft),
                      _SettingsMenuTile(
                        icon: Icons.tune_outlined,
                        title: context.l10n.settingsKnxScenes,
                        subtitle: context.l10n.settingsKnxScenesSubtitle,
                        onTap: () =>
                            setState(() => _topic = _SettingsTopic.knxScenes),
                      ),
                    ],
                    Divider(height: 1, indent: 50, color: LuxeColors.lineSoft),
                    _SettingsMenuTile(
                      icon: Icons.people_outline,
                      title: context.l10n.settingsUsers,
                      subtitle: auth.isInstaller
                          ? context.l10n.settingsUsersSubtitleInstaller
                          : context.l10n.settingsUsersSubtitleAdmin,
                      onTap: () =>
                          setState(() => _topic = _SettingsTopic.users),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (auth.isAuthed && auth.restoreComplete)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Center(
                child: Text(
                  context.l10n.settingsSignedInAs(auth.username ?? '—', roleLabel(auth.effectiveRole, context.l10n)),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: LuxeColors.inkSoft.withValues(alpha: 0.55),
                        fontSize: 11,
                      ),
                ),
              ),
            ),
          const _VersionFooter(),
        ],
      ),
    );
  }

  Widget _detail(
    HouseConfig cfg,
    AsyncValue<List<Schedule>> schedAsync,
    AuthState auth,
  ) {
    final topic = _topic!;
    final canEditSchedules = canEditScenesInApp(auth, cfg);
    final canRunSchedules =
        canEditSchedules || isDemoToken(auth.token);
    final themeMode = ref.watch(themeModeProvider);
    final showThemeSchedules = showThemeAutoSchedules(themeMode);

    final title = switch (topic) {
      _SettingsTopic.houses => 'Woningen',
      _SettingsTopic.appearance => 'Weergave',
      _SettingsTopic.doorbell => 'Deurbel',
      _SettingsTopic.schedules => 'Automatisering',
      _SettingsTopic.pairing => 'Apparaten',
      _SettingsTopic.tablet => 'Wandtablet',
      _SettingsTopic.spotify => 'Spotify',
      _SettingsTopic.knxScenes => 'KNX-scenes',
      _SettingsTopic.users => 'Gebruikers',
    };
    final infoTitle = title;
    final infoBody = switch (topic) {
      _SettingsTopic.houses =>
        'Elke woning is een eigen server. Deze telefoon onthoudt het adres '
            'en de sessie.\n\n'
            'Een woning toevoegen is een adres invullen of een uitnodiging uit '
            'dat huis (Gebruikers → Uitnodigen). Het huis zelf wordt niet hier aangemaakt.',
      _SettingsTopic.appearance =>
        '${tr(context, 'Kies licht, donker of automatisch.')}\n\n'
        '${showThemeSchedules ? context.l10n.settingsAppearanceAutoHintOn : context.l10n.settingsAppearanceAutoHintOff}',
      _SettingsTopic.doorbell =>
        'Stilzetten geldt voor dit account, op elk scherm waarop je bent ingelogd.\n\n'
            'Volume geldt alleen voor dit paneel. Op een ander scherm zet je het daar apart.',
      _SettingsTopic.schedules => [
          tr(
            context,
            'Eenvoudig: scenes of apparaten op een tijdstip, of bij zonsopkomst '
            'en zonsondergang.',
          ),
          if (auth.isInstaller)
            tr(
              context,
              'Geavanceerd (installer): logica om systemen te koppelen, '
              'bijvoorbeeld een tijdschema alleen bij alarm.',
            ),
          if (!canEditSchedules)
            tr(
              context,
              'Met dit account mag u geen tijdschema\'s wijzigen. Vraag een beheerder.',
            ),
        ].join('\n\n'),
      _SettingsTopic.pairing =>
        'Hier zie je welke apparaten bij jouw account horen en kun je er één '
            'afmelden (bijvoorbeeld een kwijtgeraakte telefoon).\n\n'
            'Iemand (of jezelf op een nieuwe telefoon) uitnodigen: ga naar '
            'Gebruikers, open die persoon en tik Uitnodigen. Alleen de eigenaar '
            'of installer mag dat — ook vanaf een wandpaneel.\n\n'
            'De uitnodiging is 48 uur geldig en eenmalig. Zonder link blijft '
            'het huis van buitenaf dicht.',
      _SettingsTopic.tablet =>
        'Deze instellingen gelden alleen voor dit apparaat. '
            'Op telefoon of in de browser hebben ze geen effect op het wandtablet.\n\n'
            'Wandpaneel-modus: markeert dit scherm als muurtablet in de '
            'apparatenlijst. Uitnodigen kan alleen met eigenaar- of '
            'installer-login — een gewone user op dit scherm kan dat niet.\n\n'
            'Deurbel: volume, geluid en hoe lang dit paneel overgaat gelden alleen hier. '
            'Stilzetten geldt voor dit account op elk scherm.\n\n'
            'Alarm-piep: volume van in-/uitloop en arm-tonen op dit paneel. '
            'Handig als er geen aparte sirene hangt — per tablet in te stellen.\n\n'
            'Na inactiviteit gaat dit scherm terug naar home, daarna een screensaver met klok. '
            'Op een slaapkamer kun je standby aanzetten: dan gaat het scherm uit, backlight uit.\n\n'
            'Koppel de locatie waar dit tablet hangt. Optioneel toont '
            'de screensaver de temperatuur van een ruimte of buitentemperatuur '
            'via groepadres. Zet screensaver uit als de muziekspeler van '
            'die ruimte fullscreen open staat.',
      _SettingsTopic.spotify =>
        'Eén keer inloggen voor dit huis — daarna werkt Spotify op elk paneel.\n\n'
            'Maak eenmalig een gratis app op developer.spotify.com. '
            'Plak Client ID en Client Secret hier, en de Redirect URI exact in die Spotify-app.\n\n'
            'Eerste keer toont de browser een certificaatwaarschuwing. '
            'Kies Geavanceerd → Doorgaan tot je “Certificaat OK” ziet, '
            'daarna Verbind Spotify.',
      _SettingsTopic.knxScenes =>
        'Alleen installer en superuser. U past zelf de waarden aan van KNX-scenes '
            'die de programmeur in ETS heeft gemaakt: dimstand, aan/uit, gordijnen. '
            'Lampen of kanalen toevoegen kan niet.\n\n'
            'Overzicht per ruimte: schakelaar, knop en scene. '
            'Lees de fysieke knop in (groepsadres + fysiek adres), stel bij, en sla op in KNX. '
            'Opslaan in KNX werkt alleen als scene opslaan (store/leren) in ETS '
            'is vrijgegeven.\n\n'
            'Tijdens inlezen gaan lampen in die kamer even uit en aan.',
      _SettingsTopic.users =>
        'Installer ziet alles, inclusief technische configuratie.\n\n'
            'Super user ziet alles in de app en beheert gebruikers, maar niet de KNX-opbouw. '
            'Super user kan de installer blokkeren of weer vrijgeven.\n\n'
            'Een gewone gebruiker ziet alleen wat hier is vrijgegeven: functies, '
            'functies per kamer, hele kamers of verdiepingen, en eventueel scenes.',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FunctionScreenHeader(
          onBack: () => setState(() => _topic = null),
          title: tr(context, title),
          subtitle: topic == _SettingsTopic.tablet
              ? tr(context, 'Alleen dit scherm')
              : null,
          // Zelfde breedte als LuxeListCard / _SettingsCard-tegels.
          horizontalInset: LuxeListCard.hPad,
          trailing: LuxeInfoIconButton(
            title: tr(context, infoTitle),
            body: tr(context, infoBody),
          ),
        ),
        Expanded(
          child: ListView(
            physics: const ClampingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics()),
            padding: const EdgeInsets.only(bottom: 36),
            children: [
              switch (topic) {
                _SettingsTopic.houses => const HouseSwitchSection(),
                _SettingsTopic.appearance =>
                  _AppearanceSection(showTitle: false, config: cfg),
                _SettingsTopic.doorbell =>
                  const _DoorbellMuteSection(showTitle: false),
                _SettingsTopic.schedules => _schedulesSection(
                    context,
                    ref,
                    cfg,
                    schedAsync,
                    canEditSchedules: canEditSchedules,
                    canRunSchedules: canRunSchedules,
                    showLogicAdvanced: auth.isInstaller,
                    showTitle: false,
                  ),
                _SettingsTopic.pairing => const PairingSection(),
                _SettingsTopic.tablet => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _WallPanelKindSection(),
                      const SizedBox(height: 16),
                      const _DisplayPanelSection(showTitle: false),
                      if (DoorbellRinger.supported) ...[
                        const SizedBox(height: 16),
                        const _DoorbellMuteSection(showTitle: true),
                      ],
                      if (!kIsWeb &&
                          defaultTargetPlatform == TargetPlatform.android) ...[
                        const SizedBox(height: 16),
                        const _AlarmPanelVolumeSection(),
                      ],
                    ],
                  ),
                _SettingsTopic.spotify =>
                  const _SpotifySection(showTitle: false),
                _SettingsTopic.knxScenes => KnxSceneLearnSection(cfg: cfg),
                _SettingsTopic.users =>
                  UsersAdminSection(cfg: cfg, showTitle: false),
              },
            ],
          ),
        ),
      ],
    );
  }

  Widget _installerTile(BuildContext ctx, AuthState auth) {
    final locked = !auth.isInstaller;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          LuxeListCard.hPad, 8, LuxeListCard.hPad, 8),
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(24, 20, 16, 20),
        radius: 28,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => openTechnischeConfiguratie(ctx, auth),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Icon(
                  Icons.construction_outlined,
                  color: locked ? LuxeColors.inkSoft : LuxeColors.ink,
                  size: 22,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(ctx, 'TECHNISCHE CONFIGURATIE'),
                        style: Theme.of(ctx).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr(
                          ctx,
                          locked
                              ? 'Alleen voor de installer — tik voor uitleg. '
                                  'Super user beheert gebruikers via Gebruikers hierboven.'
                              : 'Kamers, KNX, camera’s, IP, streams. '
                                  'Ook: gereedschap-icoon op het dashboard. '
                                  'Herstart backend/app: open dit scherm en kies links Project.',
                        ),
                        style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                              color: locked ? LuxeColors.inkSoft : null,
                            ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right,
                    color: locked ? LuxeColors.inkSoft : LuxeColors.inkSoft),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static void _popSettings(BuildContext context) {
    appBack(context);
  }

  Widget _header(AuthState auth) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          LuxeListCard.hPad, 12, LuxeListCard.hPad, 8),
      child: Row(
        children: [
          BackPill(onTap: () => _popSettings(context)),
          const SizedBox(width: 14),
          Text(
            context.l10n.settingsTitle,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
        ],
      ),
    );
  }

  Widget _schedulesSection(
    BuildContext ctx,
    WidgetRef ref,
    HouseConfig cfg,
    AsyncValue<List<Schedule>> schedAsync, {
    required bool canEditSchedules,
    bool canRunSchedules = false,
    bool showLogicAdvanced = false,
    bool showTitle = true,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showTitle)
                _SettingsSectionTitle(
                  icon: Icons.schedule_outlined,
                  title: context.l10n.settingsSchedulesSection,
                  infoTitle: context.l10n.settingsSchedulesInfoTitle,
                  infoBody: [
                    context.l10n.settingsSchedulesInfoBodyMain,
                    if (!canEditSchedules) context.l10n.settingsSchedulesNoEdit,
                  ].join('\n\n'),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 2, 6, 10),
                  child: Text(
                    context.l10n.settingsSchedulesSection,
                    style: Theme.of(ctx).textTheme.labelLarge?.copyWith(
                          letterSpacing: 0.6,
                          color: LuxeColors.inkSoft,
                        ),
                  ),
                ),
              schedAsync.when(
                loading: () => Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(context.l10n.settingsSchedulesLoadFailed('$e')),
                ),
                data: (list) {
                  final addRow = canEditSchedules
                      ? _AddScheduleRow(
                          onTap: () => _openEditor(
                            ctx,
                            ref,
                            cfg,
                            canEditHouse: true,
                            createNew: true,
                          ),
                        )
                      : null;
                  if (list.isEmpty && addRow == null) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                      child: Text(
                        tr(ctx, 'Nog geen tijdschema\'s'),
                        style: Theme.of(ctx).textTheme.bodyMedium,
                      ),
                    );
                  }
                  return Column(
                    children: [
                      for (final s in list) ...[
                        if (s != list.first)
                          Divider(height: 1, color: LuxeColors.lineSoft),
                        _ScheduleRow(
                          schedule: s,
                          config: cfg,
                          canEdit: canEditSchedules,
                          canRun: canRunSchedules,
                          onEdit: () {
                            if (!canEditSchedules) return;
                            _openEditor(ctx, ref, cfg,
                                initial: s, canEditHouse: true);
                          },
                          onToggle: (enabled) async {
                            if (!canEditSchedules) return;
                            final next = [
                              for (final x in list)
                                x.id == s.id
                                    ? x.copyWith(enabled: enabled)
                                    : x
                            ];
                            try {
                              await ref.read(scheduleApiProvider).save(next);
                              if (!ctx.mounted) return;
                              ref.invalidate(schedulesProvider);
                            } catch (err) {
                              if (!ctx.mounted) return;
                              ref.invalidate(schedulesProvider);
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(
                                  behavior: SnackBarBehavior.floating,
                                  backgroundColor: LuxeColors.danger,
                                  shape: const StadiumBorder(),
                                  content: Text(context.l10n.commonSaveFailed('$err')),
                                ),
                              );
                            }
                          },
                          onRun: () async {
                            if (!canRunSchedules) return;
                            try {
                              await ref.read(scheduleApiProvider).runNow(s.id);
                              if (!ctx.mounted) return;
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(
                                  behavior: SnackBarBehavior.floating,
                                  backgroundColor: LuxeColors.ink,
                                  shape: const StadiumBorder(),
                                  content: Text(context.l10n.settingsScheduleStarted(s.name)),
                                ),
                              );
                            } catch (err) {
                              if (!ctx.mounted) return;
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(
                                  behavior: SnackBarBehavior.floating,
                                  backgroundColor: LuxeColors.danger,
                                  shape: const StadiumBorder(),
                                  content: Text(context.l10n.commonFailed('$err')),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                      if (addRow != null) ...[
                        if (list.isNotEmpty)
                          Divider(height: 1, color: LuxeColors.lineSoft),
                        addRow,
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        if (showLogicAdvanced) ...[
          const SizedBox(height: 16),
          const _SettingsCard(
            child: SettingsAutomationAdvancedBlock(),
          ),
        ],
      ],
    );
  }

  Future<void> _openEditor(
    BuildContext ctx,
    WidgetRef ref,
    HouseConfig cfg, {
    Schedule? initial,
    bool canEditHouse = true,
    bool createNew = false,
  }) async {
    final existing =
        canEditHouse ? (ref.read(schedulesProvider).value ?? []) : <Schedule>[];
    final saved = await showModalBottomSheet<List<Schedule>>(
      context: ctx,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ScheduleEditorSheet(
        schedules: existing,
        config: cfg,
        initiallySelectedId: initial?.id,
        createNew: createNew,
        persistHouseSchedules: canEditHouse,
      ),
    );
    if (saved != null) {
      ref.invalidate(schedulesProvider);
    }
  }
}

/// Markeert dit Android-scherm als wandpaneel: geen uitnodigingen vanaf hier.
class _WallPanelKindSection extends ConsumerStatefulWidget {
  const _WallPanelKindSection();

  @override
  ConsumerState<_WallPanelKindSection> createState() =>
      _WallPanelKindSectionState();
}

class _WallPanelKindSectionState extends ConsumerState<_WallPanelKindSection> {
  SessionKind? _kind;
  bool _loading = true;
  bool _saving = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = ref.read(authProvider).token;
    if (token == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final kind = await fetchMySessionKind(token);
      if (!mounted) return;
      setState(() {
        _kind = kind ?? SessionKind.phone;
        _loading = false;
        _err = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _err = '$e'.replaceFirst('Bad state: ', '');
      });
    }
  }

  Future<void> _setPanel(bool on) async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      final next = await setMySessionKind(
        token: token,
        kind: on ? SessionKind.panel : SessionKind.phone,
      );
      if (!mounted) return;
      setState(() => _kind = next);
    } catch (e) {
      if (!mounted) return;
      setState(() => _err = '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPanel = _kind == SessionKind.panel;
    final auth = ref.watch(authProvider);
    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SettingsSectionTitle(
            icon: Icons.tablet_android_outlined,
            title: context.l10n.settingsWallPanelSection,
            subtitle: context.l10n.settingsWallPanelSubtitle,
            infoTitle: context.l10n.settingsWallPanelInfoTitle,
            infoBody: context.l10n.settingsWallPanelInfoBody,
          ),
          const SizedBox(height: 10),
          if (_loading)
            Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            _SettingsToggle(
              label: context.l10n.settingsWallPanelToggle,
              hint: isPanel
                  ? context.l10n.settingsWallPanelHintOn
                  : (auth.isStaff
                      ? context.l10n.settingsWallPanelHintStaff
                      : context.l10n.settingsWallPanelHintUser),
              value: isPanel,
              onChanged: _saving
                  ? null
                  : (v) {
                      if (!v && !auth.isStaff) {
                        setState(() {
                          _err = context.l10n.settingsWallPanelStaffOnlyOff;
                        });
                        return;
                      }
                      _setPanel(v);
                    },
            ),
          if (_err != null) ...[
            const SizedBox(height: 8),
            Text(_err!, style: TextStyle(color: LuxeColors.danger)),
          ],
        ],
      ),
    );
  }
}

class _DisplayPanelSection extends ConsumerStatefulWidget {
  const _DisplayPanelSection({this.showTitle = true});

  final bool showTitle;

  @override
  ConsumerState<_DisplayPanelSection> createState() =>
      _DisplayPanelSectionState();
}

class _DisplayPanelSectionState extends ConsumerState<_DisplayPanelSection> {
  bool _saving = false;

  Future<void> _save(DisplayPanelSettings next) async {
    setState(() => _saving = true);
    try {
      await ref.read(displayPanelSettingsProvider.notifier).save(next);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setStandby(DisplayPanelSettings settings, bool value) async {
    if (!value) {
      await _save(settings.copyWith(standbyInsteadOfScreensaver: false));
      return;
    }
    setState(() => _saving = true);
    final allowed = await ProximityWake.requestStandbyBrightness();
    if (!mounted) return;
    if (!allowed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              context,
              'Zet op dat scherm “Systeeminstellingen wijzigen” aan. Zonder dat blijft de backlight gloeien. Aanraken werkt wel.',
            ),
          ),
        ),
      );
    }
    await _save(settings.copyWith(standbyInsteadOfScreensaver: true));
  }

  List<({String id, String label})> _roomOptions(
    BuildContext context,
    HouseConfig cfg,
  ) {
    final out = <({String id, String label})>[];
    for (final f in cfg.floors) {
      for (final r in f.rooms) {
        out.add((
          id: r.id,
          label: '${tr(context, f.name)} · ${tr(context, r.name)}',
        ));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(displayPanelSettingsProvider);
    final cfg = ref.watch(configProvider).maybeWhen(
          data: (c) => c,
          orElse: () => null,
        );

    return _SettingsCard(
      child: settingsAsync.when(
          loading: () => Padding(
            padding: EdgeInsets.all(8),
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
          error: (e, _) => Text(
            tr(context, 'Wandtablet-instellingen: {error}')
                .replaceAll('{error}', '$e'),
          ),
          data: (settings) {
            final rooms =
                cfg != null ? _roomOptions(context, cfg) : const [];
            final houseOutdoorGa = cfg?.outdoorTemperatureGa?.trim();
            final outdoorAvailable =
                houseOutdoorGa != null && houseOutdoorGa.isNotEmpty;
            final useOutdoor =
                settings.useOutdoorTemperature && outdoorAvailable;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.showTitle) ...[
                _SettingsSectionTitle(
                  icon: Icons.tablet_android_outlined,
                  title: context.l10n.settingsWallTabletSection,
                  subtitle: context.l10n.settingsWallTabletSubtitle,
                  infoTitle: context.l10n.settingsWallTabletInfoTitle,
                  infoBody: context.l10n.settingsWallTabletInfoBody,
                  trailing: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                ),
                const SizedBox(height: 10),
                ] else if (_saving)
                  Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                _SettingsToggle(
                  label: context.l10n.settingsIdleScreensaver,
                  value: settings.enabled,
                  onChanged: _saving
                      ? null
                      : (v) => _save(settings.copyWith(enabled: v)),
                ),
                const SizedBox(height: _kWandtabletFunctionGap),
                _SettingsToggle(
                  label: context.l10n.settingsNoScreensaverMedia,
                  hint: settings.panelRoomId == null
                      ? context.l10n.settingsPickTabletLocationFirst
                      : null,
                  value: settings.suppressScreensaverWhenMusicPlaying &&
                      settings.panelRoomId != null,
                  onChanged: settings.enabled &&
                          !_saving &&
                          settings.panelRoomId != null
                      ? (v) => _save(settings.copyWith(
                            suppressScreensaverWhenMusicPlaying: v,
                          ))
                      : null,
                ),
                const SizedBox(height: _kWandtabletFunctionGap),
                _LabeledBox(
                  label: context.l10n.settingsTabletLocation,
                  child: DropdownButtonFormField<String>(
                  value: settings.panelRoomId != null &&
                          rooms.any((r) => r.id == settings.panelRoomId)
                      ? settings.panelRoomId
                      : null,
                  decoration: _kSettingsBox,
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(context.l10n.settingsNotLinked),
                    ),
                    ...rooms.map(
                      (r) => DropdownMenuItem(
                        value: r.id,
                        child: Text(r.label),
                      ),
                    ),
                  ],
                  onChanged: settings.enabled && !_saving
                      ? (id) {
                          if (id == null) {
                            _save(settings.copyWith(clearPanelRoom: true));
                          } else {
                            final label =
                                rooms.firstWhere((r) => r.id == id).label;
                            _save(settings.copyWith(
                              panelRoomId: id,
                              panelRoomName: label,
                            ));
                          }
                        }
                      : null,
                ),
                ),
                const SizedBox(height: _kWandtabletFunctionGap),
                _MinutesDropdown(
                  label: context.l10n.settingsReturnHome,
                  value: settings.idleHomeMinutes,
                  enabled: settings.enabled && !_saving,
                  onChanged: (v) =>
                      _save(settings.copyWith(idleHomeMinutes: v)),
                ),
                const SizedBox(height: _kWandtabletFunctionGap),
                _MinutesDropdown(
                  label: settings.standbyInsteadOfScreensaver
                      ? context.l10n.settingsScreenOffAfter
                      : context.l10n.settingsScreensaver,
                  value: settings.screensaverMinutes,
                  enabled: settings.enabled && !_saving,
                  allowOff: true,
                  onChanged: (v) =>
                      _save(settings.copyWith(screensaverMinutes: v)),
                ),
                const SizedBox(height: _kWandtabletFunctionGap),
                _SettingsToggle(
                  label: context.l10n.settingsScreenOffInstead,
                  hint: settings.screensaverMinutes <= 0
                      ? context.l10n.settingsScreenOffSetTimeFirst
                      : null,
                  infoTitle: context.l10n.settingsScreenOffInfoTitle,
                  infoBody: context.l10n.settingsScreenOffInfoBody,
                  value: settings.standbyInsteadOfScreensaver,
                  onChanged: settings.enabled &&
                          !_saving &&
                          settings.screensaverMinutes > 0
                      ? (v) => _setStandby(settings, v)
                      : null,
                ),
                const SizedBox(height: _kWandtabletFunctionGap),
                _LabeledBox(
                  label: context.l10n.settingsTempOnScreensaver,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (outdoorAvailable) ...[
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<bool>(
                            segments: [
                              ButtonSegment(
                                value: false,
                                label: Text(context.l10n.settingsRoom),
                              ),
                              ButtonSegment(
                                value: true,
                                label: Text(context.l10n.settingsOutdoorTemp),
                              ),
                            ],
                            selected: {useOutdoor},
                            onSelectionChanged: settings.enabled && !_saving
                                ? (sel) {
                                    if (sel.first) {
                                      _save(settings.copyWith(
                                        useOutdoorTemperature: true,
                                        clearTemperatureRoom: true,
                                        clearTemperatureGa: true,
                                      ));
                                    } else {
                                      final fallbackId =
                                          settings.temperatureRoomId ??
                                              (rooms.isNotEmpty
                                                  ? rooms.first.id
                                                  : null);
                                      String? fallbackName;
                                      if (fallbackId != null) {
                                        for (final r in rooms) {
                                          if (r.id == fallbackId) {
                                            fallbackName = r.label;
                                            break;
                                          }
                                        }
                                      }
                                      _save(settings.copyWith(
                                        useOutdoorTemperature: false,
                                        clearTemperatureGa: true,
                                        clearTemperatureRoom:
                                            fallbackId == null,
                                        temperatureRoomId: fallbackId,
                                        temperatureRoomName: fallbackName,
                                      ));
                                    }
                                  }
                                : null,
                          ),
                        ),
                        if (useOutdoor) ...[
                          const SizedBox(height: 8),
                          Text(
                            tr(
                              context,
                              'GA {ga} (KNX → Weergave op bus)',
                            ).replaceAll('{ga}', houseOutdoorGa),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: LuxeColors.inkSoft),
                          ),
                        ],
                        const SizedBox(height: 12),
                      ],
                      if (!useOutdoor)
                        DropdownButtonFormField<String>(
                          value: settings.temperatureRoomId != null &&
                                  rooms.any(
                                    (r) => r.id == settings.temperatureRoomId,
                                  )
                              ? settings.temperatureRoomId
                              : null,
                          decoration: _kSettingsBox,
                          items: [
                            DropdownMenuItem(
                              value: null,
                              child: Text(context.l10n.settingsNoTemperature),
                            ),
                            ...rooms.map(
                              (r) => DropdownMenuItem(
                                value: r.id,
                                child: Text(r.label),
                              ),
                            ),
                          ],
                          onChanged: settings.enabled && !_saving
                              ? (id) {
                                  if (id == null) {
                                    _save(settings.copyWith(
                                      clearTemperatureRoom: true,
                                      useOutdoorTemperature: false,
                                    ));
                                  } else {
                                    final label = rooms
                                        .firstWhere((r) => r.id == id)
                                        .label;
                                    _save(settings.copyWith(
                                      temperatureRoomId: id,
                                      temperatureRoomName: label,
                                      clearTemperatureGa: true,
                                      useOutdoorTemperature: false,
                                    ));
                                  }
                                }
                              : null,
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
    );
  }
}

class _MinutesDropdown extends StatelessWidget {
  const _MinutesDropdown({
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.allowOff = false,
  });

  final String label;
  final int value;
  final bool enabled;
  final bool allowOff;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final options = allowOff
        ? [0, 1, 2, 3, 5, 10, 15, 30, 60]
        : [1, 2, 3, 5, 10, 15, 30, 60];
    return _LabeledBox(
      label: label,
      child: DropdownButtonFormField<int>(
      value: options.contains(value) ? value : options.first,
      decoration: _kSettingsBox,
      items: options
          .map(
            (m) => DropdownMenuItem(
              value: m,
              child: Text(
                allowOff && m == 0 ? context.l10n.commonOff : '$m min',
              ),
            ),
          )
          .toList(),
      onChanged: enabled ? (v) => v != null ? onChanged(v) : null : null,
    ),
    );
  }
}

class _SpotifySection extends ConsumerStatefulWidget {
  const _SpotifySection({this.showTitle = true});

  final bool showTitle;

  @override
  ConsumerState<_SpotifySection> createState() => _SpotifySectionState();
}

class _SpotifySectionState extends ConsumerState<_SpotifySection> {
  /// When true, show the credentials form even if keys were already saved
  /// (wrong Client ID/Secret must remain editable).
  bool _editingCredentials = false;

  Future<void> _connect(BuildContext ctx) async {
    final api = ref.read(mediaApiProvider);
    final messenger = ScaffoldMessenger.of(ctx);
    final tlsCheck = ref.read(spotifyStatusProvider).value?.tlsCheckUrl;
    try {
      if (tlsCheck != null && tlsCheck.isNotEmpty) {
        await launchUrl(Uri.parse(tlsCheck), mode: LaunchMode.externalApplication);
        if (!ctx.mounted) return;
        final proceed = await showDialog<bool>(
          context: ctx,
          builder: (dctx) => AlertDialog(
            title: Text(context.l10n.settingsSpotifyAllowCert),
            content: const Text(
              'Chrome toont een waarschuwing (zelf-getekend certificaat). '
              'Kies Geavanceerd → Doorgaan tot je “Certificaat OK” ziet. '
              'Daarna tik je hier op Verder.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dctx).pop(false),
                child: Text(context.l10n.actionCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dctx).pop(true),
                child: Text(context.l10n.actionContinue),
              ),
            ],
          ),
        );
        if (proceed != true || !ctx.mounted) return;
      }
      final url = await api.spotifyLoginUrl();
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: LuxeColors.danger,
          shape: const StadiumBorder(),
          content: Text(context.l10n.settingsSpotifyConnectFailed('$e')),
        ),
      );
      return;
    }
    if (!ctx.mounted) return;
    await showDialog<void>(
      context: ctx,
      builder: (dctx) => _SpotifyConnectDialog(
        onFinishUrl: (pasted) => api.spotifyFinish(callbackUrl: pasted),
        pollConnected: () async {
          ref.invalidate(spotifyStatusProvider);
          final next = await ref.read(spotifyStatusProvider.future);
          return next.connected;
        },
      ),
    );
    ref.invalidate(spotifyStatusProvider);
  }

  Future<void> _disconnect() async {
    await ref.read(mediaApiProvider).spotifyDisconnect();
    ref.invalidate(spotifyStatusProvider);
  }

  @override
  Widget build(BuildContext context) {
    final statusAsync = ref.watch(spotifyStatusProvider);
    return _SettingsCard(
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.showTitle) ...[
            _SettingsSectionTitle(
              icon: Icons.library_music_outlined,
              title: context.l10n.settingsSpotifySection,
              infoTitle: 'Spotify',
              infoBody: context.l10n.settingsSpotifyInfoBody,
            ),
            const SizedBox(height: 10),
            ],
            statusAsync.when(
              loading: () => Padding(
                padding: EdgeInsets.all(8),
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              error: (e, _) => Text(
                tr(context, 'Status kon niet geladen worden: {error}')
                    .replaceAll('{error}', '$e'),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              data: (status) => _statusBody(status),
            ),
          ],
        ),
    );
  }

  Widget _statusBody(SpotifyStatus status) {
    if (!status.configured || _editingCredentials) {
      return _SpotifyCredentialsForm(
        suggestedRedirectUri:
            status.suggestedRedirectUri ?? status.redirectUri,
        tlsCheckUrl: status.tlsCheckUrl,
        initialClientId: status.clientId,
        onCancel: status.configured
            ? () => setState(() => _editingCredentials = false)
            : null,
        onSaved: () => setState(() => _editingCredentials = false),
      );
    }
    if (status.connected) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle_rounded,
                  color: LuxeColors.brassDeep, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  status.account != null && status.account!.isNotEmpty
                      ? tr(context, 'Verbonden als {account}')
                          .replaceAll('{account}', status.account!)
                      : tr(context, 'Verbonden'),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              TextButton(
                onPressed: _disconnect,
                child: Text(context.l10n.actionDisconnect),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _editingCredentials = true),
              child: Text(context.l10n.settingsSpotifyEditData),
            ),
          ),
        ],
      );
    }
    final redirect = status.suggestedRedirectUri ?? status.redirectUri ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (redirect.isNotEmpty) ...[
          _RedirectUriBox(redirect),
          if (status.tlsCheckUrl != null) ...[
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(status.tlsCheckUrl!),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.security_rounded),
              label: Text(context.l10n.settingsSpotifyAllowCert),
            ),
          ],
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: () => _connect(context),
              icon: const Icon(Icons.link_rounded),
              label: Text(context.l10n.settingsSpotifyConnect),
            ),
            TextButton(
              onPressed: () => setState(() => _editingCredentials = true),
              child: Text(context.l10n.settingsSpotifyEditData),
            ),
          ],
        ),
      ],
    );
  }
}

/// After the browser login, the user either lands on the backend callback
/// (SSH tunnel / loopback) or pastes the 127.0.0.1 URL that failed to load.
class _SpotifyConnectDialog extends StatefulWidget {
  const _SpotifyConnectDialog({
    required this.onFinishUrl,
    required this.pollConnected,
  });
  final Future<void> Function(String url) onFinishUrl;
  final Future<bool> Function() pollConnected;

  @override
  State<_SpotifyConnectDialog> createState() => _SpotifyConnectDialogState();
}

class _SpotifyConnectDialogState extends State<_SpotifyConnectDialog> {
  final _urlCtrl = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _waiting = true;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _check());
    _check();
  }

  Future<void> _check() async {
    try {
      final ok = await widget.pollConnected();
      if (ok && mounted) Navigator.of(context).pop();
    } catch (_) {
      /* keep waiting */
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final raw = _urlCtrl.text.trim();
    if (raw.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onFinishUrl(raw);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.l10n.settingsSpotifyConnectTitle),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                context,
                'Log in bij Spotify in het geopende venster. '
                'Dit is eenmalig voor het hele huis — daarna werken alle panelen. '
                'Deze dialoog sluit vanzelf als de koppeling lukt.',
              ),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (_waiting) ...[
              const SizedBox(height: 16),
              Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ],
            const SizedBox(height: 12),
            _LabeledBox(
              label: context.l10n.settingsSpotifyCallbackUrl,
              child: TextField(
              controller: _urlCtrl,
              enabled: !_busy,
              minLines: 2,
              maxLines: 4,
              decoration: _kSettingsBox.copyWith(
                hintText:
                    'https://192.168.x.x:4443/api/media/spotify/callback?code=…',
              ),
            ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: LuxeColors.danger,
                    ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(context.l10n.actionReady),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(context.l10n.settingsSpotifySendUrl),
        ),
      ],
    );
  }
}

/// Read-only, copyable box showing a redirect URI to paste into Spotify.
class _RedirectUriBox extends StatelessWidget {
  const _RedirectUriBox(this.uri);
  final String uri;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: LuxeColors.ink.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: LuxeColors.lineSoft),
      ),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              uri,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          IconButton(
            tooltip: tr(context, 'Kopieer'),
            icon: const Icon(Icons.copy_rounded, size: 18),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: uri));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(context.l10n.settingsSpotifyUriCopied)),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Form to enter the Spotify OAuth app credentials directly in the app, so the
/// user can test with their own account without editing server config.
class _SpotifyCredentialsForm extends ConsumerStatefulWidget {
  const _SpotifyCredentialsForm({
    this.suggestedRedirectUri,
    this.tlsCheckUrl,
    this.initialClientId,
    this.onCancel,
    this.onSaved,
  });
  final String? suggestedRedirectUri;
  final String? tlsCheckUrl;
  final String? initialClientId;
  final VoidCallback? onCancel;
  final VoidCallback? onSaved;

  @override
  ConsumerState<_SpotifyCredentialsForm> createState() =>
      _SpotifyCredentialsFormState();
}

class _SpotifyCredentialsFormState
    extends ConsumerState<_SpotifyCredentialsForm> {
  late final TextEditingController _idCtrl;
  final _secretCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _idCtrl = TextEditingController(text: widget.initialClientId ?? '');
  }

  @override
  void dispose() {
    _idCtrl.dispose();
    _secretCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await ref.read(mediaApiProvider).spotifyConfigure(
            clientId: _idCtrl.text.trim(),
            clientSecret: _secretCtrl.text.trim(),
            redirectUri: widget.suggestedRedirectUri,
          );
      ref.invalidate(spotifyStatusProvider);
      widget.onSaved?.call();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: LuxeColors.danger,
          shape: const StadiumBorder(),
          content: Text(context.l10n.commonSaveFailed('$e')),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final redirect = widget.suggestedRedirectUri ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (redirect.isNotEmpty) ...[
          _RedirectUriBox(redirect),
          if (widget.tlsCheckUrl != null)
            TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(widget.tlsCheckUrl!),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.security_rounded),
              label: Text(context.l10n.settingsSpotifyAllowCert),
            ),
          const SizedBox(height: 12),
        ],
        _LabeledBox(
          label: context.l10n.settingsSpotifyClientId,
          child: TextField(
          controller: _idCtrl,
          decoration: _kSettingsBox,
        ),
        ),
        const SizedBox(height: 10),
        _LabeledBox(
          label: context.l10n.settingsSpotifyClientSecret,
          child: TextField(
          controller: _secretCtrl,
          obscureText: true,
          decoration: _kSettingsBox,
        ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_rounded),
              label: Text(context.l10n.actionSave),
            ),
            if (widget.onCancel != null)
              TextButton(
                onPressed: _saving ? null : widget.onCancel,
                child: Text(context.l10n.actionCancel),
              ),
          ],
        ),
      ],
    );
  }
}

class _AddScheduleRow extends StatelessWidget {
  const _AddScheduleRow({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
        child: Row(
          children: [
            Icon(
              Icons.add_rounded,
              size: 20,
              color: LuxeColors.brassDeep,
            ),
            const SizedBox(width: 10),
            Text(
              tr(context, 'Tijdschema toevoegen'),
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}

class _ScheduleRow extends StatelessWidget {
  const _ScheduleRow({
    required this.schedule,
    required this.config,
    required this.canEdit,
    this.canRun,
    required this.onEdit,
    required this.onToggle,
    this.onRun,
    this.locked = false,
  });
  final Schedule schedule;
  final HouseConfig config;
  final bool canEdit;
  final bool? canRun;
  final bool locked;
  final VoidCallback onEdit;
  final ValueChanged<bool> onToggle;
  final VoidCallback? onRun;

  @override
  Widget build(BuildContext context) {
    final s = schedule;
    final cond = s.conditions.isEmpty
        ? ''
        : ' · ${s.conditions.length} ${tr(context, s.conditions.length == 1 ? 'voorwaarde' : 'voorwaarden')}';
    final meta =
        '${describeTrigger(context, s.trigger)} · ${describeAction(context, s.action, config)}$cond';
    return InkWell(
      onTap: canEdit ? onEdit : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 0, 8),
        child: Row(
          children: [
            Icon(
              _triggerIcon(s.trigger),
              size: 18,
              color: LuxeColors.brassDeep,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(context, s.name),
                    style: Theme.of(context).textTheme.bodyLarge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    meta,
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (locked)
              LuxeInfoIconButton(
                title: context.l10n.settingsAppearanceMenuTitle,
                body: context.l10n.settingsThemeScheduleLockedInfo,
              ),
            if (onRun != null)
              IconButton(
                tooltip: (canRun ?? canEdit) ? context.l10n.settingsRunNow : context.l10n.settingsNoPermission,
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.play_arrow_rounded,
                  size: 20,
                  color: (canRun ?? canEdit)
                      ? LuxeColors.ink
                      : LuxeColors.inkSoft,
                ),
                onPressed: (canRun ?? canEdit) ? onRun : null,
              ),
            LuxeOnOffSwitch(
              value: s.enabled,
              onChanged: canEdit ? onToggle : null,
            ),
          ],
        ),
      ),
    );
  }
}

IconData _triggerIcon(ScheduleTrigger t) => switch (t) {
      TimeTrigger() => Icons.access_time_rounded,
      AstroTrigger(event: AstroEvent.sunrise) => Icons.wb_twilight,
      AstroTrigger(event: AstroEvent.sunset) => Icons.nightlight_round,
    };

const _kWeekdayShortNl = ['Ma', 'Di', 'Wo', 'Do', 'Vr', 'Za', 'Zo'];
const _kWeekdayShortEn = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];

String describeTrigger(BuildContext context, ScheduleTrigger t) {
  final en = Localizations.localeOf(context).languageCode == 'en';
  final weekday = en ? _kWeekdayShortEn : _kWeekdayShortNl;
  String days(WeekdayMask m) {
    if (m.every((x) => x)) return tr(context, 'elke dag');
    if (!m[5] && !m[6] && m.take(5).every((x) => x)) {
      return tr(context, 'doordeweeks');
    }
    if (m[5] && m[6] && m.take(5).every((x) => !x)) {
      return tr(context, 'weekend');
    }
    return [
      for (int i = 0; i < 7; i++)
        if (m[i]) weekday[i],
    ].join(', ');
  }

  if (t is TimeTrigger) {
    return '${t.time}  ·  ${days(t.days)}';
  }
  t as AstroTrigger;
  final off = t.offsetMin;
  final offStr = off == 0
      ? ''
      : off > 0
          ? ' +${off}m'
          : ' ${off}m';
  return '${tr(context, t.event.label)}$offStr  ·  ${days(t.days)}';
}

String describeAction(
  BuildContext context,
  ScheduleAction a,
  HouseConfig cfg,
) {
  if (a is ScheduleThemeAction) {
    return tr(context, a.toLight ? 'Weergave: licht' : 'Weergave: donker');
  }
  if (a is ScheduleSceneAction) {
    final steps = a.effectiveSteps;
    if (steps.isEmpty) return tr(context, 'Geen scene');
    if (steps.length == 1) {
      return '${tr(context, 'Scene')}: ${_sceneName(context, cfg, steps.first.sceneId)}';
    }
    return tr(context, '{n} scenes').replaceAll('{n}', '${steps.length}');
  }
  a as ScheduleActionsAction;
  return tr(context, '{n} apparaten').replaceAll('{n}', '${a.actions.length}');
}

String _sceneName(BuildContext context, HouseConfig cfg, String id) {
  for (final s in cfg.scenes) {
    if (s.id == id) return tr(context, s.name);
  }
  for (final f in cfg.floors) {
    for (final r in f.rooms) {
      for (final s in r.scenes) {
        if (s.id == id) {
          return '${tr(context, s.name)}  (${tr(context, r.name)})';
        }
      }
    }
  }
  return tr(context, '(verwijderd)');
}

class _ThemeModeButton extends StatelessWidget {
  const _ThemeModeButton({
    required this.selected,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final bool selected;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final showIcon = !context.isPhone;
    final radius = BorderRadius.circular(14);
    final ink = selected ? LuxeColors.ink : LuxeColors.inkSoft;
    return Material(
      color: LuxeChipChrome.fill(context, pressed: selected),
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(
            horizontal: context.isPhone ? 4 : 10,
          ),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: LuxeChipChrome.border(
                context,
                pressed: selected,
                accent: LuxeColors.brass,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (showIcon) ...[
                Icon(icon, size: 18, color: ink),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          letterSpacing: 0.15,
                          fontSize: context.isPhone ? 13 : 14,
                          color: ink,
                        ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection({required this.config, this.showTitle = true});

  final HouseConfig config;
  final bool showTitle;

  Future<void> _openThemeEditor(
    BuildContext context,
    WidgetRef ref,
    Schedule initial,
  ) async {
    final themeOnes = ref.read(themeAutoScheduleProvider).asSchedules();
    await showModalBottomSheet<List<Schedule>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ScheduleEditorSheet(
        schedules: themeOnes,
        config: config,
        initiallySelectedId: initial.id,
        lockedIds: {for (final s in themeOnes) s.id},
        persistHouseSchedules: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final showAuto = showThemeAutoSchedules(mode);
    final autoHint = showAuto
        ? context.l10n.settingsAppearanceAutoHintOn
        : context.l10n.settingsAppearanceAutoHintOff;
    final themeSched = ref.watch(themeAutoScheduleProvider);
    final themeRows = showAuto ? themeSched.asSchedules() : const <Schedule>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 5, 22, 0),
            child: _SettingsSectionTitle(
              icon: Icons.palette_outlined,
              title: context.l10n.settingsAppearanceSection,
              infoTitle: context.l10n.settingsAppearanceMenuTitle,
              infoBody: context.l10n.settingsAppearanceInfo(autoHint),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 5, 22, 9),
          child: Row(
            children: [
              Expanded(
                child: _ThemeModeButton(
                  selected: mode == ThemeMode.light,
                  label: context.l10n.settingsThemeLight,
                  icon: Icons.light_mode_outlined,
                  onTap: () => ref
                      .read(themeModeProvider.notifier)
                      .setMode(ThemeMode.light),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ThemeModeButton(
                  selected: mode == ThemeMode.dark,
                  label: context.l10n.settingsThemeDark,
                  icon: Icons.dark_mode_outlined,
                  onTap: () => ref
                      .read(themeModeProvider.notifier)
                      .setMode(ThemeMode.dark),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ThemeModeButton(
                  selected: mode == ThemeMode.system,
                  label: context.l10n.settingsThemeAuto,
                  icon: Icons.brightness_auto_outlined,
                  onTap: () => ref
                      .read(themeModeProvider.notifier)
                      .setMode(ThemeMode.system),
                ),
              ),
            ],
          ),
        ),
        const _LanguagePicker(),
        if (showAuto)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 9),
            child: Column(
              children: [
                for (final s in themeRows)
                  _ScheduleRow(
                    schedule: s,
                    config: config,
                    canEdit: true,
                    locked: true,
                    onEdit: () => _openThemeEditor(context, ref, s),
                    onToggle: (enabled) async {
                      final next = themeSched.mergeFromSchedules([
                        s.copyWith(enabled: enabled),
                      ]);
                      await ref
                          .read(themeAutoScheduleProvider.notifier)
                          .save(next);
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _LanguagePicker extends ConsumerWidget {
  const _LanguagePicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final selected = ref.watch(appLocaleProvider);
    final code = selected?.languageCode ??
        Localizations.localeOf(context).languageCode;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SettingsSectionTitle(
            icon: Icons.translate_outlined,
            title: l10n.settingsLanguageTitle.toUpperCase(),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _LangFlagButton(
                  selected: code == 'nl',
                  flag: '🇳🇱',
                  onTap: () => ref
                      .read(appLocaleProvider.notifier)
                      .setLocale(const Locale('nl')),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _LangFlagButton(
                  selected: code == 'en',
                  flag: '🇬🇧',
                  onTap: () => ref
                      .read(appLocaleProvider.notifier)
                      .setLocale(const Locale('en')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LangFlagButton extends StatelessWidget {
  const _LangFlagButton({
    required this.selected,
    required this.flag,
    required this.onTap,
  });

  final bool selected;
  final String flag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    return Material(
      color: LuxeChipChrome.fill(context, pressed: selected),
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          height: 64,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: LuxeChipChrome.border(
                context,
                pressed: selected,
                accent: LuxeColors.brass,
              ),
              width: selected ? 2 : 1,
            ),
          ),
          child: Text(
            flag,
            style: const TextStyle(fontSize: 32, height: 1),
          ),
        ),
      ),
    );
  }
}

class _AlarmPanelVolumeSection extends ConsumerWidget {
  const _AlarmPanelVolumeSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volume = alarmPanelVolumeValue(ref.watch(alarmPanelVolumeProvider));
    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SettingsSectionTitle(
            icon: Icons.volume_up_outlined,
            title: context.l10n.settingsAlarmBeepSection,
            infoTitle: context.l10n.settingsAlarmBeepInfoTitle,
            infoBody: context.l10n.settingsAlarmBeepInfoBody,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.settingsAlarmBeepVolume,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              Text(
                '${(volume * 100).round()}%',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            tr(
              context,
              'Alleen dit paneel. Andere schermen houden hun eigen stand.',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: LuxeColors.brass,
              inactiveTrackColor: LuxeColors.lineSoft,
              thumbColor: LuxeColors.brass,
              overlayShape: SliderComponentShape.noOverlay,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
            ),
            child: Slider(
              value: volume,
              min: 0,
              max: 1,
              divisions: 20,
              label: '${(volume * 100).round()}%',
              onChanged: (v) {
                ref.read(alarmPanelVolumeProvider.notifier).setVolume(v);
                alarmDelaySetVolume(v);
              },
              onChangeEnd: (v) async {
                await ref.read(alarmPanelVolumeProvider.notifier).setVolume(v);
                alarmDelaySetVolume(v);
                await alarmDelayDouble();
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DoorbellMuteSection extends ConsumerStatefulWidget {
  const _DoorbellMuteSection({this.showTitle = true});
  final bool showTitle;

  @override
  ConsumerState<_DoorbellMuteSection> createState() =>
      _DoorbellMuteSectionState();
}

class _DoorbellMuteSectionState extends ConsumerState<_DoorbellMuteSection> {
  bool _busy = false;
  bool _testing = false;
  Timer? _testTimer;

  @override
  void dispose() {
    _testTimer?.cancel();
    if (_testing) {
      DoorbellRinger.stop();
    }
    super.dispose();
  }

  Future<void> _testSound() async {
    if (_testing) return;
    setState(() => _testing = true);
    final volume = doorbellVolumeValue(ref.read(doorbellVolumeProvider));
    final tone = doorbellToneValue(ref.read(doorbellToneProvider));
    await DoorbellRinger.start(volume: volume, toneId: tone);
    _testTimer?.cancel();
    _testTimer = Timer(const Duration(seconds: 8), () async {
      await DoorbellRinger.stop();
      if (mounted) setState(() => _testing = false);
    });
  }

  Future<void> _previewVolume(double volume) async {
    final tone = doorbellToneValue(ref.read(doorbellToneProvider));
    await DoorbellRinger.start(volume: volume, toneId: tone);
    _testTimer?.cancel();
    setState(() => _testing = true);
    _testTimer = Timer(const Duration(seconds: 8), () async {
      await DoorbellRinger.stop();
      if (mounted) setState(() => _testing = false);
    });
  }

  Future<void> _previewTone(String toneId) async {
    await ref.read(doorbellToneProvider.notifier).set(toneId);
    final volume = doorbellVolumeValue(ref.read(doorbellVolumeProvider));
    await DoorbellRinger.start(volume: volume, toneId: toneId);
    _testTimer?.cancel();
    setState(() => _testing = true);
    _testTimer = Timer(const Duration(seconds: 8), () async {
      await DoorbellRinger.stop();
      if (mounted) setState(() => _testing = false);
    });
  }

  Future<void> _setUntil(DateTime? until) async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    setState(() => _busy = true);
    try {
      await patchDoorbellMute(token: token, until: until);
      ref.invalidate(configProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), behavior: SnackBarBehavior.floating),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  DateTime _tonight() {
    final now = DateTime.now();
    var t = DateTime(now.year, now.month, now.day, 22);
    if (!t.isAfter(now)) t = t.add(const Duration(days: 1));
    return t;
  }

  Future<void> _testPush() async {
    final token = ref.read(authProvider).token;
    if (token == null) return;
    setState(() => _busy = true);
    String? err;
    try {
      err = await PushService.sendTest(token);
    } catch (e) {
      err = '$e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(err == null
            ? context.l10n.settingsDoorbellTestOk
            : context.l10n.settingsDoorbellTestFail('$err')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(configProvider).value?.me;
    final silent = me?.doorbellSilent == true;
    final until = me?.doorbellMutedUntil;
    final volume = doorbellVolumeValue(ref.watch(doorbellVolumeProvider));
    final toneId = doorbellToneValue(ref.watch(doorbellToneProvider));
    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.showTitle) ...[
            _SettingsSectionTitle(
              icon: Icons.notifications_off_outlined,
              title: context.l10n.settingsDoorbellSection,
              infoTitle: context.l10n.settingsDoorbell,
              infoBody: context.l10n.settingsDoorbellInfoBody,
            ),
            const SizedBox(height: 10),
          ],
          LuxeSwitchRow(
            title: context.l10n.settingsDoorbellSilent,
            subtitle: silent
                ? _doorbellUntilLabel(context, until)
                : context.l10n.settingsDoorbellSilentSubtitle,
            value: silent,
            onChanged: _busy
                ? null
                : (v) => _setUntil(
                      v ? DateTime.now().add(const Duration(hours: 1)) : null,
                    ),
          ),
          if (PushService.supported) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr(
                      context,
                      'Bel ook als de app dicht is (via Archie Cloud). Test stuurt alleen naar jouw telefoon.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: _busy ? null : _testPush,
                  child: Text(tr(context, 'Testbel')),
                ),
              ],
            ),
          ],
          if (DoorbellRinger.supported) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.settingsAlarmBeepVolume,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
                Text(
                  '${(volume * 100).round()}%',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              tr(
                context,
                'Alleen dit paneel. Andere schermen houden hun eigen stand.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: LuxeColors.brass,
                inactiveTrackColor: LuxeColors.lineSoft,
                thumbColor: LuxeColors.brass,
                overlayShape: SliderComponentShape.noOverlay,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
              ),
              child: Slider(
                value: volume,
                min: 0,
                max: 1,
                divisions: 20,
                label: '${(volume * 100).round()}%',
                onChanged: (v) =>
                    ref.read(doorbellVolumeProvider.notifier).set(v),
                onChangeEnd: _previewVolume,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              tr(context, 'Geluid'),
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in DoorbellRinger.tones)
                  _MuteChip(
                    label: tr(context, t.label),
                    selected: toneId == t.id,
                    onTap: () => _previewTone(t.id),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              tr(context, 'Overgaan'),
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 2),
            Text(
              tr(
                context,
                'Dit paneel gaat over zolang de afringduur van de belgroep. Die stel je in bij de intercom.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _testing ? null : _testSound,
              icon: Icon(
                _testing ? Icons.volume_up : Icons.notifications_active_outlined,
                size: 18,
              ),
              label: Text(
                tr(context, _testing ? 'Speelt…' : 'Test geluid'),
              ),
            ),
          ],
          if (silent) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _MuteChip(
                  label: tr(context, '15 min'),
                  selected: _isAbout(until, const Duration(minutes: 15)),
                  onTap: _busy
                      ? null
                      : () => _setUntil(
                            DateTime.now().add(const Duration(minutes: 15)),
                          ),
                ),
                _MuteChip(
                  label: tr(context, '30 min'),
                  selected: _isAbout(until, const Duration(minutes: 30)),
                  onTap: _busy
                      ? null
                      : () => _setUntil(
                            DateTime.now().add(const Duration(minutes: 30)),
                          ),
                ),
                _MuteChip(
                  label: tr(context, '1 uur'),
                  selected: _isAbout(until, const Duration(hours: 1)),
                  onTap: _busy
                      ? null
                      : () => _setUntil(
                            DateTime.now().add(const Duration(hours: 1)),
                          ),
                ),
                _MuteChip(
                  label: tr(context, '2 uur'),
                  selected: _isAbout(until, const Duration(hours: 2)),
                  onTap: _busy
                      ? null
                      : () => _setUntil(
                            DateTime.now().add(const Duration(hours: 2)),
                          ),
                ),
                _MuteChip(
                  label: tr(context, 'Tot vanavond'),
                  selected: _isTonight(until),
                  onTap: _busy ? null : () => _setUntil(_tonight()),
                ),
                _MuteChip(
                  label: tr(context, 'Tot ik aanzet'),
                  selected: until != null && until.year >= 2090,
                  onTap: _busy
                      ? null
                      : () => _setUntil(DateTime.utc(2099, 12, 31)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  bool _isAbout(DateTime? until, Duration d) {
    if (until == null || until.year >= 2090) return false;
    final target = DateTime.now().add(d);
    return until.difference(target).abs() < const Duration(minutes: 3);
  }

  bool _isTonight(DateTime? until) {
    if (until == null || until.year >= 2090) return false;
    final t = _tonight();
    return until.difference(t).abs() < const Duration(minutes: 3);
  }
}

String _doorbellUntilLabel(BuildContext context, DateTime? until) {
  if (until == null) return tr(context, 'Stil');
  if (until.year >= 2090) {
    return tr(context, 'Stil tot je hem weer aanzet');
  }
  final local = until.toLocal();
  final now = DateTime.now();
  final sameDay = local.year == now.year &&
      local.month == now.month &&
      local.day == now.day;
  final time = DateFormat('HH:mm').format(local);
  if (sameDay) {
    return tr(context, 'Stil tot {time}').replaceAll('{time}', time);
  }
  return tr(context, 'Stil tot {when}')
      .replaceAll('{when}', DateFormat('d MMM HH:mm').format(local));
}

class _MuteChip extends StatelessWidget {
  const _MuteChip({
    required this.label,
    required this.selected,
    this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: onTap == null ? null : (_) => onTap!(),
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
    );
  }
}

class _VersionFooter extends ConsumerWidget {
  const _VersionFooter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final status = ref.watch(softwareVersionStatusProvider).asData?.value;
    final server = status?.running.version;
    final app = status?.clientVersion?.version ?? kAppVersion;
    final line = auth.isInstaller && server != null && server.isNotEmpty
        ? '${tr(context, 'app')} $app · ${tr(context, 'server')} $server'
        : '${tr(context, 'versie')} $app';
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Center(
        child: Text(
          line,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: LuxeColors.inkSoft.withValues(alpha: 0.45),
                fontSize: 11,
              ),
        ),
      ),
    );
  }
}

class _KioskModeTile extends ConsumerWidget {
  const _KioskModeTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(kioskModeProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
      child: Row(
        children: [
          Icon(Icons.phonelink_lock_outlined, color: LuxeColors.ink, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.settingsKiosk,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 1),
                Text(
                  tr(
                    context,
                    on
                        ? 'Aan. Home blijft in Archie OS.'
                        : 'Zet dit tablet vast in de app',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          LuxeOnOffSwitch(
            value: on,
            onChanged: (next) async {
              // Kiosk uitzetten: bevestiging (voorkomt per ongeluk verlaten).
              if (!next) {
                final ok = await maybeConfirm(
                  context,
                  ConfirmPrompt(
                    title: context.l10n.settingsKioskDisableConfirm,
                    message: context.l10n.settingsKioskDisableMessage,
                  ),
                );
                if (!ok) return;
              }
              await ref.read(kioskModeProvider.notifier).setEnabled(next);
              if (!next) return;
              // Kiosk op de muur ⇒ ook geen uitnodigingen vanaf dit scherm.
              final token = ref.read(authProvider).token;
              if (token == null) return;
              try {
                await setMySessionKind(token: token, kind: SessionKind.panel);
              } catch (_) {
                /* lokaal kiosk blijft aan; kind synct later via Wandtablet */
              }
            },
          ),
        ],
      ),
    );
  }
}

class _SettingsMenuTile extends StatelessWidget {
  const _SettingsMenuTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.showChevron = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
        child: Row(
          children: [
            Icon(icon, color: LuxeColors.ink, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (showChevron)
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: LuxeColors.inkSoft,
              ),
          ],
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          LuxeListCard.hPad, 5, LuxeListCard.hPad, 9),
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        radius: 18,
        child: child,
      ),
    );
  }
}

const _kSettingsBox = InputDecoration(
  floatingLabelBehavior: FloatingLabelBehavior.never,
  border: OutlineInputBorder(),
);

const double _kWandtabletFunctionGap = 22;

class _SettingsToggle extends StatelessWidget {
  const _SettingsToggle({
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
    this.infoTitle,
    this.infoBody,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? hint;
  final String? infoTitle;
  final String? infoBody;

  @override
  Widget build(BuildContext context) {
    final info = infoTitle != null && infoBody != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            if (info) ...[
              const SizedBox(width: 4),
              LuxeInfoIconButton(title: infoTitle!, body: infoBody!),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Switch(
                value: value,
                onChanged: onChanged,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
          if (hint != null) ...[
            const SizedBox(height: 2),
            Text(
              hint!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: LuxeColors.inkSoft,
                  ),
            ),
          ],
        ],
        ),
      ],
    );
  }
}

class _LabeledBox extends StatelessWidget {
  const _LabeledBox({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
        child,
      ],
    );
  }
}

class _SettingsSectionTitle extends StatelessWidget {
  const _SettingsSectionTitle({
    required this.icon,
    required this.title,
    this.infoTitle,
    this.infoBody,
    this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? infoTitle;
  final String? infoBody;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final hasInfo = infoTitle != null &&
        infoBody != null &&
        infoTitle!.trim().isNotEmpty &&
        infoBody!.trim().isNotEmpty;
    return Row(
      children: [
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
                      title,
                      style: Theme.of(context).textTheme.labelLarge,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (hasInfo) ...[
                    const SizedBox(width: 4),
                    LuxeInfoIconButton(title: infoTitle!, body: infoBody!),
                  ],
                ],
              ),
              if (subtitle != null) ...[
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
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing!,
        ],
      ],
    );
  }
}

