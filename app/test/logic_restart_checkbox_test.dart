import 'package:archie_os/src/installer/logic_installer_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('logica kan herstart-activatie uitzetten', (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final house = <String, dynamic>{
      'scenes': [
        {'id': 'scn-off', 'name': 'Uit'},
      ],
      'logics': [
        {
          'id': 'logic-1',
          'enabled': true,
          'label': 'Alarm aan',
          'description': '',
          'trigger': {'kind': 'alarm', 'source': 'any', 'state': 'armed'},
          'conditionsEnabled': false,
          'conditions': <dynamic>[],
          'steps': [
            {'kind': 'scene', 'sceneId': 'scn-off', 'delayMs': 0},
          ],
          'cooldownSec': 2,
        },
      ],
    };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LogicInstallerSection(
            house: house,
            onChanged: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    const label = 'Also start after a restart if the condition is already true';
    expect(find.text(label), findsOneWidget);
    final listTile =
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile));
    expect(listTile.value, isTrue);

    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();

    final logics = house['logics'] as List;
    final rule = logics.first as Map;
    expect(rule['runOnRestart'], isFalse);

    await tester.tap(find.text('Alarm aan'));
    await tester.pumpAndSettle();

    expect(find.text(label), findsNWidgets(2));
    final tiles = tester.widgetList<CheckboxListTile>(
      find.byType(CheckboxListTile),
    );
    expect(tiles.every((tile) => tile.value == false), isTrue);
  });
}
