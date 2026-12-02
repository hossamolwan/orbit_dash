import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/account_scoped_preferences.dart';
import 'package:orbit_dash/cosmetics_ownership_store.dart';
import 'package:orbit_dash/gem_wallet.dart';
import 'package:orbit_dash/player_sync_contracts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'imports legacy cosmetic purchases idempotently without wallet changes',
    () async {
      const uid = 'ownership-migration-user';
      SharedPreferences.setMockInitialValues({
        AccountScopedPreferences.keyFor(uid, GemWallet.stateKey): jsonEncode({
          'version': 4,
          'balance': 321,
          'dailyRewardLedger': <Object?>[],
          'purchases': <String, int>{
            'ship.emerald': 40,
            'orbit.aurora': 60,
            'legacy.unknown': 10,
          },
          'verifiedPurchaseTransactions': <String>[],
        }),
      });
      final preferences = await SharedPreferences.getInstance();
      final wallet = GemWallet(playerId: uid);
      await wallet.load();
      final walletBefore = preferences.get(
        AccountScopedPreferences.keyFor(uid, GemWallet.stateKey),
      );

      final ownership = CosmeticsOwnershipStore(playerId: uid);
      await ownership.load(legacyWallet: wallet);
      final firstState = preferences.get(
        AccountScopedPreferences.keyFor(uid, CosmeticsOwnershipStore.stateKey),
      );
      await ownership.load(legacyWallet: wallet);
      final secondState = preferences.get(
        AccountScopedPreferences.keyFor(uid, CosmeticsOwnershipStore.stateKey),
      );

      expect(
        ownership.ownedItemIds,
        containsAll([
          ...PlayerSyncInventory.defaultItemIds,
          'ship.emerald',
          'orbit.aurora',
        ]),
      );
      expect(ownership.owns('legacy.unknown'), isFalse);
      expect(secondState, firstState);
      expect(
        preferences.get(
          AccountScopedPreferences.keyFor(uid, GemWallet.stateKey),
        ),
        walletBefore,
      );
      expect(wallet.balance, 321);
      expect(wallet.owns('legacy.unknown'), isTrue);
    },
  );

  test('ownership is isolated between player UIDs', () async {
    const playerA = 'ownership-a';
    const playerB = 'ownership-b';
    final a = CosmeticsOwnershipStore(playerId: playerA);
    final b = CosmeticsOwnershipStore(playerId: playerB);
    await a.load();
    await b.load();
    expect(await a.grantPurchasedItem('ship.emerald'), isTrue);

    final restoredA = CosmeticsOwnershipStore(playerId: playerA);
    final restoredB = CosmeticsOwnershipStore(playerId: playerB);
    await restoredA.load();
    await restoredB.load();

    expect(restoredA.owns('ship.emerald'), isTrue);
    expect(restoredB.owns('ship.emerald'), isFalse);
  });

  test('refuses to migrate purchases from a different player UID', () async {
    final wallet = GemWallet(playerId: 'wallet-owner');
    await wallet.load();
    final ownership = CosmeticsOwnershipStore(playerId: 'different-owner');

    await expectLater(
      ownership.load(legacyWallet: wallet),
      throwsArgumentError,
    );
    expect(ownership.isLoaded, isFalse);
  });

  test('rejects malformed persisted ownership without replacing it', () async {
    const uid = 'ownership-invalid';
    const raw = '{"version":1,"ownedItemIds":["ship.unknown"]}';
    SharedPreferences.setMockInitialValues({
      AccountScopedPreferences.keyFor(uid, CosmeticsOwnershipStore.stateKey):
          raw,
    });
    final preferences = await SharedPreferences.getInstance();
    final store = CosmeticsOwnershipStore(playerId: uid);

    await expectLater(store.load(), throwsStateError);
    expect(
      preferences.get(
        AccountScopedPreferences.keyFor(uid, CosmeticsOwnershipStore.stateKey),
      ),
      raw,
    );
    expect(store.isLoaded, isFalse);
  });

  test('rejects grants outside the cosmetic catalog', () async {
    final store = CosmeticsOwnershipStore();
    await store.load();
    expect(await store.grantPurchasedItem('legacy.unknown'), isFalse);
    expect(store.owns('legacy.unknown'), isFalse);
  });
}
