import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'account_scoped_preferences.dart';
import 'player_identity.dart';

/// Recovery domains have separate key namespaces and store instances.
enum RecoveryDomain {
  progress,
  inventory;

  static RecoveryDomain parse(String value) => switch (value) {
    'progress' => RecoveryDomain.progress,
    'inventory' => RecoveryDomain.inventory,
    _ => throw ArgumentError.value(value, 'value', 'Invalid recovery domain.'),
  };
}

/// Stable identifier of a recovery record within one player/domain scope.
///
/// Identifiers are deliberately restricted so they cannot inject storage keys.
final class RecoveryRecordId {
  RecoveryRecordId(String value) : value = _validate(value);

  static final RegExp _validValue = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$',
  );

  final String value;

  static String _validate(String value) {
    if (!_validValue.hasMatch(value) || value == '.' || value == '..') {
      throw ArgumentError.value(value, 'value', 'Invalid recovery record ID.');
    }
    return value;
  }

  @override
  bool operator ==(Object other) =>
      other is RecoveryRecordId && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// Storage errors are surfaced with the operation and scope, never payloads.
enum RecoveryStorageOperation { save, read, list, delete }

class RecoveryStorageException implements Exception {
  const RecoveryStorageException({
    required this.operation,
    required this.domain,
    required this.code,
    this.recordId,
    this.cause,
  });

  final RecoveryStorageOperation operation;
  final RecoveryDomain domain;
  final RecoveryStorageErrorCode code;
  final RecoveryRecordId? recordId;
  final Object? cause;

  @override
  String toString() =>
      'RecoveryStorageException($operation, $domain, $code'
      '${recordId == null ? '' : ', $recordId'})';
}

enum RecoveryStorageErrorCode { alreadyExists, writeFailed, deleteFailed, io }

final Map<String, _RecoverySaveLock> _recoverySaveLocks = {};

/// Serializes saves for one key across store instances in this Dart isolate.
/// Entries are removed after the final queued operation releases the lock.
Future<void> _withRecoverySaveLock(
  String key,
  Future<void> Function() action,
) async {
  final lock = _recoverySaveLocks.putIfAbsent(key, _RecoverySaveLock.new);
  lock.users++;
  final previous = lock.tail;
  final release = Completer<void>();
  lock.tail = release.future;
  await previous;
  try {
    await action();
  } finally {
    release.complete();
    lock.users--;
    if (lock.users == 0 && identical(_recoverySaveLocks[key], lock)) {
      _recoverySaveLocks.remove(key);
    }
  }
}

class _RecoverySaveLock {
  Future<void> tail = Future<void>.value();
  int users = 0;
}

/// Opaque record operations scoped permanently to one player/domain.
///
/// Implementations must not parse or transform [opaqueRecord].
abstract interface class PlayerSyncRecoveryStore {
  String get playerUid;
  RecoveryDomain get domain;

  Future<void> save(RecoveryRecordId id, String opaqueRecord);
  Future<String?> read(RecoveryRecordId id);
  Future<List<RecoveryRecordId>> listRecordIds();

  /// Returns false when no record with [id] exists.
  Future<bool> delete(RecoveryRecordId id);
}

/// SharedPreferences-backed recovery store for one authenticated UID or the
/// reserved unauthenticated local scope, and exactly one domain. Construct
/// authenticated stores from the current session snapshot; use [local] only
/// for unauthenticated local records.
///
/// The instance exposes no operation that can change its UID/domain scope.
final class SharedPreferencesPlayerSyncRecoveryStore
    implements PlayerSyncRecoveryStore {
  SharedPreferencesPlayerSyncRecoveryStore({
    required PlayerIdentitySnapshot identity,
    required this.domain,
    Future<SharedPreferences> Function()? loadPreferences,
  }) : playerUid = _requireAuthenticatedUid(identity),
       _loadPreferences = loadPreferences ?? SharedPreferences.getInstance {
    if (playerUid.trim().isEmpty) {
      throw ArgumentError.value(playerUid, 'playerUid', 'Must not be empty.');
    }
  }

  /// Store for unauthenticated local recovery records, isolated from every UID.
  SharedPreferencesPlayerSyncRecoveryStore.local({
    required this.domain,
    Future<SharedPreferences> Function()? loadPreferences,
  }) : playerUid = AccountScopedPreferences.localPlayerId,
       _loadPreferences = loadPreferences ?? SharedPreferences.getInstance;

  @override
  final String playerUid;
  @override
  final RecoveryDomain domain;
  final Future<SharedPreferences> Function() _loadPreferences;

  String get _recordPrefix =>
      AccountScopedPreferences(playerUid).key('recovery_v1_${domain.name}_');

  String _key(RecoveryRecordId id) => '$_recordPrefix${id.value}';

  String _saveLockKey(RecoveryRecordId id) =>
      jsonEncode([playerUid, domain.name, id.value]);

  @override
  Future<void> save(RecoveryRecordId id, String opaqueRecord) =>
      _withRecoverySaveLock(_saveLockKey(id), () async {
        try {
          final preferences = await _loadPreferences();
          final key = _key(id);
          if (preferences.containsKey(key)) {
            throw RecoveryStorageException(
              operation: RecoveryStorageOperation.save,
              domain: domain,
              code: RecoveryStorageErrorCode.alreadyExists,
              recordId: id,
            );
          }
          if (!await preferences.setString(key, opaqueRecord)) {
            throw RecoveryStorageException(
              operation: RecoveryStorageOperation.save,
              domain: domain,
              code: RecoveryStorageErrorCode.writeFailed,
              recordId: id,
            );
          }
        } on RecoveryStorageException {
          rethrow;
        } catch (error) {
          throw RecoveryStorageException(
            operation: RecoveryStorageOperation.save,
            domain: domain,
            code: RecoveryStorageErrorCode.io,
            recordId: id,
            cause: error,
          );
        }
      });

  @override
  Future<String?> read(RecoveryRecordId id) async {
    try {
      final preferences = await _loadPreferences();
      return preferences.getString(_key(id));
    } catch (error) {
      throw RecoveryStorageException(
        operation: RecoveryStorageOperation.read,
        domain: domain,
        code: RecoveryStorageErrorCode.io,
        recordId: id,
        cause: error,
      );
    }
  }

  @override
  Future<List<RecoveryRecordId>> listRecordIds() async {
    try {
      final preferences = await _loadPreferences();
      final ids =
          preferences
              .getKeys()
              .where((key) => key.startsWith(_recordPrefix))
              .map(
                (key) => RecoveryRecordId(key.substring(_recordPrefix.length)),
              )
              .toList()
            ..sort((first, second) => first.value.compareTo(second.value));
      return List.unmodifiable(ids);
    } catch (error) {
      throw RecoveryStorageException(
        operation: RecoveryStorageOperation.list,
        domain: domain,
        code: RecoveryStorageErrorCode.io,
        cause: error,
      );
    }
  }

  @override
  Future<bool> delete(RecoveryRecordId id) async {
    try {
      final preferences = await _loadPreferences();
      final key = _key(id);
      if (!preferences.containsKey(key)) return false;
      if (!await preferences.remove(key)) {
        throw RecoveryStorageException(
          operation: RecoveryStorageOperation.delete,
          domain: domain,
          code: RecoveryStorageErrorCode.deleteFailed,
          recordId: id,
        );
      }
      return true;
    } on RecoveryStorageException {
      rethrow;
    } catch (error) {
      throw RecoveryStorageException(
        operation: RecoveryStorageOperation.delete,
        domain: domain,
        code: RecoveryStorageErrorCode.io,
        recordId: id,
        cause: error,
      );
    }
  }
}

String _requireAuthenticatedUid(PlayerIdentitySnapshot identity) {
  final uid = identity.requireRecoverableIdentity().id;
  if (uid == AccountScopedPreferences.localPlayerId) {
    throw ArgumentError.value(
      uid,
      'identity.id',
      'The reserved local scope is available only through the local store.',
    );
  }
  return uid;
}
