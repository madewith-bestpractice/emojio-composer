import 'package:emojio/main.dart';
import 'package:emojio/monetization/paywall.dart';
import 'package:emojio/splash.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_purchases.dart';
import 'support/fake_services.dart';

class _Trial extends FixedTrial {
  _Trial({super.running, this.due = false});
  bool due;
  int owed = 0;

  @override
  Future<void> oweEndNote() async => owed++;
  @override
  Future<bool> endNoteDue() async => !running && due;
  @override
  Future<bool> settleEndNote() async {
    due = false;
    return true;
  }
}

class _Store extends FakePurchaseManager {
  _Store({bool known = true, bool owned = false}) {
    customerKnown = known;
    unlocked = owned;
  }
  @override
  Future<void> init() async {}
}

void main() {
  Future<void> boot(WidgetTester tester, _Trial trial, _Store store) async {
    tester.view.physicalSize = const Size(820, 1180);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    noSharedLinks(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: emojioTheme(),
        home: HarnessPage(
          key: UniqueKey(),
          services: ComposerServices(
            engine: SilentVoiceEngine(),
            library: MemorySongLibrary(),
            trial: trial,
            purchases: store,
            midi: NoMidi(),
          ),
        ),
      ),
    );
    for (
      var i = 0;
      i < 100 && find.byType(SplashScreen).evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('explains the end of the trial once, then gets out of the way', (
    tester,
  ) async {
    final trial = _Trial(due: true);
    await boot(tester, trial, _Store());
    expect(find.byType(TrialOverNote), findsOneWidget);
    expect(find.textContaining('still free to use'), findsOneWidget);
    await tester.tap(find.text('KEEP COMPOSING'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(TrialOverNote), findsNothing);
    expect(find.byType(UnlockSheet), findsNothing, reason: 'no upsell chain');

    await boot(tester, trial, _Store());
    expect(find.byType(TrialOverNote), findsNothing);
  });

  testWidgets('See Premium opens the paywall', (tester) async {
    await boot(tester, _Trial(due: true), _Store());
    await tester.tap(find.text('See Premium'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(UnlockSheet), findsOneWidget);
  });

  testWidgets('waits for the store before telling anyone their days are over', (
    tester,
  ) async {
    final trial = _Trial(due: true);
    await boot(tester, trial, _Store(known: false));
    expect(find.byType(TrialOverNote), findsNothing);
    expect(trial.due, isTrue, reason: 'left for a launch that knows');
  });

  testWidgets('an owner is never told', (tester) async {
    final trial = _Trial(due: true);
    await boot(tester, trial, _Store(owned: true));
    expect(find.byType(TrialOverNote), findsNothing);
    expect(trial.due, isFalse);
  });

  testWidgets('during the trial nothing shows, and the note is owed', (
    tester,
  ) async {
    final trial = _Trial(running: true);
    await boot(tester, trial, _Store());
    expect(find.byType(TrialOverNote), findsNothing);
    expect(trial.owed, 1);
  });
}
