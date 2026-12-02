import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'account_scoped_preferences.dart';
import 'cosmetics_ownership_store.dart';
import 'local_data_preflight.dart' show SurvivalKeys;
import 'player_identity.dart';
import 'player_statistics.dart';
import 'player_sync_contracts.dart';
import 'player_sync_mappers.dart';
import 'player_sync_recovery_storage.dart';
import 'skins.dart';

enum PlayerSyncBackupStatus {
  verified,
  alreadyExists,
  identityMismatch,
  domainMismatch,
  invalidSnapshot,
  serializationFailure,
  sourceReadFailure,
  storageFailure,
  readBackFailure,
  verificationFailure,
}

class PlayerSyncBackupResult {
  const PlayerSyncBackupResult({
    required this.status,
    required this.recordId,
    this.verificationFailure,
  });

  final PlayerSyncBackupStatus status;
  final RecoveryRecordId recordId;
  final PlayerSyncBackupVerificationFailure? verificationFailure;

  bool get isVerified => status == PlayerSyncBackupStatus.verified;
}

enum PlayerSyncBackupVerificationFailure {
  malformedEnvelope,
  missingRequiredField,
  unsupportedVersion,
  identityMismatch,
  domainMismatch,
  recordIdMismatch,
  invalidSnapshot,
  checksumMismatch,
  snapshotMismatch,
}

class PlayerSyncBackupVerificationResult {
  const PlayerSyncBackupVerificationResult._(this.envelope, this.failure);

  final PlayerSyncBackupEnvelope? envelope;
  final PlayerSyncBackupVerificationFailure? failure;

  bool get isVerified => envelope != null && failure == null;

  factory PlayerSyncBackupVerificationResult.verified(
    PlayerSyncBackupEnvelope envelope,
  ) => PlayerSyncBackupVerificationResult._(envelope, null);

  factory PlayerSyncBackupVerificationResult.failed(
    PlayerSyncBackupVerificationFailure failure,
  ) => PlayerSyncBackupVerificationResult._(null, failure);
}

/// Versioned local envelope around one canonical Progress or Inventory DTO.
/// Its checksum detects accidental corruption; it is not an authenticity proof.
class PlayerSyncBackupEnvelope {
  const PlayerSyncBackupEnvelope({
    required this.version,
    required this.uid,
    required this.domain,
    required this.recordId,
    required this.snapshot,
    required this.checksum,
  });

  static const currentVersion = 1;

  final int version;
  final String uid;
  final RecoveryDomain domain;
  final RecoveryRecordId recordId;
  final Map<String, Object?> snapshot;
  final String checksum;

  static String encode({
    required String uid,
    required RecoveryDomain domain,
    required RecoveryRecordId recordId,
    required Map<String, Object?> snapshot,
  }) {
    final unsigned = <String, Object?>{
      'version': currentVersion,
      'uid': uid,
      'domain': domain.name,
      'recordId': recordId.value,
      'snapshot': snapshot,
    };
    final checksum = _crc32(_canonicalJson(unsigned));
    return _canonicalJson({...unsigned, 'checksum': checksum});
  }
}

/// Validates an envelope independently of storage and enforces its binding.
abstract final class PlayerSyncBackupVerifier {
  static const _requiredFields = {
    'version',
    'uid',
    'domain',
    'recordId',
    'snapshot',
    'checksum',
  };

  static PlayerSyncBackupVerificationResult verify({
    required String serialized,
    required String expectedUid,
    required RecoveryDomain expectedDomain,
    required RecoveryRecordId expectedRecordId,
  }) {
    Object? decoded;
    try {
      decoded = jsonDecode(serialized);
    } on FormatException {
      return _failed(PlayerSyncBackupVerificationFailure.malformedEnvelope);
    }
    final map = _stringKeyedMap(decoded);
    if (map == null) {
      return _failed(PlayerSyncBackupVerificationFailure.malformedEnvelope);
    }
    if (!_requiredFields.every(map.containsKey)) {
      return _failed(PlayerSyncBackupVerificationFailure.missingRequiredField);
    }
    if (map.keys.toSet().length != _requiredFields.length ||
        map.keys.any((key) => !_requiredFields.contains(key))) {
      return _failed(PlayerSyncBackupVerificationFailure.malformedEnvelope);
    }
    if (map['version'] != PlayerSyncBackupEnvelope.currentVersion) {
      return _failed(PlayerSyncBackupVerificationFailure.unsupportedVersion);
    }
    final uid = map['uid'];
    final domainValue = map['domain'];
    final recordIdValue = map['recordId'];
    final rawSnapshot = _stringKeyedMap(map['snapshot']);
    final checksum = map['checksum'];
    if (uid is! String ||
        domainValue is! String ||
        recordIdValue is! String ||
        rawSnapshot == null ||
        checksum is! String) {
      return _failed(PlayerSyncBackupVerificationFailure.malformedEnvelope);
    }
    if (uid != expectedUid) {
      return _failed(PlayerSyncBackupVerificationFailure.identityMismatch);
    }
    final domain = RecoveryDomain.values.where(
      (candidate) => candidate.name == domainValue,
    );
    if (domain.isEmpty || domain.single != expectedDomain) {
      return _failed(PlayerSyncBackupVerificationFailure.domainMismatch);
    }
    if (recordIdValue != expectedRecordId.value) {
      return _failed(PlayerSyncBackupVerificationFailure.recordIdMismatch);
    }
    final snapshotIsValid = switch (expectedDomain) {
      RecoveryDomain.progress =>
        PlayerSyncProgress.decode(exists: true, data: rawSnapshot).status ==
            PlayerSyncDataStatus.valid,
      RecoveryDomain.inventory =>
        PlayerSyncInventory.decode(exists: true, data: rawSnapshot).status ==
            PlayerSyncDataStatus.valid,
    };
    if (!snapshotIsValid) {
      return _failed(PlayerSyncBackupVerificationFailure.invalidSnapshot);
    }
    final unsigned = Map<String, Object?>.from(map)..remove('checksum');
    if (checksum != _crc32(_canonicalJson(unsigned))) {
      return _failed(PlayerSyncBackupVerificationFailure.checksumMismatch);
    }
    return PlayerSyncBackupVerificationResult.verified(
      PlayerSyncBackupEnvelope(
        version: PlayerSyncBackupEnvelope.currentVersion,
        uid: uid,
        domain: expectedDomain,
        recordId: expectedRecordId,
        snapshot: Map.unmodifiable(rawSnapshot),
        checksum: checksum,
      ),
    );
  }

  static PlayerSyncBackupVerificationResult _failed(
    PlayerSyncBackupVerificationFailure failure,
  ) => PlayerSyncBackupVerificationResult.failed(failure);
}

/// Creates and verifies local domain backups using already-loaded game stores.
///
/// It never loads, mutates, or normalizes a gameplay store. Inventory snapshots
/// use the canonical contract projection, not the wallet JSON or transactions.
final class PlayerSyncBackupCreator {
  PlayerSyncBackupCreator({
    required PlayerIdentitySnapshot identity,
    required this._recoveryStore,
    Future<SharedPreferences> Function()? loadPreferences,
  }) : uid = identity.requireRecoverableIdentity().id,
       _loadPreferences = loadPreferences ?? SharedPreferences.getInstance;

  final String uid;
  final PlayerSyncRecoveryStore _recoveryStore;
  final Future<SharedPreferences> Function() _loadPreferences;

  Future<PlayerSyncBackupResult> createProgress({
    required RecoveryRecordId recordId,
    required PlayerStatisticsStore statistics,
  }) async {
    if (_recoveryStore.playerUid != uid) {
      return _result(PlayerSyncBackupStatus.identityMismatch, recordId);
    }
    if (_recoveryStore.domain != RecoveryDomain.progress) {
      return _result(PlayerSyncBackupStatus.domainMismatch, recordId);
    }
    if (statistics.playerId != uid) {
      return _result(PlayerSyncBackupStatus.identityMismatch, recordId);
    }
    if (!statistics.isLoaded) {
      return _result(PlayerSyncBackupStatus.invalidSnapshot, recordId);
    }
    try {
      await statistics.flush();
    } catch (_) {
      return _result(PlayerSyncBackupStatus.sourceReadFailure, recordId);
    }

    late final int survivalBestScore;
    try {
      final preferences = await _loadPreferences();
      final key = AccountScopedPreferences(uid).key(SurvivalKeys.best);
      if (!preferences.containsKey(key)) {
        survivalBestScore = 0;
      } else {
        final value = preferences.get(key);
        if (value is! int || value < 0) {
          return _result(PlayerSyncBackupStatus.invalidSnapshot, recordId);
        }
        survivalBestScore = value;
      }
    } catch (_) {
      return _result(PlayerSyncBackupStatus.sourceReadFailure, recordId);
    }

    late final PlayerSyncProgress snapshot;
    try {
      snapshot = PlayerSyncMappers.progress(
        statistics: statistics,
        survivalBestScore: survivalBestScore,
      );
    } on PlayerSyncValidationException {
      return _result(PlayerSyncBackupStatus.invalidSnapshot, recordId);
    } on StateError {
      return _result(PlayerSyncBackupStatus.invalidSnapshot, recordId);
    }
    return _saveAndVerify(
      recordId: recordId,
      domain: RecoveryDomain.progress,
      snapshot: snapshot.toMap(),
    );
  }

  Future<PlayerSyncBackupResult> createInventory({
    required RecoveryRecordId recordId,
    required CosmeticsOwnershipStore ownershipStore,
    required SkinStore shipStore,
    required AppearanceStore appearanceStore,
  }) async {
    if (_recoveryStore.playerUid != uid) {
      return _result(PlayerSyncBackupStatus.identityMismatch, recordId);
    }
    if (_recoveryStore.domain != RecoveryDomain.inventory) {
      return _result(PlayerSyncBackupStatus.domainMismatch, recordId);
    }
    if (ownershipStore.playerId != uid ||
        shipStore.playerId != uid ||
        appearanceStore.playerId != uid) {
      return _result(PlayerSyncBackupStatus.identityMismatch, recordId);
    }
    if (!ownershipStore.isLoaded ||
        !shipStore.isLoaded ||
        !appearanceStore.isLoaded) {
      return _result(PlayerSyncBackupStatus.invalidSnapshot, recordId);
    }
    try {
      await Future.wait([
        ownershipStore.flush(),
        shipStore.flush(),
        appearanceStore.flush(),
      ]);
    } catch (_) {
      return _result(PlayerSyncBackupStatus.sourceReadFailure, recordId);
    }
    late final PlayerSyncInventory snapshot;
    try {
      snapshot = PlayerSyncMappers.inventory(
        ownershipStore: ownershipStore,
        shipStore: shipStore,
        appearanceStore: appearanceStore,
      );
    } on PlayerSyncValidationException {
      return _result(PlayerSyncBackupStatus.invalidSnapshot, recordId);
    } on StateError {
      return _result(PlayerSyncBackupStatus.invalidSnapshot, recordId);
    }
    return _saveAndVerify(
      recordId: recordId,
      domain: RecoveryDomain.inventory,
      snapshot: snapshot.toMap(),
    );
  }

  Future<PlayerSyncBackupResult> _saveAndVerify({
    required RecoveryRecordId recordId,
    required RecoveryDomain domain,
    required Map<String, Object?> snapshot,
  }) async {
    late final String serialized;
    try {
      serialized = PlayerSyncBackupEnvelope.encode(
        uid: uid,
        domain: domain,
        recordId: recordId,
        snapshot: snapshot,
      );
    } on FormatException {
      return _result(PlayerSyncBackupStatus.serializationFailure, recordId);
    }
    try {
      await _recoveryStore.save(recordId, serialized);
    } on RecoveryStorageException catch (error) {
      return _result(
        error.code == RecoveryStorageErrorCode.alreadyExists
            ? PlayerSyncBackupStatus.alreadyExists
            : PlayerSyncBackupStatus.storageFailure,
        recordId,
      );
    }

    late final String? readBack;
    try {
      readBack = await _recoveryStore.read(recordId);
    } on RecoveryStorageException {
      return _result(PlayerSyncBackupStatus.readBackFailure, recordId);
    }
    if (readBack == null) {
      return _result(PlayerSyncBackupStatus.readBackFailure, recordId);
    }
    final verification = PlayerSyncBackupVerifier.verify(
      serialized: readBack,
      expectedUid: uid,
      expectedDomain: domain,
      expectedRecordId: recordId,
    );
    if (!verification.isVerified) {
      return _result(
        PlayerSyncBackupStatus.verificationFailure,
        recordId,
        verificationFailure: verification.failure,
      );
    }
    if (_canonicalJson(verification.envelope!.snapshot) !=
        _canonicalJson(snapshot)) {
      return _result(
        PlayerSyncBackupStatus.verificationFailure,
        recordId,
        verificationFailure:
            PlayerSyncBackupVerificationFailure.snapshotMismatch,
      );
    }
    return _result(PlayerSyncBackupStatus.verified, recordId);
  }

  PlayerSyncBackupResult _result(
    PlayerSyncBackupStatus status,
    RecoveryRecordId recordId, {
    PlayerSyncBackupVerificationFailure? verificationFailure,
  }) => PlayerSyncBackupResult(
    status: status,
    recordId: recordId,
    verificationFailure: verificationFailure,
  );
}

String _canonicalJson(Object? value) => jsonEncode(_canonicalValue(value));

Object? _canonicalValue(Object? value) {
  if (value is Map) {
    final keys = value.keys.toList();
    if (keys.any((key) => key is! String)) {
      throw const FormatException('Backup JSON object keys must be strings.');
    }
    keys.sort((first, second) => (first as String).compareTo(second as String));
    return <String, Object?>{
      for (final key in keys) key as String: _canonicalValue(value[key]),
    };
  }
  if (value is List) return value.map(_canonicalValue).toList();
  if (value == null || value is String || value is num || value is bool) {
    return value;
  }
  throw const FormatException('Backup contains a non-JSON value.');
}

Map<String, Object?>? _stringKeyedMap(Object? value) {
  if (value is! Map) return null;
  final result = <String, Object?>{};
  for (final entry in value.entries) {
    if (entry.key is! String) return null;
    result[entry.key as String] = entry.value;
  }
  return result;
}

String _crc32(String value) {
  var crc = 0xffffffff;
  for (final byte in utf8.encode(value)) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  final result = (crc ^ 0xffffffff) & 0xffffffff;
  return result.toRadixString(16).padLeft(8, '0');
}
