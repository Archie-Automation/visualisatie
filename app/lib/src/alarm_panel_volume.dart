import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Alarm-/Satel-piepvolume op dit Android-paneel (lokaal, niet in house.json).
const alarmPanelVolumePrefsKey = 'alarm_panel_volume_v1';
const alarmPanelVolumeDefault = 0.55;

class AlarmPanelVolumeNotifier extends AsyncNotifier<double> {
  @override
  Future<double> build() async {
    if (kIsWeb) return alarmPanelVolumeDefault;
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getDouble(alarmPanelVolumePrefsKey) ?? alarmPanelVolumeDefault)
        .clamp(0.0, 1.0);
  }

  Future<void> setVolume(double volume) async {
    final v = volume.clamp(0.0, 1.0);
    state = AsyncData(v);
    if (kIsWeb) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(alarmPanelVolumePrefsKey, v);
  }
}

final alarmPanelVolumeProvider =
    AsyncNotifierProvider<AlarmPanelVolumeNotifier, double>(
  AlarmPanelVolumeNotifier.new,
);

double alarmPanelVolumeValue(AsyncValue<double> async) => async.maybeWhen(
      data: (v) => v.clamp(0.0, 1.0),
      orElse: () => alarmPanelVolumeDefault,
    );
