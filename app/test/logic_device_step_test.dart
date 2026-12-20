import 'package:archie_os/l10n/app_localizations.dart';
import 'package:archie_os/src/installer/logic_installer_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('apparaatstap beschrijft de lampstand', () {
    final house = <String, dynamic>{
      'floors': [
        {
          'id': 'f',
          'name': 'Begane grond',
          'order': 0,
          'rooms': [
            {
              'id': 'r',
              'name': 'Woonkamer',
              'devices': [
                {
                  'id': 'lamp',
                  'name': 'Hanglamp',
                  'type': 'light_dimmer',
                  'ga': {'dim_value': '1/1/1'},
                },
              ],
            },
          ],
        },
      ],
    };
    final text = describeHouseLogic(
      {
        'trigger': {'kind': 'alarm', 'source': 'any', 'state': 'armed'},
        'steps': [
          {
            'kind': 'device',
            'deviceId': 'lamp',
            'actions': [
              {'ga': '1/1/1', 'role': 'dim_value', 'value': 40},
            ],
          },
        ],
      },
      house,
    );
    expect(text, 'Als het alarm aan gaat, zet Hanglamp op 40%');
  });

  testWidgets('logica toont een apparaatstap met de lamp', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final house = <String, dynamic>{
      'floors': [
        {
          'id': 'f',
          'name': 'Begane grond',
          'order': 0,
          'rooms': [
            {
              'id': 'r',
              'name': 'Woonkamer',
              'devices': [
                {
                  'id': 'lamp',
                  'name': 'Hanglamp',
                  'type': 'light_dimmer',
                  'ga': {'dim_value': '1/1/1'},
                },
              ],
            },
          ],
        },
      ],
      'logics': [
        {
          'id': 'logic-1',
          'enabled': true,
          'label': 'Lamp aan',
          'description': '',
          'trigger': {'kind': 'alarm', 'source': 'any', 'state': 'armed'},
          'conditionsEnabled': false,
          'conditions': <dynamic>[],
          'steps': [
            {
              'kind': 'device',
              'deviceId': 'lamp',
              'delayMs': 0,
              'actions': [
                {'ga': '1/1/1', 'role': 'dim_value', 'value': 40},
              ],
            },
          ],
          'cooldownSec': 2,
        },
      ],
    };

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: LogicInstallerSection(
            house: house,
            onChanged: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Lamp aan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dan'));
    await tester.pumpAndSettle();

    expect(find.text('+ Device'), findsOneWidget);
    expect(find.text('Hanglamp'), findsWidgets);
    expect(find.text('Another device'), findsOneWidget);
  });
}
