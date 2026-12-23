import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import '../tr.dart';
import 'package:archie_os/l10n/app_localizations.dart';
import '../l10n_ext.dart';
import 'builtin_labels.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../api.dart';
import '../display_panel_config.dart';
import '../kiosk_mode.dart';
import '../energy_state.dart';
import '../demo/demo_session.dart';
import '../device_activity.dart';
import '../fireplace_virtual.dart';
import '../idle_reset.dart';
import '../log_api.dart';
import '../media_api.dart';
import '../melding_active.dart';
import '../models.dart';
import 'widgets/confirm_dialog.dart';
import '../room_control_category.dart';
import '../knx_alarm.dart';
import '../satel_api.dart';
import '../theme.dart';
import '../user_favorite_shortcuts.dart';
import 'responsive.dart';
import 'widgets/back_pill.dart';
import 'widgets/device_tile_shell.dart';
import 'widgets/campfire_icon.dart';
import 'widgets/equalizer_icon.dart';
import 'widgets/light_status_icon.dart';
import 'widgets/heater_icon.dart';
import 'widgets/split_unit_icon.dart';
import 'widgets/room_category_strip.dart';
import 'scope_icons.dart';
import 'widgets/luxe_backdrop.dart';
import 'widgets/scene_strip.dart';
import 'widgets/software_update_indicator.dart';
import 'alarm_screen.dart' show satelDeviceConfig;
import '../floor_order.dart';
import '../building_order.dart';
import '../room_order.dart';
import '../scene_order.dart';
import '../system_order.dart';
import '../system_category.dart';
import 'app_nav.dart';
import 'installer_nav.dart';

/// Alarm chip state for a dashboard building scope (`null` = alle partities).
/// Null when the Satel integration is disabled.
final _alarmStateProvider =
    Provider.family<SatelPartitionState?, String?>((ref, buildingId) {
  final enabled = ref.watch(satelEnabledProvider).value ?? false;
  if (!enabled) return null;
  final status = ref.watch(satelStatusProvider);
  final house = ref.watch(configProvider).value;
  final scope = house?.scopedBuildingId(buildingId);
  final configs = ref.watch(satelServiceConfigProvider).value?.partitions ??
      ref.watch(satelMainConfigProvider).value?.partitions ??
      const <SatelPartitionConfig>[];
  if (scope == null || scope.isEmpty) return status.worstState;
  final visible = satelPartitionsForBuilding(status, configs, scope);
  return satelWorstPartitionState(visible);
});

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfgAsync = ref.watch(configProvider);
    final kiosk = ref.watch(kioskModeProvider);
    return PopScope(
      canPop: !kiosk,
      child: Scaffold(
      backgroundColor: Colors.transparent,
      body: LuxeBackdrop(
        child: SafeArea(
          child: cfgAsync.when(
            loading: () => const SizedBox.shrink(),
            error: (e, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cloud_off_rounded,
                        size: 48, color: LuxeColors.inkSoft),
                    const SizedBox(height: 16),
                    Text(
                      'Kan configuratie niet laden',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Controleer de verbinding en probeer opnieuw.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: LuxeColors.inkSoft),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: LuxeColors.ink,
                      ),
                      onPressed: () => ref.invalidate(configProvider),
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(tr(context, 'Opnieuw proberen')),
                    ),
                  ],
                ),
              ),
            ),
            data: (cfg) => _DashboardBody(key: ValueKey(cfg.projectName), cfg: cfg),
          ),
        ),
      ),
      ),
    );
  }
}

class _DashboardBody extends ConsumerStatefulWidget {
  const _DashboardBody({super.key, required this.cfg});
  final HouseConfig cfg;

  @override
  ConsumerState<_DashboardBody> createState() => _DashboardBodyState();
}

class _DashboardBodyState extends ConsumerState<_DashboardBody>
    with SingleTickerProviderStateMixin {
  int _buildingIndex = 0;
  int _floorIndex = 0;
  /// Tablet/desktop: false = startscherm (geen kamers); true = verdieping open.
  bool _floorBrowsing = false;
  bool _pageSwapLock = false;
  late final AnimationController _pageFade;
  late final ScrollController _mainScroll;
  late final ScrollController _buildingScroll;
  late final ScrollController _floorScroll;
  late final ScrollController _systemScroll;
  late final ScrollController _sceneScroll;
  late final ScrollController _roomsScroll;

  @override
  void initState() {
    super.initState();
    _mainScroll = ScrollController();
    _buildingScroll = ScrollController();
    _floorScroll = ScrollController();
    _systemScroll = ScrollController();
    _sceneScroll = ScrollController();
    _roomsScroll = ScrollController();
    _pageFade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
      value: 1,
    );
  }

  @override
  void dispose() {
    _pageFade.dispose();
    _mainScroll.dispose();
    _buildingScroll.dispose();
    _floorScroll.dispose();
    _systemScroll.dispose();
    _sceneScroll.dispose();
    _roomsScroll.dispose();
    super.dispose();
  }

  void _resetIdleScrollState() {
    if (_mainScroll.hasClients) _mainScroll.jumpTo(0);
    if (_buildingScroll.hasClients) _buildingScroll.jumpTo(0);
    if (_floorScroll.hasClients) _floorScroll.jumpTo(0);
    if (_systemScroll.hasClients) _systemScroll.jumpTo(0);
    if (_sceneScroll.hasClients) _sceneScroll.jumpTo(0);
    if (_roomsScroll.hasClients) _roomsScroll.jumpTo(0);
    final leaveFloor = _floorBrowsing;
    void apply() {
      if (_buildingIndex != 0 || _floorIndex != 0 || _floorBrowsing) {
        setState(() {
          _buildingIndex = 0;
          _floorIndex = 0;
          _floorBrowsing = false;
        });
      }
      final floorQ = _routeQuery(context, 'floor');
      if (floorQ != null && floorQ.isNotEmpty) {
        context.go('/');
      }
    }

    if (leaveFloor) {
      _fadeSwap(apply);
    } else {
      apply();
    }
  }

  /// Korte fade-out, dan de nieuwe pagina, dan fade-in. Eén kind tegelijk,
  /// zodat de scrollcontrollers niet aan twee lijsten hangen.
  Future<void> _fadeSwap(VoidCallback apply) async {
    if (_pageSwapLock) return;
    _pageSwapLock = true;
    try {
      await _pageFade.animateTo(
        0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
      );
      if (!mounted) return;
      apply();
      await _pageFade.animateTo(
        1,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
      );
    } finally {
      _pageSwapLock = false;
    }
  }

  String? _routeQuery(BuildContext context, String key) {
    try {
      return GoRouterState.of(context).uri.queryParameters[key];
    } catch (_) {
      return null;
    }
  }

  List<Building> _orderedBuildings(List<String> order) {
    final list = [...widget.cfg.buildings]
      ..sort((a, b) => a.order.compareTo(b.order));
    return applyBuildingOrder(order, list);
  }

  List<Floor> _orderedFloors(List<String> order, String? buildingId) {
    final list = [...widget.cfg.floors]
      ..sort((a, b) => a.order.compareTo(b.order));
    final ordered = applyFloorOrder(order, list);
    final scope = widget.cfg.scopedBuildingId(buildingId);
    if (scope == null) return ordered;
    return [
      for (final f in ordered)
        if (widget.cfg.resolveBuildingId(f.buildingId) == scope) f,
    ];
  }

  void _selectBuilding(List<Building> buildings, int i) {
    if (i < 0 || i >= buildings.length) return;
    final id = buildings[i].id;
    final floors = _orderedFloors(ref.read(floorOrderProvider), id);
    final stayBrowsing = _floorBrowsing && floors.isNotEmpty;
    setState(() {
      _buildingIndex = i;
      _floorIndex = 0;
      _floorBrowsing = stayBrowsing;
      if (_floorScroll.hasClients) _floorScroll.jumpTo(0);
      if (_roomsScroll.hasClients) _roomsScroll.jumpTo(0);
      if (_sceneScroll.hasClients) _sceneScroll.jumpTo(0);
      if (_systemScroll.hasClients) _systemScroll.jumpTo(0);
    });
    if (stayBrowsing) {
      context.replace(
        '/?building=${Uri.encodeComponent(id)}'
        '&floor=${Uri.encodeComponent(floors.first.id)}',
      );
    } else {
      context.replace('/?building=${Uri.encodeComponent(id)}');
    }
  }

  void _openFloor(List<Floor> floors, int i, String? buildingId) {
    if (i < 0 || i >= floors.length) return;
    final entering = !_floorBrowsing;
    void apply() {
      setState(() {
        _floorIndex = i;
        _floorBrowsing = true;
        if (_roomsScroll.hasClients) _roomsScroll.jumpTo(0);
      });
      final q = <String, String>{
        if (buildingId != null && buildingId.isNotEmpty) 'building': buildingId,
        'floor': floors[i].id,
      };
      context.replace(Uri(path: '/', queryParameters: q).toString());
    }

    if (entering) {
      _fadeSwap(apply);
    } else {
      apply();
    }
  }

  void _closeFloorBrowse(String? buildingId) {
    _fadeSwap(() {
      setState(() => _floorBrowsing = false);
      if (buildingId != null && buildingId.isNotEmpty) {
        context.replace('/?building=${Uri.encodeComponent(buildingId)}');
      } else {
        context.replace('/');
      }
    });
  }

  @override
  void didUpdateWidget(covariant _DashboardBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bCount = widget.cfg.buildings.length;
    final n = widget.cfg.floors.length;
    if ((bCount > 0 && _buildingIndex >= bCount) || (n > 0 && _floorIndex >= n)) {
      setState(() {
        if (bCount > 0 && _buildingIndex >= bCount) {
          _buildingIndex = bCount - 1;
        }
        if (n > 0 && _floorIndex >= n) _floorIndex = n - 1;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(idleResetSignalProvider, (prev, next) {
      if (prev != next) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _resetIdleScrollState();
        });
      }
    });

    final cfg = widget.cfg;
    final auth = ref.watch(authProvider);
    final canEdit = canEditScenesInApp(auth, cfg);
    final buildingOrder = ref.watch(buildingOrderProvider);
    final floorOrder = ref.watch(floorOrderProvider);
    final buildings = _orderedBuildings(buildingOrder);
    final showBuildings = buildings.length >= 2;
    final buildingSafe = buildings.isEmpty
        ? 0
        : _buildingIndex.clamp(0, buildings.length - 1);
    var selectedBuildingIndex = buildingSafe;
    final routeBuildingId = _routeQuery(context, 'building');
    if (routeBuildingId != null && buildings.isNotEmpty) {
      final idx = buildings.indexWhere((b) => b.id == routeBuildingId);
      if (idx >= 0) selectedBuildingIndex = idx;
    }
    final selectedBuilding =
        showBuildings ? buildings[selectedBuildingIndex] : null;
    final buildingId = selectedBuilding?.id;
    final floors = _orderedFloors(floorOrder, buildingId);
    final safeIndex =
        floors.isEmpty ? 0 : _floorIndex.clamp(0, floors.length - 1);
    final routeFloorId = _routeQuery(context, 'floor');
    var selectedIndex = safeIndex;
    if (routeFloorId != null && floors.isNotEmpty) {
      final idx = floors.indexWhere((f) => f.id == routeFloorId);
      if (idx >= 0) selectedIndex = idx;
    }
    final selectedFloor = floors.isEmpty ? null : floors[selectedIndex];
    final isPanel = !context.isPhone;

    // Wall tablet / desktop: floor drill-down — header als systemen (hoogte + honeycomb).
    final browsing = isPanel &&
        selectedFloor != null &&
        (_floorBrowsing || routeFloorId == selectedFloor.id);
    final Widget page;
    if (browsing) {
      final floor = selectedFloor;
      page = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FloorBrowseHeader(
            buildingName: showBuildings ? selectedBuilding?.name : null,
            buildingIcon: showBuildings ? selectedBuilding?.icon : null,
            floors: floors,
            selectedIndex: selectedIndex,
            scrollController: _floorScroll,
            onBack: () => _closeFloorBrowse(buildingId),
            onSelect: (i) => _openFloor(floors, i, buildingId),
          ),
          Expanded(
            child: ListView(
              controller: _roomsScroll,
              physics: const ClampingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              children: [
                _FloorRoomsBlock(
                  floor: floor,
                  showTopBorder: false,
                  onOpenRoom: (room) => appOpen(
                        context,
                        '/floor/${floor.id}/room/${room.id}',
                      ),
                ),
                const SizedBox(height: 64),
              ],
            ),
          ),
        ],
      );
    } else if (isPanel) {
      // Tablet/Android-paneel: de drie blokken delen het scherm. Ruimtes
      // niet in de reststrook onderaan plakken.
      final homeBottom = MediaQuery.paddingOf(context).bottom + 36;
      page = LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            controller: _mainScroll,
            physics: const ClampingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Padding(
                  padding: EdgeInsets.only(bottom: homeBottom),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _header(context, cfg, auth, ref, buildingId: buildingId),
                      _scenes(
                        context,
                        cfg,
                        canEdit,
                        ref,
                        scrollController: _sceneScroll,
                        buildingId: buildingId,
                        after: 0,
                      ),
                      _Systemen(
                        cfg: cfg,
                        buildingId: buildingId,
                        scrollController: _systemScroll,
                        bottomGap: 0,
                      ),
                      if (showBuildings || floors.isNotEmpty)
                        _FloorsHomeBand(
                          buildings: showBuildings ? buildings : const [],
                          selectedBuildingIndex: selectedBuildingIndex,
                          buildingScrollController: _buildingScroll,
                          onSelectBuilding: (i) =>
                              _selectBuilding(buildings, i),
                          floors: floors,
                          scrollController: _floorScroll,
                          onSelect: (i) => _openFloor(floors, i, buildingId),
                        )
                      else
                        const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    } else {
      page = CustomScrollView(
      controller: _mainScroll,
      physics: const ClampingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        SliverToBoxAdapter(
          child: _header(context, cfg, auth, ref, buildingId: buildingId),
        ),
        SliverToBoxAdapter(
            child: _scenes(
          context,
          cfg,
          canEdit,
          ref,
          scrollController: _sceneScroll,
          buildingId: buildingId,
        )),
        SliverToBoxAdapter(
            child: _Systemen(
          cfg: cfg,
          buildingId: buildingId,
          scrollController: _systemScroll,
        )),
        if (showBuildings || floors.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _SectionTitleRow(title: context.l10n.dashRooms, bottom: 6),
          ),
          if (showBuildings)
            SliverToBoxAdapter(
              child: _BuildingTabBar(
                buildings: buildings,
                selectedIndex: selectedBuildingIndex,
                scrollController: _buildingScroll,
                onSelect: (i) => _selectBuilding(buildings, i),
              ),
            ),
          if (floors.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: _FloorTabBar(
                floors: floors,
                selectedIndex: selectedIndex,
                scrollController: _floorScroll,
                onSelect: (i) => setState(() => _floorIndex = i),
              ),
            ),
            if (selectedFloor != null)
              SliverToBoxAdapter(
                child: _FloorRoomsBlock(
                  floor: selectedFloor,
                  onOpenRoom: (room) => appOpen(
                        context,
                        '/floor/${selectedFloor.id}/room/${room.id}',
                      ),
                ),
              ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 64)),
        ],
      ],
    );
    }
    return FadeTransition(opacity: _pageFade, child: page);
  }
}

/// Sticky header bij kamer-browse. Op Android staan terug, gebouw en
/// verdiepingen op één regel. Elders blijft het gebouw boven de verdiepingen.
/// Gebouw wisselen kan alleen op het startscherm.
class _FloorBrowseHeader extends StatelessWidget {
  const _FloorBrowseHeader({
    required this.floors,
    required this.selectedIndex,
    required this.onSelect,
    required this.onBack,
    this.scrollController,
    this.buildingName,
    this.buildingIcon,
  });

  final List<Floor> floors;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onBack;
  final ScrollController? scrollController;
  final String? buildingName;
  final String? buildingIcon;

  @override
  Widget build(BuildContext context) {
    final name = buildingName?.trim();
    final showBuilding = name != null && name.isNotEmpty;
    final oneRow = showBuilding &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android;
    final top = MediaQuery.paddingOf(context).top;
    // Rijhoogte = terugknop (vierkant 56), niet de lagere scope-chips (48),
    // anders wordt de knop platgedrukt tot 56×48.
    const rowH = HeaderIconButton.size;
    final buildingBlock = showBuilding && !oneRow ? rowH + 8 : 0.0;
    // Zelfde inspringing als de gebouwchip: knopbreedte plus tussenruimte.
    const backGap = 10.0;
    const floorGap = 20.0;
    final buildingLead = HeaderIconButton.size + backGap;
    final floorsBar = _FloorTabBar(
      floors: floors,
      selectedIndex: selectedIndex,
      scrollController: scrollController,
      onSelect: onSelect,
      bottomPadding: 0,
      listPadding: EdgeInsets.fromLTRB(
        showBuilding ? 0 : 12,
        0,
        12,
        0,
      ),
    );
    // Meer lucht boven/onder de gebouw- en verdiepingknoppen.
    const innerV = 20.0;
    final inset = context.isPhone ? 12.0 : 16.0;
    return StickyHeaderSurface(
      // Lijn uit met dashboard systeemtegels (Verlichting / Klimaat).
      horizontalInset: context.hPad,
      height: top +
          StickyHeaderSurface.chromeV +
          innerV +
          buildingBlock +
          rowH +
          innerV +
          StickyHeaderSurface.chromeV,
      child: Padding(
        padding: EdgeInsets.fromLTRB(inset, innerV, inset, innerV),
        child: oneRow
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  HeaderIconButton(
                    icon: Icons.arrow_back_ios_new,
                    onTap: onBack,
                    tooltip: context.l10n.actionBack,
                  ),
                  const SizedBox(width: backGap),
                  _SelectedBuildingChip(
                    name: name,
                    iconKey: buildingIcon,
                  ),
                  const SizedBox(width: floorGap),
                  Expanded(child: floorsBar),
                ],
              )
            : Column(
                children: [
                  if (showBuilding)
                    SizedBox(
                      height: rowH,
                      child: Row(
                        children: [
                          HeaderIconButton(
                            icon: Icons.arrow_back_ios_new,
                            onTap: onBack,
                            tooltip: context.l10n.actionBack,
                          ),
                          const SizedBox(width: backGap),
                          Flexible(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _SelectedBuildingChip(
                                name: name,
                                iconKey: buildingIcon,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (showBuilding) const SizedBox(height: 8),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        if (showBuilding)
                          SizedBox(width: buildingLead)
                        else
                          HeaderIconButton(
                            icon: Icons.arrow_back_ios_new,
                            onTap: onBack,
                            tooltip: context.l10n.actionBack,
                          ),
                        Expanded(child: floorsBar),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Gebouw op de verdiepingspagina: dezelfde knop als op home, niet aantikbaar.
class _SelectedBuildingChip extends StatelessWidget {
  const _SelectedBuildingChip({required this.name, this.iconKey});

  final String name;
  final String? iconKey;

  @override
  Widget build(BuildContext context) {
    return _ScopeChip(
      label: name,
      icon: (color) => scopeBuildingGlyph(iconKey, size: 20, color: color),
      selected: true,
    );
  }
}

/// Gelijke rechthoek met ronde hoeken: icoon en naam op één regel.
const double _scopeTileW = 168;
const double _scopeTileH = 48;
const double _scopeChipRadius = 14;

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({
    required this.label,
    required this.icon,
    required this.selected,
    this.onTap,
    this.onLongPress,
  });

  final String label;
  final Widget Function(Color color) icon;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final ink = selected ? LuxeColors.ink : LuxeColors.inkSoft;
    final box = LuxeRimBox(
      width: _scopeTileW,
      height: _scopeTileH,
      radius: _scopeChipRadius,
      rimWidth: selected ? 1.5 : 1,
      rimColor: selected
          ? LuxeBorders.solid(LuxeColors.brass)
          : LuxeColors.glassRim,
      fillColor: LuxeChipChrome.tileFill(context, pressed: selected),
      shadows: selected ? LuxeShadows.soft : LuxeShadows.chip(context),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          icon(selected ? LuxeColors.brassDeep : ink),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr(context, label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: ink,
                fontSize: 14,
                height: 1.1,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null && onLongPress == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(_scopeChipRadius),
        child: box,
      ),
    );
  }
}

/// Horizontale gebouwkiezer. Zelfde chips als verdiepingen, erboven.
class _BuildingTabBar extends ConsumerWidget {
  const _BuildingTabBar({
    required this.buildings,
    required this.selectedIndex,
    required this.onSelect,
    this.scrollController,
    this.bottomPadding = 0,
  });

  final List<Building> buildings;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final ScrollController? scrollController;
  final double bottomPadding;

  void _openReorderSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BuildingReorderSheet(buildings: buildings),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const chipH = _scopeTileH;
    final pad = EdgeInsets.fromLTRB(context.hPad, 8, context.hPad, 8);
    final vPadTotal = pad.vertical;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomPadding),
      child: SizedBox(
        height: chipH + vPadTotal,
        child: ListView.separated(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          primary: false,
          clipBehavior: context.stripClip,
          physics: const ClampingScrollPhysics(),
          padding: pad,
          addRepaintBoundaries: false,
          addAutomaticKeepAlives: false,
          itemCount: buildings.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            final building = buildings[i];
            return _ScopeChip(
              label: building.name, // tr in _ScopeChip
              icon: (color) =>
                  scopeBuildingGlyph(building.icon, size: 20, color: color),
              selected: i == selectedIndex,
              onTap: () => onSelect(i),
              onLongPress: () => _openReorderSheet(context, ref),
            );
          },
        ),
      ),
    );
  }
}

class _BuildingReorderSheet extends ConsumerStatefulWidget {
  const _BuildingReorderSheet({required this.buildings});
  final List<Building> buildings;

  @override
  ConsumerState<_BuildingReorderSheet> createState() =>
      _BuildingReorderSheetState();
}

class _BuildingReorderSheetState extends ConsumerState<_BuildingReorderSheet> {
  late List<Building> _buildings;

  @override
  void initState() {
    super.initState();
    _buildings = List.of(widget.buildings);
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Container(
        color: LuxeColors.cream,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 4),
              child: Row(
                children: [
                  Icon(Icons.apartment_outlined,
                      size: 20, color: LuxeColors.brass),
                  const SizedBox(width: 10),
                  Text(
                    context.l10n.dashReorderBuildings,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 2, 22, 12),
              child: Text(
                'Sleep om de volgorde aan te passen. Verdiepingen zonder gebouw blijven bij het eerste gebouw uit de configuratie.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: LuxeColors.inkSoft),
              ),
            ),
            SizedBox(
              height: (_buildings.length * 64.0).clamp(0, 360),
              child: ReorderableListView.builder(
                itemCount: _buildings.length,
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                onReorder: (oldIndex, newIndex) {
                  if (newIndex > oldIndex) newIndex--;
                  setState(() {
                    final item = _buildings.removeAt(oldIndex);
                    _buildings.insert(newIndex, item);
                  });
                  ref.read(buildingOrderProvider.notifier).reorder(
                        _buildings.map((b) => b.id).toList(),
                      );
                },
                itemBuilder: (_, i) {
                  final building = _buildings[i];
                  return ListTile(
                    key: ValueKey(building.id),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: ReorderableDragStartListener(
                      index: i,
                      child: const Icon(Icons.drag_handle),
                    ),
                    title: Text(tr(context, building.name)),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

/// Horizontale verdieping-kiezer (tabs). Lang indrukken opent de volgorde-popup.
class _FloorTabBar extends ConsumerWidget {
  const _FloorTabBar({
    required this.floors,
    required this.selectedIndex,
    required this.onSelect,
    this.scrollController,
    this.bottomPadding = 14,
    this.listPadding,
  });

  final List<Floor> floors;
  /// Use `-1` when no floor should appear selected (tablet home).
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final ScrollController? scrollController;
  final double bottomPadding;
  final EdgeInsetsGeometry? listPadding;

  void _openReorderSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FloorReorderSheet(floors: floors, ref: ref),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const chipH = _scopeTileH;
    final pad = listPadding ??
        EdgeInsets.fromLTRB(context.hPad, 8, context.hPad, 8);
    final vPadTotal = pad is EdgeInsets ? pad.vertical : 16.0;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomPadding),
      child: SizedBox(
        height: chipH + vPadTotal,
        child: ListView.separated(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          primary: false,
          clipBehavior: context.stripClip,
          physics: const ClampingScrollPhysics(),
          padding: pad,
          addRepaintBoundaries: false,
          addAutomaticKeepAlives: false,
          itemCount: floors.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            final floor = floors[i];
            return _ScopeChip(
              label: floor.name,
              icon: (color) => scopeFloorGlyph(
                floor.icon,
                size: 20,
                color: color,
              ),
              selected: i == selectedIndex,
              onTap: () => onSelect(i),
              onLongPress: () => _openReorderSheet(context, ref),
            );
          },
        ),
      ),
    );
  }
}

/// Tablet startscherm: gebouw boven verdiepingen, verticaal gecentreerd.
class _FloorsHomeBand extends StatelessWidget {
  const _FloorsHomeBand({
    required this.floors,
    required this.onSelect,
    this.scrollController,
    this.buildings = const [],
    this.selectedBuildingIndex = 0,
    this.onSelectBuilding,
    this.buildingScrollController,
  });

  final List<Floor> floors;
  final ValueChanged<int> onSelect;
  final ScrollController? scrollController;
  final List<Building> buildings;
  final int selectedBuildingIndex;
  final ValueChanged<int>? onSelectBuilding;
  final ScrollController? buildingScrollController;

  @override
  Widget build(BuildContext context) {
    final showBuildings = buildings.length >= 2 && onSelectBuilding != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitleRow(title: context.l10n.dashRooms, bottom: 6),
        if (showBuildings)
          _BuildingTabBar(
            buildings: buildings,
            selectedIndex: selectedBuildingIndex,
            scrollController: buildingScrollController,
            onSelect: onSelectBuilding!,
            bottomPadding: 8,
          ),
        if (floors.isNotEmpty)
          _FloorTabBar(
            floors: floors,
            selectedIndex: -1,
            scrollController: scrollController,
            onSelect: onSelect,
            bottomPadding: 0,
          )
        else
          const SizedBox(height: _scopeTileH + 16),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
//  Verdieping volgorde-popup
// ---------------------------------------------------------------------------

class _FloorReorderSheet extends ConsumerStatefulWidget {
  const _FloorReorderSheet({required this.floors, required this.ref});
  final List<Floor> floors;
  final WidgetRef ref;

  @override
  ConsumerState<_FloorReorderSheet> createState() => _FloorReorderSheetState();
}

class _FloorReorderSheetState extends ConsumerState<_FloorReorderSheet> {
  late List<Floor> _floors;

  @override
  void initState() {
    super.initState();
    _floors = List.of(widget.floors);
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      child: Container(
        color: LuxeColors.cream,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _handle(),
            Padding(
              padding: EdgeInsets.fromLTRB(22, 10, 22, 4),
              child: Row(
                children: [
                  Icon(Icons.layers_outlined,
                      size: 20, color: LuxeColors.brass),
                  SizedBox(width: 10),
                  Text(context.l10n.dashReorderFloors,
                      style: Theme.of(context).textTheme.titleLarge),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 2, 22, 12),
              child: Text(
                'Sleep om de volgorde aan te passen.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: LuxeColors.inkSoft),
              ),
            ),
            SizedBox(
              height: (_floors.length * 64.0).clamp(0, 360),
              child: ReorderableListView.builder(
                itemCount: _floors.length,
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                onReorder: (oldIndex, newIndex) {
                  if (newIndex > oldIndex) newIndex--;
                  setState(() {
                    final item = _floors.removeAt(oldIndex);
                    _floors.insert(newIndex, item);
                  });
                  final visible = _floors.map((f) => f.id).toList();
                  ref.read(floorOrderProvider.notifier).reorder(
                        mergeVisibleOrder(
                          ref.read(floorOrderProvider),
                          visible,
                        ),
                      );
                },
                itemBuilder: (_, i) {
                  final floor = _floors[i];
                  return ListTile(
                    key: ValueKey(floor.id),
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 8),
                    leading: ReorderableDragStartListener(
                      index: i,
                      child: Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.drag_handle_rounded,
                            color: LuxeColors.inkSoft),
                      ),
                    ),
                    title: Row(
                      children: [
                        scopeFloorGlyph(
                          floor.icon,
                          size: 20,
                          color: LuxeColors.ink,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            tr(context, floor.name),
                            style: TextStyle(
                              fontWeight: FontWeight.w500,
                              color: LuxeColors.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    subtitle: Text(
                        '${floor.rooms.length} kamer${floor.rooms.length == 1 ? '' : 's'}',
                        style: TextStyle(
                            fontSize: 12, color: LuxeColors.inkSoft)),
                  );
                },
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: LuxeColors.ink,
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.l10n.actionDone),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _handle() => _sheetHandle();
}

// ---------------------------------------------------------------------------
//  Scene reorder sheet
// ---------------------------------------------------------------------------

class _SceneReorderSheet extends StatefulWidget {
  const _SceneReorderSheet({
    required this.scenes,
    required this.onReordered,
  });
  final List<Scene> scenes;
  final ValueChanged<List<String>> onReordered;

  @override
  State<_SceneReorderSheet> createState() => _SceneReorderSheetState();
}

class _SceneReorderSheetState extends State<_SceneReorderSheet> {
  late List<Scene> _scenes;

  @override
  void initState() {
    super.initState();
    _scenes = List.of(widget.scenes);
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      child: Container(
        color: LuxeColors.cream,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _sheetHandle(),
            Padding(
              padding: EdgeInsets.fromLTRB(22, 10, 22, 4),
              child: Row(
                children: [
                  Icon(Icons.sort_rounded,
                      size: 28, color: LuxeColors.brass),
                  SizedBox(width: 10),
                  Text(context.l10n.dashReorderScenes,
                      style: Theme.of(context).textTheme.titleLarge),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 2, 22, 12),
              child: Text(
                'Sleep om de volgorde aan te passen.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: LuxeColors.inkSoft),
              ),
            ),
            SizedBox(
              height: (_scenes.length * 60.0).clamp(0.0, 380.0),
              child: ReorderableListView.builder(
                itemCount: _scenes.length,
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                onReorder: (oldIndex, newIndex) {
                  if (newIndex > oldIndex) newIndex--;
                  setState(() {
                    final item = _scenes.removeAt(oldIndex);
                    _scenes.insert(newIndex, item);
                  });
                  widget.onReordered(_scenes.map((s) => s.id).toList());
                },
                itemBuilder: (_, i) {
                  final scene = _scenes[i];
                  return ListTile(
                    key: ValueKey(scene.id),
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 8),
                    leading: ReorderableDragStartListener(
                      index: i,
                      child: Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(
                          Icons.drag_handle_rounded,
                          size: 34,
                          color: LuxeColors.inkSoft,
                        ),
                      ),
                    ),
                    title: Text(tr(context, scene.name),
                        style: TextStyle(
                            fontWeight: FontWeight.w500,
                            color: LuxeColors.ink)),
                  );
                },
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: LuxeColors.ink,
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.l10n.actionDone),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared drag-handle pip for bottom sheets.
Widget _sheetHandle() => Center(
      child: Padding(
        padding: EdgeInsets.only(top: 12, bottom: 4),
        child: Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: LuxeColors.ink.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );

class _FloorRoomsBlock extends ConsumerWidget {
  const _FloorRoomsBlock({
    required this.floor,
    required this.onOpenRoom,
    this.showTopBorder = true,
  });

  final Floor floor;
  final void Function(Room room) onOpenRoom;
  final bool showTopBorder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (floor.rooms.isEmpty) return const SizedBox.shrink();

    final orderMap = ref.watch(roomOrderProvider);
    final rooms = applyRoomOrder(orderMap, floor);
    final inlineReorder = !kIsWeb && !context.isPhone;

    Widget roomRow(int i) {
      final room = rooms[i];
      final row = _RoomDashboardRow(
        floor: floor,
        room: room,
        index: i,
        showDivider: false,
        inlineReorder: inlineReorder,
        onOpenRoom: () => onOpenRoom(room),
      );
      if (kIsWeb) return KeyedSubtree(key: ValueKey(room.id), child: row);
      return RepaintBoundary(key: ValueKey(room.id), child: row);
    }

    return Padding(
      padding: EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (inlineReorder)
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              proxyDecorator: (child, index, animation) => Material(
                color: Colors.transparent,
                elevation: 0,
                child: child,
              ),
              onReorder: (oldIndex, newIndex) {
                if (newIndex > oldIndex) newIndex--;
                final reordered = List.of(rooms);
                final item = reordered.removeAt(oldIndex);
                reordered.insert(newIndex, item);
                ref
                    .read(roomOrderProvider.notifier)
                    .reorder(floor.id, reordered.map((r) => r.id).toList());
              },
              itemCount: rooms.length,
              itemBuilder: (context, i) => roomRow(i),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (var i = 0; i < rooms.length; i++) roomRow(i)],
            ),
        ],
      ),
    );
  }
}

class _RoomReorderSheet extends ConsumerStatefulWidget {
  const _RoomReorderSheet({required this.floor});
  final Floor floor;

  @override
  ConsumerState<_RoomReorderSheet> createState() => _RoomReorderSheetState();
}

class _RoomReorderSheetState extends ConsumerState<_RoomReorderSheet> {
  late List<Room> _rooms;

  @override
  void initState() {
    super.initState();
    _rooms = applyRoomOrder(ref.read(roomOrderProvider), widget.floor);
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      child: Container(
        color: LuxeColors.cream,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _sheetHandle(),
            Padding(
              padding: EdgeInsets.fromLTRB(22, 10, 22, 4),
              child: Row(
                children: [
                  Icon(Icons.drag_indicator_rounded,
                      size: 20, color: LuxeColors.brass),
                  SizedBox(width: 10),
                  Text(context.l10n.dashReorderRooms,
                      style: Theme.of(context).textTheme.titleLarge),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 2, 22, 12),
              child: Text(
                'Sleep om de volgorde aan te passen.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: LuxeColors.inkSoft),
              ),
            ),
            SizedBox(
              height: (_rooms.length * 60.0).clamp(0.0, 380.0),
              child: ReorderableListView.builder(
                itemCount: _rooms.length,
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                onReorder: (oldIndex, newIndex) {
                  if (newIndex > oldIndex) newIndex--;
                  setState(() {
                    final item = _rooms.removeAt(oldIndex);
                    _rooms.insert(newIndex, item);
                  });
                  ref.read(roomOrderProvider.notifier).reorder(
                        widget.floor.id,
                        _rooms.map((r) => r.id).toList(),
                      );
                },
                itemBuilder: (_, i) {
                  final room = _rooms[i];
                  return ListTile(
                    key: ValueKey(room.id),
                    contentPadding: EdgeInsets.symmetric(horizontal: 8),
                    leading: ReorderableDragStartListener(
                      index: i,
                      child: Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.drag_handle_rounded,
                            color: LuxeColors.inkSoft),
                      ),
                    ),
                    title: Text(tr(context, room.name),
                        style: TextStyle(
                            fontWeight: FontWeight.w500,
                            color: LuxeColors.ink)),
                  );
                },
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: LuxeColors.ink,
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.l10n.actionDone),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoomDashboardRow extends ConsumerWidget {
  const _RoomDashboardRow({
    super.key,
    required this.floor,
    required this.room,
    required this.index,
    required this.showDivider,
    required this.onOpenRoom,
    this.inlineReorder = true,
  });

  final Floor floor;
  final Room room;
  final int index;
  final bool showDivider;
  final VoidCallback onOpenRoom;
  final bool inlineReorder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final segments = roomControlSegments(room.devices);
    final hp = context.hPad;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // â”€â”€ Room header row â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
        // Only the name text + chevron are tappable for room navigation.
        // Activity badges have their own tap targets for system sheets.
        Padding(
          padding: EdgeInsets.fromLTRB(hp, 16, hp, segments.isEmpty ? 16 : 10),
          child: SizedBox(
            height: _RoomActivityBadges.slotFor(context),
            child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Pas na vasthouden. Een slide over het icoon moet blijven scrollen.
              Builder(builder: (context) {
                Widget handle = MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(2, 6, 12, 6),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      size: _RoomActivityBadges.glyphFor(context),
                      color: LuxeColors.inkSoft.withValues(alpha: 0.75),
                    ),
                  ),
                );
                if (inlineReorder) {
                  return ReorderableDelayedDragStartListener(
                    index: index,
                    child: handle,
                  );
                }
                return GestureDetector(
                  onLongPress: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => _RoomReorderSheet(floor: floor),
                  ),
                  child: handle,
                );
              }),
              // Name + chevron together form the tap target for room navigation.
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onOpenRoom,
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          tr(context, room.name).toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                color: LuxeColors.ink,
                                fontSize: context.isPhone ? 15 : 16,
                                height: 1.2,
                                letterSpacing: context.isPhone ? 1.0 : 1.15,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: context.isPhone ? 20 : 22,
                        color: LuxeColors.inkSoft.withValues(alpha: 0.55),
                      ),
                    ],
                  ),
                ),
              ),
              RepaintBoundary(
                child: _RoomActivityBadges(floor: floor, room: room),
              ),
            ],
          ),
          ),
        ),
        // â”€â”€ Category chips (edge-to-edge, scrollable) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
        if (segments.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: RoomCategoryStrip(
              floorId: floor.id,
              roomId: room.id,
              segments: segments,
            ),
          )
        else if (room.devices.isEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(hp, 0, hp, 14),
            child: Text(
              context.l10n.dashNoDevices,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: LuxeColors.inkSoft),
            ),
          ),
        // â”€â”€ Row divider â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
        if (showDivider)
          Divider(
            height: 1,
            thickness: 0.5,
            indent: context.hPad +
                14 +
                _RoomActivityBadges.glyphFor(context),
            color: LuxeColors.line.withValues(alpha: 0.25),
          ),
      ],
    );
  }
}

String _timeGreeting(AppLocalizations l10n, [DateTime? at]) =>
    timeGreeting(l10n, at);

DateTime _nextGreetingBoundary(DateTime now) {
  const hours = [5, 12, 18, 23];
  for (final h in hours) {
    final candidate = DateTime(now.year, now.month, now.day, h);
    if (candidate.isAfter(now)) return candidate;
  }
  return DateTime(now.year, now.month, now.day + 1, 5);
}

class _TimeGreetingText extends StatefulWidget {
  const _TimeGreetingText();

  @override
  State<_TimeGreetingText> createState() => _TimeGreetingTextState();
}

class _TimeGreetingTextState extends State<_TimeGreetingText>
    with WidgetsBindingObserver {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(() {});
      _schedule();
    }
  }

  void _schedule() {
    _timer?.cancel();
    final now = DateTime.now();
    final next = _nextGreetingBoundary(now);
    _timer = Timer(next.difference(now) + const Duration(milliseconds: 80), () {
      if (!mounted) return;
      setState(() {});
      _schedule();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      _timeGreeting(context.l10n).toUpperCase(),
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontSize: context.isPhone ? 16 : 15,
          ),
    );
  }
}

/// Langzaam oplichtend “Demo”-label in de demosessie.
class _DemoGlowLabel extends StatefulWidget {
  const _DemoGlowLabel();

  @override
  State<_DemoGlowLabel> createState() => _DemoGlowLabelState();
}

class _DemoGlowLabelState extends State<_DemoGlowLabel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glow;

  @override
  void initState() {
    super.initState();
    _glow = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.bodyMedium;
    return AnimatedBuilder(
      animation: _glow,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_glow.value);
        final color = Color.lerp(
          LuxeColors.inkFaint,
          LuxeColors.brass,
          t,
        )!;
        return Text(
          'Demo',
          style: base?.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2,
          ),
        );
      },
    );
  }
}

Widget _header(
  BuildContext context,
  HouseConfig cfg,
  AuthState auth,
  WidgetRef ref, {
  String? buildingId,
}) {
  final hp = context.hPad;
  final phone = context.isPhone;
  return Padding(
    padding: EdgeInsets.fromLTRB(hp, phone ? 28 : 40, hp, 24),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _TimeGreetingText(),
              const SizedBox(height: 10),
              Text(
                cfg.projectName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.displayLarge?.copyWith(
                      fontSize: context.displayLargeFontSize,
                    ),
              ),
              if (isDemoToken(auth.token)) ...[
                const SizedBox(height: 6),
                const _DemoGlowLabel(),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        RepaintBoundary(
          child: _HouseActivityHeaderButtons(cfg: cfg, buildingId: buildingId),
        ),
        const SoftwareUpdateIndicator(),
        // On narrow phones collapse installer icon into a single menu
        if (auth.isInstaller) ...[
          _GlassIconButton(
            icon: Icons.construction_outlined,
            tooltip: tr(context, 'Technische configuratie'),
            onTap: () => openTechnischeConfiguratie(context, auth),
          ),
          SizedBox(width: phone ? 8 : 10),
        ],
        _GlassIconButton(
          icon: Icons.settings_outlined,
          onTap: () => appOpen(context, '/settings'),
        ),
        SizedBox(width: phone ? 8 : 10),
        _GlassIconButton(
          icon: Icons.logout_outlined,
          onTap: () async {
            if (wallTabletDeviceSettingsApply) {
              final ok = await maybeConfirm(
                context,
                ConfirmPrompt(
                  title: context.l10n.dashSignOutConfirm,
                  message: context.l10n.dashSignOutMessage,
                ),
              );
              if (!ok) return;
            }
            await ref.read(authProvider.notifier).logout();
            if (context.mounted) context.go('/login');
          },
        ),
      ],
    ),
  );
}

/// Kopregel boven Scenes, Systemen en Ruimtes. Vaste hoogte (die van het
/// icoon rechts), ook zonder icoon: anders verspringt de titel per gebouw.
class _SectionTitleRow extends StatelessWidget {
  const _SectionTitleRow({
    required this.title,
    this.trailingIcon,
    this.onTrailingTap,
    this.bottom = 14,
  });

  final String title;
  final IconData? trailingIcon;
  final VoidCallback? onTrailingTap;
  final double bottom;

  static double iconSize(BuildContext context) => context.isPhone ? 26 : 32;

  @override
  Widget build(BuildContext context) {
    final hp = context.hPad;
    final size = iconSize(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(hp, 0, hp, bottom),
      child: SizedBox(
        height: size,
        child: Row(
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontSize: context.isPhone ? 16 : 15,
                  ),
            ),
            const Spacer(),
            if (trailingIcon != null)
              GestureDetector(
                onTap: onTrailingTap,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Icon(
                    trailingIcon,
                    size: size,
                    color: LuxeColors.inkSoft.withValues(alpha: 0.85),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Lege strook met dezelfde hoogte als de echte, zodat een gebouw zonder
/// scenes of systemen de rest van het scherm niet laat opschuiven.
class _EmptyStripNote extends StatelessWidget {
  const _EmptyStripNote({required this.height, required this.text});
  final double height;
  final String text;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: context.hPad),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: LuxeColors.inkSoft,
                ),
          ),
        ),
      ),
    );
  }
}

Widget _scenes(
  BuildContext context,
  HouseConfig cfg,
  bool canEdit,
  WidgetRef ref, {
  ScrollController? scrollController,
  String? buildingId,
  double after = 24,
}) {
  final scenes = cfg.scenesIn(buildingId);
  // Meerdere gebouwen: blok altijd even hoog, ook zonder scenes.
  final keepHeight = cfg.scopedBuildingId(buildingId) != null;
  if (scenes.isEmpty && !canEdit && !keepHeight) {
    return const SizedBox.shrink();
  }
  final order = ref.watch(sceneOrderProvider);
  final ordered = applySceneOrder(order, scenes);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _SectionTitleRow(
        title: context.l10n.dashScenes,
        trailingIcon: scenes.length > 1 ? Icons.sort_rounded : null,
        onTrailingTap: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.transparent,
          builder: (_) => _SceneReorderSheet(
            scenes: ordered,
            onReordered: (ids) =>
                ref.read(sceneOrderProvider.notifier).reorder(
                      mergeVisibleOrder(
                        ref.read(sceneOrderProvider),
                        ids,
                      ),
                    ),
          ),
        ),
      ),
      if (scenes.isEmpty && !canEdit)
        _EmptyStripNote(
          height: SceneStrip.stripHeight,
          text: context.l10n.dashNoScenesInBuilding,
        )
      else
        SceneStrip(
          scenes: ordered,
          canEdit: canEdit,
          scrollController: scrollController,
          buildingId: buildingId,
          onEdited: (_) => ref.invalidate(configProvider),
        ),
      SizedBox(height: after),
    ],
  );
}

// ---------------------------------------------------------------------------
//  _Systemen widget
// ---------------------------------------------------------------------------

class _Systemen extends ConsumerWidget {
  const _Systemen({
    required this.cfg,
    this.scrollController,
    this.buildingId,
    this.bottomGap = 44,
  });
  final HouseConfig cfg;
  final ScrollController? scrollController;
  final String? buildingId;
  /// Vaste ruimte onder de chips. 0 als de pagina de secties zelf verdeelt.
  final double bottomGap;

  String _chipKey(_SystemChipData c) {
    final id = cfg.scopedBuildingId(buildingId);
    if (id == null) return c.name;
    return '$id::${c.name}';
  }

  /// Oude volgorde (alleen de naam) blijft gelden tot dit gebouw zelf gerangschikt is.
  String _lookupKey(_SystemChipData c, List<String> order) {
    final id = cfg.scopedBuildingId(buildingId);
    if (id == null) return c.name;
    if (order.any((k) => k.startsWith('$id::'))) return _chipKey(c);
    return c.name;
  }

  void _openManageSheet(
    BuildContext context,
    WidgetRef ref,
    List<_SystemChipData> allChips,
    Set<String> hidden,
    String Function(_SystemChipData) keyOf,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SystemManageSheet(
        allChips: allChips,
        hidden: hidden,
        ref: ref,
        keyOf: keyOf,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userDevFavsAsync = ref.watch(userFavoriteDevicesProvider);
    final shortcutsAsync = ref.watch(userFavoriteShortcutsProvider);
    final shortcuts = shortcutsAsync.value ?? const <FavoriteShortcut>[];

    // Verzamel alle devices over alle verdiepingen/kamers.
    final allDevices = cfg.allDevices;
    final allCameras = cfg.camerasOverview;

    // Bouw lijst van zichtbare systemen (alleen als er devices zijn).
    final chips = <_SystemChipData>[];

    // Favorieten blijft een systeemtegel, ook als er nog niets gekozen is.
    final seenFavIds = <String>{};
    final favDevices = <Device>[];
    for (final d in [...allDevices, ...allCameras, ...cfg.intercoms]) {
      if (!cfg.deviceInBuilding(d, buildingId)) continue;
      if (effectiveDeviceFav(userDevFavsAsync, d)) {
        if (seenFavIds.add(d.id)) favDevices.add(d);
      }
    }
    final scope = cfg.scopedBuildingId(buildingId);
    final validShortcuts = <FavoriteShortcut>[];
    for (final s in shortcuts) {
      Floor? fl;
      for (final f in cfg.floors) {
        if (f.id == s.floorId) { fl = f; break; }
      }
      if (fl == null) continue;
      if (scope != null && cfg.resolveBuildingId(fl.buildingId) != scope) {
        continue;
      }
      Room? rm;
      for (final r in fl.rooms) {
        if (r.id == s.roomId) { rm = r; break; }
      }
      if (rm == null) continue;
      if (!s.isRoomOnly &&
          !RoomControlCategory.isNavigableSlug(s.categorySlug!)) {
        continue;
      }
      validShortcuts.add(s);
    }
    // Altijd tonen, ook leeg, zodat apparaten hier gekozen kunnen worden.
    // Verbergen kan in Systemen beheren, net als bij de andere tegels.
    chips.add(_SystemChipData(
      name: 'Favorieten',
      icon: Icons.star_rounded,
      accent: LuxeColors.brass,
      devices: favDevices,
      shortcuts: validShortcuts,
    ));

    // Overige systemen (vaste tegels + extra tegels uit de configuratie).
    final satelEnabledEarly = ref.watch(satelEnabledProvider).value ?? false;
    final satelMeldingenZones = satelEnabledEarly
        ? ref.watch(satelStatusProvider).zonesForMeldingen()
        : const <SatelZone>[];
    for (final sys in allHouseSystems(cfg)) {
      final devices = devicesForHouseSystem(cfg, sys, buildingId: buildingId);
      // Meldingen ook tonen als er alleen Satel-zones op Meldingen staan.
      final satelOnlyMeldingen =
          sys.slug == 'meldingen' && satelMeldingenZones.isNotEmpty;
      if (devices.isEmpty && !satelOnlyMeldingen) continue;
      chips.add(_SystemChipData(
        slug: sys.slug,
        name: sys.name,
        icon: sys.icon,
        devices: devices,
      ));
    }

    // Alarmtegel: Satel of KNX-alarm. Zonder tegel is er geen in- of uitschakelen.
    // Satel: per gebouw alleen partities die aan dat gebouw hangen.
    final satelEnabled = satelEnabledEarly;
    final knxAlarmOn = cfg.knxAlarmEnabled ||
        ref.watch(knxAlarmStatusProvider.select((s) => s.enabled));
    final satelParts = ref.watch(satelServiceConfigProvider).value?.partitions ??
        ref.watch(satelMainConfigProvider).value?.partitions ??
        const <SatelPartitionConfig>[];
    final satelChipHere = !satelEnabled ||
        satelAlarmChipVisibleInBuilding(satelParts, scope);
    if ((satelEnabled && satelChipHere) || knxAlarmOn) {
      chips.add(_SystemChipData(
        name: 'Alarm',
        icon: Icons.security_outlined,
        devices: const [],
        alarmState: ref.watch(_alarmStateProvider(buildingId)),
      ));
    }

    final energy = ref.watch(energyStateProvider);
    if (cfg.energyEnabled) {
      chips.add(_SystemChipData(
        name: 'Energie',
        icon: Icons.electric_bolt_outlined,
        devices: const [],
        detail: energyChipLabel(context, energy),
      ));
    }

    final customLogs = ref.watch(logsListProvider).maybeWhen(
          data: (logs) =>
              logs.where((l) => l.kind == 'custom').toList(growable: false),
          orElse: () => const <LogInfo>[],
        );
    if (customLogs.isNotEmpty) {
      chips.add(_SystemChipData(
        name: 'Grafieken',
        icon: Icons.show_chart_outlined,
        devices: const [],
      ));
    }

    // Meerdere gebouwen: blok altijd even hoog, ook zonder systemen.
    final keepHeight = cfg.scopedBuildingId(buildingId) != null;
    if (chips.isEmpty && !keepHeight) return const SizedBox.shrink();

    // Pas volgorde en zichtbaarheid toe.
    final sysOrder = ref.watch(systemOrderProvider);
    final sysHidden = ref.watch(systemHiddenProvider);
    final allOrderedChips =
        applySystemOrder(sysOrder, chips, (c) => _lookupKey(c, sysOrder));
    final orderedChips =
        allOrderedChips.where((c) => !sysHidden.contains(c.name)).toList();

    const double vPad = 10;
    const double chipH = 118;

    return Padding(
      // Bottom gap (chip vPad + this) matches the gap between the scene
      // buttons and the "Systemen" line above (~54px) for a consistent rhythm.
      padding: EdgeInsets.fromLTRB(0, bottomGap == 0 ? 0 : 16, 0, bottomGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitleRow(
            title: context.l10n.dashSystems,
            bottom: 16,
            trailingIcon: chips.isEmpty ? null : Icons.tune_rounded,
            onTrailingTap: () => _openManageSheet(
              context,
              ref,
              allOrderedChips,
              sysHidden,
              _chipKey,
            ),
          ),
          if (chips.isEmpty)
            _EmptyStripNote(
              height: chipH + vPad * 2,
              text: context.l10n.dashNoSystemsInBuilding,
            )
          else
          SizedBox(
            height: chipH + vPad * 2,
            child: (!kIsWeb && !context.isPhone)
                ? ReorderableListView.builder(
              scrollController: scrollController,
              scrollDirection: Axis.horizontal,
              primary: false,
              buildDefaultDragHandles: false,
              clipBehavior: Clip.none,
              padding: EdgeInsets.fromLTRB(
                  context.hPad, vPad, context.hPad, vPad),
              proxyDecorator: (child, _, animation) => ScaleTransition(
                scale: animation.drive(
                  Tween(begin: 1.0, end: 1.06).chain(
                    CurveTween(curve: Curves.easeOutCubic),
                  ),
                ),
                child: Material(color: Colors.transparent, child: child),
              ),
              onReorder: (oldIndex, newIndex) {
                if (newIndex > oldIndex) newIndex--;
                final reordered = List.of(orderedChips);
                final item = reordered.removeAt(oldIndex);
                reordered.insert(newIndex, item);
                ref.read(systemOrderProvider.notifier).reorder(
                      mergeVisibleOrder(
                        ref.read(systemOrderProvider),
                        reordered.map(_chipKey).toList(),
                      ),
                    );
              },
              itemCount: orderedChips.length,
              itemBuilder: (ctx, i) {
                final chip = orderedChips[i];
                return ReorderableDelayedDragStartListener(
                  key: ValueKey(chip.name),
                  index: i,
                  child: Padding(
                    padding: EdgeInsets.only(
                        right: i < orderedChips.length - 1 ? 14 : 0),
                    child: RepaintBoundary(
                      child: _SystemChip(
                        data: chip,
                        cfg: cfg,
                        buildingId: buildingId,
                      ),
                    ),
                  ),
                );
              },
            )
                : ListView.separated(
                    controller: scrollController,
                    scrollDirection: Axis.horizontal,
                    primary: false,
                    clipBehavior: context.stripClip,
                    physics: const ClampingScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                        context.hPad, vPad, context.hPad, vPad),
                    addRepaintBoundaries: false,
                    addAutomaticKeepAlives: false,
                    itemCount: orderedChips.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (ctx, i) {
                      final chip = orderedChips[i];
                      return _SystemChip(
                        data: chip,
                        cfg: cfg,
                        buildingId: buildingId,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  Systemen beheer-popup (volgorde + aan/uit)
// ---------------------------------------------------------------------------

class _SystemManageSheet extends ConsumerStatefulWidget {
  const _SystemManageSheet({
    required this.allChips,
    required this.hidden,
    required this.ref,
    required this.keyOf,
  });
  final List<_SystemChipData> allChips;
  final Set<String> hidden;
  final WidgetRef ref;
  final String Function(_SystemChipData) keyOf;

  @override
  ConsumerState<_SystemManageSheet> createState() => _SystemManageSheetState();
}

class _SystemManageSheetState extends ConsumerState<_SystemManageSheet> {
  late List<_SystemChipData> _chips;
  late Set<String> _hidden;

  @override
  void initState() {
    super.initState();
    _chips = List.of(widget.allChips);
    _hidden = Set.of(widget.hidden);
  }

  void _save() {
    ref.read(systemOrderProvider.notifier).reorder(
          mergeVisibleOrder(
            ref.read(systemOrderProvider),
            _chips.map(widget.keyOf).toList(),
          ),
        );
    ref.read(systemHiddenProvider.notifier).setHidden(_hidden);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Container(
        color: LuxeColors.cream,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _handle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 4),
              child: Row(
                children: [
                  _ManageGlyph(
                    icon: Icons.tune_rounded,
                    color: LuxeColors.brass,
                    size: 28,
                    ring: light,
                  ),
                  const SizedBox(width: 10),
                  Text(context.l10n.dashManageSystems,
                      style: Theme.of(context).textTheme.titleLarge),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 2, 22, 12),
              child: Text(
                context.l10n.dashManageSystemsHint,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: LuxeColors.inkSoft),
              ),
            ),
            SizedBox(
              height: (_chips.length * 64.0).clamp(0.0, 420.0),
              child: ReorderableListView.builder(
                itemCount: _chips.length,
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                onReorder: (oldIndex, newIndex) {
                  if (newIndex > oldIndex) newIndex--;
                  setState(() {
                    final item = _chips.removeAt(oldIndex);
                    _chips.insert(newIndex, item);
                  });
                },
                itemBuilder: (_, i) {
                  final chip = _chips[i];
                  final visible = !_hidden.contains(chip.name);
                  return ListTile(
                    key: ValueKey(chip.name),
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 8),
                    leading: ReorderableDragStartListener(
                      index: i,
                      child: Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(
                          Icons.drag_handle_rounded,
                          size: 34,
                          color: LuxeColors.inkSoft,
                        ),
                      ),
                    ),
                    title: Row(
                      children: [
                        _ManageSystemIcon(
                          icon: chip.icon,
                          accent: chip.accent ?? LuxeColors.brass,
                          visible: visible,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            displaySystemName(
                              context,
                              chip.name,
                              slug: chip.slug,
                            ),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w500,
                              color: visible
                                  ? LuxeColors.ink
                                  : LuxeColors.inkSoft
                                      .withValues(alpha: 0.45),
                            ),
                          ),
                        ),
                      ],
                    ),
                    trailing: Switch.adaptive(
                      value: visible,
                      // Dark: cream thumb on brass track — brass-on-brass
                      // only showed a gold oval when on.
                      activeThumbColor: LuxeColors.surface,
                      activeTrackColor: LuxeColors.brass,
                      inactiveThumbColor: light
                          ? LuxeColors.surface
                          : LuxeColors.inkSoft,
                      inactiveTrackColor: light
                          ? LuxeColors.inkSoft.withValues(alpha: 0.28)
                          : LuxeColors.surfaceDim,
                      trackOutlineColor: WidgetStatePropertyAll(
                        light
                            ? LuxeColors.inkSoft
                            : LuxeColors.inkSoft.withValues(alpha: 0.45),
                      ),
                      trackOutlineWidth:
                          const WidgetStatePropertyAll(1),
                      onChanged: (on) {
                        setState(() {
                          if (on) {
                            _hidden.remove(chip.name);
                          } else {
                            _hidden.add(chip.name);
                          }
                        });
                      },
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: LuxeColors.ink,
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                ),
                onPressed: _save,
                child: Text(context.l10n.actionSave),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _handle() => _sheetHandle();
}

/// Brass glyph on the stone sheet. Light mode gets a 1px anthracite ring
/// so the gold edge stays readable.
class _ManageGlyph extends StatelessWidget {
  const _ManageGlyph({
    required this.icon,
    required this.color,
    this.size = 26,
    this.ring = false,
  });

  final IconData icon;
  final Color color;
  final double size;
  final bool ring;

  @override
  Widget build(BuildContext context) {
    final glyph = iconWidgetForData(icon, size: size, color: color) ??
        Icon(icon, size: size, color: color);
    if (!ring) return glyph;
    return Container(
      width: size + 10,
      height: size + 10,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: LuxeColors.inkSoft, width: 1),
      ),
      child: glyph,
    );
  }
}

/// Same rounded-square well as dashboard system chips ([LuxeAccentIconWell]).
class _ManageSystemIcon extends StatelessWidget {
  const _ManageSystemIcon({
    required this.icon,
    required this.accent,
    required this.visible,
  });

  final IconData icon;
  final Color accent;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final color = visible
        ? accent
        : accent.withValues(alpha: 0.38);
    const box = 36.0;
    const radius = 10.0;
    const glyph = 18.0;
    return LuxeAccentIconWell(
      size: box,
      radius: radius,
      accent: color,
      fillAlpha: visible ? 0.22 : 0.10,
      child: iconWidgetForData(icon, size: glyph, color: color) ??
          Icon(icon, size: glyph, color: color),
    );
  }
}

class _SystemChipData {
  const _SystemChipData({
    required this.name,
    required this.icon,
    required this.devices,
    this.slug,
    this.accent,
    this.shortcuts = const [],
    this.alarmState,
    this.detail,
  });
  final String name;
  final IconData icon;
  final List<Device> devices;
  /// Built-in or custom house system slug. Null for Favorieten / Grafieken / Alarm.
  final String? slug;
  final Color? accent;
  final List<FavoriteShortcut> shortcuts;
  /// Pre-computed alarm state (only used for the Alarm chip).
  final SatelPartitionState? alarmState;
  /// Optional second line (Energie).
  final String? detail;
}

class _SystemChip extends ConsumerStatefulWidget {
  const _SystemChip({
    required this.data,
    required this.cfg,
    this.buildingId,
  });
  final _SystemChipData data;
  final HouseConfig cfg;
  final String? buildingId;

  @override
  ConsumerState<_SystemChip> createState() => _SystemChipState();
}

class _SystemChipState extends ConsumerState<_SystemChip>
    with TickerProviderStateMixin {
  bool _pressed = false;

  // Slow continuous rotation for "Armed".
  late final AnimationController _rotCtrl;
  late final Animation<double> _rotAnim;

  // Rapid shake for "Entry_Delay".
  late final AnimationController _shakeCtrl;
  late final Animation<double> _shakeAnim;

  // Blink for "Entry_Delay" border.
  late final AnimationController _blinkCtrl;
  late final Animation<double> _blinkAnim;

  SatelPartitionState? _lastState;

  @override
  void initState() {
    super.initState();

    _rotCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    _rotAnim = Tween<double>(begin: 0, end: 1).animate(_rotCtrl);

    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _shakeAnim = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0, end: -6), weight: 1),
      TweenSequenceItem(tween: Tween(begin: -6, end: 6), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 6, end: -5), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -5, end: 5), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 5, end: -3), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -3, end: 0), weight: 1),
    ]).animate(CurvedAnimation(parent: _shakeCtrl, curve: Curves.linear));

    _blinkCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _blinkAnim = CurvedAnimation(parent: _blinkCtrl, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _rotCtrl.dispose();
    _shakeCtrl.dispose();
    _blinkCtrl.dispose();
    super.dispose();
  }

  void _syncAnimations(SatelPartitionState? state) {
    if (state == _lastState) return;
    _lastState = state;

    switch (state) {
      case SatelPartitionState.armed:
        _rotCtrl.repeat();
        _shakeCtrl.stop();
        _blinkCtrl.stop();
      case SatelPartitionState.entryDelay:
      case SatelPartitionState.alarm:
      case SatelPartitionState.fireAlarm:
        _rotCtrl.stop();
        _shakeCtrl.repeat();
        _blinkCtrl.repeat(reverse: true);
      case SatelPartitionState.exitDelay:
        _rotCtrl.stop();
        _shakeCtrl.stop();
        _blinkCtrl.repeat(reverse: true);
      default:
        _rotCtrl.stop();
        _rotCtrl.reset();
        _shakeCtrl.stop();
        _shakeCtrl.reset();
        _blinkCtrl.stop();
        _blinkCtrl.reset();
    }
  }

  void _open(BuildContext context) {
    final data = widget.data;
    if (data.name == 'Favorieten') {
      appOpen(
        context,
        pathWithBuilding('/system/$kFavorietenSlug', widget.buildingId),
      );
      return;
    }
    if (data.name == 'Grafieken') {
      appOpen(context, '/system/$kGrafiekenSlug');
      return;
    }
    if (data.name == 'Alarm') {
      appOpen(context, pathWithBuilding('/alarm', widget.buildingId));
      return;
    }
    if (data.name == 'Energie') {
      appOpen(context, '/energy');
      return;
    }
    final slug = data.slug;
    if (slug == null || slug.isEmpty) return;
    final sys = houseSystemBySlug(slug, widget.cfg);
    if (sys == null) return;
    appOpen(
      context,
      pathWithBuilding(
        houseSystemOpenPath(sys, data.devices),
        widget.buildingId,
      ),
    );
  }

  /// Returns the count + worst urgency for active melding alerts.
  (int count, String? urgency) _meldingAlertInfo() {
    final bus = ref.watch(busProvider);
    int urgent = 0, belangrijk = 0, minder = 0;
    for (final d in widget.data.devices) {
      if (d.type != DeviceType.melding) continue;
      final cfg = d.raw['melding'] as Map<String, dynamic>? ?? {};
      final items = (cfg['items'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      for (final item in items) {
        final ga = item['ga'] as String? ?? '';
        final busVal = bus.values[ga];
        if (!meldingItemIsActive(item, busVal)) continue;
        switch (item['urgency'] as String? ?? 'minder_belangrijk') {
          case 'urgent':
            urgent++;
          case 'belangrijk':
            belangrijk++;
          default:
            minder++;
        }
      }
    }
    // Satel-zones gekoppeld aan Meldingen (brand, water, sabotage, …).
    if (ref.watch(satelEnabledProvider).value ?? false) {
      for (final z in ref.watch(satelStatusProvider).zonesForMeldingen()) {
        if (!z.violated) continue;
        switch (satelMeldingUrgency(z.deviceType)) {
          case 'urgent':
            urgent++;
          case 'belangrijk':
            belangrijk++;
          default:
            minder++;
        }
      }
    }
    final total = urgent + belangrijk + minder;
    if (total == 0) return (0, null);
    final worst = urgent > 0
        ? 'urgent'
        : belangrijk > 0
            ? 'belangrijk'
            : 'minder_belangrijk';
    return (total, worst);
  }

  @override
  Widget build(BuildContext context) {
    final isMelding = widget.data.name == 'Meldingen';
    final isAlarm  = widget.data.name == 'Alarm';
    final (alertCount, worstUrgency) =
        isMelding ? _meldingAlertInfo() : (0, null);
    final hasAlert = alertCount > 0;

    // Live alarm state for this building — only partitions linked here.
    final SatelPartitionState? satelState =
        isAlarm ? ref.watch(_alarmStateProvider(widget.buildingId)) : null;
    final knxPhase = isAlarm ? ref.watch(knxAlarmStatusProvider).phase : 'off';
    final SatelPartitionState? alarmState = switch (satelState) {
      SatelPartitionState.armed ||
      SatelPartitionState.entryDelay ||
      SatelPartitionState.exitDelay ||
      SatelPartitionState.alarm ||
      SatelPartitionState.fireAlarm =>
        satelState,
      _ => switch (knxPhase) {
          'armed' => SatelPartitionState.armed,
          'alarm' => SatelPartitionState.alarm,
          'entry' => SatelPartitionState.entryDelay,
          'exit' => SatelPartitionState.exitDelay,
          _ => satelState,
        },
    };

    if (isAlarm) _syncAnimations(alarmState);

    final alarmIsActive = alarmState != null &&
        alarmState != SatelPartitionState.disarmed;
    // Only colour the chip when armed / in delay â€” disarmed = brass (normal).
    final alarmAccent = switch (alarmState) {
      SatelPartitionState.armed ||
      SatelPartitionState.entryDelay ||
      SatelPartitionState.alarm ||
      SatelPartitionState.fireAlarm =>
        const Color(0xFFD64545),
      SatelPartitionState.exitDelay => const Color(0xFFE07A3F),
      _ => LuxeColors.brass,
    };
    // Satel: knopnaam van de ingeschakelde modus, niet de partitienaam.
    final satelEnabled = isAlarm && (ref.watch(satelEnabledProvider).value ?? false);
    final satelStatus = satelEnabled ? ref.watch(satelStatusProvider) : null;
    final house = isAlarm ? ref.watch(configProvider).value : null;
    final alarmScope = house?.scopedBuildingId(widget.buildingId);
    final satelConfigs = isAlarm
        ? (ref.watch(satelServiceConfigProvider).value?.partitions ??
            ref.watch(satelMainConfigProvider).value?.partitions ??
            const <SatelPartitionConfig>[])
        : const <SatelPartitionConfig>[];
    final lastArms = isAlarm
        ? ref.watch(satelLastArmModeProvider)
        : const <int, SatelLastArm>{};
    String? satelArmedButtonLabel() {
      if (satelStatus == null) return null;
      final parts = satelConfigs.isEmpty
          ? satelStatus.partitions
          : satelPartitionsForBuilding(satelStatus, satelConfigs, alarmScope);
      final labels = <String>[];
      for (final p in parts) {
        if (p.state != SatelPartitionState.armed) continue;
        // Gekozen knop wint: het paneel meldt de modus soms later of kort fout.
        final mode = lastArms[p.number]?.mode ?? p.armedMode;
        if (mode == null) continue;
        var label = satelArmModeDefaultName(mode);
        for (final cfg in satelConfigs) {
          if (cfg.number != p.number) continue;
          for (final m in cfg.armModes) {
            if (m.mode != mode) continue;
            final named = satelArmModeMigratedName(mode, m.name);
            if (named.isNotEmpty) label = named;
          }
        }
        if (!labels.contains(label)) labels.add(label);
      }
      if (labels.isEmpty) return null;
      return labels.join(', ');
    }
    final alarmLabel = switch (alarmState) {
      SatelPartitionState.fireAlarm => tr(context, 'Brand!'),
      SatelPartitionState.alarm => tr(context, 'Inbraak!'),
      SatelPartitionState.armed =>
        satelArmedButtonLabel() ?? tr(context, 'Ingeschakeld'),
      SatelPartitionState.entryDelay => tr(context, 'Inloop!'),
      SatelPartitionState.exitDelay => tr(context, 'Uitloop'),
      _ => null, // no sub-label when disarmed
    };

    // Override accent to alert color when there are active meldingen.
    final defaultAccent = isAlarm
        ? alarmAccent
        : widget.data.accent ?? LuxeColors.brass;
    final accent = hasAlert
        ? (worstUrgency == 'urgent'
            ? const Color(0xFFD32F2F)
            : worstUrgency == 'belangrijk'
                ? const Color(0xFFD97706)
                : const Color(0xFFC08500))
        : defaultAccent;

    final fillColor = LuxeChipChrome.tileFill(context, pressed: _pressed);
    final borderColor = hasAlert
        ? LuxeBorders.solid(accent.withValues(alpha: 0.7))
        : LuxeChipChrome.border(
            context,
            pressed: _pressed,
            accent: defaultAccent,
          );

    final iconBox = context.chipIconBox;
    final iconSize = context.chipIconSize;
    final iconRadius = context.chipIconRadius;

    // The icon for the alarm chip needs animated transforms.
    Widget iconWidget = iconWidgetForData(
          widget.data.icon,
          size: iconSize,
          color: accent,
        ) ??
        Icon(widget.data.icon, size: iconSize, color: accent);
    if (isAlarm) {
      if (alarmState == SatelPartitionState.armed) {
        // Slow continuous y-axis flip (simulate rotating on its axis).
        iconWidget = AnimatedBuilder(
          animation: _rotAnim,
          builder: (_, child) => Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.001)
              ..rotateY(2 * pi * _rotAnim.value),
            child: child,
          ),
          child: iconWidget,
        );
      } else if (alarmState == SatelPartitionState.entryDelay ||
          alarmState == SatelPartitionState.alarm ||
          alarmState == SatelPartitionState.fireAlarm) {
        // Rapid left-right shake.
        iconWidget = AnimatedBuilder(
          animation: _shakeAnim,
          builder: (_, child) => Transform.translate(
            offset: Offset(_shakeAnim.value, 0),
            child: child,
          ),
          child: iconWidget,
        );
      }
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _open(context),
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.92 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: AnimatedBuilder(
          // Rebuild the border when blinking (Entry/Exit delay).
          animation: _blinkAnim,
          builder: (_, child) {
            final blinkBorder = LuxeBorders.solid(
              (isAlarm && alarmIsActive)
                  ? accent.withValues(
                      alpha: 0.30 + 0.50 * _blinkAnim.value)
                  : borderColor,
            );
            final blinkWidth = (isAlarm && alarmIsActive)
                ? 1.0 + 0.8 * _blinkAnim.value
                : (_pressed || hasAlert ? 1.3 : 1.0);
            return LuxeRimBox(
              width: 118,
              height: 118,
              radius: 22,
              rimWidth: blinkWidth,
              rimColor: blinkBorder,
              fillColor: fillColor,
              shadows: LuxeShadows.chip(context),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: child!,
            );
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  LuxeAccentIconWell(
                    size: iconBox,
                    radius: iconRadius,
                    accent: accent,
                    child: iconWidget,
                  ),
                  if (hasAlert)
                    Positioned(
                      right: -4,
                      top: -4,
                      child: Container(
                        padding: EdgeInsets.all(3),
                        constraints: const BoxConstraints(
                            minWidth: 17, minHeight: 17),
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '$alertCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            height: 1,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.data.detail != null)
                      Text(
                        widget.data.detail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: LuxeColors.inkFaint,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.2,
                        ),
                      ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        displaySystemName(
                          context,
                          widget.data.name,
                          slug: widget.data.slug,
                        ).toUpperCase(),
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          color: (hasAlert || (isAlarm && alarmIsActive))
                              ? accent
                              : LuxeColors.ink,
                          fontSize: 11,
                          height: 1.2,
                          letterSpacing: 0.5,
                          fontWeight: (hasAlert || (isAlarm && alarmIsActive))
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                    if (isAlarm && alarmLabel != null)
                      Text(
                        alarmLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: alarmAccent,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small circular glass affordance used in the top-right of the header.
class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
  });
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  static const double size = 48;
  static const double iconSize = 20;
  static const double radius = 14;
  static const double statusSize = 52;
  static const double statusRadius = 15;

  @override
  Widget build(BuildContext context) {
    final child = GestureDetector(
      onTap: onTap,
      child: LuxeRimBox(
        width: size,
        height: size,
        radius: radius,
        rimWidth: 1,
        rimColor: LuxeColors.glassRim,
        fillColor: LuxeChipChrome.tileFill(context, pressed: false),
        shadows: LuxeShadows.soft,
        child: Center(
          child: Icon(icon, color: LuxeColors.ink, size: iconSize),
        ),
      ),
    );
    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: child);
    }
    return child;
  }
}

/// Same shell as [_GlassIconButton] — neutrale chrome, glyph in antraciet.
class _GlassStatusButton extends StatelessWidget {
  const _GlassStatusButton({
    required this.child,
    required this.onTap,
    required this.tooltip,
  });

  final Widget child;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: LuxeRimBox(
          width: _GlassIconButton.statusSize,
          height: _GlassIconButton.statusSize,
          radius: _GlassIconButton.statusRadius,
          rimWidth: 1,
          rimColor: LuxeColors.glassRim,
          fillColor: LuxeChipChrome.tileFill(context, pressed: false),
          shadows: LuxeShadows.soft,
          child: Center(child: child),
        ),
      ),
    );
  }
}

/// Zelfde donkergrijs als het icoon bij Systemen beheren.
Color _statusGlyphColor() => LuxeColors.inkSoft.withValues(alpha: 0.85);

/// House-wide activity: lights / heater / fireplace / ac / music → system pages.
class _HouseActivityHeaderButtons extends ConsumerWidget {
  const _HouseActivityHeaderButtons({required this.cfg, this.buildingId});
  final HouseConfig cfg;
  final String? buildingId;

  static const _glyph = 26.0;

  void _openSystem(BuildContext context, String sysName) {
    final sys = houseSystemByName(sysName, cfg);
    final route = sys?.routePath;
    if (route != null) {
      appOpen(context, pathWithBuilding('$route?active=1', buildingId));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Header status cluster is tablet/desktop only — phone keeps a clean header.
    if (context.isPhone) return const SizedBox.shrink();

    final bus = ref.watch(busProvider);
    final mediaStates = ref.watch(mediaStateProvider);
    final fireplaceVirtual = ref.watch(fireplaceVirtualProvider);
    final gap = 10.0;

    var lightsOn = false;
    var heaterOn = false;
    var fireplaceOn = false;
    var acOn = false;
    var mediaPlaying = false;

    for (final d in cfg.allDevices) {
      if (!cfg.deviceInBuilding(d, buildingId)) continue;
      if (!lightsOn && deviceLightIsOn(d, bus.values)) lightsOn = true;
      if (!heaterOn && deviceHeaterIsActive(d, bus.values)) {
        heaterOn = true;
      }
      if (!fireplaceOn &&
          deviceFireplaceIsOn(d, bus.values, fireplaceVirtual)) {
        fireplaceOn = true;
      }
      if (!acOn && deviceAcIsOn(d, bus.values)) acOn = true;
      if (!mediaPlaying && deviceMediaIsPlaying(d, mediaStates)) {
        mediaPlaying = true;
      }
      if (lightsOn && heaterOn && fireplaceOn && acOn && mediaPlaying) break;
    }

    final glyphColor = _statusGlyphColor();
    final buttons = <Widget>[
      if (lightsOn)
        _GlassStatusButton(
          tooltip: context.l10n.dashLightingActive,
          onTap: () => _openSystem(context, 'Verlichting'),
          child: LightStatusIcon(size: _glyph, color: glyphColor),
        ),
      if (heaterOn)
        _GlassStatusButton(
          tooltip: context.l10n.dashHeaterActive,
          onTap: () => appOpen(
            context,
            pathWithBuilding(
              '/system/$kHeatersActivitySlug?active=1',
              buildingId,
            ),
          ),
          child: _HeaterBadge(size: _glyph, color: glyphColor),
        ),
      if (fireplaceOn)
        _GlassStatusButton(
          tooltip: context.l10n.dashFireplaceActive,
          onTap: () => _openSystem(context, 'Openhaard'),
          child: _FireBadge(size: _glyph, color: glyphColor),
        ),
      if (acOn)
        _GlassStatusButton(
          tooltip: context.l10n.dashAcActive,
          onTap: () => _openSystem(context, 'Klimaat'),
          child: SplitUnitIcon(size: _glyph, color: glyphColor),
        ),
      if (mediaPlaying)
        _GlassStatusButton(
          tooltip: context.l10n.dashMusicPlaying,
          onTap: () => _openSystem(context, 'Audio'),
          child: EqualizerIcon(size: _glyph, color: glyphColor),
        ),
    ];

    if (buttons.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(right: 20),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < buttons.length; i++) ...[
            if (i > 0) SizedBox(width: gap),
            buttons[i],
          ],
        ],
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Room activity badges                                                */
/* ------------------------------------------------------------------ */

class _RoomActivityBadges extends ConsumerWidget {
  const _RoomActivityBadges({required this.floor, required this.room});
  final Floor floor;
  final Room room;

  /// Fallback size when an equalizer is built without an explicit glyph size.
  static const _badgeSize = 22.0;
  static const _glyphSize = 18.0;

  /// Same glyph as the status icons behind a room name.
  static double glyphFor(BuildContext context) =>
      context.isPhone ? 24.0 : 28.0;

  /// Vast badge-slot — ook leeg, zodat de rij niet verspringt bij een alarmzone.
  static double slotFor(BuildContext context) =>
      context.isPhone ? 44.0 : 48.0;

  void _openCategory(BuildContext context, String categorySlug) {
    appOpen(
      context,
      '/floor/${floor.id}/room/${room.id}/category/$categorySlug',
    );
  }

  /// Returns true/false/garage for open window or door melding-items.
  /// Melding-items with category 'window', 'door', or 'garage_door' trigger this.
  static ({bool window, bool door, bool garageDoor}) _openings(
      Device d, BusState bus) {
    if (d.type != DeviceType.melding) {
      return (window: false, door: false, garageDoor: false);
    }
    final cfg = d.raw['melding'] as Map<String, dynamic>? ?? {};
    final items = (cfg['items'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    bool win = false, door = false, garage = false;
    for (final item in items) {
      final cat = item['category'] as String? ?? '';
      if (cat != 'window' && cat != 'door' && cat != 'garage_door') continue;
      final ga = item['ga'] as String? ?? '';
      final busVal = bus.values[ga];
      if (busVal == null) continue;
      // active when 1/true (or custom activeValue)
      final activeVal = item['activeValue'];
      bool active;
      if (activeVal != null) {
        active = busVal.toString() == activeVal.toString();
      } else {
        active = busVal == true || busVal == 1;
      }
      if (!active) continue;
      if (cat == 'window') win = true;
      if (cat == 'door') door = true;
      if (cat == 'garage_door') garage = true;
    }
    return (window: win, door: door, garageDoor: garage);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bus = ref.watch(busProvider);
    final mediaStates = ref.watch(mediaStateProvider);
    final fireplaceVirtual = ref.watch(fireplaceVirtualProvider);
    final violatedZones = ref
        .watch(satelStatusProvider)
        .zonesForRoomId(room.id)
        .where((z) => z.violated)
        .toList();

    bool lightsOn = false;
    bool mediaPlaying = false;
    bool fireplaceOn = false;
    Device? activeHeater;
    Device? activeAc;
    Device? meldingWindow;
    Device? meldingDoor;
    Device? meldingGarage;

    for (final d in room.devices) {
      if (!lightsOn && deviceLightIsOn(d, bus.values)) lightsOn = true;
      if (!fireplaceOn &&
          deviceFireplaceIsOn(d, bus.values, fireplaceVirtual)) {
        fireplaceOn = true;
      }
      if (activeHeater == null && deviceHeaterIsActive(d, bus.values)) {
        activeHeater = d;
      }
      if (activeAc == null && deviceAcIsOn(d, bus.values)) activeAc = d;
      if (!mediaPlaying && deviceMediaIsPlaying(d, mediaStates)) {
        mediaPlaying = true;
      }
      if (d.type == DeviceType.melding) {
        final o = _openings(d, bus);
        if (o.window && meldingWindow == null) meldingWindow = d;
        if (o.door && meldingDoor == null) meldingDoor = d;
        if (o.garageDoor && meldingGarage == null) meldingGarage = d;
      }
    }

    final heaterOn = activeHeater != null;
    final acOn = activeAc != null;
    final windowOpen = meldingWindow != null;
    final doorOpen = meldingDoor != null;
    final garageDoorOpen = meldingGarage != null;
    final alarmActive = violatedZones.isNotEmpty;

    final any = lightsOn ||
        mediaPlaying ||
        fireplaceOn ||
        heaterOn ||
        acOn ||
        windowOpen ||
        doorOpen ||
        garageDoorOpen ||
        alarmActive;

    // Kale glyphs — geen glass/wells. Zelfde donkergrijs als Systemen beheren.
    final phone = context.isPhone;
    final glyph = glyphFor(context);
    final slot = slotFor(context);
    // Altijd dezelfde hoogte, ook zonder iconen — anders springt de ruimterij
    // omhoog/omlaag zodra een Satel-zone of statuslamp verschijnt.
    if (!any) return SizedBox(height: slot);

    final badge = phone ? 28.0 : 34.0;
    final color = _statusGlyphColor();
    const alarmColor = Color(0xFFD64545);

    Widget tap(Widget child, String categorySlug) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openCategory(context, categorySlug),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
            child: SizedBox(
              width: badge,
              height: badge,
              child: Center(child: child),
            ),
          ),
        );

    return SizedBox(
      height: slot,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // De rij staat rechts in de kamerkop. Overtreding links, zodat
          // lamp, media en de andere statusiconen blijven staan als een
          // zone opent of weer dichtgaat.
          for (final z in violatedZones)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => appOpen(context, '/alarm'),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
                child: SizedBox(
                  width: badge,
                  height: badge,
                  child: Center(
                    child: Icon(
                      satelDeviceConfig(z.deviceType, true).icon,
                      size: glyph,
                      color: alarmColor,
                    ),
                  ),
                ),
              ),
            ),
          if (lightsOn)
            tap(
              LightStatusIcon(size: glyph, color: color),
              'lighting',
            ),
          if (fireplaceOn)
            tap(
              _FireBadge(size: glyph, color: color),
              'fireplace',
            ),
          if (heaterOn)
            tap(
              _HeaterBadge(size: glyph, color: color),
              'universal__${activeHeater.id}',
            ),
          if (acOn)
            tap(
              SplitUnitIcon(size: glyph, color: color),
              'climate',
            ),
          if (windowOpen)
            tap(
              Icon(Icons.sensor_window_outlined, size: glyph, color: color),
              'melding__${meldingWindow.id}',
            ),
          if (doorOpen)
            tap(
              Icon(Icons.door_front_door_outlined, size: glyph, color: color),
              'melding__${meldingDoor.id}',
            ),
          if (garageDoorOpen)
            tap(
              Icon(Icons.garage_outlined, size: glyph, color: color),
              'melding__${meldingGarage.id}',
            ),
          if (mediaPlaying)
            tap(EqualizerIcon(size: glyph, color: color), 'audio'),
        ],
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Animated fire badge                                                 */
/* ------------------------------------------------------------------ */

class _FireBadge extends StatelessWidget {
  const _FireBadge({
    this.size = _RoomActivityBadges._glyphSize + 2,
    this.color,
  });
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return CampfireIcon(
      size: size,
      color: color ?? LuxeColors.brass,
      status: true,
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Animated heater badge                                               */
/* ------------------------------------------------------------------ */

class _HeaterBadge extends StatelessWidget {
  const _HeaterBadge({
    this.size = _RoomActivityBadges._glyphSize,
    this.color,
  });
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return HeaterIcon(
      size: size,
      color: color ?? LuxeColors.brass,
      animate: true,
      status: true,
    );
  }
}
