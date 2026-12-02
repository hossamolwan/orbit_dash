import 'player_sync_domain_result.dart';
import 'player_sync_domain_runner.dart';
import 'player_sync_session.dart';

/// Runs the two synchronization domains independently and combines outcomes.
class PlayerSyncCoordinator<Progress, Inventory> {
  const PlayerSyncCoordinator({
    required this.session,
    required this.progressRunner,
    required this.inventoryRunner,
  });

  final PlayerSyncSession session;
  final PlayerSyncDomainRunner<Progress> progressRunner;
  final PlayerSyncDomainRunner<Inventory> inventoryRunner;

  Future<PlayerSyncResult> synchronize() async {
    if (!session.isValid) {
      const changed = PlayerSyncDomainResult(
        status: PlayerSyncDomainStatus.identityChanged,
      );
      return const PlayerSyncResult(
        progress: changed,
        inventory: changed,
        status: PlayerSyncOverallStatus.identityChanged,
      );
    }

    final results = await Future.wait([
      progressRunner.run(),
      inventoryRunner.run(),
    ]);
    final progress = results[0];
    final inventory = results[1];

    final status = _overallStatus(progress, inventory);
    return PlayerSyncResult(
      progress: progress,
      inventory: inventory,
      status: status,
    );
  }

  PlayerSyncOverallStatus _overallStatus(
    PlayerSyncDomainResult progress,
    PlayerSyncDomainResult inventory,
  ) {
    if (progress.status == PlayerSyncDomainStatus.identityChanged ||
        inventory.status == PlayerSyncDomainStatus.identityChanged ||
        !session.isValid) {
      return PlayerSyncOverallStatus.identityChanged;
    }

    if (progress.isSuccessful && inventory.isSuccessful) {
      return PlayerSyncOverallStatus.completed;
    }

    if (progress.isSuccessful || inventory.isSuccessful) {
      return PlayerSyncOverallStatus.partialSuccess;
    }

    const blockedStatuses = {
      PlayerSyncDomainStatus.blockedNotReady,
      PlayerSyncDomainStatus.blockedInvalidLocal,
      PlayerSyncDomainStatus.blockedUnprojectable,
      PlayerSyncDomainStatus.backupFailed,
    };
    if (blockedStatuses.contains(progress.status) &&
        blockedStatuses.contains(inventory.status)) {
      return PlayerSyncOverallStatus.blocked;
    }
    return PlayerSyncOverallStatus.failed;
  }
}
