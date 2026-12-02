import 'package:shared_preferences/shared_preferences.dart';

import 'account_scoped_preferences.dart';
import 'cosmetics_ownership_store.dart';
import 'local_data_preflight.dart' show SurvivalKeys;
import 'player_statistics.dart';
import 'player_sync_backup.dart';
import 'player_sync_contracts.dart';
import 'player_sync_local_applier.dart';
import 'player_sync_recovery_storage.dart';
import 'player_sync_session.dart';
import 'skins.dart';

/// Applies the reconciled Progress contract to the account-bound local stores.
final class PlayerSyncProgressLocalApplier
    implements PlayerSyncLocalApplier<PlayerSyncProgress> {
  PlayerSyncProgressLocalApplier({
    required this.session,
    required this.statistics,
    Future<SharedPreferences> Function()? loadPreferences,
  }) : _loadPreferences = loadPreferences ?? SharedPreferences.getInstance {
    if (statistics.playerId != session.uid) {
      throw ArgumentError('Progress store UID does not match sync session.');
    }
  }

  final PlayerSyncSession session;
  final PlayerStatisticsStore statistics;
  final Future<SharedPreferences> Function() _loadPreferences;

  @override
  Future<void> apply(PlayerSyncProgress value) async {
    _requireCurrent();
    await statistics.applySyncProgress(value);
    _requireCurrent();

    final preferences = await _loadPreferences();
    _requireCurrent();
    final key = AccountScopedPreferences(session.uid).key(SurvivalKeys.best);
    final raw = preferences.get(key);
    if (raw != null && (raw is! int || raw < 0)) {
      throw StateError('Stored Survival best score is invalid.');
    }
    final current = raw as int? ?? 0;
    final next = current > value.highScore ? current : value.highScore;
    if (next != current && !await preferences.setInt(key, next)) {
      throw StateError('Survival best score was not persisted.');
    }
    _requireCurrent();
  }

  void _requireCurrent() {
    if (!session.isValid || statistics.playerId != session.uid) {
      throw StateError('Player identity changed during Progress application.');
    }
  }
}

/// Applies ownership first, then the four equipped cosmetic selections.
final class PlayerSyncInventoryLocalApplier
    implements PlayerSyncLocalApplier<PlayerSyncInventory> {
  PlayerSyncInventoryLocalApplier({
    required this.session,
    required this.ownershipStore,
    required this.shipStore,
    required this.appearanceStore,
  }) {
    final stores = [
      ownershipStore.playerId,
      shipStore.playerId,
      appearanceStore.playerId,
    ];
    if (stores.any((uid) => uid != session.uid)) {
      throw ArgumentError('Inventory store UID does not match sync session.');
    }
  }

  final PlayerSyncSession session;
  final CosmeticsOwnershipStore ownershipStore;
  final SkinStore shipStore;
  final AppearanceStore appearanceStore;

  @override
  Future<void> apply(PlayerSyncInventory value) async {
    _requireLoadedAndCurrent();

    await ownershipStore.replaceOwnedItemIds(value.ownedItemIds);
    _requireLoadedAndCurrent();

    final ship = shipSkins.firstWhere(
      (item) => item.itemId == value.equipped.ship,
    );
    if (!await shipStore.select(
      ship.id,
      ownedItemIds: ownershipStore.ownedItemIds,
    )) {
      throw StateError('Could not apply the reconciled ship selection.');
    }
    _requireLoadedAndCurrent();

    final orbit = orbitSkins.firstWhere(
      (item) => item.itemId == value.equipped.orbit,
    );
    if (!await appearanceStore.selectOrbit(
      orbit.id,
      ownedItemIds: ownershipStore.ownedItemIds,
    )) {
      throw StateError('Could not apply the reconciled orbit selection.');
    }
    _requireLoadedAndCurrent();

    final core = coreSkins.firstWhere(
      (item) => item.itemId == value.equipped.core,
    );
    if (!await appearanceStore.selectCore(
      core.id,
      ownedItemIds: ownershipStore.ownedItemIds,
    )) {
      throw StateError('Could not apply the reconciled core selection.');
    }
    _requireLoadedAndCurrent();

    final trail = trailSkins.firstWhere(
      (item) => item.itemId == value.equipped.trail,
    );
    if (!await appearanceStore.selectTrail(
      trail.id,
      ownedItemIds: ownershipStore.ownedItemIds,
    )) {
      throw StateError('Could not apply the reconciled trail selection.');
    }
    _requireLoadedAndCurrent();
  }

  void _requireLoadedAndCurrent() {
    if (!session.isValid ||
        !ownershipStore.isLoaded ||
        !shipStore.isLoaded ||
        !appearanceStore.isLoaded ||
        ownershipStore.playerId != session.uid ||
        shipStore.playerId != session.uid ||
        appearanceStore.playerId != session.uid) {
      throw StateError('Player identity or Inventory store state changed.');
    }
  }
}

/// Backup gate for Progress. The runner invokes this before applying cloud data.
final class PlayerSyncProgressBackupGate
    implements PlayerSyncBackupGate<PlayerSyncProgress> {
  const PlayerSyncProgressBackupGate({
    required this.session,
    required this.creator,
    required this.recordId,
    required this.statistics,
  });

  final PlayerSyncSession session;
  final PlayerSyncBackupCreator creator;
  final RecoveryRecordId recordId;
  final PlayerStatisticsStore statistics;

  @override
  Future<bool> createAndVerifyBackup(PlayerSyncProgress localSnapshot) async {
    if (!session.isValid ||
        creator.uid != session.uid ||
        statistics.playerId != session.uid) {
      return false;
    }
    final result = await creator.createProgress(
      recordId: recordId,
      statistics: statistics,
    );
    return session.isValid && result.isVerified;
  }
}

/// Backup gate for Inventory. Currency and purchase data are not modified.
final class PlayerSyncInventoryBackupGate
    implements PlayerSyncBackupGate<PlayerSyncInventory> {
  const PlayerSyncInventoryBackupGate({
    required this.session,
    required this.creator,
    required this.recordId,
    required this.ownershipStore,
    required this.shipStore,
    required this.appearanceStore,
  });

  final PlayerSyncSession session;
  final PlayerSyncBackupCreator creator;
  final RecoveryRecordId recordId;
  final CosmeticsOwnershipStore ownershipStore;
  final SkinStore shipStore;
  final AppearanceStore appearanceStore;

  @override
  Future<bool> createAndVerifyBackup(PlayerSyncInventory localSnapshot) async {
    if (!session.isValid ||
        creator.uid != session.uid ||
        ownershipStore.playerId != session.uid ||
        shipStore.playerId != session.uid ||
        appearanceStore.playerId != session.uid) {
      return false;
    }
    final result = await creator.createInventory(
      recordId: recordId,
      ownershipStore: ownershipStore,
      shipStore: shipStore,
      appearanceStore: appearanceStore,
    );
    return session.isValid && result.isVerified;
  }
}
