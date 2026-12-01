import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/server_gem_wallet_repository.dart';

void main() {
  group('ServerGemWalletSnapshot', () {
    test('parses initialized server wallet balances and ownership', () {
      final snapshot = ServerGemWalletSnapshot.fromMap({
        'initialized': true,
        'migrationState': 'complete',
        'legacyMigrationRequired': false,
        'earnedBalance': 250,
        'paidBalance': 1300,
        'ownedItemIds': ['ship.emerald', 'orbit.aurora'],
      });
      expect(snapshot.initialized, isTrue);
      expect(snapshot.earnedBalance, 250);
      expect(snapshot.paidBalance, 1300);
      expect(snapshot.totalBalance, 1550);
      expect(snapshot.ownedItemIds, contains('ship.emerald'));
    });

    test('pending wallet returns zero server balances and requires legacy review', () {
      final snapshot = ServerGemWalletSnapshot.fromMap({
        'initialized': false,
        'migrationState': 'pending',
        'legacyMigrationRequired': true,
        'earnedBalance': 0,
        'paidBalance': 0,
        'ownedItemIds': [],
      });
      expect(snapshot.initialized, isFalse);
      expect(snapshot.legacyMigrationRequired, isTrue);
      expect(snapshot.totalBalance, 0);
      expect(snapshot.migrationState, ServerGemWalletMigrationState.pending);
    });

    test('rejects malformed or negative balances', () {
      expect(
        () => ServerGemWalletSnapshot.fromMap({
          'initialized': false,
          'migrationState': 'pending',
          'legacyMigrationRequired': true,
          'earnedBalance': -1,
          'paidBalance': 0,
          'ownedItemIds': [],
        }),
        throwsFormatException,
      );
    });

    test('rejects nonzero balances when server wallet is not initialized', () {
      expect(
        () => ServerGemWalletSnapshot.fromMap({
          'initialized': false,
          'migrationState': 'pending',
          'legacyMigrationRequired': true,
          'earnedBalance': 1,
          'paidBalance': 0,
          'ownedItemIds': [],
        }),
        throwsFormatException,
      );
    });

    test('rejects inconsistent initialized wallet state', () {
      expect(
        () => ServerGemWalletSnapshot.fromMap({
          'initialized': true,
          'migrationState': 'pending',
          'legacyMigrationRequired': false,
          'earnedBalance': 100,
          'paidBalance': 0,
          'ownedItemIds': [],
        }),
        throwsFormatException,
      );
    });
  });

  group('ServerGemWalletRepository', () {
    test('fetches snapshot only for authenticated matching UID', () async {
      final gateway = _FakeGateway({
        'initialized': true,
        'migrationState': 'complete',
        'legacyMigrationRequired': false,
        'earnedBalance': 20,
        'paidBalance': 40,
        'ownedItemIds': ['trail.classic'],
      });
      final repository = ServerGemWalletRepository(
        uid: 'player-a',
        gateway: gateway,
        isAuthenticatedForUid: () => true,
      );

      final snapshot = await repository.load();

      expect(gateway.calls, 1);
      expect(snapshot.totalBalance, 60);
      expect(snapshot.ownedItemIds, contains('trail.classic'));
    });

    test('rejects unauthenticated request before calling gateway', () async {
      final gateway = _FakeGateway({});
      final repository = ServerGemWalletRepository(
        uid: 'player-a',
        gateway: gateway,
        isAuthenticatedForUid: () => false,
      );

      await expectLater(repository.load(), throwsStateError);
      expect(gateway.calls, 0);
    });

    test('rejects identity change during fetch', () async {
      var authenticated = true;
      final gateway = _FakeGateway(
        {
          'initialized': false,
          'migrationState': 'pending',
          'legacyMigrationRequired': true,
          'earnedBalance': 0,
          'paidBalance': 0,
          'ownedItemIds': [],
        },
        afterFetch: () => authenticated = false,
      );
      final repository = ServerGemWalletRepository(
        uid: 'player-a',
        gateway: gateway,
        isAuthenticatedForUid: () => authenticated,
      );

      await expectLater(repository.load(), throwsStateError);
    });
  });
}

class _FakeGateway implements GemWalletStatusGateway {
  _FakeGateway(this.response, {this.afterFetch});
  final Map<String, dynamic> response;
  final void Function()? afterFetch;
  int calls = 0;

  @override
  Future<Map<String, dynamic>> fetchStatus() async {
    calls++;
    afterFetch?.call();
    return response;
  }
}
