import 'dart:convert';

import '../models.dart';
import 'demo_house_json.dart';

/// Tijdschema's uit de embedded demowoning (zelfde als house.json).
List<Schedule> demoOutdoorSchedules() {
  final root = jsonDecode(kDemoHouseJson) as Map<String, dynamic>;
  final raw = root['schedules'];
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map<String, dynamic>)
        Schedule.fromJson(item)
      else if (item is Map)
        Schedule.fromJson(Map<String, dynamic>.from(item)),
  ];
}

Map<String, dynamic> demoSchedulePatches(String id) {
  for (final schedule in demoOutdoorSchedules()) {
    if (schedule.id != id) continue;
    final action = schedule.action;
    if (action is ScheduleSceneAction) return const {};
    if (action is! ScheduleActionsAction) return const {};
    return {for (final step in action.actions) step.ga: step.value};
  }
  return const {};
}
