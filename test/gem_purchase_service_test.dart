import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/gem_purchase_service.dart';
import 'package:orbit_dash/gem_shop.dart';
import 'package:orbit_dash/gem_wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'verified Play transaction credits wallet only after callable success',
    () async {
      final fixture = _Fixture();
      final updates = <GemPurchaseResult>[];
      fixture.service.updates.listen(updates.add);
      final resultFuture = fixture.service.purchase(gemPackages.first);
      await Future<void>.delayed(Duration.zero);

      expect(
        fixture.billing.lastObfuscatedAccountId,
        sha256.convert('player-a'.codeUnits).toString(),
      );
      expect(fixture.billing.buyCount, 1);
      fixture.billing.emit(_purchase());
      await fixture.verifier.called.future;
      expect(fixture.wallet.balance, 0);

      fixture.verifier.response.complete(
        _verified(gemPackages.first, transactionId: _transactionId(1)),
      );
      final result = await resultFuture;
      expect(result.status, GemPurchaseStatus.successful);
      expect(result.balance, 500);
      expect(fixture.wallet.balance, 500);
      expect(fixture.billing.completed, 1);
      expect(
        updates.map((event) => event.status),
        containsAll([
          GemPurchaseStatus.initiated,
          GemPurchaseStatus.verifying,
          GemPurchaseStatus.successful,
        ]),
      );
      await fixture.dispose();
    },
  );

  test(
    'verification failure never credits or completes the Play purchase',
    () async {
      final fixture = _Fixture()..verifier.error = StateError('private detail');
      final resultFuture = fixture.service.purchase(gemPackages.first);
      await Future<void>.delayed(Duration.zero);
      fixture.billing.emit(_purchase());
      final result = await resultFuture;
      expect(result.status, GemPurchaseStatus.verificationFailed);
      expect(fixture.wallet.balance, 0);
      expect(fixture.billing.completed, 0);
      await fixture.dispose();
    },
  );

  test('UID mismatch rejects launch before Play or backend requests', () async {
    final fixture = _Fixture(isAuthenticated: false);
    final result = await fixture.service.purchase(gemPackages.first);
    expect(result.status, GemPurchaseStatus.unavailable);
    expect(fixture.billing.buyCount, 0);
    expect(fixture.verifier.calls, 0);
    expect(fixture.wallet.balance, 0);
    await fixture.dispose();
  });

  test(
    'verification can retry the same uncompleted transaction safely',
    () async {
      final fixture = _Fixture()..verifier.error = StateError('temporary');
      final first = fixture.service.purchase(gemPackages.first);
      await Future<void>.delayed(Duration.zero);
      fixture.billing.emit(_purchase());
      expect((await first).status, GemPurchaseStatus.verificationFailed);
      expect(fixture.wallet.balance, 0);
      expect(fixture.billing.completed, 0);

      fixture.verifier.error = null;
      fixture.verifier.nextResponse = _verified(
        gemPackages.first,
        transactionId: _transactionId(9),
      );
      final retry = await fixture.service.purchase(gemPackages.first);
      expect(retry.status, GemPurchaseStatus.successful);
      expect(fixture.billing.buyCount, 1);
      expect(fixture.billing.completed, 1);
      expect(fixture.wallet.balance, 500);
      await fixture.dispose();
    },
  );

  test('pending and canceled events do not verify or credit', () async {
    final pending = _Fixture();
    final pendingFuture = pending.service.purchase(gemPackages.first);
    await Future<void>.delayed(Duration.zero);
    pending.billing.emit(_purchase(status: GemBillingStatus.pending));
    expect((await pendingFuture).status, GemPurchaseStatus.pending);
    expect(
      (await pending.service.purchase(gemPackages[1])).status,
      GemPurchaseStatus.pending,
    );
    expect(pending.billing.buyCount, 1);
    expect(pending.verifier.calls, 0);
    expect(pending.wallet.balance, 0);
    await pending.dispose();

    final canceled = _Fixture();
    final canceledFuture = canceled.service.purchase(gemPackages.first);
    await Future<void>.delayed(Duration.zero);
    canceled.billing.emit(_purchase(status: GemBillingStatus.canceled));
    expect((await canceledFuture).status, GemPurchaseStatus.canceled);
    expect(canceled.verifier.calls, 0);
    expect(canceled.wallet.balance, 0);
    await canceled.dispose();
  });

  test(
    'a later purchased update fulfills a previously pending order',
    () async {
      final fixture = _Fixture();
      final resultFuture = fixture.service.purchase(gemPackages.first);
      await Future<void>.delayed(Duration.zero);
      fixture.billing.emit(_purchase(status: GemBillingStatus.pending));
      expect((await resultFuture).status, GemPurchaseStatus.pending);
      expect(fixture.wallet.balance, 0);

      fixture.verifier.nextResponse = _verified(
        gemPackages.first,
        transactionId: _transactionId(8),
      );
      fixture.billing.emit(_purchase());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(fixture.wallet.balance, 500);
      expect(fixture.billing.completed, 1);
      await fixture.dispose();
    },
  );

  test(
    'duplicate purchase events are verified idempotently and credited once',
    () async {
      final fixture = _Fixture();
      final resultFuture = fixture.service.purchase(gemPackages.first);
      await Future<void>.delayed(Duration.zero);
      final purchase = _purchase();
      fixture.billing.emit(purchase);
      await fixture.verifier.called.future;
      fixture.verifier.response.complete(
        _verified(gemPackages.first, transactionId: _transactionId(2)),
      );
      expect((await resultFuture).status, GemPurchaseStatus.successful);
      await Future<void>.delayed(Duration.zero);

      fixture.verifier.nextResponse = _verified(
        gemPackages.first,
        transactionId: _transactionId(2),
      );
      fixture.billing.emit(purchase);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(fixture.verifier.calls, 2);
      expect(fixture.wallet.balance, 500);
      expect(fixture.billing.completed, 2);
      await fixture.dispose();
    },
  );

  test('unknown products and mismatched server grants never credit', () async {
    final unknown = _Fixture();
    final unknownFuture = unknown.service.purchase(gemPackages.first);
    await Future<void>.delayed(Duration.zero);
    unknown.billing.emit(_purchase(productId: 'gems.unknown'));
    expect((await unknownFuture).status, GemPurchaseStatus.verificationFailed);
    expect(unknown.verifier.calls, 0);
    expect(unknown.wallet.balance, 0);
    await unknown.dispose();

    final mismatch = _Fixture()
      ..verifier.nextResponse = const GemPurchaseVerification(
        state: 'fulfilled',
        transactionId: 'bad',
        grantedGems: 999999,
      );
    final mismatchFuture = mismatch.service.purchase(gemPackages.first);
    await Future<void>.delayed(Duration.zero);
    mismatch.billing.emit(_purchase());
    expect((await mismatchFuture).status, GemPurchaseStatus.verificationFailed);
    expect(mismatch.wallet.balance, 0);
    expect(mismatch.billing.completed, 0);
    await mismatch.dispose();
  });

  test('service rejects overlapping purchase requests', () async {
    final fixture = _Fixture();
    final first = fixture.service.purchase(gemPackages.first);
    await Future<void>.delayed(Duration.zero);
    final second = await fixture.service.purchase(gemPackages[1]);
    expect(second.status, GemPurchaseStatus.failed);
    expect(fixture.billing.buyCount, 1);
    fixture.billing.emit(_purchase(status: GemBillingStatus.canceled));
    expect((await first).status, GemPurchaseStatus.canceled);
    await fixture.dispose();
  });

  test('wallet transaction ledger persists duplicate protection', () async {
    final wallet = GemWallet(playerId: 'player-a');
    expect(
      await wallet.creditVerifiedPurchaseOnce(
        transactionId: _transactionId(5),
        amount: 1300,
      ),
      isTrue,
    );
    expect(
      await wallet.creditVerifiedPurchaseOnce(
        transactionId: _transactionId(5),
        amount: 1300,
      ),
      isFalse,
    );
    final restored = GemWallet(playerId: 'player-a');
    await restored.load();
    expect(restored.balance, 1300);
    expect(restored.hasVerifiedPurchaseTransaction(_transactionId(5)), isTrue);
    expect(
      await restored.creditVerifiedPurchaseOnce(
        transactionId: _transactionId(5),
        amount: 1300,
      ),
      isFalse,
    );
  });
}

class _Fixture {
  _Fixture({bool isAuthenticated = true}) {
    wallet = GemWallet(playerId: 'player-a');
    service = GooglePlayGemPurchaseService(
      uid: 'player-a',
      wallet: wallet,
      billing: billing,
      verifier: verifier,
      isAuthenticatedForUid: () => isAuthenticated,
    );
  }

  late final GemWallet wallet;
  final _FakeBilling billing = _FakeBilling();
  final _FakeVerifier verifier = _FakeVerifier();
  late final GooglePlayGemPurchaseService service;

  Future<void> dispose() async {
    await service.dispose();
    await billing.dispose();
  }
}

class _FakeBilling implements GemBillingGateway {
  final StreamController<List<GemBillingPurchase>> _updates =
      StreamController<List<GemBillingPurchase>>.broadcast();
  int buyCount = 0;
  int completed = 0;
  String? lastObfuscatedAccountId;

  @override
  Stream<List<GemBillingPurchase>> get purchaseUpdates => _updates.stream;

  @override
  Future<GemBillingProductQuery> queryProducts(Set<String> productIds) async =>
      GemBillingProductQuery(
        available: true,
        products: {
          for (final id in productIds)
            id: GemBillingProduct(id: id, price: r'$1'),
        },
      );

  @override
  Future<bool> buyConsumable({
    required String productId,
    required String obfuscatedAccountId,
  }) async {
    buyCount++;
    lastObfuscatedAccountId = obfuscatedAccountId;
    return true;
  }

  @override
  Future<void> complete(GemBillingPurchase purchase) async {
    completed++;
  }

  @override
  Future<void> restore({required String obfuscatedAccountId}) async {}

  void emit(GemBillingPurchase purchase) => _updates.add([purchase]);

  @override
  Future<void> dispose() => _updates.close();
}

class _FakeVerifier implements GemPurchaseVerifier {
  final Completer<void> called = Completer<void>();
  final Completer<GemPurchaseVerification> response =
      Completer<GemPurchaseVerification>();
  int calls = 0;
  Object? error;
  GemPurchaseVerification? nextResponse;

  @override
  Future<GemPurchaseVerification> verify({
    required String productId,
    required String purchaseToken,
  }) async {
    calls++;
    if (!called.isCompleted) called.complete();
    if (error case final Object failure) throw failure;
    if (nextResponse case final GemPurchaseVerification result) {
      return result;
    }
    return response.future;
  }
}

GemBillingPurchase _purchase({
  String productId = 'gems.small',
  GemBillingStatus status = GemBillingStatus.purchased,
}) => GemBillingPurchase(
  productId: productId,
  status: status,
  purchaseToken: 'private-play-token',
  purchaseId: 'purchase-id',
  pendingCompletion:
      status == GemBillingStatus.purchased ||
      status == GemBillingStatus.restored,
);

GemPurchaseVerification _verified(
  GemPackage package, {
  required String transactionId,
}) => GemPurchaseVerification(
  state: 'fulfilled',
  transactionId: transactionId,
  grantedGems: package.totalGems,
);

String _transactionId(int value) => value.toRadixString(16).padLeft(64, '0');
