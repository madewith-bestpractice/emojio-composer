// The grown-up check before a purchase: a number in words, typed as digits.
import 'dart:math' as math;

import 'package:emojio/monetization/grown_up_check.dart';
import 'package:emojio/monetization/paywall.dart';
import 'package:emojio/monetization/paywall_copy.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_purchases.dart';
import 'support/grown_up.dart';

final _en = PaywallCopy.all.first;
final _check = find.byType(GrownUpCheck);
final _sheet = find.byType(UnlockSheet);

Finder _text(String s) => find.byWidgetPredicate(
  (w) => w is Text && (w.data ?? '').toLowerCase().contains(s.toLowerCase()),
  description: 'text containing "$s"',
);

/// The Premium sheet as the app opens it, up to the check.
Future<void> _open(WidgetTester tester, FakePurchaseManager p) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => presentEmojioPaywall(context, p),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await _buy(tester);
}

Future<void> _buy(WidgetTester tester) async {
  await tester.ensureVisible(_text('Get Premium'));
  await tester.tap(_text('Get Premium'));
  await tester.pumpAndSettle();
}

void main() {
  test('numbers: two digits, no round tens, never the same twice running', () {
    final random = math.Random(1);
    var last = 0;
    for (var i = 0; i < 2000; i++) {
      final n = grownUpNumber(random, last: last);
      expect(gateNumbers, contains(n));
      expect(n, isNot(last));
      last = n;
    }
  });

  test('numbers in words, in every language', () {
    const said = {
      'en': {21: 'twenty-one', 47: 'forty-seven', 99: 'ninety-nine'},
      'es': {
        22: 'veintidós',
        31: 'treinta y uno',
        47: 'cuarenta y siete',
        99: 'noventa y nueve',
      },
      'pt': {21: 'vinte e um', 53: 'cinquenta e três', 99: 'noventa e nove'},
      'de': {
        21: 'einundzwanzig',
        37: 'siebenunddreißig',
        66: 'sechsundsechzig',
        99: 'neunundneunzig',
      },
      'fr': {
        21: 'vingt et un',
        61: 'soixante et un',
        65: 'soixante-cinq',
        71: 'soixante et onze',
        77: 'soixante-dix-sept',
        81: 'quatre-vingt-un',
        91: 'quatre-vingt-onze',
        99: 'quatre-vingt-dix-neuf',
      },
      'ja': {21: '二十一', 47: '四十七', 99: '九十九'},
      'ko': {21: '이십일', 47: '사십칠', 99: '구십구'},
    };
    for (final c in PaywallCopy.all) {
      final words = said[c.locale.languageCode]!;
      for (final MapEntry(key: n, value: word) in words.entries) {
        expect(c.inWords(n), word);
      }
      expect(
        {for (final n in gateNumbers) c.inWords(n)},
        hasLength(gateNumbers.length),
        reason: '${c.locale}: each number has its own words',
      );
    }
  });

  testWidgets('Get Premium asks first; the right number starts the purchase', (
    tester,
  ) async {
    final p = FakePurchaseManager();
    await _open(tester, p);
    expect(_check, findsOneWidget);
    expect(p.buys, 0);
    await passGrownUpCheck(tester);
    expect(p.buys, 1);
    await tester.pumpAndSettle();
    expect(_sheet, findsNothing, reason: 'bought');
  });

  testWidgets('a wrong number: says so, asks another, and sells nothing', (
    tester,
  ) async {
    final p = FakePurchaseManager();
    await _open(tester, p);
    final first = askedNumber(_en)!;
    await typeNumber(tester, _en, first == 21 ? 22 : 21);
    expect(p.buys, 0);
    expect(find.text(_en.gateWrong), findsOneWidget);
    expect(askedNumber(_en), isNot(first));
    expect(find.text('– –'), findsOneWidget, reason: 'typed digits cleared');
    await passGrownUpCheck(tester);
    expect(p.buys, 1);
  });

  testWidgets('Go on needs both digits; delete takes the last one away', (
    tester,
  ) async {
    final p = FakePurchaseManager();
    await _open(tester, p);
    final asked = askedNumber(_en);
    await tester.tap(gateKey('4'));
    await tester.pump();
    await tester.tap(gateKey('GO ON'));
    await tester.pump();
    expect(askedNumber(_en), asked);
    expect(find.text('4 –'), findsOneWidget);
    await tester.tap(gateKey(_en.gateDelete));
    await tester.pump();
    expect(find.text('– –'), findsOneWidget);
    expect(p.buys, 0);
  });

  testWidgets('Not now, back and a tap outside return to the offer', (
    tester,
  ) async {
    final p = FakePurchaseManager();
    await _open(tester, p);
    for (final leave in [
      () => tester.tap(find.text(_en.notNow)),
      () => tester.binding.handlePopRoute(),
      () => tester.tapAt(const Offset(5, 5)),
      () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
    ]) {
      if (_check.evaluate().isEmpty) await _buy(tester);
      await leave();
      await tester.pumpAndSettle();
      expect(_check, findsNothing);
      expect(_sheet, findsOneWidget);
      expect(_text('Get Premium'), findsOneWidget);
    }
    expect(p.buys, 0);
    // From the offer, back closes the sheet as before.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_sheet, findsNothing);
  });

  testWidgets('every purchase asks again; nothing is remembered', (
    tester,
  ) async {
    final p = FakePurchaseManager(buyOutcome: BuyOutcome.cancel);
    await _open(tester, p);
    await passGrownUpCheck(tester);
    await tester.pumpAndSettle();
    expect(p.buys, 1);
    await _buy(tester);
    expect(_check, findsOneWidget);
    expect(p.buys, 1);
  });

  testWidgets('Restore is not behind it', (tester) async {
    final p = FakePurchaseManager(ownedOnStore: true);
    await _open(tester, p);
    await tester.tap(find.text(_en.notNow));
    await tester.pumpAndSettle();
    await tester.tap(_text(_en.restore));
    await tester.pumpAndSettle();
    expect(p.restores, 1);
    expect(_sheet, findsNothing);
  });

  testWidgets('Premium arriving meanwhile closes the whole sheet', (
    tester,
  ) async {
    final p = FakePurchaseManager();
    await _open(tester, p);
    p.grant();
    await tester.pumpAndSettle();
    expect(_sheet, findsNothing);
  });

  testWidgets('a keyboard: digits, Backspace and Return', (tester) async {
    final p = FakePurchaseManager();
    await _open(tester, p);
    final digits = [
      for (final d in '${askedNumber(_en)}'.split(''))
        LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + int.parse(d)),
    ];
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad3);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(p.buys, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    for (final key in digits) {
      await tester.sendKeyEvent(key);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(p.buys, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a screen reader hears the question, the keys and the answer', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, FakePurchaseManager());
    final asked = askedNumber(_en)!;
    expect(
      tester.getSemantics(find.text(_en.inWords(asked))),
      isSemantics(
        label: '${_en.gateText}\n${_en.inWords(asked)}',
        isLiveRegion: true,
      ),
    );
    expect(find.bySemanticsLabel(_en.gateNothingTyped), findsOneWidget);
    for (final label in [
      for (var d = 0; d < 10; d++) '$d',
      _en.gateDelete,
      'GO ON',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    await tester.tap(gateKey('4'));
    await tester.tap(gateKey('7'));
    await tester.pump();
    expect(find.bySemanticsLabel('Typed 4 7'), findsOneWidget);
    semantics.dispose();
  });
}
