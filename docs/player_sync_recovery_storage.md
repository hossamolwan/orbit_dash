# Player Sync Recovery Storage Foundation

`PlayerSyncRecoveryStore` is a local-only storage contract for opaque recovery
records. `SharedPreferencesPlayerSyncRecoveryStore` stores each record as one
string using the project's account-scoped SharedPreferences namespace. Construct
the store from the current authenticated `PlayerIdentitySnapshot` and exactly
one `RecoveryDomain` (`progress` or `inventory`). The bound UID and domain are
fixed for that store instance; record operations accept only a validated stable
record ID, so callers cannot provide raw storage keys or switch scope per call.

Saving is create-only: an existing ID is never overwritten. Reads return `null`
for a missing record; deletion returns `false` when the record is absent. IDs
listed by a store are sorted and limited to its player/domain prefix. Storage
failures surface as `RecoveryStorageException`; record payloads are not included
in error text. The storage adapter treats payloads as uninterpreted strings and
does not decode or change them.

The implementation uses SharedPreferences because it is the existing local
storage dependency. Create-only saves are serialized by a keyed in-memory lock
for the tuple of UID, domain, and record ID. This protects same-ID calls through
one store instance and across multiple instances in the same Dart isolate. Saves
for other record IDs use independent locks. Lock entries are removed when their
queued saves finish.

This is isolate-local coordination, not an atomic SharedPreferences
create-if-absent operation. It does not coordinate other Dart isolates or
processes, and it cannot provide cross-process atomicity. SharedPreferences also
does not provide a cross-key transaction, database-grade atomicity, or power-loss
durability beyond the platform plugin's guarantees. A stronger backend or
external coordination would be required if writers can operate in multiple
isolates/processes.

This milestone does **not** provide verified backups, backup integrity
validation, restore operations, recovery orchestration, sync orchestration,
migration of local-player data, or cloud recovery. It does not create backups or
interpret recovery records as purchase ownership or monetary entitlement.
