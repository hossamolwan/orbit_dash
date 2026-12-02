import 'data/player/player_sync_write.dart';
import 'player_sync_contracts.dart';
import 'player_sync_reconciliation.dart';

/// Cloud Inventory synchronization is deliberately opt-in until Firebase
/// Security Rules and App Check are configured and verified.
abstract final class CloudInventorySyncConfig {
  static const enabled = false;
}

enum CloudInventorySyncStatus {
  disabled,
  synchronized,
  noChanges,
  cloudMissingUnsafeToBootstrap,
  invalidCloudData,
  identityChanged,
  staleRevision,
  failed,
}

class CloudInventorySyncResult {
  const CloudInventorySyncResult({
    required this.status,
    this.revision,
    this.didWrite = false,
  });

  final CloudInventorySyncStatus status;
  final int? revision;
  final bool didWrite;

  bool get isSuccessful =>
      status == CloudInventorySyncStatus.synchronized ||
      status == CloudInventorySyncStatus.noChanges;
}

/// Synchronizes cosmetic catalog IDs and equipped preferences only.
/// This service never applies cloud ownership to local gameplay stores.
class CloudInventorySyncService {
  CloudInventorySyncService({
    required PlayerSyncRepository repository,
    required String uid,
    required bool Function(String uid) isAuthenticatedForUid,
    bool enabled = CloudInventorySyncConfig.enabled,
    int staleRevisionRetries = 1,
  }) : _repository = repository,
       _uid = uid,
       _isAuthenticatedForUid = isAuthenticatedForUid,
       _enabled = enabled,
       _staleRevisionRetries = staleRevisionRetries {
    if (uid.isEmpty) throw ArgumentError.value(uid, 'uid', 'Must not be empty');
    if (staleRevisionRetries < 0 || staleRevisionRetries > 2) {
      throw ArgumentError.value(
        staleRevisionRetries,
        'staleRevisionRetries',
        'Must be between 0 and 2',
      );
    }
  }

  final PlayerSyncRepository _repository;
  final String _uid;
  final bool Function(String uid) _isAuthenticatedForUid;
  final bool _enabled;
  final int _staleRevisionRetries;

  bool get isEnabled => _enabled;

  Future<CloudInventorySyncResult> sync({
    required PlayerSyncInventory localInventory,
    required bool canBootstrapCloud,
  }) async {
    if (!_enabled) {
      return const CloudInventorySyncResult(
        status: CloudInventorySyncStatus.disabled,
      );
    }
    if (!_isAuthenticatedForUid(_uid)) {
      return const CloudInventorySyncResult(
        status: CloudInventorySyncStatus.identityChanged,
      );
    }

    var staleAttempts = 0;
    while (true) {
      PlayerSyncCloudSnapshot<PlayerSyncInventory> cloud;
      try {
        cloud = await _repository.loadSyncInventory();
      } catch (error) {
        if (!_isAuthenticatedForUid(_uid)) {
          return const CloudInventorySyncResult(
            status: CloudInventorySyncStatus.identityChanged,
          );
        }
        if (error is PlayerSyncWriteException &&
            error.failure == PlayerSyncWriteFailure.invalidStoredData) {
          return const CloudInventorySyncResult(
            status: CloudInventorySyncStatus.invalidCloudData,
          );
        }
        return const CloudInventorySyncResult(
          status: CloudInventorySyncStatus.failed,
        );
      }

      if (!_isAuthenticatedForUid(_uid)) {
        return const CloudInventorySyncResult(
          status: CloudInventorySyncStatus.identityChanged,
        );
      }

      if (cloud.value == null && !canBootstrapCloud) {
        return CloudInventorySyncResult(
          status: CloudInventorySyncStatus.cloudMissingUnsafeToBootstrap,
          revision: cloud.revision,
        );
      }

      final reconciliation = reconcilePlayerSyncInventory(
        local: PlayerSyncDecodeResult<PlayerSyncInventory>.valid(
          localInventory,
        ),
        cloud: cloud.value == null
            ? PlayerSyncDecodeResult<PlayerSyncInventory>.missing()
            : PlayerSyncDecodeResult<PlayerSyncInventory>.valid(cloud.value!),
      );
      if (!reconciliation.isSafeToApply || reconciliation.value == null) {
        return const CloudInventorySyncResult(
          status: CloudInventorySyncStatus.invalidCloudData,
        );
      }

      final merged = reconciliation.value!;
      if (cloud.value != null &&
          _mapsEqual(merged.toMap(), cloud.value!.toMap())) {
        return CloudInventorySyncResult(
          status: CloudInventorySyncStatus.noChanges,
          revision: cloud.revision,
        );
      }

      if (!_isAuthenticatedForUid(_uid)) {
        return const CloudInventorySyncResult(
          status: CloudInventorySyncStatus.identityChanged,
        );
      }

      try {
        final write = await _repository.saveSyncInventory(
          inventory: merged,
          expectedRevision: cloud.revision,
        );
        if (!_isAuthenticatedForUid(_uid)) {
          return CloudInventorySyncResult(
            status: CloudInventorySyncStatus.identityChanged,
            revision: write.revision,
            didWrite: write.didWrite,
          );
        }
        return CloudInventorySyncResult(
          status: write.didWrite
              ? CloudInventorySyncStatus.synchronized
              : CloudInventorySyncStatus.noChanges,
          revision: write.revision,
          didWrite: write.didWrite,
        );
      } catch (error) {
        if (!_isAuthenticatedForUid(_uid)) {
          return const CloudInventorySyncResult(
            status: CloudInventorySyncStatus.identityChanged,
          );
        }
        if (error is PlayerSyncWriteException &&
            error.failure == PlayerSyncWriteFailure.staleRevision) {
          if (staleAttempts < _staleRevisionRetries) {
            staleAttempts++;
            continue;
          }
          return CloudInventorySyncResult(
            status: CloudInventorySyncStatus.staleRevision,
            revision: cloud.revision,
          );
        }
        if (error is PlayerSyncWriteException &&
            error.failure == PlayerSyncWriteFailure.invalidStoredData) {
          return const CloudInventorySyncResult(
            status: CloudInventorySyncStatus.invalidCloudData,
          );
        }
        return CloudInventorySyncResult(
          status: CloudInventorySyncStatus.failed,
          revision: cloud.revision,
        );
      }
    }
  }
}

bool _mapsEqual(Map<String, Object?> first, Map<String, Object?> second) {
  if (first.length != second.length ||
      !first.keys.toSet().containsAll(second.keys)) {
    return false;
  }
  for (final key in first.keys) {
    if (!_valuesEqual(first[key], second[key])) return false;
  }
  return true;
}

bool _valuesEqual(Object? first, Object? second) {
  if (first is Map && second is Map) {
    if (first.length != second.length ||
        !first.keys.toSet().containsAll(second.keys)) {
      return false;
    }
    for (final key in first.keys) {
      if (!_valuesEqual(first[key], second[key])) return false;
    }
    return true;
  }
  if (first is List && second is List) {
    if (first.length != second.length) return false;
    for (var i = 0; i < first.length; i++) {
      if (!_valuesEqual(first[i], second[i])) return false;
    }
    return true;
  }
  return first == second;
}
