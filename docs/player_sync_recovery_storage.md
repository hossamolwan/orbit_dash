# Player Sync Recovery Storage Foundation

`PlayerSyncRecoveryStore` is a local-only storage contract for opaque recovery
records. `SharedPreferencesPlayerSyncRecoveryStore` stores each record as one
string using the project's account-scoped SharedPreferences namespace. The
authenticated constructor binds to the current authenticated
`PlayerIdentitySnapshot`; the named `local` constructor binds only to the
reserved unauthenticated `local` scope. Both require exactly one
`RecoveryDomain` (`progress` or `inventory`). The bound UID/scope and domain
are fixed for that store instance; record operations accept only a validated
stable record ID, so callers cannot provide raw storage keys or switch scope
per call. The authenticated constructor rejects the reserved `local` ID.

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

The M6.1 storage foundation itself does **not** provide restore operations,
recovery orchestration, sync orchestration, migration of local-player data, or
cloud recovery. Recovery records are not purchase ownership or monetary
entitlement evidence.

M6.4 adds `PlayerSyncRawSnapshotPersister`, which uses this existing contract
for a captured Progress or Inventory raw envelope. It reports success only
after saving create-only, reading the same ID back, validating envelope
checksum and owner/domain/record/key bindings, and confirming the exact stored
string matches the submitted snapshot. A write followed by read-back or
verification failure leaves the record in place for diagnosis; there is no
delete-and-retry or repair behavior in the persister.

M6.5 adds `PlayerSyncRawSnapshotCatalog` as a read-only consumer of
`listRecordIds()` and `read()`. It verifies each record independently and
returns safe metadata only. Checksum failures are `corrupted`; malformed data
or binding/key/type failures are `invalid`; read failures or records missing
after discovery are `unreadable`. Listing failure is reported at catalog level,
and an individual record failure does not stop the remaining inspections. The
catalog never scans outside its already-bound store scope and never modifies
or deletes records.

M6.6 adds `PlayerSyncRawSnapshotDeleter`, a deliberate two-step operation.
Preparation requires a fresh fully verified raw snapshot and returns an opaque
confirmation bound to the UID/local scope, domain, exact record ID, and exact
serialized bytes. Confirmation requires an explicit `confirmed: true`, repeats
the scoped read and verification, rejects changed data, invokes deletion for
that one ID only, and reads it back. It reports success only when read-back
proves absence. Missing records, invalid snapshots, mismatches, deletion
errors, remaining records, and read-back errors are represented by typed
statuses. Payload bytes are not placed in results or errors.

The underlying SharedPreferences delete is not conditional on the bytes read
before deletion. The service cannot guarantee transactionality if an
independent writer changes the same key between confirmation re-read and
delete. M6.6 adds no UI, cleanup/retention policy, bulk deletion, restoration,
or synchronization behavior.

M6.7 adds a pure lifecycle retention planner documented in
`player_sync_raw_snapshot_lifecycle.md`. It evaluates Progress and Inventory
separately against the shared maximum of 10 records per domain. It returns
retention information and explicitly labeled review candidates only; it has no
store access and never authorizes or performs deletion. The M6.6 scoped
deletion service remains the only raw snapshot deletion path.
