import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/account_scoped_preferences.dart';
import 'package:orbit_dash/gem_wallet.dart';
import 'package:orbit_dash/player_identity.dart';
import 'package:orbit_dash/player_sync_raw_snapshot.dart';
import 'package:orbit_dash/player_sync_recovery_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('PlayerSyncRawSnapshotCatalog', () {
    test('returns a complete empty catalog', () async {
      const uid = 'empty-catalog-user';

      final store = _fakeStore(uid, RecoveryDomain.progress);
      final result = await _catalog(uid, RecoveryDomain.progress, store).inspect();

      expect(result.status, PlayerSyncRawSnapshotCatalogStatus.complete);
      expect(result.isComplete, isTrue);
      expect(result.records, isEmpty);
    });

    test('inspects multiple records in stable ID order with safe metadata', () async {
      const uid = 'catalog-order-user';
      final store = _fakeStore(uid, RecoveryDomain.progress)
        ..records['z-last'] = (await _snapshot(uid, 'z-last')).serialize()
        ..records['a-first'] = (await _snapshot(uid, 'a-first')).serialize()
        ..records['m-middle'] = (await _snapshot(uid, 'm-middle')).serialize();
      final catalog = _catalog(uid, RecoveryDomain.progress, store);

      final first = await catalog.inspect();
      final second = await catalog.inspect();

      expect(first.records.map((item) => item.recordId.value), [
        'a-first', 'm-middle', 'z-last',
      ]);
      expect(
        first.records.map((item) => item.status),
        everyElement(PlayerSyncRawSnapshotInspectionStatus.verified),
      );
      expect(first.records.map((item) => item.snapshotVersion), everyElement(1));
      expect(
        first.records.map((item) => item.scopeKind),
        everyElement(PlayerSyncRawSnapshotScopeKind.authenticatedUid),
      );
      expect(
        first.records.map((item) => item.recordId.value),
        second.records.map((item) => item.recordId.value),
      );
    });

    test('reports valid, checksum-corrupted, and malformed records independently', () async {
      const uid = 'mixed-catalog-user';
      final valid = await _snapshot(uid, 'a-valid');
      final damaged = await _snapshot(uid, 'b-damaged');
      final malformed = _fakeStore(uid, RecoveryDomain.progress)
        ..records['a-valid'] = valid.serialize()
        ..records['b-damaged'] = _replaceChecksum(damaged.serialize())
        ..records['c-malformed'] = '{';

      final result = await _catalog(
        uid,
        RecoveryDomain.progress,
        malformed,
      ).inspect();

      expect(result.status, PlayerSyncRawSnapshotCatalogStatus.complete);
      expect(result.records[0].status, PlayerSyncRawSnapshotInspectionStatus.verified);
      expect(result.records[1].status, PlayerSyncRawSnapshotInspectionStatus.corrupted);
      expect(
        result.records[1].failure,
        PlayerSyncRawSnapshotInspectionFailure.checksumMismatch,
      );
      expect(result.records[2].status, PlayerSyncRawSnapshotInspectionStatus.invalid);
      expect(
        result.records[2].failure,
        PlayerSyncRawSnapshotInspectionFailure.malformedEnvelope,
      );
    });

    test('classifies mismatched UID, domain, record ID, and key inventory as invalid', () async {
      const uid = 'expected-catalog-owner';
      final wrongUid = await _snapshot('other-catalog-owner', 'uid-mismatch');
      final wrongDomain = await _snapshot(
        uid,
        'domain-mismatch',
        domain: RecoveryDomain.inventory,
      );
      final wrongRecordId = await _snapshot(uid, 'actual-record-id');
      final wrongKeys = _replaceFirstKey(
        (await _snapshot(uid, 'key-mismatch')).serialize(),
      );
      final extraField = _addUnexpectedEntryField(
        (await _snapshot(uid, 'extra-field')).serialize(),
      );
      final store = _fakeStore(uid, RecoveryDomain.progress)
        ..records['uid-mismatch'] = wrongUid.serialize()
        ..records['domain-mismatch'] = wrongDomain.serialize()
        ..records['expected-record-id'] = wrongRecordId.serialize()
        ..records['key-mismatch'] = wrongKeys
        ..records['extra-field'] = extraField;

      final result = await _catalog(
        uid,
        RecoveryDomain.progress,
        store,
      ).inspect();
      final byId = {for (final item in result.records) item.recordId.value: item};

      expect(byId['uid-mismatch']!.status, PlayerSyncRawSnapshotInspectionStatus.invalid);
      expect(byId['uid-mismatch']!.failure, PlayerSyncRawSnapshotInspectionFailure.identityMismatch);
      expect(byId['domain-mismatch']!.failure, PlayerSyncRawSnapshotInspectionFailure.domainMismatch);
      expect(byId['expected-record-id']!.failure, PlayerSyncRawSnapshotInspectionFailure.recordIdMismatch);
      expect(byId['key-mismatch']!.failure, PlayerSyncRawSnapshotInspectionFailure.keyInventoryMismatch);
      expect(byId['extra-field']!.failure, PlayerSyncRawSnapshotInspectionFailure.invalidMetadata);
      expect(byId.values, everyElement(
        isA<PlayerSyncRawSnapshotInspection>().having(
          (item) => item.status,
          'status',
          PlayerSyncRawSnapshotInspectionStatus.invalid,
        ),
      ));
    });

    test('continues inspecting after an individual record read failure', () async {
      const uid = 'read-failure-user';
      final readable = await _snapshot(uid, 'b-readable');
      final store = _fakeStore(uid, RecoveryDomain.progress)
        ..records['a-unreadable'] = 'ignored'
        ..records['b-readable'] = readable.serialize()
        ..readFailures.add('a-unreadable');

      final result = await _catalog(uid, RecoveryDomain.progress, store).inspect();

      expect(result.status, PlayerSyncRawSnapshotCatalogStatus.complete);
      expect(result.records[0].status, PlayerSyncRawSnapshotInspectionStatus.unreadable);
      expect(result.records[0].failure, PlayerSyncRawSnapshotInspectionFailure.readFailed);
      expect(result.records[1].status, PlayerSyncRawSnapshotInspectionStatus.verified);
    });

    test('reports discovery failure separately from record failures', () async {
      final store = _fakeStore('discovery-failure', RecoveryDomain.progress)
        ..listFails = true;

      final result = await _catalog(
        'discovery-failure',
        RecoveryDomain.progress,
        store,
      ).inspect();

      expect(result.status, PlayerSyncRawSnapshotCatalogStatus.discoveryFailed);
      expect(result.records, isEmpty);
    });

    test('rejects invalid identity and mismatched store identity or domain', () async {
      final validStore = _fakeStore('catalog-owner', RecoveryDomain.progress);
      final invalidIdentity = PlayerSyncRawSnapshotCatalog(
        identity: const PlayerIdentitySnapshot(
          status: PlayerIdentityStatus.initializing,
        ),
        domain: RecoveryDomain.progress,
        recoveryStore: validStore,
      );
      final wrongScope = _catalog(
        'different-owner',
        RecoveryDomain.progress,
        validStore,
      );
      final wrongDomain = _catalog(
        'catalog-owner',
        RecoveryDomain.inventory,
        validStore,
      );

      expect(
        (await invalidIdentity.inspect()).status,
        PlayerSyncRawSnapshotCatalogStatus.invalidIdentity,
      );
      expect(
        (await wrongScope.inspect()).status,
        PlayerSyncRawSnapshotCatalogStatus.storeScopeMismatch,
      );
      expect(
        (await wrongDomain.inspect()).status,
        PlayerSyncRawSnapshotCatalogStatus.domainMismatch,
      );
    });

    test('keeps Progress, Inventory, local, and authenticated catalogs isolated', () async {
      const uid = 'catalog-isolation-user';
      final progressStore = SharedPreferencesPlayerSyncRecoveryStore(
        identity: _identity(uid),
        domain: RecoveryDomain.progress,
      );
      final inventoryStore = SharedPreferencesPlayerSyncRecoveryStore(
        identity: _identity(uid),
        domain: RecoveryDomain.inventory,
      );
      final localStore = SharedPreferencesPlayerSyncRecoveryStore.local(
        domain: RecoveryDomain.progress,
      );
      final progressId = RecoveryRecordId('progress-only');
      final inventoryId = RecoveryRecordId('inventory-only');
      final localId = RecoveryRecordId('local-only');
      await progressStore.save(
        progressId,
        (await _snapshot(uid, progressId.value)).serialize(),
      );
      await inventoryStore.save(
        inventoryId,
        (await _snapshot(
          uid,
          inventoryId.value,
          domain: RecoveryDomain.inventory,
        )).serialize(),
      );
      await localStore.save(
        localId,
        (await _snapshotLocal(localId.value)).serialize(),
      );

      final progress = await _catalog(
        uid,
        RecoveryDomain.progress,
        progressStore,
      ).inspect();
      final inventory = await _catalog(
        uid,
        RecoveryDomain.inventory,
        inventoryStore,
      ).inspect();
      final local = await PlayerSyncRawSnapshotCatalog(
        identity: const PlayerIdentitySnapshot(
          status: PlayerIdentityStatus.unauthenticated,
        ),
        domain: RecoveryDomain.progress,
        recoveryStore: localStore,
      ).inspect();

      expect(progress.records.map((item) => item.recordId.value), ['progress-only']);
      expect(inventory.records.map((item) => item.recordId.value), ['inventory-only']);
      expect(local.records.map((item) => item.recordId.value), ['local-only']);
      expect(local.records.single.scopeKind, PlayerSyncRawSnapshotScopeKind.local);
    });

    test('inspection results never expose raw snapshot or wallet contents', () async {
      const uid = 'private-catalog-user';
      const privateWallet = '{"balance":12345,"rewardLedger":["private-secret"]}';
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        AccountScopedPreferences(uid).key(GemWallet.stateKey),
        privateWallet,
      );
      final snapshot = await _snapshot(
        uid,
        'private-inventory',
        domain: RecoveryDomain.inventory,
      );
      final store = _fakeStore(uid, RecoveryDomain.inventory)
        ..records['private-inventory'] = snapshot.serialize();

      final result = await _catalog(
        uid,
        RecoveryDomain.inventory,
        store,
      ).inspect();
      final safeOutput = '${result.records} ${result.records.single}';

      expect(result.records.single.status, PlayerSyncRawSnapshotInspectionStatus.verified);
      expect(safeOutput, isNot(contains(privateWallet)));
      expect(safeOutput, isNot(contains('12345')));
      expect(safeOutput, isNot(contains('private-secret')));
    });
  });
}

PlayerSyncRawSnapshotCatalog _catalog(
  String uid,
  RecoveryDomain domain,
  PlayerSyncRecoveryStore store,
) => PlayerSyncRawSnapshotCatalog(
  identity: _identity(uid),
  domain: domain,
  recoveryStore: store,
);

PlayerIdentitySnapshot _identity(String uid) => PlayerIdentitySnapshot(
  status: PlayerIdentityStatus.authenticated,
  identity: PlayerIdentity(id: uid),
);

Future<PlayerSyncRawSnapshot> _snapshot(
  String uid,
  String recordId, {
  RecoveryDomain domain = RecoveryDomain.progress,
}) async => (await PlayerSyncRawSnapshotCapture(
  identity: _identity(uid),
).capture(
  domain: domain,
  recordId: RecoveryRecordId(recordId),
)).snapshot!;

Future<PlayerSyncRawSnapshot> _snapshotLocal(String recordId) async =>
    (await PlayerSyncRawSnapshotCapture(
      identity: const PlayerIdentitySnapshot(
        status: PlayerIdentityStatus.unauthenticated,
      ),
    ).capture(
      domain: RecoveryDomain.progress,
      recordId: RecoveryRecordId(recordId),
    )).snapshot!;

_FakeRecoveryStore _fakeStore(String uid, RecoveryDomain domain) =>
    _FakeRecoveryStore(uid, domain);

final class _FakeRecoveryStore implements PlayerSyncRecoveryStore {
  _FakeRecoveryStore(this.playerUid, this.domain);

  @override
  final String playerUid;
  @override
  final RecoveryDomain domain;
  final Map<String, String> records = {};
  final Set<String> readFailures = {};
  bool listFails = false;

  @override
  Future<void> save(RecoveryRecordId id, String opaqueRecord) async {
    records[id.value] = opaqueRecord;
  }

  @override
  Future<String?> read(RecoveryRecordId id) async {
    if (readFailures.contains(id.value)) {
      throw StateError('Private read failure');
    }
    return records[id.value];
  }

  @override
  Future<List<RecoveryRecordId>> listRecordIds() async {
    if (listFails) throw StateError('Private discovery failure');
    return records.keys.map(RecoveryRecordId.new).toList(growable: false);
  }

  @override
  Future<bool> delete(RecoveryRecordId id) async => false;
}

String _replaceChecksum(String serialized) {
  final decoded = jsonDecode(serialized) as Map<String, dynamic>;
  decoded['checksum'] = 'damaged-checksum';
  return _canonical(decoded);
}

String _replaceFirstKey(String serialized) {
  final decoded = jsonDecode(serialized) as Map<String, dynamic>;
  ((decoded['keys'] as List<dynamic>).first as Map<String, dynamic>)['key'] =
      'unexpected-source-key';
  decoded.remove('checksum');
  decoded['checksum'] = _crc32(_canonical(decoded));
  return _canonical(decoded);
}

String _addUnexpectedEntryField(String serialized) {
  final decoded = jsonDecode(serialized) as Map<String, dynamic>;
  ((decoded['keys'] as List<dynamic>).first as Map<String, dynamic>)[
    'extra'
  ] = 'unexpected';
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
