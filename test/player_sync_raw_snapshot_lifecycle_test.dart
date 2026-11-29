import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/player_identity.dart';
import 'package:orbit_dash/player_sync_raw_snapshot.dart';
import 'package:orbit_dash/player_sync_raw_snapshot_lifecycle.dart';
import 'package:orbit_dash/player_sync_recovery_storage.dart';

void main() {
  group('PlayerSyncRawSnapshotLifecycleEvaluator', () {
    test('central maximum is ten and applies independently per domain', () {
      expect(playerSyncRawSnapshotMaximumPerDomain, 10);
      final progress = _evaluate(
        RecoveryDomain.progress,
        _verified('p', 11),
        newest: RecoveryRecordId('p-00'),
      );
      final inventory = _evaluate(
        RecoveryDomain.inventory,
        _verified('i', 12, domain: RecoveryDomain.inventory),
        newest: RecoveryRecordId('i-00'),
      );

      expect(progress.currentSnapshotCount, 11);
      expect(progress.numberOverLimit, 1);
      expect(inventory.currentSnapshotCount, 12);
      expect(inventory.numberOverLimit, 2);
      expect(
        progress.reviewCandidates.every(
          (r) => r.recordId.value.startsWith('p-'),
        ),
        isTrue,
      );
      expect(
        inventory.reviewCandidates.every(
          (r) => r.recordId.value.startsWith('i-'),
        ),
        isTrue,
      );
      expect(
        progress.records
            .singleWhere((r) => r.recordId.value == 'p-00')
            .isReviewCandidate,
        isFalse,
      );
      expect(
        inventory.records
            .singleWhere((r) => r.recordId.value == 'i-00')
            .isReviewCandidate,
        isFalse,
      );
    });

    test(
      'protects the sole verified record even when other records are uncertain',
      () {
        final records = [
          _inspection(
            'only-good',
            RecoveryDomain.progress,
            PlayerSyncRawSnapshotInspectionStatus.verified,
          ),
          ...List.generate(
            10,
            (index) => _inspection(
              'bad-$index',
              RecoveryDomain.progress,
              PlayerSyncRawSnapshotInspectionStatus.invalid,
            ),
          ),
        ];
        final plan = _evaluate(RecoveryDomain.progress, records);

        final only = plan.records.singleWhere(
          (record) => record.recordId.value == 'only-good',
        );
        expect(
          only.disposition,
          PlayerSyncRawSnapshotLifecycleDisposition.retain,
        );
        expect(only.reason, PlayerSyncRawSnapshotLifecycleReason.onlyVerified);
        expect(plan.reviewCandidates, isEmpty);
        expect(plan.canSafelySatisfyLimit, isFalse);
      },
    );

    test('no verified snapshots means no candidates are authorized', () {
      final records = List.generate(
        11,
        (index) => _inspection(
          'bad-$index',
          RecoveryDomain.progress,
          PlayerSyncRawSnapshotInspectionStatus.invalid,
        ),
      );
      final plan = _evaluate(RecoveryDomain.progress, records);
      expect(plan.reviewCandidates, isEmpty);
      expect(plan.deletionAuthorized, isFalse);
      expect(plan.canSafelySatisfyLimit, isFalse);
    });

    test(
      'unverified, corrupted, invalid, and unreadable records fail closed',
      () {
        final records = [
          _inspection(
            'unverified',
            RecoveryDomain.progress,
            PlayerSyncRawSnapshotInspectionStatus.verified,
            completeMetadata: false,
          ),
          _inspection(
            'corrupted',
            RecoveryDomain.progress,
            PlayerSyncRawSnapshotInspectionStatus.corrupted,
          ),
          _inspection(
            'invalid',
            RecoveryDomain.progress,
            PlayerSyncRawSnapshotInspectionStatus.invalid,
          ),
          _inspection(
            'unreadable',
            RecoveryDomain.progress,
            PlayerSyncRawSnapshotInspectionStatus.unreadable,
          ),
          ..._verified('good', 8),
        ];
        final plan = _evaluate(
          RecoveryDomain.progress,
          records,
          newest: RecoveryRecordId('good-00'),
        );
        expect(
          plan.status,
          PlayerSyncRawSnapshotLifecycleStatus.uncertainRecords,
        );
        expect(plan.reviewCandidates, isEmpty);
        expect(
          plan.records.map((r) => r.classification),
          containsAll([
            PlayerSyncRawSnapshotLifecycleClassification.unverified,
            PlayerSyncRawSnapshotLifecycleClassification.corrupted,
            PlayerSyncRawSnapshotLifecycleClassification.invalid,
            PlayerSyncRawSnapshotLifecycleClassification.unreadable,
          ]),
        );
      },
    );

    test('under-limit, empty, and exact-boundary catalogs retain deterministically', () {
      final under = _evaluate(RecoveryDomain.progress, _verified('under', 3));
      final empty = _evaluate(RecoveryDomain.progress, const []);
      final boundary = _evaluate(
        RecoveryDomain.progress,
        _verified('exact', 10),
      );

      expect(under.isWithinLimit, isTrue);
      expect(under.reviewCandidates, isEmpty);
      expect(empty.currentSnapshotCount, 0);
      expect(empty.isWithinLimit, isTrue);
      expect(empty.canSafelySatisfyLimit, isTrue);
      expect(boundary.currentSnapshotCount, 10);
      expect(boundary.numberOverLimit, 0);
      expect(boundary.reviewCandidates, isEmpty);
      expect(
        _signature(under),
        _signature(_evaluate(RecoveryDomain.progress, _verified('under', 3))),
      );
    });

    test('over-limit verified records yield review candidates but never deletion authorization', () {
      final newest = RecoveryRecordId('snap-10');
      final plan = _evaluate(
        RecoveryDomain.progress,
        _verified('snap', 12),
        newest: newest,
      );

      expect(plan.status, PlayerSyncRawSnapshotLifecycleStatus.evaluated);
      expect(plan.isWithinLimit, isFalse);
      expect(plan.numberOverLimit, 2);
      expect(plan.canSafelySatisfyLimit, isTrue);
      expect(plan.reviewCandidates, hasLength(11));
      expect(
        plan.records.singleWhere((r) => r.recordId == newest).isReviewCandidate,
        isFalse,
      );
      expect(
        plan.reviewCandidates,
        everyElement(
          isA<PlayerSyncRawSnapshotLifecycleRecord>().having(
            (r) => r.disposition,
            'disposition',
            PlayerSyncRawSnapshotLifecycleDisposition.reviewCandidate,
          ),
        ),
      );
      expect(plan.deletionAuthorized, isFalse);
    });

    test('ambiguous newest ordering preserves every record', () {
      final plan = _evaluate(
        RecoveryDomain.progress,
        _verified('ambiguous', 11),
      );
      expect(
        plan.status,
        PlayerSyncRawSnapshotLifecycleStatus.ambiguousOrdering,
      );
      expect(plan.reviewCandidates, isEmpty);
      expect(plan.retainedRecords, hasLength(11));
      expect(plan.canSafelySatisfyLimit, isFalse);
    });

    test('insufficient conservative candidates are reported without weakening protection', () {
      final records = [
        ..._verified('one', 1),
        ...List.generate(
          10,
          (index) => _inspection(
            'unknown-$index',
            RecoveryDomain.progress,
            PlayerSyncRawSnapshotInspectionStatus.unreadable,
          ),
        ),
      ];
      final plan = _evaluate(
        RecoveryDomain.progress,
        records,
        newest: RecoveryRecordId('one-00'),
      );
      expect(plan.numberOverLimit, 1);
      expect(plan.reviewCandidates, isEmpty);
      expect(plan.canSafelySatisfyLimit, isFalse);
      expect(plan.retainedRecords, hasLength(11));
    });

    test('catalog, configuration, scope, and domain failures retain data', () {
      final valid = _catalog(RecoveryDomain.progress, _verified('keep', 2));
      final failedCatalog = _evaluate(
        RecoveryDomain.progress,
        const [],
        catalogStatus: PlayerSyncRawSnapshotCatalogStatus.discoveryFailed,
      );
      final invalidIdentity = _evaluate(
        RecoveryDomain.progress,
        const [],
        catalogStatus: PlayerSyncRawSnapshotCatalogStatus.invalidIdentity,
      );
      final storeScopeFailure = _evaluate(
        RecoveryDomain.progress,
        const [],
        catalogStatus: PlayerSyncRawSnapshotCatalogStatus.storeScopeMismatch,
      );
      final invalidConfig = _evaluate(
        RecoveryDomain.progress,
        _verified('keep', 2),
        maximum: 11,
      );
      final scopeMismatch = _evaluate(RecoveryDomain.progress, [
        _inspection(
          'foreign-scope',
          RecoveryDomain.progress,
          PlayerSyncRawSnapshotInspectionStatus.verified,
          scopeKind: PlayerSyncRawSnapshotScopeKind.local,
        ),
      ]);
      final domainMismatch = PlayerSyncRawSnapshotLifecycleEvaluator.evaluate(
        catalog: valid,
        domain: RecoveryDomain.inventory,
        configuration: _configuration(),
      );
      final emptyScopeMismatch =
          PlayerSyncRawSnapshotLifecycleEvaluator.evaluate(
            catalog: _catalog(
              RecoveryDomain.progress,
              const [],
              scopeKind: PlayerSyncRawSnapshotScopeKind.local,
            ),
            domain: RecoveryDomain.progress,
            configuration: _configuration(),
          );
      final differentUid = PlayerSyncRawSnapshotLifecycleEvaluator.evaluate(
        catalog: _catalog(RecoveryDomain.progress, _verified('keep', 2)),
        domain: RecoveryDomain.progress,
        configuration: _configuration(
          identity: const PlayerIdentitySnapshot(
            status: PlayerIdentityStatus.authenticated,
            identity: PlayerIdentity(id: 'another-owner'),
          ),
        ),
      );
      final invalidExpectedIdentity =
          PlayerSyncRawSnapshotLifecycleEvaluator.evaluate(
            catalog: valid,
            domain: RecoveryDomain.progress,
            configuration: _configuration(
              identity: const PlayerIdentitySnapshot(
                status: PlayerIdentityStatus.initializing,
              ),
            ),
          );
      final missingScopeBinding =
          PlayerSyncRawSnapshotLifecycleEvaluator.evaluate(
            catalog: PlayerSyncRawSnapshotCatalogResult(
              domain: RecoveryDomain.progress,
              status: PlayerSyncRawSnapshotCatalogStatus.complete,
              scopeKind: PlayerSyncRawSnapshotScopeKind.authenticatedUid,
              records: const [],
            ),
            domain: RecoveryDomain.progress,
            configuration: _configuration(),
          );

      expect(
        failedCatalog.status,
        PlayerSyncRawSnapshotLifecycleStatus.catalogFailed,
      );
      expect(
        invalidIdentity.status,
        PlayerSyncRawSnapshotLifecycleStatus.invalidIdentity,
      );
      expect(
        storeScopeFailure.status,
        PlayerSyncRawSnapshotLifecycleStatus.scopeMismatch,
      );
      expect(
        invalidConfig.status,
        PlayerSyncRawSnapshotLifecycleStatus.invalidConfiguration,
      );
      expect(
        scopeMismatch.status,
        PlayerSyncRawSnapshotLifecycleStatus.scopeMismatch,
      );
      expect(
        domainMismatch.status,
        PlayerSyncRawSnapshotLifecycleStatus.domainMismatch,
      );
      expect(
        emptyScopeMismatch.status,
        PlayerSyncRawSnapshotLifecycleStatus.scopeMismatch,
      );
      expect(
        differentUid.status,
        PlayerSyncRawSnapshotLifecycleStatus.scopeMismatch,
      );
      expect(
        invalidExpectedIdentity.status,
        PlayerSyncRawSnapshotLifecycleStatus.invalidIdentity,
      );
      expect(
        missingScopeBinding.status,
        PlayerSyncRawSnapshotLifecycleStatus.scopeMismatch,
      );
      for (final plan in [
        failedCatalog,
        invalidIdentity,
        storeScopeFailure,
        invalidConfig,
        scopeMismatch,
        domainMismatch,
        emptyScopeMismatch,
        differentUid,
        invalidExpectedIdentity,
        missingScopeBinding,
      ]) {
        expect(plan.reviewCandidates, isEmpty);
        expect(plan.canSafelySatisfyLimit, isFalse);
      }
    });

    test('catalog per-record verification failures fail closed', () {
      final records = [
        ..._verified('ok', 10),
        _inspection(
          'checksum',
          RecoveryDomain.progress,
          PlayerSyncRawSnapshotInspectionStatus.corrupted,
        ),
      ];
      final plan = _evaluate(
        RecoveryDomain.progress,
        records,
        newest: RecoveryRecordId('ok-00'),
      );
      expect(
        plan.status,
        PlayerSyncRawSnapshotLifecycleStatus.uncertainRecords,
      );
      expect(plan.reviewCandidates, isEmpty);
      expect(plan.canSafelySatisfyLimit, isFalse);
    });

    test('repeated evaluation is pure and has stable record and candidate ordering', () {
      final unordered = [..._verified('order', 12).reversed];
      final catalog = _catalog(RecoveryDomain.inventory, unordered);
      final config = _configuration(
        newest: RecoveryRecordId('order-11'),
        scope: PlayerSyncRawSnapshotScopeKind.authenticatedUid,
      );
      final first = PlayerSyncRawSnapshotLifecycleEvaluator.evaluate(
        catalog: catalog,
        domain: RecoveryDomain.inventory,
        configuration: config,
      );
      final second = PlayerSyncRawSnapshotLifecycleEvaluator.evaluate(
        catalog: catalog,
        domain: RecoveryDomain.inventory,
        configuration: config,
      );
      expect(_signature(first), _signature(second));
      expect(
        first.records.map((record) => record.recordId.value),
        orderedEquals(
          first.records.map((record) => record.recordId.value).toList()..sort(),
        ),
      );
      expect(
        first.reviewCandidates.map((record) => record.recordId.value),
        orderedEquals(
          second.reviewCandidates.map((record) => record.recordId.value),
        ),
      );
      expect(
        catalog.records.map((r) => r.recordId.value),
        unordered.map((r) => r.recordId.value),
      );
    });
  });
}

PlayerSyncRawSnapshotLifecycleConfiguration _configuration({
  int maximum = playerSyncRawSnapshotMaximumPerDomain,
  PlayerSyncRawSnapshotScopeKind scope =
      PlayerSyncRawSnapshotScopeKind.authenticatedUid,
  RecoveryRecordId? newest,
  PlayerIdentitySnapshot? identity,
}) => PlayerSyncRawSnapshotLifecycleConfiguration(
  maximumSnapshotCount: maximum,
  expectedIdentity: identity ?? _identityForScope(scope),
  newestVerifiedRecordId: newest,
);

PlayerSyncRawSnapshotLifecyclePlan _evaluate(
  RecoveryDomain domain,
  List<PlayerSyncRawSnapshotInspection> records, {
  RecoveryDomain? catalogDomain,
  RecoveryRecordId? newest,
  int maximum = playerSyncRawSnapshotMaximumPerDomain,
  PlayerSyncRawSnapshotCatalogStatus catalogStatus =
      PlayerSyncRawSnapshotCatalogStatus.complete,
}) => PlayerSyncRawSnapshotLifecycleEvaluator.evaluate(
  catalog: _catalog(catalogDomain ?? domain, records, status: catalogStatus),
  domain: domain,
  configuration: _configuration(maximum: maximum, newest: newest),
);

PlayerSyncRawSnapshotCatalogResult _catalog(
  RecoveryDomain domain,
  List<PlayerSyncRawSnapshotInspection> records, {
  PlayerSyncRawSnapshotCatalogStatus status =
      PlayerSyncRawSnapshotCatalogStatus.complete,
  PlayerSyncRawSnapshotScopeKind scopeKind =
      PlayerSyncRawSnapshotScopeKind.authenticatedUid,
}) => PlayerSyncRawSnapshotCatalogResult(
  domain: domain,
  status: status,
  scopeKind: scopeKind,
  scopeBinding: PlayerSyncRawSnapshotScopeBinding.forIdentity(
    _identityForScope(scopeKind),
  ),
  records: records,
);

PlayerIdentitySnapshot _identityForScope(
  PlayerSyncRawSnapshotScopeKind scopeKind,
) => scopeKind == PlayerSyncRawSnapshotScopeKind.local
    ? const PlayerIdentitySnapshot(status: PlayerIdentityStatus.unauthenticated)
    : const PlayerIdentitySnapshot(
        status: PlayerIdentityStatus.authenticated,
        identity: PlayerIdentity(id: 'lifecycle-test-owner'),
      );

List<PlayerSyncRawSnapshotInspection> _verified(
  String prefix,
  int count, {
  RecoveryDomain domain = RecoveryDomain.progress,
}) => List.generate(
  count,
  (index) => _inspection(
    '$prefix-${index.toString().padLeft(2, '0')}',
    domain,
    PlayerSyncRawSnapshotInspectionStatus.verified,
  ),
);

PlayerSyncRawSnapshotInspection _inspection(
  String id,
  RecoveryDomain domain,
  PlayerSyncRawSnapshotInspectionStatus status, {
  PlayerSyncRawSnapshotScopeKind? scopeKind =
      PlayerSyncRawSnapshotScopeKind.authenticatedUid,
  bool completeMetadata = true,
}) => PlayerSyncRawSnapshotInspection(
  recordId: RecoveryRecordId(id),
  expectedDomain: domain,
  status: status,
  scopeKind: completeMetadata ? scopeKind : null,
  snapshotVersion:
      completeMetadata &&
          status == PlayerSyncRawSnapshotInspectionStatus.verified
      ? 1
      : null,
);

String _signature(PlayerSyncRawSnapshotLifecyclePlan plan) => [
  plan.status.name,
  plan.domain.name,
  '${plan.currentSnapshotCount}',
  '${plan.numberOverLimit}',
  '${plan.canSafelySatisfyLimit}',
  for (final record in plan.records)
    '${record.recordId.value}:${record.classification.name}:${record.disposition.name}:${record.reason.name}',
].join('|');
