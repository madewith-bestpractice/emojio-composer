// Answers the grown-up check as a grown-up would: reads the number in words
// off the screen and types it.
import 'package:emojio/monetization/paywall_copy.dart';
import 'package:emojio/theme.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every number the check can ask for.
final gateNumbers = [
  for (var n = 21; n < 100; n++)
    if (n % 10 != 0) n,
];

/// The number asked for now, or null when the check isn't up.
int? askedNumber(PaywallCopy copy) => gateNumbers
    .where((n) => find.text(copy.inWords(n)).evaluate().isNotEmpty)
    .firstOrNull;

Finder gateKey(String label) => find.byWidgetPredicate(
  (w) => w is ToyButton && w.label == label,
  description: '"$label" key',
);

Future<void> typeNumber(WidgetTester tester, PaywallCopy copy, int n) async {
  for (final d in '$n'.split('')) {
    await tester.tap(gateKey(d));
    await tester.pump();
  }
  await tester.tap(gateKey(copy.gateGo.toUpperCase()));
  await tester.pump();
}

/// Passes the check that is up.
Future<void> passGrownUpCheck(WidgetTester tester, [PaywallCopy? copy]) async {
  final c = copy ?? PaywallCopy.all.first;
  await typeNumber(tester, c, askedNumber(c)!);
}
