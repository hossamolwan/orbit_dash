# Player sync local safety and recovery design

## Purpose and current boundary

This is a source-based design audit for the local backup, provenance, and recovery primitives needed before a Sync Coordinator is built. It does not change the approved Milestone 3 reconciliation rules or the Milestone 4 pure engine. Progress and Inventory remain independent domains. Invalid input blocks its domain; a revision is cloud concurrency metadata, not gameplay freshness.

## 1. Verified current implementation facts

### Local storage and account scope

- `AccountScopedPreferences` stores values under `orbit_dash_player_v1_{Uri-encoded-playerId}_{key}`. The reserved `local` player ID is used for unauthenticated/test callers. Older unscoped keys are deliberately not read or migrated because their owner cannot be established.
- The game constructs its local stores with the session UID when present, otherwise the `local` scope. Stores capture that ID at construction; a store does not dynamically switch accounts.
- SharedPreferences writes in stores generally await a `bool` result and throw when it is false. This confirms the plugin accepted a write; the code does not generally reread the stored value or verify a complete domain projection after writing.
- `SharedPreferences` is the only player-local persistence pattern in the inspected source. There is no recovery journal, local sync provenance record, transactional local database, or backup abstraction.

### Local preflight and mutation behavior

`LocalDataPreflight` is a read-only inspection of account-scoped wallet, statistics, achievement, daily challenge, ship selection, appearance, and Survival best-score keys. It reports `missing`, `present`, or `invalid`, with present/missing field names and limited schema/issue metadata. `isComplete` means the preference inspection completed; it does not mean every domain is fully populated. A read failure marks the snapshot incomplete and the inspected domains invalid with `readFailed`. The report contains no raw values.

For multi-key domains, any present valid fields make the domain `present`; absent sibling keys are listed in `missingFields`. Thus a partial statistics record is not automatically classified invalid. The statistics validator checks counters, max orbit, and completed-stage values. The wallet validator checks JSON structure, supported versions 1–3, balances, purchase map shape, and reward ledger structure, but does not validate purchase IDs against the current cosmetic catalog.

Preflight runs before feature-store loading in the game. If it finds an invalid domain, feature-store loading stops. For an invalid wallet it attempts `LocalDataQuarantine.preserveInvalidWallet` first. That helper copies the raw supported wallet preference value to a separate quarantine key, preserves an existing matching copy, and errors if the existing quarantine differs. It does not delete or rewrite the source. It trusts a successful `set*` boolean and does not reread the quarantine value or add an integrity envelope.

Store loading itself can mutate local data and can erase evidence of absence or malformed input:

| Store/source | Verified load behavior and sync-safety implication |
| --- | --- |
| `PlayerStatisticsStore` | Missing counters load as zero (max orbit as 2). `load()` always writes the completed-stage list, even if it was absent. This makes statistics keys appear initialized on a later preflight. A store-loaded flag is in memory only. |
| `GemWallet` | A missing or undecodable raw value becomes an empty wallet and is written in v3 format. Valid v1/v2 data is migrated to v3 on load. The normal game preflight blocks known malformed wallet values before loading and quarantines them, but direct callers of `load()` can still reset malformed data. `isLoaded` is in memory only. |
| `SkinStore` | Missing, unknown, or unowned ship selection loads as the default and persists that selection. |
| `AppearanceStore` | Missing, unknown, or unowned orbit/core/trail selection loads as the slot default and persists it. |
| `survival_best` | A separate account-scoped key stores another local copy of best score; the Progress mapper takes the maximum of it and `PlayerStatisticsStore.bestRun`. |

Preflight validates selection names against enum/catalog names, but does not cross-check selected-item ownership against the wallet. Consequently, a syntactically valid but unowned selection can pass preflight and then be replaced with a default by a cosmetic store load. A later Inventory mapping can fail if the wallet contains an unknown catalog ID: the wallet preflight is structural, while `PlayerSyncInventory` construction performs catalog and slot validation.

The current mappers are read-only but need loaded stores. Progress maps five statistics fields plus the separate best-score value. Inventory maps wallet purchased IDs plus default IDs and the four equipped slots. Wallet balances, prices, reward ledgers, and payment state are excluded from the sync DTO.

### Sync contracts, reconciliation, and cloud operations

- `PlayerSyncDecodeResult` distinguishes `missing`, `valid`, and `invalid`. Invalid decode results retain path/message issues, but not the raw malformed payload.
- `PlayerSyncInventory` construction/decode enforces catalog membership, correct equipped slot, required default ownership, and ownership for each equipped ID. Unsupported schema versions and unknown fields are rejected.
- The Milestone 4 engine accepts those decode results. Invalid input blocks the full domain; it does not fall back to the other side or defaults. Progress and Inventory reconciliation are separate. Valid Inventory ownership is a set union; local valid equipped choices take precedence when both snapshots exist. Missing/missing returns explicit contract defaults with a bootstrap status.
- `PlayerSyncReconciliationResult.isSafeToApply` means the returned contract value is structurally suitable for a later decision; it does not certify a backup, local persistence, entitlement, or cloud write.
- Firestore keeps Progress and Inventory in separate domain documents with independent `sync.revision` and `sync.payload`. A missing document/envelope is revision 0 with no payload. A changed transaction increments that domain revision; an identical matching payload is a successful no-op. Stale revisions fail; malformed stored envelopes are rejected.
- `PlayerSyncWriteResult` returns revision and `didWrite`. It does not verify a later read. `loadSync*` returns a decoded payload/revision, but malformed cloud data is raised as `invalidStoredData`; the raw envelope is not returned through the repository API.
- `AuthenticatedPlayerRepository` captures the authenticated UID at construction. The lifecycle coordinator replaces/invalidate sessions when identity snapshots change and prevents stale results from being published. It does not cancel underlying requests. It currently loads legacy cloud Profile/Progress/Inventory/Settings only; it does not call the sync methods or apply local data.

## 2. Local presence classification proposal

Store-load flags and current values are insufficient to establish history. The future classifier should operate on a read-only raw-key snapshot plus explicit store readiness and projection validation.

| Classification | Meaning and action |
| --- | --- |
| `notLoaded` | Raw inspection, relevant store load, or projection has not completed. Never sync or apply. |
| `missing` | All raw keys for the sync source are absent. This describes storage presence only; it does **not** prove a new player or permit default overwrite. |
| `valid` | Required source keys are present/complete enough to map, relevant stores are loaded, and the canonical sync DTO validates. Preserve per-key presence metadata. |
| `invalid` | Preflight/type/schema/contract validation fails. Preserve raw values and issues; block that domain. |
| `unprojectable` | Data is structurally readable but cannot safely map to the current contract (for example, an unknown wallet purchase ID or an ambiguous partial source). Preserve it and block that domain pending migration/resolution. |

Add a domain initialization/provenance marker written only when a new domain's default initialization is durably completed. Only an absent source plus a valid marker created for the same local scope/domain may be considered `newPlayerDefaultsEligible`. An absent source without that marker remains `missingUnknown`; do not infer newness from loaded zero/default values. Current stores have no such marker, and their load operations can create default keys, so existing installations often cannot be classified retroactively with certainty.

Capture raw presence before calling a store load that normalizes, migrates, or writes defaults. A valid current projection also requires the relevant store's in-memory `isLoaded` signal and successful mapper/contract validation. If preflight reports partial Progress keys, retain the per-key absence information; do not let implicit store defaults erase that distinction. Recommend treating partial source state as `unprojectable` unless an initialization marker proves missing counters are intentional defaults.

Suggested source key set:

| Domain | Exact raw inputs to inspect and protect |
| --- | --- |
| Progress | Account-scoped run-start, loss, shield-absorption, best-run, and max-orbit keys; the separate `orbit_dash_survival_best` key; and completed-stage history as adjacent statistics state that must not be changed by sync. Record each key's existence and exact runtime type/value. |
| Inventory | Account-scoped raw GemWallet JSON blob (the projection's ownership source, including its local balance/purchase/reward state), ship selection, and orbit/core/trail selections. Record exact key presence/type/value. Never copy wallet balance or ledger into a sync DTO or cloud backup. |

The canonical contract and raw source serve different purposes: keep the canonical local DTO for deterministic reconciliation/replay, and exact raw preference values for lossless restoration and migration diagnosis. A DTO alone cannot restore whether a key was absent, its old wallet schema, raw purchase prices, reward ledger, or a selection that store loading normalized.

## 3. Backup schema and lifecycle proposal

### Record shape

Use separate records per operation and domain. Suggested version-1 envelope:

**Milestone 6.2 scope note:** the implemented M6.2 envelope is narrower than
this future recovery proposal. It stores the validated canonical Progress or
Inventory contract only. It does not capture raw local keys, raw wallet state,
completed-stage history, cloud snapshots, or operation metadata. Those remain
future design work and must not be inferred as implemented by the table below.

**Milestone 6.3 scope note:** `PlayerSyncRawSnapshotCapture` now captures the
fixed account-scoped Progress or Inventory source-key inventory before any
store load. It preserves raw presence, type, and value in a deterministic,
checksummed in-memory envelope. The Inventory image can contain the raw wallet
blob strictly for local recovery; it is not a cloud payload or entitlement
proof. M6.3 does not persist this image, restore/apply it, migrate data, or
coordinate synchronization. Its schema and SharedPreferences limits are
documented in `player_sync_raw_snapshots.md`.

**Milestone 6.4 scope note:** `PlayerSyncRawSnapshotPersister` writes that
envelope through the existing create-only recovery store, then verifies the
read-back checksum, scope/UID, domain, record ID, fixed key inventory, and exact
serialized payload before reporting success. Authenticated and reserved `local`
records use separate store scopes. A failed read-back or verification leaves
the create-only record in place; this milestone adds no restore, repair,
migration, or synchronization behavior.

**Milestone 6.5 scope note:** `PlayerSyncRawSnapshotCatalog` lists and reads
records only through the supplied identity/domain-bound recovery store. It
sorts record IDs, verifies each record independently, and returns payload-free
status/metadata. Discovery errors are operation-level failures; read or
verification failures are isolated to their record. Catalog inspection does
not restore, apply, delete, repair, rewrite, migrate, or synchronize data.

| Field | Purpose |
| --- | --- |
| `recordVersion` | Recovery envelope format version, independent of Progress/Inventory contract versions. |
| `operationId` | Unique immutable operation identifier used by the backup and phase records. |
| `domain` | `progress` or `inventory`; never combine both domains into one transaction record. |
| `authenticatedUid` | UID the cloud snapshot/revision belongs to. Must match at every cloud boundary. |
| `localScopeId` | Account-scoped preference owner captured with the local snapshot. Normally the same UID for authenticated data; `local` remains distinct. |
| `createdAtUtc` | Retention and diagnostics only; not a freshness/conflict signal. |
| `localState` | Presence classification and per-key existence/type metadata at capture. |
| `localRawSnapshot` | Exact raw values for the domain key list above, including explicit absent-key entries. |
| `localContractVersion` / `localCanonicalSnapshot` | Contract version and validated local DTO when projection succeeded. Omit DTO only for missing/invalid/unprojectable data and record why. |
| `cloudRevisionObserved` / `cloudSnapshot` | Domain revision and decoded payload used for this operation, if available. Do not claim malformed raw cloud bytes are preserved by current APIs. |
| `targetContractVersion` / `targetSnapshot` | Exact reconciled DTO proposed for local application/cloud write, enabling deterministic resume checks. |
| `integrityChecksum` | Checksum over canonical serialized record contents excluding this field; detects accidental record corruption. It is not a security/authentication mechanism. |

Do not include player profile fields or unrelated game state. Keep these records local-only. This design proposal previously allowed local Inventory recovery records to preserve the raw GemWallet source. M6.2 explicitly does not implement that: its Inventory snapshot contains the canonical cosmetic catalog ownership IDs and equipped slots, not the wallet blob or transaction/payment data.

### Commit and verification rules

1. Capture exact raw values and canonical projection (when valid) without mutating stores.
2. Write a new immutable backup record. Never overwrite the only prior verified backup.
3. Await a successful storage result, reload/read the record, compare the exact serialized bytes, parse it, validate schema/UID/domain/key completeness, recalculate the checksum, and validate any canonical DTO. A `true` write return or no exception alone is insufficient.
4. Write and read back a `backupVerified` phase record referencing the exact backup ID/checksum. **No local apply may start until both backup and phase record verify.**
5. Before each destructive/local write phase, verify the active UID and compare current raw local values with the captured before-snapshot. If changed, abandon/recompute the operation; do not overwrite intervening gameplay activity.
6. Apply through domain-specific store APIs, then reload/read all affected preference keys and re-project to confirm the exact target contract and preserved adjacent fields. Only then record `localApplyVerified`.
7. After cloud save, do not regard `didWrite` alone as end-to-end verification. Reread the domain and confirm payload equality and expected resulting revision from an authoritative read, then record `cloudWriteVerified`.

The local apply spans multiple preference keys and is not atomic. Use a write-ahead phase journal: durably verify `localApplyStarted` before the first mutation, verify each affected value, and record completion only after the full domain projection matches. Keep the immutable backup until the complete operation is verified.

### Retention and integrity

Retain every incomplete, blocked, or recovery-required record until explicit recovery/resolution. Proposed initial policy for completed records: retain at least the newest three verified records per account/domain and at least 30 days; prune older records only after confirming a newer verified record exists. Account-data deletion must remove that account's local recovery records only as part of an explicit deletion flow; no such flow was found in the inspected source. The 30-day/three-record limits need product approval.

Current dependencies do not include a checksum library. A small standard checksum such as CRC-32 is sufficient for accidental corruption detection when combined with exact read-back and schema validation; it does not protect against a malicious local edit. If tamper resistance is required, select a keyed integrity mechanism and key-management policy separately rather than presenting a checksum as security.

## 4. Recovery state model

Keep state per operation and per domain. Suggested phase progression:

`captured -> backupVerified -> localApplyStarted -> localApplyVerified -> cloudWriteStarted -> cloudWriteVerified -> completed`

Terminal/non-success states are `blockedInvalid`, `backupFailed`, `verificationFailed`, `staleNeedsReconcile`, `sessionChanged`, and `recoveryRequired`. Record transitions append-only or as verified immutable phase entries. Do not store redundant booleans when a phase already determines them; `localApplyVerified` and `cloudWriteVerified` are derived from verified phase records. An attempted cloud write with no response remains `cloudOutcomeUnknown` until a reread confirms it.

| Interruption or failure | Safe recovery behavior |
| --- | --- |
| App interruption during backup | No local apply is allowed before verified backup. On restart, validate any record/phase pair. An unverified/incomplete record is not a backup; preserve it for diagnosis and recapture only if local inputs are unchanged. |
| App interruption during local apply | Verify backup integrity and UID binding first. Compare current raw local values with the before-snapshot and target. If exactly target, verify projection and advance. If partial or unknown, mark `recoveryRequired`; keep current data and backup, block that domain, and require a controlled retry or user/support resolution. Do not auto-restore destructively. |
| Backup exists but is incomplete/invalid | Never apply remote data using it. Preserve the record; block its domain until a new verified backup or explicit recovery is available. |
| Local data changed but cloud sync did not complete | Keep the new local state and backup. On retry, reread cloud and reclassify/reconcile; do not roll local data back to the cloud snapshot. |
| Progress succeeds while Inventory fails | Mark Progress complete and Inventory pending/blocked independently. Do not undo Progress. |
| Local apply verified, cloud write failed | Keep local result and backup. Mark the domain pending; reread cloud before retry and reconcile against its current revision. Do not restore the old local snapshot automatically. |
| Cloud revision is stale | Reread the affected domain, validate it, and rerun the pure domain reconciliation against the preserved/current local snapshot. Retry with the newly observed revision within a bound. Never resubmit the stale payload blindly. |
| Cloud write call returned but operation record did not advance | Treat outcome as unknown; reread cloud. Matching target payload/revision verifies success; otherwise reconcile from current cloud state. |
| Authenticated UID changed during an operation | Stop both domains at the next boundary. Never relabel a record or reuse a repository for the new UID. Local partial work stays bound to its captured local scope and enters recovery if needed; no further old-session cloud writes. |

No automatic rollback should occur solely because an operation failed. Restoring a before-snapshot is itself a destructive write and requires verifying owner, backup, expected current values, and explicit recovery policy.

## 5. Provenance and operation metadata

Store the following minimum metadata with a per-domain operation:

| Metadata | Semantics |
| --- | --- |
| `operationId`, `domain` | Unique operation and independent domain boundary. |
| `authenticatedUid`, `localScopeId` | Bind remote and local data owners; mismatch blocks the operation. |
| `localState`, `sourceKind` | Missing/valid/invalid/unprojectable/notLoaded and local-only/cloud-only/merged/bootstrap, based on the exact inputs used. |
| `localSnapshotDigest`, `backupId`, `backupState` | Identify and verify the exact captured local state and the verified backup. |
| `contractVersion`, `targetDigest` | Identify the contract and exact target DTO used for application/write. |
| `phase`, `recoveryStatus` | Phase is the operation progress; recovery status distinguishes none, pending, blocked, required, resolved. Avoid duplicate applied/written booleans; derive verified status from phase evidence. |
| `cloudRevisionObserved` and `cloudRevisionVerified` | Separate revision used for the attempted write from the revision confirmed by reread. Revisions are per-domain and are not timestamps. |
| `createdAtUtc` | Retention/diagnostic ordering only. |

Use canonical, deterministic serialization for digests. A snapshot digest detects unexpected change between capture and apply; it does not establish freshness or identity by itself. Never store auth tokens. The authenticated UID and local scope ID are sufficient for owner binding.

## 6. Account migration recommendation

Current local-only data is stored under the literal `local` scope; authenticated data uses the UID scope. The account persistence tests verify that account A and B are isolated and that unscoped legacy keys are ignored. No current code migrates `local` data into an account or merges one UID's stores into another. The authenticated repository captures one UID, and lifecycle generation checks prevent stale session results from being published.

| Option | Benefit | Risk |
| --- | --- | --- |
| Keep local-only data separate (recommended default) | No ambiguous ownership transfer; account switches remain isolated. | A user may not see anonymous progress after signing in. |
| Explicit one-time migration after sign-in | User chooses to attach local save to the account; source can be backed up and merged deliberately. | Requires UX, conflict rules, backup, and a rule for a device shared by multiple people. |
| Automatic migration | Seamless in the single-user case. | Can attach one person's local progress/wallet state to another account, overwrite account data, or repeat incorrectly after account switching. There is no current local-owner provenance to make it safe. |

Recommend keeping scopes separate until explicit user choice and recoverable merge flow exist. **Approval required:** whether to offer explicit migration and, if so, whether it migrates Progress only or Inventory too. Do not automatically migrate on sign-in. Any operation must snapshot both scopes, bind target UID/local scope, and never copy wallet balance, purchase/payment records, or entitlement claims into cloud sync.

## 7. Storage architecture recommendation

`LocalDataQuarantine` is a useful narrow precedent for preserving a raw wallet value, but it covers one key and has no schema/versioned manifest, read-back verification, operation phases, or domain/account record. Extending it into the full recovery mechanism would blur its current purpose and leave Progress/equipped selections unsupported.

Milestone 6.1 adds the foundational `PlayerSyncRecoveryStore` abstraction and a SharedPreferences adapter using a dedicated account/domain key namespace. It stores opaque strings under validated stable IDs and refuses to overwrite an existing ID. Same-ID save attempts are serialized across store instances within one Dart isolate; this is not cross-isolate/process atomicity. This foundation does not create or verify backups, or add phase records. Future backup records should be versioned and accompanied by verified phase records under the owning local scope; future callers must perform read-back/reload verification and checksums before using a record.

SharedPreferences offers no cross-key transaction in this codebase and no explicit durable flush/atomic multi-key commit API is used by these stores. Therefore the abstraction must not claim database-grade power-loss atomicity. Its application gate should require a fully reread and verified immutable record before any local mutation. If product requirements include guaranteed survival of OS termination/power loss beyond the platform plugin's persistence contract, select a transactional/durable backend before implementation; do not imply that a read-back from the in-memory preference cache proves disk durability.

## 8. Failure boundaries

| Failure | Boundary and response |
| --- | --- |
| Preference inspection incomplete or UID/scope mismatch | Block both domains for this attempt; identity/storage ownership cannot be established safely. |
| Invalid or unprojectable local/cloud Progress | Block Progress only; preserve its source/backup diagnostics. Inventory may proceed if its own input and backup are valid. |
| Invalid or unprojectable local/cloud Inventory | Block Inventory only; never fall back to the other source/defaults. Progress may proceed independently. |
| Backup write, checksum, read-back, or completeness verification failure | Block application for that domain. Keep local/cloud originals; retry backup capture only after rechecking unchanged sources. |
| Local source changes after capture | Abort that domain operation before applying; capture/reconcile again. Do not overwrite newer gameplay activity. |
| Local apply/read-back verification failure | Block that domain and retain backup; mark recovery required if any key may have changed. Do not auto-restore. |
| Stale cloud revision or transient service/network error | Domain remains pending; reread and reconcile before bounded retry. Offline gameplay can continue from valid local state. |
| Permission denied / malformed cloud document | Stop retries for the affected domain until access/data is resolved. Do not overwrite malformed cloud data. |
| Authentication expires or UID changes | Stop both domains and invalidate session-bound work; reauthenticate and start a new operation from fresh snapshots. |
| Retry exhaustion | Keep verified local data and backups; mark affected domain pending. Other domain's success remains committed. |
| App terminates after a verified local apply | Restart from operation records and re-read local/cloud; resume only after matching owner, backup, phase, and payload verification. |
| Local Inventory ownership exists only in cloud union | Do not write it to GemWallet purchases/balance. The current stores have no separate sync-owned cosmetic layer; block applying cloud-only ownership to gameplay until that representation/entitlement policy is approved. |

User action or explicit recovery approval is required for invalid data, incomplete/corrupt backups, ambiguous partial local state, account migration, and any destructive restore. Safe retry is limited to immutable backup capture after verifying sources are unchanged, fresh-read revision reconciliation, and read-back verification of an idempotent target. Never retry an old cloud write with its old expected revision without rereading.

## 9. Future implementation sequence

1. Approve account migration scope and completed-backup retention; decide whether SharedPreferences' persistence guarantees meet the required interruption model.
2. Define a versioned local presence/provenance record and classify raw source keys before any store load can normalize or initialize them. Keep missing-with-unknown-history distinct from a new-player marker.
3. Define `PlayerSyncRecoveryStore` with immutable backup records, per-domain phase journal, owner binding, integrity check, read-back verification, retention, and fault-injection tests.
4. **Completed in M6.3:** add read-only raw snapshot capture for Progress and Inventory. Strict projection classification remains future work; treat partial/unprojectable values conservatively.
5. Resolve how reconciled Inventory ownership is stored/used separately from GemWallet accounting and whether cloud-only cosmetics can be equipped without wallet purchase state.
6. Add domain-specific local application methods that preserve excluded fields and verify raw-key/projected target equality after reload. Do not use store `load()` as a remote-apply API because it normalizes and writes defaults.
7. Build the coordinator around current identity generation, cloud revision snapshots, pure reconciliation, verified backup, local apply verification, revision-checked cloud write, and authoritative cloud read-back.
8. Add restart recovery that marks ambiguous operations and asks for resolution rather than destructive auto-rollback; test interruption at every phase, UID changes, independent domain partial success, stale revisions, and corrupt records.
9. Integrate only after local preflight/store readiness and keep gameplay available when a recoverable sync operation is pending.

## 10. Risks, assumptions, and open decisions

- Existing data has no trustworthy creation marker. A loaded default or absent key cannot distinguish a new player from deleted, migrated, or never-written history. Retroactive status must remain unknown where evidence is missing.
- Preflight is structurally useful but not a complete sync projector: it does not validate wallet item IDs against the catalog or cross-check equipped ownership. Mapper/contract validation is a separate required stage.
- Current store loading can write defaults or migrate schemas. A future safety path must capture raw state before those mutations if the before-state matters.
- SharedPreferences operations are not a multi-key transaction; a verified backup protects app-level interruption only to the extent the plugin has persisted the single record. Stronger durability may require a different backend.
- Current cloud APIs do not expose malformed raw envelopes or write read-back verification. Recovery diagnostics may require a narrowly scoped repository/data-source read result extension in a later milestone.
- The approved Inventory contract unions cosmetic IDs, while the local wallet is also the cosmetic ownership source. A separate local sync-owned overlay or explicit policy is needed; writing cloud ownership into wallet purchase state is prohibited by the approved design.
- Counters reconciled with `max` may undercount independent offline activity; exact totals require a different future data model and are out of scope.
- **Approval decisions:** local-to-account migration behavior; retention duration/count; whether current SharedPreferences durability is acceptable; and treatment of cloud-owned cosmetics that are absent from local wallet purchase state.

## Evidence inspected

Inspected `docs/player_sync_reconciliation_strategy.md`, `docs/player_sync_contracts.md`, `lib/account_scoped_preferences.dart`, `lib/player_statistics.dart`, `lib/gem_wallet.dart`, `lib/skins.dart`, `lib/local_data_preflight.dart`, `lib/local_data_validation.dart`, `lib/local_data_quarantine.dart`, `lib/player_sync_contracts.dart`, `lib/player_sync_mappers.dart`, `lib/player_sync_reconciliation.dart`, all files under `lib/data/player/`, relevant identity/authentication and game initialization paths in `lib/main.dart`, plus the account-scoped persistence, local preflight, sync contract/reconciliation/write/repository, and lifecycle tests. No test or implementation files were modified for this audit.
