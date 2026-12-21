import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api.dart';
import '../../l10n_ext.dart';
import '../../tr.dart';
import '../../media_api.dart';
import '../../models.dart';
import '../../theme.dart';
import '../app_nav.dart';
import '../responsive.dart';
import 'device_control_panel.dart';
import 'device_tile_shell.dart';
import 'glass_card.dart';
import 'media_search_sheet.dart';

const _metadataRevealDelay = Duration(milliseconds: 2500);
const _playerCtlSize = 60.0;

/// Same face as the dashboard project name (Archie): Lexend Deca extra-light.
TextStyle? _archieNowPlayingStyle(
  BuildContext context, {
  required double fontSize,
  Color? color,
  double? height,
}) {
  return Theme.of(context).textTheme.displayLarge?.copyWith(
        fontSize: fontSize,
        color: color,
        height: height,
      );
}

/// Houdt trackinfo even verborgen na start/overschakelen â€” RDS komt later binnen.
class _MediaMetadataGate extends StatefulWidget {
  const _MediaMetadataGate({
    required this.state,
    required this.builder,
  });

  final MediaState state;
  final Widget Function(BuildContext context, bool revealMetadata) builder;

  @override
  State<_MediaMetadataGate> createState() => _MediaMetadataGateState();
}

class _MediaMetadataGateState extends State<_MediaMetadataGate> {
  Timer? _timer;
  bool _reveal = false;
  bool _wasActive = false;
  String? _lastUri;

  @override
  void initState() {
    super.initState();
    _wasActive = widget.state.transport.isActive;
    _lastUri = widget.state.currentUri;
    // Al speelend bij openen â€” geen kunstmatige vertraging.
    _reveal = _wasActive;
  }

  @override
  void didUpdateWidget(_MediaMetadataGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync(widget.state);
  }

  void _sync(MediaState state) {
    final active = state.transport.isActive;
    final uri = state.currentUri;

    if (!active) {
      _cancelDelay();
      if (_reveal) setState(() => _reveal = false);
    } else if (!_wasActive || uri != _lastUri) {
      _startDelay();
    }

    _wasActive = active;
    _lastUri = uri;
  }

  void _startDelay() {
    _cancelDelay();
    if (_reveal) setState(() => _reveal = false);
    _timer = Timer(_metadataRevealDelay, () {
      if (mounted) setState(() => _reveal = true);
    });
  }

  void _cancelDelay() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _cancelDelay();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _reveal);
}

/// Compact media player tile shown in room & room-of-rooms views. Tapping
/// anywhere on the tile (outside the controls) navigates to the luxurious
/// full-screen player at `/media/:id`.
class MediaTile extends ConsumerWidget {
  const MediaTile({super.key, required this.device});
  final Device device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(mediaStateProvider)[device.id] ??
        MediaState.offline(device.id);
    final api = ref.read(mediaApiProvider);
    final active = state.online && state.transport.isActive;
    final cfg = ref.watch(configProvider).value;

    // Collect same-brand zones (excluding this device).
    final sameZones = cfg == null
        ? <Device>[]
        : cfg.allDevices
            .where((d) =>
                d.id != device.id &&
                d.type.isMedia &&
                d.type == device.type)
            .toList();

    return DeviceTileShell(
        glow: active,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            DeviceTileLayout.headerRow(
              context: context,
              leading: GestureDetector(
                onTap: () => appOpen(context, '/media/${device.id}'),
                behavior: HitTestBehavior.opaque,
                child: _Artwork(
                  state: state,
                  active: active,
                ),
              ),
              content: GestureDetector(
                onTap: () => appOpen(context, '/media/${device.id}'),
                behavior: HitTestBehavior.opaque,
                child: _MediaMetadataGate(
                  state: state,
                  builder: (ctx, reveal) => _NowPlaying(
                    device: device,
                    state: state,
                    revealMetadata: reveal,
                  ),
                ),
              ),
              trailing: (active || state.groupRole.isGrouped) &&
                      sameZones.isNotEmpty
                  ? DeviceTileLayout.statusIconSlot(
                      context,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: _GroupButton(
                          device: device,
                          state: state,
                          allSameZones: sameZones,
                          api: api,
                        ),
                      ),
                    )
                  : null,
            ),
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            DeviceCardBody(
              child: LayoutBuilder(
              builder: (context, constraints) {
                // Tablet: stapel transport + volume â€” horizontale rij past niet goed
                // en veroorzaakt overflow op grotere touch-displays.
                final stacked = DeviceControlBar.useFullWidthRows(
                      context,
                      constraints.maxWidth,
                    ) ||
                    context.isTablet;

                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: Row(
                          children: [
                            Expanded(
                              child: _ControlButton(
                                icon: DeviceControlIcons.skipPrevious,
                                expand: true,
                                onTap: state.online
                                    ? () => api.previous(device.id)
                                    : null,
                              ),
                            ),
                            const SizedBox(width: DeviceControlBar.gap),
                            Expanded(
                              child: _PlayPauseButton(
                                active: active,
                                state: state,
                                expand: true,
                                onPlay: () => api.play(device.id),
                                onPause: () => api.pause(device.id),
                              ),
                            ),
                            const SizedBox(width: DeviceControlBar.gap),
                            Expanded(
                              child: _ControlButton(
                                icon: DeviceControlIcons.skipNext,
                                expand: true,
                                onTap: state.online
                                    ? () => api.next(device.id)
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: _VolumeSlider(
                          value: (state.volume ?? 0).toDouble(),
                          muted: state.muted ?? false,
                          roomy: true,
                          caption: state.groupRole.isGrouped
                              ? tr(context, device.name)
                              : null,
                          onChanged: state.online
                              ? (v) => api.setVolume(device.id, v.round())
                              : null,
                          onToggleMute: state.online
                              ? () => api.setMuted(
                                    device.id,
                                    !(state.muted ?? false),
                                  )
                              : null,
                        ),
                      ),
                    ],
                  );
                }

                return Row(
                  children: [
                    _ControlButton(
                      icon: DeviceControlIcons.skipPrevious,
                      onTap:
                          state.online ? () => api.previous(device.id) : null,
                    ),
                    const SizedBox(width: 6),
                    _PlayPauseButton(
                      active: active,
                      state: state,
                      onPlay: () => api.play(device.id),
                      onPause: () => api.pause(device.id),
                    ),
                    const SizedBox(width: 6),
                    _ControlButton(
                      icon: DeviceControlIcons.skipNext,
                      onTap: state.online ? () => api.next(device.id) : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _VolumeSlider(
                        value: (state.volume ?? 0).toDouble(),
                        muted: state.muted ?? false,
                        caption: state.groupRole.isGrouped
                            ? tr(context, device.name)
                            : null,
                        onChanged: state.online
                            ? (v) => api.setVolume(device.id, v.round())
                            : null,
                        onToggleMute: state.online
                            ? () => api.setMuted(
                                  device.id,
                                  !(state.muted ?? false),
                                )
                            : null,
                      ),
                    ),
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

/* --------------------------------------------------------------------- */
/*  Full-screen player                                                   */
/* --------------------------------------------------------------------- */

class MediaPlayerScreen extends ConsumerStatefulWidget {
  const MediaPlayerScreen({super.key, required this.deviceId});
  final String deviceId;

  @override
  ConsumerState<MediaPlayerScreen> createState() => _MediaPlayerScreenState();
}

class _MediaPlayerScreenState extends ConsumerState<MediaPlayerScreen> {
  static const _pendingMin = Duration(milliseconds: 700);
  static const _pendingMax = Duration(seconds: 8);

  MediaPreset? _pendingPreset;
  String? _uriWhenQueued;
  DateTime? _pendingSince;
  Timer? _pendingTimer;
  Timer? _pendingMinTimer;

  String get deviceId => widget.deviceId;

  @override
  void dispose() {
    _pendingTimer?.cancel();
    _pendingMinTimer?.cancel();
    super.dispose();
  }

  void _clearPending() {
    _pendingTimer?.cancel();
    _pendingMinTimer?.cancel();
    _pendingTimer = null;
    _pendingMinTimer = null;
    if (_pendingPreset == null) return;
    setState(() {
      _pendingPreset = null;
      _uriWhenQueued = null;
      _pendingSince = null;
    });
  }

  bool _presetLooksLive(MediaState state, MediaPreset p) {
    final uri = state.currentUri ?? '';
    if (state.activeActivityIds.contains(p.id)) return true;
    if (p.uri != null && p.uri!.isNotEmpty && uri == p.uri) return true;
    if (_uriWhenQueued != null &&
        uri.isNotEmpty &&
        uri != _uriWhenQueued) {
      return true;
    }
    final name = p.name.toLowerCase().trim();
    if (name.isEmpty) return false;
    final title = state.cleanTitle?.toLowerCase().trim();
    if (title == name) return true;
    final source = state.source?.toLowerCase() ?? '';
    return source.contains(name);
  }

  void _syncPending(MediaState state) {
    final p = _pendingPreset;
    final since = _pendingSince;
    if (p == null || since == null) return;
    if (DateTime.now().difference(since) < _pendingMin) return;
    if (!_presetLooksLive(state, p)) return;
    // Keep the preset cover on screen until the live state has art,
    // otherwise the player flashes the speaker placeholder.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final live = ref.read(mediaStateProvider)[deviceId] ?? state;
      final still = _pendingPreset;
      final t0 = _pendingSince;
      if (still == null || t0 == null) return;
      if (DateTime.now().difference(t0) < _pendingMin) return;
      if (!_presetLooksLive(live, still)) return;
      if (!_isActivityPreset(still) &&
          (live.effectiveArt == null || live.effectiveArt!.isEmpty)) {
        return;
      }
      _clearPending();
    });
  }

  Future<void> _playPreset(MediaPreset p, MediaState state) async {
    if (_pendingPreset != null) return;
    setState(() {
      _pendingPreset = p;
      _uriWhenQueued = state.currentUri;
      _pendingSince = DateTime.now();
    });
    _pendingTimer?.cancel();
    _pendingMinTimer?.cancel();
    _pendingTimer = Timer(_pendingMax, () {
      if (mounted) _clearPending();
    });
    _pendingMinTimer = Timer(_pendingMin, () {
      if (!mounted) return;
      final live = ref.read(mediaStateProvider)[deviceId];
      final p = _pendingPreset;
      if (live != null &&
          p != null &&
          _presetLooksLive(live, p) &&
          (_isActivityPreset(p) ||
              (live.effectiveArt != null && live.effectiveArt!.isNotEmpty))) {
        _clearPending();
      }
    });
    try {
      await ref.read(mediaApiProvider).playPreset(deviceId, p);
    } catch (_) {
      if (mounted) _clearPending();
    }
  }

  bool _isActivityPreset(MediaPreset p) =>
      p.id.startsWith('quick:') || p.id.startsWith('input:');

  String? _presetArtUrl(MediaPreset? p) {
    final raw = p?.image;
    if (raw == null || raw.isEmpty) return null;
    if (raw.startsWith('/')) return '$apiBase$raw';
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(mediaStateProvider)[deviceId] ??
        MediaState.offline(deviceId);
    final api = ref.read(mediaApiProvider);
    _syncPending(state);
    final pending = _pendingPreset;
    final active = state.online && state.transport.isActive;
    final cfg = ref.watch(configProvider).value;

    // Find the device object for this screen.
    Device? thisDevice;
    if (cfg != null) {
      for (final d in cfg.allDevices) {
        if (d.id == deviceId) {
          thisDevice = d;
          break;
        }
      }
    }

    final sameZones = cfg == null || thisDevice == null
        ? <Device>[]
        : cfg.allDevices
            .where((d) =>
                d.id != deviceId &&
                d.type.isMedia &&
                d.type == thisDevice!.type)
            .toList();
    final phone = context.isPhone;
    final canGroup = sameZones.isNotEmpty && thisDevice != null;

    void openSearch() {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => MediaSearchSheet(
          deviceId: deviceId,
          deviceName: thisDevice?.name ?? state.brand.label,
          api: api,
          isSonos: thisDevice?.type == DeviceType.mediaSonos ||
              (thisDevice == null && state.brand == MediaBrand.sonos),
        ),
      );
    }

    void openGroup() {
      final coordinator = thisDevice;
      if (coordinator == null) return;
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _AudioGroupSheet(
          coordinator: coordinator,
          allSameZones: sameZones,
          api: api,
        ),
      );
    }

    final searchButton = _DarkCtl(
      icon: Icons.search_rounded,
      size: _playerCtlSize,
      onTap: openSearch,
    );
    final groupButton = canGroup
        ? _PlayerGroupCtl(
            grouped: state.groupRole.isGrouped,
            extraCount: state.groupRole == MediaGroupRole.coordinator
                ? state.groupMemberIds.length
                : (state.groupRole == MediaGroupRole.member ? 1 : 0),
            onTap: openGroup,
          )
        : null;

    String backFallback = '/';
    if (cfg != null) {
      final floor = cfg.floorForDevice(deviceId);
      final room = cfg.roomForDevice(deviceId);
      if (floor != null && room != null) {
        backFallback = '/floor/${floor.id}/room/${room.id}';
      }
    }

    final playerTitle = tr(context, thisDevice?.name ?? state.brand.label);
    final titleStyle = Theme.of(context).textTheme.titleMedium?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        );
    final backButton = _DarkCtl(
      icon: Icons.arrow_back_ios_new_rounded,
      size: _playerCtlSize,
      onTap: () => appBack(context, fallback: backFallback),
    );

    return Scaffold(
      backgroundColor: LuxeColors.surfaceDark,
      extendBodyBehindAppBar: !phone,
      appBar: phone
          ? null
          : AppBar(
              automaticallyImplyLeading: false,
              centerTitle: true,
              toolbarHeight: _playerCtlSize + 16,
              leadingWidth: _playerCtlSize + 20,
              iconTheme: const IconThemeData(color: Colors.white),
              title: Text(playerTitle, style: titleStyle),
              leading: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Center(child: backButton),
              ),
              actions: [
                // Zelfde chrome als terug/groep: een gewone IconButton volgt het
                // licht-thema (donkere inkt) en verdwijnt op deze donkere speler.
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Center(child: searchButton),
                ),
                // Koppelknop in de AppBar — ook zichtbaar bij gestopte speler
                if (groupButton != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Center(child: groupButton),
                  ),
              ],
            ),
      body: SafeArea(
        child: Column(
          children: [
            if (phone) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: SizedBox(
                  height: _playerCtlSize,
                  child: Row(
                    children: [
                      backButton,
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: SizedBox(
                            width: double.infinity,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.center,
                              child: Text(
                                playerTitle,
                                maxLines: 1,
                                textAlign: TextAlign.center,
                                style: titleStyle,
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Zelfde breedte als terug, zodat de titel in het midden blijft.
                      const SizedBox(
                        width: _playerCtlSize,
                        height: _playerCtlSize,
                      ),
                    ],
                  ),
                ),
              ),
              // Zoeken onder terug, zones op dezelfde rij rechts.
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: SizedBox(
                  height: _playerCtlSize,
                  child: Row(
                    children: [
                      searchButton,
                      const Spacer(),
                      groupButton ??
                          const SizedBox(
                            width: _playerCtlSize,
                            height: _playerCtlSize,
                          ),
                    ],
                  ),
                ),
              ),
            ],
            Expanded(
              child: LayoutBuilder(
          builder: (context, c) {
            final height = c.maxHeight;
            final tight = height < 760;
            final sectionGap = tight ? 12.0 : 20.0;
            final titleGap = tight ? 12.0 : 20.0;

            // Hoes krimpt. Favorieten blijven volledig op het scherm;
            // alleen de volumeregels scrollen als groep + zones niet passen.
            // Een gedeelde flex zette de favorieten net onder de rand zodra
            // de groepsslider erbij kwam, en die rij vangt de sleep op.
            final hasPresets = state.presets.isNotEmpty;
            final hasActivities = state.activities.isNotEmpty;
            return Padding(
              padding: const EdgeInsets.fromLTRB(28, 4, 28, 12),
              child: CustomMultiChildLayout(
                delegate: _PlayerBodyDelegate(
                  titleGap: titleGap,
                  sectionGap: sectionGap,
                  hasPresets: hasPresets,
                  hasActivities: hasActivities,
                ),
                children: [
                  LayoutId(
                    id: _PlayerSlot.art,
                    child: LayoutBuilder(
                      builder: (context, artBox) {
                        final side = math.min(
                          artBox.maxWidth,
                          artBox.maxHeight,
                        );
                        final artSize = side.clamp(0.0, 380.0);
                        return Center(
                          child: _Artwork(
                            state: state,
                            size: artSize,
                            hero: true,
                            artOverride: _presetArtUrl(pending),
                          ),
                        );
                      },
                    ),
                  ),
                  LayoutId(
                    id: _PlayerSlot.meta,
                    child: _MediaMetadataGate(
                      state: state,
                      builder: (ctx, reveal) {
                        final title = pending != null
                            ? pending.name
                            : state.headline(
                                revealMetadata: reveal,
                                l10n: ctx.l10n,
                              );
                        final meta = pending != null
                            ? ctx.l10n.mediaStarting
                            : state.metaLine(revealMetadata: reveal);
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: _archieNowPlayingStyle(
                                context,
                                fontSize: tight ? 26 : 32,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              meta,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(
                                    color: Colors.white60,
                                  ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  LayoutId(
                    id: _PlayerSlot.controls,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _DarkCtl(
                          icon: DeviceControlIcons.skipPrevious,
                          size: _playerCtlSize,
                          onTap: state.online
                              ? () => api.previous(deviceId)
                              : null,
                        ),
                        const SizedBox(width: 20),
                        _BigPlayPause(
                          active: active,
                          state: state,
                          onPlay: () => api.play(deviceId),
                          onPause: () => api.pause(deviceId),
                        ),
                        const SizedBox(width: 20),
                        _DarkCtl(
                          icon: DeviceControlIcons.skipNext,
                          size: _playerCtlSize,
                          onTap: state.online
                              ? () => api.next(deviceId)
                              : null,
                        ),
                      ],
                    ),
                  ),
                  LayoutId(
                    id: _PlayerSlot.volume,
                    child: SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      primary: false,
                      child: state.groupRole.isGrouped
                          ? _GroupedPlayerVolumes(
                              deviceId: deviceId,
                              state: state,
                              cfg: cfg,
                              api: api,
                              online: state.online,
                              all: ref.watch(mediaStateProvider),
                            )
                          : _VolumeSlider.dark(
                              value: (state.volume ?? 0).toDouble(),
                              muted: state.muted ?? false,
                              onChanged: state.online
                                  ? (v) => api.setVolume(deviceId, v.round())
                                  : null,
                              onToggleMute: state.online
                                  ? () => api.setMuted(
                                        deviceId,
                                        !(state.muted ?? false),
                                      )
                                  : null,
                            ),
                    ),
                  ),
                  if (hasActivities)
                    LayoutId(
                      id: _PlayerSlot.activities,
                      child: _Activities(
                        activities: state.activities,
                        activeIds: state.activeActivityIds,
                        pendingId: pending?.id,
                        onTap: state.online
                            ? (a) => _playPreset(a.asPreset, state)
                            : null,
                      ),
                    ),
                  if (hasPresets)
                    LayoutId(
                      id: _PlayerSlot.presets,
                      child: _Presets(
                        presets: state.presets,
                        pendingId: pending?.id,
                        onTap: (p) => _playPreset(p, state),
                      ),
                    ),
                ],
              ),
            );
          },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _PlayerSlot { art, meta, controls, volume, activities, presets }

/// Hoes krijgt wat overblijft. Favorieten worden op hun eigen hoogte
/// neergezet, zodat een groepsslider ze niet onder de rand duwt.
/// Volumeregels scrollen pas als de hoes anders onder 72 px zou zakken.
/// Kinderen die hier met de volledige body-hoogte worden gemeten moeten
/// [MainAxisSize.min] hebben, anders vult de titel de body en vallen
/// hoes, transport en volume buiten beeld.
class _PlayerBodyDelegate extends MultiChildLayoutDelegate {
  _PlayerBodyDelegate({
    required this.titleGap,
    required this.sectionGap,
    required this.hasPresets,
    required this.hasActivities,
  });

  final double titleGap;
  final double sectionGap;
  final bool hasPresets;
  final bool hasActivities;

  static const _minArt = 72.0;

  @override
  void performLayout(Size size) {
    final fullWidth = BoxConstraints(
      minWidth: size.width,
      maxWidth: size.width,
      maxHeight: size.height,
    );
    final meta = layoutChild(_PlayerSlot.meta, fullWidth);
    final controls = layoutChild(_PlayerSlot.controls, fullWidth);
    final activities = hasActivities
        ? layoutChild(_PlayerSlot.activities, fullWidth)
        : Size.zero;
    final presets = hasPresets
        ? layoutChild(_PlayerSlot.presets, fullWidth)
        : Size.zero;

    final fixed = titleGap +
        meta.height +
        sectionGap +
        controls.height +
        sectionGap +
        (hasActivities ? sectionGap + activities.height : 0) +
        (hasPresets ? sectionGap + presets.height : 0);
    final minArt = math.min(_minArt, math.max(0.0, size.height - fixed));
    var volumeMax = math.max(0.0, size.height - fixed - minArt);
    var volume = layoutChild(
      _PlayerSlot.volume,
      BoxConstraints(
        minWidth: size.width,
        maxWidth: size.width,
        maxHeight: volumeMax,
      ),
    );
    var artH = size.height - fixed - volume.height;
    if (artH < 0) {
      volumeMax = math.max(0.0, volume.height + artH);
      volume = layoutChild(
        _PlayerSlot.volume,
        BoxConstraints(
          minWidth: size.width,
          maxWidth: size.width,
          maxHeight: volumeMax,
        ),
      );
      artH = math.max(0.0, size.height - fixed - volume.height);
    }

    layoutChild(
      _PlayerSlot.art,
      BoxConstraints.tightFor(width: size.width, height: artH),
    );

    var y = 0.0;
    positionChild(_PlayerSlot.art, Offset.zero);
    y += artH + titleGap;
    positionChild(_PlayerSlot.meta, Offset(0, y));
    y += meta.height + sectionGap;
    positionChild(_PlayerSlot.controls, Offset(0, y));
    y += controls.height + sectionGap;
    positionChild(_PlayerSlot.volume, Offset(0, y));
    y += volume.height;
    if (hasActivities) {
      y += sectionGap;
      positionChild(_PlayerSlot.activities, Offset(0, y));
      y += activities.height;
    }
    if (hasPresets) {
      y += sectionGap;
      positionChild(_PlayerSlot.presets, Offset(0, y));
    }
  }

  @override
  bool shouldRelayout(_PlayerBodyDelegate oldDelegate) =>
      titleGap != oldDelegate.titleGap ||
      sectionGap != oldDelegate.sectionGap ||
      hasPresets != oldDelegate.hasPresets ||
      hasActivities != oldDelegate.hasActivities;
}

/// Groepslider altijd zichtbaar; per-zone sliders inklapbaar (standaard dicht).
class _GroupedPlayerVolumes extends StatefulWidget {
  const _GroupedPlayerVolumes({
    required this.deviceId,
    required this.state,
    required this.cfg,
    required this.api,
    required this.online,
    required this.all,
  });

  final String deviceId;
  final MediaState state;
  final HouseConfig? cfg;
  final MediaApi api;
  final bool online;
  final Map<String, MediaState> all;

  @override
  State<_GroupedPlayerVolumes> createState() => _GroupedPlayerVolumesState();
}

class _GroupedPlayerVolumesState extends State<_GroupedPlayerVolumes> {
  bool _zonesOpen = false;

  String _nameFor(String id) {
    final cfg = widget.cfg;
    if (cfg != null) {
      for (final d in cfg.allDevices) {
        if (d.id == id) return d.name;
      }
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final deviceId = widget.deviceId;
    final state = widget.state;
    final api = widget.api;
    final online = widget.online;
    final all = widget.all;
    final ids = mediaGroupDeviceIds(state, deviceId, all);
    final groupMuted =
        ids.isNotEmpty && ids.every((id) => all[id]?.muted == true);
    var groupVol = state.groupVolume ?? 0;
    if (state.groupVolume == null) {
      for (final id in ids) {
        final v = all[id]?.volume ?? 0;
        if (v > groupVol) groupVol = v;
      }
    }
    final showZones = ids.length > 1;
    final captionStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
          color: Colors.white54,
          letterSpacing: 0.8,
          fontWeight: FontWeight.w600,
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _VolumeSlider.dark(
          caption: tr(context, 'GROEP'),
          value: groupVol.toDouble(),
          muted: groupMuted,
          onChanged:
              online ? (v) => api.setGroupVolume(deviceId, v.round()) : null,
          onToggleMute: online
              ? () {
                  for (final id in ids) {
                    api.setMuted(id, !groupMuted);
                  }
                }
              : null,
        ),
        if (showZones) ...[
          const SizedBox(height: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _zonesOpen = !_zonesOpen),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 0, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _zonesOpen
                          ? tr(context, 'ZONES')
                          : '${tr(context, 'ZONES')} · ${ids.length}',
                      style: captionStyle,
                    ),
                  ),
                  Icon(
                    _zonesOpen
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: Colors.white70,
                    size: 36,
                  ),
                ],
              ),
            ),
          ),
          if (_zonesOpen) ...[
            for (final id in ids) ...[
              _VolumeSlider.dark(
                caption: tr(context, _nameFor(id)),
                value: (all[id]?.volume ?? 0).toDouble(),
                muted: all[id]?.muted ?? false,
                onChanged: online ? (v) => api.setVolume(id, v.round()) : null,
                onToggleMute: online
                    ? () => api.setMuted(id, !(all[id]?.muted ?? false))
                    : null,
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ],
    );
  }
}

/* --------------------------------------------------------------------- */
/*  Bits                                                                 */
/* --------------------------------------------------------------------- */

const _presetArtSize = 64.0;

/// Decode at ≥2× so cheap 1.0-density PoE panels don't show blocky upscales.
/// Always [BoxFit.contain] so non-square logos (NPO 2) stay intact.
///
/// Sonos `/getaa` often 404s for a few seconds after a playlist starts, while
/// the track title is already there. [Image.network] stays on that error until
/// the URL changes, so a failed cover never appears until the player is
/// opened again. Retry with a cache-buster; stop after [_maxAttempts].
class _SharpNetworkArt extends StatefulWidget {
  const _SharpNetworkArt({
    required this.url,
    required this.size,
    required this.errorBuilder,
  });

  final String url;
  final double size;
  final ImageErrorWidgetBuilder errorBuilder;

  @override
  State<_SharpNetworkArt> createState() => _SharpNetworkArtState();
}

class _SharpNetworkArtState extends State<_SharpNetworkArt> {
  static const _maxAttempts = 8;

  int _attempt = 0;
  Timer? _retry;

  @override
  void didUpdateWidget(covariant _SharpNetworkArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _retry?.cancel();
      _retry = null;
      _attempt = 0;
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  void _scheduleRetry() {
    if (_retry != null || _attempt >= _maxAttempts) return;
    final n = _attempt + 1;
    final delayMs = math.min(2000, 500 * n);
    _retry = Timer(Duration(milliseconds: delayMs), () {
      _retry = null;
      if (!mounted) return;
      setState(() => _attempt = n);
    });
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final px = (widget.size * math.max(dpr, 2.0)).round().clamp(64, 1024);
    final assetPath = widget.url.startsWith('assets/')
        ? widget.url
        : (widget.url.startsWith('asset:')
            ? widget.url.substring('asset:'.length)
            : null);
    if (assetPath != null) {
      return ColoredBox(
        color: const Color(0xFF141414),
        child: Image.asset(
          assetPath,
          key: ValueKey(assetPath),
          width: widget.size,
          height: widget.size,
          fit: BoxFit.cover,
          alignment: Alignment.center,
          filterQuality: FilterQuality.high,
          isAntiAlias: true,
          cacheWidth: px,
          errorBuilder: widget.errorBuilder,
        ),
      );
    }
    final sep = widget.url.contains('?') ? '&' : '?';
    final url = _attempt == 0 ? widget.url : '${widget.url}${sep}r=$_attempt';
    return ColoredBox(
      color: const Color(0xFF141414),
      child: Image.network(
        url,
        key: ValueKey(url),
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        alignment: Alignment.center,
        gaplessPlayback: true,
        filterQuality: FilterQuality.high,
        isAntiAlias: true,
        // Only one cache dimension — setting both stretches non-square logos.
        cacheWidth: px,
        errorBuilder: (context, error, stack) {
          _scheduleRetry();
          return widget.errorBuilder(context, error, stack);
        },
      ),
    );
  }
}

class _Artwork extends StatefulWidget {
  const _Artwork({
    required this.state,
    this.size,
    this.hero = false,
    this.active = false,
    this.artOverride,
  });
  final MediaState state;
  final double? size;
  final bool hero;
  final bool active;
  final String? artOverride;

  @override
  State<_Artwork> createState() => _ArtworkState();
}

class _ArtworkState extends State<_Artwork> {
  String? _stickyArt;

  String? get _incomingArt {
    final override = widget.artOverride;
    if (override != null && override.isNotEmpty) return override;
    return widget.state.effectiveArt;
  }

  @override
  void initState() {
    super.initState();
    _stickyArt = _incomingArt;
  }

  @override
  void didUpdateWidget(_Artwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _incomingArt;
    if (next != null && next.isNotEmpty) {
      _stickyArt = next;
    } else if (widget.state.transport == MediaTransport.stopped) {
      _stickyArt = null;
    }
  }

  Widget _placeholder() => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              widget.state.brand == MediaBrand.sonos
                  ? Color(0xFF2A2A33)
                  : const Color(0xFF1F2A3A),
              Colors.black,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Center(
          child: Icon(
            Icons.music_note_outlined,
            color: widget.active ? LuxeColors.brass : Colors.white24,
            size: DeviceControlBar.tileGlyphSize,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final tileSize = widget.size ?? DeviceControlBar.tileIconSize;
    final radius = widget.hero ? 28.0 : DeviceControlBar.tileIconRadius;
    final borderRadius = BorderRadius.circular(radius);
    final art = _incomingArt ?? _stickyArt;

    Widget child;
    if (art != null && art.isNotEmpty) {
      child = _SharpNetworkArt(
        url: art,
        size: tileSize,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    } else {
      child = _placeholder();
    }

    if (widget.hero) {
      return ClipRRect(
        borderRadius: borderRadius,
        child: SizedBox(
          width: tileSize,
          height: tileSize,
          child: child,
        ),
      );
    }

    const rim = 1.5;
    final outerR = radius;
    final innerR = (outerR - rim).clamp(0.0, outerR);
    final rimColor = widget.active ? LuxeColors.brass : LuxeColors.line;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fillColor = widget.active
        ? LuxeColors.brass.withValues(alpha: 0.14)
        : LuxeColors.surfaceDim.withValues(alpha: isDark ? 0.7 : 0.45);

    return SizedBox(
      width: tileSize,
      height: tileSize,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(outerR),
          color: rimColor,
        ),
        child: Padding(
          padding: const EdgeInsets.all(rim),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(innerR),
            child: ColoredBox(
              color: fillColor,
              child: SizedBox.expand(child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _NowPlaying extends StatelessWidget {
  const _NowPlaying({
    required this.device,
    required this.state,
    this.revealMetadata = true,
  });
  final Device device;
  final MediaState state;
  final bool revealMetadata;

  @override
  Widget build(BuildContext context) {
    final statusLine = state.compactLine(
      revealMetadata: revealMetadata,
      l10n: context.l10n,
    );

    final hideZoneName = device.name.trim().toLowerCase() ==
        state.brand.label.toLowerCase();

    if (hideZoneName) {
      final meta = state.metaLine(revealMetadata: revealMetadata);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            statusLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _archieNowPlayingStyle(context, fontSize: 20, height: 1.15),
          ),
          const SizedBox(height: DeviceTileLayout.titleStatusGap),
          Text(
            meta.isEmpty ? ' ' : meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: meta.isEmpty ? Colors.transparent : null,
                ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(context, device.name),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        if (statusLine.isNotEmpty) ...[
          const SizedBox(height: DeviceTileLayout.titleStatusGap),
          Text(
            statusLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _archieNowPlayingStyle(
              context,
              fontSize: 16,
              color: LuxeColors.inkSoft,
              height: 1.2,
            ),
          ),
        ],
      ],
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.onTap,
    this.expand = false,
  });
  final IconData icon;
  final VoidCallback? onTap;
  final bool expand;

  @override
  Widget build(BuildContext context) => DeviceControlIconButton(
        icon: icon,
        onTap: onTap,
        expand: expand,
      );
}

class _PlayPauseButton extends StatefulWidget {
  const _PlayPauseButton({
    required this.active,
    required this.state,
    required this.onPlay,
    required this.onPause,
    this.expand = false,
  });
  final bool active;
  final MediaState state;
  final VoidCallback onPlay;
  final VoidCallback onPause;
  final bool expand;

  @override
  State<_PlayPauseButton> createState() => _PlayPauseButtonState();
}

class _PlayPauseButtonState extends State<_PlayPauseButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final icon = widget.active ? Icons.pause_rounded : Icons.play_arrow_rounded;
    final enabled = widget.state.online;
    final fill = widget.active ? LuxeColors.ink : LuxeColors.brass;
    final lit = _pressed
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.22), fill)
        : fill;

    final surface = AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      width: widget.expand ? double.infinity : DeviceControlBar.buttonSize,
      height: DeviceControlBar.buttonSize,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DeviceControlBar.buttonRadius),
        color: lit,
        boxShadow: [
          if (_pressed)
            BoxShadow(
              color: LuxeColors.brass.withValues(alpha: 0.40),
              blurRadius: 12,
              offset: Offset.zero,
            ),
          const BoxShadow(
            color: Color(0x08000000),
            blurRadius: 12,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Icon(
        icon,
        color: widget.active ? LuxeColors.onInk : Colors.white,
        size: 24,
      ),
    );

    if (!enabled) return surface;
    return PressScale(
      onTap: widget.active ? widget.onPause : widget.onPlay,
      radius: DeviceControlBar.buttonRadius,
      onPressedChanged: (v) => setState(() => _pressed = v),
      child: surface,
    );
  }
}

class _VolumeSlider extends StatefulWidget {
  const _VolumeSlider({
    required this.value,
    required this.muted,
    required this.onChanged,
    required this.onToggleMute,
    this.roomy = false,
    this.dark = false,
    this.caption,
  });

  const _VolumeSlider.dark({
    required this.value,
    required this.muted,
    required this.onChanged,
    required this.onToggleMute,
    this.caption,
  })  : roomy = false,
        dark = true;

  final double value;
  final bool muted;
  final ValueChanged<double>? onChanged;
  final VoidCallback? onToggleMute;
  final bool roomy;
  final bool dark;
  final String? caption;

  @override
  State<_VolumeSlider> createState() => _VolumeSliderState();
}

class _VolumeSliderState extends State<_VolumeSlider> {
  static const _throttle = Duration(milliseconds: 150);

  bool _dragging = false;
  double _localSlider = 0;
  Timer? _volumeThrottle;
  DateTime? _lastSendAt;
  int? _lastSentVolume;

  @override
  void initState() {
    super.initState();
    _localSlider = widget.value.clamp(0.0, 100.0);
  }

  @override
  void dispose() {
    _volumeThrottle?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(_VolumeSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging) {
      _localSlider = widget.value.clamp(0.0, 100.0);
    }
  }

  double get _displayValue =>
      widget.muted ? 0.0 : _localSlider.clamp(0.0, 100.0);

  void _emitDeviceVolume(double sliderPos) {
    final device = sliderPos.round().clamp(0, 100);
    if (_lastSentVolume == device) return;
    _lastSentVolume = device;
    _lastSendAt = DateTime.now();
    widget.onChanged?.call(device.toDouble());
  }

  void _scheduleSend(double sliderPos) {
    final now = DateTime.now();
    if (_lastSendAt == null ||
        now.difference(_lastSendAt!) >= _throttle) {
      _emitDeviceVolume(sliderPos);
      return;
    }
    _volumeThrottle?.cancel();
    final wait = _throttle - now.difference(_lastSendAt!);
    _volumeThrottle = Timer(wait, () => _emitDeviceVolume(_localSlider));
  }

  void _onDragStart(double sliderPos) {
    _lastSentVolume = null;
    setState(() {
      _dragging = true;
      _localSlider = sliderPos;
    });
    _emitDeviceVolume(sliderPos);
  }

  void _onDragUpdate(double sliderPos) {
    setState(() => _localSlider = sliderPos);
    _scheduleSend(sliderPos);
  }

  void _onDragEnd(double sliderPos) {
    _volumeThrottle?.cancel();
    _emitDeviceVolume(sliderPos);
    setState(() {
      _dragging = false;
      _localSlider = sliderPos;
    });
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    // Slightly larger volume glyphs on the web/desktop layout.
    final bigDark = widget.dark && !context.isPhone;
    final muteIcon = widget.dark
        ? (widget.muted
            ? Icons.volume_off_rounded
            : Icons.volume_down_rounded)
        : (widget.muted
            ? Icons.volume_off_rounded
            : Icons.volume_up_rounded);

    final thumbRadius = widget.roomy ? 10.0 : 8.0;

    final sliderTheme = widget.dark
        ? SliderTheme.of(context).copyWith(
            trackHeight: 4,
            activeTrackColor: LuxeColors.brassGlow,
            inactiveTrackColor: Colors.white12,
            thumbColor: Colors.white,
            overlayShape: RoundSliderOverlayShape(overlayRadius: thumbRadius + 8),
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: thumbRadius),
          )
        : SliderTheme.of(context).copyWith(
            trackHeight: widget.roomy ? 4 : 3,
            activeTrackColor: LuxeColors.brass,
            inactiveTrackColor: LuxeColors.line,
            thumbColor: LuxeColors.brass,
            overlayShape: RoundSliderOverlayShape(overlayRadius: thumbRadius + 8),
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: thumbRadius),
          );

    final row = Row(
      children: [
        GestureDetector(
          onTap: widget.onToggleMute,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: EdgeInsets.all(6),
            child: Icon(
              muteIcon,
              color: widget.dark
                  ? Colors.white70
                  : (enabled ? LuxeColors.inkSoft : LuxeColors.inkFaint),
              size: bigDark ? 36 : (widget.dark ? 30 : (widget.roomy ? 28 : 26)),
            ),
          ),
        ),
        SizedBox(width: widget.dark ? 10 : (widget.roomy ? 4 : 6)),
        Expanded(
          child: SizedBox(
            height: widget.roomy ? 44 : 40,
            child: Center(
              child: SliderTheme(
                data: sliderTheme,
                child: Slider(
                  value: _displayValue,
                  min: 0,
                  max: 100,
                  onChangeStart: enabled ? _onDragStart : null,
                  onChanged: enabled ? _onDragUpdate : null,
                  onChangeEnd: enabled ? _onDragEnd : null,
                ),
              ),
            ),
          ),
        ),
        if (widget.dark) ...[
          const SizedBox(width: 10),
          Icon(Icons.volume_up_rounded,
              color: Colors.white70, size: bigDark ? 32 : 26),
        ],
      ],
    );

    final caption = widget.caption?.trim();
    if (caption == null || caption.isEmpty) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 2),
          child: Text(
            caption,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: widget.dark ? Colors.white54 : LuxeColors.inkSoft,
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
        row,
      ],
    );
  }
}

/* ---------------------- Dark-mode full-screen bits -------------------- */

class _DarkCtl extends StatefulWidget {
  const _DarkCtl({
    required this.icon,
    required this.onTap,
    required this.size,
    this.accent = false,
  });
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final bool accent;

  @override
  State<_DarkCtl> createState() => _DarkCtlState();
}

class _DarkCtlState extends State<_DarkCtl> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final disabled = widget.onTap == null;
    final lit = _pressed && !disabled;
    final fill = lit
        ? Color.alphaBlend(
            LuxeColors.brass.withValues(alpha: 0.28),
            LuxeColors.surfaceDarkElev,
          )
        : widget.accent
            ? LuxeColors.brass.withValues(alpha: 0.2)
            : LuxeColors.surfaceDarkElev;
    final rim = lit
        ? LuxeColors.brass.withValues(alpha: 0.7)
        : widget.accent
            ? LuxeColors.brass.withValues(alpha: 0.5)
            : Colors.white12;
    final iconColor = disabled
        ? Colors.white24
        : (lit || widget.accent ? LuxeColors.brass : Colors.white);

    final surface = AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.size * 0.28),
        color: fill,
        border: Border.all(color: rim),
        boxShadow: lit
            ? [
                BoxShadow(
                  color: LuxeColors.brass.withValues(alpha: 0.40),
                  blurRadius: 12,
                  offset: Offset.zero,
                ),
              ]
            : null,
      ),
      child: Icon(
        widget.icon,
        color: iconColor,
        size: widget.size * 0.44,
      ),
    );

    if (disabled) return surface;
    return PressScale(
      onTap: widget.onTap!,
      radius: widget.size * 0.28,
      onPressedChanged: (v) => setState(() => _pressed = v),
      child: surface,
    );
  }
}

class _PlayerGroupCtl extends StatelessWidget {
  const _PlayerGroupCtl({
    required this.grouped,
    required this.extraCount,
    required this.onTap,
  });

  final bool grouped;
  final int extraCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ctl = _DarkCtl(
      icon: grouped ? Icons.link_rounded : Icons.link_off_rounded,
      size: _playerCtlSize,
      accent: grouped,
      onTap: onTap,
    );
    if (extraCount <= 0) return ctl;

    return SizedBox(
      width: _playerCtlSize,
      height: _playerCtlSize,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ctl,
          Positioned(
            right: -2,
            top: -2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: LuxeColors.brass,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '+$extraCount',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  height: 1.2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BigPlayPause extends StatefulWidget {
  const _BigPlayPause({
    required this.active,
    required this.state,
    required this.onPlay,
    required this.onPause,
  });
  final bool active;
  final MediaState state;
  final VoidCallback onPlay;
  final VoidCallback onPause;

  @override
  State<_BigPlayPause> createState() => _BigPlayPauseState();
}

class _BigPlayPauseState extends State<_BigPlayPause> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final icon = widget.active ? Icons.pause_rounded : Icons.play_arrow_rounded;
    final enabled = widget.state.online;
    final fill = _pressed
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.22), LuxeColors.brass)
        : LuxeColors.brass;

    final surface = AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      width: 84,
      height: 84,
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        color: fill,
        boxShadow: [
          if (_pressed)
            BoxShadow(
              color: LuxeColors.brass.withValues(alpha: 0.55),
              blurRadius: 18,
              offset: Offset.zero,
            ),
          ...LuxeShadows.brassGlow,
        ],
      ),
      child: Icon(icon, color: Colors.white, size: 42),
    );

    if (!enabled) return surface;
    return PressScale(
      onTap: widget.active ? widget.onPause : widget.onPlay,
      radius: 22,
      onPressedChanged: (v) => setState(() => _pressed = v),
      child: surface,
    );
  }
}

class _Activities extends StatelessWidget {
  const _Activities({
    required this.activities,
    required this.activeIds,
    required this.onTap,
    this.pendingId,
  });

  final List<MediaActivity> activities;
  final List<String> activeIds;
  final ValueChanged<MediaActivity>? onTap;
  final String? pendingId;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, 'ACTIVITEITEN'),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Colors.white60,
                ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              primary: false,
              itemCount: activities.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                final activity = activities[i];
                final active = activeIds.contains(activity.id);
                final loading = pendingId == activity.id;
                return _ActivityChip(
                  label: activity.name,
                  active: active,
                  loading: loading,
                  onTap: onTap == null ? null : () => onTap!(activity),
                );
              },
            ),
          ),
        ],
      );
}

class _ActivityChip extends StatelessWidget {
  const _ActivityChip({
    required this.label,
    required this.active,
    required this.loading,
    required this.onTap,
  });

  final String label;
  final bool active;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fg = active ? LuxeColors.ink : Colors.white;
    return Material(
      color: active ? LuxeColors.brass : Colors.white12,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: loading ? null : onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading) ...[
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: fg,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: fg,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Presets extends StatelessWidget {
  const _Presets({
    required this.presets,
    required this.onTap,
    this.pendingId,
  });
  final List<MediaPreset> presets;
  final ValueChanged<MediaPreset> onTap;
  final String? pendingId;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, 'FAVORIETEN'),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Colors.white60,
                ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 108,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              primary: false,
              itemCount: presets.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _PresetCard(
                preset: presets[i],
                loading: pendingId == presets[i].id,
                dimmed: pendingId != null && pendingId != presets[i].id,
                onTap: () => onTap(presets[i]),
              ),
            ),
          ),
        ],
      );
}

class _PresetCard extends StatefulWidget {
  const _PresetCard({
    required this.preset,
    required this.onTap,
    this.loading = false,
    this.dimmed = false,
  });
  final MediaPreset preset;
  final VoidCallback onTap;
  final bool loading;
  final bool dimmed;

  @override
  State<_PresetCard> createState() => _PresetCardState();
}

class _PresetCardState extends State<_PresetCard> {
  bool _pressed = false;

  /// Guess the content type from the URI for a meaningful fallback icon.
  IconData get _fallbackIcon {
    final u = widget.preset.uri ?? '';
    if (u.contains('radio') || u.contains('stream') || u.contains('x-sonosapi-stream')) {
      return Icons.radio_rounded;
    }
    if (u.contains('spotify') || u.contains('x-sonos-spotify')) {
      return Icons.music_note_rounded;
    }
    return Icons.star_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final rawImg = widget.preset.image;
    // Resolve relative proxy paths (e.g. /api/media-art?u=...) to absolute URLs.
    final img = (rawImg != null && rawImg.startsWith('/'))
        ? '$apiBase$rawImg'
        : rawImg;
    final highlighted = widget.loading || _pressed;
    final Widget artwork = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        alignment: Alignment.center,
        children: [
          img != null && img.isNotEmpty
              ? _SharpNetworkArt(
                  url: img,
                  size: _presetArtSize,
                  errorBuilder: (_, __, ___) => _placeholder,
                )
              : _placeholder,
          if (widget.loading)
            Container(
              width: _presetArtSize,
              height: _presetArtSize,
              color: Colors.black45,
              child: const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    return GestureDetector(
      onTap: widget.dimmed ? null : widget.onTap,
      onTapDown: widget.dimmed || widget.loading
          ? null
          : (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.93 : 1.0,
        duration: Duration(milliseconds: 100),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 120),
          opacity: widget.dimmed ? 0.45 : 1,
          child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          width: 180,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: highlighted
                ? LuxeColors.brass.withValues(alpha: 0.18)
                : LuxeColors.surfaceDarkElev,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: highlighted
                  ? LuxeColors.brass.withValues(alpha: 0.55)
                  : Colors.white12,
            ),
          ),
          child: Row(
            children: [
              artwork,
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.preset.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w500,
                      fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  Widget get _placeholder => Container(
        width: _presetArtSize,
        height: _presetArtSize,
        color: Colors.white10,
        child: Icon(_fallbackIcon, color: Colors.white38, size: 28),
      );
}

/* --------------------------------------------------------------------- */
/*  Zone group button + sheet                                            */
/* --------------------------------------------------------------------- */

class _GroupButton extends StatelessWidget {
  const _GroupButton({
    required this.device,
    required this.state,
    required this.allSameZones,
    required this.api,
  });
  final Device device;
  final MediaState state;
  final List<Device> allSameZones;
  final MediaApi api;

  @override
  Widget build(BuildContext context) {
    final grouped = state.groupRole.isGrouped;
    // Number of OTHER zones in the group (same for coordinator and member).
    final memberCount = state.groupRole == MediaGroupRole.coordinator
        ? state.groupMemberIds.length
        : (state.groupRole == MediaGroupRole.member ? 1 : 0);
    final showCount = grouped && memberCount > 0;

    void openSheet() => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.transparent,
          builder: (_) => _AudioGroupSheet(
            coordinator: device,
            allSameZones: allSameZones,
            api: api,
          ),
        );

    if (!showCount) {
      return DeviceControlSquare.icon(
        icon: grouped ? Icons.link_rounded : Icons.link_off_rounded,
        active: grouped,
        onTap: openSheet,
      );
    }

    return DeviceControlSquare(
      active: grouped,
      onTap: openSheet,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.link_rounded,
            size: DeviceControlIcons.size,
            color: LuxeColors.brass,
          ),
          SizedBox(height: 2),
          Text(
            '+$memberCount',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: LuxeColors.brass,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Sheet that lets the user manage which zones play in sync with [coordinator].
/// The coordinator is always the currently PLAYING zone whose koppelen-button
/// was tapped.  All other same-brand zones (playing or not) appear as
/// checkboxes.  Checking adds them to the group; unchecking removes them.
///
/// Special case â€” "coordinator handoff":
/// If the coordinator itself is unchecked while other zones are still checked,
/// the first remaining checked zone becomes the new coordinator so music
/// doesn't stop.
class _AudioGroupSheet extends ConsumerStatefulWidget {
  const _AudioGroupSheet({
    required this.coordinator,
    required this.allSameZones,
    required this.api,
  });
  final Device coordinator;
  final List<Device> allSameZones;
  final MediaApi api;

  @override
  ConsumerState<_AudioGroupSheet> createState() => _AudioGroupSheetState();
}

class _AudioGroupSheetState extends ConsumerState<_AudioGroupSheet> {
  /// Tracks which zone IDs are currently checked (in the group).
  /// Initialised from current MediaState on first build.
  Set<String>? _checked; // null = not yet initialised

  Set<String> _initChecked(Map<String, MediaState> mediaStates) {
    final myState = mediaStates[widget.coordinator.id];
    final checked = <String>{widget.coordinator.id}; // coordinator itself always ON
    if (myState == null) return checked;
    // Add existing members
    for (final id in myState.groupMemberIds) {
      checked.add(id);
    }
    // Also check if this zone is a member (someone else is coordinator)
    if (myState.groupRole == MediaGroupRole.member &&
        myState.groupCoordinatorId != null) {
      checked.add(myState.groupCoordinatorId!);
    }
    return checked;
  }

  Future<void> _toggle(String zoneId, bool nowChecked) async {
    final mediaStates = ref.read(mediaStateProvider);
    final currentChecked = Set<String>.from(_checked!);

    if (nowChecked) {
      // Add zone to group: zone joins the coordinator's group.
      currentChecked.add(zoneId);
      setState(() => _checked = currentChecked);
      await widget.api.groupJoin(zoneId, widget.coordinator.id);
    } else {
      // Remove zone from group.
      currentChecked.remove(zoneId);

      // Special case: coordinator itself is being unchecked.
      if (zoneId == widget.coordinator.id) {
        setState(() => _checked = currentChecked);
        // Coordinator leaves â€” Sonos hardware automatically promotes the first
        // remaining member. We only need to call groupLeave on the coordinator;
        // the backend/hardware handles the remaining zones.
        await widget.api.groupLeave(widget.coordinator.id);
        if (mounted) Navigator.of(context).pop();
        return;
      }

      setState(() => _checked = currentChecked);
      await widget.api.groupLeave(zoneId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mediaStates = ref.watch(mediaStateProvider);

    // Initialise on first build.
    _checked ??= _initChecked(mediaStates);

    // All zones in the sheet: coordinator first, then the rest.
    final allZones = [
      widget.coordinator,
      ...widget.allSameZones.where((z) => z.id != widget.coordinator.id),
    ];

    return Container(
      margin: EdgeInsets.fromLTRB(12, 0, 12, 12),
      decoration: BoxDecoration(
        color: LuxeColors.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: LuxeColors.ink.withValues(alpha: 0.08)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: 8),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: LuxeColors.ink.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, 18, 24, 10),
            child: Row(
              children: [
                Icon(Icons.link_rounded, color: LuxeColors.brass, size: 20),
                SizedBox(width: 10),
                Text(
                  tr(context, 'Zones koppelen'),
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: LuxeColors.ink.withValues(alpha: 0.08)),
          ...allZones.map((zone) {
            final zState = mediaStates[zone.id];
            final isPlaying = zState != null && zState.transport.isActive;
            final checked = _checked!.contains(zone.id);

            return CheckboxListTile(
              value: checked,
              onChanged: (v) => _toggle(zone.id, v ?? false),
              activeColor: LuxeColors.brass,
              checkColor: Colors.white,
              side: BorderSide(
                  color: LuxeColors.ink.withValues(alpha: 0.25), width: 1.5),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(context, zone.name),
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w500),
                    ),
                  ),
                  if (isPlaying) ...[
                    SizedBox(width: 8),
                    Icon(Icons.play_arrow_rounded,
                        size: 16, color: LuxeColors.brass),
                  ],
                ],
              ),
              subtitle: zState != null && zState.cleanTitle != null
                  ? Text(
                      zState.cleanTitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: LuxeColors.inkSoft,
                          ),
                    )
                  : null,
            );
          }),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
