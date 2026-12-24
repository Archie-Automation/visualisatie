import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api.dart';
import '../../camera_api.dart';
import '../../server_route.dart';
import '../../demo/demo_camera_view.dart';
import '../../demo/demo_session.dart';
import '../../media_ice.dart';
import '../../models.dart';
import '../../tr.dart';
import '../responsive_platform.dart';
import 'camera_player.dart';
import 'camera_snapshot.dart';
import 'webrtc_camera_player.dart';

/// Single-camera live view.
///
/// Snelheid: HLS start meteen (ook remote). WebRTC komt eroverheen zodra er
/// bewegende frames zijn; dan stopt HLS. Buitenshuis alleen via TURN. iPhone en iPad in de
/// browser slaan WebRTC over: Safari geeft zonder microfoon geen LAN-adres,
/// en dit beeld is alleen kijken. Warm + retries op de achtergrond. Tik om
/// opnieuw bij totale mislukking.
///
/// Ook bruikbaar voor intercom-preview: [snapshotKind] + [signallingPath]
/// + [hlsUrlOverride].
class CameraLivePlayer extends ConsumerStatefulWidget {
  const CameraLivePlayer({
    super.key,
    required this.info,
    this.fit = BoxFit.cover,
    this.expand = false,
    this.onIntrinsicAspect,
    this.snapshotKind = SnapshotKind.camera,
    this.signallingPath,
    this.hlsUrlOverride,
  });

  final CameraInfo info;
  final BoxFit fit;
  final bool expand;
  final ValueChanged<double>? onIntrinsicAspect;
  final SnapshotKind snapshotKind;
  final String? signallingPath;
  final String? hlsUrlOverride;

  @override
  ConsumerState<CameraLivePlayer> createState() => _CameraLivePlayerState();
}

class _CameraLivePlayerState extends ConsumerState<CameraLivePlayer> {
  /// WebRTC levert bewegende frames → HLS mag weg.
  bool _webrtcLive = false;
  /// WebRTC opgegeven → blijf op HLS.
  bool _webrtcGaveUp = false;
  bool _hlsFailed = false;
  int _hlsGen = 0;
  int _hlsAttempt = 0;
  static const _maxHlsAttempts = 3;

  /// Buitenshuis alleen WebRTC als de server een TURN-relay meldt.
  bool _remoteTurn = false;

  @override
  void initState() {
    super.initState();
    _warm();
    _probeRemoteTurn();
  }

  Future<void> _probeRemoteTurn() async {
    if (!_offLan || _remoteTurn) return;
    final servers = await fetchIceServers(token: ref.read(authProvider).token);
    if (!mounted || !hasTurnRelay(servers)) return;
    setState(() {
      _remoteTurn = true;
      _webrtcGaveUp = false;
    });
  }

  @override
  void didUpdateWidget(covariant CameraLivePlayer old) {
    super.didUpdateWidget(old);
    if (old.info.id != widget.info.id ||
        old.signallingPath != widget.signallingPath ||
        old.hlsUrlOverride != widget.hlsUrlOverride) {
      _resetPipeline();
      _warm();
    }
  }

  void _resetPipeline() {
    _webrtcLive = false;
    _webrtcGaveUp = !_canTryWebRtc;
    _hlsFailed = false;
    _hlsGen = 0;
    _hlsAttempt = 0;
  }

  Future<void> _warm() async {
    final token = ref.read(authProvider).token;
    final path = _signallingPath;
    try {
      if (path.startsWith('intercoms/')) {
        final id = path.substring('intercoms/'.length);
        await warmIntercomStream(intercomId: id, token: token);
      } else {
        await warmCameraStream(cameraId: widget.info.id, token: token);
      }
    } catch (_) {}
  }

  void _onWebRtcLive() {
    if (!mounted || _webrtcLive) return;
    setState(() {
      _webrtcLive = true;
      _webrtcGaveUp = false;
    });
  }

  void _onWebRtcFailed() {
    if (!mounted) return;
    setState(() {
      // Ook na een live-WebRTC die wegvalt: anders blijft het laatste frame
      // staan zonder dat HLS het overneemt.
      final wasLive = _webrtcLive;
      _webrtcLive = false;
      _webrtcGaveUp = true;
      // HLS kan al opgegeven zijn terwijl WebRTC nog liep. Dan nog één
      // verse poging, anders blijft alleen de poster staan.
      if (wasLive || _hlsFailed) {
        _hlsFailed = false;
        _hlsAttempt = wasLive ? 0 : _maxHlsAttempts - 1;
        _hlsGen++;
      }
    });
  }

  void _onHlsFailed() {
    if (!mounted || _webrtcLive) return;
    if (_hlsAttempt + 1 < _maxHlsAttempts) {
      setState(() {
        _hlsAttempt++;
        _hlsGen++;
        _hlsFailed = false;
      });
      return;
    }
    setState(() => _hlsFailed = true);
  }

  void _retryAll() {
    if (!mounted) return;
    setState(_resetPipeline);
    _warm();
  }

  bool get _offLan {
    if (kIsWeb) {
      final host = Uri.base.host.toLowerCase();
      if (host == 'localhost' || host == '127.0.0.1') return false;
      if (RegExp(r'^192\.168\.\d{1,3}\.\d{1,3}$').hasMatch(host)) return false;
      if (RegExp(r'^172\.(1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3}$')
          .hasMatch(host)) {
        return false;
      }
      final ten = RegExp(r'^10\.(\d{1,3})\.\d{1,3}\.\d{1,3}$').firstMatch(host);
      if (ten != null && ten.group(1) != '80') return false;
      return true;
    }
    return activeRoute == RouteKind.remote;
  }

  bool get _canTryWebRtc =>
      widget.info.webrtcUrl.isNotEmpty &&
      !isIosWebUserAgent &&
      (!_offLan || _remoteTurn);

  String get _effectiveHlsUrl {
    final override = widget.hlsUrlOverride?.trim();
    if (override != null && override.isNotEmpty) return override;
    return '$apiBase/api/cameras/${widget.info.id}/hls.m3u8';
  }

  String get _signallingPath =>
      widget.signallingPath?.trim().isNotEmpty == true
          ? widget.signallingPath!.trim()
          : 'cameras/${widget.info.id}';

  bool get _wantHls =>
      _effectiveHlsUrl.isNotEmpty && !_webrtcLive && !_hlsFailed;

  bool get _wantWebRtc => _canTryWebRtc && !_webrtcGaveUp;

  bool get _totalFail =>
      !_wantHls && !_wantWebRtc && (_hlsFailed || !_canTryWebRtc);

  @override
  Widget build(BuildContext context) {
    if (isDemoToken(ref.watch(authProvider.select((auth) => auth.token)))) {
      final doorStation = ref.watch(configProvider).maybeWhen(
            data: (cfg) =>
                cfg.deviceById(widget.info.id)?.type == DeviceType.intercom,
            orElse: () => false,
          );
      return DemoCameraView(
        label: widget.info.name,
        seed: widget.info.id,
        expand: widget.expand,
        aspectRatio: widget.info.aspectRatio,
        doorStation: doorStation,
      );
    }

    final hlsUrl = _hlsGen == 0
        ? _effectiveHlsUrl
        : '$_effectiveHlsUrl${_effectiveHlsUrl.contains('?') ? '&' : '?'}r=$_hlsGen';

    final layers = <Widget>[
      CameraSnapshot(
        cameraId: widget.info.id,
        aspectRatio: widget.info.aspectRatio,
        fit: widget.fit,
        expand: true,
        showLiveBadge: false,
        radius: 0,
        kind: widget.snapshotKind,
        refresh: const Duration(days: 365),
        onIntrinsicAspect: widget.onIntrinsicAspect,
      ),
      if (_wantHls)
        CameraPlayer(
          key: ValueKey('hls-$hlsUrl'),
          hlsUrl: hlsUrl,
          aspectRatio: widget.info.aspectRatio,
          muted: true,
          fit: widget.fit,
          expand: true,
          poster: true,
          // Zonder WebRTC: LIVE-badge op HLS. Anders neemt WebRTC die over.
          showLiveBadge: !_wantWebRtc,
          onIntrinsicAspect: widget.onIntrinsicAspect,
          onFailed: _onHlsFailed,
        ),
      if (_wantWebRtc)
        WebRTCCameraPlayer(
          key: ValueKey('webrtc-$_signallingPath'),
          signallingPath: _signallingPath,
          aspectRatio: widget.info.aspectRatio,
          fit: widget.fit,
          expand: true,
          opaqueBackground: false,
          videoOnly: true,
          maxAttempts: 2,
          connectTimeout: const Duration(seconds: 10),
          onFailed: _onWebRtcFailed,
          onLive: _onWebRtcLive,
          onIntrinsicAspect: widget.onIntrinsicAspect,
        ),
      if (_totalFail)
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: _retryAll,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.videocam_off_outlined,
                    color: Colors.white70,
                    size: 36,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    tr(context, 'Tik om opnieuw te laden'),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ];

    final picture = Stack(fit: StackFit.expand, children: layers);
    if (widget.expand) return picture;
    return AspectRatio(
      aspectRatio: widget.info.aspectRatio,
      child: picture,
    );
  }
}
