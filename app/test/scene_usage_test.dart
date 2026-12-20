import 'package:archie_os/src/models.dart';
import 'package:archie_os/src/scene_usage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('vindt schema en logica die een scene aanroepen', () {
    final schedules = [
      const Schedule(
        id: 'sch-1',
        name: 'Welkom bij zonsondergang',
        enabled: true,
        trigger: const TimeTrigger(time: '18:00', days: kAllDays),
        action: const ScheduleSceneAction(sceneId: 'scn-welcome'),
      ),
      const Schedule(
        id: 'sch-2',
        name: 'Andere scene',
        enabled: true,
        trigger: const TimeTrigger(time: '22:00', days: kAllDays),
        action: const ScheduleSceneAction(
          sceneId: 'scn-other',
          steps: [ScheduleSceneStep(sceneId: 'scn-welcome', delayMs: 1000)],
        ),
      ),
    ];
    final logics = parseLogicSceneRefs([
      {
        'id': 'logic-1',
        'label': 'Deur dicht',
        'enabled': false,
        'steps': [
          {'kind': 'scene', 'sceneId': 'scn-welcome'},
        ],
      },
      {
        'id': 'logic-2',
        'description': 'Niets',
        'steps': [
          {'kind': 'wait', 'delayMs': 100},
        ],
      },
    ]);

    final hits = sceneAutomationHits(
      sceneId: 'scn-welcome',
      schedules: schedules,
      logics: logics,
    );

    expect(hits.map((h) => h.name), [
      'Welkom bij zonsondergang',
      'Andere scene',
      'Deur dicht',
    ]);
    expect(hits.last.enabled, isFalse);
    expect(
      sceneAutomationHits(
        sceneId: 'scn-missing',
        schedules: schedules,
        logics: logics,
      ),
      isEmpty,
    );
  });
}
