# Player sync reconciliation strategy

## Executive summary

**Verified today:** local gameplay stores remain the gameplay source of truth. The sync contracts are read-only projections from local Progress statistics and Inventory cosmetics. The authenticated repository can read and write versioned cloud snapshots, but no coordinator currently calls those sync methods or applies cloud values to local stores. The existing lifecycle coordinator loads legacy Profile, Progress, Inventory, and Settings models only.

**Recommendation:** reconcile Progress and Inventory independently after authentication and after local stores have completed validation/loading. Treat a missing cloud snapshot as distinct from a valid all-default snapshot. For first sync, preserve the only available valid domain; when both exist, merge only fields with defensible semantics. Never infer recency from cloud revision. Do not apply or overwrite data from an invalid source; retain it for recovery and surface a domain-specific issue.

Progress high score and maximum orbit can use `max`. Snapshot counters (`runsStarted`, `losses`, `shieldAbsorptions`) must not be added: they contain no event identity or synchronization watermark. A conservative max merge avoids lowering either observed snapshot but can undercount activity recorded on separate devices. Inventory ownership can be unioned as a set of catalog IDs, with a strict separation from GemWallet purchases, balance, and entitlements. Equipped cosmetics are device preferences with no timestamp; prefer the current valid local selection when both domains exist, and use cloud selection when local state is genuinely absent.

## Current architecture and ownership

### Verified current behavior

| Area | Current local representation | Cloud representation and current use |
| --- | --- | --- |
| Progress sync | `PlayerStatisticsStore` in account-scoped SharedPreferences: Survival runs started, collision losses, shield absorptions, best Survival run, and max orbit. A separate account-scoped `orbit_dash_survival_best` key also stores a best score. | Optional `sync` envelope under `players/{uid}/progress/data`, with a versioned v1 payload and revision. Sync reads/writes are explicit repository capabilities and are not connected to gameplay lifecycle. |
| Inventory sync | GemWallet's account-scoped serialized state holds balance, purchase item IDs/prices, and reward ledgers. `SkinStore` and `AppearanceStore` hold four equipped selections in separate account-scoped preferences. | Optional `sync` envelope under `players/{uid}/inventory/data`, with v1 owned cosmetic IDs and four equipped slots. It intentionally excludes currency, purchase records, reward ledgers, and payment data. |
| Legacy player models | `PlayerProgress` has level, XP, total XP, high score, total runs, and total distance. `PlayerInventory` has older owned-skin/item sets and one equipped skin. | Legacy reads load the raw domain document into those models; they do not decode the nested sync envelope. Legacy models are not the sources mapped by the v1 sync contracts. |
| Lifecycle | `PlayerLifecycleCoordinator` resolves identity, creates/loads profile, then loads legacy Progress, Inventory, and Settings in sequence. Its failure/retry state covers those operations. | No sync reconciliation, local store hydration, or sync retry operation exists in the lifecycle coordinator. |

The main game selects an account-scoped player ID from its supplied session, otherwise the local-player sentinel. It performs local preflight before loading stores; the wallet loads before cosmetics so equipped selections can be checked against purchased IDs. Progress mapping requires loaded statistics and combines the two local best-score copies with `max`. Inventory mapping requires loaded wallet and cosmetic stores and adds the four default item IDs to wallet purchased IDs.

### Progress contract and mutation paths

`PlayerSyncProgress` v1 contains exactly `highScore`, `runsStarted`, `losses`, `shieldAbsorptions`, and `maxOrbit`, plus schema version 1. Counters are nonnegative integers bounded by `LocalDataValidation.maxPersistedCounter`; `maxOrbit` is constrained to 2–5. The high score comes from the maximum of `PlayerStatisticsStore.bestRun` and the separate Survival best preference. Gameplay records run starts, losses, shield absorptions, and completed Survival runs through `PlayerStatisticsStore`; the main game also maintains its separate best-score key. Best score and max orbit are already monotonic locally. The counter update methods increment persisted values.

The legacy `PlayerProgress` model fields (level, XP, total XP, total runs, total distance) do not map into this contract. The current runtime does not use the XP/distance fields as authoritative gameplay state. Campaign completed stages are retained in statistics but excluded; achievements and daily challenges have separate stores/contracts and are excluded. Do not infer that omitted data is synchronized.

The cloud v1 decoder rejects unknown fields and schema versions other than 1. Invalid envelope/payload data causes sync load to fail as `invalidStoredData`; it is not silently defaulted. Missing envelope/document produces revision 0 and a null value. Explicit defaults are available but are a caller decision.

### Inventory contract and mutation paths

`PlayerSyncInventory` v1 covers four slots: ship, orbit, core, and trail. Ownership is a unique set of catalog-backed canonical IDs, including baseline defaults. Each selected item must be a known item in the corresponding slot and appear in ownership. The mapper projects purchased IDs from GemWallet and equipped IDs from `SkinStore`/`AppearanceStore`. Local cosmetic purchases mutate wallet balance and purchased IDs together; selection methods check ownership before changing their preference. Existing local selection loading falls back to the corresponding default when a selected name is malformed, unknown, or not owned.

The current catalogs are `shipSkins`, `orbitSkins`, `coreSkins`, and `trailSkins`. Sync validation checks IDs against those catalogs and enforces slot matching. Unknown IDs, missing default ownership, duplicate ownership, malformed IDs, wrong-slot selections, and unowned selections make the whole payload invalid. Catalog IDs are dynamic code data: a removed/renamed ID may invalidate an older cloud payload. No migration or alias migration is currently implemented by the sync decoder.

The four v1 cosmetic slots cover the current local cosmetic selections. However, cloud ownership is only a projection: it is not a purchase ledger and does not cover GemWallet balance, purchase prices, reward claims, wallet recovery state, or verified payment entitlements. Unioning cloud ownership must never grant balance, modify purchase records, or be treated as proof of real-money entitlement.

### Local validation and protection

`LocalDataPreflight` inspects account-scoped local wallet, statistics, achievements, daily challenges, skin selection, appearance selections, and best-score keys before gameplay store load. It distinguishes missing, present, and invalid and is read-only. The game stops feature-store loading when invalid domains exist. For invalid wallet data, `LocalDataQuarantine` preserves the raw supported preference value before loading is stopped. This is a useful protection precedent, but there is no equivalent automated cloud-to-local backup/quarantine or sync payload recovery implementation. Other local malformed fields are reported by preflight; do not assume all local state can be silently repaired.

## Progress reconciliation strategy

### Field-by-field recommendation

The recommendation is for snapshots, not for summing deltas. `max` preserves the greatest observed value for metrics that are intended to be monotonic, but the absence of event IDs/watermarks means it cannot recover additive activity split across offline devices.

| Field | Current meaning | Merge strategy | Reason | Risk |
| --- | --- | --- | --- | --- |
| `highScore` | Best Survival score; mapper already maxes two local representations. | `max(local, cloud)` when both are valid; take the sole valid source otherwise. | A best score is monotonic and a lower score cannot supersede it. | Score semantics/reset policy changes would invalidate this assumption; max cannot represent intentional reset. |
| `runsStarted` | Number of Survival runs begun, not completed. | `max(local, cloud)` as conservative snapshot merge; never add. | It is increment-only in the local store, but snapshots lack event identity and cannot distinguish shared history from disjoint events. Max avoids double-counting but may miss offline runs from the other device. | Result may undercount total runs. |
| `losses` | Number of runs ended in collision. | `max(local, cloud)`; never add. | Same counter semantics and limitations as `runsStarted`. | Result may undercount losses recorded separately on multiple devices. |
| `shieldAbsorptions` | Count of collisions absorbed by a shield. | `max(local, cloud)`; never add. | Same counter semantics and limitations; additions are not identifiable. | Result may undercount separate-device activity. |
| `maxOrbit` | Highest orbit count reached, 2–5. | `max(local, cloud)`. | It is a bounded high-water mark, already monotonic locally. | A future reset/season model would need explicit reset identity. |

For these current fields, the contract has no known resettable scalar. If future fields have reset semantics, they require an epoch/season or explicit source preference; plain `max` is unsafe across resets. Do not map legacy `PlayerProgress.totalRuns` into `runsStarted`: its definition is unspecified and the current mapper intentionally uses the local run-start counter. Do not add `PlayerProgress.totalRuns` to cloud or local counters.

An implementation must separately determine whether local domain data is **missing**, **valid**, or **invalid**. Current SharedPreferences store getters alone cannot establish this distinction because store defaults can look like valid defaults; use preflight metadata plus loaded stores, or add an explicit local sync state/provenance record in future implementation. Valid defaults are data when the contract says they are; missing is not interchangeable with a zero-valued document.

## Inventory reconciliation strategy

| Component | Recommended rule | Conditions and limits |
| --- | --- | --- |
| Owned IDs | Union valid local and cloud canonical ID sets when both snapshots are valid. | Validate every ID against the current catalog first. The union is a sync ownership set only; it must not credit currency or synthesize GemWallet purchase entries. Preserve a source/recovery record before applying union. |
| Equipped slots | If only one valid source exists, use it after ownership/catalog validation. If both exist, keep the current valid local selection per slot; use cloud only when local inventory is truly missing. | Selection is a preference, not monotonic progress; there is no selection timestamp or device precedence metadata. This default favors the active device and avoids unexpected appearance changes. Offer future user choice if account-wide appearance is desired. |
| Equipped but not owned | Reject source as invalid under v1; do not silently add ownership solely to legalize the selection. | Current contract requires every equipped ID to be owned. Repair would risk fabricating a cosmetic entitlement. |
| Invalid/unknown cosmetic ID | Do not drop it or write a repaired snapshot automatically. Preserve raw input for diagnosis/recovery and stop Inventory sync until a catalog migration or explicit resolution is available. | Current decoder rejects unknown IDs against the current catalog; catalog removals can therefore strand old payloads. |
| Defaults | Keep all four baseline defaults in merged ownership; validate default selection IDs. | Current v1 explicitly requires those defaults. |

Local missing ownership in the sync mapper may be complicated by current wallet loading: `GemWallet.load()` treats an undecodable/null wallet state as an empty wallet and writes a default state, while the game preflight currently blocks known invalid wallet data and quarantines the raw wallet value. Missing wallet state is not proof of zero historical purchases. Sync must not upload a local default/empty inventory until preflight/load state confirms that it is a genuine new local inventory rather than lost or unreadable data.

## Conflict scenarios and recommended outcomes

| Scenario | Recommended outcome |
| --- | --- |
| First player, no local or cloud data | After local preflight succeeds, use explicit v1 defaults for both domains; save each against that domain's loaded revision (normally 0). Defaults are initialization, not evidence that a domain was previously synced. |
| New authenticated account with pre-existing local gameplay data | Preserve and upload the valid local Progress snapshot. For Inventory, union valid local ownership/defaults and preserve local equipped choices. Do not replace with account defaults just because the UID is new. Local anonymous data is not account-linked today; account binding/migration needs an explicit product policy. |
| Returning account, cloud data but local domain absent | Apply the valid cloud domain to local gameplay state only after a recoverable local backup and domain-specific validation. Inventory cloud ownership cannot be written into wallet purchases/entitlements without a separate safe local representation. |
| Both local and cloud valid | Progress uses per-field rules above. Inventory unions ownership and retains local equipped selections per slot. Write merged cloud only if it differs and expected revision remains current. |
| Local appears newer in gameplay but cloud revision is higher | Ignore revision as recency evidence. Merge payload values by domain rules; revision only guards concurrent cloud writes. |
| One cloud domain missing, other present | Reconcile independently. Missing Progress does not imply missing Inventory and vice versa. Preserve the present domain and initialize the missing domain from valid local state or explicit defaults only when local state is genuinely absent. |
| Invalid/malformed local data | Stop writes and do not apply cloud over it automatically. Preserve/quarantine raw data where possible; request recovery/explicit resolution. Current wallet has a quarantine helper, while this is not a general cross-domain facility. |
| Invalid/malformed cloud data or future schema | Stop sync for that domain, do not overwrite it with current local data. Preserve diagnostic details and require compatible migration/client or recovery. Other domain may proceed independently. |
| Valid payloads represent different gameplay states | Apply field-specific merge. Do not select the whole payload based on timestamp/revision (no sync timestamp/provenance is present). For ambiguities, preserve valid source snapshots and expose conflict/recovery rather than guessing. |

## Revision semantics and conflict resolution

**Verified semantics:** Progress and Inventory have separate documents and independent integer revisions. A missing document or document without a `sync` envelope reads as `(revision: 0, value: null)`. A successful changed transaction writes `revision + 1`; identical payload with the matching expected revision is a no-op. The transaction checks the current domain revision against the caller's `expectedRevision`. Firestore may rerun a transaction callback under contention. A mismatch returns `staleRevision`; malformed stored envelopes/payloads are rejected. The revision counts accepted cloud payload changes for that domain. It is not a gameplay event count, time, device sequence, or proof of payload freshness relative to offline local play.

**Recommendation after `staleRevision`:** reread only the affected domain, validate it, recompute that domain's merge with the preserved local snapshot, and retry a bounded number of times using the newly read revision. Never retry the old payload unchanged. If repeated contention exhausts the bound, retain local/cloud snapshots and defer synchronization. Re-read-and-merge is safe for the proposed max/union rules, provided local state is not overwritten before recovery and no invalid source is involved. Equipped selection policy should be reevaluated using the same local-preference rule. If a merge policy is ambiguous or data is invalid, stop rather than auto-retry.

The current implementation supports independent reads and revision-checked writes, but not reconciliation, local restore, backup, or automatic retries. A client can build the proposed protocol above these interfaces; no change to the transaction implementation is needed for the basic flow. More robust conflict UX or catalog migration may require future interface/data additions.

## Bootstrap and first-sync policy

1. Resolve and bind the authenticated UID; never sync until the identity is recoverable and session-current.
2. Complete local preflight and load the required local stores. Do not map unloaded stores or continue on invalid local state.
3. Read Progress and Inventory cloud snapshots independently, retaining each revision and distinguishing missing from valid defaults. A read failure is not the same as missing.
4. For each domain: if cloud is missing and local is valid, upload local; if local is genuinely missing and cloud is valid, restore from cloud under the safety rules; if both valid, reconcile with the domain policy; if both missing, initialize explicit defaults. If either side is invalid, stop that domain and preserve both source states.
5. Before applying remote state locally, make a recoverable snapshot of local raw data. Validate the complete proposed result, then apply and verify persistence. For Inventory, do not translate remote ownership into wallet purchases or balance.
6. Save a changed merged cloud payload using the revision from the read. On stale revision, reread/merge/retry within a bound. Mark the domain synced only after local apply (when needed) and cloud write/no-op both succeed.

Bootstrap needs a reliable way to distinguish a truly absent local domain from a default produced by store initialization. `LocalDataPreflight` already reports local presence for existing preference domains but does not currently classify a versioned sync projection as present/missing/invalid. Add that distinction in the future coordinator or mapper integration. The local-only player and authenticated UID are distinct account scopes; transferring local-only data into a newly authenticated account should be deliberate and should not happen merely because a sign-in succeeded.

## Pure reconciliation implementation status (Milestone 4)

`lib/player_sync_reconciliation.dart` provides independent pure functions:
`reconcilePlayerSyncProgress` and `reconcilePlayerSyncInventory`. Each accepts
the existing `PlayerSyncDecodeResult<T>` for local and cloud inputs, so
`missing`, `valid`, and `invalid` remain distinct. Results report a typed
status (`merged`, `localOnly`, `cloudOnly`, `bootstrapRequired`, or
`invalidInput`), source, optional valid contract value, validation issues, and
whether the value is suitable for a later application decision. A bootstrap
result contains the explicit contract defaults; it does not initialize or
persist anything.

Progress uses `max` for high score, all three counters, and max orbit when both
inputs are valid. It preserves the sole valid input unchanged. Counters are
never summed. Inventory unions ownership and preserves each valid local
equipped selection when both snapshots are valid; the cloud-only case retains
cloud selections, and defaults are returned only for the explicit
missing/missing bootstrap outcome. The result exposes immutable ownership
additions by source and per-slot selection decisions. Contract construction
validates catalog membership, slot matching, default ownership, and equipped
ownership for the merged Inventory.

Either invalid input blocks its entire domain and yields no value. The engine
does not fall back to the other input or defaults, and does not repair or
partially apply invalid data. Progress and Inventory functions are separate,
so a blocked Inventory result does not prevent a caller from using a valid
Progress result. Existing decode results expose validation issues but do not
carry raw malformed payloads; a future caller/recovery layer must retain raw
source data separately if it needs byte-for-byte recovery. The engine itself
has no persistence, Firebase, authentication, lifecycle, coordinator, or
store-application behavior.

Focused coverage is in `test/player_sync_reconciliation_test.dart`.

## Failure and recovery policy

| Failure | Policy |
| --- | --- |
| Offline startup / transient network failure | Keep local gameplay available if local preflight succeeds; defer sync. Do not treat failed cloud reads as missing documents. Retry on a later connectivity/startup opportunity with backoff and a finite budget. |
| Network interruption during write | Outcome may be unknown to caller. Reread domain before retry; identical payload/no-op and expected revision make safe retry possible after reread. |
| Authentication expiration / identity change | Stop cloud operations, invalidate session work, and never carry an old UID snapshot into the new identity. Resume only after authenticated identity is re-established and snapshots are reread. |
| Permission denied | Stop retries for that domain/session; surface a clear sync status. Do not overwrite or downgrade local/cloud data. Retry only after auth/rules/permission state changes. |
| Malformed local/cloud data or unsupported schema | Stop sync for that domain; preserve raw snapshot and diagnostics; require recovery or compatible migration. Do not coerce to defaults or write over it. |
| Stale revision | Recoverable: reread that domain, validate, recompute merge, then bounded retry. Never blind retry. |
| Retry exhaustion/service failure | Keep local gameplay running, mark domain pending/failed, retain source snapshots, and retry later under policy. |
| App termination during sync | Make each domain operation restartable and idempotent. On next launch, reread cloud revisions and local stores; do not rely on an in-memory “write succeeded” flag. Treat local-apply/cloud-write split as a recoverable partial state. |

Sync failures should be domain-scoped: failure of Progress must not suppress valid Inventory sync, nor should Inventory failure cause a successful Progress write to be rolled back. Authentication/session invalidation is global to the session.

## Data safety requirements

- Never overwrite a valid local domain with remote data until a recoverable local snapshot exists and the remote payload validates for the current contract and catalog.
- Never overwrite a valid cloud domain from a default-valued local store when local presence is unknown, local validation failed, cloud read failed, or schema is unsupported.
- Preserve invalid raw data before any repair or normalization. Wallet quarantine exists for one local key; equivalent protection for Progress preferences, equipped selections, and cloud payloads is future work.
- Reconcile Progress and Inventory independently, because they have separate documents/revisions and different merge rules. Partial success is expected and must be represented explicitly in sync status.
- Within Inventory, validate ownership and all equipped slots as one logical snapshot before applying; do not partially accept a malformed inventory payload.
- Inventory union is safe only as the canonical sync list operation. It is not safe as a wallet/accounting merge and cannot establish purchase entitlement.
- Avoid destructive replacement of local counters: max merging can retain the observed maximum, but can still undercount separate-device increments. Keep the original snapshots/recovery metadata until an explicit resolution is confirmed.
- Record per-domain last successful revision and schema/version only after all steps for that domain complete. This metadata is not currently present.

## Proposed future Sync Coordinator responsibilities

The coordinator should:

- Bind every operation to a current authenticated UID and cancel/discard results when identity changes.
- Wait for validated local store readiness and distinguish missing, valid, and invalid local projections.
- Read Progress and Inventory independently, retaining payload, presence, revision, and decode diagnostics.
- Apply the documented, domain-specific merge rules without changing wallet currency, purchase records, or entitlement state.
- Snapshot/backup local values before remote application; validate and verify writes to local preferences.
- Save only changed cloud payloads with the exact revision read; handle no-op, stale, malformed, permission, and service outcomes distinctly.
- Keep per-domain sync status and retry independently with bounded backoff; never mistake read/write failure for missing data.
- Resume safely after app termination by rereading state and revisions.
- Expose enough diagnostics for recovery without leaking backend exception details or another user's data.

It should not treat cloud revision as freshness, add counters, silently discard unknown IDs, or repair malformed data by replacing it with defaults.

## Next milestone implementation sequence

1. Decide local-only to authenticated-account migration behavior and whether the active-device equipped preference should remain the permanent tie-breaker.
2. Define local presence/provenance metadata for sync projections and backup/restore behavior, including verified write completion.
3. Add pure reconciliation functions for Progress and Inventory with explicit invalid/missing handling and targeted unit coverage.
4. Add coordinator orchestration using the current repository methods, per-domain status, identity cancellation, and bounded stale-revision recovery.
5. Integrate after local preflight/store readiness; keep gameplay usable during recoverable sync failures.
6. Validate restart/partial-success, malformed-data preservation, catalog change, and multi-device offline cases before enabling automatic lifecycle sync.

## Open questions

- Should an existing anonymous/local-player save migrate automatically on first sign-in, require explicit user choice, or remain separate? Current stores are account-scoped, and no migration is implemented.
- Is active-device equipped cosmetics the desired conflict policy, or should account-wide latest selection/user choice be introduced with timestamps or provenance?
- Are the three count fields intentionally lifetime monotonic metrics? If exact cross-device totals are required, the current snapshots are insufficient; an event log, operation IDs, or mergeable counters would be required.
- Should unknown catalog IDs block the complete Inventory domain as v1 does, or should future contracts preserve opaque IDs while excluding them from equipped choices? Current behavior is strict rejection.
- What recovery UI/retention period is required for quarantined local/cloud data and repeated conflicts?
- Should the older `PlayerProgress` and `PlayerInventory` legacy cloud fields be migrated into sync v1? Their current field semantics do not fully match v1, so automatic mapping is not established.

## Evidence inspected

This design was checked against `lib/player_sync_contracts.dart`, `lib/player_sync_mappers.dart`, `lib/player_statistics.dart`, `lib/player_models.dart`, `lib/skins.dart`, `lib/gem_wallet.dart`, `lib/local_data_validation.dart`, `lib/local_data_preflight.dart`, `lib/local_data_quarantine.dart`, `lib/main.dart`, all files under `lib/data/player/`, `docs/player_sync_contracts.md`, and the focused sync, lifecycle, local preflight, statistics, and cosmetic store tests. The existing tests verify contracts, projections, authenticated delegation, revision conflicts/no-ops, and lifecycle loading; they do not implement or validate reconciliation behavior.
