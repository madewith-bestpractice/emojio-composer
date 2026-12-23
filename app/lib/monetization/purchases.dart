import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:purchases_flutter/purchases_flutter.dart';

/// What the Premium sheet should tell the customer after a tap. The words, in
/// the customer's language, are in PaywallCopy.
enum PurchaseNote {
  /// The store answered: this account has no earlier purchase.
  nothingToRestore,

  /// The store couldn't be reached to buy, or to restore.
  offline,
  restoreOffline,

  /// Purchases are turned off on this device (Screen Time, Family Link).
  notAllowed,

  /// Anything else that stopped a purchase, or a restore.
  failed,
  restoreFailed,
}

/// Emojio's one-time "lifetime" unlock, via RevenueCat (`purchases_flutter`).
///
/// RevenueCat sits on top of the same App Store / Play product — it does NOT
/// replace the store IAP. Dashboard setup (once):
///   1. Products    → add your App Store product `emojio.unlock_forever`
///                    (+ the Play product later).
///   2. Entitlements→ create one with identifier [entitlementId] and attach
///                    the product to it.
///   3. Offerings   → create an offering (e.g. "default") with a **lifetime**
///                    package pointing to that product.
///
/// Entitlement state is checked from [CustomerInfo]; RevenueCat caches it
/// locally, so the launch gate is instant and works offline.
class PurchaseManager extends ChangeNotifier {
  /// RevenueCat PUBLIC SDK keys — designed to be embedded in the app binary.
  /// Platform-specific: the Apple key serves iOS + macOS, the Google key
  /// serves Android. (From RevenueCat → Project settings → API keys.)
  static const String _appleApiKey = 'appl_JadovrJqnnwnZGlfdTzOCaimYOw';
  static const String _googleApiKey = 'goog_SyBSDZbIchuFAXDAwSDejqxONLx';
  static String get _apiKey =>
      Platform.isAndroid ? _googleApiKey : _appleApiKey;

  /// MUST exactly match the Entitlement *identifier* in the RevenueCat
  /// dashboard (case- and space-sensitive).
  static const String entitlementId = 'Emojio Genius';

  /// The lifetime package identifier in the offering (diagnostics / hints).
  static const String productId = 'lifetime';

  bool available = false;
  bool unlocked = false;

  /// A purchase is in flight (the store sheet is up).
  bool purchasePending = false;

  /// A restore is in flight.
  bool restoring = false;

  /// The offering is being (re)fetched.
  bool loading = false;

  /// The store accepted the purchase but is waiting on approval (Ask to Buy,
  /// or a Play "pending" payment). Premium arrives through the customer-info
  /// listener once it's approved.
  bool awaitingApproval = false;

  /// The store completed the purchase but Premium didn't arrive with it. The
  /// sheet then offers Restore in place of the buy button. Cleared when the
  /// unlock lands, from a restore or from the customer-info listener.
  bool paidNotUnlocked = false;

  /// What the last purchase or restore came to, when there is something to say.
  PurchaseNote? note;

  /// RevenueCat has told us who this customer is, from the network or its
  /// cache. Until then [unlocked] being false means "don't know".
  bool customerKnown = false;

  Package? product; // the lifetime package from the current offering
  String? error; // the raw failure, for developers; customers see [note]

  String get priceLabel => product?.storeProduct.priceString ?? '';

  /// True once we hold a package the store will actually sell. False means the
  /// offering never loaded — no agreement, no network, product not yet live —
  /// and every purchase surface must say so rather than render empty.
  bool get canBuy => product != null;

  /// Re-fetches the current offering, so a transient load failure isn't
  /// permanent and the unlock sheet can offer a retry.
  Future<void> reload() async {
    if (loading) return;
    error = null;
    note = null;
    loading = true;
    notifyListeners();
    // Setup itself failed at boot: try it again, or "Try Again" would do
    // nothing until the app was relaunched.
    if (!available && await _configure()) await _loadCustomer();
    if (available) await _loadOffering();
    loading = false;
    notifyListeners();
  }

  /// How long boot waits to hear whether Premium is owned. RevenueCat answers
  /// from its cache at once; only a first launch has to ask the network, and
  /// that must not hold up the splash screen.
  static const customerWait = Duration(seconds: 2);

  Future<void> init() async {
    if (!await _configure()) {
      notifyListeners();
      return;
    }
    // A late answer still lands: _loadCustomer notifies when it arrives.
    await _loadCustomer().timeout(customerWait, onTimeout: () {});
    unawaited(reload());
  }

  Future<bool> _configure() async {
    try {
      if (kDebugMode) await Purchases.setLogLevel(LogLevel.debug);
      await Purchases.configure(PurchasesConfiguration(_apiKey));
      Purchases.addCustomerInfoUpdateListener(_onCustomerInfo);
      return available = true;
    } catch (e) {
      error = '$e';
      return false;
    }
  }

  /// Not an [error] when it fails: nobody asked for anything yet, and the
  /// paywall would say a purchase "didn't go through".
  Future<void> _loadCustomer() async {
    try {
      _onCustomerInfo(await Purchases.getCustomerInfo());
    } catch (e) {
      debugPrint('customer info unavailable: $e');
    }
  }

  Future<void> _loadOffering() async {
    try {
      final current = (await Purchases.getOfferings()).current;
      if (current == null) return;
      // Resolve in order of how specific the match is: the offering's own
      // lifetime slot, then a package named [productId], then — only when the
      // offering holds exactly one package — that package. Never fall back to
      // `.first` on a multi-package offering: the store's ordering would then
      // decide what the customer is charged.
      product =
          current.lifetime ??
          current.availablePackages
              .where((p) => p.identifier == productId)
              .firstOrNull ??
          (current.availablePackages.length == 1
              ? current.availablePackages.first
              : null);
    } catch (e) {
      error = '$e';
    }
  }

  void _onCustomerInfo(CustomerInfo info) {
    _apply(info);
    notifyListeners();
  }

  void _apply(CustomerInfo info) {
    customerKnown = true;
    unlocked = info.entitlements.active.containsKey(entitlementId);
    if (unlocked) {
      awaitingApproval = false;
      paidNotUnlocked = false;
    }
  }

  /// Buy the lifetime unlock. Silently ignores user cancellation; says what
  /// went wrong otherwise in [note], or [paidNotUnlocked] when the store took
  /// the payment and Premium still isn't on.
  Future<void> buy() async {
    final p = product;
    if (p == null) {
      error = 'Product unavailable';
      note = PurchaseNote.failed;
      notifyListeners();
      return;
    }
    error = null;
    note = null;
    purchasePending = true;
    notifyListeners();
    try {
      final result = await Purchases.purchase(PurchaseParams.package(p));
      _apply(result.customerInfo);
      paidNotUnlocked = !unlocked;
    } on PlatformException catch (e) {
      switch (_codeOf(e)) {
        case PurchasesErrorCode.purchaseCancelledError:
          break; // the user backed out: not an error
        case PurchasesErrorCode.paymentPendingError:
          awaitingApproval = true;
        case PurchasesErrorCode.productAlreadyPurchasedError:
          // Owned on this store account already: restore says so for real.
          await restore();
          if (note == PurchaseNote.nothingToRestore) paidNotUnlocked = true;
        case final code:
          error = e.message ?? '$e';
          note = _isOffline(code)
              ? PurchaseNote.offline
              : code == PurchasesErrorCode.purchaseNotAllowedError
              ? PurchaseNote.notAllowed
              : PurchaseNote.failed;
      }
    } catch (e) {
      error = '$e';
      note = PurchaseNote.failed;
    } finally {
      purchasePending = false;
      notifyListeners();
    }
  }

  /// RevenueCat's code for [e]. Its own helper throws on a code that isn't a
  /// number, which would leave a failure unexplained.
  static PurchasesErrorCode _codeOf(PlatformException e) =>
      num.tryParse(e.code) == null
      ? PurchasesErrorCode.unknownError
      : PurchasesErrorHelper.getErrorCode(e);

  static bool _isOffline(PurchasesErrorCode code) =>
      code == PurchasesErrorCode.networkError ||
      code == PurchasesErrorCode.offlineConnectionError ||
      code == PurchasesErrorCode.productRequestTimeout;

  /// Replays past purchases so the entitlement survives reinstall / new device.
  /// Always leaves a [note] when Premium didn't come back, so the button never
  /// looks dead.
  Future<void> restore() async {
    if (restoring) return;
    error = null;
    note = null;
    restoring = true;
    notifyListeners();
    try {
      _apply(await Purchases.restorePurchases());
      if (!unlocked) note = PurchaseNote.nothingToRestore;
    } on PlatformException catch (e) {
      error = e.message ?? '$e';
      note = _isOffline(_codeOf(e))
          ? PurchaseNote.restoreOffline
          : PurchaseNote.restoreFailed;
    } catch (e) {
      error = '$e';
      note = PurchaseNote.restoreFailed;
    } finally {
      restoring = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    Purchases.removeCustomerInfoUpdateListener(_onCustomerInfo);
    super.dispose();
  }
}
