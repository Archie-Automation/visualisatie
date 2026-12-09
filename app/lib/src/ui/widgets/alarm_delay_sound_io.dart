import 'package:flutter/services.dart';

import '../../alarm_panel_volume.dart';

const _channel = MethodChannel('archie_os/alarm_delay');

/// Laatste paneel-volume (gezet vanuit SatelEntryDelayLayer via [alarmDelaySetVolume]).
double _volume = alarmPanelVolumeDefault;

void alarmDelaySetVolume(double volume) {
  _volume = volume.clamp(0.0, 1.0);
}

Future<void> alarmDelayPrepare() async {}

Future<void> alarmDelayEntry() => _play('entry', loop: true);

Future<void> alarmDelayExitSlow() => _play('slow', loop: true);

Future<void> alarmDelayExitFast() => _play('fast', loop: true);

Future<void> alarmDelayDouble() => _play('double', loop: false);

Future<void> alarmDelayTriple() => _play('triple', loop: false);

Future<void> alarmDelayArmed() => _play('armed', loop: false);

void alarmDelayStop() {
  _playStop();
}

Future<void> _play(String which, {required bool loop}) async {
  try {
    await _channel.invokeMethod<void>('play', {
      'which': which,
      'loop': loop,
      'volume': _volume,
    });
  } catch (_) {}
}

void _playStop() {
  _channel.invokeMethod<void>('stop').then((_) {}, onError: (_) {});
}
