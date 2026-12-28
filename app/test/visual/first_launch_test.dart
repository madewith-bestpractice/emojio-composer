// What a first launch puts up before the composer (the splash) and over it
// (the note after the trial), on a phone either way up: it covers what it
// should, and nothing under it can be tapped.
import 'package:emojio/main.dart';
import 'package:emojio/monetization/paywall.dart';
import 'package:emojio/monetization/paywall_copy.dart';
import 'package:emojio/splash.dart';
import 'package:emojio/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_services.dart';
import '../support/renders.dart';

const _poses = [
  RenderPose('upright', Size(393, 852), EdgeInsets.only(top: 59, bottom: 34)),
  RenderPose('upright-small', Size(375, 667), EdgeInsets.only(top: 20)),
  RenderPose('sideways', Size(852, 393), EdgeInsets.fromLTRB(59, 0, 59, 21)),
];

void main() {
  setUpAll(loadRenderFonts);
  setUp(rootBundle.clear);

  for (final pose in _poses) {
    testWidgets('${pose.name}: the splash fills the screen, alone', (
      tester,
    ) async {
      setWindow(tester, pose);
      addTearDown(tester.view.reset);
      noSharedLinks(tester);
      await tester.pumpWidget(
        MaterialApp(home: HarnessPage(services: fakeServices())),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.getRect(find.byType(SplashScreen)),
        Offset.zero & pose.size,
      );
      expect(find.byType(ToyButton), findsNothing);
      expect(tappables(tester, pose.dpr), isEmpty);
      await saveRender(tester, 'first-${pose.name}-splash');
    });

    testWidgets('${pose.name}: nothing under the trial note can be tapped', (
      tester,
    ) async {
      await bootComposer(tester, pose);
      final play = find.byWidgetPredicate(
        (w) => w is ToyButton && w.label == 'Play',
      );
      final add = find.bySemanticsLabel('Add a sound');
      final under = [
        for (final f in [play, add]) tester.getCenter(f),
      ];
      final copy = PaywallCopy.all.first;
      for (final at in under) {
        presentTrialOver(tester.element(find.byType(HarnessPage)));
        await settle(tester);
        expect(tester.takeException(), isNull);
        // All of it in view, button and all, down to the window's edge.
        final note = tester.getRect(find.byType(TrialOverNote));
        expect(note.bottom, pose.size.height);
        expect(note.top, greaterThanOrEqualTo(0));
        expect(play.hitTestable(), findsNothing);
        expect(add.hitTestable(), findsNothing);
        final keep = find.byWidgetPredicate(
          (w) => w is ToyButton && w.label == copy.keepComposing,
        );
        expect(keep.hitTestable(), findsOneWidget);
        await saveRender(tester, 'first-${pose.name}-trial-note');
        // A tap there puts the note away at most; it never plays the song or
        // opens the picker.
        await tester.tapAt(at);
        await settle(tester);
        expect(play, findsOneWidget);
        expect(find.text('CHOOSE YOUR STICKER'), findsNothing);
        if (keep.evaluate().isNotEmpty) {
          await tester.tap(keep);
          await settle(tester);
        }
        expect(find.byType(TrialOverNote), findsNothing);
      }
    });
  }
}
