import 'package:archie_os/src/screen_clean.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'schoonmaakscherm tekent de aftelling zonder Router-ancestor',
    (tester) async {
      final container = ProviderContainer();

      // Zelfde plek als MaterialApp.builder: wel thema en locale, geen Router.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('nl'),
            home: ScreenCleanLayer(
              child: Scaffold(body: Text('huis')),
            ),
          ),
        ),
      );

      container.read(screenCleanProvider.notifier).start();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('20'), findsOneWidget);
      expect(
        find.text('Scherm schoonmaken').evaluate().isNotEmpty ||
            find.text('Clean screen').evaluate().isNotEmpty,
        isTrue,
      );
      expect(find.text('Dit scherm kon niet geladen worden.'), findsNothing);
      expect(find.byType(CustomPaint), findsWidgets);

      container.dispose();
      await tester.pump();
    },
  );
}
