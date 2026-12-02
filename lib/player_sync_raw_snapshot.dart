import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'account_scoped_preferences.dart';
import 'cosmetics_ownership_store.dart';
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

/// Opaque identity binding for catalog metadata. It exposes scope kind but
/// never the UID, and lets downstream pure evaluators match the catalog to the
/// identity snapshot without inspecting storage again.
final class PlayerSyncRawSnapshotScopeBinding {
  const PlayerSyncRawSnapshotScopeBinding._(this._scopeId, this.scopeKind);

  final String _scopeId;
  final PlayerSyncRawSnapshotScopeKind scopeKind;

  static PlayerSyncRawSnapshotScopeBinding? forIdentity(
    PlayerIdentitySnapshot identity,
  ) {
    final scope = _resolveScope(identity);
    if (scope == null) return null;
    return PlayerSyncRawSnapshotScopeBinding._(scope.$1, scope.$2);
  }

  bool matches(PlayerIdentitySnapshot identity) {
    final other = forIdentity(identity);
    return other != null &&
        _scopeId == other._scopeId &&
        scopeKind == other.scopeKind;
  }
}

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
      CosmeticsOwnershipStore.stateKey,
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
  const PlayerSyncRawSnapshotVerificationResult._(
    this.isVerified,
    this.failure, {
    this.snapshotVersion,
    this.scopeKind,
  });

  final bool isVerified;
  final PlayerSyncRawSnapshotVerificationFailure? failure;
  final int? snapshotVersion;
  final PlayerSyncRawSnapshotScopeKind? scopeKind;

  factory PlayerSyncRawSnapshotVerificationResult.verified({
    int? snapshotVersion,
    PlayerSyncRawSnapshotScopeKind? scopeKind,
  }) => PlayerSyncRawSnapshotVerificationResult._(
    true,
    null,
    snapshotVersion: snapshotVersion,
    scopeKind: scopeKind,
  );
  factory PlayerSyncRawSnapshotVerificationResult.failed(
    PlayerSyncRawSnapshotVerificationFailure failure,
  ) => PlayerSyncRawSnapshotVerificationResult._(false, failure);
}

enum PlayerSyncRawSnapshotCatalogStatus {
  complete,
  invalidIdentity,
  storeScopeMismatch,
  domainMismatch,
  discoveryFailed,
}

enum PlayerSyncRawSnapshotInspectionStatus {
  verified,
  corrupted,
  invalid,
  unreadable,
}

enum PlayerSyncRawSnapshotInspectionFailure {
  checksumMismatch,
  malformedEnvelope,
  identityMismatch,
  domainMismatch,
  recordIdMismatch,
  keyInventoryMismatch,
  invalidMetadata,
  readFailed,
  missingAfterDiscovery,
}

/// Safe, payload-free metadata for one Recovery Storage record.
final class PlayerSyncRawSnapshotInspection {
  const PlayerSyncRawSnapshotInspection({
    required this.recordId,
    required this.expectedDomain,
    required this.status,
    this.failure,
    this.snapshotVersion,
    this.scopeKind,
  });

  final RecoveryRecordId recordId;
  final RecoveryDomain expectedDomain;
  final PlayerSyncRawSnapshotInspectionStatus status;
  final PlayerSyncRawSnapshotInspectionFailure? failure;

  /// Populated only after the complete envelope passes verification.
  final int? snapshotVersion;
  final PlayerSyncRawSnapshotScopeKind? scopeKind;
}

/// Immutable catalog outcome. A completed catalog may contain invalid or
/// unreadable records; discovery failures are represented at operation level.
final class PlayerSyncRawSnapshotCatalogResult {
  PlayerSyncRawSnapshotCatalogResult({
    required this.domain,
    required this.status,
    required Iterable<PlayerSyncRawSnapshotInspection> records,
    this.scopeKind,
    this.scopeBinding,
  }) : records = List.unmodifiable(records);

  final RecoveryDomain domain;
  final PlayerSyncRawSnapshotCatalogStatus status;

  /// Present when catalog validation resolved the authenticated/local scope.
  final PlayerSyncRawSnapshotScopeKind? scopeKind;
  final PlayerSyncRawSnapshotScopeBinding? scopeBinding;
  final List<PlayerSyncRawSnapshotInspection> records;
  bool get isComplete => status == PlayerSyncRawSnapshotCatalogStatus.complete;
}

/// Read-only discovery and independent inspection within one supplied
/// identity/domain-bound recovery store.
final class PlayerSyncRawSnapshotCatalog {
  const PlayerSyncRawSnapshotCatalog({
    required this.identity,
    required this.domain,
    required this.recoveryStore,
  });

  final PlayerIdentitySnapshot identity;
  final RecoveryDomain domain;
  final PlayerSyncRecoveryStore recoveryStore;

  Future<PlayerSyncRawSnapshotCatalogResult> inspect() async {
    final scope = _resolveScope(identity);
    if (scope == null) {
      return _catalogResult(PlayerSyncRawSnapshotCatalogStatus.invalidIdentity);
    }
    if (recoveryStore.playerUid != scope.$1) {
      return _catalogResult(
        PlayerSyncRawSnapshotCatalogStatus.storeScopeMismatch,
        scopeKind: scope.$2,
        scopeBinding: PlayerSyncRawSnapshotScopeBinding._(scope.$1, scope.$2),
      );
    }
    if (recoveryStore.domain != domain) {
      return _catalogResult(
        PlayerSyncRawSnapshotCatalogStatus.domainMismatch,
        scopeKind: scope.$2,
        scopeBinding: PlayerSyncRawSnapshotScopeBinding._(scope.$1, scope.$2),
      );
    }

    late final List<RecoveryRecordId> recordIds;
    try {
      recordIds = await recoveryStore.listRecordIds();
    } catch (_) {
      return _catalogResult(
        PlayerSyncRawSnapshotCatalogStatus.discoveryFailed,
        scopeKind: scope.$2,
        scopeBinding: PlayerSyncRawSnapshotScopeBinding._(scope.$1, scope.$2),
      );
    }
    final orderedIds = recordIds.toList()
      ..sort((first, second) => first.value.compareTo(second.value));
    final inspections = <PlayerSyncRawSnapshotInspection>[];
    for (final recordId in orderedIds) {
      inspections.add(await _inspectRecord(recordId));
    }
    return PlayerSyncRawSnapshotCatalogResult(
      domain: domain,
      status: PlayerSyncRawSnapshotCatalogStatus.complete,
      scopeKind: scope.$2,
      scopeBinding: PlayerSyncRawSnapshotScopeBinding._(scope.$1, scope.$2),
      records: inspections,
    );
  }

  Future<PlayerSyncRawSnapshotInspection> _inspectRecord(
    RecoveryRecordId recordId,
  ) async {
    late final String? serialized;
    try {
      serialized = await recoveryStore.read(recordId);
    } catch (_) {
      return PlayerSyncRawSnapshotInspection(
        recordId: recordId,
        expectedDomain: domain,
        status: PlayerSyncRawSnapshotInspectionStatus.unreadable,
        failure: PlayerSyncRawSnapshotInspectionFailure.readFailed,
      );
    }
    if (serialized == null) {
      return PlayerSyncRawSnapshotInspection(
        recordId: recordId,
        expectedDomain: domain,
        status: PlayerSyncRawSnapshotInspectionStatus.unreadable,
        failure: PlayerSyncRawSnapshotInspectionFailure.missingAfterDiscovery,
      );
    }

    late final PlayerSyncRawSnapshotVerificationResult verification;
    try {
      verification = PlayerSyncRawSnapshotVerifier.verify(
        serialized: serialized,
        identity: identity,
        domain: domain,
        recordId: recordId,
      );
    } catch (_) {
      return PlayerSyncRawSnapshotInspection(
        recordId: recordId,
        expectedDomain: domain,
        status: PlayerSyncRawSnapshotInspectionStatus.invalid,
        failure: PlayerSyncRawSnapshotInspectionFailure.malformedEnvelope,
      );
    }
    if (verification.isVerified) {
      return PlayerSyncRawSnapshotInspection(
        recordId: recordId,
        expectedDomain: domain,
        status: PlayerSyncRawSnapshotInspectionStatus.verified,
        snapshotVersion: verification.snapshotVersion,
        scopeKind: verification.scopeKind,
      );
    }
    final failure = _inspectionFailure(verification.failure!);
    return PlayerSyncRawSnapshotInspection(
      recordId: recordId,
      expectedDomain: domain,
      status:
          verification.failure ==
              PlayerSyncRawSnapshotVerificationFailure.checksumMismatch
          ? PlayerSyncRawSnapshotInspectionStatus.corrupted
          : PlayerSyncRawSnapshotInspectionStatus.invalid,
      failure: failure,
    );
  }

  PlayerSyncRawSnapshotCatalogResult _catalogResult(
    PlayerSyncRawSnapshotCatalogStatus status, {
    PlayerSyncRawSnapshotScopeKind? scopeKind,
    PlayerSyncRawSnapshotScopeBinding? scopeBinding,
  }) => PlayerSyncRawSnapshotCatalogResult(
    domain: domain,
    status: status,
    scopeKind: scopeKind,
    scopeBinding: scopeBinding,
    records: const [],
  );
}

enum PlayerSyncRawSnapshotDeletionStatus {
  prepared,
  deletedAndVerified,
  invalidIdentity,
  storeScopeMismatch,
  domainMismatch,
  notFound,
  readFailed,
  recordNotVerified,
  staleConfirmation,
  notConfirmed,
  deleteFailed,
  readBackFailed,
  recordStillExists,
}

/// Opaque, single-record confirmation produced only after a verified read.
/// The serialized payload is private and is never included in result text.
final class PlayerSyncRawSnapshotDeletionConfirmation {
  const PlayerSyncRawSnapshotDeletionConfirmation._(
    this._recordId,
    this._serialized,
    this._scopeId,
    this._scopeKind,
    this._domain,
  );

  final RecoveryRecordId _recordId;
  final String _serialized;
  final String _scopeId;
  final PlayerSyncRawSnapshotScopeKind _scopeKind;
  final RecoveryDomain _domain;
}

final class PlayerSyncRawSnapshotDeletionResult {
  const PlayerSyncRawSnapshotDeletionResult._({
    required this.status,
    this.confirmation,
    this.verificationFailure,
  });

  final PlayerSyncRawSnapshotDeletionStatus status;
  final PlayerSyncRawSnapshotDeletionConfirmation? confirmation;
  final PlayerSyncRawSnapshotVerificationFailure? verificationFailure;
  bool get isDeletedAndVerified =>
      status == PlayerSyncRawSnapshotDeletionStatus.deletedAndVerified;

  factory PlayerSyncRawSnapshotDeletionResult._of(
    PlayerSyncRawSnapshotDeletionStatus status, {
    PlayerSyncRawSnapshotDeletionConfirmation? confirmation,
    PlayerSyncRawSnapshotVerificationFailure? verificationFailure,
  }) => PlayerSyncRawSnapshotDeletionResult._(
    status: status,
    confirmation: confirmation,
    verificationFailure: verificationFailure,
  );
}

/// Deliberate two-step deletion for one verified raw snapshot.
/// Preparation is advisory only; confirmation rereads and verifies the exact
/// same serialized record immediately before calling the scoped store delete.
final class PlayerSyncRawSnapshotDeleter {
  const PlayerSyncRawSnapshotDeleter({
    required this.identity,
    required this.domain,
    required this.recoveryStore,
  });

  final PlayerIdentitySnapshot identity;
  final RecoveryDomain domain;
  final PlayerSyncRecoveryStore recoveryStore;

  Future<PlayerSyncRawSnapshotDeletionResult> prepareDeletion(
    RecoveryRecordId recordId,
  ) async {
    final status = _scopeStatus();
    if (status != null) return _result(status);
    late final String? serialized;
    try {
      serialized = await recoveryStore.read(recordId);
    } catch (_) {
      return _result(PlayerSyncRawSnapshotDeletionStatus.readFailed);
    }
    if (serialized == null) {
      return _result(PlayerSyncRawSnapshotDeletionStatus.notFound);
    }
    final verification = _verify(serialized, recordId);
    if (!verification.isVerified) {
      return _result(
        PlayerSyncRawSnapshotDeletionStatus.recordNotVerified,
        verificationFailure: verification.failure,
      );
    }
    final scope = _resolveScope(identity)!;
    return _result(
      PlayerSyncRawSnapshotDeletionStatus.prepared,
      confirmation: PlayerSyncRawSnapshotDeletionConfirmation._(
        recordId,
        serialized,
        scope.$1,
        scope.$2,
        domain,
      ),
    );
  }

  Future<PlayerSyncRawSnapshotDeletionResult> confirmAndDelete(
    PlayerSyncRawSnapshotDeletionConfirmation confirmation, {
    required bool confirmed,
  }) async {
    final status = _scopeStatus();
    if (status != null) return _result(status);
    if (!confirmed) {
      return _result(PlayerSyncRawSnapshotDeletionStatus.notConfirmed);
    }
    final scope = _resolveScope(identity)!;
    if (confirmation._scopeId != scope.$1 ||
        confirmation._scopeKind != scope.$2 ||
        confirmation._domain != domain) {
      return _result(PlayerSyncRawSnapshotDeletionStatus.staleConfirmation);
    }

    late final String? current;
    try {
      current = await recoveryStore.read(confirmation._recordId);
    } catch (_) {
      return _result(PlayerSyncRawSnapshotDeletionStatus.readFailed);
    }
    if (current == null) {
      return _result(PlayerSyncRawSnapshotDeletionStatus.notFound);
    }
    if (current != confirmation._serialized) {
      return _result(PlayerSyncRawSnapshotDeletionStatus.staleConfirmation);
    }
    final verification = _verify(current, confirmation._recordId);
    if (!verification.isVerified) {
      return _result(
        PlayerSyncRawSnapshotDeletionStatus.recordNotVerified,
        verificationFailure: verification.failure,
      );
    }
    try {
      if (!await recoveryStore.delete(confirmation._recordId)) {
        return _result(PlayerSyncRawSnapshotDeletionStatus.notFound);
      }
    } catch (_) {
      return _result(PlayerSyncRawSnapshotDeletionStatus.deleteFailed);
    }
    late final String? afterDelete;
    try {
      afterDelete = await recoveryStore.read(confirmation._recordId);
    } catch (_) {
      return _result(PlayerSyncRawSnapshotDeletionStatus.readBackFailed);
    }
    if (afterDelete != null) {
      return _result(PlayerSyncRawSnapshotDeletionStatus.recordStillExists);
    }
    return _result(PlayerSyncRawSnapshotDeletionStatus.deletedAndVerified);
  }

  PlayerSyncRawSnapshotVerificationResult _verify(
    String serialized,
    RecoveryRecordId recordId,
  ) => PlayerSyncRawSnapshotVerifier.verify(
    serialized: serialized,
    identity: identity,
    domain: domain,
    recordId: recordId,
  );

  PlayerSyncRawSnapshotDeletionStatus? _scopeStatus() {
    final scope = _resolveScope(identity);
    if (scope == null) {
      return PlayerSyncRawSnapshotDeletionStatus.invalidIdentity;
    }
    if (recoveryStore.playerUid != scope.$1) {
      return PlayerSyncRawSnapshotDeletionStatus.storeScopeMismatch;
    }
    if (recoveryStore.domain != domain) {
      return PlayerSyncRawSnapshotDeletionStatus.domainMismatch;
    }
    return null;
  }

  PlayerSyncRawSnapshotDeletionResult _result(
    PlayerSyncRawSnapshotDeletionStatus status, {
    PlayerSyncRawSnapshotDeletionConfirmation? confirmation,
    PlayerSyncRawSnapshotVerificationFailure? verificationFailure,
  }) => PlayerSyncRawSnapshotDeletionResult._of(
    status,
    confirmation: confirmation,
    verificationFailure: verificationFailure,
  );
}

PlayerSyncRawSnapshotInspectionFailure _inspectionFailure(
  PlayerSyncRawSnapshotVerificationFailure failure,
) => switch (failure) {
  PlayerSyncRawSnapshotVerificationFailure.malformed =>
    PlayerSyncRawSnapshotInspectionFailure.malformedEnvelope,
  PlayerSyncRawSnapshotVerificationFailure.checksumMismatch =>
    PlayerSyncRawSnapshotInspectionFailure.checksumMismatch,
  PlayerSyncRawSnapshotVerificationFailure.identityMismatch =>
    PlayerSyncRawSnapshotInspectionFailure.identityMismatch,
  PlayerSyncRawSnapshotVerificationFailure.domainMismatch =>
    PlayerSyncRawSnapshotInspectionFailure.domainMismatch,
  PlayerSyncRawSnapshotVerificationFailure.recordIdMismatch =>
    PlayerSyncRawSnapshotInspectionFailure.recordIdMismatch,
  PlayerSyncRawSnapshotVerificationFailure.keyInventoryMismatch =>
    PlayerSyncRawSnapshotInspectionFailure.keyInventoryMismatch,
  PlayerSyncRawSnapshotVerificationFailure.invalidValue =>
    PlayerSyncRawSnapshotInspectionFailure.invalidMetadata,
};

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
      'version',
      'scopeId',
      'scopeKind',
      'domain',
      'recordId',
      'keys',
      'checksum',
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
      final expectedEntryFields = <String>{'key', 'present', 'type'};
      if (present == true) expectedEntryFields.add('value');
      if (item.keys.toSet().length != expectedEntryFields.length ||
          !item.keys.toSet().containsAll(expectedEntryFields) ||
          present is! bool ||
          type is! String ||
          !_validRawValue(type, present, item)) {
        return PlayerSyncRawSnapshotVerificationResult.failed(
          PlayerSyncRawSnapshotVerificationFailure.invalidValue,
        );
      }
    }
    return PlayerSyncRawSnapshotVerificationResult.verified(
      snapshotVersion: map['version'] as int,
      scopeKind: scope.$2,
    );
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
        snapshot
            .serialize(); // Ensure the complete captured image is encodable.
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
    'stringList' =>
      value is List && value.every((element) => element is String),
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
