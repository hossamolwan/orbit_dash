import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/account_scoped_preferences.dart';
import 'package:orbit_dash/player_identity.dart';
import 'package:orbit_dash/player_statistics.dart';
import 'package:orbit_dash/player_sync_raw_snapshot.dart';
import 'package:orbit_dash/player_sync_recovery_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('PlayerSyncRawSnapshotPersister', () {
    test('persists and verifies exact read-back through recovery storage', () async {
      const uid = 'persisted-uid';
      final id = RecoveryRecordId('raw-record-1');
      final snapshot = await _capture(uid, id);
      final store = SharedPreferencesPlayerSyncRecoveryStore(
        identity: _identity(uid),
        domain: RecoveryDomain.progress,
      );

      final result = await _persister(uid, store).persist(snapshot);

      expect(result.status, PlayerSyncRawSnapshotPersistenceStatus.persisted);
      expect(result.isPersisted, isTrue);
      final stored = await store.read(id);
      expect(stored, snapshot.serialize());
      expect(
        PlayerSyncRawSnapshotVerifier.verify(
          serialized: stored!,
          identity: _identity(uid),
          domain: RecoveryDomain.progress,
          recordId: id,
        ).isVerified,
        isTrue,
      );
    });

    test('rejects a snapshot whose owner differs from the current identity', () async {
      final snapshot = await _capture('snapshot-owner', RecoveryRecordId('uid-check'));
      final store = _fakeStore('current-owner', RecoveryDomain.progress);

      final result = await _persister('current-owner', store).persist(snapshot);

      expect(result.status, PlayerSyncRawSnapshotPersistenceStatus.identityMismatch);
      expect(store.records, isEmpty);
    });

    test('rejects a recovery store bound to another UID', () async {
      const uid = 'expected-owner';
      final snapshot = await _capture(uid, RecoveryRecordId('store-owner-check'));
      final store = _fakeStore('different-owner', RecoveryDomain.progress);

      final result = await _persister(uid, store).persist(snapshot);

      expect(result.status, PlayerSyncRawSnapshotPersistenceStatus.storeScopeMismatch);
      expect(store.records, isEmpty);
    });

    test('keeps local records separate from authenticated UID records', () async {
      final localIdentity = const PlayerIdentitySnapshot(
        status: PlayerIdentityStatus.unauthenticated,
      );
      final localSnapshot = await _captureLocal(RecoveryRecordId('separate'));
      final localStore = SharedPreferencesPlayerSyncRecoveryStore.local(
        domain: RecoveryDomain.inventory,
      );
      final authenticatedStore = SharedPreferencesPlayerSyncRecoveryStore(
        identity: _identity('separate-user'),
        domain: RecoveryDomain.inventory,
      );

      final result = await PlayerSyncRawSnapshotPersister(
        identity: localIdentity,
        recoveryStore: localStore,
      ).persist(localSnapshot);

      expect(result.status, PlayerSyncRawSnapshotPersistenceStatus.persisted);
      expect(await localStore.read(RecoveryRecordId('separate')), isNotNull);
      expect(await authenticatedStore.read(RecoveryRecordId('separate')), isNull);
      expect(localStore.playerUid, AccountScopedPreferences.localPlayerId);
      expect(authenticatedStore.playerUid, 'separate-user');
      expect(
        () => SharedPreferencesPlayerSyncRecoveryStore(
          identity: _identity(AccountScopedPreferences.localPlayerId),
          domain: RecoveryDomain.inventory,
        ),
        throwsArgumentError,
      );
    });

    test('rejects a domain mismatch before writing', () async {
      const uid = 'domain-owner';
      final snapshot = await _capture(uid, RecoveryRecordId('wrong-domain'));
      final store = _fakeStore(uid, RecoveryDomain.inventory);

      final result = await _persister(uid, store).persist(snapshot);

      expect(result.status, PlayerSyncRawSnapshotPersistenceStatus.domainMismatch);
      expect(store.records, isEmpty);
    });

    test('returns explicit conflict and preserves the existing record', () async {
      const uid = 'existing-owner';
      final id = RecoveryRecordId('immutable-raw');
      final snapshot = await _capture(uid, id);
      final store = _fakeStore(uid, RecoveryDomain.progress)
        ..records[id.value] = 'existing raw value';

      final result = await _persister(uid, store).persist(snapshot);

      expect(result.status, PlayerSyncRawSnapshotPersistenceStatus.alreadyExists);
      expect(store.records[id.value], 'existing raw value');
    });

    test('reports write and read-back failures distinctly', () async {
      const uid = 'failure-owner';
      final snapshot = await _capture(uid, RecoveryRecordId('failure-record'));
      final writeFailure = _fakeStore(uid, RecoveryDomain.progress)
        ..writeFails = true;
      final readFailure = _fakeStore(uid, RecoveryDomain.progress)
        ..readFails = true;

      expect(
        (await _persister(uid, writeFailure).persist(snapshot)).status,
        PlayerSyncRawSnapshotPersistenceStatus.storageWriteFailed,
      );
      expect(
        (await _persister(uid, readFailure).persist(snapshot)).status,
        PlayerSyncRawSnapshotPersistenceStatus.readBackFailed,
      );
    });

    test('rejects corrupted or malformed persisted envelopes', () async {
      const uid = 'corrupt-owner';
      final snapshot = await _capture(uid, RecoveryRecordId('corrupt-record'));
      final corruptChecksum = _fakeStore(uid, RecoveryDomain.progress)
        ..readOverride = _withChecksum(
          snapshot.serialize(),
          'invalid-checksum',
        );
      final malformed = _fakeStore(uid, RecoveryDomain.progress)
        ..readOverride = 'not-json';

      final checksumResult = await _persister(uid, corruptChecksum).persist(
        snapshot,
      );
      final malformedResult = await _persister(uid, malformed).persist(snapshot);

      expect(
        checksumResult.status,
        PlayerSyncRawSnapshotPersistenceStatus.verificationFailed,
      );
      expect(
        checksumResult.verificationFailure,
        PlayerSyncRawSnapshotVerificationFailure.checksumMismatch,
      );
      expect(
        malformedResult.verificationFailure,
        PlayerSyncRawSnapshotVerificationFailure.malformed,
      );
    });

    test('rejects read-back UID, domain, record ID, and key inventory mismatch', () async {
      const uid = 'binding-owner';
      final id = RecoveryRecordId('binding-record');
      final snapshot = await _capture(uid, id);
      final otherUidSnapshot = await _capture(
        'other-owner',
        id,
      );
      final otherDomainSnapshot = await _capture(
        uid,
        id,
        domain: RecoveryDomain.inventory,
      );
      final otherIdSnapshot = await _capture(
        uid,
        RecoveryRecordId('other-record'),
      );
      final wrongKeys = _withModifiedFirstRawKey(snapshot.serialize());

      final cases = <(_FakeRecoveryStore, PlayerSyncRawSnapshotVerificationFailure)>[
        (_fakeStore(uid, RecoveryDomain.progress)..readOverride = otherUidSnapshot.serialize(), PlayerSyncRawSnapshotVerificationFailure.identityMismatch),
        (_fakeStore(uid, RecoveryDomain.progress)..readOverride = otherDomainSnapshot.serialize(), PlayerSyncRawSnapshotVerificationFailure.domainMismatch),
        (_fakeStore(uid, RecoveryDomain.progress)..readOverride = otherIdSnapshot.serialize(), PlayerSyncRawSnapshotVerificationFailure.recordIdMismatch),
        (_fakeStore(uid, RecoveryDomain.progress)..readOverride = wrongKeys, PlayerSyncRawSnapshotVerificationFailure.keyInventoryMismatch),
      ];

      for (final (store, expectedFailure) in cases) {
        final result = await _persister(uid, store).persist(snapshot);
        expect(result.status, PlayerSyncRawSnapshotPersistenceStatus.verificationFailed);
        expect(result.verificationFailure, expectedFailure);
      }
    });

    test('rejects a valid but different payload returned at read-back', () async {
      const uid = 'payload-owner';
      final id = RecoveryRecordId('payload-record');
      final before = await _capture(uid, id);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        AccountScopedPreferences(uid).key(PlayerStatisticsStore.runsStartedKey),
        9,
      );
      final different = await _capture(uid, id);
      final store = _fakeStore(uid, RecoveryDomain.progress)
        ..readOverride = different.serialize();

      final result = await _persister(uid, store).persist(before);

      expect(result.status, PlayerSyncRawSnapshotPersistenceStatus.payloadMismatch);
    });

    test('rejects local snapshot persistence under an authenticated store', () async {
      final localSnapshot = await _captureLocal(
        RecoveryRecordId('no-relabel'),
      );
      final authenticatedStore = _fakeStore(
        'authenticated-owner',
        RecoveryDomain.inventory,
      );

      final result = await PlayerSyncRawSnapshotPersister(
        identity: const PlayerIdentitySnapshot(
          status: PlayerIdentityStatus.unauthenticated,
        ),
        recoveryStore: authenticatedStore,
      ).persist(localSnapshot);

      expect(result.status, PlayerSyncRawSnapshotPersistenceStatus.storeScopeMismatch);
      expect(authenticatedStore.records, isEmpty);
    });
  });
}

Future<PlayerSyncRawSnapshot> _capture(
  String uid,
  RecoveryRecordId id, {
  RecoveryDomain domain = RecoveryDomain.progress,
}) async {
  final result = await PlayerSyncRawSnapshotCapture(
    identity: _identity(uid),
  ).capture(domain: domain, recordId: id);
  return result.snapshot!;
}

Future<PlayerSyncRawSnapshot> _captureLocal(RecoveryRecordId id) async {
  final result = await PlayerSyncRawSnapshotCapture(
    identity: const PlayerIdentitySnapshot(
      status: PlayerIdentityStatus.unauthenticated,
    ),
  ).capture(domain: RecoveryDomain.inventory, recordId: id);
  return result.snapshot!;
}

PlayerSyncRawSnapshotPersister _persister(
  String uid,
  PlayerSyncRecoveryStore store,
) => PlayerSyncRawSnapshotPersister(
  identity: _identity(uid),
  recoveryStore: store,
);

PlayerIdentitySnapshot _identity(String uid) => PlayerIdentitySnapshot(
  status: PlayerIdentityStatus.authenticated,
  identity: PlayerIdentity(id: uid),
);

_FakeRecoveryStore _fakeStore(String uid, RecoveryDomain domain) =>
    _FakeRecoveryStore(uid, domain);

final class _FakeRecoveryStore implements PlayerSyncRecoveryStore {
  _FakeRecoveryStore(this.playerUid, this.domain);

  @override
  final String playerUid;
  @override
  final RecoveryDomain domain;
  final Map<String, String> records = {};
  bool writeFails = false;
  bool readFails = false;
  String? readOverride;

  @override
  Future<void> save(RecoveryRecordId id, String opaqueRecord) async {
    if (writeFails) {
      throw RecoveryStorageException(
        operation: RecoveryStorageOperation.save,
        domain: domain,
        code: RecoveryStorageErrorCode.writeFailed,
        recordId: id,
      );
    }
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
    if (readFails) {
      throw RecoveryStorageException(
        operation: RecoveryStorageOperation.read,
        domain: domain,
        code: RecoveryStorageErrorCode.io,
        recordId: id,
      );
    }
    return readOverride ?? records[id.value];
  }

  @override
  Future<List<RecoveryRecordId>> listRecordIds() async =>
      records.keys.map(RecoveryRecordId.new).toList(growable: false);

  @override
  Future<bool> delete(RecoveryRecordId id) async =>
      records.remove(id.value) != null;
}

String _withChecksum(String serialized, String checksum) {
  final decoded = jsonDecode(serialized) as Map<String, dynamic>;
  decoded['checksum'] = checksum;
  return _canonical(decoded);
}

String _withModifiedFirstRawKey(String serialized) {
  final decoded = jsonDecode(serialized) as Map<String, dynamic>;
  final entries = decoded['keys'] as List<dynamic>;
  (entries.first as Map<String, dynamic>)['key'] = 'unexpected-key';
  decoded.remove('checksum');
  decoded['checksum'] = _crc32(_canonical(decoded));
  return _canonical(decoded);
}

String _canonical(Object? value) => jsonEncode(_sort(value));

Object? _sort(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return {for (final key in keys) key: _sort(value[key])};
  }
  if (value is List) return value.map(_sort).toList(growable: false);
  return value;
}

String _crc32(String value) {
  var crc = 0xffffffff;
  for (final byte in utf8.encode(value)) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return ((crc ^ 0xffffffff) & 0xffffffff).toRadixString(16).padLeft(8, '0');
}
