// A phone held sideways: every screen, at the sizes phones come in. The song
// has the full height, the way to everything else is always in view, and
// turning loses nothing.
//
// The PNGs are review images, written only when EMOJIO_RENDERS names a folder:
//   EMOJIO_RENDERS=/tmp/sideways flutter test test/visual/sideways_test.dart
import 'dart:io';

import 'package:emojio/layout.dart';
import 'package:emojio/main.dart';
import 'package:emojio/monetization/paywall.dart';
import 'package:emojio/monetization/paywall_copy.dart';
import 'package:emojio/staff_painter.dart';
import 'package:emojio/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/grown_up.dart';
import '../support/renders.dart';

const _notch = RenderPose(
  'notch',
  Size(852, 393),
  EdgeInsets.fromLTRB(59, 0, 59, 21),
);
const _button = RenderPose('home-button', Size(667, 375), EdgeInsets.zero);
const _android = RenderPose(
  'android',
  Size(915, 412),
  EdgeInsets.only(top: 24, bottom: 24),
);
// Too short for 15 rows of 24: the staff scrolls up and down too.
const _short = RenderPose(
  'short',
  Size(780, 360),
  EdgeInsets.fromLTRB(30, 24, 0, 24),
);
const _upright = RenderPose(
  'upright',
  Size(393, 852),
  EdgeInsets.only(top: 59, bottom: 34),
);
const _poses = [_notch, _button, _android, _short];

Finder _toy(String label) => find.byWidgetPredicate(
  (w) => w is ToyButton && w.label == label,
  description: '$label button',
);
final _add = find.bySemanticsLabel('Add a sound');
final _tempo = find.byWidgetPredicate(
  (w) => w is ToyButton && (w.tooltip ?? '').startsWith('Tempo'),
  description: 'tempo button',
);
final _close = find.byIcon(Icons.close_rounded);

StaffPainter _staff(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((w) => w.painter)
    .whereType<StaffPainter>()
    .single;

Size _staffSize(WidgetTester tester) => tester.getSize(
  find.byWidgetPredicate((w) => w is CustomPaint && w.painter is StaffPainter),
);

String _staffValue(WidgetTester tester) => tester
    .widgetList<Semantics>(find.byType(Semantics))
    .map((s) => s.properties)
    .firstWhere((p) => p.label == 'Music staff')
    .value!;

/// Everything to tap is a finger wide and clear of the notch, the status bar
/// and the home indicator. The staff is the one exception: its rows are 24 or
/// more, and its paper runs under the home indicator.
void _expectReachable(WidgetTester tester, RenderPose pose) {
  expect(tester.takeException(), isNull);
  final safe = pose.padding.deflateRect(Offset.zero & pose.size).inflate(0.5);
  final all = tappables(tester, pose.dpr);
  final views = [
    for (final e in find.byType(Scrollable).evaluate())
      tester.getRect(find.byWidget(e.widget)),
  ];
  expect(all, isNotEmpty);
  for (final (label, r) in all) {
    if (r.width >= pose.size.width && r.height >= pose.size.height) continue;
    if (label.startsWith('Music staff') || label.isEmpty) continue;
    // Sits in the trial ribbon, which does the same and is a finger tall.
    if (label == PaywallCopy.all.first.keepPremium) continue;
    // The rects are what shows: one cut by the edge of its scroll view is
    // as big as the rest once it's scrolled in.
    bool cut(double Function(Rect) edge) =>
        views.any((v) => v.overlaps(r) && (edge(v) - edge(r)).abs() < 0.5);
    if (!cut((r) => r.left) && !cut((r) => r.right)) {
      expect(r.width, greaterThanOrEqualTo(43.9), reason: '$label $r');
    }
    if (!cut((r) => r.top) && !cut((r) => r.bottom)) {
      expect(r.height, greaterThanOrEqualTo(43.9), reason: '$label $r');
    }
    // A list may run on under the home indicator, but never under the notch.
    expect(r.left, greaterThanOrEqualTo(safe.left), reason: '$label $r');
    expect(r.right, lessThanOrEqualTo(safe.right), reason: '$label $r');
    expect(r.top, greaterThanOrEqualTo(safe.top), reason: '$label $r');
  }
}

/// [f] can be tapped where it is, without scrolling: on screen, clear of the
/// insets, with nothing over it.
void _expectInView(WidgetTester tester, RenderPose pose, Finder f) {
  final r = tester.getRect(f);
  final safe = pose.padding.deflateRect(Offset.zero & pose.size).inflate(0.5);
  expect(safe.contains(r.topLeft), isTrue, reason: '$f $r');
  expect(safe.contains(r.bottomRight), isTrue, reason: '$f $r');
  expect(f.hitTestable(), findsOneWidget);
}

Future<void> _more(
  WidgetTester tester, [
  String? then,
  String label = 'More',
]) async {
  await tester.tap(_toy(label));
  await settle(tester);
  if (then == null) return;
  await tester.tap(_toy(then));
  await settle(tester);
}

void main() {
  setUpAll(() async {
    await loadRenderFonts();
    debugStaffFontFallback = const [emojiFont];
  });
  setUp(rootBundle.clear);

  for (final (pose, scale) in [
    for (final p in _poses) (p, 1.0),
    (_notch, 1.3),
    (_button, 1.3),
  ]) {
    final name = '${pose.name}${scale == 1 ? '' : '-large-text'}';
    testWidgets('$name: every screen', (tester) async {
      final semantics = tester.ensureSemantics();
      await bootComposer(tester, pose, textScale: scale);

      // The composer: all the rows, and a way to everything.
      _expectReachable(tester, pose);
      for (final f in [
        _toy('Play'),
        _tempo,
        _toy('Undo'),
        _toy('More'),
        _add,
      ]) {
        _expectInView(tester, pose, f);
      }
      final size = _staffSize(tester);
      final rows = staffRows(size.height, 15, _staff(tester).margins);
      expect(rows.stepY, greaterThanOrEqualTo(24 - 1e-6));
      if (pose != _short) {
        final last = pose.padding.top + rows.top + rows.stepY * 14;
        expect(last, lessThan(pose.size.height - pose.padding.bottom));
      }
      await saveRender(tester, '$name-composer');

      await tester.tap(_toy('Play'));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump(const Duration(milliseconds: 80));
      }
      await saveRender(tester, '$name-playing');
      await tester.tap(_toy('Stop'));

      await _more(tester);
      _expectReachable(tester, pose);
      for (final l in const [
        'Premium',
        'New',
        'Random',
        'Save',
        'Songs',
        'Export',
        'Share',
        'MIDI',
      ]) {
        _expectInView(tester, pose, _toy(l));
      }
      _expectInView(tester, pose, _close);
      await saveRender(tester, '$name-more');
      await tester.tap(_close);
      await settle(tester);
      expect(_toy('Songs'), findsNothing);

      Future<void> panel(String shot, Finder shows) async {
        expect(shows, findsWidgets);
        _expectReachable(tester, pose);
        _expectInView(tester, pose, _close);
        await saveRender(tester, '$name-$shot');
        await tester.tap(_close);
        await settle(tester);
        expect(_close, findsNothing);
      }

      await tester.tap(_add);
      await settle(tester);
      await panel('picker', find.text('CHOOSE YOUR STICKER'));

      await tester.tap(_tempo);
      await settle(tester);
      await panel('tempo', find.byType(Slider));

      await _more(tester, 'Songs');
      await panel('songs', find.text('Happy Hop'));

      await _more(tester, 'Export');
      _expectInView(tester, pose, _toy('Audio (WAV)'));
      _expectInView(tester, pose, _toy('Video (MP4)'));
      await panel('export', _toy('Audio (WAV)'));

      await _more(tester, 'Premium');
      expect(tester.takeException(), isNull);
      final buy = find.byWidgetPredicate(
        (w) => w is ToyButton && (w.label ?? '').contains(r'$4.99'),
      );
      _expectInView(tester, pose, buy);
      final notNow = find.widgetWithText(TextButton, 'Not now');
      await saveRender(tester, '$name-paywall');
      _expectInView(tester, pose, notNow);
      if (scale == 1) {
        _expectInView(tester, pose, find.text('Terms of Use'));
        _expectInView(tester, pose, find.text('Privacy Policy'));
      }
      await tester.tap(notNow);
      await settle(tester);
      expect(buy, findsNothing);

      semantics.dispose();
    });

    testWidgets('$name: naming a song, above the keyboard', (tester) async {
      // Four songs are saved already, past the free limit: Premium may save.
      await bootComposer(tester, pose, textScale: scale, trialRunning: true);
      await _more(tester, 'Save');
      tester.view.viewInsets = FakeViewPadding(bottom: 209 * pose.dpr);
      await settle(tester);
      expect(tester.takeException(), isNull);
      for (final f in [
        find.byType(TextField),
        find.text('Cancel'),
        find.widgetWithText(FilledButton, 'Save'),
      ]) {
        expect(tester.getRect(f).bottom, lessThan(pose.size.height - 209));
        final card = find.byType(SingleChildScrollView).last;
        expect(
          tester.getRect(card).expandToInclude(tester.getRect(f)),
          tester.getRect(card),
          reason: 'cut off by the card',
        );
      }
      await saveRender(tester, '$name-name');
      await tester.tap(find.text('Cancel'));
      tester.view.resetViewInsets();
      await settle(tester);
    });
  }

  testWidgets('MIDI opens in a panel, once Premium', (tester) async {
    final semantics = tester.ensureSemantics();
    await bootComposer(tester, _notch, trialRunning: true);
    await _more(tester);
    // The days left, and the way to keep them, are in the More panel.
    expect(find.textContaining('Premium free for'), findsOneWidget);
    _expectReachable(tester, _notch);
    _expectInView(tester, _notch, _toy('MIDI'));
    await saveRender(tester, 'notch-more-trial');
    await tester.tap(_toy('MIDI'));
    await settle(tester);
    expect(find.text('DEVICES'), findsOneWidget);
    _expectReachable(tester, _notch);
    await saveRender(tester, 'notch-midi');
    semantics.dispose();
  });

  testWidgets('holding the chosen sticker offers its pitch', (tester) async {
    await bootComposer(tester, _notch);
    final chosen = find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.selected == true &&
          (w.properties.label ?? '').startsWith('Sound '),
    );
    await tester.longPress(chosen);
    await settle(tester);
    await saveRender(tester, 'notch-pitch');
    await tester.tap(find.text('#'));
    await settle(tester);
    expect(find.text('♮'), findsNothing); // the choices have gone
    expect(find.text('#'), findsOneWidget); // the badge
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sticker added past the bottom scrolls into view', (
    tester,
  ) async {
    await bootComposer(tester, _notch);
    for (final e in const ['😂', '😎', '🤔']) {
      await tester.tap(_add);
      await settle(tester);
      await tester.tap(find.text(e).hitTestable().first);
      await settle(tester);
      _expectInView(tester, _notch, find.bySemanticsLabel('Sound $e'));
    }
    await saveRender(tester, 'notch-many-stickers');
  });

  testWidgets('Back closes More before it leaves the app', (tester) async {
    await bootComposer(tester, _notch);
    await _more(tester);
    expect(_toy('Songs'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(_toy('Songs'), findsNothing);
    expect(_toy('Play'), findsOneWidget);
  });

  testWidgets('turning keeps the song, the playing and the undo steps', (
    tester,
  ) async {
    await bootComposer(tester, _upright);
    final before = _staffValue(tester);
    // Put a note down upright, one row above the middle.
    await tester.tapAt(
      tester.getTopLeft(find.bySemanticsLabel('Music staff')) +
          const Offset(300, 60),
    );
    await settle(tester);
    final one = _staffValue(tester);
    expect(one, isNot(before));
    await tester.tap(_toy('Play'));
    await tester.pump();
    expect(_staff(tester).isPlaying, isTrue);

    for (final pose in const [_notch, _upright, _notch]) {
      setWindow(tester, pose);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(_toy('Stop'), findsOneWidget);
      expect(_staff(tester).isPlaying, isTrue);
      expect(_staffValue(tester), one);
    }
    // On its side now: the upright note is the next undo.
    await tester.tap(_toy('Undo'));
    await settle(tester);
    expect(_staffValue(tester), before);
  });

  testWidgets('turning keeps the same steps in view', (tester) async {
    await bootComposer(tester, _upright);
    ScrollPosition scroll() => tester
        .state<ScrollableState>(
          find
              .ancestor(
                of: find.byWidgetPredicate(
                  (w) => w is CustomPaint && w.painter is StaffPainter,
                ),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    scroll().jumpTo(64 * 4);
    setWindow(tester, _notch);
    await settle(tester);
    expect(scroll().pixels, closeTo(49 * 4, 1));
    setWindow(tester, _upright);
    await settle(tester);
    expect(scroll().pixels, closeTo(64 * 4, 1));
  });

  testWidgets('open screens survive a turn, both ways', (tester) async {
    await bootComposer(tester, _notch);
    Future<void> turnBothWays(Finder shows, String shot) async {
      setWindow(tester, _upright);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(shows, findsWidgets);
      await saveRender(tester, 'turned-upright-$shot');
      setWindow(tester, _notch);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(shows, findsWidgets);
      await tester.tap(_close);
      await settle(tester);
    }

    await tester.tap(_add);
    await settle(tester);
    await turnBothWays(find.text('CHOOSE YOUR STICKER'), 'picker');
    await _more(tester, 'Songs');
    await turnBothWays(find.text('Happy Hop'), 'songs');

    // More's buttons are all in the upright header, so it just goes.
    await _more(tester);
    setWindow(tester, _upright);
    await settle(tester);
    expect(_close, findsNothing);
    expect(_toy('Songs'), findsOneWidget);

    // Opened upright, then turned.
    for (final (open, shows) in [
      (_add, find.text('CHOOSE YOUR STICKER')),
      (_toy('Songs'), find.text('Happy Hop')),
      (_toy('Export'), _toy('Audio (WAV)')),
      (_toy('Premium'), find.text('EMOJIO PREMIUM')),
    ]) {
      setWindow(tester, _upright);
      await settle(tester);
      await tester.ensureVisible(open);
      await tester.tap(open);
      await settle(tester);
      setWindow(tester, _notch);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(shows, findsWidgets);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(shows, findsNothing);
    }
  });

  for (final copy in PaywallCopy.all) {
    testWidgets('${copy.locale}: the words fit', (tester) async {
      await bootComposer(
        tester,
        _button,
        textScale: 1.3,
        locale: copy.locale,
        trialRunning: true,
      );
      await _more(tester, null, copy.more);
      expect(tester.takeException(), isNull);
      expect(find.text(copy.more.toUpperCase()), findsWidgets);
      await saveRender(tester, 'words-${copy.locale}-more');
      await tester.tap(_toy('Premium'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      await saveRender(tester, 'words-${copy.locale}-paywall');
      // The grown-up check: every key in view without a scroll.
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is ToyButton && (w.label ?? '').startsWith(copy.getPremium),
        ),
      );
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(askedNumber(copy), isNotNull);
      for (final f in [
        for (var d = 0; d < 10; d++) gateKey('$d'),
        gateKey(copy.gateDelete),
        gateKey(copy.gateGo.toUpperCase()),
        find.text(copy.notNow),
      ]) {
        _expectInView(tester, _button, f);
      }
      await saveRender(tester, 'words-${copy.locale}-check');
      Navigator.of(tester.element(find.byType(UnlockSheet))).pop();
      await settle(tester);
      presentTrialOver(tester.element(find.byType(HarnessPage)));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(_toy(copy.keepComposing).hitTestable(), findsOneWidget);
      await saveRender(tester, 'words-${copy.locale}-trial-over');
    });
  }

  test('More and Close are in every language', () {
    final en = PaywallCopy.all.first;
    for (final c in PaywallCopy.all.skip(1)) {
      expect(c.more, isNot(en.more));
      expect(c.close, isNot(en.close));
    }
  });

  test('phones may turn both ways sideways, never upside down', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final phone = plist
        .split('<key>UISupportedInterfaceOrientations</key>')[1]
        .split('</array>')
        .first;
    expect(phone, contains('UIInterfaceOrientationLandscapeLeft'));
    expect(phone, contains('UIInterfaceOrientationLandscapeRight'));
    expect(phone, isNot(contains('UpsideDown')));
    // Android follows preferredOrientationsFor; its manifest must not lock.
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, isNot(contains('screenOrientation')));
    for (final p in [..._poses, _upright]) {
      expect(preferredOrientationsFor(p.size), const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
  });
}
