import 'dart:io';
import 'dart:ui' as ui;

import 'package:emojio/splash.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> open(
    WidgetTester tester, {
    bool reduceMotion = false,
    Size size = const Size(402, 874),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: size, disableAnimations: reduceMotion),
          child: const RepaintBoundary(child: SplashScreen()),
        ),
      ),
    );
  }

  // Where each emblem in row [r] sits across the screen.
  List<double> xs(WidgetTester tester, int r) => [
    for (final e
        in find
            .descendant(
              of: find.byKey(ValueKey('splash-row-$r')),
              matching: find.byType(Image),
            )
            .evaluate())
      tester.getCenter(find.byElementPredicate((x) => x == e)).dx,
  ];

  testWidgets('rows sway in unison, each against its neighbours', (
    tester,
  ) async {
    await open(tester);
    final rest = [for (var r = 0; r < 4; r++) xs(tester, r)];
    await tester.pump(SplashScreen.beat ~/ 2); // out to one side
    List<double> moved(int r) {
      final now = xs(tester, r);
      return [for (var i = 0; i < now.length; i++) now[i] - rest[r][i]];
    }

    for (var r = 0; r < 4; r++) {
      final d = moved(r);
      expect(d.first.abs(), greaterThan(10));
      for (final x in d) {
        expect(x, closeTo(d.first, 0.01), reason: 'row $r moves as one');
      }
      expect(d.first.sign, r.isEven ? 1 : -1);
    }
    await tester.pump(SplashScreen.beat); // and over to the other
    expect(moved(0).first, lessThan(-10));
    expect(moved(1).first, greaterThan(10));
  });

  testWidgets('never bares an edge, on a phone or an iPad', (tester) async {
    for (final size in const [Size(402, 874), Size(1366, 1024)]) {
      await open(tester, size: size);
      await tester.pump(SplashScreen.beat ~/ 2);
      for (var r = 0; r < 2; r++) {
        final x = xs(tester, r);
        final gap = x[1] - x[0];
        expect(x.first, lessThan(gap / 2));
        expect(x.last, greaterThan(size.width - gap / 2));
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('holds still with Reduce Motion', (tester) async {
    await open(tester, reduceMotion: true);
    final before = xs(tester, 0);
    await tester.pump(SplashScreen.beat ~/ 2);
    expect(xs(tester, 0), before);
  });

  // Frames to look at: EMOJIO_RENDERS=<dir> flutter test test/splash_test.dart
  testWidgets('renders', (tester) async {
    final dir = Platform.environment['EMOJIO_RENDERS']!;
    await open(tester);
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/branding/logo.png'),
        tester.element(find.byType(SplashScreen)),
      ),
    );
    for (final (name, wait) in [
      ('right', SplashScreen.beat ~/ 2),
      ('middle', SplashScreen.beat ~/ 2),
      ('left', SplashScreen.beat ~/ 2),
    ]) {
      await tester.pump(wait);
      final b = tester.renderObject<RenderRepaintBoundary>(
        find.ancestor(
          of: find.byType(SplashScreen),
          matching: find.byType(RepaintBoundary),
        ).first,
      );
      await tester.runAsync(() async {
        final img = await b.toImage();
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$dir/splash-$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
  }, skip: Platform.environment['EMOJIO_RENDERS'] == null);
}
