import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../tr.dart';
import '../l10n_ext.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api.dart';
import '../models.dart';
import '../satel_api.dart';
import '../theme.dart';
import '../user_favorite_shortcuts.dart';
import 'app_nav.dart';
import 'responsive.dart';
import 'widgets/back_pill.dart';
import 'widgets/device_widgets.dart';
import 'widgets/favorite_device_wrap.dart';
import 'widgets/luxe_backdrop.dart';
import 'widgets/satel_room_doors.dart';
import 'widgets/satel_room_sensors.dart';
import 'widgets/scene_strip.dart';

class RoomScreen extends ConsumerWidget {
  const RoomScreen({super.key, required this.floorId, required this.roomId});

  final String floorId;
  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfgAsync = ref.watch(configProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LuxeBackdrop(
        child: cfgAsync.when(
          loading: () => const SizedBox.shrink(),
          error: (e, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline_rounded,
                    size: 40, color: LuxeColors.inkSoft),
                const SizedBox(height: 12),
                Text(tr(context, 'Kan kamer niet laden'),
                    style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: LuxeColors.ink),
                  onPressed: () => appBack(context),
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: Text(tr(context, 'Terug')),
                ),
              ],
            ),
          ),
          data: (cfg) {
            final floor = cfg.floors.cast<Floor?>().firstWhere(
                (f) => f!.id == floorId,
                orElse: () => null);
            if (floor == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (context.mounted) appBack(context);
              });
              return const SizedBox.shrink();
            }
            final room = floor.rooms.cast<Room?>().firstWhere(
                (r) => r!.id == roomId,
                orElse: () => null);
            if (room == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (context.mounted) appBack(context);
              });
              return const SizedBox.shrink();
            }
            return _buildRoom(context, ref, cfg, floor, room);
          },
        ),
      ),
    );
  }

  Widget _buildRoom(
    BuildContext context,
    WidgetRef ref,
    HouseConfig cfg,
    Floor floor,
    Room room,
  ) {
    final canEdit = canEditScenesInApp(ref.watch(authProvider), cfg);
    final hp = context.hPad;
    final hasSatelDoors =
        ref.watch(satelStatusProvider).doorsForRoomId(room.id).isNotEmpty;
    final visibleDevices = [
      for (final d in room.devices)
        if (d.type != DeviceType.positionActuator ||
            d.showInShadingVisualization)
          d,
    ];

    return CustomScrollView(
      physics: const ClampingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        // ── Sticky header ──────────────────────────────────────────────────
        SliverPersistentHeader(
          pinned: true,
          delegate: _RoomStickyHeader(
            floor: floor,
            room: room,
            cfg: cfg,
            headerHeight: context.roomStickyHeaderExtent,
            onBack: () => appBack(context),
          ),
        ),

        // ── Scenes ────────────────────────────────────────────────────────
        if (room.scenes.isNotEmpty || canEdit)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 16, 0, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(hp, 0, hp, 12),
                    child: Text(context.l10n.roomScenes,
                        style: Theme.of(context).textTheme.labelLarge),
                  ),
                  SceneStrip(
                    scenes: room.scenes,
                    canEdit: canEdit,
                    roomId: room.id,
                    onEdited: (_) => ref.invalidate(configProvider),
                  ),
                ],
              ),
            ),
          ),

        // ── Satel doors + device tiles ────────────────────────────────────
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
              context.isPhone ? 14 : 28, 8, context.isPhone ? 14 : 28, 64),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              SatelRoomDoors(roomId: room.id),
              if (visibleDevices.isEmpty && !hasSatelDoors)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    'Geen apparaten in deze ruimte.',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: LuxeColors.inkSoft),
                  ),
                )
              else
                for (var i = 0; i < visibleDevices.length; i++) ...[
                  if (i > 0) const SizedBox(height: 18),
                  Builder(
                    builder: (_) {
                      final device = visibleDevices[i];
                      final tile = FavoriteDeviceWrap(
                        device: device,
                        cfg: cfg,
                        child: deviceWidget(device),
                      );
                      if (kIsWeb) return tile;
                      return RepaintBoundary(child: tile);
                    },
                  ),
                ],
            ]),
          ),
        ),
      ],
    );
  }
}

/* ─────────────────────────────────────────────────────────────────────────
   Sticky room header — vaste hoogte, cover + honingraat-profiel
   ───────────────────────────────────────────────────────────────────────── */

class _RoomStickyHeader extends SliverPersistentHeaderDelegate {
  _RoomStickyHeader({
    required this.floor,
    required this.room,
    required this.cfg,
    required this.headerHeight,
    required this.onBack,
  });

  final Floor floor;
  final Room room;
  final HouseConfig cfg;
  final double headerHeight;
  final VoidCallback onBack;

  @override
  double get minExtent => headerHeight;
  @override
  double get maxExtent => headerHeight;

  @override
  bool shouldRebuild(_RoomStickyHeader old) =>
      old.floor != floor ||
      old.room != room ||
      old.headerHeight != headerHeight;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    final isPhone = context.isPhone;
    final backSize = isPhone ? 44.0 : 48.0;
    final roomFont = isPhone ? 18.0 : 20.0;

    // Binnen de tegel: terugknop + ster niet tegen de rand.
    final inset = isPhone ? 12.0 : 16.0;
    return StickyHeaderSurface(
      height: headerHeight,
      child: Padding(
        padding: EdgeInsets.fromLTRB(inset, 8, inset, 8),
        child: Stack(
            alignment: Alignment.center,
            children: [
              IgnorePointer(
                child: Padding(
                  // Extra rechts: sensor-icoontjes + favorietenster.
                  padding: EdgeInsets.only(
                    left: HeaderIconButton.size + 10,
                    right: HeaderIconButton.size + 10 + (isPhone ? 110 : 140),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        tr(context, floor.name).toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isPhone ? 10 : 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.9,
                          color: LuxeColors.inkSoft,
                          height: 1.3,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        tr(context, room.name),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: roomFont,
                          fontWeight: FontWeight.w700,
                          color: LuxeColors.ink,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Consumer(
                  builder: (context, ref, _) {
                    final fav = ref.watch(userFavoriteShortcutsProvider);
                    final on = userHasRoomFavorite(fav, floor.id, room.id);
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SatelRoomHeaderSensors(roomId: room.id),
                        IconButton(
                          tooltip: on
                              ? 'Verwijder kamer uit favorieten'
                              : 'Voeg kamer toe aan favorieten',
                          iconSize: isPhone ? 24 : 26,
                          padding: EdgeInsets.zero,
                          constraints: BoxConstraints(
                            minWidth: backSize,
                            minHeight: backSize,
                          ),
                          icon: Icon(
                            on
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            color: on ? LuxeColors.brass : LuxeColors.inkSoft,
                          ),
                          onPressed: () async {
                            final was = on;
                            await toggleUserFavoriteRoom(
                                ref, cfg, floor.id, room.id);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                behavior: SnackBarBehavior.floating,
                                content: Text(
                                  was
                                      ? 'Kamer verwijderd uit favorieten.'
                                      : 'Kamer toegevoegd aan favorieten.',
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    );
                  },
                ),
              ),
              // Last = top for hit-testing — first tap must register.
              Align(
                alignment: Alignment.centerLeft,
                child: BackPill(onTap: onBack),
              ),
            ],
        ),
      ),
    );
  }
}
