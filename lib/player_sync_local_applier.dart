/// Applies one already-reconciled canonical domain to its local store.
///
/// Implementations must be domain-scoped and must not mutate data outside the
/// corresponding sync contract. In particular, Inventory application must
/// never change currency balances or purchase/payment transaction ledgers.
abstract interface class PlayerSyncLocalApplier<T> {
  Future<void> apply(T value);
}

/// Creates and verifies a recoverable backup of the current local domain.
///
/// A false result or thrown exception blocks the domain before cloud writes or
/// local application. Missing local data does not require a backup.
abstract interface class PlayerSyncBackupGate<T> {
  Future<bool> createAndVerifyBackup(T localSnapshot);
}
