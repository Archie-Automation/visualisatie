import 'package:flutter/material.dart';
import '../l10n_ext.dart';
import '../tr.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api.dart';
import '../camera_api.dart';
import '../kiosk_system_ui.dart';
import '../models.dart';
import '../theme.dart';
import 'app_nav.dart';
import 'widgets/back_pill.dart';
import 'widgets/camera_snapshot.dart';
import 'widgets/camera_stream_body.dart';
import 'widgets/function_screen_header.dart';
import 'widgets/live_video_stage.dart';
import 'widgets/luxe_backdrop.dart';

void _restoreSystemUi() {
  if (isAndroidKioskTarget) {
    applyAndroidKioskSystemUi();
  } else {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
}

/// All surveillance cameras: one main live stream and a thumbnail strip.
class CamerasOverviewScreen extends ConsumerStatefulWidget {
  const CamerasOverviewScreen({super.key, this.initialCameraId});

  /// Deep-link from favourite tile; must match a configured camera id.
  final String? initialCameraId;

  @override
  ConsumerState<CamerasOverviewScreen> createState() =>
      _CamerasOverviewScreenState();
}

class _CamerasOverviewScreenState extends ConsumerState<CamerasOverviewScreen> {
  String? _selectedId;
  final Map<String, GlobalKey> _liveStageKeys = {};
  /// Warm producers zodra de strip zichtbaar is (remote + LAN).
  bool _didPrefetchWarms = false;

  /// Zelfde element bij kantelen. Een nieuwe key per camera, zodat wisselen
  /// wél een nieuwe verbinding opent.
  GlobalKey _liveStageKey(String id) =>
      _liveStageKeys.putIfAbsent(id, GlobalKey.new);

  String _resolveSelectedId(List<Device> cameras) {
    final pick = _selectedId;
    if (pick != null && cameras.any((d) => d.id == pick)) return pick;
    final want = widget.initialCameraId;
    if (want != null && cameras.any((d) => d.id == want)) {
      _selectedId = want;
      return want;
    }
    final first = cameras.first.id;
    _selectedId = first;
    return first;
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);
  }

  @override
  void dispose() {
    _restoreSystemUi();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(configProvider);

    return cfg.when(
      loading: () => Scaffold(
        backgroundColor: Colors.transparent,
        body: LuxeBackdrop(
          child: Column(
            children: [
              FunctionScreenHeader(
                onBack: () => appBack(context),
                title: tr(context, "Camera's"),
              ),
              const Expanded(
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
          ),
        ),
      ),
      error: (e, _) => Scaffold(
        backgroundColor: Colors.transparent,
        body: LuxeBackdrop(
          child: Column(
            children: [
              FunctionScreenHeader(
                onBack: () => appBack(context),
                title: tr(context, "Camera's"),
              ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '${tr(context, 'Configuratie laden mislukt:')}\n$e',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: LuxeColors.inkSoft),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      data: (c) {
        final cameras = List<Device>.from(c.camerasOverview);
        if (cameras.isEmpty) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            body: LuxeBackdrop(
              child: Column(
                children: [
                  FunctionScreenHeader(
                    onBack: () => appBack(context),
                    title: context.l10n.camerasTitle,
                  ),
                  Expanded(
                    child: Center(child: Text(context.l10n.camerasEmpty)),
                  ),
                ],
              ),
            ),
          );
        }

        final selId = _resolveSelectedId(cameras);
        final selectedDevice =
            cameras.firstWhere((d) => d.id == selId, orElse: () => cameras.first);

        if (!_didPrefetchWarms) {
          _didPrefetchWarms = true;
          final ids = cameras.map((d) => d.id).toList();
          final token = ref.read(authProvider).token;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            prefetchCameraWarms(cameraIds: ids, token: token);
          });
        }

        return OrientationBuilder(
          builder: (context, orientation) {
            final size = MediaQuery.of(context).size;
            // Only use the fullscreen landscape mode on phones (narrow screens).
            // On tablets and desktop the shortest side is >= 600dp, so we always
            // use the normal portrait layout there regardless of orientation.
            final isPhone = size.shortestSide < 600;
            final isLandscape =
                isPhone && orientation == Orientation.landscape;

            // Hide / restore system bars based on orientation (phones only)
            if (isLandscape) {
              SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
            } else {
              _restoreSystemUi();
            }

            final info = CameraInfo.fromDevice(selectedDevice);
            final stage = LiveVideoHuggingStage(
              key: _liveStageKey(info.id),
              identity: info.id,
              fallbackAspect: info.aspectRatio,
              builder: (onAspect) => CameraLivePlayer(
                info: info,
                fit: BoxFit.cover,
                expand: true,
                onIntrinsicAspect: onAspect,
              ),
            );

            if (isLandscape) {
              return _FullscreenCameraView(
                deviceName: selectedDevice.name,
                onBack: () {
                  _restoreSystemUi();
                  appBack(context);
                },
                child: stage,
              );
            }

            // ── Portrait layout ────────────────────────────────────────────
            return Scaffold(
              backgroundColor: Colors.transparent,
              body: LuxeBackdrop(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FunctionScreenHeader(
                      onBack: () => appBack(context),
                      title: tr(context, selectedDevice.name),
                      subtitle: tr(context, "Camera's"),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                        child: stage,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                      child: SafeArea(
                        top: false,
                        child: Center(
                          child: FractionallySizedBox(
                            widthFactor: kLiveVideoStageFactor,
                            child: LuxeRimBox(
                              radius: 28,
                              rimWidth: 1.25,
                              fillColor: LuxeColors.surface.withValues(
                                alpha: Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? 0.28
                                    : 0.18,
                              ),
                              rimColor: Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? LuxeColors.line
                                  : LuxeBorders.solid(
                                      LuxeColors.ink.withValues(alpha: 0.22),
                                    ),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 14),
                              child: SizedBox(
                                height: 108,
                                width: double.infinity,
                                child: _CameraThumbBar(
                                  cameras: cameras,
                                  selectedId: selId,
                                  onSelect: (id) {
                                    if (_selectedId == id) return;
                                    setState(() => _selectedId = id);
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Volledig scherm camera-weergave voor landscape modus.
class _FullscreenCameraView extends StatelessWidget {
  const _FullscreenCameraView({
    required this.deviceName,
    required this.onBack,
    required this.child,
  });

  final String deviceName;
  final VoidCallback onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LuxeBackdrop(
        child: Stack(
          children: [
            Positioned.fill(child: child),
            Positioned(
              top: 0,
              left: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
                  child: BackPill(onTap: onBack),
                ),
              ),
            ),
            Positioned(
              bottom: 16,
              right: 16,
              child: SafeArea(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: Colors.black.withValues(alpha: 0.5),
                  ),
                  child: Text(
                    deviceName,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CameraThumbBar extends StatelessWidget {
  const _CameraThumbBar({
    required this.cameras,
    required this.selectedId,
    required this.onSelect,
  });

  final List<Device> cameras;
  final String selectedId;
  final ValueChanged<String> onSelect;

  static const _itemW = 120.0;
  static const _gap = 10.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final n = cameras.length;
        final needed = n * _itemW + (n > 1 ? (n - 1) * _gap : 0);
        final scroll = needed > constraints.maxWidth + 0.5;

        Widget thumb(Device d) => _ThumbStripItem(
              device: d,
              selected: d.id == selectedId,
              onTap: () => onSelect(d.id),
            );

        if (!scroll) {
          return Row(
            mainAxisAlignment: n <= 2
                ? MainAxisAlignment.center
                : MainAxisAlignment.spaceEvenly,
            children: [
              for (var i = 0; i < n; i++) ...[
                if (i > 0 && n <= 2) const SizedBox(width: _gap),
                thumb(cameras[i]),
              ],
            ],
          );
        }

        return ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: n,
          separatorBuilder: (_, __) => const SizedBox(width: _gap),
          itemBuilder: (context, i) => thumb(cameras[i]),
        );
      },
    );
  }
}

class _ThumbStripItem extends StatelessWidget {
  const _ThumbStripItem({
    required this.device,
    required this.selected,
    required this.onTap,
  });

  final Device device;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: _CameraThumbBar._itemW,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CameraSnapshot(
                      cameraId: device.id,
                      aspectRatio: 16 / 9,
                      fit: BoxFit.cover,
                      expand: true,
                      radius: 0,
                      showLiveBadge: false,
                      refresh: const Duration(seconds: 10),
                    ),
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: selected
                                ? LuxeColors.brass
                                : LuxeColors.line,
                            width: selected ? 2 : 1,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr(context, device.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: selected ? LuxeColors.brass : LuxeColors.inkSoft,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
