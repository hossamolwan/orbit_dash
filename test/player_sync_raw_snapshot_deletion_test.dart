import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/player_identity.dart';
import 'package:orbit_dash/player_sync_raw_snapshot.dart';
import 'package:orbit_dash/player_sync_recovery_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('PlayerSyncRawSnapshotDeleter', () {
    const uid = 'delete-owner';
    final id = RecoveryRecordId('delete-one');

    test('deletes one verified record and confirms it is absent', () async {
      final store = _Store(uid, RecoveryDomain.progress);
      store.records[id.value] = (await _snapshot(uid, id)).serialize();
      final deleter = _deleter(uid, RecoveryDomain.progress, store);

      final prepared = await deleter.prepareDeletion(id);
      expect(prepared.status, PlayerSyncRawSnapshotDeletionStatus.prepared);
      final result = await deleter.confirmAndDelete(
        prepared.confirmation!,
        confirmed: true,
      );

      expect(
        result.status,
        PlayerSyncRawSnapshotDeletionStatus.deletedAndVerified,
      );
      expect(store.records, isEmpty);
      expect(store.deletedIds, [id.value]);
    });

    test('missing records cannot be prepared', () async {
      final result = await _deleter(
        uid,
        RecoveryDomain.progress,
        _Store(uid, RecoveryDomain.progress),
      ).prepareDeletion(id);
      expect(result.status, PlayerSyncRawSnapshotDeletionStatus.notFound);
    });

    for (final malformed in [false, true]) {
      test(
        '${malformed ? 'malformed' : 'corrupted'} record is preserved',
        () async {
          final store = _Store(uid, RecoveryDomain.progress);
          final serialized = (await _snapshot(uid, id)).serialize();
          store.records[id.value] = malformed
              ? '{'
              : _corruptChecksum(serialized);
          final result = await _deleter(
            uid,
            RecoveryDomain.progress,
            store,
          ).prepareDeletion(id);
          expect(
            result.status,
            PlayerSyncRawSnapshotDeletionStatus.recordNotVerified,
          );
          expect(store.deletedIds, isEmpty);
          expect(store.records[id.value], isNotNull);
        },
      );
    }

    test('rejects UID, domain, and store scope mismatches', () async {
      final uidStore = _Store('other-owner', RecoveryDomain.progress);
      final domainStore = _Store(uid, RecoveryDomain.inventory);
      expect(
        (await _deleter(
          uid,
          RecoveryDomain.progress,
          uidStore,
        ).prepareDeletion(id)).status,
        PlayerSyncRawSnapshotDeletionStatus.storeScopeMismatch,
      );
      expect(
        (await _deleter(
          uid,
          RecoveryDomain.progress,
          domainStore,
        ).prepareDeletion(id)).status,
        PlayerSyncRawSnapshotDeletionStatus.domainMismatch,
      );
      final invalid = PlayerSyncRawSnapshotDeleter(
        identity: const PlayerIdentitySnapshot(
          status: PlayerIdentityStatus.initializing,
        ),
        domain: RecoveryDomain.progress,
        recoveryStore: _Store(uid, RecoveryDomain.progress),
      );
      expect(
        (await invalid.prepareDeletion(id)).status,
        PlayerSyncRawSnapshotDeletionStatus.invalidIdentity,
      );
    });

    test('rejects embedded UID, domain, and record ID mismatches', () async {
      final wrongUid = _Store(
        uid,
        RecoveryDomain.progress,
      )..records[id.value] = (await _snapshot('somebody-else', id)).serialize();
      final wrongDomain = _Store(uid, RecoveryDomain.progress)
        ..records[id.value] = (await _snapshot(
          uid,
          id,
          RecoveryDomain.inventory,
        )).serialize();
      final wrongId = _Store(uid, RecoveryDomain.progress)
        ..records[id.value] = (await _snapshot(
          uid,
          RecoveryRecordId('other-id'),
        )).serialize();
      for (final store in [wrongUid, wrongDomain, wrongId]) {
        expect(
          (await _deleter(
            uid,
            RecoveryDomain.progress,
            store,
          ).prepareDeletion(id)).status,
          PlayerSyncRawSnapshotDeletionStatus.recordNotVerified,
        );
        expect(store.deletedIds, isEmpty);
      }
    });

    test(
      'rejects a wrong key inventory and keeps other domains untouched',
      () async {
        final progress = _Store(uid, RecoveryDomain.progress);
        final inventory = _Store(uid, RecoveryDomain.inventory);
        final malformed = jsonDecode(
          (await _snapshot(uid, id)).serialize(),
        ) as Map<String, dynamic>;
        ((malformed['keys'] as List).first as Map<String, dynamic>)['key'] =
            'other-key';
        malformed.remove('checksum');
        malformed['checksum'] = _crc32(_canonical(malformed));
        progress.records[id.value] = _canonical(malformed);
        inventory.records[id.value] = (await _snapshot(
          uid,
          id,
          RecoveryDomain.inventory,
        )).serialize();

        final rejected = await _deleter(
          uid,
          RecoveryDomain.progress,
          progress,
        ).prepareDeletion(id);
        expect(
          rejected.status,
          PlayerSyncRawSnapshotDeletionStatus.recordNotVerified,
        );
        expect(progress.deletedIds, isEmpty);
        expect(inventory.records, contains(id.value));
        expect(inventory.deletedIds, isEmpty);
      },
    );

    test('keeps local and authenticated records isolated', () async {
      const localIdentity = PlayerIdentitySnapshot(
        status: PlayerIdentityStatus.unauthenticated,
      );
      final localStore = _Store('local', RecoveryDomain.progress);
      final localId = RecoveryRecordId('same-id');
      localStore.records[localId.value] = (await _localSnapshot(localId))
          .serialize();
      final prepared = await PlayerSyncRawSnapshotDeleter(
        identity: localIdentity,
        domain: RecoveryDomain.progress,
        recoveryStore: localStore,
      ).prepareDeletion(localId);
      expect(prepared.status, PlayerSyncRawSnapshotDeletionStatus.prepared);
      expect(
        (await _deleter(
          uid,
          RecoveryDomain.progress,
          localStore,
        ).prepareDeletion(localId)).status,
        PlayerSyncRawSnapshotDeletionStatus.storeScopeMismatch,
      );
    });

    test('requires confirmation and rejects changed record after preparation', () async {
      final store = _Store(uid, RecoveryDomain.progress);
      store.records[id.value] = (await _snapshot(uid, id)).serialize();
      final deleter = _deleter(uid, RecoveryDomain.progress, store);
      final prepared = await deleter.prepareDeletion(id);
      expect(
        (await deleter.confirmAndDelete(
          prepared.confirmation!,
          confirmed: false,
        )).status,
        PlayerSyncRawSnapshotDeletionStatus.notConfirmed,
      );
      store.records[id.value] =
          '${(await _snapshot(uid, id, RecoveryDomain.progress)).serialize()} ';
      expect(
        (await deleter.confirmAndDelete(
          prepared.confirmation!,
          confirmed: true,
        )).status,
        PlayerSyncRawSnapshotDeletionStatus.staleConfirmation,
      );
      expect(store.deletedIds, isEmpty);
    });

    test(
      'returns safe typed outcomes for delete and read-back failures',
      () async {
        final falseStore = _Store(uid, RecoveryDomain.progress)
          ..deleteReturnsFalse = true;
        falseStore.records[id.value] = (await _snapshot(uid, id)).serialize();
        var deleter = _deleter(uid, RecoveryDomain.progress, falseStore);
        var prepared = await deleter.prepareDeletion(id);
        expect(
          (await deleter.confirmAndDelete(
            prepared.confirmation!,
            confirmed: true,
          )).status,
          PlayerSyncRawSnapshotDeletionStatus.notFound,
        );

        final throwingStore = _Store(uid, RecoveryDomain.progress)
          ..deleteThrows = true;
        throwingStore.records[id.value] = (await _snapshot(
          uid,
          id,
        )).serialize();
        deleter = _deleter(uid, RecoveryDomain.progress, throwingStore);
        prepared = await deleter.prepareDeletion(id);
        expect(
          (await deleter.confirmAndDelete(
            prepared.confirmation!,
            confirmed: true,
          )).status,
          PlayerSyncRawSnapshotDeletionStatus.deleteFailed,
        );

        final remainingStore = _Store(uid, RecoveryDomain.progress)
          ..retainOnDelete = true;
        remainingStore.records[id.value] = (await _snapshot(
          uid,
          id,
        )).serialize();
        deleter = _deleter(uid, RecoveryDomain.progress, remainingStore);
        prepared = await deleter.prepareDeletion(id);
        expect(
          (await deleter.confirmAndDelete(
            prepared.confirmation!,
            confirmed: true,
          )).status,
          PlayerSyncRawSnapshotDeletionStatus.recordStillExists,
        );

        final readBackStore = _Store(uid, RecoveryDomain.progress)
          ..failReadAt = 3;
        readBackStore.records[id.value] = (await _snapshot(
          uid,
          id,
        )).serialize();
        deleter = _deleter(uid, RecoveryDomain.progress, readBackStore);
        prepared = await deleter.prepareDeletion(id);
        expect(
          (await deleter.confirmAndDelete(
            prepared.confirmation!,
            confirmed: true,
          )).status,
          PlayerSyncRawSnapshotDeletionStatus.readBackFailed,
        );
        expect(
          '$prepared ${prepared.confirmation}',
          isNot(contains('payload-secret')),
        );
      },
    );
  });
}

PlayerSyncRawSnapshotDeleter _deleter(
  String uid,
  RecoveryDomain domain,
  _Store store,
) => PlayerSyncRawSnapshotDeleter(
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
  RecoveryRecordId id, [
  RecoveryDomain domain = RecoveryDomain.progress,
]) async => (await PlayerSyncRawSnapshotCapture(
  identity: _identity(uid),
).capture(domain: domain, recordId: id)).snapshot!;

Future<PlayerSyncRawSnapshot> _localSnapshot(RecoveryRecordId id) async =>
    (await PlayerSyncRawSnapshotCapture(
      identity: const PlayerIdentitySnapshot(
        status: PlayerIdentityStatus.unauthenticated,
      ),
    ).capture(domain: RecoveryDomain.progress, recordId: id)).snapshot!;

String _corruptChecksum(String value) {
  final decoded = jsonDecode(value) as Map<String, dynamic>;
  decoded['checksum'] = 'corrupt';
  return jsonEncode(decoded);
}

String _canonical(Object? value) => jsonEncode(_sortJson(value));

Object? _sortJson(Object? value) {
  if (value is Map<String, dynamic>) {
    final keys = value.keys.toList()..sort();
    return {for (final key in keys) key: _sortJson(value[key])};
  }
  if (value is List) return value.map(_sortJson).toList(growable: false);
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

final class _Store implements PlayerSyncRecoveryStore {
  _Store(this.playerUid, this.domain);
  @override
  final String playerUid;
  @override
  final RecoveryDomain domain;
  final Map<String, String> records = {};
  final List<String> deletedIds = [];
  int reads = 0;
  int? failReadAt;
  bool deleteReturnsFalse = false;
  bool deleteThrows = false;
  bool retainOnDelete = false;
  @override
  Future<void> save(RecoveryRecordId id, String opaqueRecord) async =>
      records[id.value] = opaqueRecord;
  @override
  Future<String?> read(RecoveryRecordId id) async {
    reads++;
    if (reads == failReadAt) throw StateError('payload-secret');
    return records[id.value];
  }

  @override
  Future<List<RecoveryRecordId>> listRecordIds() async =>
      records.keys.map(RecoveryRecordId.new).toList();
  @override
  Future<bool> delete(RecoveryRecordId id) async {
    deletedIds.add(id.value);
    if (deleteThrows) throw StateError('payload-secret');
    if (deleteReturnsFalse) return false;
    if (!retainOnDelete) records.remove(id.value);
    return true;
  }
}
