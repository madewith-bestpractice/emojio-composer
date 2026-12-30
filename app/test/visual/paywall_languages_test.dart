// The purchase surfaces in every language: no overflow on a small phone, at
// the default and at a large text size, and no English left behind.
//
// The PNGs are review images, written only when EMOJIO_RENDERS names a folder:
//   EMOJIO_RENDERS=/tmp/paywalls flutter test test/visual/paywall_languages_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:emojio/main.dart';
import 'package:emojio/monetization/access.dart';
import 'package:emojio/monetization/paywall.dart';
import 'package:emojio/monetization/paywall_copy.dart';
import 'package:emojio/monetization/purchases.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_purchases.dart';
import '../support/fake_services.dart';
import '../support/grown_up.dart';
import '../support/renders.dart';

// The system faces the real app falls back to.
const _fallback = ['Apple Color Emoji', 'Kana', 'Hangul'];

Future<void> _font(String family, String path) async {
  final f = File(path);
  if (!f.existsSync()) return;
  await (FontLoader(
    family,
  )..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
}

const _prices = {
  'en': r'$4.99',
  'es': r'MXN 99.00',
  'pt': 'R\$ 29,90',
  'de': '4,99 €',
  'fr': '4,99 €',
  'ja': '¥800',
  'ko': '₩6,600',
};

void main() {
  setUpAll(() async {
    await loadRenderFonts();
    await _font('PressStart2P', 'assets/fonts/PressStart2P-Regular.ttf');
    await _font(
      'Apple Color Emoji',
      '/System/Library/Fonts/Apple Color Emoji.ttc',
    );
    await _font('CupertinoSystemText', '/System/Library/Fonts/SFNS.ttf');
    await _font('Kana', '/System/Library/Fonts/ヒラギノ角ゴシック W4.ttc');
    await _font('Hangul', '/System/Library/Fonts/AppleSDGothicNeo.ttc');
  });

  test('picks the first device language it has, else English', () {
    String pick(List<Locale> l) =>
        PaywallCopy.forLocales(l).locale.languageCode;
    expect(pick(const [Locale('ca'), Locale('es', 'ES')]), 'es');
    expect(pick(const [Locale('en', 'GB'), Locale('de')]), 'en');
    expect(pick(const [Locale('pt', 'PT')]), 'pt');
    expect(pick(const [Locale('sv')]), 'en');
    expect(pick(const []), 'en');
  });

  test('every language covers every feature, and none is left in English', () {
    final en = PaywallCopy.all.first;
    for (final c in PaywallCopy.all) {
      expect(c.features.keys, containsAll(PremiumFeature.values));
      if (c == en) continue;
      for (final f in PremiumFeature.values) {
        expect(c.title(f), isNot(en.title(f)));
        expect(c.blurb(f), isNot(en.blurb(f)));
      }
      for (final n in PurchaseNote.values) {
        expect(c.note(n), isNot(en.note(n)));
      }
      for (final (a, b) in [
        (c.oneTime, en.oneTime),
        (c.getPremium, en.getPremium),
        (c.restore, en.restore),
        (c.paidNotUnlocked, en.paidNotUnlocked),
        (c.paidStillLocked, en.paidStillLocked),
        (c.trialOverFree, en.trialOverFree),
        (c.gateTitle, en.gateTitle),
        (c.gateText, en.gateText),
        (c.gateWrong, en.gateWrong),
        (c.gateGo, en.gateGo),
        (c.gateDelete, en.gateDelete),
        (c.gateNothingTyped, en.gateNothingTyped),
        (c.gateTyped('4'), en.gateTyped('4')),
        (c.inWords(47), en.inWords(47)),
      ]) {
        expect(a, isNot(b), reason: c.locale.languageCode);
      }
    }
  });

  for (final c in PaywallCopy.all) {
    final lang = c.locale.languageCode;
    for (final scale in [1.0, 2.0]) {
      testWidgets('$lang at text size $scale', (tester) async {
        tester.view
          ..physicalSize = const Size(375, 812) * 2
          ..devicePixelRatio = 2;
        tester.platformDispatcher
          ..localesTestValue = [c.locale]
          ..textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);

        Future<void> show(String name, Widget child, String mustSay) async {
          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              debugShowCheckedModeBanner: false,
              theme: emojioTheme(fontFamilyFallback: _fallback),
              home: Scaffold(
                body: Align(alignment: Alignment.bottomCenter, child: child),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull, reason: name);
          expect(
            find.textContaining(mustSay, findRichText: true),
            findsWidgets,
            reason: name,
          );
          await _save(tester, '$lang-$name${scale == 1 ? '' : '-large'}');
        }

        final price = _prices[lang]!;
        UnlockSheet sheet(PurchaseManager p, [PremiumFeature? reason]) =>
            UnlockSheet(purchases: p, reason: reason, onClose: () {});

        await show('offer', sheet(FakePurchaseManager(price: price)), price);
        await show(
          'voices',
          sheet(FakePurchaseManager(price: price), PremiumFeature.voices),
          c.blurb(PremiumFeature.voices),
        );

        // The grown-up check, from this language's buy button.
        await show('offer', sheet(FakePurchaseManager(price: price)), price);
        final buy = find.textContaining(price);
        await tester.ensureVisible(buy);
        await tester.tap(buy);
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text(c.gateText), findsOneWidget);
        expect(askedNumber(c), isNotNull);
        final check = 'check${scale == 1 ? '' : '-large'}';
        await _save(tester, '$lang-$check');
        await tester.ensureVisible(gateKey('0'));
        await typeNumber(tester, c, 20); // never the number asked for
        expect(tester.takeException(), isNull);
        expect(find.text(c.gateWrong), findsOneWidget);
        await _save(tester, '$lang-$check-wrong');

        await show(
          'paid',
          sheet(FakePurchaseManager()..paidNotUnlocked = true),
          c.paidNotUnlocked,
        );
        final offline = FakePurchaseManager(sellable: false);
        await show('offline', sheet(offline), c.storeUnavailable);
        offline
          ..note = PurchaseNote.restoreOffline
          ..notifyListeners();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text(c.restoreOffline), findsOneWidget);
        await _save(tester, '$lang-offline${scale == 1 ? '' : '-large'}');
        await show(
          'owned',
          sheet(FakePurchaseManager()..unlocked = true),
          c.questions,
        );
        await show(
          'trial-over',
          TrialOverNote(onClose: () {}, onSeePremium: () {}),
          c.trialOverKept,
        );
        await show(
          'ribbon',
          TrialBanner(trial: FixedTrial(running: true), onTap: () {}),
          c.trialLeft(3),
        );
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }
  }
}

Future<void> _save(WidgetTester tester, String name) async {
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
