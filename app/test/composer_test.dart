import 'package:emojio/main.dart';
import 'package:emojio/song.dart';
import 'package:emojio/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_services.dart';

// The whole composer page, silent, driven like a player would.
void main() {
  Finder button(String label) => find.byWidgetPredicate(
    (w) => w is ToyButton && w.label == label,
    description: '$label button',
  );
  int placed(WidgetTester tester) => int.parse(
    tester
        .widgetList<Semantics>(find.byType(Semantics))
        .map((s) => s.properties)
        .firstWhere((p) => p.label == 'Music staff')
        .value!
        .split(' ')
        .first,
  );

  Future<void> boot(
    WidgetTester tester, {
    List<SongNote> notes = const [],
  }) async {
    tester.view.physicalSize = const Size(1366, 1024); // iPad landscape
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    noSharedLinks(tester);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: emojioTheme(),
          home: HarnessPage(
            services: fakeServices(
              song: notes.isEmpty
                  ? null
                  : SharedSong(bpm: 110, palette: const ['🐶'], notes: notes),
            ),
          ),
        ),
      );
      for (var i = 0; i < 100 && button('Play').evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    expect(button('Play'), findsOneWidget);
  }

  testWidgets('leaving the app stops the song', (tester) async {
    await boot(tester, notes: const [SongNote('🐶', 0, 7)]);
    await tester.tap(button('Play'));
    await tester.pump();
    expect(button('Stop'), findsOneWidget);
    for (final s in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(button('Play'), findsOneWidget);
  });

  testWidgets('an empty song is not saved', (tester) async {
    await boot(tester);
    await tester.tap(button('Save'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Add some notes first!'), findsOneWidget);
    expect(find.text('Name your song'), findsNothing);
  });

  testWidgets('Undo skips a hold that moved nothing', (tester) async {
    await boot(tester);
    final staff = tester.getCenter(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Music staff',
      ),
    );
    await tester.tapAt(staff);
    await tester.pump(const Duration(milliseconds: 400));
    expect(placed(tester), 1);
    await tester.longPressAt(staff); // picked up, put straight back
    await tester.pump(const Duration(milliseconds: 400));
    expect(placed(tester), 1);
    await tester.tap(button('Undo'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(placed(tester), 0);
  });
}
