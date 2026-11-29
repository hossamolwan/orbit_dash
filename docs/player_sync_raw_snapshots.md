# M6.3 Raw Local Snapshot Foundation

`PlayerSyncRawSnapshotCapture` reads the account-scoped SharedPreferences
source keys directly. It does not call `load()` on Progress, wallet, ship, or
appearance stores. The result is an immutable snapshot that can be serialized
deterministically. `PlayerSyncRawSnapshotPersister` stores that envelope through
the existing `PlayerSyncRecoveryStore` and verifies it by reading the record
back. Persistence does not restore or apply the snapshot to gameplay state.

## Captured keys

Each snapshot includes the complete fixed inventory for its domain, including
keys that are absent. `key` in each entry is the exact fully scoped preference
key (`orbit_dash_player_v1_{encoded-player-id}_{source-key}`). The source key
lists are:

| Domain | Source keys in snapshot order |
| --- | --- |
| Progress | `orbit_dash_stats_runs_started_v1`, `orbit_dash_stats_losses_v1`, `orbit_dash_stats_shield_absorptions_v1`, `orbit_dash_stats_best_survival_run_v1`, `orbit_dash_stats_max_orbit_v1`, `orbit_dash_survival_best`, `orbit_dash_stats_completed_stages_v1` |
| Inventory | `orbit_dash_gem_wallet_v1`, `orbit_dash_selected_skin_v2`, `orbit_dash_selected_orbit_v1`, `orbit_dash_selected_core_v1`, `orbit_dash_selected_trail_v1` |

No unscoped key, other player's key, achievements, daily-challenge state, or
unrelated application preference is read. The raw GemWallet blob is retained
only as local Inventory recovery data. It is not transformed into a cloud
contract and does not establish purchase, payment, or real-money entitlement.

## Version 1 representation

The deterministic JSON envelope contains `version`, `scopeId`, `scopeKind`,
`domain`, `recordId`, `keys`, and `checksum`. Key entries preserve their fixed
inventory order and contain the fully scoped `key`, `present`, `type`, and raw
`value` when present. Maps are sorted recursively for serialization; list order
is preserved. Types are `missing`, `null`, `string`, `boolean`, `integer`,
`double`, and `stringList`. Unsupported runtime values fail capture with a
typed result rather than being coerced or dropped.

The standard SharedPreferences API persists String, bool, int, double, and
`List<String>` values; it does not provide an explicit stored-null value. The
snapshot representation can describe a present key whose read returns null if
an adapter exposes that state, but standard SharedPreferences presence checks
normally distinguish only absent keys from non-null stored values. Unsupported
or inaccessible values are never replaced with defaults.

The checksum is CRC-32 over canonical JSON of every envelope field except the
checksum. It detects accidental corruption and serialization mismatch only; it
does not authenticate the owner or resist deliberate edits. The verifier also
checks the identity, domain, record ID, exact key inventory, presence/type
shape, and checksum. CRC-32 is not an identity or authorization mechanism.

## M6.4 persistence and verification

The persister validates the snapshot against the supplied identity, recovery
store UID/scope, store domain, record ID, and fixed source-key inventory before
writing. It saves the serialized envelope with the existing create-only
recovery API. An existing ID returns `alreadyExists`; it is never replaced.
After a successful save, the persister reads the same record through the store,
checks JSON shape, checksum, UID/local scope, domain, record ID, key inventory,
and per-key value metadata, then compares the stored string byte-for-byte with
the original serialized envelope. Only that complete path returns `persisted`.

Failures are typed as invalid identity, identity/store-scope mismatch, domain
mismatch, snapshot validation/serialization failure, existing record, storage
write failure, read-back failure, verification failure, or raw payload
mismatch. A record that was written but could not be verified remains stored;
the persister does not delete, replace, or repair it.

Authenticated identities use the existing authenticated recovery-store
constructor. Unauthenticated snapshots use the explicit local recovery-store
constructor, whose UID scope is permanently the reserved `local` value. The
authenticated constructor rejects that reserved ID, and pre-persistence checks
reject snapshots whose owner or scope kind differs from the current identity.
Progress and Inventory continue to use independent store domains and record
namespaces.

## M6.5 catalog and inspection

`PlayerSyncRawSnapshotCatalog` receives the current identity, expected domain,
and an existing identity/domain-bound recovery store. It confirms that the
identity matches the store scope and that the requested domain matches the
store before listing IDs. It uses only `listRecordIds()` and `read()` from that
store; it does not scan SharedPreferences keys. IDs are sorted lexically before
inspection, making output ordering stable even when a store returns IDs in a
different order.

Each record is read and verified independently using the shared raw snapshot
verifier. A checksum mismatch is classified `corrupted`. Malformed envelopes,
identity/domain/record-ID mismatches, incorrect key inventories, and invalid
presence/type metadata are `invalid`. A thrown read or a record disappearing
after discovery is `unreadable`. Those per-record outcomes do not stop
inspection of later IDs. A failure to list IDs is an operation-level
`discoveryFailed`; it is not represented as an empty catalog. Invalid supplied
identity or store/domain mismatch is likewise returned as an operation-level
status before discovery starts.

Inspection results contain only the record ID, expected domain, status, and
failure category. Snapshot version and scope kind are included only after the
whole record verifies. They never expose serialized payloads, raw wallet JSON,
balances, purchases, or reward ledgers. The catalog is read-only: it does not
restore, apply, delete, repair, rewrite, migrate, synchronize, or coordinate
records. It does not add metadata to stored envelopes.

## Scope binding and safety limits

An authenticated `PlayerIdentitySnapshot` binds capture to its UID. An
unauthenticated snapshot with no identity binds to the reserved `local` scope.
Initializing, unavailable, malformed authenticated identity, and an
authenticated ID equal to the reserved `local` value are rejected. Callers do
not supply an arbitrary player ID to the capture API, and local data is never
relabeled as an authenticated account.

Capture performs preference reads only. It does not write preferences, mutate
store memory, initialize defaults, validate or repair gameplay data, migrate
schemas, quarantine values, or contact cloud services. SharedPreferences does
not provide a transactional multi-key read, so concurrent gameplay writes can
produce a snapshot spanning more than one instant. Recovery-store read-back
confirms the value exposed by that store; it does not establish database-grade
atomicity or power-loss durability. Recovery storage's create-only lock is
isolate-local and does not coordinate writers in other isolates/processes.
CRC-32 detects accidental corruption, not tampering. Restoration, migration,
automatic sync, and coordination remain unsupported.

## M6.6 deliberate deletion

`PlayerSyncRawSnapshotDeleter` is bound to one identity snapshot, one recovery
domain, and a matching existing recovery store. `prepareDeletion(recordId)`
accepts only the validated record ID type, reads that record, and produces an
opaque confirmation only when the complete raw envelope verifies for the
identity, domain, record ID, checksum, fixed key inventory, and value metadata.
Catalog status by itself cannot authorize deletion. The confirmation object
keeps the exact serialized envelope private and its string representation
does not include payload data.

The caller must pass that confirmation to `confirmAndDelete(..., confirmed:
true)`. The service rechecks identity/store/domain binding, reads the same
record ID again, rejects changed content as `staleConfirmation`, and verifies
the record before invoking the store's scoped single-record `delete`. False
delete results, delete exceptions, read failures, and post-delete read-back
failures have distinct typed statuses. A successful result is returned only
when the same ID reads as absent after deletion. Corrupted, malformed,
unreadable, missing, mismatched, or stale records are not deleted. Results and
errors do not include snapshot or wallet payloads.

The re-read and deletion are separate SharedPreferences operations; the
existing store contract has no conditional-delete primitive. The service
therefore detects changes that occurred before its confirmation re-read but
cannot provide transactional protection against an external writer changing a
key in the interval between that read and deletion. The operation addresses
only the one supplied record ID within the already-bound UID/local and domain
scope. It does not add UI, bulk deletion, retention cleanup, restore/apply,
migration, or synchronization behavior.

## M6.7 lifecycle planning

`PlayerSyncRawSnapshotLifecycleEvaluator` produces deterministic, per-domain
retention plans from catalog metadata. The maximum is 10 per domain. It fails
closed on catalog, scope, domain, classification, or ordering uncertainty and
never authorizes deletion. For recency limitations, classifications, candidate
rules, and storage guarantees, see
[`player_sync_raw_snapshot_lifecycle.md`](player_sync_raw_snapshot_lifecycle.md).
