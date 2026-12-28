// Renders the composer in every iPhone Duo pose, plus an iPad and a phone for
// comparison, and checks nothing tappable sits on the fold.
//
// The PNGs are review images. They're written only when EMOJIO_RENDERS names
// a folder:
//   EMOJIO_RENDERS=../store/duo-renders flutter test test/visual
import 'package:emojio/staff_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/renders.dart';

const _closed = RenderPose(
  'closed',
  Size(466, 678),
  EdgeInsets.only(right: 56, bottom: 21),
);
const _book = RenderPose(
  'book',
  Size(951, 669),
  EdgeInsets.only(top: 24, bottom: 20),
  fold: {
    'left': 475.5,
    'top': 0.0,
    'width': 0.0,
    'height': 669.0,
    'state': 'halfOpened',
  },
);
const _table = RenderPose(
  'table',
  Size(669, 951),
  EdgeInsets.only(top: 24, bottom: 20),
  fold: {
    'left': 0.0,
    'top': 475.5,
    'width': 669.0,
    'height': 0.0,
    'state': 'halfOpened',
  },
);
const _ipad = RenderPose(
  'ipad-landscape',
  Size(1194, 834),
  EdgeInsets.only(top: 24, bottom: 20),
  dpr: 2,
);
const _ipadPortrait = RenderPose(
  'ipad-portrait',
  Size(834, 1194),
  EdgeInsets.only(top: 24, bottom: 20),
  dpr: 2,
);
const _phone = RenderPose(
  'phone',
  Size(390, 844),
  EdgeInsets.only(top: 47, bottom: 34),
);

/// Asserts nothing tappable crosses the middle ±16pt of [pose]'s long axis.
void _expectClearOfFold(WidgetTester tester, RenderPose pose) {
  final vertical = pose.size.width > pose.size.height;
  final mid = (vertical ? pose.size.width : pose.size.height) / 2;
  final band = vertical
      ? Rect.fromLTRB(mid - 16, 0, mid + 16, pose.size.height)
      : Rect.fromLTRB(0, mid - 16, pose.size.width, mid + 16);
  final nodes = tappables(tester, pose.dpr);
  expect(nodes, isNotEmpty);
  final onFold = [
    for (final (label, rect) in nodes)
      if (rect.overlaps(band) && !rect.intersect(band).isEmpty) '$label $rect',
  ];
  expect(onFold, isEmpty, reason: '${pose.name}: tappable on the fold');
}

void main() {
  setUpAll(() async {
    await loadRenderFonts();
    debugStaffFontFallback = const [emojiFont];
  });
  // The bundle caches the manifest's future, made in the last test's fake-async
  // zone, where it would never complete again.
  setUp(rootBundle.clear);

  for (final pose in [_closed, _book, _table, _ipad, _ipadPortrait, _phone]) {
    testWidgets('${pose.name}: composer', (tester) async {
      final semantics = tester.ensureSemantics();
      await bootComposer(tester, pose);
      expect(tester.takeException(), isNull);
      await saveRender(tester, '${pose.name}-composer');
      if (pose.fold != null) _expectClearOfFold(tester, pose);
      semantics.dispose();
    });
  }

  // The phone's order wherever there's no horizontal fold: the blue deck (or
  // header) on top, the palette under it, the staff filling the rest.
  for (final pose in [_ipad, _ipadPortrait, _phone]) {
    testWidgets('${pose.name}: controls, then palette, then staff', (
      tester,
    ) async {
      await bootComposer(tester, pose);
      final premium = tester.getRect(find.text('PREMIUM'));
      final add = tester.getRect(find.bySemanticsLabel('Add a sound'));
      final staff = tester.getRect(find.bySemanticsLabel('Music staff'));
      expect(premium.bottom, lessThan(add.top));
      expect(add.bottom, lessThan(staff.top));
      expect(staff.bottom, closeTo(pose.size.height, 1));
    });
  }

  testWidgets('table: the staff on top, the controls under the fold', (
    tester,
  ) async {
    await bootComposer(tester, _table);
    final staff = tester.getRect(find.bySemanticsLabel('Music staff'));
    final add = tester.getRect(find.bySemanticsLabel('Add a sound'));
    expect(staff.bottom, lessThan(475.5));
    expect(add.top, greaterThan(475.5));
  });

  for (final pose in [_closed, _book, _table]) {
    testWidgets('${pose.name}: trial ribbon', (tester) async {
      final semantics = tester.ensureSemantics();
      await bootComposer(tester, pose, trialRunning: true);
      expect(find.textContaining('Premium free for'), findsOneWidget);
      await saveRender(tester, '${pose.name}-trial');
      if (pose.fold != null) _expectClearOfFold(tester, pose);
      semantics.dispose();
    });
  }

  for (final pose in [_book, _table]) {
    testWidgets('${pose.name}: song library', (tester) async {
      final semantics = tester.ensureSemantics();
      await bootComposer(tester, pose);
      await tester.tap(find.text('SONGS'));
      await settle(tester);
      expect(find.text('Happy Hop'), findsOneWidget);
      await saveRender(tester, '${pose.name}-library');
      _expectClearOfFold(tester, pose);
      semantics.dispose();
    });

    testWidgets('${pose.name}: sticker picker', (tester) async {
      final semantics = tester.ensureSemantics();
      await bootComposer(tester, pose);
      await tester.tap(find.bySemanticsLabel('Add a sound'));
      await settle(tester);
      expect(find.text('CHOOSE YOUR STICKER'), findsOneWidget);
      await saveRender(tester, '${pose.name}-picker');
      _expectClearOfFold(tester, pose);
      semantics.dispose();
    });

    testWidgets('${pose.name}: paywall', (tester) async {
      final semantics = tester.ensureSemantics();
      await bootComposer(tester, pose);
      await tester.tap(find.text('PREMIUM'));
      await settle(tester);
      expect(find.text('EMOJIO PREMIUM'), findsOneWidget);
      await saveRender(tester, '${pose.name}-paywall');
      _expectClearOfFold(tester, pose);
      semantics.dispose();
    });
  }
}
