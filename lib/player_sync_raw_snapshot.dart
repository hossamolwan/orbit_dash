import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'account_scoped_preferences.dart';
import 'local_data_preflight.dart' show GemKeys, SurvivalKeys;
import 'player_identity.dart';
import 'player_statistics.dart';
import 'player_sync_recovery_storage.dart';
import 'skins.dart' show AppearanceStore, SkinStore;

enum PlayerSyncRawSnapshotFailure {
  invalidIdentity,
  unsupportedDomain,
  preferencesUnavailable,
  sourceReadFailed,
  unsupportedValueType,
  serializationFailed,
}

enum PlayerSyncRawSnapshotScopeKind { authenticatedUid, local }

class PlayerSyncRawSnapshotResult {
  const PlayerSyncRawSnapshotResult._({this.snapshot, this.failure});

  final PlayerSyncRawSnapshot? snapshot;
  final PlayerSyncRawSnapshotFailure? failure;
  bool get isCaptured => snapshot != null && failure == null;

  factory PlayerSyncRawSnapshotResult.captured(
    PlayerSyncRawSnapshot snapshot,
  ) => PlayerSyncRawSnapshotResult._(snapshot: snapshot);

  factory PlayerSyncRawSnapshotResult.failed(
    PlayerSyncRawSnapshotFailure failure,
  ) => PlayerSyncRawSnapshotResult._(failure: failure);
}

/// One exact raw value from the fixed source-key inventory.
final class PlayerSyncRawPreferenceValue {
  PlayerSyncRawPreferenceValue({
    required this.key,
    required this.isPresent,
    required this.runtimeTypeName,
    required Object? value,
  }) : value = _freezeValue(value);

  final String key;
  final bool isPresent;
  /// `missing`, `null`, `string`, `boolean`, `integer`, `double`, or
  /// `stringList`, reflecting the value exposed by SharedPreferences.
  final String runtimeTypeName;
  final Object? value;

  Map<String, Object?> toJson() => {
    'key': key,
    'present': isPresent,
    'type': runtimeTypeName,
    if (isPresent) 'value': value,
  };
}

/// Immutable, versioned local image of the fixed Progress or Inventory keys.
/// It is local recovery material and is not a cloud contract.
final class PlayerSyncRawSnapshot {
  PlayerSyncRawSnapshot._({
    required this.scopeId,
    required this.scopeKind,
    required this.domain,
    required this.recordId,
    required Iterable<PlayerSyncRawPreferenceValue> entries,
  }) : entries = List.unmodifiable(entries);

  static const currentVersion = 1;

  final String scopeId;
  final PlayerSyncRawSnapshotScopeKind scopeKind;
  final RecoveryDomain domain;
  final RecoveryRecordId recordId;
  final List<PlayerSyncRawPreferenceValue> entries;

  String serialize() {
    final body = _bodyJson();
    final checksum = _crc32(_canonicalJson(body));
    return _canonicalJson({...body, 'checksum': checksum});
  }

  Map<String, Object?> _bodyJson() => {
    'version': currentVersion,
    'scopeId': scopeId,
    'scopeKind': scopeKind.name,
    'domain': domain.name,
    'recordId': recordId.value,
    'keys': entries.map((entry) => entry.toJson()).toList(growable: false),
  };

  static const _keyInventory = <RecoveryDomain, List<String>>{
    RecoveryDomain.progress: [
      PlayerStatisticsStore.runsStartedKey,
      PlayerStatisticsStore.lossesKey,
      PlayerStatisticsStore.shieldAbsorptionsKey,
      PlayerStatisticsStore.bestRunKey,
      PlayerStatisticsStore.maxOrbitKey,
      SurvivalKeys.best,
      PlayerStatisticsStore.completedStagesKey,
    ],
    RecoveryDomain.inventory: [
      GemKeys.state,
      SkinStore.selectedSkinKey,
      AppearanceStore.selectedOrbitKey,
      AppearanceStore.selectedCoreKey,
      AppearanceStore.selectedTrailKey,
    ],
  };

  static List<String> keysFor(RecoveryDomain domain) =>
      List.unmodifiable(_keyInventory[domain]!);
}

enum PlayerSyncRawSnapshotVerificationFailure {
  malformed,
  checksumMismatch,
  identityMismatch,
  domainMismatch,
  recordIdMismatch,
  keyInventoryMismatch,
  invalidValue,
}

class PlayerSyncRawSnapshotVerificationResult {
  const PlayerSyncRawSnapshotVerificationResult._(this.isVerified, this.failure);

  final bool isVerified;
  final PlayerSyncRawSnapshotVerificationFailure? failure;

  factory PlayerSyncRawSnapshotVerificationResult.verified() =>
      const PlayerSyncRawSnapshotVerificationResult._(true, null);
  factory PlayerSyncRawSnapshotVerificationResult.failed(
    PlayerSyncRawSnapshotVerificationFailure failure,
  ) => PlayerSyncRawSnapshotVerificationResult._(false, failure);
}

enum PlayerSyncRawSnapshotPersistenceStatus {
  persisted,
  invalidIdentity,
  identityMismatch,
  storeScopeMismatch,
  domainMismatch,
  snapshotValidationFailed,
  alreadyExists,
  storageWriteFailed,
  readBackFailed,
  verificationFailed,
  payloadMismatch,
  serializationFailed,
}

class PlayerSyncRawSnapshotPersistenceResult {
  const PlayerSyncRawSnapshotPersistenceResult._({
    required this.status,
    this.verificationFailure,
  });

  final PlayerSyncRawSnapshotPersistenceStatus status;
  final PlayerSyncRawSnapshotVerificationFailure? verificationFailure;
  bool get isPersisted =>
      status == PlayerSyncRawSnapshotPersistenceStatus.persisted;

  factory PlayerSyncRawSnapshotPersistenceResult.of(
    PlayerSyncRawSnapshotPersistenceStatus status, {
    PlayerSyncRawSnapshotVerificationFailure? verificationFailure,
  }) => PlayerSyncRawSnapshotPersistenceResult._(
    status: status,
    verificationFailure: verificationFailure,
  );
}

/// Saves one immutable raw snapshot through the existing recovery store and
/// reports success only after a bound, checksummed read-back matches exactly.
final class PlayerSyncRawSnapshotPersister {
  const PlayerSyncRawSnapshotPersister({
    required this.identity,
    required this.recoveryStore,
  });

  final PlayerIdentitySnapshot identity;
  final PlayerSyncRecoveryStore recoveryStore;

  Future<PlayerSyncRawSnapshotPersistenceResult> persist(
    PlayerSyncRawSnapshot snapshot,
  ) async {
    final scope = _resolveScope(identity);
    if (scope == null) {
      return PlayerSyncRawSnapshotPersistenceResult.of(
        PlayerSyncRawSnapshotPersistenceStatus.invalidIdentity,
      );
    }
    if (snapshot.scopeId != scope.$1 || snapshot.scopeKind != scope.$2) {
      return PlayerSyncRawSnapshotPersistenceResult.of(
        PlayerSyncRawSnapshotPersistenceStatus.identityMismatch,
      );
    }
    if (recoveryStore.playerUid != scope.$1) {
      return PlayerSyncRawSnapshotPersistenceResult.of(
        PlayerSyncRawSnapshotPersistenceStatus.storeScopeMismatch,
      );
    }
    if (recoveryStore.domain != snapshot.domain) {
      return PlayerSyncRawSnapshotPersistenceResult.of(
        PlayerSyncRawSnapshotPersistenceStatus.domainMismatch,
      );
    }

    late final String serialized;
    try {
      serialized = snapshot.serialize();
    } on Object {
      return PlayerSyncRawSnapshotPersistenceResult.of(
        PlayerSyncRawSnapshotPersistenceStatus.serializationFailed,
      );
    }
    final inputVerification = PlayerSyncRawSnapshotVerifier.verify(
      serialized: serialized,
      identity: identity,
      domain: snapshot.domain,
      recordId: snapshot.recordId,
    );
    if (!inputVerification.isVerified) {
      return PlayerSyncRawSnapshotPersistenceResult.of(
        PlayerSyncRawSnapshotPersistenceStatus.snapshotValidationFailed,
        verificationFailure: inputVerification.failure,
      );
    }

    try {
      await recoveryStore.save(snapshot.recordId, serialized);
    } on RecoveryStorageException catch (error) {
      return PlayerSyncRawSnapshotPersistenceResult.of(
        error.code == RecoveryStorageErrorCode.alreadyExists
            ? PlayerSyncRawSnapshotPersistenceStatus.alreadyExists
            : PlayerSyncRawSnapshotPersistenceStatus.storageWriteFailed,
      );
    } catch (_) {
      return PlayerSyncRawSnapshotPersistenceResult.of(
        PlayerSyncRawSnapshotPersistenceStatus.storageWriteFailed,
      );
    }

    late final String? stored;
    try {
      stored = await recoveryStore.read(snapshot.recordId);
    } catch (_) {
      return PlayerSyncRawSnapshotPersistenceResult.of(
        PlayerSyncRawSnapshotPersistenceStatus.readBackFailed,
      );
    }
    if (stored == null) {
      return PlayerSyncRawSnapshotPersistenceResult.of(
        PlayerSyncRawSnapshotPersistenceStatus.readBackFailed,
      );
    }
    final readBackVerification = PlayerSyncRawSnapshotVerifier.verify(
      serialized: stored,
      identity: identity,
      domain: snapshot.domain,
      recordId: snapshot.recordId,
    );
    if (!readBackVerification.isVerified) {
      return PlayerSyncRawSnapshotPersistenceResult.of(
        PlayerSyncRawSnapshotPersistenceStatus.verificationFailed,
        verificationFailure: readBackVerification.failure,
      );
    }
    if (stored != serialized) {
      return PlayerSyncRawSnapshotPersistenceResult.of(
        PlayerSyncRawSnapshotPersistenceStatus.payloadMismatch,
      );
    }
    return PlayerSyncRawSnapshotPersistenceResult.of(
      PlayerSyncRawSnapshotPersistenceStatus.persisted,
    );
  }
}

abstract final class PlayerSyncRawSnapshotVerifier {
  static PlayerSyncRawSnapshotVerificationResult verify({
    required String serialized,
    required PlayerIdentitySnapshot identity,
    required RecoveryDomain domain,
    required RecoveryRecordId recordId,
  }) {
    final scope = _resolveScope(identity);
    if (scope == null) {
      return PlayerSyncRawSnapshotVerificationResult.failed(
        PlayerSyncRawSnapshotVerificationFailure.identityMismatch,
      );
    }
    Object? decoded;
    try {
      decoded = jsonDecode(serialized);
    } on FormatException {
      return PlayerSyncRawSnapshotVerificationResult.failed(
        PlayerSyncRawSnapshotVerificationFailure.malformed,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      return PlayerSyncRawSnapshotVerificationResult.failed(
        PlayerSyncRawSnapshotVerificationFailure.malformed,
      );
    }
    final map = Map<String, Object?>.from(decoded);
    const fields = {
      'version', 'scopeId', 'scopeKind', 'domain', 'recordId', 'keys', 'checksum',
    };
    if (map.keys.toSet().length != fields.length ||
        !map.keys.toSet().containsAll(fields) ||
        map['version'] != PlayerSyncRawSnapshot.currentVersion ||
        map['keys'] is! List) {
      return PlayerSyncRawSnapshotVerificationResult.failed(
        PlayerSyncRawSnapshotVerificationFailure.malformed,
      );
    }
    final checksum = map.remove('checksum');
    if (checksum is! String || checksum != _crc32(_canonicalJson(map))) {
      return PlayerSyncRawSnapshotVerificationResult.failed(
        PlayerSyncRawSnapshotVerificationFailure.checksumMismatch,
      );
    }
    if (map['scopeId'] != scope.$1 || map['scopeKind'] != scope.$2.name) {
      return PlayerSyncRawSnapshotVerificationResult.failed(
        PlayerSyncRawSnapshotVerificationFailure.identityMismatch,
      );
    }
    if (map['domain'] != domain.name) {
      return PlayerSyncRawSnapshotVerificationResult.failed(
        PlayerSyncRawSnapshotVerificationFailure.domainMismatch,
      );
    }
    if (map['recordId'] != recordId.value) {
      return PlayerSyncRawSnapshotVerificationResult.failed(
        PlayerSyncRawSnapshotVerificationFailure.recordIdMismatch,
      );
    }
    final keys = PlayerSyncRawSnapshot.keysFor(domain);
    final rawEntries = map['keys'] as List;
    if (rawEntries.length != keys.length) {
      return PlayerSyncRawSnapshotVerificationResult.failed(
        PlayerSyncRawSnapshotVerificationFailure.keyInventoryMismatch,
      );
    }
    for (var index = 0; index < rawEntries.length; index++) {
      final item = rawEntries[index];
      final expectedKey = AccountScopedPreferences(scope.$1).key(keys[index]);
      if (item is! Map<String, dynamic> || item['key'] != expectedKey) {
        return PlayerSyncRawSnapshotVerificationResult.failed(
          PlayerSyncRawSnapshotVerificationFailure.keyInventoryMismatch,
        );
      }
      final present = item['present'];
      final type = item['type'];
      if (present is! bool || type is! String ||
          !_validRawValue(type, present, item)) {
        return PlayerSyncRawSnapshotVerificationResult.failed(
          PlayerSyncRawSnapshotVerificationFailure.invalidValue,
        );
      }
    }
    return PlayerSyncRawSnapshotVerificationResult.verified();
  }
}

/// Captures only known account-scoped keys. No gameplay store is loaded.
final class PlayerSyncRawSnapshotCapture {
  PlayerSyncRawSnapshotCapture({
    required this.identity,
    Future<SharedPreferences> Function()? loadPreferences,
  }) : _loadPreferences = loadPreferences ?? SharedPreferences.getInstance;

  final PlayerIdentitySnapshot identity;
  final Future<SharedPreferences> Function() _loadPreferences;

  Future<PlayerSyncRawSnapshotResult> capture({
    required RecoveryDomain domain,
    required RecoveryRecordId recordId,
  }) async {
    final scope = _resolveScope(identity);
    if (scope == null) {
      return PlayerSyncRawSnapshotResult.failed(
        PlayerSyncRawSnapshotFailure.invalidIdentity,
      );
    }
    late final SharedPreferences preferences;
    try {
      preferences = await _loadPreferences();
    } catch (_) {
      return PlayerSyncRawSnapshotResult.failed(
        PlayerSyncRawSnapshotFailure.preferencesUnavailable,
      );
    }
    try {
      final keys = AccountScopedPreferences(scope.$1);
      final storedKeys = preferences.getKeys();
      final entries = <PlayerSyncRawPreferenceValue>[];
      for (final sourceKey in PlayerSyncRawSnapshot.keysFor(domain)) {
        final fullKey = keys.key(sourceKey);
        final present = storedKeys.contains(fullKey);
        final rawValue = present ? preferences.get(fullKey) : null;
        final type = present ? _runtimeType(rawValue) : 'missing';
        if (type == null) {
          return PlayerSyncRawSnapshotResult.failed(
            PlayerSyncRawSnapshotFailure.unsupportedValueType,
          );
        }
        entries.add(
          PlayerSyncRawPreferenceValue(
            key: fullKey,
            isPresent: present,
            runtimeTypeName: type,
            value: rawValue,
          ),
        );
      }
      final snapshot = PlayerSyncRawSnapshot._(
        scopeId: scope.$1,
        scopeKind: scope.$2,
        domain: domain,
        recordId: recordId,
        entries: entries,
      );
      try {
        snapshot.serialize(); // Ensure the complete captured image is encodable.
      } on Object {
        return PlayerSyncRawSnapshotResult.failed(
          PlayerSyncRawSnapshotFailure.serializationFailed,
        );
      }
      return PlayerSyncRawSnapshotResult.captured(snapshot);
    } on _UnsupportedRawValue {
      return PlayerSyncRawSnapshotResult.failed(
        PlayerSyncRawSnapshotFailure.unsupportedValueType,
      );
    } on FormatException {
      return PlayerSyncRawSnapshotResult.failed(
        PlayerSyncRawSnapshotFailure.serializationFailed,
      );
    } catch (_) {
      return PlayerSyncRawSnapshotResult.failed(
        PlayerSyncRawSnapshotFailure.sourceReadFailed,
      );
    }
  }
}

(String, PlayerSyncRawSnapshotScopeKind)? _resolveScope(
  PlayerIdentitySnapshot identity,
) {
  if (identity.status == PlayerIdentityStatus.unauthenticated &&
      identity.identity == null) {
    return (
      AccountScopedPreferences.localPlayerId,
      PlayerSyncRawSnapshotScopeKind.local,
    );
  }
  if (!identity.isAuthenticated) return null;
  final uid = identity.identity!.id;
  if (uid.trim().isEmpty || uid == AccountScopedPreferences.localPlayerId) {
    return null;
  }
  return (uid, PlayerSyncRawSnapshotScopeKind.authenticatedUid);
}

String? _runtimeType(Object? value) {
  if (value == null) return 'null';
  if (value is String) return 'string';
  if (value is bool) return 'boolean';
  if (value is int) return 'integer';
  if (value is double) return 'double';
  if (value is List<String>) return 'stringList';
  return null;
}

bool _validRawValue(String type, bool present, Map<String, dynamic> item) {
  if (!present) return type == 'missing' && !item.containsKey('value');
  if (!item.containsKey('value')) return false;
  final value = item['value'];
  return switch (type) {
    'null' => value == null,
    'string' => value is String,
    'boolean' => value is bool,
    'integer' => value is int,
    'double' => value is double,
    'stringList' => value is List && value.every((element) => element is String),
    _ => false,
  };
}

Object? _freezeValue(Object? value) {
  if (value == null ||
      value is String ||
      value is bool ||
      value is int ||
      value is double) {
    return value;
  }
  if (value is List<String>) {
    return List<String>.unmodifiable(value);
  }
  throw _UnsupportedRawValue();
}

final class _UnsupportedRawValue implements Exception {}

String _canonicalJson(Object? value) => jsonEncode(_sortJson(value));

Object? _sortJson(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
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
