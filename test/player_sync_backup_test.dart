import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/account_scoped_preferences.dart';
import 'package:orbit_dash/cosmetics_ownership_store.dart';
import 'package:orbit_dash/gem_wallet.dart';
import 'package:orbit_dash/player_identity.dart';
import 'package:orbit_dash/player_statistics.dart';
import 'package:orbit_dash/player_sync_backup.dart';
import 'package:orbit_dash/player_sync_contracts.dart';
import 'package:orbit_dash/player_sync_recovery_storage.dart';
import 'package:orbit_dash/skins.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('PlayerSyncBackupCreator', () {
    test(
      'creates and verifies a Progress backup with bound envelope fields',
      () async {
        const uid = 'progress-user';
        final preferences = await SharedPreferences.getInstance();
        final keys = AccountScopedPreferences(uid);
        await preferences.setInt(
          keys.key(PlayerStatisticsStore.bestRunKey),
          18,
        );
        await preferences.setInt(keys.key('orbit_dash_survival_best'), 23);
        final statistics = PlayerStatisticsStore(playerId: uid);
        await statistics.load();
        final storage = SharedPreferencesPlayerSyncRecoveryStore(
          identity: _identity(uid),
          domain: RecoveryDomain.progress,
        );
        final creator = PlayerSyncBackupCreator(
          identity: _identity(uid),
          recoveryStore: storage,
        );
        final recordId = RecoveryRecordId('progress-backup-1');

        final result = await creator.createProgress(
          recordId: recordId,
          statistics: statistics,
        );

        expect(result.status, PlayerSyncBackupStatus.verified);
        final verification = PlayerSyncBackupVerifier.verify(
          serialized: (await storage.read(recordId))!,
          expectedUid: uid,
          expectedDomain: RecoveryDomain.progress,
          expectedRecordId: recordId,
        );
        expect(verification.isVerified, isTrue);
        expect(verification.envelope!.version, 1);
        expect(verification.envelope!.uid, uid);
        expect(verification.envelope!.domain, RecoveryDomain.progress);
        expect(verification.envelope!.recordId, recordId);
        expect(verification.envelope!.snapshot['highScore'], 23);
      },
    );

    test(
      'creates an Inventory contract backup without wallet transactions',
      () async {
        const uid = 'inventory-user';
        final wallet = GemWallet(playerId: uid);
        final ownership = CosmeticsOwnershipStore(playerId: uid);
        final ship = SkinStore(playerId: uid);
        final appearance = AppearanceStore(playerId: uid);
        await wallet.load();
        await ownership.load(legacyWallet: wallet);
        await ship.load(ownedItemIds: ownership.ownedItemIds);
        await appearance.load(ownedItemIds: ownership.ownedItemIds);
        final storage = _MemoryRecoveryStore(uid, RecoveryDomain.inventory);
        final recordId = RecoveryRecordId('inventory-backup-1');

        final result = await _creator(uid, storage).createInventory(
          recordId: recordId,
          ownershipStore: ownership,
          shipStore: ship,
          appearanceStore: appearance,
        );

        expect(result.status, PlayerSyncBackupStatus.verified);
        final serialized = storage.records[recordId.value]!;
        final decoded = jsonDecode(serialized) as Map<String, dynamic>;
        final snapshot = decoded['snapshot'] as Map<String, dynamic>;
        expect(
          snapshot['ownedItemIds'],
          PlayerSyncInventory.defaultItemIds.toList()..sort(),
        );
        expect(snapshot['equipped'], isA<Map<String, dynamic>>());
        expect(serialized, isNot(contains('balance')));
        expect(serialized, isNot(contains('purchases')));
        expect(serialized, isNot(contains('dailyRewardLedger')));
      },
    );

    test('Progress and Inventory backups remain separately bound', () async {
      const uid = 'two-domain-user';
      final progressStore = SharedPreferencesPlayerSyncRecoveryStore(
        identity: _identity(uid),
        domain: RecoveryDomain.progress,
      );
      final inventoryStore = SharedPreferencesPlayerSyncRecoveryStore(
        identity: _identity(uid),
        domain: RecoveryDomain.inventory,
      );
      final statistics = PlayerStatisticsStore(playerId: uid);
      final wallet = GemWallet(playerId: uid);
      final ownership = CosmeticsOwnershipStore(playerId: uid);
      final ship = SkinStore(playerId: uid);
      final appearance = AppearanceStore(playerId: uid);
      await statistics.load();
      await wallet.load();
      await ownership.load(legacyWallet: wallet);
      await ship.load(ownedItemIds: ownership.ownedItemIds);
      await appearance.load(ownedItemIds: ownership.ownedItemIds);
      final sharedId = RecoveryRecordId('same-id');

      final progressResult = await PlayerSyncBackupCreator(
        identity: _identity(uid),
        recoveryStore: progressStore,
      ).createProgress(recordId: sharedId, statistics: statistics);
      final inventoryResult =
          await PlayerSyncBackupCreator(
            identity: _identity(uid),
            recoveryStore: inventoryStore,
          ).createInventory(
            recordId: sharedId,
            ownershipStore: ownership,
            shipStore: ship,
            appearanceStore: appearance,
          );

      expect(progressResult.isVerified, isTrue);
      expect(inventoryResult.isVerified, isTrue);
      expect(await progressStore.read(sharedId), isNotNull);
      expect(await inventoryStore.read(sharedId), isNotNull);
    });

    test(
      'backup creation leaves already-loaded source data unchanged',
      () async {
        const uid = 'unchanged-user';
        final preferences = await SharedPreferences.getInstance();
        final keys = AccountScopedPreferences(uid);
        await preferences.setInt(
          keys.key(PlayerStatisticsStore.runsStartedKey),
          6,
        );
        await preferences.setInt(
          keys.key(PlayerStatisticsStore.bestRunKey),
          14,
        );
        final statistics = PlayerStatisticsStore(playerId: uid);
        await statistics.load();
        final beforeKeys = preferences.getKeys().toSet();
        final beforeValues = {
          for (final key in beforeKeys) key: preferences.get(key),
        };
        final beforeState = (
          statistics.runsStarted,
          statistics.bestRun,
          statistics.losses,
          statistics.maxOrbit,
        );

        final result =
            await _creator(
              uid,
              _MemoryRecoveryStore(uid, RecoveryDomain.progress),
            ).createProgress(
              recordId: RecoveryRecordId('unchanged'),
              statistics: statistics,
            );

        expect(result.isVerified, isTrue);
        expect(preferences.getKeys(), beforeKeys);
        expect({
          for (final key in beforeKeys) key: preferences.get(key),
        }, beforeValues);
        expect((
          statistics.runsStarted,
          statistics.bestRun,
          statistics.losses,
          statistics.maxOrbit,
        ), beforeState);
      },
    );

    test(
      'missing and present secondary best-score keys project correctly',
      () async {
        const uid = 'presence-user';
        final preferences = await SharedPreferences.getInstance();
        final statistics = PlayerStatisticsStore(playerId: uid);
        await statistics.load();
        final storage = _MemoryRecoveryStore(uid, RecoveryDomain.progress);
        final creator = _creator(uid, storage);

        final missingResult = await creator.createProgress(
          recordId: RecoveryRecordId('missing-best'),
          statistics: statistics,
        );
        await preferences.setInt(
          AccountScopedPreferences(uid).key('orbit_dash_survival_best'),
          9,
        );
        final presentResult = await creator.createProgress(
          recordId: RecoveryRecordId('present-best'),
          statistics: statistics,
        );

        expect(missingResult.isVerified, isTrue);
        expect(presentResult.isVerified, isTrue);
        expect(
          PlayerSyncBackupVerifier.verify(
            serialized: storage.records['missing-best']!,
            expectedUid: uid,
            expectedDomain: RecoveryDomain.progress,
            expectedRecordId: RecoveryRecordId('missing-best'),
          ).envelope!.snapshot['highScore'],
          0,
        );
        expect(
          PlayerSyncBackupVerifier.verify(
            serialized: storage.records['present-best']!,
            expectedUid: uid,
            expectedDomain: RecoveryDomain.progress,
            expectedRecordId: RecoveryRecordId('present-best'),
          ).envelope!.snapshot['highScore'],
          9,
        );
      },
    );

    test('rejects existing backup IDs without replacing their data', () async {
      const uid = 'duplicate-user';
      final statistics = PlayerStatisticsStore(playerId: uid);
      await statistics.load();
      final storage = _MemoryRecoveryStore(uid, RecoveryDomain.progress);
      storage.records['duplicate'] = 'preserved';

      final result = await _creator(uid, storage).createProgress(
        recordId: RecoveryRecordId('duplicate'),
        statistics: statistics,
      );

      expect(result.status, PlayerSyncBackupStatus.alreadyExists);
      expect(storage.records['duplicate'], 'preserved');
    });

    test('reports storage and read-back failures as typed results', () async {
      const uid = 'failure-user';
      final statistics = PlayerStatisticsStore(playerId: uid);
      await statistics.load();
      final saveFailure = _MemoryRecoveryStore(uid, RecoveryDomain.progress)
        ..saveFailure = const RecoveryStorageException(
          operation: RecoveryStorageOperation.save,
          domain: RecoveryDomain.progress,
          code: RecoveryStorageErrorCode.io,
        );
      final readFailure = _MemoryRecoveryStore(uid, RecoveryDomain.progress)
        ..readFailure = const RecoveryStorageException(
          operation: RecoveryStorageOperation.read,
          domain: RecoveryDomain.progress,
          code: RecoveryStorageErrorCode.io,
        );

      expect(
        (await _creator(uid, saveFailure).createProgress(
          recordId: RecoveryRecordId('save-fail'),
          statistics: statistics,
        )).status,
        PlayerSyncBackupStatus.storageFailure,
      );
      expect(
        (await _creator(uid, readFailure).createProgress(
          recordId: RecoveryRecordId('read-fail'),
          statistics: statistics,
        )).status,
        PlayerSyncBackupStatus.readBackFailure,
      );

      final corruptedReadBack =
          _MemoryRecoveryStore(uid, RecoveryDomain.progress)
            ..readTransform = (serialized) {
              final envelope = jsonDecode(serialized!) as Map<String, dynamic>;
              final snapshot = Map<String, dynamic>.from(
                envelope['snapshot'] as Map,
              );
              snapshot['highScore'] = 7;
              envelope['snapshot'] = snapshot;
              return jsonEncode(envelope);
            };
      final verificationFailure = await _creator(uid, corruptedReadBack)
          .createProgress(
            recordId: RecoveryRecordId('corrupt-read-back'),
            statistics: statistics,
          );
      expect(
        verificationFailure.status,
        PlayerSyncBackupStatus.verificationFailure,
      );
      expect(
        verificationFailure.verificationFailure,
        PlayerSyncBackupVerificationFailure.checksumMismatch,
      );

      final differentValidSnapshot =
          _MemoryRecoveryStore(uid, RecoveryDomain.progress)
            ..readTransform = (serialized) {
              final envelope = jsonDecode(serialized!) as Map<String, dynamic>;
              final snapshot = Map<String, Object?>.from(
                envelope['snapshot'] as Map,
              )..['highScore'] = 7;
              return PlayerSyncBackupEnvelope.encode(
                uid: uid,
                domain: RecoveryDomain.progress,
                recordId: RecoveryRecordId('different-read-back'),
                snapshot: snapshot,
              );
            };
      final snapshotMismatch = await _creator(uid, differentValidSnapshot)
          .createProgress(
            recordId: RecoveryRecordId('different-read-back'),
            statistics: statistics,
          );
      expect(snapshotMismatch.isVerified, isFalse);
      expect(
        snapshotMismatch.verificationFailure,
        PlayerSyncBackupVerificationFailure.snapshotMismatch,
      );
    });

    test(
      'reports progress source read failures and invalid source values',
      () async {
        const uid = 'source-error-user';
        final statistics = PlayerStatisticsStore(playerId: uid);
        await statistics.load();
        final storage = _MemoryRecoveryStore(uid, RecoveryDomain.progress);
        final noPreferences = PlayerSyncBackupCreator(
          identity: _identity(uid),
          recoveryStore: storage,
          loadPreferences: () => Future<SharedPreferences>.error(
            StateError('preferences unavailable'),
          ),
        );
        expect(
          (await noPreferences.createProgress(
            recordId: RecoveryRecordId('no-preferences'),
            statistics: statistics,
          )).status,
          PlayerSyncBackupStatus.sourceReadFailure,
        );

        final preferences = await SharedPreferences.getInstance();
        await preferences.setString(
          AccountScopedPreferences(uid).key('orbit_dash_survival_best'),
          'not-an-integer',
        );
        expect(
          (await _creator(uid, storage).createProgress(
            recordId: RecoveryRecordId('invalid-source'),
            statistics: statistics,
          )).status,
          PlayerSyncBackupStatus.invalidSnapshot,
        );
      },
    );

    test('rejects mismatched identity and recovery domain', () async {
      const uid = 'scope-user';
      final statistics = PlayerStatisticsStore(playerId: uid);
      await statistics.load();
      final wrongUidStorage = _MemoryRecoveryStore(
        'other-user',
        RecoveryDomain.progress,
      );
      final wrongDomainStorage = _MemoryRecoveryStore(
        uid,
        RecoveryDomain.inventory,
      );

      expect(
        (await _creator(uid, wrongUidStorage).createProgress(
          recordId: RecoveryRecordId('wrong-uid'),
          statistics: statistics,
        )).status,
        PlayerSyncBackupStatus.identityMismatch,
      );
      expect(
        (await _creator(uid, wrongDomainStorage).createProgress(
          recordId: RecoveryRecordId('wrong-domain'),
          statistics: statistics,
        )).status,
        PlayerSyncBackupStatus.domainMismatch,
      );
    });
  });

  group('PlayerSyncBackupVerifier', () {
    const uid = 'verify-user';
    final recordId = RecoveryRecordId('verify-record');
    final progress = PlayerSyncProgress.defaults().toMap();

    String validEnvelope({
      String envelopeUid = uid,
      RecoveryDomain domain = RecoveryDomain.progress,
      RecoveryRecordId? envelopeId,
      Map<String, Object?>? snapshot,
    }) => PlayerSyncBackupEnvelope.encode(
      uid: envelopeUid,
      domain: domain,
      recordId: envelopeId ?? recordId,
      snapshot: snapshot ?? progress,
    );

    PlayerSyncBackupVerificationResult verify(
      String serialized, {
      String expectedUid = uid,
      RecoveryDomain expectedDomain = RecoveryDomain.progress,
      RecoveryRecordId? expectedId,
    }) => PlayerSyncBackupVerifier.verify(
      serialized: serialized,
      expectedUid: expectedUid,
      expectedDomain: expectedDomain,
      expectedRecordId: expectedId ?? recordId,
    );

    test(
      'checksum serialization is deterministic for equivalent snapshots',
      () {
        expect(
          PlayerSyncBackupEnvelope.encode(
            uid: uid,
            domain: RecoveryDomain.progress,
            recordId: recordId,
            snapshot: {'b': 2, 'a': 1},
          ),
          PlayerSyncBackupEnvelope.encode(
            uid: uid,
            domain: RecoveryDomain.progress,
            recordId: recordId,
            snapshot: {'a': 1, 'b': 2},
          ),
        );
      },
    );

    test('verifies valid Progress and Inventory envelopes', () {
      expect(verify(validEnvelope()).isVerified, isTrue);
      final inventory = PlayerSyncInventory.defaults().toMap();
      final inventoryEnvelope = validEnvelope(
        domain: RecoveryDomain.inventory,
        snapshot: inventory,
      );
      expect(
        verify(
          inventoryEnvelope,
          expectedDomain: RecoveryDomain.inventory,
        ).isVerified,
        isTrue,
      );
    });

    test('detects malformed, missing-field, and unsupported envelopes', () {
      expect(
        verify('{').failure,
        PlayerSyncBackupVerificationFailure.malformedEnvelope,
      );
      expect(
        verify('{}').failure,
        PlayerSyncBackupVerificationFailure.missingRequiredField,
      );
      final unsupported = jsonDecode(validEnvelope()) as Map<String, Object?>;
      unsupported['version'] = 2;
      expect(
        verify(jsonEncode(unsupported)).failure,
        PlayerSyncBackupVerificationFailure.unsupportedVersion,
      );
    });

    test('detects checksum changes and invalid snapshots', () {
      final corrupted = jsonDecode(validEnvelope()) as Map<String, Object?>;
      final snapshot = Map<String, Object?>.from(corrupted['snapshot']! as Map)
        ..['highScore'] = 3;
      corrupted['snapshot'] = snapshot;
      expect(
        verify(jsonEncode(corrupted)).failure,
        PlayerSyncBackupVerificationFailure.checksumMismatch,
      );
      expect(
        verify(
          PlayerSyncBackupEnvelope.encode(
            uid: uid,
            domain: RecoveryDomain.progress,
            recordId: recordId,
            snapshot: {'schemaVersion': 1},
          ),
        ).failure,
        PlayerSyncBackupVerificationFailure.invalidSnapshot,
      );
    });

    test('detects UID, domain, and record ID mismatches', () {
      expect(
        verify(validEnvelope(), expectedUid: 'other-user').failure,
        PlayerSyncBackupVerificationFailure.identityMismatch,
      );
      expect(
        verify(
          validEnvelope(),
          expectedDomain: RecoveryDomain.inventory,
        ).failure,
        PlayerSyncBackupVerificationFailure.domainMismatch,
      );
      expect(
        verify(
          validEnvelope(),
          expectedId: RecoveryRecordId('other-record'),
        ).failure,
        PlayerSyncBackupVerificationFailure.recordIdMismatch,
      );
    });
  });
}

PlayerSyncBackupCreator _creator(String uid, PlayerSyncRecoveryStore store) =>
    PlayerSyncBackupCreator(identity: _identity(uid), recoveryStore: store);

PlayerIdentitySnapshot _identity(String uid) => PlayerIdentitySnapshot(
  status: PlayerIdentityStatus.authenticated,
  identity: PlayerIdentity(id: uid),
);

final class _MemoryRecoveryStore implements PlayerSyncRecoveryStore {
  _MemoryRecoveryStore(this.playerUid, this.domain);

  @override
  final String playerUid;
  @override
  final RecoveryDomain domain;
  final Map<String, String> records = {};
  RecoveryStorageException? saveFailure;
  RecoveryStorageException? readFailure;
  String? Function(String?)? readTransform;

  @override
  Future<void> save(RecoveryRecordId id, String opaqueRecord) async {
    if (saveFailure case final error?) throw error;
    if (records.containsKey(id.value)) {
      throw RecoveryStorageException(
        operation: RecoveryStorageOperation.save,
        domain: domain,
        code: RecoveryStorageErrorCode.alreadyExists,
        recordId: id,
      );
    }
    records[id.value] = opaqueRecord;
  }

  @override
  Future<String?> read(RecoveryRecordId id) async {
    if (readFailure case final error?) throw error;
    return readTransform?.call(records[id.value]) ?? records[id.value];
  }

  @override
  Future<List<RecoveryRecordId>> listRecordIds() async =>
      records.keys.map(RecoveryRecordId.new).toList(growable: false);

  @override
  Future<bool> delete(RecoveryRecordId id) async =>
      records.remove(id.value) != null;
}
