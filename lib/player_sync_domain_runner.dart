import 'dart:convert';

import 'data/player/player_sync_write.dart';
import 'local_data_preflight.dart';
import 'player_sync_contracts.dart';
import 'player_sync_local_applier.dart';
import 'player_sync_reconciliation.dart';
import 'player_sync_session.dart';
import 'player_sync_domain_result.dart';

class PlayerSyncLocalDomainSnapshot<T> {
  const PlayerSyncLocalDomainSnapshot({
    required this.readiness,
    required this.decoded,
  });

  final LocalSyncDomainStatus readiness;
  final PlayerSyncDecodeResult<T> decoded;
}

abstract interface class PlayerSyncDomainAdapter<T>
    implements PlayerSyncBackupGate<T>, PlayerSyncLocalApplier<T> {}

/// Executes one sync domain. Progress and Inventory use separate instances,
/// so a failure in either domain cannot cancel the other domain's attempt.
class PlayerSyncDomainRunner<T> {
  const PlayerSyncDomainRunner({
    required this.session,
    required this.readLocal,
    required this.loadCloud,
    required this.saveCloud,
    required this.reconcile,
    required this.adapter,
    required this.toMap,
    this.canBootstrapCloud = false,
  });

  final PlayerSyncSession session;
  final Future<PlayerSyncLocalDomainSnapshot<T>> Function() readLocal;
  final Future<PlayerSyncCloudSnapshot<T>> Function() loadCloud;
  final Future<PlayerSyncWriteResult> Function({
    required T value,
    required int expectedRevision,
  })
  saveCloud;
  final PlayerSyncReconciliationResult<T> Function({
    required PlayerSyncDecodeResult<T> local,
    required PlayerSyncDecodeResult<T> cloud,
  })
  reconcile;
  final PlayerSyncDomainAdapter<T> adapter;
  final Map<String, Object?> Function(T value) toMap;
  final bool canBootstrapCloud;

  Future<PlayerSyncDomainResult> run() async {
    try {
      return await _run();
    } catch (error) {
      return _failed(error);
    }
  }

  Future<PlayerSyncDomainResult> _run() async {
    if (!session.isValid) return _identityChanged();

    late final PlayerSyncLocalDomainSnapshot<T> localSnapshot;
    try {
      localSnapshot = await readLocal();
    } catch (error) {
      return _failed(error);
    }
    if (!session.isValid) return _identityChanged();

    switch (localSnapshot.readiness) {
      case LocalSyncDomainStatus.notLoaded:
        return const PlayerSyncDomainResult(
          status: PlayerSyncDomainStatus.blockedNotReady,
        );
      case LocalSyncDomainStatus.invalid:
        return const PlayerSyncDomainResult(
          status: PlayerSyncDomainStatus.blockedInvalidLocal,
        );
      case LocalSyncDomainStatus.unprojectable:
        return const PlayerSyncDomainResult(
          status: PlayerSyncDomainStatus.blockedUnprojectable,
        );
      case LocalSyncDomainStatus.missing:
      case LocalSyncDomainStatus.valid:
        break;
    }

    final local = localSnapshot.decoded;
    if ((localSnapshot.readiness == LocalSyncDomainStatus.missing &&
            local.status != PlayerSyncDataStatus.missing) ||
        (localSnapshot.readiness == LocalSyncDomainStatus.valid &&
            local.status != PlayerSyncDataStatus.valid)) {
      return const PlayerSyncDomainResult(
        status: PlayerSyncDomainStatus.blockedInvalidLocal,
      );
    }

    late final PlayerSyncCloudSnapshot<T> cloudSnapshot;
    try {
      cloudSnapshot = await loadCloud();
    } on PlayerSyncWriteException catch (error) {
      return PlayerSyncDomainResult(
        status: error.failure == PlayerSyncWriteFailure.invalidStoredData
            ? PlayerSyncDomainStatus.invalidCloud
            : PlayerSyncDomainStatus.cloudReadFailed,
        error: error,
      );
    } catch (error) {
      return PlayerSyncDomainResult(
        status: PlayerSyncDomainStatus.cloudReadFailed,
        error: error,
      );
    }
    if (!session.isValid) return _identityChanged();

    final cloudValue = cloudSnapshot.value;
    final cloud = cloudValue == null
        ? PlayerSyncDecodeResult<T>.missing()
        : PlayerSyncDecodeResult<T>.valid(cloudValue);

    final merged = reconcile(local: local, cloud: cloud);
    final value = merged.value;
    if (!merged.isSafeToApply || value == null) {
      return const PlayerSyncDomainResult(
        status: PlayerSyncDomainStatus.invalidCloud,
      );
    }

    if (local.status == PlayerSyncDataStatus.missing &&
        cloud.status == PlayerSyncDataStatus.missing &&
        !canBootstrapCloud) {
      return const PlayerSyncDomainResult(
        status: PlayerSyncDomainStatus.blockedNotReady,
      );
    }

    final cloudChanged =
        cloudValue == null || !_same(toMap(value), toMap(cloudValue));
    final localValue = local.value;
    final localChanged =
        localValue == null || !_same(toMap(value), toMap(localValue));

    if (!cloudChanged && !localChanged) {
      return PlayerSyncDomainResult(
        status: PlayerSyncDomainStatus.noChanges,
        revision: cloudSnapshot.revision,
      );
    }

    if (localChanged && localValue != null) {
      bool backupVerified;
      try {
        backupVerified = await adapter.createAndVerifyBackup(localValue);
      } catch (error) {
        return PlayerSyncDomainResult(
          status: PlayerSyncDomainStatus.backupFailed,
          revision: cloudSnapshot.revision,
          error: error,
        );
      }
      if (!session.isValid) return _identityChanged();
      if (!backupVerified) {
        return const PlayerSyncDomainResult(
          status: PlayerSyncDomainStatus.backupFailed,
        );
      }
    }

    var revision = cloudSnapshot.revision;
    var didWrite = false;
    if (cloudChanged) {
      try {
        final write = await saveCloud(
          value: value,
          expectedRevision: cloudSnapshot.revision,
        );
        if (!session.isValid) return _identityChanged();
        revision = write.revision;
        didWrite = write.didWrite;
      } on PlayerSyncWriteException catch (error) {
        if (error.failure == PlayerSyncWriteFailure.staleRevision) {
          return PlayerSyncDomainResult(
            status: PlayerSyncDomainStatus.staleRevision,
            revision: cloudSnapshot.revision,
            error: error,
          );
        }
        return PlayerSyncDomainResult(
          status: PlayerSyncDomainStatus.failed,
          revision: cloudSnapshot.revision,
          error: error,
        );
      } catch (error) {
        return PlayerSyncDomainResult(
          status: PlayerSyncDomainStatus.failed,
          revision: cloudSnapshot.revision,
          error: error,
        );
      }
    }

    var didApply = false;
    if (localChanged) {
      if (!session.isValid) return _identityChanged();
      try {
        await adapter.apply(value);
        if (!session.isValid) return _identityChanged();
        didApply = true;
      } catch (error) {
        return PlayerSyncDomainResult(
          status: PlayerSyncDomainStatus.failed,
          revision: revision,
          didWrite: didWrite,
          error: error,
        );
      }
    }

    return PlayerSyncDomainResult(
      status: PlayerSyncDomainStatus.synchronized,
      revision: revision,
      didWrite: didWrite,
      didApplyLocally: didApply,
    );
  }

  PlayerSyncDomainResult _identityChanged() => const PlayerSyncDomainResult(
    status: PlayerSyncDomainStatus.identityChanged,
  );

  PlayerSyncDomainResult _failed(Object error) => PlayerSyncDomainResult(
    status: PlayerSyncDomainStatus.failed,
    error: error,
  );

  bool _same(Map<String, Object?> first, Map<String, Object?> second) =>
      jsonEncode(first) == jsonEncode(second);
}
