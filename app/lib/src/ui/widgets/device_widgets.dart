import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../tr.dart';
import '../../l10n_ext.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ac_fan_speed.dart';
import '../../ac_mode_config.dart';
import '../../device_control_specs.dart';
import '../../api.dart';
import '../../door_release.dart';
import '../../lutron_levels.dart';
import '../../camera_api.dart';
import '../../fireplace_status.dart';
import '../../fireplace_step_ranges.dart';
import '../../fireplace_virtual.dart';
import '../../hvac_switch_lock.dart';
import '../../melding_active.dart';
import '../../melding_alert_sound.dart';
import '../../models.dart';
import '../../pending_door_action.dart';
import '../../wtw_logic.dart';
import '../../shading_subtype_glyph.dart';
import '../../rgb_color_favorites.dart';
import '../../room_control_category.dart';
import '../../theme.dart';
import '../app_nav.dart';
import '../responsive.dart';
import 'camera_snapshot.dart';
import 'campfire_icon.dart';
import 'confirm_dialog.dart';
import 'device_card_scale.dart';
import 'device_control_panel.dart';
import 'device_tile_shell.dart';
import 'heater_icon.dart';
import 'rgb_favorite_colors.dart';
import 'rgb_pickers.dart';
import 'tunable_white_icon.dart';
import 'glass_card.dart';
import 'media_tile.dart';

/// Factory: pick the correct luxe widget per device type.
Widget deviceWidget(Device d) => DeviceCardListItem(
      child: switch (d.type) {
      DeviceType.lightSwitch => LightSwitchTile(device: d),
      DeviceType.switchActuator => LightSwitchTile(device: d),
      DeviceType.lightDimmer => LightDimmerTile(device: d),
      DeviceType.rgbwWw => RgbwWwTile(device: d),
      DeviceType.shading => ShadingTile(device: d),
      DeviceType.positionActuator => ShadingTile(device: d),
      DeviceType.climate => ClimateTile(device: d),
      DeviceType.mediaSonos => MediaTile(device: d),
      DeviceType.mediaBluesound => MediaTile(device: d),
      DeviceType.mediaHeos => MediaTile(device: d),
      DeviceType.camera => CameraTile(device: d),
      DeviceType.intercom => IntercomTile(device: d),
      DeviceType.fireplace => FireplaceTile(device: d),
      DeviceType.ac => AcTile(device: d),
      DeviceType.fan => FanTile(device: d),
      DeviceType.universal => UniversalTile(device: d),
      DeviceType.wtw => WtwTile(device: d),
      DeviceType.melding => MeldingTile(device: d),
      DeviceType.lutronHomeworks => LutronHomeworksTile(device: d),
      DeviceType.unknown => _Placeholder(name: d.name, hint: 'Onbekend type'),
    },
    );

/* --------------------------------------------------------------------- */
/*  Base shell — see [DeviceTileShell] in device_tile_shell.dart         */
/* --------------------------------------------------------------------- */

/* --------------------------------------------------------------------- */
/*  Light switch / dimmer — gedeelde header                              */
/* --------------------------------------------------------------------- */

class _LightTileHeader extends StatelessWidget {
  const _LightTileHeader({
    required this.name,
    required this.status,
    required this.on,
    required this.onChanged,
    this.icon,
    this.iconKey,
  });

  final String name;
  final String status;
  final bool on;
  final ValueChanged<bool> onChanged;
  /// Vast icoon (lamp). Bij schakelaar: [iconKey] uit de config.
  final IconData? icon;
  final String? iconKey;

  @override
  Widget build(BuildContext context) {
    final glyphSize = DeviceCardScale.glyphSize(context);
    final color = on ? LuxeColors.brass : LuxeColors.ink;
    final key = iconKey;
    final data = icon ??
        (key != null ? universalIconData(key) : Icons.lightbulb_outline);
    final glyph = key == null
        ? null
        : (universalIconGlyph(key, size: glyphSize, color: color) ??
            iconWidgetForData(data, size: glyphSize, color: color));
    return DeviceTileLayout.headerRow(
      context: context,
      leading: DeviceTileIconBadge(
        icon: glyph == null ? data : null,
        glyph: glyph,
        active: on,
        onTap: () => onChanged(!on),
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr(context, name), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: DeviceTileLayout.titleStatusGap),
          Text(status, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
      trailing: DeviceTileLayout.trailingSwitch(
        context: context,
        value: on,
        onChanged: onChanged,
      ),
    );
  }
}

class LightSwitchTile extends ConsumerWidget {
  const LightSwitchTile({super.key, required this.device});
  final Device device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bus = ref.watch(busProvider);
    final statusGA = device.ga['switch_status'] ?? device.ga['switch'];
    final v = statusGA == null ? null : bus.values[statusGA];
    final on = v == true || v == 1;
    final isActuator = device.type == DeviceType.switchActuator;
    final cfg = ref.watch(configProvider).value;

    return DeviceTileShell(
      glow: on,
      child: _LightTileHeader(
        name: device.name,
        status: on ? context.l10n.commonOn : context.l10n.commonOff,
        on: on,
        icon: isActuator
            ? null
            : (on ? Icons.lightbulb : Icons.lightbulb_outline),
        iconKey: isActuator ? switchActuatorIconKey(device) : null,
        onChanged: (x) async {
          // Deur-schakelaar bij alarm: eerst uitzetten op alarmscherm.
          if (x &&
              isActuator &&
              doorConfirmWhenArmedEnabled(device, cfg)) {
            await runDoorOrDisarmFirst(
              context,
              ref,
              action: PendingKnxLightOn(
                deviceId: device.id,
                label: device.name,
              ),
              requireDisarmWhenArmed: true,
            );
            return;
          }
          ref.read(busProvider.notifier).send({
            'kind': 'light.switch',
            'deviceId': device.id,
            'on': x,
          });
        },
      ),
    );
  }
}

/* --------------------------------------------------------------------- */
/*  Dimmer                                                               */
/* --------------------------------------------------------------------- */

class _DimmerSlider extends StatefulWidget {
  const _DimmerSlider({
    required this.value,
    required this.onDim,
    this.onDisplayChanged,
    this.onDragEnd,
  });

  final double value;
  final ValueChanged<int> onDim;
  final ValueChanged<double>? onDisplayChanged;
  final VoidCallback? onDragEnd;

  @override
  State<_DimmerSlider> createState() => _DimmerSliderState();
}

class _DimmerSliderState extends State<_DimmerSlider> {
  static const _throttle = Duration(milliseconds: 100);

  bool _dragging = false;
  double _local = 0;
  Timer? _throttleTimer;
  DateTime? _lastSendAt;
  int? _lastSent;

  @override
  void initState() {
    super.initState();
    _local = widget.value.clamp(0.0, 100.0);
  }

  @override
  void dispose() {
    _throttleTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(_DimmerSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging) {
      _local = widget.value.clamp(0.0, 100.0);
    }
  }

  void _notifyDisplay(double v) => widget.onDisplayChanged?.call(v);

  void _emit(int percent) {
    if (_lastSent == percent) return;
    _lastSent = percent;
    _lastSendAt = DateTime.now();
    widget.onDim(percent);
  }

  void _schedule(int percent) {
    final now = DateTime.now();
    if (_lastSendAt == null ||
        now.difference(_lastSendAt!) >= _throttle) {
      _emit(percent);
      return;
    }
    _throttleTimer?.cancel();
    final wait = _throttle - now.difference(_lastSendAt!);
    _throttleTimer = Timer(wait, () => _emit(_local.round()));
  }

  void _onStart(double v) {
    _lastSent = null;
    setState(() {
      _dragging = true;
      _local = v;
    });
    _notifyDisplay(v);
    _emit(v.round());
  }

  void _onUpdate(double v) {
    setState(() => _local = v);
    _notifyDisplay(v);
    _schedule(v.round());
  }

  void _onEnd(double v) {
    _throttleTimer?.cancel();
    _emit(v.round());
    setState(() {
      _dragging = false;
      _local = v;
    });
    _notifyDisplay(v);
    widget.onDragEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 3,
        activeTrackColor: LuxeColors.brass.withValues(alpha: 0.55),
        inactiveTrackColor: LuxeColors.line,
        thumbColor: LuxeColors.brass,
        overlayShape: SliderComponentShape.noOverlay,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      child: Slider(
        value: _local.clamp(0.0, 100.0),
        min: 0,
        max: 100,
        onChangeStart: _onStart,
        onChanged: _onUpdate,
        onChangeEnd: _onEnd,
      ),
    );
  }
}

class LightDimmerTile extends ConsumerStatefulWidget {
  const LightDimmerTile({super.key, required this.device});
  final Device device;

  @override
  ConsumerState<LightDimmerTile> createState() => _LightDimmerTileState();
}

class _LightDimmerTileState extends ConsumerState<LightDimmerTile> {
  double? _dragLabel;
  double? _held;

  @override
  Widget build(BuildContext context) {
    final d = widget.device;
    final bus = ref.watch(busProvider);
    final switchGA = d.ga['switch_status'] ?? d.ga['switch'];
    final dimGA = d.ga['dim_status'] ?? d.ga['dim_value'];
    final on = bus.values[switchGA] == true || bus.values[switchGA] == 1;
    final dimVal = dimGA == null ? null : bus.values[dimGA];
    final busPct = dimVal is num
        ? dimVal.toDouble().clamp(0.0, 100.0)
        : (on ? 100.0 : 0.0);
    final zoneId = d.lutronIntegrationId;
    final live = !d.isLutronBusControl || zoneId == null
        ? null
        : ref.watch(lutronZoneProvider)[zoneId];
    final shown = _dragLabel ??
        (d.isLutronBusControl && dimGA == null
            ? (live?.level ?? _held ?? 0)
            : busPct);
    final lit = d.isLutronBusControl && dimGA == null ? shown > 0 : on;

    return DeviceTileShell(
      glow: lit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LightTileHeader(
            name: d.name,
            status: lit ? '${shown.round()}%' : context.l10n.commonOff,
            on: lit,
            onChanged: (x) {
              if (d.isLutronBusControl) {
                final recall = live?.recall ?? _held ?? 0;
                final next = x ? (recall > 0 ? recall : 100.0) : 0.0;
                if (zoneId != null) {
                  ref.read(lutronZoneProvider.notifier).note(
                        id: zoneId,
                        level: next.round(),
                      );
                }
                setState(() => _held = next);
                ref.read(busProvider.notifier).send({
                  'kind': 'light.dim',
                  'deviceId': d.id,
                  'percent': next.round(),
                });
                return;
              }
              ref.read(busProvider.notifier).send({
                'kind': 'light.switch',
                'deviceId': d.id,
                'on': x,
              });
            },
          ),
          SizedBox(height: DeviceControlBar.sectionSpacing(context)),
          DeviceCardBody(
            child: DeviceCardSliderWrap(
              child: _DimmerSlider(
                value: shown,
                onDisplayChanged: (v) => setState(() => _dragLabel = v),
                onDragEnd: () => setState(() => _dragLabel = null),
                onDim: (pct) {
                  if (d.isLutronBusControl) {
                    if (zoneId != null) {
                      ref.read(lutronZoneProvider.notifier).note(
                            id: zoneId,
                            level: pct,
                          );
                    }
                    setState(() => _held = pct.toDouble());
                    ref.read(busProvider.notifier).send({
                      'kind': 'light.dim',
                      'deviceId': d.id,
                      'percent': pct,
                    });
                    return;
                  }
                  if (dimGA == null) return;
                  ref.read(busProvider.notifier).sendLightDim(
                        deviceId: d.id,
                        dimGa: dimGA,
                        percent: pct,
                      );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/* --------------------------------------------------------------------- */
/*  RGBW / WW (KNX)                                                      */
/* --------------------------------------------------------------------- */

class RgbwWwTile extends ConsumerStatefulWidget {
  const RgbwWwTile({super.key, required this.device});
  final Device device;

  @override
  ConsumerState<RgbwWwTile> createState() => _RgbwWwTileState();
}

class _RgbwWwTileState extends ConsumerState<RgbwWwTile> {
  // HSV colour wheel state
  double _hue = 30;
  double _sat = 1.0;
  double _val = 0; // brightness  0‑1. Lutron start uit tot de zone-status binnen is.
  double _recall = 0;
  int? _appliedZone;
  DateTime? _expectUntil;
  int? _expectLevel;

  // Individual KNX channels (0‑255)
  double _white = 0;
  double _ww    = 128;
  double _cw    = 0;

  // warmCoolRatio for tunable_white: 0=warm, 1=cool
  double _warmCool = 0.0;
  /// Lutron-kleurzone tijdelijk als alleen tunable white, zonder het kleurenwiel.
  bool _whiteOnly = false;

  bool _synced = false;
  DateTime? _lastTwErrorAt;

  // Composite mode draft
  List<int>? _compositeDraft;

  // ── helpers ──────────────────────────────────────────────────────────────

  String get _mode {
    final m = widget.device.raw['rgbwWw'];
    if (m is Map && m['mode'] is String) return m['mode'] as String;
    return 'channels';
  }

  /// Matches backend `twControl` inference for tunable_white.
  String get _twControl {
    final m = widget.device.raw['rgbwWw'];
    if (m is Map && m['twControl'] is String) {
      final tw = m['twControl'] as String;
      if (tw == 'ww_cw' ||
          tw == 'cct_percent' ||
          tw == 'kelvin' ||
          tw == 'kelvin_u16') {
        return tw;
      }
    }
    final ga = widget.device.ga;
    if (ga['ww'] != null || ga['cw'] != null) return 'ww_cw';
    if (ga['cct'] != null) return 'cct_percent';
    if (ga['kelvin_u16'] != null) return 'kelvin_u16';
    if (ga['kelvin'] != null) return 'kelvin';
    return 'ww_cw';
  }

  int get _payloadBytes {
    final m = widget.device.raw['rgbwWw'];
    if (m is Map && m['payloadBytes'] is num) {
      return (m['payloadBytes'] as num).toInt().clamp(1, 14);
    }
    return 14;
  }

  bool _hasRgb(Device d) =>
      d.ga['r'] != null && d.ga['g'] != null && d.ga['b'] != null;
  bool _hasW(Device d)  => d.ga['w']  != null;
  bool _hasWw(Device d) => d.ga['ww'] != null;
  bool _hasCw(Device d) => d.ga['cw'] != null;
  bool _hasCctPercent(Device d) =>
      d.ga['cct'] != null || d.ga['cct_status'] != null;

  Color get _currentColor =>
      HSVColor.fromAHSV(1.0, _hue, _sat, _val).toColor();

  // Sync once from KNX bus on first build
  void _syncFromBus(BusState bus, Device d) {
    if (_synced) return;
    num? pick(String k) {
      final ga = d.ga[k];
      if (ga == null) return null;
      final v = bus.values[ga];
      return v is num ? v : null;
    }

    if (_mode == 'channels' && _hasRgb(d)) {
      final r = pick('r') ?? 0;
      final g = pick('g') ?? 0;
      final b = pick('b') ?? 0;
      if (r > 0 || g > 0 || b > 0) {
        final hsv = HSVColor.fromColor(
            Color.fromARGB(255, r.toInt(), g.toInt(), b.toInt()));
        _hue = hsv.hue;
        _sat = hsv.saturation;
        _val = hsv.value;
        _synced = true;
      }
      final wv = pick('w');  if (wv != null) _white = wv.toDouble();
      final wwv = pick('ww'); if (wwv != null) _ww = wwv.toDouble();
      final cwv = pick('cw'); if (cwv != null) _cw = cwv.toDouble();
    } else if (_mode == 'rgb232') {
      final ga = d.ga['rgb232'];
      if (ga != null) {
        final cur = bus.values[ga];
        if (cur is Map) {
          final r = (cur['red']   as num?)?.toDouble() ?? 0;
          final g = (cur['green'] as num?)?.toDouble() ?? 0;
          final b = (cur['blue']  as num?)?.toDouble() ?? 0;
          if (r > 0 || g > 0 || b > 0) {
            final hsv = HSVColor.fromColor(
                Color.fromARGB(255, r.toInt(), g.toInt(), b.toInt()));
            _hue = hsv.hue;
            _sat = hsv.saturation;
            _val = hsv.value;
            _synced = true;
          }
        }
      }
    } else if (_mode == 'tunable_white' ||
        (!_hasRgb(d) && (_hasWw(d) || _hasCw(d) || _hasCctPercent(d)))) {
      final tw = _mode == 'tunable_white'
          ? _twControl
          : (_hasCctPercent(d) && !_hasWw(d) && !_hasCw(d)
              ? 'cct_percent'
              : 'ww_cw');
      if (tw == 'cct_percent' ||
          tw == 'kelvin' ||
          tw == 'kelvin_u16' ||
          (_hasCctPercent(d) && !_hasWw(d) && !_hasCw(d))) {
        // Helderheid % (+ CCT % / Kelvin). Altijd command-GA vóór status.
        final bright = pick('bright') ??
            pick('dim_value') ??
            pick('bright_status') ??
            pick('dim_status');
        final cct = pick('cct') ?? pick('cct_status');
        if (bright != null) {
          final b = bright.toDouble();
          // DPT 5.001 → 0–100; sommige stacks leveren 0–1.
          _val = (b > 1.0 ? b / 100.0 : b).clamp(0.0, 1.0);
        }
        if (cct != null) {
          final c = cct.toDouble();
          _warmCool = (c > 1.0 ? c / 100.0 : c).clamp(0.0, 1.0);
        }
        if (bright != null || cct != null) _synced = true;
      } else {
        final wwv = pick('ww') ?? 0;
        final cwv = pick('cw') ?? 0;
        final total = wwv + cwv;
        if (total > 0) {
          _val = (total / 510).clamp(0.0, 1.0);
          _warmCool = (cwv / total).clamp(0.0, 1.0);
          _synced = true;
        }
      }
    }
  }

  // ── on/off helper ────────────────────────────────────────────────────────

  bool _isOn(BusState bus, Device d) {
    if (d.isLutronBusControl) return _val > 0.01;
    final ga = d.ga['on_status'] ??
        d.ga['on'] ??
        d.ga['switch_status'] ??
        d.ga['switch'];
    if (ga == null) return _val > 0.01;
    final v = bus.values[ga];
    return v == true || v == 1;
  }

  void _applyZone(LutronZoneLive z) {
    final stamp = Object.hash(
      z.level.round(),
      z.hue?.round(),
      z.saturation?.round(),
      z.kelvin?.round(),
    );
    if (stamp == _appliedZone) return;
    final until = _expectUntil;
    if (until != null && DateTime.now().isBefore(until)) {
      if (z.level.round() != _expectLevel) return;
      _expectUntil = null;
    }
    _appliedZone = stamp;
    _val = (z.level / 100).clamp(0.0, 1.0);
    if (z.recall > 0) _recall = (z.recall / 100).clamp(0.0, 1.0);
    if (z.hue != null) _hue = z.hue!;
    if (z.saturation != null) _sat = (z.saturation! / 100).clamp(0.0, 1.0);
  }

  void _noteLutron(Device d, int level) {
    _expectLevel = level;
    _expectUntil = DateTime.now().add(const Duration(seconds: 2));
    if (level > 0) _recall = (level / 100).clamp(0.0, 1.0);
    final id = d.lutronIntegrationId;
    if (id == null) return;
    ref.read(lutronZoneProvider.notifier).note(
          id: id,
          level: level,
          hue: _hue,
          saturation: (_sat * 100).roundToDouble(),
        );
  }

  void _toggleLight(Device d, bool on, {required bool hasOnGa}) {
    if (d.isLutronBusControl) {
      final next = !on;
      if (next) {
        final id = d.lutronIntegrationId;
        final stored = id == null ? 0.0 : (ref.read(lutronZoneProvider)[id]?.recall ?? 0) / 100;
        final remembered = stored > 0.01 ? stored : _recall;
        _val = remembered < 0.01 ? 0.8 : remembered;
      } else {
        if (_val > 0.01) _recall = _val;
        _val = 0;
      }
      _noteLutron(d, (_val * 100).round());
      setState(() {});
      if (_mode == 'tunable_white' || _whiteOnly) {
        _sendTunableWhite(d);
      } else {
        _sendRgbChannels(d);
      }
      return;
    }
    if (hasOnGa) {
      ref.read(busProvider.notifier).send({
        'kind': 'light.switch',
        'deviceId': d.id,
        'on': !on,
      });
      return;
    }
    setState(() {
      if (on) {
        _val = 0;
      } else if (_val < 0.01) {
        _val = 0.8;
      }
    });
    if (_mode == 'tunable_white') {
      _sendTunableWhite(d);
    } else {
      _sendRgbChannels(d);
    }
  }

  Widget _rgbHeaderIcon({
    IconData? icon,
    Widget? glyph,
    required bool on,
    VoidCallback? onTap,
  }) =>
      DeviceTileIconBadge(icon: icon, glyph: glyph, active: on, onTap: onTap);

  Widget _tunableWhiteGlyph(BuildContext context, {required bool on, required double size}) {
    return TunableWhiteIcon(
      size: size,
      color: on ? LuxeColors.brass : LuxeColors.ink,
      filled: on,
    );
  }

  Widget _lightOnOffSwitch(BuildContext context, Device d, bool on) =>
      DeviceTileLayout.trailingSwitch(
        context: context,
        value: on,
        onChanged: (x) => ref.read(busProvider.notifier).send({
          'kind': 'light.switch',
          'deviceId': d.id,
          'on': x,
        }),
      );

  Widget? _rgbSwitch(BuildContext context, Device d, bool on, bool hasOnGa) {
    if (!hasOnGa) return null;
    if (d.isLutronBusControl) {
      return DeviceTileLayout.trailingSwitch(
        context: context,
        value: on,
        onChanged: (x) => _toggleLight(d, !x, hasOnGa: true),
      );
    }
    return _lightOnOffSwitch(context, d, on);
  }

  // ── send helpers ─────────────────────────────────────────────────────────

  void _sendRgbChannels(Device d) {
    if (d.isLutronBusControl) {
      _noteLutron(d, (_val * 100).round());
      ref.read(busProvider.notifier).send({
        'kind': 'rgbw_ww.spectrum',
        'deviceId': d.id,
        'hue': _hue,
        'saturation': (_sat * 100).round().clamp(0, 100),
        'level': (_val * 100).round().clamp(0, 100),
      });
      return;
    }
    final c = _currentColor;
    final n = ref.read(busProvider.notifier);
    int byte(double channel) =>
        (channel * 255.0).round().clamp(0, 255).toInt();
    if (_mode == 'rgb232') {
      n.send({
        'kind': 'rgbw_ww.rgb232',
        'deviceId': d.id,
        'red': byte(c.r),
        'green': byte(c.g),
        'blue': byte(c.b),
      });
      return;
    }
    if (_mode == 'rgbw251') {
      n.send({
        'kind': 'rgbw_ww.rgbw251',
        'deviceId': d.id,
        'red': byte(c.r),
        'green': byte(c.g),
        'blue': byte(c.b),
        'white': _white.round().clamp(0, 255),
      });
      return;
    }
    if (_mode == 'hsv') {
      n.send({
        'kind': 'rgbw_ww.hsv',
        'deviceId': d.id,
        'hue': _hue,
        'saturation': (_sat * 100).round().clamp(0, 100),
        'brightness': (_val * 100).round().clamp(0, 100),
        if (_hasW(d)) 'white': _white.round().clamp(0, 255),
      });
      return;
    }
    void ch(String k, int v) {
      if (d.ga[k] != null) {
        n.send({'kind': 'rgbw_ww.channel', 'deviceId': d.id, 'channel': k, 'value': v});
      }
    }
    ch('r', byte(c.r));
    ch('g', byte(c.g));
    ch('b', byte(c.b));
  }

  void _sendChannel(Device d, String channel, double value) {
    ref.read(busProvider.notifier).send({
      'kind': 'rgbw_ww.channel',
      'deviceId': d.id,
      'channel': channel,
      'value': value.round().clamp(0, 255),
    });
  }

  /// [set]: `brightness` / `temperature` / `both` — zie backend `rgbw_ww.tunable_white`.
  /// Dimmen mag CCT niet meeschrijven; anders negeren last-wins actuators de helderheid.
  Future<void> _sendTunableWhite(
    Device d, {
    String set = 'both',
  }) async {
    if (d.isLutronBusControl) _noteLutron(d, (_val * 100).round());
    final bus = ref.read(busProvider);
    // Aan/uit-GA: dim/%-schrijven zonder "aan" wordt door veel drivers genegeerd,
    // terwijl CCT wél doorkomt — exact het symptoom "temperatuur wel, dimmen niet".
    if (!d.isLutronBusControl &&
        d.ga['on'] != null &&
        _val > 0.01 &&
        !_isOn(bus, d)) {
      try {
        await ref.read(busProvider.notifier).send({
          'kind': 'light.switch',
          'deviceId': d.id,
          'on': true,
        });
      } catch (_) {}
    }
    final brightness = (_val * 255).round().clamp(0, 255);
    // Optimistisch: helderheid-GA bijwerken zodat de slider niet terugveert.
    if (set == 'both' || set == 'brightness') {
      final brightGa =
          d.ga['bright'] ?? d.ga['dim_value'] ?? d.ga['bright_status'];
      if (brightGa != null) {
        ref
            .read(busProvider.notifier)
            .patchDimPercent(brightGa, (brightness / 255 * 100).round());
      }
    }
    try {
      await ref.read(busProvider.notifier).sendChecked({
        'kind': 'rgbw_ww.tunable_white',
        'deviceId': d.id,
        'brightness': brightness,
        'warmCoolRatio': _warmCool,
        'set': set,
      });
    } catch (e) {
      if (!mounted) return;
      final now = DateTime.now();
      if (_lastTwErrorAt != null &&
          now.difference(_lastTwErrorAt!) < const Duration(seconds: 3)) {
        return;
      }
      _lastTwErrorAt = now;
      final msg = e.toString().replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    }
  }

  RgbFavoriteColor _captureFavorite(Device d) {
    if (_mode == 'tunable_white' || _whiteOnly) {
      return RgbFavoriteColor.tunable(warmCool: _warmCool);
    }
    return RgbFavoriteColor.rgb(
      hue: _hue,
      saturation: _sat,
      white: _hasW(d) ? _white.round().clamp(0, 255) : 0,
    );
  }

  Future<void> _applyFavorite(Device d, RgbFavoriteColor fav) async {
    final wasOff = _val < 0.01;
    setState(() {
      if (fav.tunable) {
        _whiteOnly = true;
        _warmCool = fav.warmCool.clamp(0.0, 1.0);
      } else {
        _whiteOnly = false;
        _hue = fav.hue;
        _sat = fav.saturation.clamp(0.0, 1.0);
        if (_hasW(d)) _white = fav.white.clamp(0, 255).toDouble();
      }
      if (wasOff) _val = _recall > 0.01 ? _recall : 0.8;
    });
    // Schakelaar eerst. Een kleurtelegram op een uit-kanaal gaat anders
    // verloren, en daarna springt de lamp aan in de oude kleur.
    final busOn = _isOn(ref.read(busProvider), d);
    if (!d.isLutronBusControl && d.ga['on'] != null && !busOn) {
      try {
        await ref.read(busProvider.notifier).send({
          'kind': 'light.switch',
          'deviceId': d.id,
          'on': true,
        });
      } catch (_) {}
      if (!mounted) return;
    }
    if (fav.tunable) {
      _sendTunableWhite(d);
      return;
    }
    _sendRgbChannels(d);
    if (_hasW(d)) _sendChannel(d, 'w', _white);
  }

  void _openFavoriteColors(Device d) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RgbFavoriteColorsSheet(
        storageId: d.id,
        current: _captureFavorite(d),
        onApply: (fav) {
          if (!mounted) return;
          _applyFavorite(d, fav);
        },
      ),
    );
  }

  Widget _favoriteColorIcon(Device d) {
    final size = DeviceCardScale.iconBadgeSize(context);
    return Tooltip(
      message: 'Favoriete kleuren',
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => _openFavoriteColors(d),
          child: SizedBox(
            width: size,
            height: size,
            child: Center(
              child: Icon(
                Icons.bookmark_outline,
                size: size * 0.46,
                color: LuxeColors.inkSoft,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _whiteChannelRow(Device d, {required bool favorites}) {
    final bar = LuxeGradientBar(
      value: _white / 255,
      label: 'Wit (W)',
      colors: const [Colors.black, Colors.white],
      onChanged: (v) => setState(() => _white = v * 255),
      onChangeEnd: (v) {
        setState(() => _white = v * 255);
        _sendChannel(d, 'w', _white);
      },
    );
    return DeviceCardSliderWrap(
      child: favorites
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: bar),
                const SizedBox(width: 8),
                _favoriteColorIcon(d),
              ],
            )
          : bar,
    );
  }

  // ── build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final d   = widget.device;
    final bus = ref.watch(busProvider);
    _syncFromBus(bus, d);
    final zoneId = d.lutronIntegrationId;
    if (d.isLutronBusControl && zoneId != null) {
      final live = ref.watch(lutronZoneProvider)[zoneId];
      if (live != null) _applyZone(live);
    }

    final mode = _mode;

    if (d.isLutronBusControl) {
      if (mode == 'tunable_white') return _buildCctTile(context, d);
      return _buildSpectrumTile(context, d);
    }

    // Composite: raw byte sliders (too low-level for a wheel)
    if (mode == 'composite') return _buildCompositeTile(context, d, bus);

    // Tunable white only
    if (mode == 'tunable_white') return _buildCctTile(context, d);

    if (mode == 'channels') {
      if (!_hasRgb(d) && (_hasWw(d) || _hasCw(d) || _hasCctPercent(d))) {
        return _buildCctTile(context, d);
      }
      if (_hasRgb(d) && (_hasWw(d) || _hasCw(d))) {
        return _buildSpectrumTile(context, d);
      }
      if (_hasRgb(d)) {
        return _buildColorWheelTile(context, d, hasWhite: _hasW(d));
      }
    }

    if (mode == 'rgb232') return _buildColorWheelTile(context, d);
    if (mode == 'rgbw251') {
      return _buildColorWheelTile(context, d, hasWhite: true);
    }
    if (mode == 'hsv') {
      return _buildColorWheelTile(context, d, hasWhite: _hasW(d));
    }

    return _Placeholder(name: d.name, hint: 'Modus: $mode');
  }

  Widget _rgbModeIcons(
    BuildContext context,
    Device d, {
    required bool rgb,
    bool favorites = false,
  }) {
    void select(bool color) {
      if (color == rgb) return;
      setState(() => _whiteOnly = !color);
      if (color) {
        _sendRgbChannels(d);
      } else {
        _sendTunableWhite(d);
      }
    }

    final size = DeviceCardScale.iconBadgeSize(context);
    final glyphSize = size * 0.46;
    Widget icon({
      required bool selected,
      required Widget glyph,
      required String tooltip,
      required VoidCallback onTap,
    }) {
      return Tooltip(
        message: tooltip,
        child: Material(
          color: selected ? LuxeColors.brassSoft : Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: Center(child: glyph),
            ),
          ),
        ),
      );
    }

    Color tone(bool selected) =>
        selected ? LuxeColors.brassDeep : LuxeColors.inkSoft;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon(
          selected: rgb,
          glyph: Icon(
            Icons.palette_outlined,
            size: glyphSize,
            color: tone(rgb),
          ),
          tooltip: 'RGB(W)',
          onTap: () => select(true),
        ),
        const SizedBox(width: 8),
        icon(
          selected: !rgb,
          glyph: TunableWhiteIcon(
            size: glyphSize,
            color: tone(!rgb),
            filled: false,
          ),
          tooltip: context.l10n.colorTemperature,
          onTap: () => select(false),
        ),
        if (favorites) ...[
          const SizedBox(width: 8),
          _favoriteColorIcon(d),
        ],
      ],
    );
  }

  /// Zelfde slider als een dimbare lamp. De modus-icoontjes staan rechts,
  /// onder de aan/uit-schakelaar.
  Widget _brightnessSlider(
    Device d, {
    required bool white,
    bool showMode = false,
    bool showFavorites = false,
  }) {
    final slider = _DimmerSlider(
      value: (_val * 100).clamp(0.0, 100.0),
      onDim: (pct) {
        setState(() => _val = (pct / 100).clamp(0.0, 1.0));
        // Tunable white: niet tijdens slepen spammen — KNXnet/IP drop’t bursts,
        // en eerder meegeschreven CCT overschreef helderheid (last-wins).
        if (!white) {
          _sendRgbChannels(d);
        }
      },
      onDragEnd: white
          ? () => _sendTunableWhite(d, set: 'brightness')
          : null,
    );
    if (!showMode && !showFavorites) return DeviceCardSliderWrap(child: slider);
    if (!showMode) {
      return DeviceCardSliderWrap(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: slider),
            const SizedBox(width: 8),
            _favoriteColorIcon(d),
          ],
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: slider),
        _rgbModeIcons(
          context,
          d,
          rgb: !white,
          favorites: showFavorites,
        ),
      ],
    );
  }

  /// RGB en kleurtemperatuur in dezelfde tegel. De hero-hoogte is die van
  /// het kleurenwiel; dimmer en modusknoppen blijven op hun plek.
  Widget _buildSpectrumTile(BuildContext context, Device d) {
    final bus = ref.watch(busProvider);
    final on = _isOn(bus, d);
    final hasOnGa = d.isLutronBusControl || d.ga['on'] != null;
    final white = _whiteOnly;
    final wheel = DeviceCardScale.colorWheelSize(context);
    final gap = DeviceCardScale.sectionSpacing(context);
    final heroHeight = gap * 0.5 + wheel + gap;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    return DeviceTileShell(
      glow: on,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DeviceTileLayout.headerRow(
            context: context,
            leading: white
                ? _rgbHeaderIcon(
                    glyph: _tunableWhiteGlyph(
                      context,
                      on: on,
                      size: DeviceCardScale.glyphSize(context),
                    ),
                    on: on,
                    onTap: () => _toggleLight(d, on, hasOnGa: hasOnGa),
                  )
                : _rgbHeaderIcon(
                    icon: on ? Icons.palette : Icons.palette_outlined,
                    on: on,
                    onTap: () => _toggleLight(d, on, hasOnGa: hasOnGa),
                  ),
            content: Row(
              children: [
                Expanded(
                  child: Text(
                    tr(context, d.name),
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            trailing: _rgbSwitch(context, d, on, hasOnGa),
          ),
          Opacity(
            opacity: on ? 1.0 : 0.35,
            child: IgnorePointer(
              ignoring: !on,
              child: SizedBox(
                height: heroHeight,
                width: double.infinity,
                child: AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 520),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.center,
                    fit: StackFit.expand,
                    children: [
                      ...previous,
                      if (current != null) current,
                    ],
                  ),
                  transitionBuilder: (child, animation) =>
                      _SequentialFade(animation: animation, child: child),
                  child: SizedBox.expand(
                    key: ValueKey(white ? 'cct' : 'rgb'),
                    child: Padding(
                      padding: EdgeInsets.only(top: gap * 0.5, bottom: gap),
                      child: white
                          ? DeviceCardBody(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  LuxeGradientBar(
                                    value: _warmCool,
                                    label: context.l10n.sceneColorTemp,
                                    colors: const [
                                      Color(0xFFFF9A3C),
                                      Color(0xFFFFEFCF),
                                      Color(0xFFCCE8FF),
                                    ],
                                    onChanged: (v) =>
                                        setState(() => _warmCool = v),
                                    onChangeEnd: (v) {
                                      setState(() => _warmCool = v);
                                      _sendTunableWhite(d, set: 'temperature');
                                    },
                                    thumbColor: const Color(0xFFFFD88A),
                                  ),
                                ],
                              ),
                            )
                          : Center(
                              child: HsvWheelPicker(
                                hue: _hue,
                                saturation: _sat,
                                diameter: wheel,
                                onChanged: (h, s) => setState(() {
                                  _hue = h;
                                  _sat = s;
                                }),
                                onChangeEnd: (_, __) => _sendRgbChannels(d),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          DeviceCardBody(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _brightnessSlider(
                  d,
                  white: white,
                  showMode: true,
                  showFavorites: d.isLutronBusControl || !_hasW(d),
                ),
                if (_hasW(d)) ...[
                  const SizedBox(height: 12),
                  _whiteChannelRow(d, favorites: !d.isLutronBusControl),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── RGB colour wheel tile ─────────────────────────────────────────────────

  Widget _buildColorWheelTile(
    BuildContext context,
    Device d, {
    bool hasWhite = false,
  }) {
    final bus    = ref.watch(busProvider);
    final on     = _isOn(bus, d);
    final hasOnGa = d.isLutronBusControl || d.ga['on'] != null;

    return DeviceTileShell(
      glow: on,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          DeviceTileLayout.headerRow(
            context: context,
            leading: _rgbHeaderIcon(
              icon: on ? Icons.palette : Icons.palette_outlined,
              on: on,
              onTap: () => _toggleLight(d, on, hasOnGa: hasOnGa),
            ),
            content: Row(
              children: [
                Expanded(
                  child: Text(
                    tr(context, d.name),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            trailing: _rgbSwitch(context, d, on, hasOnGa),
          ),
          Opacity(
            opacity: on ? 1.0 : 0.35,
            child: IgnorePointer(
              ignoring: !on,
              child: DeviceCardHero(
                child: HsvWheelPicker(
                  hue: _hue,
                  saturation: _sat,
                  diameter: DeviceCardScale.colorWheelSize(context),
                  onChanged: (h, s) => setState(() {
                    _hue = h;
                    _sat = s;
                  }),
                  onChangeEnd: (_, __) => _sendRgbChannels(d),
                ),
              ),
            ),
          ),
          DeviceCardBody(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _brightnessSlider(d, white: false, showFavorites: !hasWhite),
                if (hasWhite) ...[
                  const SizedBox(height: 12),
                  _whiteChannelRow(d, favorites: true),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Tunable white tile ────────────────────────────────────────────────────

  Widget _buildCctTile(BuildContext context, Device d) {
    final bus     = ref.watch(busProvider);
    final on      = _isOn(bus, d);
    final hasOnGa = d.isLutronBusControl || d.ga['on'] != null;
    return DeviceTileShell(
      glow: on,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DeviceTileLayout.headerRow(
            context: context,
            leading: _rgbHeaderIcon(
              glyph: _tunableWhiteGlyph(
                context,
                on: on,
                size: DeviceCardScale.glyphSize(context),
              ),
              on: on,
              onTap: () => _toggleLight(d, on, hasOnGa: hasOnGa),
            ),
            content: Row(
              children: [
                Expanded(
                  child: Text(
                    tr(context, d.name),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            trailing: _rgbSwitch(context, d, on, hasOnGa),
          ),
          const SizedBox(height: 20),

          // CCT gradient strip (warm → cool)
          LuxeGradientBar(
            value: _warmCool,
            label: context.l10n.sceneColorTemp,
            colors: const [Color(0xFFFF9A3C), Color(0xFFFFEFCF), Color(0xFFCCE8FF)],
            onChanged:  (v) => setState(() => _warmCool = v),
            onChangeEnd: (v) {
              setState(() => _warmCool = v);
              _sendTunableWhite(d, set: 'temperature');
            },
            thumbColor: const Color(0xFFFFD88A),
          ),
          const SizedBox(height: 16),

          _brightnessSlider(d, white: true),
        ],
      ),
    );
  }

  // ── Composite tile (raw bytes, unchanged) ─────────────────────────────────

  Widget _buildCompositeTile(BuildContext context, Device d, BusState bus) {
    final n       = _payloadBytes;
    final draft   = _compositeDraft ?? List<int>.filled(n, 0);
    final on      = _isOn(bus, d);
    final hasOnGa = d.ga['on'] != null;
    return DeviceTileShell(
      glow: on,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DeviceTileLayout.headerRow(
            context: context,
            leading: _rgbHeaderIcon(
              icon: on ? Icons.gradient : Icons.gradient_outlined,
              on: on,
              onTap: hasOnGa
                  ? () => _toggleLight(d, on, hasOnGa: true)
                  : null,
            ),
            content: Row(
              children: [
                Expanded(
                  child: Text(
                    tr(context, d.name),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '$n B',
                  style: Theme.of(context)
                      .textTheme
                      .labelMedium
                      ?.copyWith(color: LuxeColors.inkSoft),
                ),
              ],
            ),
            trailing: _rgbSwitch(context, d, on, hasOnGa),
          ),
          SizedBox(height: 8),
          Text(tr(context, 'Ruwe bytes op één GA.'),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: LuxeColors.inkSoft)),
          const SizedBox(height: 12),
          for (int i = 0; i < n; i++)
            LuxeGradientBar(
              value:  draft[i] / 255,
              label:  'B$i',
              colors: [Colors.black, LuxeColors.ink],
              onChanged: (v) => setState(() {
                _compositeDraft = List<int>.from(draft);
                _compositeDraft![i] = (v * 255).round().clamp(0, 255);
              }),
              onChangeEnd: (_) {},
            ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: () {
                ref.read(busProvider.notifier).send({
                  'kind': 'rgbw_ww.composite',
                  'deviceId': d.id,
                  'bytes': draft,
                });
              },
              child: const Text('Zend telegram'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Eerst uitfaden, daarna infaden. [animation] loopt 0→1 voor het nieuwe
/// kind en 1→0 voor het oude.
class _SequentialFade extends AnimatedWidget {
  const _SequentialFade({
    required Animation<double> animation,
    required this.child,
  }) : super(listenable: animation);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = (listenable as Animation<double>).value;
    final raw = t <= 0.5 ? 0.0 : (t - 0.5) / 0.5;
    return Opacity(
      opacity: Curves.easeInOut.transform(raw),
      child: IgnorePointer(
        ignoring: t < 1,
        child: child,
      ),
    );
  }
}


/*  Lutron Homeworks → KNX (telnet monitoring + test)                    */
/* --------------------------------------------------------------------- */

class LutronHomeworksTile extends ConsumerWidget {
  const LutronHomeworksTile({super.key, required this.device});
  final Device device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = device.raw['lutronHomeworks'] as Map?;
    final zone = cfg?['zoneAddress'] as String?;
    final bridge = cfg?['bridgeHost'] as String?;
    final tel = cfg?['telnet'] as Map?;
    final telEnabled = tel?['enabled'] == true;
    final telHost = (tel?['host'] as String?)?.trim();
    final hostLine = (telHost != null && telHost.isNotEmpty)
        ? telHost
        : (bridge?.trim().isNotEmpty == true ? bridge!.trim() : null);
    final maps = (cfg?['buttonToKnx'] as List?) ?? [];

    Future<void> fireTest(String mappingId) async {
      await ref.read(busProvider.notifier).send({
        'kind': 'lutron.fireMapping',
        'deviceId': device.id,
        'mappingId': mappingId,
      });
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Test: mapping "$mappingId" naar KNX verstuurd')),
      );
    }

    final mapRows = <Widget>[];
    for (final raw in maps) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final id = m['id'] as String? ?? '';
      final label = m['label'] as String? ?? id;
      final knx = m['knx'];
      final ga = knx is Map ? (knx['ga'] as String? ?? '') : '';
      if (id.isEmpty) continue;
      mapRows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '$label${ga.isNotEmpty ? ' → $ga' : ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              OutlinedButton(
                onPressed: () => fireTest(id),
                child: const Text('Test'),
              ),
            ],
          ),
        ),
      );
    }

    final sub = [
      if (zone != null && zone.isNotEmpty) 'Zone: $zone',
      if (hostLine != null) 'Host: $hostLine',
      if (telEnabled) 'Telnet: aan',
    ].join(' · ');

    return DeviceTileShell(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DeviceTileIconBadge(
            icon: Icons.home_work_outlined,
            active: telEnabled && hostLine != null,
          ),
          SizedBox(width: DeviceTileLayout.iconGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(context, device.name),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(
                  sub.isEmpty
                      ? 'Lutron Homeworks — configureer telnet + knop→KNX in de installateur-app.'
                      : sub,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: LuxeColors.inkSoft,
                      ),
                ),
                if (mapRows.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Knop → KNX',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  ...mapRows,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/* --------------------------------------------------------------------- */
/*  Shading                                                              */
/* --------------------------------------------------------------------- */

/// Fixed width for shading control bars on PC/tablet (both rows match).
enum _ShadingPosVisual { open, half, closed }

_ShadingPosVisual _shadingPosVisual(double percent) {
  if (percent <= 2) return _ShadingPosVisual.open;
  if (percent >= 98) return _ShadingPosVisual.closed;
  return _ShadingPosVisual.half;
}

const _kShadingPosVisualClosing = [
  _ShadingPosVisual.open,
  _ShadingPosVisual.half,
  _ShadingPosVisual.closed,
];

const _kShadingPosVisualOpening = [
  _ShadingPosVisual.closed,
  _ShadingPosVisual.half,
  _ShadingPosVisual.open,
];

/// `up` = openen, `down` = sluiten; `stop` / onbekend → `null`.
bool? _shadingMoveIsClosing(String? direction) {
  return switch (direction) {
    'down' => true,
    'up' => false,
    _ => null,
  };
}

/// Parse 0–100 % from bus payload (handles int/double/string and 0–255 actuators).
double? _parseShadingPercent(dynamic raw) {
  if (raw == null) return null;
  num? n;
  if (raw is num) {
    n = raw;
  } else if (raw is String) {
    n = num.tryParse(raw);
  }
  if (n == null) return null;
  var v = n.toDouble();
  if (v > 100 && v <= 255) v = (v / 255) * 100;
  return v.clamp(0.0, 100.0);
}

/// Best available shading position: actuator feedback, else last command echo.
double _shadingPositionPercent(Map<String, dynamic> values, Map<String, String> ga) {
  final statusGa = ga['position_status'];
  final cmdGa = ga['position'];
  final status =
      statusGa != null ? _parseShadingPercent(values[statusGa]) : null;
  final cmd = cmdGa != null ? _parseShadingPercent(values[cmdGa]) : null;
  if (statusGa != null && values.containsKey(statusGa) && status != null) {
    return status;
  }
  if (cmdGa != null && values.containsKey(cmdGa) && cmd != null) {
    return cmd;
  }
  return status ?? cmd ?? 0.0;
}

bool _shadingIsMoving(Map<String, dynamic> values, Map<String, String> ga) {
  final gaAddr = ga['moving'];
  if (gaAddr == null || gaAddr.isEmpty) return false;
  final v = values[gaAddr];
  return v == true || v == 1;
}

/// Custom 3-state icon (open / half / closed) — visually distinct per state.
class _ShadingPosIconGraphic extends StatelessWidget {
  const _ShadingPosIconGraphic({
    super.key,
    required this.subtype,
    required this.state,
    required this.color,
    this.size = 22,
  });

  final ShadingSubtype subtype;
  final _ShadingPosVisual state;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _ShadingPosIconPainter(
        subtype: subtype,
        state: state,
        color: color,
      ),
    );
  }
}

class _ShadingPosIconPainter extends CustomPainter {
  _ShadingPosIconPainter({
    required this.subtype,
    required this.state,
    required this.color,
  });

  final ShadingSubtype subtype;
  final _ShadingPosVisual state;
  final Color color;

  ShadingArtState get _artState => switch (state) {
        _ShadingPosVisual.open => ShadingArtState.open,
        _ShadingPosVisual.half => ShadingArtState.half,
        _ShadingPosVisual.closed => ShadingArtState.closed,
      };

  @override
  void paint(Canvas canvas, Size size) {
    ShadingSubtypeGlyphPainter(
      style: subtype.positionIconStyle,
      state: _artState,
      color: color,
    ).paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant _ShadingPosIconPainter old) =>
      old.state != state || old.subtype != subtype || old.color != color;
}

/// Positie-icoon links op de tegel: open / half / dicht, cyclisch tijdens beweging.
class _ShadingPositionStateIcon extends StatefulWidget {
  const _ShadingPositionStateIcon({
    required this.subtype,
    required this.position,
    this.isMoving = false,
    this.closingWhileMoving,
  });

  final ShadingSubtype subtype;
  final double position;
  final bool isMoving;
  /// `true` = sluiten, `false` = openen, `null` = afleiden uit positiewijziging.
  final bool? closingWhileMoving;

  @override
  State<_ShadingPositionStateIcon> createState() =>
      _ShadingPositionStateIconState();
}

class _ShadingPositionStateIconState extends State<_ShadingPositionStateIcon>
    with SingleTickerProviderStateMixin {
  static const _stepMs = 550;

  late final AnimationController _cycle;
  double? _positionAtMoveStart;
  bool? _inferredClosing;

  @override
  void initState() {
    super.initState();
    _cycle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _stepMs * 3),
    );
    if (widget.isMoving) _startCycle();
  }

  void _startCycle() {
    _positionAtMoveStart = widget.position;
    _inferredClosing = null;
    _cycle.repeat();
  }

  void _stopCycle() {
    _cycle.stop();
    _cycle.value = 0;
    _positionAtMoveStart = null;
    _inferredClosing = null;
  }

  @override
  void didUpdateWidget(covariant _ShadingPositionStateIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isMoving && !oldWidget.isMoving) {
      _startCycle();
    } else if (!widget.isMoving && oldWidget.isMoving) {
      _stopCycle();
    }

    if (widget.isMoving &&
        _inferredClosing == null &&
        widget.closingWhileMoving == null &&
        _positionAtMoveStart != null) {
      final delta = widget.position - _positionAtMoveStart!;
      if (delta > 0.5) _inferredClosing = true;
      if (delta < -0.5) _inferredClosing = false;
    }
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  bool get _closing {
    if (widget.closingWhileMoving != null) return widget.closingWhileMoving!;
    if (_inferredClosing != null) return _inferredClosing!;
    // Nog geen richting: cyclisch sluiten vanaf huidige stand.
    return true;
  }

  _ShadingPosVisual get _restState => _shadingPosVisual(widget.position);

  _ShadingPosVisual get _movingState {
    final states = _closing ? _kShadingPosVisualClosing : _kShadingPosVisualOpening;
    final step =
        (_cycle.value * states.length).floor().clamp(0, states.length - 1);
    return states[step];
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.isMoving ? _movingState : _restState;
    final tooltip = switch (state) {
      _ShadingPosVisual.open => context.l10n.deviceOpen,
      _ShadingPosVisual.half => context.l10n.deviceHalfOpen,
      _ShadingPosVisual.closed => context.l10n.deviceClose,
    };
    final movingHint = widget.isMoving
        ? (_closing ? context.l10n.deviceClosing : context.l10n.deviceOpening)
        : '';

    return Tooltip(
      message: '$tooltip$movingHint',
      child: AnimatedBuilder(
        animation: _cycle,
        builder: (context, _) {
          final visual = widget.isMoving ? _movingState : _restState;
          return Container(
            width: DeviceControlBar.tileIconSize,
            height: DeviceControlBar.tileIconSize,
            decoration: BoxDecoration(
              borderRadius:
                  BorderRadius.circular(DeviceControlBar.tileIconRadius),
              color: LuxeColors.surfaceDim.withValues(alpha: 0.7),
              border: Border.all(
                color: widget.isMoving
                    ? LuxeColors.brass.withValues(alpha: 0.45)
                    : LuxeColors.line,
              ),
            ),
            child: Center(
              child: AnimatedSwitcher(
                duration: Duration(milliseconds: 120),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: _ShadingPosIconGraphic(
                  key: ValueKey(visual),
                  subtype: widget.subtype,
                  state: visual,
                  color: LuxeColors.ink,
                  size: DeviceControlBar.tileGlyphSize,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class ShadingTile extends ConsumerStatefulWidget {
  const ShadingTile({super.key, required this.device});
  final Device device;

  @override
  ConsumerState<ShadingTile> createState() => _ShadingTileState();
}

class _ShadingTileState extends ConsumerState<ShadingTile> {
  String? _lastMoveDirection;

  @override
  Widget build(BuildContext context) {
    final d = widget.device;
    final bus = ref.watch(busProvider);
    final isPositionActuator = d.type == DeviceType.positionActuator;
    final subtype = d.shadingSubtype;

    final hasPosition = d.ga['position'] != null || d.isLutronShade;
    final busPosition = _shadingPositionPercent(bus.values, d.ga);
    final position = d.positionClosedFromBus(busPosition);

    final hasStopGa = d.ga['stop_step'] != null || d.isLutronShade;
    final hasUpDown = d.ga['up_down'] != null || d.isLutronShade;
    final hasSlat = d.ga['slat'] != null || d.lutronSlatIntegrationId != null;
    final isJalousie = !isPositionActuator && subtype == ShadingSubtype.jalousie;
    final isMoving = _shadingIsMoving(bus.values, d.ga);

    final horizontalControls =
        !isPositionActuator && subtype.usesHorizontalOpenClose;

    final slatGa = d.ga['slat_status'] ?? d.ga['slat'];
    final slatRaw = slatGa == null ? null : bus.values[slatGa];
    final slatPct = slatRaw is num ? slatRaw.toDouble().clamp(0, 100) : 0.0;

    void move(String dir) {
      setState(() => _lastMoveDirection = dir);
      ref.read(busProvider.notifier).send({
        'kind': 'shading.move',
        'deviceId': d.id,
        'direction': dir,
      });
    }

    void nudgeSlat(int delta) {
      final next = (slatPct + delta).round().clamp(0, 100);
      ref.read(busProvider.notifier).send({
        'kind': 'shading.slats',
        'deviceId': d.id,
        'percent': next,
      });
    }

    void openPopup() {
      showDialog<void>(
        context: context,
        barrierColor: Colors.black38,
        builder: (_) => _ShadingPopup(device: d),
      );
    }

    // Gordijn: open/sluit-pijlen; jaloezie/rol: pijl omhoog/omlaag.
    final moveUpArrow = horizontalControls
        ? DeviceArrowDirection.horizontalOpen
        : DeviceArrowDirection.up;
    final moveDownArrow = horizontalControls
        ? DeviceArrowDirection.horizontalClose
        : DeviceArrowDirection.down;

    final moveItems = <DeviceControlItem>[
      if (hasUpDown)
        DeviceControlItem(
          arrow: moveUpArrow,
          label: context.l10n.deviceOpen,
          labelMode: DeviceControlLabelMode.iconOnly,
          onTap: () => move('up'),
        ),
      if (hasStopGa)
        DeviceControlItem(
          icon: Icons.stop_circle_outlined,
          label: context.l10n.deviceStop,
          labelMode: DeviceControlLabelMode.iconOnly,
          onTap: () => move('stop'),
        ),
      if (hasUpDown)
        DeviceControlItem(
          arrow: moveDownArrow,
          label: context.l10n.deviceClose,
          labelMode: DeviceControlLabelMode.iconOnly,
          onTap: () => move('down'),
        ),
    ];

    final tiltItems = <DeviceControlItem>[
      DeviceControlItem(
        arrow: DeviceArrowDirection.tiltCounterClockwise,
        label: 'Tuimel open',
        labelMode: DeviceControlLabelMode.iconOnly,
        onTap: () => nudgeSlat(-5),
      ),
      DeviceControlItem(
        arrow: DeviceArrowDirection.tiltClockwise,
        label: 'Tuimel dicht',
        labelMode: DeviceControlLabelMode.iconOnly,
        onTap: () => nudgeSlat(5),
      ),
    ];

    final header = Row(
      crossAxisAlignment: DeviceTileLayout.iconRowAlignment,
      children: [
        GestureDetector(
          onLongPress: openPopup,
          child: isPositionActuator
              ? DeviceTileIconBadge(icon: Icons.vertical_split_outlined)
              : hasPosition
                  ? _ShadingPositionStateIcon(
                      subtype: subtype,
                      position: position,
                      isMoving: isMoving,
                      closingWhileMoving: isMoving
                          ? _shadingMoveIsClosing(_lastMoveDirection)
                          : null,
                    )
                  : DeviceTileIconBadge(
                      glyph: ShadingSubtypeGlyph(
                        subtype: subtype,
                        size: DeviceControlBar.tileGlyphSize,
                        color: LuxeColors.ink,
                      ),
                    ),
        ),
        SizedBox(width: DeviceTileLayout.iconGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr(context, d.name), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              if (isPositionActuator) ...[
                const SizedBox(height: DeviceTileLayout.titleStatusGap),
                Text(
                  hasPosition
                      ? tr(context, d.positionActuatorStatusLabel(busPosition))
                      : tr(context, 'Positie-aansturing'),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ],
          ),
        ),
        if (hasPosition)
          GestureDetector(
            onTap: openPopup,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                Icons.tune_rounded,
                size: 32,
                color: LuxeColors.ink,
              ),
            ),
          ),
      ],
    );

    final hasMoveBar = moveItems.isNotEmpty;
    final hasTiltBar = (isJalousie || isPositionActuator) && hasSlat;

    final controlGap = DeviceControlBar.sectionSpacing(context);

    return DeviceTileShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (hasMoveBar || hasTiltBar) ...[
            SizedBox(height: controlGap),
            DeviceControlBar.moveAndTiltBlock(
              moveItems: hasMoveBar ? moveItems : const [],
              tiltItems: hasTiltBar ? tiltItems : const [],
              rowGap: controlGap,
            ),
          ],
        ],
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/*  Shading popup (slider dialog)                                       */
/* ------------------------------------------------------------------ */

class _ShadingPopup extends ConsumerStatefulWidget {
  const _ShadingPopup({required this.device});
  final Device device;

  @override
  ConsumerState<_ShadingPopup> createState() => _ShadingPopupState();
}

class _ShadingPopupState extends ConsumerState<_ShadingPopup> {
  double? _dragPos;
  double? _dragSlat;

  @override
  Widget build(BuildContext context) {
    final d = widget.device;
    final bus = ref.watch(busProvider);
    final isPositionActuator = d.type == DeviceType.positionActuator;
    final subtype = d.shadingSubtype;
    final horizontalSlider =
        !isPositionActuator && subtype.usesHorizontalPositionSlider;

    final hasPosition = d.ga['position'] != null || d.isLutronShade;
    final busPosition = _shadingPositionPercent(bus.values, d.ga);
    final position = _dragPos ?? d.positionClosedFromBus(busPosition);

    final slatGa = d.ga['slat_status'] ?? d.ga['slat'];
    final hasSlat = d.ga['slat'] != null || d.lutronSlatIntegrationId != null;
    final slatRaw = slatGa == null ? null : bus.values[slatGa];
    final slatPct =
        _dragSlat ?? (slatRaw is num ? slatRaw.toDouble().clamp(0, 100) : 0.0);

    final hasStopGa = d.ga['stop_step'] != null || d.isLutronShade;
    final hasUpDown = d.ga['up_down'] != null || d.isLutronShade;

    void move(String dir) => ref.read(busProvider.notifier).send({
          'kind': 'shading.move',
          'deviceId': d.id,
          'direction': dir,
        });

    void commitPosition(double v) {
      ref.read(busProvider.notifier).send({
        'kind': 'shading.position',
        'deviceId': d.id,
        'percent': d.positionBusFromClosed(v).round(),
      });
      setState(() => _dragPos = null);
    }

    void commitSlat(double v) {
      ref.read(busProvider.notifier).send({
        'kind': 'shading.slats',
        'deviceId': d.id,
        'percent': v.round(),
      });
      setState(() => _dragSlat = null);
    }

    void nudgeSlat(int delta) {
      final next = (slatPct + delta).round().clamp(0, 100);
      ref.read(busProvider.notifier).send({
        'kind': 'shading.slats',
        'deviceId': d.id,
        'percent': next,
      });
    }

    // Curtain: horizontal slider (left = 0%, right = 100%)
    // Other: vertical slider (top = 0% open, bottom = 100% closed)
    Widget positionSlider;
    if (horizontalSlider) {
      positionSlider = _buildHSlider(
        value: position,
        onChanged: (v) => setState(() => _dragPos = v),
        onChangeEnd: commitPosition,
        accent: LuxeColors.brass,
      );
    } else {
      // Vertical: top = open (0%), bottom = closed (100%)
      // RotatedBox quarterTurns:1 maps left→top, right→bottom
      // Labels placed outside the slider to avoid overlapping the thumb
      positionSlider = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(context.l10n.deviceOpen,
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: LuxeColors.inkFaint)),
          SizedBox(height: 4),
          RotatedBox(
            quarterTurns: 1,
            child: SizedBox(
              width: 200,
              child: _buildHSlider(
                value: position,
                onChanged: (v) => setState(() => _dragPos = v),
                onChangeEnd: commitPosition,
                accent: LuxeColors.brass,
              ),
            ),
          ),
          SizedBox(height: 4),
          Text('Gesloten',
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: LuxeColors.inkFaint)),
        ],
      );
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: 32, vertical: 40),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 340),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(
                color: Colors.black26, blurRadius: 24, offset: Offset(0, 8))
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Padding(
              padding:
                  const EdgeInsets.fromLTRB(20, 16, 8, 0),
              child: Row(
                children: [
                  isPositionActuator
                      ? Icon(Icons.vertical_split_outlined,
                          size: DeviceControlIcons.size, color: LuxeColors.ink)
                      : ShadingSubtypeGlyph(
                          subtype: subtype,
                          size: DeviceControlIcons.size,
                          color: LuxeColors.ink,
                        ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(tr(context, d.name),
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            // Position %
            if (hasPosition)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  isPositionActuator
                      ? tr(
                          context,
                          d.positionActuatorStatusLabel(
                            d.positionBusFromClosed(position),
                          ),
                        )
                      : '${position.round()}%',
                  style: Theme.of(context)
                      .textTheme
                      .displaySmall
                      ?.copyWith(
                          color: LuxeColors.brass,
                          fontWeight: FontWeight.w600),
                ),
              ),
            // Slider
            if (hasPosition)
              Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: 12, vertical: 8),
                child: positionSlider,
              ),
            // Slat controls
            if (hasSlat) ...[
              const Divider(height: 24, indent: 20, endIndent: 20),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Text(context.l10n.deviceSlats,
                        style: Theme.of(context).textTheme.labelLarge),
                    const Spacer(),
                    Text('${slatPct.round()}%',
                        style: Theme.of(context).textTheme.bodyMedium),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 4),
                child: _buildHSlider(
                  value: slatPct,
                  onChanged: (v) => setState(() => _dragSlat = v),
                  onChangeEnd: commitSlat,
                  accent: LuxeColors.brassDeep,
                ),
              ),
            ],
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  static Widget _buildHSlider({
    required double value,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
    Color? accent,
  }) {
    final accentColor = accent ?? LuxeColors.brass;
    return Builder(
      builder: (context) => SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 4,
          activeTrackColor: accentColor.withValues(alpha: 0.6),
          inactiveTrackColor: LuxeColors.line,
          thumbColor: LuxeColors.brass,
          overlayShape: SliderComponentShape.noOverlay,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 12),
        ),
        child: Slider(
          value: value.clamp(0, 100),
          min: 0,
          max: 100,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ),
    );
  }
}

class _MiniBtn extends StatelessWidget {
  const _MiniBtn({
    required this.label,
    required this.icon,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: LuxeColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: LuxeColors.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: DeviceControlIcons.size, color: LuxeColors.ink),
            SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: LuxeColors.ink,
                )),
          ],
        ),
      ),
    );
  }
}

/* --------------------------------------------------------------------- */
/*  Climate                                                              */
/* --------------------------------------------------------------------- */

bool _climateDemandActive(dynamic value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value > 0;
  return false;
}

/// DPT 1.100: 1 = verwarmen, 0 = koelen.
bool _climateIsHeating(dynamic hvacRaw, {required bool defaultHeat}) {
  if (hvacRaw == null) return defaultHeat;
  if (hvacRaw is bool) return hvacRaw;
  if (hvacRaw is num) return hvacRaw != 0;
  if (hvacRaw is String) {
    final s = hvacRaw.trim().toLowerCase();
    if (s == '1' || s == 'true' || s == 'heat') return true;
    if (s == '0' || s == 'false' || s == 'cool') return false;
  }
  return defaultHeat;
}

String _formatHvacLockForDialog(
  BuildContext context,
  HvacSwitchLockDuration lockDuration,
) {
  if (!lockDuration.hasLock) return '';
  final hours = lockDuration.hours;
  final minutes = lockDuration.minutes;
  if (hours > 0 && minutes > 0) {
    return tr(context, '{hours} uur en {minutes} minuten')
        .replaceAll('{hours}', '$hours')
        .replaceAll('{minutes}', '$minutes');
  }
  if (hours > 0) {
    return hours == 1
        ? tr(context, '1 uur')
        : tr(context, '{hours} uur').replaceAll('{hours}', '$hours');
  }
  return minutes == 1
      ? tr(context, '1 minuut')
      : tr(context, '{minutes} minuten').replaceAll('{minutes}', '$minutes');
}

String _hvacSwitchNotice(
  BuildContext context,
  HvacSwitchLockDuration lockDuration,
) {
  if (lockDuration.hasLock) {
    final lockText = _formatHvacLockForDialog(context, lockDuration);
    return tr(
      context,
      'Let op: omschakelen kan niet direct ongedaan worden gemaakt. '
          'Na omschakeling wordt de functie voor {lockText} vergrendeld '
          'om het systeem te beschermen.',
    ).replaceAll('{lockText}', lockText);
  }
  return tr(
    context,
    'Let op: omschakelen kan niet direct ongedaan worden gemaakt. '
        'Het is niet efficiënt om meerdere keren per etmaal om te schakelen.',
  );
}

String _hvacLockRemainingLabel(BuildContext context, Duration remaining) {
  if (remaining.isNegative) return '';
  final total = (remaining.inMicroseconds + 999999) ~/ 1000000;
  if (total <= 0) return '';
  final h = total ~/ 3600;
  final secInHour = total % 3600;
  if (h > 0) {
    final m = secInHour ~/ 60;
    if (m > 0) {
      return tr(context, 'nog {h} u {m} min')
          .replaceAll('{h}', '$h')
          .replaceAll('{m}', '$m');
    }
    return h == 1
        ? tr(context, 'nog 1 uur')
        : tr(context, 'nog {h} uur').replaceAll('{h}', '$h');
  }
  if (total > 60) {
    final m = (total + 59) ~/ 60;
    return tr(context, 'nog {m} min').replaceAll('{m}', '$m');
  }
  return total == 1
      ? tr(context, 'nog 1 sec')
      : tr(context, 'nog {n} sec').replaceAll('{n}', '$total');
}

class ClimateTile extends ConsumerStatefulWidget {
  const ClimateTile({super.key, required this.device});
  final Device device;

  @override
  ConsumerState<ClimateTile> createState() => _ClimateTileState();
}

class _ClimateTileState extends ConsumerState<ClimateTile> {
  double? _pending;
  Timer? _pendingTimer;
  Timer? _hvacLockTimer;

  @override
  void initState() {
    super.initState();
    _hvacLockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      ref.read(hvacLockProvider.notifier).pruneExpired();
      if (mounted) setState(() {});
    });
  }

  DateTime? _hvacLockUntil(Map<String, int> locks) {
    final ms = locks[widget.device.id];
    if (ms == null) return null;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    if (!dt.isAfter(DateTime.now())) return null;
    return dt;
  }

  Duration? _hvacLockRemaining(DateTime? until) {
    if (until == null) return null;
    final rem = until.difference(DateTime.now());
    if (rem.isNegative || rem.inSeconds <= 0) return null;
    return rem;
  }

  Future<void> _confirmAndSwitchHvac({
    required bool toHeat,
    required bool currentlyHeating,
    required HvacSwitchLockDuration lockDuration,
    required bool hvacSwitchLocked,
  }) async {
    if (toHeat == currentlyHeating || hvacSwitchLocked) return;

    final target = toHeat ? 'Verwarmen' : 'Koelen';
    final confirmed = await showHvacSwitchConfirmDialog(
      context,
      target: target,
      notice: _hvacSwitchNotice(context, lockDuration),
    );
    if (confirmed != true || !mounted) return;

    ref.read(busProvider.notifier).send({
      'kind': 'climate.mode',
      'deviceId': widget.device.id,
      'heat': toHeat,
    });
  }

  @override
  void dispose() {
    _pendingTimer?.cancel();
    _hvacLockTimer?.cancel();
    super.dispose();
  }

  void _adjustSetpoint(double delta, SetpointSpec spec) {
    final bus = ref.read(busProvider);
    final d = widget.device;
    final spV = bus.values[d.ga['setpoint_status'] ?? d.ga['setpoint']];
    final current = _pending ?? (spV is num ? spV.toDouble() : spec.fallback);
    final next = (current + delta).clamp(spec.min, spec.max);
    final rounded = double.parse(next.toStringAsFixed(1));
    _pendingTimer?.cancel();
    setState(() => _pending = rounded);
    ref.read(busProvider.notifier).send({
      'kind': 'climate.setpoint',
      'deviceId': d.id,
      'celsius': rounded,
    });
    // Reset pending after 4s so bus value takes over again.
    _pendingTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _pending = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final d   = widget.device;
    final bus = ref.watch(busProvider);
    final hvacLocks = ref.watch(hvacLockProvider);

    // Temperatures
    final actualV  = bus.values[d.ga['actual_temp']];
    final spV      = bus.values[d.ga['setpoint_status'] ?? d.ga['setpoint']];
    final actual   = actualV is num ? actualV.toDouble() : null;

    // Capabilities + limits from installer config
    final climateCfg    = d.raw['climate'] as Map<String, dynamic>?;
    final spec          = climateSetpointSpecFromConfig(climateCfg);
    final setpoint = _pending ?? (spV is num ? spV.toDouble() : spec.fallback);
    final canHeat       = climateCfg?['canHeat'] as bool? ?? true;
    final canCool       = climateCfg?['canCool'] as bool? ?? false;
    final userCanSwitch = climateCfg?['userCanSwitchMode'] as bool? ?? false;
    final hvacLockDuration =
        HvacSwitchLockDuration.fromClimateConfig(climateCfg);
    final hasHvacControl = canHeat && canCool;

    // Operating modes (DPT 20.102: 1=Comfort 2=Standby 3=Economy 4=BuildingProtection)
    final modesMap = climateCfg?['modes'] as Map<String, dynamic>?;
    final modeGa       = d.ga['mode'];
    final modeStatusGa = d.ga['mode_status'] ?? modeGa;
    final modeRaw      = modeStatusGa != null ? bus.values[modeStatusGa] : null;
    final currentMode  = modeRaw is num ? modeRaw.toInt() : null;
    final showModes    = modeGa != null;

    // HVAC mode status — 1/true = heating, 0/false = cooling
    final hvacStatusGa = d.ga['hvac_mode_status'] ?? d.ga['hvac_mode'];
    final hvacRaw      = hvacStatusGa != null ? bus.values[hvacStatusGa] : null;
    final isHeating = _climateIsHeating(hvacRaw, defaultHeat: canHeat);

    // Warmte-/koudevraag — bit 1 of byte > 0, icoon volgt hvac-modus.
    final heatDemandGa = d.ga['heat_demand'];
    final coolDemandGa = d.ga['cool_demand'];
    final demandGa = isHeating ? heatDemandGa : coolDemandGa;
    final demandActive =
        _climateDemandActive(demandGa != null ? bus.values[demandGa] : null);
    final showDemandIcon = demandGa != null;

    final hvacLockUntil = _hvacLockUntil(hvacLocks);
    final hvacLockRemaining = _hvacLockRemaining(hvacLockUntil);
    final hvacSwitchLocked = hvacLockRemaining != null;

    void sendMode(int value) {
      ref.read(busProvider.notifier).send({
        'kind': 'climate.opmode',
        'deviceId': d.id,
        'mode': value,
      });
    }

    // Build list of enabled operating modes
    final List<({int value, String label, IconData icon})> opModes = [];
    void addMode(int v, String key, String label, IconData icon) {
      final enabled = modesMap == null || modesMap[key] != false;
      if (enabled) opModes.add((value: v, label: label, icon: icon));
    }
    addMode(1, 'comfort',   'Comfort',   Icons.wb_sunny_outlined);
    addMode(2, 'standby',   'Standby',   Icons.pause_circle_outline_rounded);
    addMode(3, 'economy',   'Economy',   Icons.eco_outlined);
    addMode(4, 'buildingProtection', 'Beveiliging', Icons.shield_outlined);

    Widget? hvacTrailing;
    if (hasHvacControl && userCanSwitch) {
      hvacTrailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _HvacModeButton(
            icon: Icons.local_fire_department_outlined,
            color: _HvacColors.heat,
            selected: isHeating,
            locked: hvacSwitchLocked,
            onTap: hvacSwitchLocked || isHeating
                ? null
                : () => _confirmAndSwitchHvac(
                      toHeat: true,
                      currentlyHeating: isHeating,
                      lockDuration: hvacLockDuration,
                      hvacSwitchLocked: hvacSwitchLocked,
                    ),
          ),
          const SizedBox(width: DeviceControlBar.gap),
          _HvacModeButton(
            icon: Icons.ac_unit_outlined,
            color: _HvacColors.cool,
            selected: !isHeating,
            locked: hvacSwitchLocked,
            onTap: hvacSwitchLocked || !isHeating
                ? null
                : () => _confirmAndSwitchHvac(
                      toHeat: false,
                      currentlyHeating: isHeating,
                      lockDuration: hvacLockDuration,
                      hvacSwitchLocked: hvacSwitchLocked,
                    ),
          ),
        ],
      );
    } else if (canHeat || canCool) {
      hvacTrailing = _HvacModeButton(
        icon: isHeating
            ? Icons.local_fire_department_outlined
            : Icons.ac_unit_outlined,
        color: isHeating ? _HvacColors.heat : _HvacColors.cool,
        selected: true,
      );
    }

    return DeviceTileShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeviceTileLayout.headerRow(
            context: context,
            leading: Stack(
              clipBehavior: Clip.none,
              children: [
                DeviceTileIconBadge(
                  icon: Icons.thermostat_outlined,
                  onTap: () => appOpen(
                    context,
                    '/log/thermostat-${d.id}'
                    '?title=${Uri.encodeComponent(d.name)}'
                    '&mode=${isHeating ? 'heat' : 'cool'}',
                  ),
                ),
                Positioned(
                  right: -3,
                  bottom: -3,
                  child: Container(
                    padding: EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: LuxeColors.brass,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: LuxeColors.surface,
                        width: 1.5,
                      ),
                    ),
                    child: Icon(
                      Icons.show_chart_rounded,
                      size: 10,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(context, d.name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                if (hvacSwitchLocked) ...[
                  const SizedBox(height: DeviceTileLayout.titleStatusGap),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${tr(context, isHeating ? 'Koel blokkade' : 'Verwarm blokkade')} · ${_hvacLockRemainingLabel(context, hvacLockRemaining!)}',
                      maxLines: 1,
                      softWrap: false,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: LuxeColors.inkSoft,
                          ),
                    ),
                  ),
                ],
              ],
            ),
            trailing: hvacTrailing == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: hvacTrailing,
                  ),
          ),

          if (actual != null || showDemandIcon) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            _ClimateMeasuredStatusRow(
              actual: actual,
              isHeating: isHeating,
              showDemandIcon: showDemandIcon,
              demandActive: demandActive,
            ),
          ],

          SizedBox(height: DeviceControlBar.sectionSpacing(context)),
          if (spec.relative) ...[
            Text(
              'VERSCHUIVING',
              style: DeviceControlBar.sectionTitleStyle(context),
            ),
            SizedBox(height: DeviceControlBar.sectionTitleGap),
          ],
          DeviceControlSetpointRow(
            value: setpoint,
            display: spec.tileText(setpoint),
            onDecrease: () => _adjustSetpoint(-spec.step, spec),
            onIncrease: () => _adjustSetpoint(spec.step, spec),
            decimals: spec.decimals,
          ),

          if (showModes && opModes.isNotEmpty) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            DeviceControlSection(
              title: context.l10n.deviceMode,
              child: DeviceControlBar.gridAuto(
                context,
                [
                  for (final m in opModes)
                    DeviceControlItem(
                      icon: m.icon,
                      label: m.label,
                      labelMode: DeviceControlLabelMode.iconOnly,
                      active: currentMode == m.value,
                      onTap: () => sendMode(m.value),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Vierkante verwarm/koel-knop rechtsbovenin de thermostaat-tegel — zelfde
/// formaat (56×56) en stijl als de andere apparaatknoppen.
///
/// • Tikbaar (onTap != null): keuzeknop. Geselecteerde modus krijgt de
///   moduskleur (oranje = verwarmen, blauw = koelen), inactief is wit chrome.
/// • Niet tikbaar (onTap == null): status-weergave wanneer de gebruiker niet
///   zelf mag omschakelen — toont alleen de huidige stand met de moduskleur.
/// • Vergrendeld (locked): grijs, niet bedienbaar.
class _HvacModeButton extends StatefulWidget {
  const _HvacModeButton({
    required this.icon,
    required this.color,
    required this.selected,
    this.onTap,
    this.locked = false,
  });

  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback? onTap;
  final bool locked;

  @override
  State<_HvacModeButton> createState() => _HvacModeButtonState();
}

class _HvacModeButtonState extends State<_HvacModeButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final size = DeviceControlBar.buttonSizeFor(context);
    const radius = DeviceControlBar.buttonRadius;
    final bool highlight = widget.selected && !widget.locked;
    final glyphSize = DeviceControlBar.glyphSizeFor(context);

    final Color iconColor = widget.locked
        ? (widget.selected
            ? widget.color
            : LuxeColors.inkSoft.withValues(alpha: 0.35))
        : widget.selected
            ? widget.color
            : LuxeColors.ink;

    final Widget glyph = Icon(widget.icon, size: glyphSize, color: iconColor);

    Widget square;
    if (highlight) {
      // Geselecteerde modus: gekleurde tint met dezelfde knop-schaduw.
      square = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: DeviceControlBar.buttonShadows(context, active: true),
        ),
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            color: widget.color.withValues(alpha: _pressed ? 0.22 : 0.12),
            border: Border.all(
              color: widget.color.withValues(alpha: _pressed ? 0.75 : 0.45),
            ),
          ),
          child: glyph,
        ),
      );
    } else {
      // Inactief of vergrendeld: standaard witte knop-chrome.
      square = DeviceControlButtonSurface(
        locked: widget.locked,
        pressed: _pressed,
        width: size,
        height: size,
        child: Center(child: glyph),
      );
    }

    if (widget.onTap == null) {
      return SizedBox(width: size, height: size, child: square);
    }
    return SizedBox(
      width: size,
      height: size,
      child: PressScale(
        onTap: widget.onTap!,
        radius: radius,
        onPressedChanged: (pressed) => setState(() => _pressed = pressed),
        child: square,
      ),
    );
  }
}

/// Subtiele tints voor verwarmen/koelen — gedeeld door de keuzeknoppen en
/// de warmte-/koudevraag-indicatoren.
abstract final class _HvacColors {
  /// Subtiele warme tint voor verwarmen.
  static const Color heat = Color(0xFFE07A3F);
  /// Subtiele lichtblauwe tint voor koelen.
  static const Color cool = Color(0xFF5BA7E0);
}

/// Tussenregel: gemeten temperatuur + warmte-/koudevraag.
class _ClimateMeasuredStatusRow extends StatelessWidget {
  const _ClimateMeasuredStatusRow({
    required this.actual,
    required this.isHeating,
    required this.showDemandIcon,
    required this.demandActive,
    this.showMeasuredSlot = false,
    this.accessoryIcon,
    this.accessoryTooltip,
  });

  final double? actual;
  final bool isHeating;
  final bool showDemandIcon;
  final bool demandActive;
  /// Toon thermometer + waarde (of `--°` bij ontbrekende meting).
  final bool showMeasuredSlot;
  /// Icoon achter de meting (bijv. airco-modus).
  final IconData? accessoryIcon;
  final String? accessoryTooltip;

  @override
  Widget build(BuildContext context) {
    final btn = DeviceControlBar.buttonSizeFor(context);
    final glyph = DeviceControlBar.glyphSizeFor(context);

    return Center(
      child: DeviceControlButtonSurface(
        width: DeviceCardScale.climateChipWidth(context),
        height: btn,
        padding: EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.max,
          children: [
            if (showMeasuredSlot || actual != null) ...[
              Icon(
                Icons.device_thermostat_outlined,
                size: glyph + 2,
                color: LuxeColors.inkSoft,
              ),
              SizedBox(width: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    actual != null
                        ? '${actual!.toStringAsFixed(1)}°'
                        : '--°',
                    maxLines: 1,
                    softWrap: false,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontSize:
                              DeviceCardScale.measuredTempFontSize(context),
                          fontWeight: FontWeight.w600,
                          height: 1,
                        ),
                  ),
                ),
              ),
            ],
            if (showDemandIcon) ...[
              if (showMeasuredSlot || actual != null) const SizedBox(width: 8),
              Tooltip(
                message: tr(
                  context,
                  demandActive
                      ? (isHeating
                          ? 'Warmtevraag actief'
                          : 'Koudevraag actief')
                      : (isHeating
                          ? 'Geen warmtevraag'
                          : 'Geen koudevraag'),
                ),
                child: _HvacDemandGlyph(
                  heating: isHeating,
                  active: demandActive,
                ),
              ),
            ] else if (accessoryIcon != null) ...[
              if (showMeasuredSlot || actual != null) const SizedBox(width: 8),
              Tooltip(
                message: accessoryTooltip ?? '',
                child: Icon(
                  accessoryIcon,
                  size: glyph,
                  color: LuxeColors.inkSoft,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Warmte-/koudevraag — alleen icoonkleur, geen apart vakje.
class _HvacDemandGlyph extends StatelessWidget {
  const _HvacDemandGlyph({
    required this.heating,
    required this.active,
  });

  final bool heating;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = heating ? _HvacColors.heat : _HvacColors.cool;
    final icon = heating
        ? Icons.local_fire_department_outlined
        : Icons.ac_unit_outlined;

    return Icon(
      icon,
      size: DeviceControlBar.glyphSizeFor(context),
      color: active ? color : LuxeColors.inkSoft.withValues(alpha: 0.35),
    );
  }
}

class CameraTile extends StatelessWidget {
  const CameraTile({super.key, required this.device});
  final Device device;

  @override
  Widget build(BuildContext context) {
    final pad = DeviceTileLayout.padding(context);
    return GlassCard(
      padding: EdgeInsets.zero,
      radius: 26,
      onTap: () => appOpen(context, '/camera/${device.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(pad.left, pad.top, pad.right, 12),
            child: Row(
              children: [
                Icon(Icons.videocam_outlined,
                    color: LuxeColors.inkSoft, size: 20),
                SizedBox(width: 12),
                Expanded(
                  child: Text(tr(context, device.name),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ),
                Icon(Icons.open_in_full,
                    size: 18, color: LuxeColors.inkSoft),
              ],
            ),
          ),
          Hero(
            tag: 'cam-${device.id}',
            child: ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(26)),
              child: CameraSnapshot(
                cameraId: device.id,
                aspectRatio: CameraInfo.fromDevice(device).aspectRatio,
                fit: BoxFit.cover,
                radius: 0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/* --------------------------------------------------------------------- */
/*  Intercom                                                             */
/* --------------------------------------------------------------------- */

double _intercomTileAspect(Device device) {
  final o = device.raw['intercom'];
  if (o is Map) {
    final aspect = o['aspect'];
    if (aspect is String && aspect.contains(':')) {
      final p = aspect.split(':');
      final w = double.tryParse(p[0]) ?? 0;
      final h = p.length > 1 ? double.tryParse(p[1]) ?? 0 : 0;
      if (w > 0 && h > 0) return w / h;
    }
    if (o['kind'] == 'doorbird') return 16 / 9;
  }
  return 4 / 3;
}

class IntercomTile extends ConsumerWidget {
  const IntercomTile({super.key, required this.device});
  final Device device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pad = DeviceTileLayout.padding(context);
    return GlassCard(
      padding: EdgeInsets.zero,
      radius: 26,
      onTap: () => appOpen(context, '/intercom/${device.id}'),
      shadows: LuxeShadows.brassGlow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(pad.left, pad.top, pad.right, 12),
            child: Row(
              children: [
                Icon(Icons.notifications_outlined,
                    color: LuxeColors.brass, size: 22),
                SizedBox(width: 12),
                Expanded(
                  child: Text(tr(context, device.name),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ),
                FilledButton.tonal(
                  onPressed: () => appOpen(context, '/intercom/${device.id}'),
                  style: FilledButton.styleFrom(
                    backgroundColor: LuxeColors.ink,
                    foregroundColor: LuxeColors.onInk,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 10),
                    textStyle: const TextStyle(
                      fontSize: 11,
                      letterSpacing: 2.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(context.l10n.intercomAnswer),
                ),
              ],
            ),
          ),
          Hero(
            tag: 'intercom-${device.id}',
            child: ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(26)),
              child: CameraSnapshot(
                cameraId: device.id,
                aspectRatio: _intercomTileAspect(device),
                kind: SnapshotKind.intercom,
                fit: BoxFit.cover,
                radius: 0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/* --------------------------------------------------------------------- */
/*  Shared small UI primitives                                           */
/* --------------------------------------------------------------------- */

/* ---------------------------------------------------------------------- */
/*  Fireplace flame bar (step buttons replacing the slider)               */
/* ---------------------------------------------------------------------- */

/// Default 5-step mapping when no stepRanges / legacySteps are configured.
const _kDefaultFlameSteps = [20, 40, 60, 80, 100];

int _pctToDefaultStep(int pct) {
  for (var i = 0; i < _kDefaultFlameSteps.length; i++) {
    if (pct <= _kDefaultFlameSteps[i]) return i + 1;
  }
  return _kDefaultFlameSteps.length;
}

/// Renders the flame-level control as a [DeviceControlBar] of step buttons.
class _FireplaceFlameBar extends StatelessWidget {
  const _FireplaceFlameBar({
    required this.stepRanges,
    required this.legacySteps,
    required this.activeStep,
    required this.onStep,
    this.enabled = true,
    this.title = 'VLAMSTAND',
  });

  final String title;
  final List<Map<String, dynamic>>? stepRanges;
  final int? legacySteps;
  final int activeStep;
  final ValueChanged<int> onStep;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final List<DeviceControlItem> items;
    if (stepRanges != null && stepRanges!.length >= 2) {
      String stepBtnLabel(int i) {
        final raw = stepRanges![i]['label'];
        final custom = raw is String ? raw.trim() : '';
        return custom.isNotEmpty ? custom : '${i + 1}';
      }

      items = [
        for (var i = 0; i < stepRanges!.length; i++)
          DeviceControlItem(
            label: stepBtnLabel(i),
            active: activeStep == i + 1,
            onTap: enabled ? () => onStep(i + 1) : null,
          ),
      ];
    } else if (legacySteps != null && legacySteps! >= 2) {
      items = [
        for (var i = 1; i <= legacySteps!; i++)
          DeviceControlItem(
            label: '$i',
            labelMode: DeviceControlLabelMode.numeric,
            active: activeStep == i,
            onTap: enabled ? () => onStep(i) : null,
          ),
      ];
    } else {
      items = [
        for (var i = 0; i < _kDefaultFlameSteps.length; i++)
          DeviceControlItem(
            label: '${i + 1}',
            labelMode: DeviceControlLabelMode.numeric,
            active: activeStep == i + 1,
            onTap: enabled ? () => onStep(_kDefaultFlameSteps[i]) : null,
          ),
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(context, title),
          style: DeviceControlBar.sectionTitleStyle(context),
        ),
        SizedBox(height: DeviceControlBar.sectionTitleGap),
        DeviceControlBar.singleRow(context, items),
      ],
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.name, required this.hint});
  final String name;
  final String hint;
  @override
  Widget build(BuildContext context) => DeviceTileShell(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr(context, name), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(hint, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      );
}

/* --------------------------------------------------------------------- */
/*  Fireplace                                                            */
/* --------------------------------------------------------------------- */

bool _fireplaceIsDiscrete(Map<String, dynamic> cfg) =>
    cfg['controlMode'] == 'discrete' && cfg['discreteLevel'] is Map;

Map<String, dynamic>? _fireplacePulse(
    Map<String, dynamic>? discrete, String key) {
  final m = discrete?[key];
  return m is Map ? m.cast<String, dynamic>() : null;
}

/// Openhaard uit: hetzelfde kampvuur, iets vager.
class _FireplaceHeaderGlyph extends StatelessWidget {
  const _FireplaceHeaderGlyph({
    required this.on,
    required this.size,
    required this.color,
  });

  final bool on;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: on ? 1 : 0.48,
      child: CampfireIcon(
        size: size,
        color: color,
        animate: false,
      ),
    );
  }
}

class FireplaceTile extends ConsumerStatefulWidget {
  const FireplaceTile({super.key, required this.device});

  final Device device;

  @override
  ConsumerState<FireplaceTile> createState() => _FireplaceTileState();
}

class _FireplaceTileState extends ConsumerState<FireplaceTile> {
  @override
  Widget build(BuildContext context) {
    final device = widget.device;
    final cfg = device.raw['fireplace'] as Map<String, dynamic>?;
    if (cfg == null) {
      return _Placeholder(name: device.name, hint: 'Config ontbreekt');
    }
    final bus = ref.watch(busProvider);
    final fireplaceVirtual = ref.watch(fireplaceVirtualProvider);

    final onOffRaw = cfg['onOff'];
    final onOff = onOffRaw is Map
        ? onOffRaw.cast<String, dynamic>()
        : <String, dynamic>{};
    final discreteMode = _fireplaceIsDiscrete(cfg);
    final statusBits = fireplaceStatusBitsMap(cfg);
    final hasStatusBits = fireplaceHasStatusBits(cfg);
    final onStatusGa = onOff['statusGa'] as String? ?? onOff['ga'] as String?;
    final busOn = onStatusGa != null &&
        onStatusGa.isNotEmpty &&
        (bus.values[onStatusGa] == true || bus.values[onStatusGa] == 1);
    final workingOn = fireplaceWorkingOn(cfg, bus.values);
    final on = workingOn ??
        FireplaceVirtualStore.resolveOn(
          discreteMode: discreteMode,
          virtual: fireplaceVirtual,
          deviceId: device.id,
          busOn: busOn,
        );
    final statusLabel = hasStatusBits
        ? fireplaceComposeStatusLabel(bus.values, statusBits)
        : (on ? context.l10n.commonOn : context.l10n.commonOff);

    final discreteLevel =
        cfg['discreteLevel'] as Map<String, dynamic>?;
    final flame = cfg['flame'] as Map<String, dynamic>?;
    final stepRanges = parseFireplaceStepRanges(flame);
    final legacySteps = (flame?['steps'] as num?)?.toInt();
    final usePctBands =
        stepRanges != null && stepRanges.length >= 2 && flame != null;
    final flameGa = (flame?['ga'] as String?)?.trim();
    final flameVal = (flameGa == null || flameGa.isEmpty)
        ? null
        : bus.values[flameGa];
    final flameRaw = flameVal is num ? flameVal.toInt() : 0;
    final stepUiValue = usePctBands
        ? busPercentToFlameStep(stepRanges, flameRaw.clamp(0, 100))
        : flameRaw;
    final sliderPct =
        (!usePctBands && (legacySteps == null)) ? flameRaw.clamp(0, 100) : 0;
    final legacyBarValue = (!usePctBands && legacySteps != null)
        ? flameRaw.clamp(1, legacySteps)
        : 1;

    // Altijd dezelfde waarschuwing bij aanzetten (analog, discrete, vlamstand).
    Future<bool> confirmFireplaceOn() =>
        maybeConfirm(context, ConfirmPrompt.fireplaceOn);

    Future<void> setOn(bool v) async {
      if (v) {
        if (!await confirmFireplaceOn()) return;
      } else {
        final ok = await maybeConfirm(context, device.confirm?.off);
        if (!ok) return;
      }
      final notifier = ref.read(busProvider.notifier);
      if (v) {
        final onPct = (flame?['onPercent'] as num?)?.round();
        if (onPct != null && flameGa != null && flameGa.isNotEmpty) {
          notifier.patchDimPercent(flameGa, onPct.clamp(0, 100));
        }
      }
      await notifier.send({
        'kind': 'fireplace.on',
        'deviceId': device.id,
        'on': v,
      });
    }

    Future<void> setFlame(int v) async {
      if (!on) return;
      final notifier = ref.read(busProvider.notifier);
      if (flameGa != null && flameGa.isNotEmpty) {
        if (usePctBands) {
          notifier.patchDimPercent(
            flameGa,
            writePercentForFlameStep(
              stepRanges,
              v.clamp(1, stepRanges.length),
            ),
          );
        } else if (legacySteps == null) {
          notifier.patchDimPercent(flameGa, v.clamp(0, 100));
        }
      }
      await notifier.send({
        'kind': 'fireplace.flame',
        'deviceId': device.id,
        'value': v,
      });
    }

    Future<void> sendDiscrete(String action) async {
      if (action == 'on') {
        if (!await confirmFireplaceOn()) return;
      }
      ref.read(busProvider.notifier).send({
        'kind': 'fireplace.discrete',
        'deviceId': device.id,
        'action': action,
      });
    }

    Future<void> toggleOn(bool v) async {
      if (discreteMode) {
        if (v) {
          await sendDiscrete('on');
        } else {
          await sendDiscrete('off');
        }
      } else {
        await setOn(v);
      }
    }

    Widget fireplaceControlBar(List<DeviceControlItem> items) =>
        DeviceControlBar.singleRow(context, items);

    return DeviceTileShell(
      glow: on,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeviceTileLayout.headerRow(
            context: context,
            leading: DeviceTileIconBadge(
              active: on,
              onTap: () => toggleOn(!on),
              glyph: _FireplaceHeaderGlyph(
                on: on,
                size: DeviceCardScale.glyphSize(context),
                color: on ? LuxeColors.brass : LuxeColors.ink,
              ),
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(context, device.name),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: DeviceTileLayout.titleStatusGap),
                Text(
                  tr(
                    context,
                    statusLabel ??
                        (on
                            ? context.l10n.commonOn
                            : context.l10n.commonOff),
                  ),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
            trailing: DeviceTileLayout.trailingSwitch(
                    context: context,
                    value: on,
                    onChanged: toggleOn,
                  ),
          ),
          if (discreteMode && discreteLevel != null) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            fireplaceControlBar([
              if (_fireplacePulse(discreteLevel, 'down') != null)
                DeviceControlItem(
                  icon: Icons.remove,
                  label: 'Lager',
                  labelMode: DeviceControlLabelMode.iconOnly,
                  onTap: () => sendDiscrete('down'),
                ),
              if (_fireplacePulse(discreteLevel, 'up') != null)
                DeviceControlItem(
                  icon: Icons.add,
                  label: 'Hoger',
                  labelMode: DeviceControlLabelMode.iconOnly,
                  onTap: () => sendDiscrete('up'),
                ),
            ]),
          ],
          if (!discreteMode && flame != null) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            Opacity(
              opacity: on ? 1.0 : 0.45,
              child: _FireplaceFlameBar(
                stepRanges: stepRanges,
                legacySteps: legacySteps,
                activeStep: usePctBands
                    ? stepUiValue.clamp(1, stepRanges.length)
                    : legacySteps != null
                        ? legacyBarValue
                        : _pctToDefaultStep(sliderPct),
                enabled: on,
                onStep: setFlame,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/* --------------------------------------------------------------------- */
/*  AC                                                                   */
/* --------------------------------------------------------------------- */

class AcTile extends ConsumerStatefulWidget {
  const AcTile({super.key, required this.device});
  final Device device;

  @override
  ConsumerState<AcTile> createState() => _AcTileState();
}

class _AcTileState extends ConsumerState<AcTile> {
  double? _pendingSp;
  Timer? _pendingSpTimer;

  @override
  void dispose() {
    _pendingSpTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.device.raw['ac'] as Map<String, dynamic>?;
    if (cfg == null) {
      return _Placeholder(name: widget.device.name, hint: 'AC-config ontbreekt');
    }
    final bus = ref.watch(busProvider);

    final onOff = (cfg['onOff'] as Map).cast<String, dynamic>();
    final onStatusGa = onOff['statusGa'] as String? ?? onOff['ga'] as String;
    final on = bus.values[onStatusGa] == true || bus.values[onStatusGa] == 1;

    final sp = (cfg['setpoint'] as Map).cast<String, dynamic>();
    final spStatusGa = sp['statusGa'] as String? ?? sp['ga'] as String;
    final spVal = bus.values[spStatusGa];
    final spec = acSetpointSpec(widget.device);
    final setpoint =
        _pendingSp ?? (spVal is num ? spVal.toDouble() : spec.fallback);

    final actualGa = (cfg['actualTemp'] as Map?)?['ga'] as String?;
    final actualV = actualGa == null ? null : bus.values[actualGa];
    final actual = actualV is num ? actualV.toDouble() : null;

    final mode = cfg['mode'] as Map<String, dynamic>?;
    final modeOptions = (mode?['options'] as List?)
            ?.cast<Map<String, dynamic>>() ??
        const <Map<String, dynamic>>[];
    final modeVisibility =
        (cfg['modeVisibility'] as Map?)?.cast<String, dynamic>();
    final visibleModeOptions =
        acVisibleModeOptions(modeOptions, modeVisibility);
    final modeStatusGa =
        mode?['statusGa'] as String? ?? mode?['ga'] as String?;
    final modeVal = modeStatusGa == null ? null : bus.values[modeStatusGa];
    final activeMode = modeVal is num ? modeVal.toInt() : null;

    final heatModeValue = acHvacModeValue(visibleModeOptions, heat: true);
    final coolModeValue = acHvacModeValue(visibleModeOptions, heat: false);
    final isHeating = activeMode != null && activeMode == heatModeValue;
    final isCooling = activeMode != null && activeMode == coolModeValue;
    final inHvacMode = isHeating || isCooling;

    final fanSpeed = cfg['fanSpeed'] as Map<String, dynamic>?;
    final fanStatusGa =
        fanSpeed?['statusGa'] as String? ?? fanSpeed?['ga'] as String?;
    final fanVal = fanStatusGa == null ? null : bus.values[fanStatusGa];
    final activeFan = fanVal is num ? fanVal : null;

    void commitSp(double v) {
      final rounded = double.parse(v.toStringAsFixed(spec.decimals));
      _pendingSpTimer?.cancel();
      setState(() => _pendingSp = rounded);
      ref.read(busProvider.notifier).send({
        'kind': 'ac.setpoint',
        'deviceId': widget.device.id,
        'celsius': rounded,
      });
      _pendingSpTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _pendingSp = null);
      });
    }

    final showDemandIcon = on && inHvacMode;
    final demandActive = showDemandIcon;

    IconData acHeaderIcon = Icons.ac_unit_outlined;
    String? acActiveModeLabel;
    if (activeMode != null) {
      for (final o in modeOptions) {
        if ((o['value'] as num).toInt() == activeMode) {
          acActiveModeLabel = o['label'] as String?;
          acHeaderIcon = deviceControlOptionIcon(
            iconKey: o['icon'] as String?,
            label: o['label'] as String,
          );
          break;
        }
      }
    }

    final hasMeasuredTempConfig = actualGa != null;

    return DeviceTileShell(
      glow: on,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeviceTileLayout.headerRow(
            context: context,
            leading: DeviceTileIconBadge(
              icon: acHeaderIcon,
              active: on,
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(context, widget.device.name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: DeviceTileLayout.titleStatusGap),
                Text(
                  on ? context.l10n.commonOn : context.l10n.commonOff,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
            trailing: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: DeviceTileLayout.trailingSwitch(
                context: context,
                value: on,
                onChanged: (v) {
                  ref.read(busProvider.notifier).send({
                    'kind': 'ac.on',
                    'deviceId': widget.device.id,
                    'on': v,
                  });
                },
              ),
            ),
          ),
          SizedBox(height: DeviceControlBar.sectionSpacing(context)),
          _ClimateMeasuredStatusRow(
            actual: hasMeasuredTempConfig ? actual : null,
            showMeasuredSlot: true,
            isHeating: isHeating,
            showDemandIcon: showDemandIcon,
            demandActive: demandActive,
            accessoryIcon:
                !showDemandIcon && activeMode != null && !inHvacMode
                    ? acHeaderIcon
                    : null,
            accessoryTooltip: acActiveModeLabel,
          ),
          SizedBox(height: DeviceControlBar.sectionSpacing(context)),
          DeviceControlSetpointRow(
            value: setpoint,
            decimals: spec.decimals,
            onDecrease: () => commitSp(spec.snap(setpoint - spec.step)),
            onIncrease: () => commitSp(spec.snap(setpoint + spec.step)),
          ),
          if (visibleModeOptions.isNotEmpty || fanSpeed != null) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            DeviceCardBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (visibleModeOptions.isNotEmpty)
                    DeviceControlSection(
                      title: context.l10n.deviceMode,
                      child: DeviceControlBar.gridAuto(
                        context,
                        [
                          for (final o in visibleModeOptions)
                            DeviceControlItem(
                              icon: deviceControlOptionIcon(
                                iconKey: o['icon'] as String?,
                                label: o['label'] as String,
                              ),
                              label: o['label'] as String,
                              labelMode: DeviceControlLabelMode.iconOnly,
                              active: (o['value'] as num).toInt() == activeMode,
                              onTap: () {
                                ref.read(busProvider.notifier).send({
                                  'kind': 'ac.mode',
                                  'deviceId': widget.device.id,
                                  'value': (o['value'] as num).toInt(),
                                });
                              },
                            ),
                        ],
                      ),
                    ),
                  if (visibleModeOptions.isNotEmpty && fanSpeed != null)
                    SizedBox(height: DeviceControlBar.sectionSpacing(context)),
                  if (fanSpeed != null)
                    DeviceControlSection(
                      title: context.l10n.deviceFan,
                      child: DeviceControlBar.gridAuto(
                        context,
                        [
                          for (final o in (fanSpeed['options'] as List)
                              .cast<Map<String, dynamic>>())
                            () {
                              final fanLabel = o['label'] as String;
                              final numeric = deviceControlNumericLabel(fanLabel);
                              return DeviceControlItem(
                                icon: numeric == null
                                    ? deviceControlOptionIcon(label: fanLabel)
                                    : null,
                                label: numeric ?? fanLabel,
                                labelMode: numeric != null
                                    ? DeviceControlLabelMode.numeric
                                    : DeviceControlLabelMode.iconOnly,
                                active: acFanOptionMatches(o, activeFan),
                                onTap: () {
                                  ref.read(busProvider.notifier).send({
                                    'kind': 'ac.fanSpeed',
                                    'deviceId': widget.device.id,
                                    'value': (o['value'] as num).toInt(),
                                  });
                                },
                              );
                            }(),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/* --------------------------------------------------------------------- */
/*  Fan / MV standen                                                     */
/* --------------------------------------------------------------------- */

typedef _StandItem = ({String id, String label});

String _mvActiveStand(
    String model, Map<String, dynamic> mv, Map<String, dynamic> values) {
  if (model == 'mv_1contact') {
    final ga = (mv['switchStatusGa'] as String? ?? '').trim();
    if (ga.isEmpty) return 'low';
    final raw = values[ga];
    return (raw == true || raw == 1) ? 'high' : 'low';
  }
  if (model == 'mv_0_10v') {
    final ga = (mv['statusGa'] as String? ?? '').trim();
    if (ga.isEmpty) return '';
    final raw = values[ga];
    final n = raw is num ? raw : num.tryParse(raw?.toString() ?? '');
    if (n == null) return '';
    final pct = (n / 255 * 100).round();
    final stands = mv['stands'] as List? ?? [];
    var bestDist = 999;
    var active = '';
    for (final s in stands) {
      if (s is Map) {
        final sp = (s['percent'] as num?)?.round() ?? 0;
        if ((pct - sp).abs() < bestDist) {
          bestDist = (pct - sp).abs();
          active = s['id']?.toString() ?? '';
        }
      }
    }
    return active;
  }
  return '';
}

List<_StandItem> _mvStandButtons(
  BuildContext context,
  String model,
  Map<String, dynamic> mv,
) {
  if (model == 'mv_1contact') {
    return [
      (id: 'low', label: tr(context, 'Laag')),
      (id: 'high', label: tr(context, 'Hoog')),
    ];
  }
  if (model == 'mv_scene') {
    return [
      (id: 'low', label: tr(context, 'Laag')),
      (id: 'mid', label: tr(context, 'Midden')),
      (id: 'high', label: tr(context, 'Hoog')),
    ];
  }
  final stands = mv['stands'] as List? ?? [];
  return [
    for (final s in stands)
      if (s is Map)
        (
          id: s['id']?.toString() ?? '',
          label: tr(
            context,
            s['label']?.toString() ?? s['id']?.toString() ?? '',
          ),
        ),
  ];
}

/// Zelfde kaart als mechanische ventilatie: naam + STAND-knoppen.
class _VentStandCard extends StatelessWidget {
  const _VentStandCard({
    required this.name,
    required this.stands,
    required this.activeStand,
    required this.onPress,
    this.extraActiveIds = const [],
    this.headerNote,
  });

  final String name;
  final List<_StandItem> stands;
  final String activeStand;
  final ValueChanged<String> onPress;
  final List<String> extraActiveIds;
  final String? headerNote;

  @override
  Widget build(BuildContext context) {
    final items = [
      for (final s in stands)
        DeviceControlItem(
          label: tr(context, s.label),
          active: activeStand == s.id || extraActiveIds.contains(s.id),
          onTap: () => onPress(s.id),
        ),
    ];
    return DeviceTileShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeviceTileLayout.headerRow(
            context: context,
            leading: const DeviceTileIconBadge(icon: Icons.air_outlined),
            content: Text(
              tr(context, name),
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (headerNote != null && headerNote!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6, top: 4),
              child: Text(
                tr(context, headerNote!),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: LuxeColors.brass,
                    ),
              ),
            ),
          SizedBox(height: DeviceControlBar.sectionSpacing(context)),
          if (stands.isNotEmpty)
            DeviceControlSection(
              title: context.l10n.deviceLevel,
              child: DeviceControlBar.grid(
                context,
                items,
                perRow: stands.length <= 3 ? stands.length : 3,
              ),
            ),
        ],
      ),
    );
  }
}

class FanTile extends ConsumerWidget {
  const FanTile({super.key, required this.device});
  final Device device;

  bool _isMv(Map<String, dynamic> cfg) {
    final model = cfg['model'] as String?;
    return model != null && model.startsWith('mv_') && cfg['mv'] is Map;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = device;
    final cfg = d.raw['fan'] as Map<String, dynamic>?;
    if (cfg == null) {
      return _Placeholder(name: d.name, hint: 'Fan-config ontbreekt');
    }

    if (_isMv(cfg)) {
      final model = cfg['model'] as String;
      final mv = (cfg['mv'] as Map).cast<String, dynamic>();
      final bus = ref.watch(busProvider);
      return _VentStandCard(
        name: d.name,
        stands: _mvStandButtons(context, model, mv),
        activeStand: _mvActiveStand(model, mv, bus.values),
        onPress: (id) => ref.read(busProvider.notifier).send({
          'kind': 'fan.press',
          'deviceId': d.id,
          'standId': id,
        }),
      );
    }

    if (cfg['onOff'] == null && cfg['speed'] == null) {
      return _Placeholder(
        name: d.name,
        hint: tr(context, 'Kies het ventilatortype in de installer'),
      );
    }

    return _legacyFanCard(context, ref, d, cfg);
  }

  Widget _legacyFanCard(
    BuildContext context,
    WidgetRef ref,
    Device d,
    Map<String, dynamic> cfg,
  ) {
    final bus = ref.watch(busProvider);
    final onOff = (cfg['onOff'] as Map?)?.cast<String, dynamic>();
    final statusGa = onOff == null
        ? null
        : onOff['statusGa'] as String? ?? onOff['ga'] as String?;
    final on = statusGa != null &&
        (bus.values[statusGa] == true || bus.values[statusGa] == 1);

    final speedCfg = cfg['speed'] as Map?;
    final speedMode = speedCfg?['speedMode'] as String? ??
        ((speedCfg?['steps'] != null) ? 'steps' : 'percent');
    final steps = (speedCfg?['steps'] as num?)?.toInt() ?? 3;
    final stepLabels = (speedCfg?['stepLabels'] as List?)
        ?.map((e) => e?.toString() ?? '')
        .toList();
    final speedStatusGa =
        speedCfg?['statusGa'] as String? ?? speedCfg?['ga'] as String?;
    final busLevel = speedStatusGa == null
        ? 0.0
        : (bus.values[speedStatusGa] is num
            ? (bus.values[speedStatusGa] as num).toDouble()
            : 0.0);

    late final List<_StandItem> stands;
    late final String activeStand;
    if (speedCfg != null && speedMode == 'steps') {
      stands = [
        for (int i = 1; i <= steps; i++)
          (
            id: '$i',
            label: (stepLabels != null &&
                    i - 1 < stepLabels.length &&
                    stepLabels[i - 1].isNotEmpty)
                ? tr(context, stepLabels[i - 1])
                : tr(context, 'Stand {n}').replaceAll('{n}', '$i'),
          ),
      ];
      activeStand = '${busLevel.round().clamp(0, steps)}';
    } else if (speedCfg != null && speedMode == 'byte') {
      const levels = [0, 64, 128, 192, 255];
      stands = [for (final v in levels) (id: '$v', label: '$v')];
      final nearest = levels.reduce(
        (a, b) => (busLevel.round() - a).abs() <= (busLevel.round() - b).abs()
            ? a
            : b,
      );
      activeStand = '$nearest';
    } else if (speedCfg != null) {
      const levels = [0, 25, 50, 75, 100];
      stands = [for (final v in levels) (id: '$v', label: '$v%')];
      final nearest = levels.reduce(
        (a, b) => (busLevel.round() - a).abs() <= (busLevel.round() - b).abs()
            ? a
            : b,
      );
      activeStand = '$nearest';
    } else {
      stands = [
        (id: 'off', label: tr(context, 'Laag')),
        (id: 'on', label: tr(context, 'Hoog')),
      ];
      activeStand = on ? 'on' : 'off';
    }

    void press(String id) {
      if (id == 'on' || id == 'off') {
        ref.read(busProvider.notifier).send({
          'kind': 'fan.on',
          'deviceId': d.id,
          'on': id == 'on',
        });
        return;
      }
      final value = int.tryParse(id);
      if (value == null) return;
      if (onOff != null) {
        ref.read(busProvider.notifier).send({
          'kind': 'fan.on',
          'deviceId': d.id,
          'on': true,
        });
      }
      ref.read(busProvider.notifier).send({
        'kind': 'fan.speed',
        'deviceId': d.id,
        'value': value,
      });
    }

    return _VentStandCard(
      name: d.name,
      stands: stands,
      activeStand: activeStand,
      onPress: press,
    );
  }
}

class UniversalTile extends ConsumerWidget {
  const UniversalTile({super.key, required this.device});
  final Device device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = device.raw['universal'] as Map<String, dynamic>?;
    if (cfg == null) {
      return _Placeholder(
          name: device.name, hint: 'Universeel config ontbreekt');
    }
    final allButtons =
        (cfg['buttons'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final iconName = cfg['icon'] as String?;
    final iconData = universalIconData(iconName);
    final headerGlyph = universalIconGlyph(
          iconName,
          size: DeviceCardScale.glyphSize(context),
          color: LuxeColors.ink,
        ) ??
        iconWidgetForData(
          iconData,
          size: DeviceCardScale.glyphSize(context),
          color: LuxeColors.ink,
        );
    final bus = ref.watch(busProvider);
    final layout = universalPanelLayout(cfg);
    final levelRaw = cfg['level'];
    final level = levelRaw is Map
        ? Map<String, dynamic>.from(
            levelRaw.map((k, v) => MapEntry(k.toString(), v)),
          )
        : null;
    final levelRanges = parseFireplaceStepRanges(level);
    final levelGa = (level?['ga'] as String?)?.trim() ?? '';

    bool standsEnabled(List<Map<String, dynamic>> buttons) {
      final watched = [
        for (final b in buttons)
          if ((b['statusGa'] as String?)?.trim().isNotEmpty == true) b,
      ];
      if (watched.isEmpty) return true;
      return watched.any((b) => _isButtonOn(b, bus));
    }

    Widget standBar(bool enabled) {
      final ranges = levelRanges;
      if (ranges == null || ranges.length < 3 || levelGa.isEmpty) {
        return const SizedBox.shrink();
      }
      final raw = bus.values[levelGa];
      final pct = raw is num ? raw.round().clamp(0, 100) : 0;
      final step = busPercentToFlameStep(ranges, pct);
      return Padding(
        padding: EdgeInsets.only(top: DeviceControlBar.sectionSpacing(context)),
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: _FireplaceFlameBar(
            title: context.l10n.deviceLevel,
            stepRanges: ranges,
            legacySteps: null,
            activeStep: step.clamp(1, ranges.length),
            enabled: enabled,
            onStep: (stepNo) async {
              final write = writePercentForFlameStep(ranges, stepNo);
              final notifier = ref.read(busProvider.notifier);
              notifier.patchDimPercent(levelGa, write);
              await notifier.send({
                'kind': 'universal.level',
                'deviceId': device.id,
                'value': stepNo,
              });
            },
          ),
        ),
      );
    }

    Future<void> press(Map<String, dynamic> b, {bool? on, bool long = false}) async {
      final id = b['id'] as String;
      final promptJson = long ? b['confirmLong'] : b['confirm'];
      final prompt =
          ConfirmPrompt.fromJson(promptJson) ?? device.confirm?.actions[id];
      final ok = await maybeConfirm(context, prompt);
      if (!ok || !context.mounted) return;

      final cfg = ref.read(configProvider).value;
      final label = (b['label'] as String?)?.trim();
      final gate = doorConfirmWhenArmedEnabled(
        device,
        cfg,
        buttonLabel: label,
      );
      final deviceName = device.name.trim();
      final action = PendingKnxUniversalPress(
        deviceId: device.id,
        buttonId: id,
        // Banner op het alarmscherm: apparaatnaam, niet de knop ("Open").
        label: deviceName.isNotEmpty
            ? deviceName
            : ((label != null && label.isNotEmpty) ? label : device.id),
        on: on,
        long: long,
      );
      if (gate) {
        await runDoorOrDisarmFirst(
          context,
          ref,
          action: action,
          requireDisarmWhenArmed: true,
        );
        return;
      }
      await action.execute(ref);
    }

    bool hasLongPress(Map<String, dynamic> b) {
      if (layout == 'switch') return false;
      if (b['sceneStoreOnLong'] == true) return true;
      return b['actionLong'] != null;
    }

    Duration longPressDurationOf(Map<String, dynamic> b) {
      final n = (b['longPressMs'] as num?)?.toInt() ?? 500;
      return Duration(milliseconds: n.clamp(200, 3000));
    }

    DeviceControlItem controlItem(Map<String, dynamic> b) {
      final btnIcon = b['icon'] as String?;
      final glyph = universalIconGlyph(
            btnIcon,
            size: DeviceControlIcons.size,
            color: LuxeColors.ink,
          ) ??
          iconWidgetForData(
            btnIcon != null ? universalIconData(btnIcon) : null,
            size: DeviceControlIcons.size,
            color: LuxeColors.ink,
          );
      return DeviceControlItem(
        label: b['label'] as String? ?? '',
        icon: glyph == null
            ? (btnIcon != null
                ? universalIconData(btnIcon)
                : deviceControlOptionIcon(label: b['label'] as String?))
            : null,
        glyph: glyph,
        labelMode: DeviceControlLabelMode.iconOnly,
        active: _isButtonOn(b, bus),
        onTap: () => press(b),
        onLongPress: hasLongPress(b) ? () => press(b, long: true) : null,
        longPressDuration: hasLongPress(b) ? longPressDurationOf(b) : null,
      );
    }

    if (layout == 'switch') {
      final shown = allButtons.take(kUniversalMaxButtons).toList();
      if (shown.length == 1) {
        final b = shown.first;
        final on = _isButtonOn(b, bus);
        final btnIcon = b['icon'] as String?;
        final leadingIcon =
            btnIcon != null ? universalIconData(btnIcon) : iconData;
        final leadingGlyph = universalIconGlyph(
              btnIcon ?? iconName,
              size: DeviceCardScale.glyphSize(context),
              color: on ? LuxeColors.brass : LuxeColors.ink,
            ) ??
            iconWidgetForData(
              leadingIcon,
              size: DeviceCardScale.glyphSize(context),
              color: on ? LuxeColors.brass : LuxeColors.ink,
            );
        return DeviceTileShell(
          glow: on,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DeviceTileLayout.headerRow(
                context: context,
                leading: DeviceTileIconBadge(
                  icon: leadingGlyph == null ? leadingIcon : null,
                  glyph: leadingGlyph,
                  active: on,
                  onTap: () => press(b, on: !on),
                ),
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(tr(context, device.name),
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: DeviceTileLayout.titleStatusGap),
                    Text(on ? context.l10n.deviceOn : context.l10n.deviceOff,
                        style: Theme.of(context).textTheme.bodyMedium),
                  ],
                ),
                trailing: DeviceTileLayout.trailingSwitch(
                  context: context,
                  value: on,
                  onChanged: (want) => press(b, on: want),
                ),
              ),
              standBar(on),
            ],
          ),
        );
      }
      return DeviceTileShell(
        glow: shown.any((b) => _isButtonOn(b, bus)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DeviceTileLayout.headerRow(
              context: context,
              leading: DeviceTileIconBadge(
                icon: headerGlyph == null ? iconData : null,
                glyph: headerGlyph,
              ),
              content: Text(tr(context, device.name),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700)),
            ),
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'Geen schakelaars geconfigureerd.',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: LuxeColors.inkSoft),
                ),
              )
            else
              for (final b in shown)
                Padding(
                  padding: EdgeInsets.only(
                      top: DeviceControlBar.sectionSpacing(context)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _switchRowLabel(b),
                          style: Theme.of(context).textTheme.bodyLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DeviceTileLayout.trailingSwitch(
                        context: context,
                        value: _isButtonOn(b, bus),
                        onChanged: (want) => press(b, on: want),
                      ),
                    ],
                  ),
                ),
            standBar(standsEnabled(shown)),
          ],
        ),
      );
    }

    final shown = allButtons.take(kUniversalMaxButtons).toList();
    final buttonItems = [for (final b in shown) controlItem(b)];

    return DeviceTileShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeviceTileLayout.headerRow(
            context: context,
            leading: DeviceTileIconBadge(
              icon: headerGlyph == null ? iconData : null,
              glyph: headerGlyph,
            ),
            content: Text(tr(context, device.name),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
          if (buttonItems.isNotEmpty) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            DeviceControlBar.singleRow(context, buttonItems),
          ] else
            Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'Geen knoppen geconfigureerd.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: LuxeColors.inkSoft),
              ),
            ),
          standBar(standsEnabled(shown)),
        ],
      ),
    );
  }

  String _switchRowLabel(Map<String, dynamic> b) {
    final raw = (b['label'] as String?)?.trim() ?? '';
    return raw.isEmpty ? 'Schakelaar' : raw;
  }

  bool _isButtonOn(Map<String, dynamic> b, BusState bus) {
    final ga = b['statusGa'] as String?;
    if (ga == null) return false;
    final v = bus.values[ga];
    if (v == null) return false;
    final expected = b['statusOnValue'];
    if (expected == null) return v == true || v == 1;
    if (expected is bool) return v == expected || v == (expected ? 1 : 0);
    return v == expected;
  }
}

/* --------------------------------------------------------------------- */
/*  Shared bits used by the new tiles                                    */
/* --------------------------------------------------------------------- */

class _StepBar extends StatelessWidget {
  const _StepBar({
    required this.steps,
    required this.value,
    required this.onChanged,
    this.allowZero = false,
    this.labels,
  });
  final int steps;
  final int value;
  final ValueChanged<int> onChanged;

  /// When true we include a "0" stop at the start – fans need an explicit off.
  final bool allowZero;

  /// Optional label per step (length must match [steps] when [allowZero] is false).
  final List<String>? labels;

  @override
  Widget build(BuildContext context) {
    final start = allowZero ? 0 : 1;
    final lbl = labels;
    final effectiveLabels =
        lbl != null && lbl.length == steps ? lbl : null;
    return Row(
      children: [
        for (int i = start; i <= steps; i++) ...[
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: Duration(milliseconds: 160),
                height: 48,
                decoration: BoxDecoration(
                  color: i == value ? LuxeColors.ink : LuxeColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: i == value ? LuxeColors.ink : LuxeColors.line,
                  ),
                ),
                alignment: Alignment.center,
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  (effectiveLabels != null &&
                          !allowZero &&
                          i >= 1 &&
                          i <= effectiveLabels.length)
                      ? effectiveLabels[i - 1]
                      : '$i',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize:
                        effectiveLabels != null &&
                                !allowZero &&
                                i >= 1 &&
                                i <= effectiveLabels.length
                            ? 10.5
                            : 14,
                    color:
                        i == value ? LuxeColors.brassGlow : LuxeColors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          if (i < steps) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// WTW / HRV ventilatie tile
// ─────────────────────────────────────────────────────────────────────────────

class WtwTile extends ConsumerStatefulWidget {
  const WtwTile({super.key, required this.device});
  final Device device;

  @override
  ConsumerState<WtwTile> createState() => _WtwTileState();
}

class _WtwTileState extends ConsumerState<WtwTile> {
  int? _minutesOverride;
  DateTime? _boostEndsAt;
  Timer? _tick;
  Timer? _boostMinutesWrite;
  int? _pendingBoostMinutes;

  Device get device => widget.device;

  Map<String, dynamic>? get _zehnder {
    final wtw = device.raw['wtw'] as Map<String, dynamic>?;
    if (wtw == null || wtw['model'] != 'zehnder_comfoConnect') return null;
    final z = wtw['zehnder'];
    return z is Map<String, dynamic> ? z : null;
  }

  Map<String, dynamic>? get _duco {
    final wtw = device.raw['wtw'] as Map<String, dynamic>?;
    if (wtw == null || wtw['model'] != 'duco_connectivity_board') return null;
    final d = wtw['duco'];
    return d is Map<String, dynamic> ? d : null;
  }

  String? get _mvModel {
    final wtw = device.raw['wtw'] as Map<String, dynamic>?;
    final m = wtw?['model'] as String?;
    return (m != null && m.startsWith('mv_')) ? m : null;
  }

  Map<String, dynamic>? get _mv {
    if (_mvModel == null) return null;
    final wtw = device.raw['wtw'] as Map<String, dynamic>?;
    final mv = wtw?['mv'];
    return mv is Map<String, dynamic> ? mv : null;
  }

  Map<String, dynamic>? get _modbus {
    final wtw = device.raw['wtw'] as Map<String, dynamic>?;
    if (wtw == null || wtw['model'] != 'modbus_universal') return null;
    final mb = wtw['modbus'];
    return mb is Map<String, dynamic> ? mb : null;
  }

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final boostLive = _boostEndsAt != null;
      if (!boostLive && ref.read(wtwLogicProvider).forDevice(device.id).isEmpty) {
        return;
      }
      setState(() {
        if (_boostEndsAt != null && !_boostEndsAt!.isAfter(DateTime.now())) {
          _boostEndsAt = null;
        }
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _applyLogicBoostTimer(ref.read(wtwLogicProvider)));
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _boostMinutesWrite?.cancel();
    _flushBoostMinutesWrite();
    super.dispose();
  }

  static String _ga(Map<String, dynamic> z, String key) =>
      (z[key] as String?)?.trim() ?? '';

  static bool _hasGa(Map<String, dynamic> z, String key) =>
      _ga(z, key).isNotEmpty;

  static bool _bitOn(BusState bus, String? ga) {
    final addr = ga?.trim();
    if (addr == null || addr.isEmpty) return false;
    final current = bus.values[addr];
    return current == true || current == 1 || current?.toString() == '1';
  }

  static int _minutesFromSetGa(num v) {
    if (v >= 60) return (v / 60).round().clamp(1, 180);
    return v.round().clamp(1, 180);
  }

  int _busBoostMinutes(Map<String, dynamic> z, BusState bus) {
    for (final key in ['boostTimeStatusGa', 'boostTimeGa']) {
      final ga = (z[key] as String?)?.trim() ?? '';
      if (ga.isEmpty) continue;
      final v = num.tryParse(bus.values[ga]?.toString() ?? '');
      if (v != null) return _minutesFromSetGa(v);
    }
    return (z['minutes'] as num?)?.round().clamp(1, 180) ?? 30;
  }

  int _setMinutes(Map<String, dynamic> z, BusState bus) {
    if (_minutesOverride != null) return _minutesOverride!.clamp(1, 180);
    if (ref.read(wtwLogicProvider).boostActiveFor(device.id)) {
      return (z['minutes'] as num?)?.round().clamp(1, 180) ?? 30;
    }
    return _busBoostMinutes(z, bus);
  }

  void _applyLogicBoostTimer(List<WtwLogicActive> all) {
    final until = all.boostUntilFor(device.id);
    if (until == null) return;
    if (_boostEndsAt != null &&
        (_boostEndsAt!.difference(until).inSeconds.abs() < 2)) {
      return;
    }
    _boostEndsAt = until;
  }

  Duration? _localRemaining() {
    final ends = _boostEndsAt;
    if (ends == null) return null;
    final left = ends.difference(DateTime.now());
    if (left <= Duration.zero) return Duration.zero;
    return left;
  }

  void _armBoost(int minutes) {
    _boostEndsAt = DateTime.now().add(Duration(minutes: minutes));
  }

  void _press(String id, {int? minutes, bool? on}) {
    if (id == 'boost' && on != false) {
      _armBoost(minutes ?? 30);
    } else if (id != 'boost') {
      _boostEndsAt = null;
    }
    final payload = <String, dynamic>{
      'kind': 'wtw.press',
      'deviceId': device.id,
      'buttonId': id,
    };
    if (minutes != null) payload['minutes'] = minutes;
    if (on != null) payload['on'] = on;
    ref.read(busProvider.notifier).send(payload);
    setState(() {});
  }

  void _flushBoostMinutesWrite() {
    final minutes = _pendingBoostMinutes;
    if (minutes == null) return;
    _pendingBoostMinutes = null;
    _boostMinutesWrite?.cancel();
    _boostMinutesWrite = null;
    ref.read(busProvider.notifier).send({
      'kind': 'wtw.setBoostMinutes',
      'deviceId': device.id,
      'minutes': minutes,
    });
  }

  void _setBoostMinutes(int minutes) {
    final clamped = minutes.clamp(1, 180);
    setState(() => _minutesOverride = clamped);
    _pendingBoostMinutes = clamped;
    _boostMinutesWrite?.cancel();
    _boostMinutesWrite = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      _flushBoostMinutesWrite();
    });
  }

  void _nudgeBoostMinutes(int delta) {
    final z = _zehnder;
    if (z == null) return;
    final now = _setMinutes(z, ref.read(busProvider));
    _setBoostMinutes(now + delta);
  }

  @override
  Widget build(BuildContext context) {
    final wtw = device.raw['wtw'] as Map<String, dynamic>?;
    final model = wtw?['model'] as String?;
    if (model == null || model.isEmpty) {
      return _Placeholder(
        name: device.name,
        hint: context.l10n.wtwPickTypeHint,
      );
    }
    final z = _zehnder;
    final duc = _duco;
    final mvCfg = _mv;
    final mvMdl = _mvModel;
    final mbCfg = _modbus;
    if (z == null && duc == null && mvCfg == null && mbCfg == null) {
      return _Placeholder(name: device.name, hint: context.l10n.wtwConfigMissing);
    }
    if (duc != null) return _buildDuco(context, duc);
    if (mvCfg != null && mvMdl != null) return _buildMv(context, mvMdl, mvCfg);
    if (mbCfg != null) return _buildModbus(context, mbCfg);
    final zz = z!;

    final bus = ref.watch(busProvider);
    final logicRuns = ref.watch(wtwLogicProvider).forDevice(device.id);
    ref.listen<List<WtwLogicActive>>(wtwLogicProvider, (prev, next) {
      setState(() => _applyLogicBoostTimer(next));
    });
    final minutes = _setMinutes(zz, bus);
    ref.listen<BusState>(busProvider, (prev, next) {
      if (prev == null) return;
      final on = _bitOn(next, zz['boostStatusGa'] as String?);
      final was = _bitOn(prev, zz['boostStatusGa'] as String?);
      if (on && !was) {
        setState(() {
          final logicUntil = ref.read(wtwLogicProvider).boostUntilFor(device.id);
          if (logicUntil != null) {
            _boostEndsAt = logicUntil;
          } else {
            _armBoost(_busBoostMinutes(zz, next));
          }
        });
      } else if (!on && was) {
        setState(() => _boostEndsAt = null);
      }
    });
    final remaining = _localRemaining();
    final remainingLive = remaining != null && remaining > Duration.zero;
    final boostOn = remainingLive;
    final timeWrite = _hasGa(zz, 'boostTimeGa');
    final timeStatus = _hasGa(zz, 'boostTimeStatusGa');
    final hasBoost = _hasGa(zz, 'boostGa') || _hasGa(zz, 'boostStatusGa');
    final showSetMinutes = timeWrite || timeStatus;
    final showRemaining = hasBoost && remainingLive;

    final autoOn = _bitOn(bus, zz['autoStatusGa'] as String?);

    const speedStands = <({String id, String label})>[
      (id: 'stand1', label: '1'),
      (id: 'stand2', label: '2'),
      (id: 'stand3', label: '3'),
    ];
    final modeStands = <({String id, String label})>[
      (id: 'auto', label: context.l10n.deviceAuto),
      (id: 'away', label: context.l10n.deviceAbsent),
      (id: 'boost', label: context.l10n.deviceBoost),
    ];

    String writeKey(String id) => switch (id) {
          'away' => 'awayGa',
          'stand1' => 'stand1Ga',
          'stand2' => 'stand2Ga',
          'stand3' => 'stand3Ga',
          'auto' => 'autoGa',
          'boost' => 'boostGa',
          _ => '',
        };

    String? statusKey(String id) => switch (id) {
          'away' => 'awayStatusGa',
          'stand1' => 'stand1StatusGa',
          'stand2' => 'stand2StatusGa',
          'stand3' => 'stand3StatusGa',
          'auto' => 'autoStatusGa',
          'boost' => 'boostStatusGa',
          _ => null,
        };

    bool configured(String id) {
      final status = statusKey(id);
      return _hasGa(zz, writeKey(id)) ||
          (status != null && _hasGa(zz, status));
    }

    DeviceControlItem _zehnderBtn(({String id, String label}) s) {
      return DeviceControlItem(
        icon: switch (s.id) {
          'away' => Icons.luggage_outlined,
          'boost' => Icons.rocket_launch_outlined,
          _ => null,
        },
        glyph: s.id == 'auto' ? const _WtwAutoGlyph() : null,
        label: deviceControlNumericLabel(s.label) ?? s.label,
        labelMode: deviceControlNumericLabel(s.label) != null
            ? DeviceControlLabelMode.numeric
            : DeviceControlLabelMode.iconOnly,
        active: s.id == 'boost'
            ? boostOn
            : _bitOn(bus, zz[statusKey(s.id)] as String?),
        onTap: !_hasGa(zz, writeKey(s.id))
            ? null
            : () {
                if (s.id == 'auto') {
                  _press('auto', on: !autoOn);
                } else if (s.id == 'boost') {
                  _press('boost', minutes: minutes, on: true);
                } else {
                  _press(s.id);
                }
              },
      );
    }

    final speedButtons = [
      for (final s in speedStands) if (configured(s.id)) _zehnderBtn(s),
    ];
    final modeButtons = [
      for (final s in modeStands) if (configured(s.id)) _zehnderBtn(s),
    ];

    return DeviceTileShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeviceTileLayout.headerRow(
            context: context,
            leading: DeviceTileIconBadge(icon: Icons.air_outlined),
            content: Text(
              tr(context, device.name),
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (speedButtons.isNotEmpty) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            DeviceControlSection(
              title: context.l10n.deviceLevel,
              child: DeviceControlBar.grid(
                context,
                speedButtons,
                perRow: 3,
              ),
            ),
          ],
          if (modeButtons.isNotEmpty) ...[
            const SizedBox(height: 8),
            DeviceControlSection(
              title: context.l10n.deviceMode,
              child: DeviceControlBar.grid(
                context,
                modeButtons,
                perRow: 3,
              ),
            ),
          ],
          if (logicRuns.isNotEmpty) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            const Divider(height: 1),
            const SizedBox(height: 12),
            const _WtwLogicActiveRow(),
          ],
          if (showSetMinutes || showRemaining) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            const Divider(height: 1),
            const SizedBox(height: 12),
            if (showSetMinutes)
              _WtwSetMinutesRow(
                minutes: minutes,
                onDecrease: timeWrite ? () => _nudgeBoostMinutes(-1) : null,
                onIncrease: timeWrite ? () => _nudgeBoostMinutes(1) : null,
              ),
            if (showRemaining)
              _WtwRemainingRow(
                remaining: remaining,
                active: true,
              ),
          ],
          ..._zehnderStatusRows(zz, bus),
        ],
      ),
    );
  }

  /* ---- Duco Connectivity Board UI ---- */

  static const _ducoStandByte = <String, int>{
    'auto': 0,
    'away': 7,
    'stand1': 8,
    'stand2': 9,
    'stand3': 10,
  };

  static String _ducoActiveStand(BusState bus, String? statusGa) {
    final ga = statusGa?.trim() ?? '';
    if (ga.isEmpty) return 'auto';
    final raw = bus.values[ga];
    final n = raw is num ? raw.round() : int.tryParse(raw?.toString() ?? '');
    if (n == null) return 'auto';
    for (final e in _ducoStandByte.entries) {
      if (e.value == n) return e.key;
    }
    return 'auto';
  }

  Widget _buildDuco(BuildContext context, Map<String, dynamic> duc) {
    final bus = ref.watch(busProvider);
    final logicRuns = ref.watch(wtwLogicProvider).forDevice(device.id);
    final statusGa = duc['statusGa'] as String?;
    final activeStand = _ducoActiveStand(bus, statusGa);
    final commandGa = (duc['commandGa'] as String?)?.trim() ?? '';

    const speedStands = <({String id, String label})>[
      (id: 'stand1', label: '1'),
      (id: 'stand2', label: '2'),
      (id: 'stand3', label: '3'),
    ];
    final modeStands = <({String id, String label})>[
      (id: 'auto', label: context.l10n.deviceAuto),
      (id: 'away', label: context.l10n.deviceAbsent),
    ];

    List<DeviceControlItem> _ducoButtons(
        List<({String id, String label})> stands) {
      return [
        for (final s in stands)
          DeviceControlItem(
            icon: switch (s.id) {
              'away' => Icons.luggage_outlined,
              _ => null,
            },
            glyph: s.id == 'auto' ? const _WtwAutoGlyph() : null,
            label: deviceControlNumericLabel(s.label) ?? s.label,
            labelMode: deviceControlNumericLabel(s.label) != null
                ? DeviceControlLabelMode.numeric
                : DeviceControlLabelMode.iconOnly,
            active: activeStand == s.id,
            onTap: commandGa.isEmpty
                ? null
                : () => _press(s.id),
          ),
      ];
    }

    final hasFault = _hasGa(duc, 'faultGa');
    final hasFilter = _hasGa(duc, 'filterGa');
    final daysGa = _ga(duc, 'filterDaysGa');

    return DeviceTileShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeviceTileLayout.headerRow(
            context: context,
            leading: DeviceTileIconBadge(icon: Icons.air_outlined),
            content: Text(
              tr(context, device.name),
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(height: DeviceControlBar.sectionSpacing(context)),
          DeviceControlSection(
            title: context.l10n.deviceLevel,
            child: DeviceControlBar.grid(
              context,
              _ducoButtons(speedStands),
              perRow: 3,
            ),
          ),
          const SizedBox(height: 8),
          DeviceControlSection(
            title: context.l10n.deviceMode,
            child: DeviceControlBar.grid(
              context,
              _ducoButtons(modeStands),
              perRow: 2,
            ),
          ),
          if (logicRuns.isNotEmpty) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            const Divider(height: 1),
            const SizedBox(height: 12),
            const _WtwLogicActiveRow(),
          ],
          if (hasFault || hasFilter || daysGa.isNotEmpty) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            const Divider(height: 1),
            const SizedBox(height: 12),
            if (hasFault)
              _WtwStatusRow(
                item: {
                  'label': tr(context, 'Storing'),
                  'ga': duc['faultGa'],
                  'dpt': '1.001',
                  'icon0': 'check',
                  'icon1': 'warning',
                },
                bus: bus,
              ),
            if (hasFilter)
              _WtwStatusRow(
                item: {
                  'label': tr(context, 'Filtervervangen'),
                  'ga': duc['filterGa'],
                  'dpt': '1.001',
                  'icon0': 'check',
                  'icon1': 'warning',
                },
                bus: bus,
              ),
            if (daysGa.isNotEmpty)
              _WtwStatusRow(
                item: {
                  'label': tr(context, 'Filtervervangen over'),
                  'ga': daysGa,
                  'dpt': '7.001',
                  'unit': tr(context, 'dagen'),
                },
                bus: bus,
              ),
          ],
        ],
      ),
    );
  }

  /* ---- MV (Mechanische Ventilatie) UI ---- */

  Widget _buildMv(BuildContext context, String model, Map<String, dynamic> mv) {
    final bus = ref.watch(busProvider);
    final logicRuns = ref.watch(wtwLogicProvider).forDevice(device.id);
    return _VentStandCard(
      name: device.name,
      stands: _mvStandButtons(context, model, mv),
      activeStand: _mvActiveStand(model, mv, bus.values),
      extraActiveIds: [for (final r in logicRuns) r.standId],
      headerNote: logicRuns.isNotEmpty ? 'Actief' : null,
      onPress: (id) => _press(id),
    );
  }

  /* ---- Modbus Universal UI ---- */

  Widget _buildModbus(BuildContext context, Map<String, dynamic> mb) {
    final bus = ref.watch(busProvider);
    final logicRuns = ref.watch(wtwLogicProvider).forDevice(device.id);

    final stands = mb['stands'] as List? ?? [];
    final statusGa = (mb['statusGa'] as String? ?? '').trim();
    final statusDpt = mb['statusDpt'] as String? ?? 'byte';

    String activeStand = '';
    if (statusGa.isNotEmpty && stands.isNotEmpty) {
      final raw = bus.values[statusGa];
      if (raw != null) {
        final n = raw is num ? raw : num.tryParse(raw.toString() ?? '');
        if (n != null) {
          if (statusDpt == 'bit') {
            final on = (raw == true || raw == 1);
            for (final s in stands) {
              if (s is Map && ((s['value'] == 1) == on)) {
                activeStand = s['id']?.toString() ?? '';
                break;
              }
            }
          } else {
            final v = n.round();
            int bestDist = 99999;
            for (final s in stands) {
              if (s is Map) {
                final sv = (s['value'] as num?)?.round() ?? 0;
                if ((v - sv).abs() < bestDist) {
                  bestDist = (v - sv).abs();
                  activeStand = s['id']?.toString() ?? '';
                }
              }
            }
          }
        }
      }
    }

    final standButtons = <({String id, String label})>[
      for (final s in stands)
        if (s is Map)
          (
            id: s['id']?.toString() ?? '',
            label: tr(
              context,
              s['label']?.toString() ?? s['id']?.toString() ?? '',
            ),
          ),
    ];

    List<DeviceControlItem> modbusButtons(
        List<({String id, String label})> items) {
      return [
        for (final s in items)
          DeviceControlItem(
            label: s.label,
            active: activeStand == s.id ||
                logicRuns.any((r) => r.standId == s.id),
            onTap: () => _press(s.id),
          ),
      ];
    }

    final diagnostics = mb['diagnostics'] as List? ?? [];

    return DeviceTileShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeviceTileLayout.headerRow(
            context: context,
            leading: DeviceTileIconBadge(icon: Icons.air_outlined),
            content: Text(
              tr(context, device.name),
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (logicRuns.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 6, top: 4),
              child: Text(
                tr(context, 'Actief'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: LuxeColors.brass,
                    ),
              ),
            ),
          ],
          SizedBox(height: DeviceControlBar.sectionSpacing(context)),
          if (standButtons.isNotEmpty)
            DeviceControlSection(
              title: context.l10n.deviceLevel,
              child: DeviceControlBar.grid(
                context,
                modbusButtons(standButtons),
                perRow: standButtons.length <= 4 ? standButtons.length : 3,
              ),
            ),
          if (diagnostics.isNotEmpty) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            const Divider(height: 1),
            const SizedBox(height: 12),
            for (final d in diagnostics)
              if (d is Map && (d['ga'] as String? ?? '').trim().isNotEmpty)
                _ModbusDiagRow(item: d, bus: bus, onReset: (resetGa, resetDpt, resetValue) {
                  final payload = <String, dynamic>{
                    'kind': 'wtw.press',
                    'deviceId': device.id,
                    'buttonId': '__reset__',
                    'resetGa': resetGa,
                    'resetDpt': resetDpt,
                    'resetValue': resetValue,
                  };
                  ref.read(busProvider.notifier).send(payload);
                }),
          ],
        ],
      ),
    );
  }

  List<Widget> _zehnderStatusRows(Map<String, dynamic> z, BusState bus) {
    final hasBoostBlock = _hasGa(z, 'boostTimeGa') ||
        _hasGa(z, 'boostTimeStatusGa') ||
        ((_hasGa(z, 'boostGa') || _hasGa(z, 'boostStatusGa')) &&
            _boostEndsAt != null &&
            _boostEndsAt!.isAfter(DateTime.now()));
    final hasFault = _hasGa(z, 'faultGa');
    final hasFilter = _hasGa(z, 'filterGa');
    final daysGa = _ga(z, 'filterDaysGa');
    if (!hasFault && !hasFilter && daysGa.isEmpty) return const [];

    final rows = <Widget>[
      SizedBox(height: DeviceControlBar.sectionSpacing(context)),
      if (!hasBoostBlock) ...[
        const Divider(height: 1),
        const SizedBox(height: 12),
      ],
    ];

    if (hasFault) {
      rows.add(
        _WtwStatusRow(
          item: {
            'label': tr(context, 'Storing'),
            'ga': z['faultGa'],
            'dpt': '1.001',
            'icon0': 'check',
            'icon1': 'warning',
          },
          bus: bus,
        ),
      );
    }
    if (hasFilter) {
      rows.add(
        _WtwStatusRow(
          item: {
            'label': tr(context, 'Filtervervangen'),
            'ga': z['filterGa'],
            'dpt': '1.001',
            'icon0': 'check',
            'icon1': 'warning',
          },
          bus: bus,
        ),
      );
    }
    if (daysGa.isNotEmpty) {
      rows.add(
        _WtwStatusRow(
          item: {
            'label': tr(context, 'Filtervervangen over'),
            'ga': daysGa,
            'dpt': '7.001',
            'unit': tr(context, 'dagen'),
          },
          bus: bus,
        ),
      );
    }
    return rows;
  }
}

class _WtwAutoGlyph extends StatelessWidget {
  const _WtwAutoGlyph();

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final color = theme.color ?? LuxeColors.ink;
    final size = theme.size ?? DeviceControlBar.tileGlyphSize;
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 1.7),
        ),
        child: Center(
          child: Text(
            'A',
            style: TextStyle(
              color: color,
              fontSize: size * 0.52,
              fontWeight: FontWeight.w700,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

class _WtwMetricRow extends StatelessWidget {
  const _WtwMetricRow({
    required this.label,
    required this.trailing,
    this.alert = false,
  });

  final String label;
  final Widget trailing;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final size = DeviceControlBar.buttonSizeFor(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        height: size,
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: alert ? LuxeColors.danger : LuxeColors.inkSoft,
                      fontWeight: alert ? FontWeight.w600 : FontWeight.w400,
                    ),
              ),
            ),
            trailing,
          ],
        ),
      ),
    );
  }
}

class _WtwSetMinutesRow extends StatelessWidget {
  const _WtwSetMinutesRow({
    required this.minutes,
    this.onDecrease,
    this.onIncrease,
  });
  final int minutes;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;

  @override
  Widget build(BuildContext context) {
    const gap = DeviceControlBar.gap;
    return _WtwMetricRow(
      label: tr(context, 'Boost-tijd'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onDecrease != null) ...[
            _WtwHoldStepButton(icon: Icons.remove, onStep: onDecrease),
            const SizedBox(width: gap),
          ],
          _WtwValueBox(text: _wtwFormatMinutes(context, minutes)),
          if (onIncrease != null) ...[
            const SizedBox(width: gap),
            _WtwHoldStepButton(icon: Icons.add, onStep: onIncrease),
          ],
        ],
      ),
    );
  }
}

class _WtwRemainingRow extends StatelessWidget {
  const _WtwRemainingRow({required this.remaining, required this.active});
  final Duration? remaining;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final left = remaining;
    final counting = active && left != null && left.inSeconds > 0;
    final text = !counting ? '—' : _wtwFormatClock(context, left!);
    return _WtwMetricRow(
      label: tr(context, 'Resterend'),
      trailing: _WtwValueBox(text: text, pulse: counting, active: counting),
    );
  }
}

class _WtwLogicActiveRow extends StatelessWidget {
  const _WtwLogicActiveRow();

  @override
  Widget build(BuildContext context) {
    return _WtwMetricRow(
      label: tr(context, 'Regeling'),
      trailing: _WtwValueBox(
        text: tr(context, 'Actief'),
        pulse: true,
        active: true,
      ),
    );
  }
}

class _WtwHoldStepButton extends StatefulWidget {
  const _WtwHoldStepButton({required this.icon, this.onStep});
  final IconData icon;
  final VoidCallback? onStep;

  @override
  State<_WtwHoldStepButton> createState() => _WtwHoldStepButtonState();
}

class _WtwHoldStepButtonState extends State<_WtwHoldStepButton> {
  Timer? _holdTimer;
  Timer? _repeatTimer;
  int _ticks = 0;
  bool _pressed = false;

  @override
  void dispose() {
    _stop(visual: false);
    super.dispose();
  }

  void _stop({bool visual = true}) {
    _holdTimer?.cancel();
    _holdTimer = null;
    _repeatTimer?.cancel();
    _repeatTimer = null;
    _ticks = 0;
    if (visual && mounted && _pressed) {
      setState(() => _pressed = false);
    } else {
      _pressed = false;
    }
  }

  void _fire() => widget.onStep?.call();

  void _scheduleRepeat() {
    _repeatTimer?.cancel();
    final ms = _ticks <= 4
        ? 280
        : _ticks <= 12
            ? 110
            : 55;
    _repeatTimer = Timer(Duration(milliseconds: ms), () {
      if (!mounted || !_pressed) return;
      _fire();
      _ticks++;
      _scheduleRepeat();
    });
  }

  void _onDown(PointerDownEvent event) {
    if (widget.onStep == null) return;
    _stop(visual: false);
    setState(() => _pressed = true);
    _fire();
    _holdTimer = Timer(const Duration(milliseconds: 380), () {
      if (!mounted || !_pressed) return;
      _ticks = 1;
      _scheduleRepeat();
    });
  }

  void _onUp(PointerEvent event) => _stop();

  @override
  Widget build(BuildContext context) {
    final size = DeviceControlBar.buttonSizeFor(context);
    final disabled = widget.onStep == null;
    final surface = DeviceControlButtonSurface(
      pressed: _pressed,
      width: size,
      height: size,
      child: Center(
        child: Icon(
          widget.icon,
          size: DeviceControlBar.glyphSizeFor(context),
          color: DeviceControlIcons.color(disabled: disabled),
        ),
      ),
    );
    if (disabled) {
      return SizedBox(width: size, height: size, child: surface);
    }
    return Listener(
      onPointerDown: _onDown,
      onPointerUp: _onUp,
      onPointerCancel: _onUp,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        scale: _pressed ? 0.985 : 1.0,
        child: SizedBox(width: size, height: size, child: surface),
      ),
    );
  }
}

class _WtwValueBox extends StatefulWidget {
  const _WtwValueBox({
    required this.text,
    this.pulse = false,
    this.active = false,
    this.alert = false,
  });
  final String text;
  final bool pulse;
  final bool active;
  final bool alert;

  @override
  State<_WtwValueBox> createState() => _WtwValueBoxState();
}

class _WtwValueBoxState extends State<_WtwValueBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.pulse) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _WtwValueBox old) {
    super.didUpdateWidget(old);
    if (widget.pulse && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!widget.pulse && _pulse.isAnimating) {
      _pulse
        ..stop()
        ..value = 1;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = DeviceControlBar.buttonSizeFor(context);
    final color = widget.alert
        ? LuxeColors.danger
        : widget.active
            ? LuxeColors.brass
            : LuxeColors.ink;
    final box = DeviceControlButtonSurface(
      active: widget.active || widget.alert,
      height: size,
      constraints: BoxConstraints(minWidth: size, minHeight: size),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Center(
        child: Text(
          widget.text,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            height: 1,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
    if (!widget.pulse) return box;
    return FadeTransition(
      opacity: Tween<double>(begin: 0.38, end: 1).animate(
        CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
      ),
      child: box,
    );
  }
}

class _WtwStatusSquare extends StatelessWidget {
  const _WtwStatusSquare({required this.icon, required this.alert});
  final IconData icon;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final size = DeviceControlBar.buttonSizeFor(context);
    return DeviceControlButtonSurface(
      active: alert,
      width: size,
      height: size,
      child: Center(
        child: iconWidgetForData(
              icon,
              size: DeviceControlBar.glyphSizeFor(context),
              color: alert ? LuxeColors.danger : LuxeColors.inkSoft,
            ) ??
            Icon(
              icon,
              size: DeviceControlBar.glyphSizeFor(context),
              color: alert ? LuxeColors.danger : LuxeColors.inkSoft,
            ),
      ),
    );
  }
}

String _wtwFormatMinutes(BuildContext context, int minutes) {
  if (minutes <= 59) {
    return tr(context, '{n} min').replaceAll('{n}', '$minutes');
  }
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (m == 0) {
    return tr(context, '{h} u').replaceAll('{h}', '$h');
  }
  return tr(context, '{h} u {m} min')
      .replaceAll('{h}', '$h')
      .replaceAll('{m}', m.toString().padLeft(2, '0'));
}

String _wtwFormatClock(BuildContext context, Duration d) {
  if (d.isNegative) d = Duration.zero;
  if (d.inMinutes >= 60) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    if (m == 0) {
      return tr(context, '{h} u').replaceAll('{h}', '$h');
    }
    return tr(context, '{h} u {m} min')
        .replaceAll('{h}', '$h')
        .replaceAll('{m}', m.toString().padLeft(2, '0'));
  }
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '${d.inMinutes}:$s';
}

class _WtwStatusRow extends StatelessWidget {
  const _WtwStatusRow({required this.item, required this.bus});
  final Map<String, dynamic> item;
  final BusState bus;

  @override
  Widget build(BuildContext context) {
    final label = item['label'] as String? ?? '';
    final ga = item['ga'] as String? ?? '';
    final dpt = item['dpt'] as String? ?? '1.001';
    final unit = item['unit'] as String? ?? '';
    final icon0Key = item['icon0'] as String?;
    final icon1Key = item['icon1'] as String?;
    final rawValue = bus.values[ga];
    final (display, isAlert) = _formatWtwStatus(context, dpt, rawValue, unit);

    final isBit = dpt.startsWith('1.');
    final bitActive = isBit &&
        (rawValue == true || rawValue == 1 || rawValue?.toString() == '1');
    final valueIconKey = isBit && (icon0Key != null || icon1Key != null)
        ? (bitActive ? icon1Key : icon0Key)
        : null;
    final useIconBadge = valueIconKey != null && rawValue != null;

    return _WtwMetricRow(
      label: tr(context, label),
      alert: isAlert,
      trailing: useIconBadge
          ? _WtwStatusSquare(
              icon: kUniversalIconMap[valueIconKey!] ?? Icons.circle,
              alert: isAlert,
            )
          : _WtwValueBox(
              text: rawValue == null ? '—' : display,
              alert: isAlert,
            ),
    );
  }

  static (String, bool) _formatWtwStatus(
    BuildContext context,
    String dpt,
    dynamic raw,
    String unit,
  ) {
    if (raw == null) return ('—', false);
    final unitLabel = unit.isEmpty ? '' : tr(context, unit);
    final suffix = unitLabel.isNotEmpty ? ' $unitLabel' : '';
    if (dpt.startsWith('1.')) {
      final active = raw == true || raw == 1 || raw.toString() == '1';
      return (active ? tr(context, 'Actief') : tr(context, 'OK'), active);
    }
    if (dpt == '7.001') {
      final n = num.tryParse(raw.toString());
      return ('${n?.toInt() ?? raw}$suffix', false);
    }
    return ('$raw$suffix', false);
  }
}


/* ---------- Modbus diagnostic row for user panel ---------------------- */

class _ModbusDiagRow extends StatelessWidget {
  const _ModbusDiagRow({
    required this.item,
    required this.bus,
    this.onReset,
  });
  final Map item;
  final BusState bus;
  final void Function(String ga, String dpt, dynamic value)? onReset;

  @override
  Widget build(BuildContext context) {
    final label = item['label']?.toString() ?? '';
    final ga = (item['ga'] as String? ?? '').trim();
    final dpt = item['dpt'] as String? ?? 'bit';
    final rawValue = ga.isNotEmpty ? bus.values[ga] : null;

    String display;
    bool isAlert = false;
    if (rawValue == null) {
      display = '—';
    } else if (dpt == 'bit') {
      final active = rawValue == true || rawValue == 1 || rawValue.toString() == '1';
      display = active ? tr(context, 'Actief') : tr(context, 'OK');
      isAlert = active;
    } else if (dpt == 'uint16' || dpt == 'byte') {
      final n = num.tryParse(rawValue.toString());
      display = '${n?.toInt() ?? rawValue}';
      if (dpt == 'byte' && n != null && n > 0) isAlert = true;
    } else if (dpt == 'temperature') {
      final n = num.tryParse(rawValue.toString());
      display = n != null ? '${n.toStringAsFixed(1)} °C' : '$rawValue';
    } else {
      display = '$rawValue';
    }

    final resetGa = (item['resetGa'] as String? ?? '').trim();
    final hasReset = resetGa.isNotEmpty && onReset != null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              tr(context, label),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: isAlert ? LuxeColors.danger : null,
                  ),
            ),
          ),
          Text(
            display,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: isAlert ? LuxeColors.danger : null,
                ),
          ),
          if (hasReset) ...[
            const SizedBox(width: 4),
            SizedBox(
              height: 28,
              width: 28,
              child: IconButton(
                padding: EdgeInsets.zero,
                iconSize: 16,
                icon: const Icon(Icons.refresh, size: 16),
                tooltip: 'Reset',
                onPressed: () => onReset!(
                  resetGa,
                  item['resetDpt'] as String? ?? 'bit',
                  item['resetValue'] ?? true,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/* ══════════════════════════════════════════════════════════════════════════
   Meldingen tile – KNX alarm/notification monitor
   ══════════════════════════════════════════════════════════════════════════ */

class MeldingTile extends ConsumerWidget {
  const MeldingTile({super.key, required this.device});
  final Device device;

  static Color _urgencyColor(String urgency) => switch (urgency) {
        'urgent' => const Color(0xFFD32F2F),
        'belangrijk' => const Color(0xFFD97706),
        _ => const Color(0xFFC08500),
      };

  static Color _urgencyBg(String urgency) => switch (urgency) {
        'urgent' => const Color(0xFFFFEBEE),
        'belangrijk' => const Color(0xFFFFF3E0),
        _ => const Color(0xFFFFFDE7),
      };

  static String _urgencyLabel(String urgency) => switch (urgency) {
        'urgent' => 'URGENT',
        'belangrijk' => 'BELANGRIJK',
        _ => 'INFO',
      };

  static IconData _urgencyIcon(String urgency) => switch (urgency) {
        'urgent' => Icons.error_rounded,
        'belangrijk' => Icons.warning_rounded,
        _ => Icons.info_outline_rounded,
      };

  /// Returns true if the KNX bus value means the alert is active.
  static bool isItemActive(
    Map<String, dynamic> item,
    dynamic busVal,
  ) =>
      meldingItemIsActive(item, busVal);

  static List<Map<String, dynamic>> configuredItems(Device device) {
    final cfg = device.raw['melding'] as Map<String, dynamic>? ?? {};
    return (cfg['items'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
  }

  static int activeItemCount(Device device, Map<String, dynamic> busValues) {
    var n = 0;
    for (final item in configuredItems(device)) {
      final ga = item['ga'] as String? ?? '';
      if (isItemActive(item, busValues[ga])) n++;
    }
    return n;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bus = ref.watch(busProvider);
    final cfg = device.raw['melding'] as Map<String, dynamic>? ?? {};
    final rawItems = (cfg['items'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    final urgent = <Map<String, dynamic>>[];
    final belangrijk = <Map<String, dynamic>>[];
    final minderBelangrijk = <Map<String, dynamic>>[];

    for (final item in rawItems) {
      final ga = item['ga'] as String? ?? '';
      final urgency = item['urgency'] as String? ?? 'minder_belangrijk';
      final busVal = bus.values[ga];
      if (meldingItemIsActive(item, busVal)) {
        switch (urgency) {
          case 'urgent':
            urgent.add(item);
          case 'belangrijk':
            belangrijk.add(item);
          default:
            minderBelangrijk.add(item);
        }
      }
    }

    final anyUrgent = urgent.isNotEmpty;
    final anyBelangrijk = belangrijk.isNotEmpty;
    final anyMinder = minderBelangrijk.isNotEmpty;
    final anyActive = anyUrgent || anyBelangrijk || anyMinder;

    // Worst urgency drives the header accent.
    final worstUrgency = anyUrgent
        ? 'urgent'
        : anyBelangrijk
            ? 'belangrijk'
            : anyMinder
                ? 'minder_belangrijk'
                : null;

    final accentColor =
        worstUrgency != null ? _urgencyColor(worstUrgency) : LuxeColors.brass;

    // All active alerts in order of severity.
    final activeAll = [...urgent, ...belangrijk, ...minderBelangrijk];

    return DeviceTileShell(
      glow: anyUrgent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeviceTileLayout.headerRow(
            context: context,
            leading: _MeldingIconBadge(
              urgency: worstUrgency,
              accentColor: accentColor,
            ),
            content: Text(
              tr(context, device.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            trailing: DeviceTileLayout.statusIconSlot(
              context,
              child: Align(
                alignment: Alignment.centerRight,
                child: anyActive
                    ? _MeldingActiveButton(
                        urgency: worstUrgency!,
                        count: activeAll.length,
                      )
                    : _MeldingOkButton(),
              ),
            ),
          ),
          if (rawItems.isEmpty) ...[
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            Text(
              'Geen regels geconfigureerd.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: LuxeColors.inkSoft,
                  ),
            ),
          ] else ...[
            if (anyActive) ...[
              SizedBox(height: DeviceControlBar.sectionSpacing(context)),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (anyUrgent)
                    _MeldingChip(urgency: 'urgent', count: urgent.length),
                  if (anyBelangrijk)
                    _MeldingChip(
                        urgency: 'belangrijk', count: belangrijk.length),
                  if (anyMinder)
                    _MeldingChip(
                        urgency: 'minder_belangrijk',
                        count: minderBelangrijk.length),
                ],
              ),
            ],
            SizedBox(height: DeviceControlBar.sectionSpacing(context)),
            for (final item in rawItems)
              if (meldingItemIsValue(item))
                _MeldingValueRow(
                  item: item,
                  raw: bus.values[item['ga'] as String? ?? ''],
                )
              else
                _MeldingAlertRow(
                  deviceId: device.id,
                  item: item,
                  active: isItemActive(
                    item,
                    bus.values[item['ga'] as String? ?? ''],
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

/// Live meetwaarde op een meldingenmonitor: temperatuur, CO₂, enz.
class _MeldingValueRow extends StatelessWidget {
  const _MeldingValueRow({required this.item, required this.raw});

  final Map<String, dynamic> item;
  final dynamic raw;

  @override
  Widget build(BuildContext context) {
    final dpt = item['dpt'] as String? ?? '9.001';
    final iconKey = item['icon'] as String?;
    final label = tr(context, item['label'] as String? ?? 'Waarde');
    final value = formatMeldingValue(
      dpt,
      raw,
      onLabel: tr(context, 'Aan'),
      offLabel: tr(context, 'Uit'),
    );
    final iconData = (iconKey != null ? kUniversalIconMap[iconKey] : null) ??
        Icons.speed_outlined;
    final btn = DeviceControlBar.buttonSizeFor(context);
    final glyph = DeviceControlBar.glyphSizeFor(context);
    final ink = LuxeColors.ink;

    return Padding(
      padding: const EdgeInsets.only(bottom: DeviceControlBar.gap),
      child: SizedBox(
        height: btn,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DeviceControlBar.buttonRadius),
            color: LuxeColors.ink.withValues(alpha: 0.04),
            border: Border.all(
              color: LuxeColors.ink.withValues(alpha: 0.07),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                const SizedBox(width: 4),
                iconWidgetForData(iconData, size: glyph, color: ink) ??
                    Icon(iconData, size: glyph, color: ink),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontSize: 14,
                          color: ink,
                          fontWeight: FontWeight.w400,
                          height: 1.2,
                        ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  value,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontSize: 14,
                        color: ink,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Vierkant meldingen-icoon — zelfde maat als andere apparaatbadges.
class _MeldingIconBadge extends StatelessWidget {
  const _MeldingIconBadge({
    required this.urgency,
    required this.accentColor,
  });

  final String? urgency;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final size = DeviceCardScale.iconBadgeSize(context);
    final outerR = DeviceCardScale.iconRadius(context);
    const rim = 1.5;
    final innerR = (outerR - rim).clamp(0.0, outerR);
    final glyph = DeviceCardScale.glyphSize(context);
    final active = urgency != null;
    final rimColor = active ? accentColor : LuxeColors.line;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fillColor = active
        ? accentColor.withValues(alpha: 0.14)
        : LuxeColors.surfaceDim.withValues(alpha: isDark ? 0.7 : 0.45);

    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(outerR),
          color: rimColor,
        ),
        child: Padding(
          padding: const EdgeInsets.all(rim),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(innerR),
              color: fillColor,
            ),
            child: Center(
              child: Icon(
                urgency != null
                    ? MeldingTile._urgencyIcon(urgency!)
                    : Icons.announcement_outlined,
                size: glyph,
                color: active ? accentColor : LuxeColors.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Groene OK-indicator — zelfde 56×56 als aan/uit-knop.
class _MeldingOkButton extends StatelessWidget {
  const _MeldingOkButton();

  static const _ok = Color(0xFF2E7D32);

  @override
  Widget build(BuildContext context) {
    final size = DeviceControlBar.buttonSizeFor(context);
    final glyph = DeviceControlBar.glyphSizeFor(context);

    return SizedBox(
      width: size,
      height: size,
      child: DeviceControlButtonSurface(
        width: size,
        height: size,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.check_rounded, size: glyph, color: _ok),
            const SizedBox(height: 2),
            Text(
              'OK',
              style: TextStyle(
                fontSize: glyph * 0.45,
                fontWeight: FontWeight.w700,
                color: _ok,
                height: 1,
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Actieve meldingen — zelfde 56×56 als aan/uit-knop.
class _MeldingActiveButton extends StatelessWidget {
  const _MeldingActiveButton({
    required this.urgency,
    required this.count,
  });

  final String urgency;
  final int count;

  @override
  Widget build(BuildContext context) {
    final size = DeviceControlBar.buttonSizeFor(context);
    final glyph = DeviceControlBar.glyphSizeFor(context);
    final color = MeldingTile._urgencyColor(urgency);

    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DeviceControlBar.buttonRadius),
          boxShadow: DeviceControlBar.buttonShadows(context, active: true),
        ),
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DeviceControlBar.buttonRadius),
            color: color.withValues(alpha: 0.12),
            border: Border.all(color: color.withValues(alpha: 0.45)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(MeldingTile._urgencyIcon(urgency), size: glyph, color: color),
              const SizedBox(height: 2),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: glyph * 0.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                  height: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MeldingChip extends StatelessWidget {
  const _MeldingChip({required this.urgency, required this.count});
  final String urgency;
  final int count;

  @override
  Widget build(BuildContext context) {
    final color = MeldingTile._urgencyColor(urgency);
    final bg = MeldingTile._urgencyBg(urgency);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(MeldingTile._urgencyIcon(urgency), size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            '$count × ${tr(context, MeldingTile._urgencyLabel(urgency))}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _MeldingAlertRow extends ConsumerWidget {
  const _MeldingAlertRow({
    required this.deviceId,
    required this.item,
    this.active = true,
  });
  final String deviceId;
  final Map<String, dynamic> item;
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final urgency = item['urgency'] as String? ?? 'minder_belangrijk';
    final activeColor = MeldingTile._urgencyColor(urgency);
    final quietInk = LuxeColors.inkSoft.withValues(alpha: 0.38);
    final quietMeta = LuxeColors.inkSoft.withValues(alpha: 0.26);
    final iconKey = item['icon'] as String?;
    final label = tr(
      context,
      active
          ? (item['activeLabel'] as String? ??
              item['label'] as String? ??
              'Melding')
          : (item['label'] as String? ?? 'Melding'),
    );
    final iconData =
        (iconKey != null ? kUniversalIconMap[iconKey] : null) ??
            MeldingTile._urgencyIcon(urgency);
    final btn = DeviceControlBar.buttonSizeFor(context);
    final glyph = DeviceControlBar.glyphSizeFor(context);
    final soundKey = meldingItemSoundKey(deviceId, item);
    final isUrgent = urgency == 'urgent';
    final silenced = isUrgent &&
        ref.watch(meldingAlertSilenceProvider).contains(soundKey);
    final canReset = active && meldingItemCanReset(item);

    return Padding(
      padding: const EdgeInsets.only(bottom: DeviceControlBar.gap),
      child: SizedBox(
        height: btn,
        width: double.infinity,
        child: active
            ? DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius:
                      BorderRadius.circular(DeviceControlBar.buttonRadius),
                  boxShadow: DeviceControlBar.buttonShadows(context, active: true),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    borderRadius:
                        BorderRadius.circular(DeviceControlBar.buttonRadius),
                    color: MeldingTile._urgencyBg(urgency),
                    border: Border.all(
                      color: activeColor.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 4),
                      iconWidgetForData(iconData, size: glyph, color: activeColor) ??
                          Icon(iconData, size: glyph, color: activeColor),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontSize: 14,
                                color: activeColor,
                                fontWeight: FontWeight.w600,
                                height: 1.2,
                              ),
                        ),
                      ),
                      if (canReset)
                        TextButton(
                          onPressed: () {
                            final itemId = meldingItemId(item);
                            if (itemId.isEmpty) return;
                            ref.read(busProvider.notifier).send({
                              'kind': 'melding.reset',
                              'deviceId': deviceId,
                              'itemId': itemId,
                            });
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: activeColor,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: Size(0, glyph + 8),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                          ),
                          child: Text(
                            'Reset',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                              color: activeColor,
                            ),
                          ),
                        ),
                      if (isUrgent)
                        IconButton(
                          tooltip: silenced
                              ? 'Geluid aanzetten'
                              : 'Geluid uitzetten',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: BoxConstraints.tightFor(
                            width: glyph + 18,
                            height: glyph + 18,
                          ),
                          onPressed: () => ref
                              .read(meldingAlertSilenceProvider.notifier)
                              .toggle(soundKey),
                          icon: Icon(
                            silenced
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            size: glyph,
                            color: activeColor,
                          ),
                        ),
                      const SizedBox(width: 8),
                      // Urgentie altijd als laatste → tegen de rechterrand.
                      SizedBox(
                        width: 78,
                        child: Text(
                          tr(context, MeldingTile._urgencyLabel(urgency)),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: activeColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius:
                      BorderRadius.circular(DeviceControlBar.buttonRadius),
                  color: LuxeColors.ink.withValues(alpha: 0.04),
                  border: Border.all(
                    color: LuxeColors.ink.withValues(alpha: 0.07),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      const SizedBox(width: 4),
                      iconWidgetForData(iconData, size: glyph, color: quietInk) ??
                          Icon(iconData, size: glyph, color: quietInk),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(
                                fontSize: 14,
                                color: quietInk,
                                fontWeight: FontWeight.w400,
                                height: 1.2,
                                letterSpacing: 0.15,
                              ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 78,
                        child: Text(
                          tr(context, MeldingTile._urgencyLabel(urgency)),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.6,
                            color: quietMeta,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
