import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/cloud_inventory_sync_service.dart';
import 'package:orbit_dash/data/player/player_sync_write.dart';
import 'package:orbit_dash/player_sync_contracts.dart';

void main() {
  group('CloudInventorySyncService', () {
    test('passes the session UID to the authentication guard', () async {
      String? checkedUid;
      final repository = _FakeDataSource();
      final service = CloudInventorySyncService(
        repository: repository,
        uid: 'player-a',
        isAuthenticatedForUid: (uid) {
          checkedUid = uid;
          return false;
        },
        enabled: true,
      );

      final result = await service.sync(
        localInventory: PlayerSyncInventory.defaults(),
        canBootstrapCloud: true,
      );

      expect(checkedUid, 'player-a');
      expect(result.status, CloudInventorySyncStatus.identityChanged);
      expect(repository.loadCalls, 0);
    });

    test('disabled mode performs no cloud calls', () async {
      final dataSource = _FakeDataSource();
      final service = _service(dataSource, enabled: false);

      final result = await service.sync(
        localInventory: PlayerSyncInventory.defaults(),
        canBootstrapCloud: true,
      );

      expect(result.status, CloudInventorySyncStatus.disabled);
      expect(dataSource.loadCalls, 0);
      expect(dataSource.saveCalls, 0);
    });

    test(
      'uploads local snapshot only when bootstrap is explicitly allowed',
      () async {
        final local = _inventory(owned: {'ship.emerald'});
        final dataSource = _FakeDataSource();
        final result = await _service(dataSource)
            .sync(localInventory: local, canBootstrapCloud: true);

        expect(result.status, CloudInventorySyncStatus.synchronized);
        expect(result.didWrite, isTrue);
        expect(dataSource.saved!.ownedItemIds, contains('ship.emerald'));
        expect(dataSource.saved!.equipped.ship, 'ship.defaultSkin');
      },
    );

    test(
      'does not bootstrap cloud from defaults when local data is unsafe',
      () async {
        final dataSource = _FakeDataSource();
        final result = await _service(dataSource).sync(
          localInventory: PlayerSyncInventory.defaults(),
          canBootstrapCloud: false,
        );

        expect(
          result.status,
          CloudInventorySyncStatus.cloudMissingUnsafeToBootstrap,
        );
        expect(dataSource.saveCalls, 0);
      },
    );

    test('unions cloud IDs but never changes local equipped choices', () async {
      final local = _inventory(owned: {'ship.emerald'}, ship: 'ship.emerald');
      final cloud = _inventory(owned: {'orbit.aurora'}, orbit: 'orbit.aurora');
      final dataSource = _FakeDataSource(
        cloud: PlayerSyncCloudSnapshot(revision: 4, value: cloud),
      );

      final result = await _service(dataSource)
          .sync(localInventory: local, canBootstrapCloud: false);

      expect(result.status, CloudInventorySyncStatus.synchronized);
      expect(
        dataSource.saved!.ownedItemIds,
        containsAll(['ship.emerald', 'orbit.aurora']),
      );
      expect(dataSource.saved!.equipped.ship, 'ship.emerald');
      expect(dataSource.saved!.equipped.orbit, 'orbit.defaultOrbit');
      // The sync service does not mutate or return an applied local inventory.
      expect(local.ownedItemIds, contains('ship.emerald'));
      expect(local.ownedItemIds, isNot(contains('orbit.aurora')));
    });

    test(
      'returns noChanges and avoids writes for equal cloud snapshot',
      () async {
        final local = PlayerSyncInventory.defaults();
        final dataSource = _FakeDataSource(
          cloud: PlayerSyncCloudSnapshot(revision: 2, value: local),
        );

        final result = await _service(dataSource)
            .sync(localInventory: local, canBootstrapCloud: false);

        expect(result.status, CloudInventorySyncStatus.noChanges);
        expect(result.revision, 2);
        expect(dataSource.saveCalls, 0);
      },
    );

    test('rejects identity mismatch before reading', () async {
      final dataSource = _FakeDataSource();
      final result = await _service(dataSource, auth: () => false).sync(
        localInventory: PlayerSyncInventory.defaults(),
        canBootstrapCloud: true,
      );

      expect(result.status, CloudInventorySyncStatus.identityChanged);
      expect(dataSource.loadCalls, 0);
    });

    test('stops when UID changes after cloud read', () async {
      var authenticated = true;
      final dataSource = _FakeDataSource(
        afterLoad: () => authenticated = false,
      );
      final result = await _service(dataSource, auth: () => authenticated).sync(
        localInventory: PlayerSyncInventory.defaults(),
        canBootstrapCloud: true,
      );

      expect(result.status, CloudInventorySyncStatus.identityChanged);
      expect(dataSource.saveCalls, 0);
    });

    test('reports identity change after a completed cloud write', () async {
      var authenticated = true;
      final dataSource = _FakeDataSource(
        afterSave: () => authenticated = false,
      );
      final result = await _service(dataSource, auth: () => authenticated).sync(
        localInventory: PlayerSyncInventory.defaults(),
        canBootstrapCloud: true,
      );

      expect(result.status, CloudInventorySyncStatus.identityChanged);
      expect(result.didWrite, isTrue);
      expect(dataSource.saveCalls, 1);
    });

    test(
      'retries a stale revision once with refreshed cloud snapshot',
      () async {
        final local = _inventory(owned: {'ship.emerald'});
        final dataSource = _FakeDataSource(
          cloudSnapshots: [
            const PlayerSyncCloudSnapshot(revision: 1, value: null),
            PlayerSyncCloudSnapshot(
              revision: 2,
              value: _inventory(owned: {'orbit.aurora'}),
            ),
          ],
          staleWrites: 1,
        );

        final result = await _service(dataSource)
            .sync(localInventory: local, canBootstrapCloud: true);

        expect(result.status, CloudInventorySyncStatus.synchronized);
        expect(dataSource.loadCalls, 2);
        expect(dataSource.saveCalls, 2);
        expect(
          dataSource.saved!.ownedItemIds,
          containsAll(['ship.emerald', 'orbit.aurora']),
        );
      },
    );

    test('bounds stale revision retries and returns staleRevision', () async {
      final dataSource = _FakeDataSource(staleWrites: 5);
      final result = await _service(dataSource).sync(
        localInventory: PlayerSyncInventory.defaults(),
        canBootstrapCloud: true,
      );

      expect(result.status, CloudInventorySyncStatus.staleRevision);
      expect(dataSource.loadCalls, 2);
      expect(dataSource.saveCalls, 2);
    });

    test('invalid stored cloud data blocks sync without overwriting', () async {
      final dataSource = _FakeDataSource(
        loadError: const PlayerSyncWriteException(
          PlayerSyncWriteFailure.invalidStoredData,
        ),
      );
      final result = await _service(dataSource).sync(
        localInventory: PlayerSyncInventory.defaults(),
        canBootstrapCloud: true,
      );

      expect(result.status, CloudInventorySyncStatus.invalidCloudData);
      expect(dataSource.saveCalls, 0);
    });

    test('other cloud failures are nonfatal result values', () async {
      final dataSource = _FakeDataSource(loadError: Exception('offline'));
      final result = await _service(dataSource).sync(
        localInventory: PlayerSyncInventory.defaults(),
        canBootstrapCloud: true,
      );

      expect(result.status, CloudInventorySyncStatus.failed);
      expect(dataSource.saveCalls, 0);
    });
  });
}

CloudInventorySyncService _service(
  _FakeDataSource dataSource, {
  bool enabled = true,
  bool Function()? auth,
}) => CloudInventorySyncService(
  repository: dataSource,
  uid: 'player-a',
  isAuthenticatedForUid: (_) => auth?.call() ?? true,
  enabled: enabled,
);

PlayerSyncInventory _inventory({
  Set<String> owned = const {},
  String ship = 'ship.defaultSkin',
  String orbit = 'orbit.defaultOrbit',
}) => PlayerSyncInventory(
  ownedItemIds: {...PlayerSyncInventory.defaultItemIds, ...owned},
  equipped: PlayerSyncEquippedCosmetics(
    ship: ship,
    orbit: orbit,
    core: 'core.defaultCore',
    trail: 'trail.classic',
  ),
);

class _FakeDataSource implements PlayerSyncRepository {
  _FakeDataSource({
    this.cloud,
    this.cloudSnapshots,
    this.staleWrites = 0,
    this.loadError,
    this.afterLoad,
    this.afterSave,
  });

  final PlayerSyncCloudSnapshot<PlayerSyncInventory>? cloud;
  final List<PlayerSyncCloudSnapshot<PlayerSyncInventory>>? cloudSnapshots;
  int staleWrites;
  final Object? loadError;
  final void Function()? afterLoad;
  final void Function()? afterSave;
  int loadCalls = 0;
  int saveCalls = 0;
  PlayerSyncInventory? saved;

  @override
  Future<PlayerSyncCloudSnapshot<PlayerSyncProgress>>
  loadSyncProgress() async =>
      const PlayerSyncCloudSnapshot(revision: 0, value: null);

  @override
  Future<PlayerSyncCloudSnapshot<PlayerSyncInventory>>
  loadSyncInventory() async {
    loadCalls++;
    afterLoad?.call();
    if (loadError != null) throw loadError!;
    if (cloudSnapshots != null) {
      final index = loadCalls - 1;
      return cloudSnapshots![index.clamp(0, cloudSnapshots!.length - 1)];
    }
    return cloud ?? const PlayerSyncCloudSnapshot(revision: 0, value: null);
  }

  @override
  Future<PlayerSyncWriteResult> saveSyncInventory({
    required PlayerSyncInventory inventory,
    required int expectedRevision,
  }) async {
    saveCalls++;
    if (staleWrites > 0) {
      staleWrites--;
      throw const PlayerSyncWriteException(
        PlayerSyncWriteFailure.staleRevision,
      );
    }
    saved = inventory;
    afterSave?.call();
    return PlayerSyncWriteResult(
      revision: expectedRevision + 1,
      didWrite: true,
    );
  }

  @override
  Future<PlayerSyncWriteResult> saveSyncProgress({
    required PlayerSyncProgress progress,
    required int expectedRevision,
  }) async =>
      PlayerSyncWriteResult(revision: expectedRevision + 1, didWrite: true);
}
