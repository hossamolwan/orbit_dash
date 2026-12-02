enum PlayerSyncDomainStatus {
  notStarted,
  blockedNotReady,
  blockedInvalidLocal,
  blockedUnprojectable,
  cloudReadFailed,
  invalidCloud,
  backupFailed,
  noChanges,
  synchronized,
  staleRevision,
  identityChanged,
  failed,
}

class PlayerSyncDomainResult {
  const PlayerSyncDomainResult({
    required this.status,
    this.revision,
    this.didWrite = false,
    this.didApplyLocally = false,
    this.error,
  });

  final PlayerSyncDomainStatus status;
  final int? revision;
  final bool didWrite;
  final bool didApplyLocally;
  final Object? error;

  bool get isSuccessful =>
      status == PlayerSyncDomainStatus.noChanges ||
      status == PlayerSyncDomainStatus.synchronized;
}

enum PlayerSyncOverallStatus {
  completed,
  partialSuccess,
  blocked,
  identityChanged,
  failed,
}

class PlayerSyncResult {
  const PlayerSyncResult({
    required this.progress,
    required this.inventory,
    required this.status,
  });

  final PlayerSyncDomainResult progress;
  final PlayerSyncDomainResult inventory;
  final PlayerSyncOverallStatus status;
}
