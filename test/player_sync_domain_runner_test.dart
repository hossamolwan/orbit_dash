import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/data/player/player_sync_write.dart';
import 'package:orbit_dash/local_data_preflight.dart';
import 'package:orbit_dash/player_identity.dart';
import 'package:orbit_dash/player_sync_contracts.dart';
import 'package:orbit_dash/player_sync_coordinator.dart';
import 'package:orbit_dash/player_sync_domain_result.dart';
import 'package:orbit_dash/player_sync_domain_runner.dart';
import 'package:orbit_dash/player_sync_reconciliation.dart';
import 'package:orbit_dash/player_sync_session.dart';

void main() {
  group('PlayerSyncDomainRunner', () {
    test('backup failure blocks cloud write and local application', () async {
      final adapter = _FakeAdapter(backupResult: false);
      var writes = 0;
      var applies = 0;
      final runner = _runner(
        local: _localValid(),
        cloud: PlayerSyncCloudSnapshot(
          revision: 3,
          value: PlayerSyncProgress(
            highScore: 10,
            runsStarted: 0,
            losses: 0,
            shieldAbsorptions: 0,
            maxOrbit: 2,
          ),
        ),
        adapter: adapter,
        onSave: (_, _) async {
          writes++;
          return const PlayerSyncWriteResult(revision: 4, didWrite: true);
        },
        onApply: (_) async {
          applies++;
        },
      );

      final result = await runner.run();

      expect(result.status, PlayerSyncDomainStatus.backupFailed);
      expect(adapter.backupCalls, 1);
      expect(writes, 0);
      expect(applies, 0);
    });

    test(
      'cloud-only snapshot is applied locally without local backup',
      () async {
        final cloudValue = PlayerSyncProgress.defaults();
        final adapter = _FakeAdapter();
        var writes = 0;
        var applies = 0;
        final runner = _runner(
          local: _localMissing(),
          cloud: PlayerSyncCloudSnapshot(revision: 8, value: cloudValue),
          adapter: adapter,
          onSave: (_, _) async {
            writes++;
            return const PlayerSyncWriteResult(revision: 9, didWrite: true);
          },
          onApply: (value) async {
            applies++;
            expect(value.toMap(), cloudValue.toMap());
          },
        );

        final result = await runner.run();

        expect(result.status, PlayerSyncDomainStatus.synchronized);
        expect(result.didApplyLocally, isTrue);
        expect(result.didWrite, isFalse);
        expect(adapter.backupCalls, 0);
        expect(writes, 0);
        expect(applies, 1);
      },
    );

    test(
      'identical local and cloud snapshots require no backup or writes',
      () async {
        final value = PlayerSyncProgress.defaults();
        final adapter = _FakeAdapter();
        var writes = 0;
        var applies = 0;
        final runner = _runner(
          local: _localValid(value),
          cloud: PlayerSyncCloudSnapshot(revision: 5, value: value),
          adapter: adapter,
          onSave: (_, _) async {
            writes++;
            return const PlayerSyncWriteResult(revision: 6, didWrite: true);
          },
          onApply: (_) async {
            applies++;
          },
        );

        final result = await runner.run();

        expect(result.status, PlayerSyncDomainStatus.noChanges);
        expect(result.revision, 5);
        expect(adapter.backupCalls, 0);
        expect(writes, 0);
        expect(applies, 0);
      },
    );

    test('stale session prevents any domain operation', () async {
      var reads = 0;
      final identity = _FakeIdentityService();
      final session = PlayerSyncSession(
        uid: 'player-1',
        identityService: identity,
        isCurrent: () => false,
      );
      final runner = PlayerSyncDomainRunner<PlayerSyncProgress>(
        session: session,
        readLocal: () async {
          reads++;
          return _localValid();
        },
        loadCloud: () async =>
            const PlayerSyncCloudSnapshot(revision: 0, value: null),
        saveCloud: ({required value, required expectedRevision}) async =>
            const PlayerSyncWriteResult(revision: 1, didWrite: true),
        reconcile: reconcilePlayerSyncProgress,
        adapter: _FakeAdapter(),
        toMap: (value) => value.toMap(),
      );

      final result = await runner.run();

      expect(result.status, PlayerSyncDomainStatus.identityChanged);
      expect(reads, 0);
    });

    test('identity change during backup prevents cloud write', () async {
      var sessionCurrent = true;
      var writes = 0;
      var applies = 0;
      final identity = _FakeIdentityService();
      final localValue = PlayerSyncProgress(
        highScore: 10,
        runsStarted: 0,
        losses: 0,
        shieldAbsorptions: 0,
        maxOrbit: 2,
      );
      final cloudValue = PlayerSyncProgress(
        highScore: 0,
        runsStarted: 5,
        losses: 0,
        shieldAbsorptions: 0,
        maxOrbit: 2,
      );
      final runner = PlayerSyncDomainRunner<PlayerSyncProgress>(
        session: PlayerSyncSession(
          uid: 'player-1',
          identityService: identity,
          isCurrent: () => sessionCurrent,
        ),
        readLocal: () async => _localValid(localValue),
        loadCloud: () async =>
            PlayerSyncCloudSnapshot(revision: 4, value: cloudValue),
        saveCloud: ({required value, required expectedRevision}) async {
          writes++;
          return const PlayerSyncWriteResult(revision: 5, didWrite: true);
        },
        reconcile: reconcilePlayerSyncProgress,
        adapter: _CallbackAdapter(
          onBackup: () async {
            sessionCurrent = false;
            return true;
          },
          onBackupCalled: () {},
          onApply: (_) async {
            applies++;
          },
        ),
        toMap: (value) => value.toMap(),
      );

      final result = await runner.run();

      expect(result.status, PlayerSyncDomainStatus.identityChanged);
      expect(writes, 0);
      expect(applies, 0);
    });

    test(
      'identity change during cloud read prevents further operations',
      () async {
        var sessionCurrent = true;
        var writes = 0;
        var applies = 0;
        final identity = _FakeIdentityService();
        final runner = PlayerSyncDomainRunner<PlayerSyncProgress>(
          session: PlayerSyncSession(
            uid: 'player-1',
            identityService: identity,
            isCurrent: () => sessionCurrent,
          ),
          readLocal: () async => _localValid(),
          loadCloud: () async {
            sessionCurrent = false;
            return PlayerSyncCloudSnapshot(
              revision: 2,
              value: PlayerSyncProgress.defaults(),
            );
          },
          saveCloud: ({required value, required expectedRevision}) async {
            writes++;
            return const PlayerSyncWriteResult(revision: 3, didWrite: true);
          },
          reconcile: reconcilePlayerSyncProgress,
          adapter: _CallbackAdapter(
            onBackup: () async => true,
            onBackupCalled: () {},
            onApply: (_) async {
              applies++;
            },
          ),
          toMap: (value) => value.toMap(),
        );

        final result = await runner.run();

        expect(result.status, PlayerSyncDomainStatus.identityChanged);
        expect(writes, 0);
        expect(applies, 0);
      },
    );

    test('cloud write failure prevents local application', () async {
      var applies = 0;
      final localValue = PlayerSyncProgress(
        highScore: 10,
        runsStarted: 0,
        losses: 0,
        shieldAbsorptions: 0,
        maxOrbit: 2,
      );
      final cloudValue = PlayerSyncProgress(
        highScore: 0,
        runsStarted: 5,
        losses: 0,
        shieldAbsorptions: 0,
        maxOrbit: 2,
      );
      final runner = _runner(
        local: _localValid(localValue),
        cloud: PlayerSyncCloudSnapshot(revision: 6, value: cloudValue),
        adapter: _FakeAdapter(),
        onSave: (_, _) async => throw StateError('Cloud write failed'),
        onApply: (_) async {
          applies++;
        },
      );

      final result = await runner.run();

      expect(result.status, PlayerSyncDomainStatus.failed);
      expect(result.didWrite, isFalse);
      expect(applies, 0);
    });

    test(
      'local apply failure preserves successful cloud write outcome',
      () async {
        final localValue = PlayerSyncProgress(
          highScore: 10,
          runsStarted: 0,
          losses: 0,
          shieldAbsorptions: 0,
          maxOrbit: 2,
        );
        final cloudValue = PlayerSyncProgress(
          highScore: 0,
          runsStarted: 5,
          losses: 0,
          shieldAbsorptions: 0,
          maxOrbit: 2,
        );
        var writes = 0;
        final runner = _runner(
          local: _localValid(localValue),
          cloud: PlayerSyncCloudSnapshot(revision: 10, value: cloudValue),
          adapter: _FakeAdapter(),
          onSave: (_, _) async {
            writes++;
            return const PlayerSyncWriteResult(revision: 11, didWrite: true);
          },
          onApply: (_) async => throw StateError('Local apply failed'),
        );

        final result = await runner.run();

        expect(result.status, PlayerSyncDomainStatus.failed);
        expect(result.revision, 11);
        expect(result.didWrite, isTrue);
        expect(result.didApplyLocally, isFalse);
        expect(writes, 1);
      },
    );

    test('stale revision prevents local application', () async {
      var applies = 0;
      final localValue = PlayerSyncProgress(
        highScore: 10,
        runsStarted: 0,
        losses: 0,
        shieldAbsorptions: 0,
        maxOrbit: 2,
      );
      final cloudValue = PlayerSyncProgress(
        highScore: 0,
        runsStarted: 5,
        losses: 0,
        shieldAbsorptions: 0,
        maxOrbit: 2,
      );
      final runner = _runner(
        local: _localValid(localValue),
        cloud: PlayerSyncCloudSnapshot(revision: 12, value: cloudValue),
        adapter: _FakeAdapter(),
        onSave: (_, _) async => throw const PlayerSyncWriteException(
          PlayerSyncWriteFailure.staleRevision,
        ),
        onApply: (_) async {
          applies++;
        },
      );

      final result = await runner.run();

      expect(result.status, PlayerSyncDomainStatus.staleRevision);
      expect(result.revision, 12);
      expect(result.didWrite, isFalse);
      expect(result.didApplyLocally, isFalse);
      expect(applies, 0);
    });

    test(
      'coordinator preserves Inventory success when Progress fails',
      () async {
        final identity = _FakeIdentityService();
        final session = PlayerSyncSession(
          uid: 'player-1',
          identityService: identity,
          isCurrent: () => true,
        );
        final progressRunner = PlayerSyncDomainRunner<PlayerSyncProgress>(
          session: session,
          readLocal: () async => throw StateError('Progress local read failed'),
          loadCloud: () async =>
              const PlayerSyncCloudSnapshot(revision: 0, value: null),
          saveCloud: ({required value, required expectedRevision}) async =>
              const PlayerSyncWriteResult(revision: 1, didWrite: true),
          reconcile: reconcilePlayerSyncProgress,
          adapter: _FakeAdapter(),
          toMap: (value) => value.toMap(),
        );

        final inventoryValue = PlayerSyncInventory.defaults();
        var inventoryApplied = false;
        final inventoryRunner = PlayerSyncDomainRunner<PlayerSyncInventory>(
          session: session,
          readLocal: () async => PlayerSyncLocalDomainSnapshot(
            readiness: LocalSyncDomainStatus.missing,
            decoded: PlayerSyncDecodeResult<PlayerSyncInventory>.missing(),
          ),
          loadCloud: () async =>
              PlayerSyncCloudSnapshot(revision: 7, value: inventoryValue),
          saveCloud: ({required value, required expectedRevision}) async =>
              const PlayerSyncWriteResult(revision: 8, didWrite: true),
          reconcile: reconcilePlayerSyncInventory,
          adapter: _FakeInventoryAdapter(
            onApply: (_) async {
              inventoryApplied = true;
            },
          ),
          toMap: (value) => value.toMap(),
        );

        final coordinator = PlayerSyncCoordinator(
          session: session,
          progressRunner: progressRunner,
          inventoryRunner: inventoryRunner,
        );

        final result = await coordinator.synchronize();

        expect(result.status, PlayerSyncOverallStatus.partialSuccess);
        expect(result.progress.status, PlayerSyncDomainStatus.failed);
        expect(result.inventory.status, PlayerSyncDomainStatus.synchronized);
        expect(inventoryApplied, isTrue);
      },
    );
  });
}

PlayerSyncDomainRunner<PlayerSyncProgress> _runner({
  required PlayerSyncLocalDomainSnapshot<PlayerSyncProgress> local,
  required PlayerSyncCloudSnapshot<PlayerSyncProgress> cloud,
  required _FakeAdapter adapter,
  required Future<PlayerSyncWriteResult> Function(
    PlayerSyncProgress value,
    int revision,
  )
  onSave,
  required Future<void> Function(PlayerSyncProgress value) onApply,
}) {
  final identity = _FakeIdentityService();
  return PlayerSyncDomainRunner<PlayerSyncProgress>(
    session: PlayerSyncSession(
      uid: 'player-1',
      identityService: identity,
      isCurrent: () => true,
    ),
    readLocal: () async => local,
    loadCloud: () async => cloud,
    saveCloud: ({required value, required expectedRevision}) =>
        onSave(value, expectedRevision),
    reconcile: reconcilePlayerSyncProgress,
    adapter: _CallbackAdapter(
      onApply: onApply,
      onBackup: () async => adapter.backupResult,
      onBackupCalled: () => adapter.backupCalls++,
    ),
    toMap: (value) => value.toMap(),
  );
}

PlayerSyncLocalDomainSnapshot<PlayerSyncProgress> _localValid([
  PlayerSyncProgress? value,
]) => PlayerSyncLocalDomainSnapshot(
  readiness: LocalSyncDomainStatus.valid,
  decoded: PlayerSyncDecodeResult.valid(value ?? PlayerSyncProgress.defaults()),
);

PlayerSyncLocalDomainSnapshot<PlayerSyncProgress> _localMissing() =>
    PlayerSyncLocalDomainSnapshot(
      readiness: LocalSyncDomainStatus.missing,
      decoded: PlayerSyncDecodeResult<PlayerSyncProgress>.missing(),
    );

class _FakeAdapter implements PlayerSyncDomainAdapter<PlayerSyncProgress> {
  _FakeAdapter({this.backupResult = true});

  final bool backupResult;
  int backupCalls = 0;

  @override
  Future<bool> createAndVerifyBackup(PlayerSyncProgress localSnapshot) async {
    backupCalls++;
    return backupResult;
  }

  @override
  Future<void> apply(PlayerSyncProgress value) async {}
}

class _CallbackAdapter implements PlayerSyncDomainAdapter<PlayerSyncProgress> {
  _CallbackAdapter({
    required this.onApply,
    required this.onBackup,
    required this.onBackupCalled,
  });

  final Future<void> Function(PlayerSyncProgress) onApply;
  final Future<bool> Function() onBackup;
  final void Function() onBackupCalled;

  @override
  Future<bool> createAndVerifyBackup(PlayerSyncProgress localSnapshot) {
    onBackupCalled();
    return onBackup();
  }

  @override
  Future<void> apply(PlayerSyncProgress value) => onApply(value);
}

class _FakeIdentityService implements PlayerIdentityService {
  @override
  PlayerIdentitySnapshot get state => const PlayerIdentitySnapshot(
    status: PlayerIdentityStatus.authenticated,
    identity: PlayerIdentity(id: 'player-1'),
  );

  @override
  Stream<PlayerIdentitySnapshot> get states => Stream.value(state);

  @override
  Future<void> initialize() async {}

  @override
  Future<PlayerIdentity> signInWithGoogle() async =>
      const PlayerIdentity(id: 'player-1');

  @override
  Future<String?> getIdToken({bool forceRefresh = false}) async => 'token';
}

class _FakeInventoryAdapter
    implements PlayerSyncDomainAdapter<PlayerSyncInventory> {
  _FakeInventoryAdapter({required this.onApply});

  final Future<void> Function(PlayerSyncInventory) onApply;

  @override
  Future<bool> createAndVerifyBackup(PlayerSyncInventory localSnapshot) async =>
      true;

  @override
  Future<void> apply(PlayerSyncInventory value) => onApply(value);
}
