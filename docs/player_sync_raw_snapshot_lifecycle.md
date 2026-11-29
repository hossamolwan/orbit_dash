# M6.7 Raw Snapshot Lifecycle Policy

`PlayerSyncRawSnapshotLifecycleEvaluator` evaluates one completed
`PlayerSyncRawSnapshotCatalogResult` for one domain. It is a pure function over
catalog metadata: it has no recovery-store reference, sees no raw snapshot or
wallet payload, and performs no reads or writes. The shared per-domain maximum
is `playerSyncRawSnapshotMaximumPerDomain` (10). A policy may use a stricter
positive limit, but cannot configure a value above 10. Progress and Inventory
are evaluated separately; neither result changes the other domain's count or
plan.

## Classification and protection

Catalog `verified` records are lifecycle `verified` only when verification
metadata is present and the scope kind matches the configured expected scope.
A `verified` catalog entry missing required metadata is `unverified`. Catalog
`corrupted`, `invalid`, and `unreadable` records keep their respective
classifications. Any unverified, corrupted, invalid, or unreadable record
makes the evaluation conservative: all records are retained and no review
candidates are emitted. Catalog discovery failure, invalid identity, store
scope mismatch, domain mismatch, duplicate IDs, invalid configuration, and
uncertain scope likewise fail closed.

All records are retained while the catalog is within the configured limit. If
there is one verified record, it is protected as the only and newest verified
snapshot. If there are multiple verified records and the domain is over its
limit, the caller must supply `newestVerifiedRecordId` based on a trustworthy
ordering source. Record IDs are opaque and catalog output is sorted
lexically for stable presentation; lexical order is not creation or recency
order. Missing or inconsistent newest-record input yields
`ambiguousOrdering`, retains every record, and produces no candidates. This
module validates that the supplied newest ID is one of the verified records;
it cannot independently prove the external ordering claim.

The catalog result carries an opaque scope binding (without exposing the UID)
and its `complete` status means the existing catalog checked the supplied
identity against the bound store UID. The evaluator matches that binding to
the configured identity snapshot and checks the scope kind. Results lacking a
binding, or bound to a different UID/local scope, fail with `scopeMismatch`.

With a complete, certain catalog, an unambiguous newest verified record, and
enough other verified records to cover the over-limit count, the other
verified records are labeled `reviewCandidate`. The result can contain more
candidates than the exact number over limit so a later deliberate review can
choose among them. Unverified records are never treated as verified recovery
replacements. Corrupted, invalid, unreadable, and uncertain records are never
candidates. If conservative candidates are insufficient, the plan reports
`canSafelySatisfyLimit: false` and preserves every record.

Candidate status is not deletion authorization. The plan exposes
`deletionAuthorized == false` unconditionally. Any future explicit deletion
must continue through the M6.6 `PlayerSyncRawSnapshotDeleter`, which performs
its own fresh read and verification and read-back check. M6.7 does not call
that service and does not delete, rewrite, capture, restore, migrate, sync, or
clean up records.

## Determinism and storage limits

Output records and review candidates are sorted by validated record ID, so
identical inputs produce identical plans. Catalog-level discovery failures
have unknown counts and are represented with null count/over-limit fields;
they are never silently interpreted as an empty catalog.

Lifecycle evaluation changes no SharedPreferences guarantees. The existing
backend does not provide database-grade transactions, conditional atomic
deletion, cross-isolate/process coordination, or power-loss durability beyond
the plugin/platform guarantees. The M6.6 read-check/delete interval remains
non-transactional. A lifecycle plan does not improve persistence durability or
guarantee that any snapshot survives device failure or power loss.
