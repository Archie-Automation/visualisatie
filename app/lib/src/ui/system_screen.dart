import 'package:flutter/material.dart';
import '../l10n_ext.dart';
import '../tr.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../api.dart';
import '../device_activity.dart';
import '../fireplace_virtual.dart';
import '../log_api.dart';
import '../media_api.dart';
import '../models.dart';
import '../room_control_category.dart';
import '../melding_active.dart';
import '../satel_api.dart';
import '../system_category.dart';
import '../theme.dart';
import 'scope_icons.dart';
import '../user_favorite_shortcuts.dart';
import 'alarm_screen.dart' show satelDeviceConfig;
import 'app_nav.dart';
import 'builtin_labels.dart';
import 'responsive.dart';
import 'widgets/device_widgets.dart';
import 'widgets/heater_icon.dart';
import 'widgets/back_pill.dart';
import 'widgets/function_screen_header.dart';
import 'widgets/glass_card.dart';
import 'widgets/luxe_backdrop.dart';

class SystemScreen extends ConsumerWidget {
  const SystemScreen({
    super.key,
    required this.slug,
    this.activeOnly = false,
    this.buildingId,
  });

  final String slug;

  /// From dashboard header status icons: only devices that are currently on.
  final bool activeOnly;

  /// Beperkt apparaten tot dit gebouw. Leeg = het hele huis.
  final String? buildingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfgAsync = ref.watch(configProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LuxeBackdrop(
        child: cfgAsync.when(
          loading: () => const SizedBox.shrink(),
          error: (e, _) => Center(child: Text('$e')),
          data: (cfg) {
            if (slug == kFavorietenSlug) {
              return _FavorietenBody(
                cfg: cfg,
                buildingId: cfg.scopedBuildingId(buildingId),
                onBack: () => appBack(context),
              );
            }
            if (slug == kGrafiekenSlug) {
              return _GrafiekenBody(onBack: () => appBack(context));
            }
            final scope = cfg.scopedBuildingId(buildingId);
            if (slug == kHeatersActivitySlug) {
              return _SystemDevicesBody(
                cfg: cfg,
                slug: slug,
                title: 'Heater',
                icon: Icons.wb_incandescent_outlined,
                devices: [
                  for (final d in heaterDevicesOf(cfg.allDevices))
                    if (cfg.deviceInBuilding(d, scope)) d,
                ],
                activeOnly: activeOnly,
                onBack: () => appBack(context),
              );
            }
            final system = houseSystemBySlug(slug, cfg);
            if (system == null) {
              return _InvalidBody(onBack: () => appBack(context));
            }
            final devices = devicesForHouseSystem(cfg, system, buildingId: scope);
            if (system.slug == 'intercom' && devices.length == 1) {
              return _RedirectToIntercom(intercomId: devices.first.id);
            }
            return _SystemDevicesBody(
              cfg: cfg,
              slug: slug,
              title: displaySystemName(
                context,
                system.name,
                slug: system.slug,
              ),
              icon: system.icon,
              devices: devices,
              activeOnly: activeOnly,
              onBack: () => appBack(context),
            );
          },
        ),
      ),
    );
  }
}

class _InvalidBody extends StatelessWidget {
  const _InvalidBody({required this.onBack});
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FunctionScreenHeader(onBack: onBack, title: context.l10n.systemPageNotFound),
        Expanded(
          child: Center(
            child: Text(
              'Dit systeem bestaat niet (meer).',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
      ],
    );
  }
}

/// One intercom: skip the tile list (same screen as an incoming doorbell).
class _RedirectToIntercom extends StatefulWidget {
  const _RedirectToIntercom({required this.intercomId});
  final String intercomId;

  @override
  State<_RedirectToIntercom> createState() => _RedirectToIntercomState();
}

class _RedirectToIntercomState extends State<_RedirectToIntercom> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      String from = '/';
      try {
        from = GoRouterState.of(context).uri.queryParameters['from'] ?? '/';
      } catch (_) {}
      context.replace(
        Uri(
          path: '/intercom/${widget.intercomId}',
          queryParameters: {'from': from},
        ).toString(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: CircularProgressIndicator(color: LuxeColors.brass),
    );
  }
}

class _SystemDevicesBody extends ConsumerWidget {
  const _SystemDevicesBody({
    required this.cfg,
    required this.slug,
    required this.title,
    required this.icon,
    required this.devices,
    required this.activeOnly,
    required this.onBack,
  });

  final HouseConfig cfg;
  final String slug;
  final String title;
  final IconData icon;
  final List<Device> devices;
  final bool activeOnly;
  final VoidCallback onBack;

  String _headerSubtitle(
    BuildContext context,
    WidgetRef ref,
    List<Device> visible, {
    List<SatelZone> satelZones = const [],
  }) {
    final l10n = context.l10n;
    if (slug == 'meldingen') {
      var items = 0;
      var active = 0;
      final busValues = ref.watch(busProvider).values;
      for (final d in visible) {
        final configured = MeldingTile.configuredItems(d)
            .where((item) => !meldingItemIsValue(item));
        items += configured.length;
        active += MeldingTile.activeItemCount(d, busValues);
      }
      items += satelZones.length;
      active += satelZones.where((z) => z.violated).length;
      if (items == 0) return l10n.systemNoNotificationsConfigured;
      if (active > 0) {
        return active == 1
            ? l10n.systemOneActiveConfigured(items)
            : l10n.systemNActiveConfigured(active, items);
      }
      return items == 1
          ? l10n.systemOneNotification
          : l10n.systemNNotifications(items);
    }
    final n = visible.length;
    if (activeOnly) {
      if (n == 0) return l10n.systemNothingOn;
      if (n == 1) return l10n.systemOneDeviceOn;
      return l10n.systemNDevicesOn(n);
    }
    if (n == 1) return l10n.systemOneDevice;
    return l10n.systemNDevices(n);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mediaStates = ref.watch(mediaStateProvider);
    var visible = devices;
    if (activeOnly) {
      final busValues = ref.watch(busProvider).values;
      final fireplaceVirtual = ref.watch(fireplaceVirtualProvider);
      visible = devices
          .where(
            (d) => isHouseActivityDeviceOn(
              systemSlug: slug,
              device: d,
              busValues: busValues,
              mediaStates: mediaStates,
              fireplaceVirtual: fireplaceVirtual,
            ),
          )
          .toList();
    }
    final satelEnabled =
        slug == 'meldingen' && (ref.watch(satelEnabledProvider).value ?? false);
    final satelZones = satelEnabled
        ? ref.watch(satelStatusProvider).zonesForMeldingen()
        : const <SatelZone>[];
    final floorGroups = _groupByFloorRoom(cfg, visible);
    final placedIds = {
      for (final fg in floorGroups)
        for (final re in fg.rooms)
          for (final d in re.devices) d.id,
    };
    final unplaced = visible.where((d) => !placedIds.contains(d.id)).toList();
    final empty = visible.isEmpty && satelZones.isEmpty;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FunctionScreenHeader(
            onBack: onBack,
            title: title,
            subtitle: _headerSubtitle(context, ref, visible, satelZones: satelZones),
          ),
          Expanded(
            child: empty
                ? Center(
                    child: Text(
                      activeOnly
                          ? 'Niets staat aan.'
                          : context.l10n.systemNoDevicesInSystem,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            color: LuxeColors.inkSoft,
                          ),
                    ),
                  )
                : ListView(
                    padding: EdgeInsets.fromLTRB(
                      context.isPhone ? 14 : 28,
                      8,
                      context.isPhone ? 14 : 28,
                      48,
                    ),
                    children: [
                      _AudioGroupSummary(devices: visible, mediaStates: mediaStates),
                      if (satelZones.isNotEmpty) ...[
                        const _SectionLabel(
                          label: 'SATEL ALARM',
                          brass: true,
                        ),
                        for (var i = 0; i < satelZones.length; i++) ...[
                          if (i > 0) const SizedBox(height: 10),
                          _SatelMeldingZoneCard(zone: satelZones[i]),
                        ],
                        if (visible.isNotEmpty) const SizedBox(height: 22),
                      ],
                      for (final fg in floorGroups) ...[
                        _SectionLabel(
                          floorIcon: fg.floor.icon,
                          label: tr(context, fg.floor.name).toUpperCase(),
                          brass: true,
                        ),
                        for (final re in fg.rooms) ...[
                          _SectionLabel(label: tr(context, re.room.name).toUpperCase()),
                          for (var i = 0; i < re.devices.length; i++) ...[
                            if (i > 0) const SizedBox(height: 18),
                            deviceWidget(re.devices[i]),
                          ],
                          const SizedBox(height: 22),
                        ],
                      ],
                      if (unplaced.isNotEmpty) ...[
                        if (floorGroups.isNotEmpty || satelZones.isNotEmpty)
                          const SizedBox(height: 8),
                        for (var i = 0; i < unplaced.length; i++) ...[
                          if (i > 0) const SizedBox(height: 18),
                          deviceWidget(unplaced[i]),
                        ],
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _SatelMeldingZoneCard extends StatelessWidget {
  const _SatelMeldingZoneCard({required this.zone});
  final SatelZone zone;

  @override
  Widget build(BuildContext context) {
    final on = zone.violated;
    final cfg = satelDeviceConfig(zone.deviceType, on);
    final urgency = satelMeldingUrgency(zone.deviceType);
    final accent = on
        ? (urgency == 'urgent'
            ? const Color(0xFFD32F2F)
            : urgency == 'belangrijk'
                ? const Color(0xFFD97706)
                : const Color(0xFFC08500))
        : LuxeColors.inkSoft;

    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      radius: 18,
      child: Row(
        children: [
          Icon(cfg.icon, size: 28, color: accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  zone.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  satelDeviceTypeLabel(zone.deviceType),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: LuxeColors.inkSoft,
                      ),
                ),
              ],
            ),
          ),
          Text(
            on ? cfg.alertLabel : 'OK',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _FavorietenBody extends ConsumerWidget {
  const _FavorietenBody({
    required this.cfg,
    required this.onBack,
    this.buildingId,
  });

  final HouseConfig cfg;
  final VoidCallback onBack;
  final String? buildingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userDevFavsAsync = ref.watch(userFavoriteDevicesProvider);
    final shortcutsAsync = ref.watch(userFavoriteShortcutsProvider);
    final shortcuts = shortcutsAsync.value ?? const <FavoriteShortcut>[];

    final seenFavIds = <String>{};
    final favDevices = <Device>[];
    for (final d in [...cfg.allDevices, ...cfg.camerasOverview, ...cfg.intercoms]) {
      if (!cfg.deviceInBuilding(d, buildingId)) continue;
      if (effectiveDeviceFav(userDevFavsAsync, d)) {
        if (seenFavIds.add(d.id)) favDevices.add(d);
      }
    }

    final validShortcuts = <FavoriteShortcut>[];
    for (final s in shortcuts) {
      Floor? fl;
      for (final f in cfg.floors) {
        if (f.id == s.floorId) {
          fl = f;
          break;
        }
      }
      if (fl == null) continue;
      final scope = cfg.scopedBuildingId(buildingId);
      if (scope != null && cfg.resolveBuildingId(fl.buildingId) != scope) {
        continue;
      }
      Room? rm;
      for (final r in fl.rooms) {
        if (r.id == s.roomId) {
          rm = r;
          break;
        }
      }
      if (rm == null) continue;
      if (!s.isRoomOnly &&
          !RoomControlCategory.isNavigableSlug(s.categorySlug!)) {
        continue;
      }
      validShortcuts.add(s);
    }

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FunctionScreenHeader(
            onBack: onBack,
            title: context.l10n.systemFavorites,
            subtitle: context.l10n.systemFavoritesSubtitle,
            trailing: HeaderIconButton(
              icon: Icons.star_outline_rounded,
              tooltip: tr(context, 'Favorieten kiezen'),
              onTap: () => _openFavoritePicker(context, cfg, buildingId),
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                context.isPhone ? 14 : 28,
                8,
                context.isPhone ? 14 : 28,
                48,
              ),
              children: [
                if (validShortcuts.isNotEmpty) ...[
                  const _SectionLabel(label: 'SNELKOPPELINGEN'),
                  for (var i = 0; i < validShortcuts.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _FavoriteShortcutRow(cfg: cfg, shortcut: validShortcuts[i]),
                  ],
                  const SizedBox(height: 24),
                ],
                if (favDevices.isNotEmpty) ...[
                  const _SectionLabel(label: 'APPARATEN'),
                  for (var i = 0; i < favDevices.length; i++) ...[
                    if (i > 0) SizedBox(height: 18),
                    _FavoriteDeviceBlock(
                      device: favDevices[i],
                      roomName: cfg.roomForDevice(favDevices[i].id)?.name,
                    ),
                  ],
                ],
                if (validShortcuts.isEmpty && favDevices.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 48),
                    child: Center(
                      child: Text(
                        context.l10n.systemNoFavoritesHint,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                              color: LuxeColors.inkSoft,
                            ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

void _openFavoritePicker(
  BuildContext context,
  HouseConfig cfg,
  String? buildingId,
) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _FavoritePickSheet(cfg: cfg, buildingId: buildingId),
  );
}

class _FavoritePickSheet extends StatelessWidget {
  const _FavoritePickSheet({required this.cfg, this.buildingId});

  final HouseConfig cfg;
  final String? buildingId;

  @override
  Widget build(BuildContext context) {
    final pickable = <Device>[];
    final seen = <String>{};
    for (final d in [...cfg.allDevices, ...cfg.camerasOverview, ...cfg.intercoms]) {
      if (!cfg.deviceInBuilding(d, buildingId)) continue;
      if (seen.add(d.id)) pickable.add(d);
    }
    final light = Theme.of(context).brightness == Brightness.light;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Container(
        color: LuxeColors.cream,
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: LuxeColors.inkSoft.withValues(alpha: light ? 0.35 : 0.45),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  tr(context, 'Favorieten kiezen'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            Flexible(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                itemCount: pickable.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) =>
                    _FavoritePickRow(cfg: cfg, device: pickable[i]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GrafiekenBody extends ConsumerWidget {
  const _GrafiekenBody({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logsAsync = ref.watch(logsListProvider);
    final custom = logsAsync.maybeWhen(
      data: (logs) =>
          logs.where((l) => l.kind == 'custom').toList(growable: false),
      orElse: () => const <LogInfo>[],
    );

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FunctionScreenHeader(
            onBack: onBack,
            title: context.l10n.dashCharts,
            subtitle: custom.isEmpty
                ? context.l10n.dashNoCharts
                : (custom.length == 1
                    ? '1 grafiek'
                    : '${custom.length} grafieken'),
          ),
          Expanded(
            child: logsAsync.when(
              loading: () => Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Text(
                  'Kan grafieken niet laden.',
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: LuxeColors.inkSoft,
                      ),
                ),
              ),
              data: (_) {
                if (custom.isEmpty) {
                  return Center(
                    child: Text(
                      context.l10n.dashNoChartsYet,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            color: LuxeColors.inkSoft,
                          ),
                    ),
                  );
                }
                return ListView(
                  padding: EdgeInsets.fromLTRB(
                    context.isPhone ? 14 : 28,
                    8,
                    context.isPhone ? 14 : 28,
                    48,
                  ),
                  children: [
                    for (var i = 0; i < custom.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      GlassCard(
                        radius: 20,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        onTap: () => appOpen(
                          context,
                          '/log/${Uri.encodeComponent(custom[i].id)}'
                          '?title=${Uri.encodeComponent(custom[i].name)}',
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.show_chart_outlined,
                              color: LuxeColors.brass,
                              size: 22,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    custom[i].name,
                                    style:
                                        Theme.of(context).textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    custom[i].series.length == 1
                                        ? '1 reeks'
                                        : '${custom[i].series.length} reeksen',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(color: LuxeColors.inkSoft),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: LuxeColors.inkSoft,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _FavoriteShortcutRow extends StatelessWidget {
  const _FavoriteShortcutRow({required this.cfg, required this.shortcut});

  final HouseConfig cfg;
  final FavoriteShortcut shortcut;

  @override
  Widget build(BuildContext context) {
    final floor = cfg.floors.cast<Floor?>().firstWhere(
        (f) => f!.id == shortcut.floorId,
        orElse: () => null);
    if (floor == null) return const SizedBox.shrink();
    final room = floor.rooms.cast<Room?>().firstWhere(
        (r) => r!.id == shortcut.roomId,
        orElse: () => null);
    if (room == null) return const SizedBox.shrink();
    final slug = shortcut.isRoomOnly ? null : shortcut.categorySlug;
    final category =
        slug == null ? null : RoomControlCategory.tryParseSlug(slug);
    RoomSegment? deviceSegment;
    if (slug != null && category == null) {
      for (final s in roomControlSegments(room.devices)) {
        if (s.slug == slug) {
          deviceSegment = s;
          break;
        }
      }
    }
    final path = slug == null
        ? '/floor/${floor.id}/room/${room.id}'
        : '/floor/${floor.id}/room/${room.id}/category/$slug';
    final title = tr(
      context,
      category?.labelTitle ??
          (deviceSegment?.devices.firstOrNull?.name != null
              ? deviceSegment!.devices.first.name
              : room.name),
    );
    final subtitle = slug == null
        ? '${tr(context, floor.name)} · ${tr(context, 'kamer')}'
        : '${tr(context, room.name)} · ${tr(context, floor.name)}';

    final icon = category?.icon ??
        deviceSegment?.icon ??
        Icons.meeting_room_outlined;

    return GlassCard(
      radius: 20,
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      onTap: () => appOpen(context, path),
      child: Row(
        children: [
          iconWidgetForData(icon, size: 22, color: LuxeColors.brass) ??
              Icon(icon, color: LuxeColors.brass, size: 22),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: LuxeColors.inkSoft,
                      ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: LuxeColors.inkSoft),
        ],
      ),
    );
  }
}

class _FavoritePickRow extends ConsumerWidget {
  const _FavoritePickRow({required this.cfg, required this.device});

  final HouseConfig cfg;
  final Device device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favs = ref.watch(userFavoriteDevicesProvider);
    final on = effectiveDeviceFav(favs, device);
    final room = cfg.roomForDevice(device.id)?.name;
    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: () => toggleUserFavoriteDevice(ref, cfg, device.id, on),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(context, device.name),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (room != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    tr(context, room),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: LuxeColors.inkSoft,
                        ),
                  ),
                ],
              ],
            ),
          ),
          Icon(
            on ? Icons.star_rounded : Icons.star_outline_rounded,
            color: on ? LuxeColors.brass : LuxeColors.inkSoft,
          ),
        ],
      ),
    );
  }
}

class _FavoriteDeviceBlock extends StatelessWidget {
  const _FavoriteDeviceBlock({required this.device, this.roomName});

  final Device device;
  final String? roomName;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (roomName != null)
          Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              roomName!.toUpperCase(),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: LuxeColors.inkSoft,
                    letterSpacing: 1.1,
                  ),
            ),
          ),
        deviceWidget(device),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({
    required this.label,
    this.icon,
    this.floorIcon,
    this.brass = false,
  });

  final String label;
  final IconData? icon;
  final String? floorIcon;
  final bool brass;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Verdiepingen (brass): groter; light = ink (leesbaar), dark = brass.
    final color = brass
        ? (isDark ? LuxeColors.brass : LuxeColors.ink)
        : LuxeColors.inkSoft;
    final style = brass
        ? Theme.of(context).textTheme.labelLarge?.copyWith(
              color: color,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w700,
              fontSize: context.isPhone ? 15 : 17,
              height: 1.2,
            )
        : Theme.of(context).textTheme.labelLarge?.copyWith(
              color: color,
              letterSpacing: 1.15,
              fontWeight: FontWeight.w600,
              fontSize: context.isPhone ? 13 : 15,
              height: 1.2,
            );

    return Padding(
      padding: EdgeInsets.fromLTRB(4, brass ? 20 : 18, 4, brass ? 12 : 10),
      child: Row(
        children: [
          if (brass) ...[
            scopeFloorGlyph(
              floorIcon,
              size: context.isPhone ? 22 : 26,
              color: color,
            ),
            SizedBox(width: 8),
          ] else if (icon != null) ...[
            Icon(
              icon,
              size: 15,
              color: color,
            ),
            SizedBox(width: 8),
          ],
          Text(label, style: style),
        ],
      ),
    );
  }
}

class _AudioGroupSummary extends StatelessWidget {
  const _AudioGroupSummary({
    required this.devices,
    required this.mediaStates,
  });

  final List<Device> devices;
  final Map<String, MediaState> mediaStates;

  @override
  Widget build(BuildContext context) {
    final audioDeviceIds = devices
        .where((d) =>
            d.type == DeviceType.mediaSonos ||
            d.type == DeviceType.mediaBluesound ||
            d.type == DeviceType.mediaHeos)
        .map((d) => d.id)
        .toSet();
    if (audioDeviceIds.length < 2) return const SizedBox.shrink();

    final groups = <String, List<String>>{};
    for (final id in audioDeviceIds) {
      final s = mediaStates[id];
      if (s == null) continue;
      if (s.groupRole == MediaGroupRole.coordinator &&
          s.groupMemberIds.isNotEmpty) {
        groups[id] = s.groupMemberIds
            .where((m) => audioDeviceIds.contains(m))
            .toList();
      }
    }
    if (groups.isEmpty) return const SizedBox.shrink();

    String name(String id) {
      for (final d in devices) {
        if (d.id == id) return d.name;
      }
      return id;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        children: groups.entries.map((entry) {
          final allIds = [entry.key, ...entry.value];
          return Container(
            margin: EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: LuxeColors.brass.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: LuxeColors.brass.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                Icon(Icons.link_rounded, size: 15, color: LuxeColors.brass),
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: allIds.map((id) {
                      final isCoord = id == entry.key;
                      return Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: isCoord
                              ? LuxeColors.brass.withValues(alpha: 0.15)
                              : LuxeColors.ink.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isCoord
                                ? LuxeColors.brass.withValues(alpha: 0.4)
                                : LuxeColors.ink.withValues(alpha: 0.1),
                          ),
                        ),
                        child: Text(
                          name(id),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: isCoord
                                ? LuxeColors.brass
                                : LuxeColors.ink.withValues(alpha: 0.7),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

List<({Floor floor, List<({Room room, List<Device> devices})> rooms})>
    _groupByFloorRoom(HouseConfig cfg, List<Device> devices) {
  final floorGroups =
      <({Floor floor, List<({Room room, List<Device> devices})> rooms})>[];
  for (final floor in cfg.floors) {
    final roomEntries = <({Room room, List<Device> devices})>[];
    for (final room in floor.rooms) {
      final roomDevs = devices
          .where((d) => room.devices.any((rd) => rd.id == d.id))
          .toList();
      if (roomDevs.isNotEmpty) {
        roomEntries.add((room: room, devices: roomDevs));
      }
    }
    if (roomEntries.isNotEmpty) {
      floorGroups.add((floor: floor, rooms: roomEntries));
    }
  }
  return floorGroups;
}
