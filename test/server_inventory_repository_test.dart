import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/player_sync_contracts.dart';
import 'package:orbit_dash/server_inventory_repository.dart';

void main() {
  group('ServerInventoryRepository', () {
    test('loads a valid inventory for the authenticated UID', () async {
      final gateway = _FakeGateway(ServerInventorySnapshot(
        revision: 3,
        inventory: PlayerSyncInventory.defaults(),
      ));
      final repository = ServerInventoryRepository(
        uid: 'player-a',
        gateway: gateway,
        isAuthenticatedForUid: () => true,
      );

      final snapshot = await repository.load();

      expect(gateway.calls, 1);
      expect(snapshot?.revision, 3);
      expect(snapshot?.inventory.ownedItemIds,
          containsAll(PlayerSyncInventory.defaultItemIds));
    });

    test('returns null when no inventory document exists', () async {
      final gateway = _FakeGateway(null);
      final repository = ServerInventoryRepository(
        uid: 'player-a',
        gateway: gateway,
        isAuthenticatedForUid: () => true,
      );

      expect(await repository.load(), isNull);
      expect(gateway.calls, 1);
    });

    test('rejects unauthenticated request before gateway call', () async {
      final gateway = _FakeGateway(null);
      final repository = ServerInventoryRepository(
        uid: 'player-a',
        gateway: gateway,
        isAuthenticatedForUid: () => false,
      );

      await expectLater(repository.load(), throwsStateError);
      expect(gateway.calls, 0);
    });

    test('rejects identity change during fetch', () async {
      var authenticated = true;
      final gateway = _FakeGateway(null, afterFetch: () => authenticated = false);
      final repository = ServerInventoryRepository(
        uid: 'player-a',
        gateway: gateway,
        isAuthenticatedForUid: () => authenticated,
      );

      await expectLater(repository.load(), throwsStateError);
    });
  });
}

class _FakeGateway implements ServerInventoryGateway {
  _FakeGateway(this.snapshot, {this.afterFetch});

  final ServerInventorySnapshot? snapshot;
  final void Function()? afterFetch;
  int calls = 0;

  @override
  Future<ServerInventorySnapshot?> fetchInventory(String uid) async {
    calls++;
    afterFetch?.call();
    return snapshot;
  }
}
