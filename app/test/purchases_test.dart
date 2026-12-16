import 'dart:async';

import 'package:emojio/monetization/purchases.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// The real PurchaseManager against a stand-in for RevenueCat's native side.
void main() {
  const channel = MethodChannel('purchases_flutter');
  late List<String> calls;

  void native(WidgetTester tester, Future<Object?>? Function(String) answer) {
    calls = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) {
      calls.add(call.method);
      return answer(call.method);
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
  }

  testWidgets('a silent network never holds up launch', (tester) async {
    native(
      tester,
      (m) => m == 'getCustomerInfo' || m == 'getOfferings'
          ? Completer<Object?>().future
          : Future.value(),
    );
    final p = PurchaseManager();
    var booted = false;
    unawaited(p.init().then((_) => booted = true));
    await tester.pump(PurchaseManager.customerWait);
    await tester.pump();
    expect(booted, isTrue);
    expect(p.loading, isTrue, reason: 'the paywall shows a spinner meanwhile');
  });

  testWidgets('Try Again works after setup itself failed', (tester) async {
    var down = true;
    native(tester, (m) {
      if (m == 'setupPurchases' && down) {
        return Future.error(PlatformException(code: '0', message: 'no'));
      }
      if (m == 'getOfferings') {
        return Future.value({'all': <String, dynamic>{}, 'current': null});
      }
      if (m == 'getCustomerInfo') {
        return Future.error(PlatformException(code: '10', message: 'offline'));
      }
      return Future.value();
    });
    final p = PurchaseManager();
    await p.init();
    expect(p.available, isFalse);
    expect(calls, isNot(contains('getOfferings')));

    down = false;
    await p.reload();
    expect(p.available, isTrue);
    expect(calls, contains('getOfferings'));
    expect(p.loading, isFalse);
    expect(p.error, isNull, reason: 'offline at launch is not a failed buy');
  });
}
