import 'dart:async';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:orbit_dash/gem_shop.dart';
import 'package:orbit_dash/gem_wallet.dart';

enum GemBillingStatus { pending, purchased, restored, canceled, failed }

@immutable
class GemBillingPurchase {
  const GemBillingPurchase({
    required this.productId,
    required this.status,
    required this.purchaseToken,
    required this.purchaseId,
    required this.pendingCompletion,
  });

  final String productId;
  final GemBillingStatus status;
  final String purchaseToken;
  final String? purchaseId;
  final bool pendingCompletion;
  String get deduplicationKey => purchaseToken.isNotEmpty
      ? purchaseToken
      : (purchaseId ?? '$productId:${status.name}');
}

@immutable
class GemBillingProduct {
  const GemBillingProduct({required this.id, required this.price});
  final String id;
  final String price;
}

class GemBillingProductQuery {
  const GemBillingProductQuery({
    required this.available,
    required this.products,
    this.missingIds = const {},
  });

  final bool available;
  final Map<String, GemBillingProduct> products;
  final Set<String> missingIds;
}

/// Small seam around Play Billing so purchase lifecycle tests stay local.
abstract interface class GemBillingGateway {
  Stream<List<GemBillingPurchase>> get purchaseUpdates;
  Future<GemBillingProductQuery> queryProducts(Set<String> productIds);
  Future<bool> buyConsumable({
    required String productId,
    required String obfuscatedAccountId,
  });
  Future<void> complete(GemBillingPurchase purchase);
  Future<void> restore({required String obfuscatedAccountId});
  Future<void> dispose();
}

class InAppPurchaseGemBillingGateway implements GemBillingGateway {
  InAppPurchaseGemBillingGateway({InAppPurchase? store})
    : _store = store ?? InAppPurchase.instance {
    _subscription = _store.purchaseStream.listen((purchases) {
      _purchaseController.add(purchases.map(_mapPurchase).toList());
    }, onError: _purchaseController.addError);
  }

  final InAppPurchase _store;
  final StreamController<List<GemBillingPurchase>> _purchaseController =
      StreamController<List<GemBillingPurchase>>.broadcast();
  final Map<String, ProductDetails> _products = {};
  late final StreamSubscription<List<PurchaseDetails>> _subscription;

  @override
  Stream<List<GemBillingPurchase>> get purchaseUpdates =>
      _purchaseController.stream;

  @override
  Future<GemBillingProductQuery> queryProducts(Set<String> productIds) async {
    final available = await _store.isAvailable();
    if (!available) {
      return const GemBillingProductQuery(available: false, products: {});
    }
    final response = await _store.queryProductDetails(productIds);
    for (final product in response.productDetails) {
      _products[product.id] = product;
    }
    return GemBillingProductQuery(
      available: true,
      products: {
        for (final product in response.productDetails)
          product.id: GemBillingProduct(id: product.id, price: product.price),
      },
      missingIds: response.notFoundIDs.toSet(),
    );
  }

  @override
  Future<bool> buyConsumable({
    required String productId,
    required String obfuscatedAccountId,
  }) async {
    final product = _products[productId];
    if (product == null) return false;
    return _store.buyConsumable(
      purchaseParam: PurchaseParam(
        productDetails: product,
        applicationUserName: obfuscatedAccountId,
      ),
      autoConsume: false,
    );
  }

  @override
  Future<void> complete(GemBillingPurchase purchase) async {
    final details = await _currentPurchaseDetails(purchase);
    for (final detail in details) {
      await _store.completePurchase(detail);
    }
    _purchaseDetails.remove(purchase.deduplicationKey);
  }

  Future<List<PurchaseDetails>> _currentPurchaseDetails(
    GemBillingPurchase purchase,
  ) async {
    // The generic stream object intentionally carries no raw receipt/token.
    // Keep a short-lived lookup by transaction token only for finalization.
    return _purchaseDetails[purchase.deduplicationKey] ?? const [];
  }

  final Map<String, List<PurchaseDetails>> _purchaseDetails = {};

  @override
  Future<void> restore({required String obfuscatedAccountId}) =>
      _store.restorePurchases(applicationUserName: obfuscatedAccountId);

  GemBillingPurchase _mapPurchase(PurchaseDetails purchase) {
    final mapped = GemBillingPurchase(
      productId: purchase.productID,
      status: switch (purchase.status) {
        PurchaseStatus.pending => GemBillingStatus.pending,
        PurchaseStatus.purchased => GemBillingStatus.purchased,
        PurchaseStatus.restored => GemBillingStatus.restored,
        PurchaseStatus.canceled => GemBillingStatus.canceled,
        PurchaseStatus.error => GemBillingStatus.failed,
      },
      purchaseToken: purchase.verificationData.serverVerificationData,
      purchaseId: purchase.purchaseID,
      pendingCompletion: purchase.pendingCompletePurchase,
    );
    if (mapped.purchaseToken.isNotEmpty) {
      _purchaseDetails[mapped.deduplicationKey] = [purchase];
    }
    return mapped;
  }

  @override
  Future<void> dispose() async {
    await _subscription.cancel();
    await _purchaseController.close();
    _purchaseDetails.clear();
  }
}

@immutable
class GemPurchaseVerification {
  const GemPurchaseVerification({
    required this.state,
    required this.transactionId,
    required this.grantedGems,
  });

  final String state;
  final String transactionId;
  final int grantedGems;
}

abstract interface class GemPurchaseVerifier {
  Future<GemPurchaseVerification> verify({
    required String productId,
    required String purchaseToken,
  });
}

class FirebaseGemPurchaseVerifier implements GemPurchaseVerifier {
  FirebaseGemPurchaseVerifier({FirebaseFunctions? functions})
    : _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFunctions _functions;

  @override
  Future<GemPurchaseVerification> verify({
    required String productId,
    required String purchaseToken,
  }) async {
    final response = await _functions
        .httpsCallable('verifyAndFulfillGemPurchase')
        .call<Map<Object?, Object?>>({
          'productId': productId,
          'purchaseToken': purchaseToken,
        });
    final data = response.data;
    final state = data['state'];
    final transactionId = data['transactionId'];
    final quantity = data['gemQuantityGranted'];
    if (state is! String || transactionId is! String || quantity is! int) {
      throw const FormatException('Malformed purchase verification response.');
    }
    return GemPurchaseVerification(
      state: state,
      transactionId: transactionId,
      grantedGems: quantity,
    );
  }
}

/// Google Play purchase client. Billing data is sent only to the trusted
/// callable and never logged. UID binding is checked both before launch and
/// before every verification.
class GooglePlayGemPurchaseService implements GemPurchaseService {
  GooglePlayGemPurchaseService({
    required this.uid,
    required this.wallet,
    this.auth,
    GemBillingGateway? billing,
    GemPurchaseVerifier? verifier,
    this.isAuthenticatedForUid,
    this.onBalanceChanged,
  }) : _billing = billing ?? InAppPurchaseGemBillingGateway(),
       _verifier = verifier ?? FirebaseGemPurchaseVerifier() {
    _purchaseSubscription = _billing.purchaseUpdates.listen(
      _onPurchaseBatch,
      onError: (_) => _completeActiveFor(
        _activeProductId ?? '',
        const GemPurchaseResult(GemPurchaseStatus.failed),
      ),
    );
    _obfuscatedAccountId = sha256.convert(uid.codeUnits).toString();
    unawaited(_restorePreviousPurchases());
  }

  final String uid;
  final GemWallet wallet;
  final FirebaseAuth? auth;
  final GemBillingGateway _billing;
  final GemPurchaseVerifier _verifier;
  final bool Function()? isAuthenticatedForUid;
  final void Function(int balance)? onBalanceChanged;
  final Map<String, String> _prices = {};
  final Set<String> _availableProducts = {};
  final Set<String> _processingPurchaseKeys = {};
  final StreamController<GemPurchaseResult> _updates =
      StreamController<GemPurchaseResult>.broadcast();
  late final StreamSubscription<List<GemBillingPurchase>> _purchaseSubscription;
  late final String _obfuscatedAccountId;
  Completer<GemPurchaseResult>? _activeResult;
  String? _activeProductId;
  bool _requestInProgress = false;
  bool _hasPendingTransaction = false;
  GemBillingPurchase? _retryablePurchase;
  bool _disposed = false;

  @override
  Stream<GemPurchaseResult> get updates => _updates.stream;

  @override
  String? storePrice(String productId) => _prices[productId];

  @override
  bool get isAvailable => Platform.isAndroid && _isCurrentAuthenticatedUser();

  @override
  bool productAvailable(String productId) =>
      isAvailable && _availableProducts.contains(productId);

  @override
  Future<void> loadProducts() async {
    try {
      final result = await _billing.queryProducts(
        gemPackages.map((package) => package.id).toSet(),
      );
      _prices
        ..clear()
        ..addAll({
          for (final entry in result.products.entries)
            entry.key: entry.value.price,
        });
      _availableProducts
        ..clear()
        ..addAll(result.products.keys);
      if (!result.available || result.missingIds.isNotEmpty) {
        _emit(const GemPurchaseResult(GemPurchaseStatus.unavailable));
      }
    } catch (_) {
      _emit(const GemPurchaseResult(GemPurchaseStatus.unavailable));
    }
  }

  @override
  Future<GemPurchaseResult> purchase(GemPackage package) async {
    if (_disposed || _requestInProgress) {
      return const GemPurchaseResult(GemPurchaseStatus.failed);
    }
    if (_hasPendingTransaction) {
      final retry = _retryablePurchase;
      if (retry != null && retry.productId == package.id) {
        return _retryVerification(retry);
      }
      return const GemPurchaseResult(GemPurchaseStatus.pending);
    }
    final trustedPackage = gemPackages.where((item) => item.id == package.id);
    if (trustedPackage.length != 1 ||
        trustedPackage.single.totalGems != package.totalGems ||
        !_isCurrentAuthenticatedUser()) {
      return const GemPurchaseResult(GemPurchaseStatus.unavailable);
    }
    _requestInProgress = true;
    _activeProductId = package.id;
    _activeResult = Completer<GemPurchaseResult>();
    try {
      final products = await _billing.queryProducts({package.id});
      if (!products.available || !products.products.containsKey(package.id)) {
        return _finishActive(
          const GemPurchaseResult(GemPurchaseStatus.unavailable),
        );
      }
      _prices[package.id] = products.products[package.id]!.price;
      _emit(const GemPurchaseResult(GemPurchaseStatus.initiated));
      final launched = await _billing.buyConsumable(
        productId: package.id,
        obfuscatedAccountId: _obfuscatedAccountId,
      );
      if (!launched && !_activeResult!.isCompleted) {
        return _finishActive(const GemPurchaseResult(GemPurchaseStatus.failed));
      }
      return await _activeResult!.future.timeout(
        const Duration(minutes: 4),
        onTimeout: () => const GemPurchaseResult(GemPurchaseStatus.failed),
      );
    } catch (_) {
      return _finishActive(const GemPurchaseResult(GemPurchaseStatus.failed));
    } finally {
      _activeResult = null;
      _activeProductId = null;
      _requestInProgress = false;
    }
  }

  Future<GemPurchaseResult> _retryVerification(
    GemBillingPurchase purchase,
  ) async {
    _requestInProgress = true;
    _activeProductId = purchase.productId;
    _activeResult = Completer<GemPurchaseResult>();
    final result = _activeResult!;
    unawaited(_processPurchase(purchase));
    try {
      return await result.future.timeout(
        const Duration(minutes: 4),
        onTimeout: () =>
            const GemPurchaseResult(GemPurchaseStatus.verificationFailed),
      );
    } finally {
      _activeResult = null;
      _activeProductId = null;
      _requestInProgress = false;
    }
  }

  bool _isCurrentAuthenticatedUser() =>
      uid.isNotEmpty &&
      (isAuthenticatedForUid?.call() ?? auth?.currentUser?.uid == uid);

  Future<void> _restorePreviousPurchases() async {
    if (Platform.isAndroid && _isCurrentAuthenticatedUser()) {
      try {
        await _billing.restore(obfuscatedAccountId: _obfuscatedAccountId);
      } catch (_) {
        // Restored events are also delivered through the purchase stream.
        // A later shop opening or Play redelivery can retry safely.
      }
    }
  }

  void _onPurchaseBatch(List<GemBillingPurchase> purchases) {
    for (final purchase in purchases) {
      unawaited(_processPurchase(purchase));
    }
  }

  Future<void> _processPurchase(GemBillingPurchase purchase) async {
    if (purchase.status == GemBillingStatus.pending) {
      _hasPendingTransaction = true;
      _completeActiveFor(
        purchase.productId,
        const GemPurchaseResult(GemPurchaseStatus.pending),
      );
      return;
    }
    if (purchase.status == GemBillingStatus.canceled) {
      _hasPendingTransaction = false;
      _completeActiveFor(
        purchase.productId,
        const GemPurchaseResult(GemPurchaseStatus.canceled),
      );
      return;
    }
    if (purchase.status == GemBillingStatus.failed) {
      _hasPendingTransaction = false;
      _completeActiveFor(
        purchase.productId,
        const GemPurchaseResult(GemPurchaseStatus.failed),
      );
      return;
    }

    final package = gemPackages.where((item) => item.id == purchase.productId);
    if (package.length != 1 ||
        purchase.purchaseToken.isEmpty ||
        !_isCurrentAuthenticatedUser()) {
      _completeActiveFor(
        _activeProductId ?? purchase.productId,
        const GemPurchaseResult(GemPurchaseStatus.verificationFailed),
      );
      return;
    }
    _hasPendingTransaction = true;
    if (!_processingPurchaseKeys.add(purchase.deduplicationKey)) return;
    _emit(const GemPurchaseResult(GemPurchaseStatus.verifying));
    try {
      final result = await _verifier.verify(
        productId: purchase.productId,
        purchaseToken: purchase.purchaseToken,
      );
      if (result.state == 'pending' && result.grantedGems == 0) {
        _hasPendingTransaction = true;
        _retryablePurchase = purchase;
        _completeActiveFor(
          purchase.productId,
          const GemPurchaseResult(GemPurchaseStatus.pending),
        );
        return;
      }
      final expectedGems = package.single.totalGems;
      if ((result.state != 'fulfilled' &&
              result.state != 'fulfilled_pending_consumption') ||
          result.grantedGems != expectedGems ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(result.transactionId)) {
        _retryablePurchase = purchase;
        _completeActiveFor(
          purchase.productId,
          const GemPurchaseResult(GemPurchaseStatus.verificationFailed),
        );
        return;
      }
      final credited = await wallet.creditVerifiedPurchaseOnce(
        transactionId: result.transactionId,
        amount: result.grantedGems,
      );
      if (!credited &&
          !wallet.hasVerifiedPurchaseTransaction(result.transactionId)) {
        _retryablePurchase = purchase;
        _completeActiveFor(
          purchase.productId,
          const GemPurchaseResult(GemPurchaseStatus.verificationFailed),
        );
        return;
      }
      onBalanceChanged?.call(wallet.balance);
      _hasPendingTransaction = false;
      _retryablePurchase = null;
      final success = GemPurchaseResult(
        GemPurchaseStatus.successful,
        balance: wallet.balance,
      );
      _emit(success);
      _completeActiveFor(purchase.productId, success);
      if (purchase.pendingCompletion) {
        try {
          await _billing.complete(purchase);
        } catch (_) {
          // The backend consumes the product only after durable fulfillment.
          // If client acknowledgment fails, the backend transaction is still
          // idempotent and the Play event may safely be delivered again.
        }
      }
    } catch (_) {
      _hasPendingTransaction = true;
      _retryablePurchase = purchase;
      _completeActiveFor(
        purchase.productId,
        const GemPurchaseResult(GemPurchaseStatus.verificationFailed),
      );
    } finally {
      _processingPurchaseKeys.remove(purchase.deduplicationKey);
    }
  }

  GemPurchaseResult _finishActive(GemPurchaseResult result) {
    _emit(result);
    if (_activeResult != null && !_activeResult!.isCompleted) {
      _activeResult!.complete(result);
    }
    return result;
  }

  void _completeActiveFor(String productId, GemPurchaseResult result) {
    _emit(result);
    if (_activeProductId == productId &&
        _activeResult != null &&
        !_activeResult!.isCompleted) {
      _activeResult!.complete(result);
    }
  }

  void _emit(GemPurchaseResult result) {
    if (!_disposed) _updates.add(result);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _purchaseSubscription.cancel();
    await _billing.dispose();
    await _updates.close();
  }
}
