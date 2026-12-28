// The real composer in a window of any shape, for tests that look at it: boots
// it with the real fonts, and saves pictures when EMOJIO_RENDERS names a folder.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:emojio/layout.dart';
import 'package:emojio/main.dart';
import 'package:emojio/song.dart';
import 'package:emojio/splash.dart';
import 'package:emojio/store_demo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_services.dart';

const emojiFont = 'Apple Color Emoji';

class RenderPose {
  const RenderPose(
    this.name,
    this.size,
    this.padding, {
    this.dpr = 3,
    this.fold,
  });

  final String name;
  final Size size;
  final EdgeInsets padding;
  final double dpr;

  /// What the Runner's FoldReporter would send for this pose.
  final Map<String, Object>? fold;

  List<ui.DisplayFeature> get features =>
      fold == null ? const [] : decodeFoldEvent([fold]);
}

Future<void> _loadFont(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  await (FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync()))))
      .load();
}

Future<void> loadRenderFonts() async {
  await _loadFont('PressStart2P', 'assets/fonts/PressStart2P-Regular.ttf');
  await _loadFont('EmojioClef', 'assets/fonts/EmojioClef.otf');
  await _loadFont(emojiFont, '/System/Library/Fonts/Apple Color Emoji.ttc');
  // Material icons (the library's delete button), from the SDK under test.
  final root =
      Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
  await _loadFont(
    'MaterialIcons',
    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
}

List<Song> _library() => [
  for (final (i, (name, song)) in demoLibrary().indexed)
    Song.fresh(
        name: name,
        bpm: song.bpm,
        palette: song.palette,
        selectedEmoji: song.palette.first,
      )
      ..notes = song.notes
      ..updatedAt -= i * 1000, // the list sorts by this, newest first
];

/// Gives the window [pose]'s shape, as turning or folding a device would.
void setWindow(WidgetTester tester, RenderPose pose) {
  tester.view
    ..physicalSize = pose.size * pose.dpr
    ..devicePixelRatio = pose.dpr
    ..padding = FakeViewPadding(
      left: pose.padding.left * pose.dpr,
      top: pose.padding.top * pose.dpr,
      right: pose.padding.right * pose.dpr,
      bottom: pose.padding.bottom * pose.dpr,
    )
    ..viewPadding = FakeViewPadding(
      left: pose.padding.left * pose.dpr,
      top: pose.padding.top * pose.dpr,
      right: pose.padding.right * pose.dpr,
      bottom: pose.padding.bottom * pose.dpr,
    )
    ..displayFeatures = pose.features;
}

/// Boots the composer at [pose] with the demo song open.
Future<void> bootComposer(
  WidgetTester tester,
  RenderPose pose, {
  bool trialRunning = false,
  double textScale = 1,
  Locale? locale,
}) async {
  setWindow(tester, pose);
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  if (locale != null) {
    tester.platformDispatcher.localesTestValue = [locale];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  }
  noSharedLinks(tester);

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: emojioTheme(fontFamilyFallback: const [emojiFont]),
      builder: (context, child) => FoldBridge(child: child!),
      home: HarnessPage(
        key: UniqueKey(),
        services: fakeServices(
          song: demoSong(),
          library: _library(),
          trialRunning: trialRunning,
        ),
      ),
    ),
  );
  // Boot reads the voice manifest from the asset bundle: real I/O, so let real
  // time pass between frames until the splash gives way.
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
  expect(find.byType(SplashScreen), findsNothing);
  await settle(tester);
}

/// Lets boot, sheets and the notes' stamp-in finish. The composer's clock is
/// a real stopwatch, so real time has to pass too.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
    await Future<void>.delayed(const Duration(milliseconds: 450));
  });
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> saveRender(WidgetTester tester, String name) async {
  final dir = Platform.environment['EMOJIO_RENDERS'];
  if (dir == null || dir.isEmpty) return;
  Directory(dir).createSync(recursive: true);
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final image = await layer.toImage(view.paintBounds);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

/// Every visible node a user can tap or long-press, with its rect in the
/// window's logical pixels.
List<(String, Rect)> tappables(WidgetTester tester, double dpr) {
  final out = <(String, Rect)>[];
  void visit(SemanticsNode node, Matrix4 parent) {
    final transform = node.transform == null
        ? parent
        : (parent.clone()..multiply(node.transform!));
    final data = node.getSemanticsData();
    final tappable =
        data.hasAction(SemanticsAction.tap) ||
        data.hasAction(SemanticsAction.longPress);
    // A modal's barrier dismisses it from anywhere around the sheet: not a
    // control on the fold.
    final barrier = data.label == 'Scrim' || data.label == 'Dismiss';
    if (tappable &&
        !barrier &&
        !node.isInvisible &&
        !data.flagsCollection.isHidden) {
      final r = MatrixUtils.transformRect(transform, node.rect);
      final rect = Rect.fromLTRB(
        r.left / dpr,
        r.top / dpr,
        r.right / dpr,
        r.bottom / dpr,
      );
      final label = data.label.isNotEmpty ? data.label : data.tooltip;
      out.add((label, rect));
    }
    node.visitChildren((child) {
      visit(child, transform);
      return true;
    });
  }

  final root =
      tester.binding.renderViews.first.owner?.semanticsOwner?.rootSemanticsNode;
  if (root != null) visit(root, Matrix4.identity());
  return out;
}
