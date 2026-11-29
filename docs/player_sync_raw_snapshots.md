# M6.3 Raw Local Snapshot Foundation

`PlayerSyncRawSnapshotCapture` reads the account-scoped SharedPreferences
source keys directly. It does not call `load()` on Progress, wallet, ship, or
appearance stores. The result is an immutable in-memory snapshot that can be
serialized deterministically; M6.3 does not save it to recovery storage, restore
it, or apply it to gameplay state.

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
produce a snapshot spanning more than one instant. Returning/serializing the
snapshot does not establish durable persistence; a later recovery-storage write
and read-back protocol would be a separate step. CRC-32 detects accidental
corruption, not tampering.
