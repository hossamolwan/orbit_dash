# M6.2 Verified Domain Backups

`PlayerSyncBackupCreator` creates one immutable local backup for the existing
Progress or Inventory recovery domain. It requires an authenticated
`PlayerIdentitySnapshot`, a matching UID/domain-bound `PlayerSyncRecoveryStore`,
and already-loaded local stores. The backup operation does not load or mutate
gameplay stores. It waits for pending store writes to finish, then takes the
read-only projections from `PlayerSyncMappers`.

The v1 envelope is deterministic JSON with these fields:

- `version`: envelope version `1`.
- `uid`, `domain`, `recordId`: binding to the authenticated player, recovery
  domain, and immutable storage ID.
- `snapshot`: the validated `PlayerSyncProgress` or `PlayerSyncInventory` v1
  contract map.
- `checksum`: eight lowercase hexadecimal characters containing CRC-32 over
  the canonical JSON of every other envelope field.

Map keys are sorted recursively before JSON serialization; list order is kept.
Equivalent envelope content therefore produces the same checksum. CRC-32 detects
accidental corruption or serialization differences only. It is not proof of
authenticity and does not protect against deliberate edits. No creation timestamp
is included; the storage API does not provide a clock or timestamp authority.

Progress contains the canonical five-field Progress contract. Its `highScore`
uses the existing mapper's maximum across the loaded statistics value and the
account-scoped secondary best-score key. A missing secondary key contributes
zero; the v1 contract does not preserve whether a zero came from a missing key
or a stored zero. Inventory contains canonical cosmetic catalog ownership IDs
and equipped slots. It does not serialize the wallet JSON, balances, purchase
prices/history, reward ledgers, payment data, or real-money entitlement claims.
The owned catalog IDs are the established Inventory projection and do not prove
purchase entitlement.

After the create-only storage write, the creator reads the record back, verifies
envelope syntax/version/required fields, UID/domain/record ID binding, domain
contract validity, and CRC-32, then compares the decoded snapshot with the
captured DTO. A missing or unreadable read-back, mismatch, or corrupt envelope
does not return a verified result. A failed record is retained for diagnosis;
the creator does not delete it. Results distinguish existing IDs, scope and
snapshot failures, storage/read-back failures, and verification failures without
including snapshot contents in error text.

The stores must already be loaded by the caller. Their earlier load process may
have normalized defaults or migrated local state; this milestone cannot recover
raw pre-load values or prove that the local source was never previously
normalized. The DTO backup also does not preserve raw key presence, legacy
serialization, or Progress completed-stage history. Capturing a fully lossless
raw recovery image requires a separate, explicitly scoped raw snapshot design.
The source read spans multiple local values and is not a transaction; Shared
Preferences provides no atomic snapshot or power-loss durability guarantee.

This milestone creates and verifies backups only. It does not restore data,
apply snapshots, orchestrate recovery or sync, schedule backups, or access cloud
services.
