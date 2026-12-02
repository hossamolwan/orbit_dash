import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/account_scoped_preferences.dart';
import 'package:orbit_dash/cosmetics_ownership_store.dart';
import 'package:orbit_dash/gem_wallet.dart';
import 'package:orbit_dash/local_data_preflight.dart';
import 'package:orbit_dash/player_identity.dart';
import 'package:orbit_dash/player_statistics.dart';
import 'package:orbit_dash/player_sync_backup.dart';
import 'package:orbit_dash/player_sync_contracts.dart';
import 'package:orbit_dash/player_sync_local_appliers.dart';
import 'package:orbit_dash/player_sync_recovery_storage.dart';
import 'package:orbit_dash/player_sync_session.dart';
import 'package:orbit_dash/skins.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Progress application is monotonic across statistics and duplicate best key', () async {
    const uid = 'progress-apply-user';
    SharedPreferences.setMockInitialValues({
      AccountScopedPreferences.keyFor(
        uid,
        PlayerStatisticsStore.runsStartedKey,
      ): 9,
      AccountScopedPreferences.keyFor(uid, PlayerStatisticsStore.lossesKey): 4,
      AccountScopedPreferences.keyFor(
        uid,
        PlayerStatisticsStore.shieldAbsorptionsKey,
      ): 5,
      AccountScopedPreferences.keyFor(uid, PlayerStatisticsStore.bestRunKey):
          120,
      AccountScopedPreferences.keyFor(uid, PlayerStatisticsStore.maxOrbitKey):
          5,
      AccountScopedPreferences.keyFor(uid, SurvivalKeys.best): 130,
    });
    final preferences = await SharedPreferences.getInstance();
    final statistics = PlayerStatisticsStore(playerId: uid);
    await statistics.load();
    final applier = PlayerSyncProgressLocalApplier(
      session: _session(uid),
      statistics: statistics,
    );

    await applier.apply(
      PlayerSyncProgress(
        highScore: 80,
        runsStarted: 3,
        losses: 1,
        shieldAbsorptions: 2,
        maxOrbit: 3,
      ),
    );

    expect(statistics.runsStarted, 9);
    expect(statistics.losses, 4);
    expect(statistics.shieldAbsorptions, 5);
    expect(statistics.bestRun, 120);
    expect(statistics.maxOrbit, 5);
    expect(
      preferences.getInt(
        AccountScopedPreferences.keyFor(uid, SurvivalKeys.best),
      ),
      130,
    );
  });

  test(
    'Progress application updates both best-score representations',
    () async {
      const uid = 'progress-cloud-only';
      final statistics = PlayerStatisticsStore(playerId: uid);
      await statistics.load();
      final applier = PlayerSyncProgressLocalApplier(
        session: _session(uid),
        statistics: statistics,
      );

      await applier.apply(
        PlayerSyncProgress(
          highScore: 77,
          runsStarted: 6,
          losses: 2,
          shieldAbsorptions: 1,
          maxOrbit: 4,
        ),
      );

      final preferences = await SharedPreferences.getInstance();
      expect(statistics.bestRun, 77);
      expect(statistics.runsStarted, 6);
      expect(
        preferences.getInt(
          AccountScopedPreferences.keyFor(uid, SurvivalKeys.best),
        ),
        77,
      );
    },
  );

  test(
    'Inventory application persists ownership before all equipped slots',
    () async {
      const uid = 'inventory-apply-user';
      final preferences = await SharedPreferences.getInstance();
      final walletKey = AccountScopedPreferences.keyFor(
        uid,
        GemWallet.stateKey,
      );
      final wallet = GemWallet(playerId: uid);
      await wallet.load();
      await wallet.creditPickupOnce('seed-gems', 500);
      await wallet.purchase(itemId: 'ship.phantom', price: 100);
      final walletBefore = preferences.get(walletKey);

      final ownership = CosmeticsOwnershipStore(playerId: uid);
      await ownership.load(legacyWallet: wallet);
      final ship = SkinStore(playerId: uid);
      final appearance = AppearanceStore(playerId: uid);
      await ship.load(ownedItemIds: ownership.ownedItemIds);
      await appearance.load(ownedItemIds: ownership.ownedItemIds);

      final owned = {
        ...PlayerSyncInventory.defaultItemIds,
        'ship.emerald',
        'ship.phantom',
        'orbit.aurora',
        'core.crimson',
        'trail.aurora',
      };
      final snapshot = PlayerSyncInventory(
        ownedItemIds: owned,
        equipped: const PlayerSyncEquippedCosmetics(
          ship: 'ship.emerald',
          orbit: 'orbit.aurora',
          core: 'core.crimson',
          trail: 'trail.aurora',
        ),
      );
      final applier = PlayerSyncInventoryLocalApplier(
        session: _session(uid),
        ownershipStore: ownership,
        shipStore: ship,
        appearanceStore: appearance,
      );

      await applier.apply(snapshot);

      expect(ownership.ownedItemIds, containsAll(owned));
      expect(ownership.owns('ship.phantom'), isTrue);
      expect(ship.selectedSkin, ShipSkinId.emerald);
      expect(appearance.selectedOrbit, OrbitSkinId.aurora);
      expect(appearance.selectedCore, CoreSkinId.crimson);
      expect(appearance.selectedTrail, TrailSkinId.aurora);
      expect(preferences.get(walletKey), walletBefore);
      expect(wallet.balance, 400);
      expect(wallet.owns('ship.phantom'), isTrue);
    },
  );

  test('Inventory backup gate requires a verified, unique backup', () async {
    const uid = 'inventory-backup-gate';
    final identity = PlayerIdentitySnapshot(
      status: PlayerIdentityStatus.authenticated,
      identity: PlayerIdentity(id: uid),
    );
    final ownership = CosmeticsOwnershipStore(playerId: uid);
    final ship = SkinStore(playerId: uid);
    final appearance = AppearanceStore(playerId: uid);
    await ownership.load();
    await ship.load(ownedItemIds: ownership.ownedItemIds);
    await appearance.load(ownedItemIds: ownership.ownedItemIds);
    final recoveryStore = SharedPreferencesPlayerSyncRecoveryStore(
      identity: identity,
      domain: RecoveryDomain.inventory,
    );
    final creator = PlayerSyncBackupCreator(
      identity: identity,
      recoveryStore: recoveryStore,
    );
    final gate = PlayerSyncInventoryBackupGate(
      session: _session(uid),
      creator: creator,
      recordId: RecoveryRecordId('inventory-gate-record'),
      ownershipStore: ownership,
      shipStore: ship,
      appearanceStore: appearance,
    );

    expect(
      await gate.createAndVerifyBackup(PlayerSyncInventory.defaults()),
      isTrue,
    );
    expect(
      await gate.createAndVerifyBackup(PlayerSyncInventory.defaults()),
      isFalse,
    );
  });

  test('Inventory applier rejects stores from another UID', () async {
    final ownership = CosmeticsOwnershipStore(playerId: 'player-a');
    final ship = SkinStore(playerId: 'player-a');
    final appearance = AppearanceStore(playerId: 'player-b');

    expect(
      () => PlayerSyncInventoryLocalApplier(
        session: _session('player-a'),
        ownershipStore: ownership,
        shipStore: ship,
        appearanceStore: appearance,
      ),
      throwsArgumentError,
    );
  });

  test('Progress applier stops when the session identity changes', () async {
    const uid = 'identity-bound-user';
    final identity = _MutableIdentityService(uid);
    final statistics = PlayerStatisticsStore(playerId: uid);
    await statistics.load();
    final applier = PlayerSyncProgressLocalApplier(
      session: PlayerSyncSession(
        uid: uid,
        identityService: identity,
        isCurrent: () => true,
      ),
      statistics: statistics,
    );
    identity.changeTo('different-user');

    await expectLater(
      applier.apply(PlayerSyncProgress.defaults()),
      throwsStateError,
    );
  });
}

PlayerSyncSession _session(String uid) => PlayerSyncSession(
  uid: uid,
  identityService: _MutableIdentityService(uid),
  isCurrent: () => true,
);

final class _MutableIdentityService implements PlayerIdentityService {
  _MutableIdentityService(String uid)
    : _state = PlayerIdentitySnapshot(
        status: PlayerIdentityStatus.authenticated,
        identity: PlayerIdentity(id: uid),
      );

  PlayerIdentitySnapshot _state;

  void changeTo(String uid) {
    _state = PlayerIdentitySnapshot(
      status: PlayerIdentityStatus.authenticated,
      identity: PlayerIdentity(id: uid),
    );
  }

  @override
  PlayerIdentitySnapshot get state => _state;
  @override
  Stream<PlayerIdentitySnapshot> get states => Stream.value(_state);
  @override
  Future<void> initialize() async {}
  @override
  Future<PlayerIdentity> signInWithGoogle() async => _state.identity!;
  @override
  Future<String?> getIdToken({bool forceRefresh = false}) async => null;
}
