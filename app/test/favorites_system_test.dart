import 'package:archie_os/l10n/app_localizations.dart';
import 'package:archie_os/src/api.dart';
import 'package:archie_os/src/models.dart';
import 'package:archie_os/src/ui/system_screen.dart';
import 'package:archie_os/src/ui/widgets/device_tile_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

HouseConfig _house() => HouseConfig.fromJson({
      'project': {'id': 'p', 'name': 'Huis'},
      'floors': [
        {
          'id': 'f1',
          'name': 'Begane grond',
          'rooms': [
            {
              'id': 'r1',
              'name': 'Woonkamer',
              'devices': [
                {
                  'id': 'lamp-1',
                  'type': 'light_switch',
                  'name': 'Spots',
                  'favorite': true,
                },
                {
                  'id': 'lamp-2',
                  'type': 'light_switch',
                  'name': 'Wandlamp',
                },
              ],
            },
          ],
        },
      ],
    });

Future<void> _pump(WidgetTester tester, String slug) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        configProvider.overrideWith((ref) async => _house()),
      ],
      child: MaterialApp(
        locale: const Locale('nl'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SystemScreen(slug: slug),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('systeemtegels hebben geen favorietster', (tester) async {
    await _pump(tester, 'verlichting');
    expect(find.text('Spots'), findsOneWidget);
    expect(find.byIcon(Icons.star_outline_rounded), findsNothing);
    expect(find.byIcon(Icons.star_rounded), findsNothing);

    final card = tester.getRect(find.byType(DeviceCardListItem).first);
    expect(card.width, greaterThan(350));
    expect(card.left, lessThan(20));
  });

  testWidgets('favorieten tonen apparaten en laten kiezen', (tester) async {
    await _pump(tester, 'favorieten');
    expect(find.text('Spots'), findsWidgets);

    await tester.scrollUntilVisible(
      find.text('APPARATEN KIEZEN'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('APPARATEN KIEZEN'), findsOneWidget);
    expect(find.text('Wandlamp'), findsWidgets);
    expect(find.byIcon(Icons.star_outline_rounded), findsWidgets);
  });
}
