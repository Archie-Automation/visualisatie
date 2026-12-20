import 'models.dart';

enum SceneAutomationKind { schedule, logic }

class SceneAutomationHit {
  const SceneAutomationHit({
    required this.kind,
    required this.name,
    required this.enabled,
  });

  final SceneAutomationKind kind;
  final String name;
  final bool enabled;
}

bool scheduleUsesScene(Schedule schedule, String sceneId) {
  final action = schedule.action;
  if (action is! ScheduleSceneAction) return false;
  if (action.sceneId == sceneId) return true;
  return action.effectiveSteps.any((step) => step.sceneId == sceneId);
}

/// Automatiseringen en logica die [sceneId] aanroepen.
List<SceneAutomationHit> sceneAutomationHits({
  required String sceneId,
  required List<Schedule> schedules,
  required List<LogicSceneRef> logics,
}) {
  final hits = <SceneAutomationHit>[];
  final seen = <String>{};
  for (final schedule in schedules) {
    if (!scheduleUsesScene(schedule, sceneId)) continue;
    final key = 'schedule:${schedule.id}';
    if (!seen.add(key)) continue;
    final name = schedule.name.trim().isEmpty ? schedule.id : schedule.name.trim();
    hits.add(SceneAutomationHit(
      kind: SceneAutomationKind.schedule,
      name: name,
      enabled: schedule.enabled,
    ));
  }
  for (final logic in logics) {
    if (!logic.sceneIds.contains(sceneId)) continue;
    final key = 'logic:${logic.name}';
    if (!seen.add(key)) continue;
    hits.add(SceneAutomationHit(
      kind: SceneAutomationKind.logic,
      name: logic.name,
      enabled: logic.enabled,
    ));
  }
  return hits;
}
