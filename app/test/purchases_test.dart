import 'dart:async';

import 'package:emojio/monetization/purchases.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

Map<String, dynamic> _customer({bool owned = false}) {
  final active = {
    if (owned)
      PurchaseManager.entitlementId: {
        'identifier': PurchaseManager.entitlementId,
        'isActive': true,
        'willRenew': false,
        'latestPurchaseDate': '2026-12-23T00:00:00Z',
        'originalPurchaseDate': '2026-12-23T00:00:00Z',
        'productIdentifier': 'emojio.unlock_forever',
        'isSandbox': true,
      },
  };
  return {
    'entitlements': {'all': active, 'active': active},
    'allPurchaseDates': <String, String?>{},
    'activeSubscriptions': <String>[],
    'allPurchasedProductIdentifiers': <String>[],
    'nonSubscriptionTransactions': <Object>[],
    'firstSeen': '2026-12-23T00:00:00Z',
    'originalAppUserId': 'someone',
    'allExpirationDates': <String, String?>{},
    'requestDate': '2026-12-23T00:00:00Z',
  };
}

final _lifetime = {
  'identifier': r'$rc_lifetime',
  'packageType': 'LIFETIME',
  'product': {
    'identifier': 'emojio.unlock_forever',
    'description': '',
    'title': 'Emojio Premium',
    'price': 4.99,
    'priceString': r'$4.99',
    'currencyCode': 'USD',
  },
  'presentedOfferingContext': {'offeringIdentifier': 'default'},
};
final _offering = {
  'identifier': 'default',
  'serverDescription': '',
  'metadata': <String, Object>{},
  'availablePackages': [_lifetime],
  'lifetime': _lifetime,
};
final _offerings = {
  'all': {'default': _offering},
  'current': _offering,
};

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

  // A store that sells the lifetime package and answers purchases and restores
  // with [answers].
  Future<PurchaseManager> openStore(
    WidgetTester tester,
    Map<String, Future<Object?> Function()> answers,
  ) async {
    native(
      tester,
      (m) => switch (m) {
        _ when answers.containsKey(m) => answers[m]!(),
        'getCustomerInfo' => Future.value(_customer()),
        'getOfferings' => Future.value(_offerings),
        _ => Future.value(),
      },
    );
    final p = PurchaseManager();
    await p.init();
    await tester.pump();
    expect(p.canBuy, isTrue);
    return p;
  }

  Future<Object?> storeError(PurchasesErrorCode code) =>
      Future.error(PlatformException(code: '${code.index}', message: 'x'));

  testWidgets('a charge without the entitlement is noticed, then restored', (
    tester,
  ) async {
    var owned = false;
    final p = await openStore(tester, {
      'purchasePackage': () async => {
        'customerInfo': _customer(),
        'transaction': {
          'transactionIdentifier': 't',
          'productIdentifier': 'emojio.unlock_forever',
          'purchaseDate': '2026-12-23T00:00:00Z',
        },
      },
      'restorePurchases': () async => _customer(owned: owned),
    });
    await p.buy();
    expect(p.unlocked, isFalse);
    expect(p.paidNotUnlocked, isTrue);
    await p.restore();
    expect(p.paidNotUnlocked, isTrue, reason: 'nothing found: still not on');
    owned = true;
    await p.restore();
    expect(p.unlocked, isTrue);
    expect(p.paidNotUnlocked, isFalse);
    expect(p.note, isNull);
  });

  testWidgets('offline, refused and unknown failures are told apart', (
    tester,
  ) async {
    late Future<Object?> Function() answer;
    final p = await openStore(tester, {
      'purchasePackage': () => answer(),
      'restorePurchases': () => answer(),
    });
    for (final (code, onBuy, onRestore) in [
      (
        PurchasesErrorCode.offlineConnectionError,
        PurchaseNote.offline,
        PurchaseNote.restoreOffline,
      ),
      (
        PurchasesErrorCode.networkError,
        PurchaseNote.offline,
        PurchaseNote.restoreOffline,
      ),
      (
        PurchasesErrorCode.purchaseNotAllowedError,
        PurchaseNote.notAllowed,
        PurchaseNote.restoreFailed,
      ),
      (
        PurchasesErrorCode.storeProblemError,
        PurchaseNote.failed,
        PurchaseNote.restoreFailed,
      ),
    ]) {
      answer = () => storeError(code);
      await p.buy();
      expect(p.note, onBuy, reason: code.name);
      await p.restore();
      expect(p.note, onRestore, reason: code.name);
      expect(p.paidNotUnlocked, isFalse, reason: code.name);
    }
    answer = () => Future.error(PlatformException(code: 'odd'));
    await p.buy();
    expect(p.note, PurchaseNote.failed);
    answer = () => storeError(PurchasesErrorCode.purchaseCancelledError);
    await p.buy();
    expect(p.note, isNull, reason: 'backing out needs no message');
  });
}
