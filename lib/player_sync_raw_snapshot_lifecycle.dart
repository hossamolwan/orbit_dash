import 'player_sync_raw_snapshot.dart';
import 'player_sync_recovery_storage.dart';
import 'player_identity.dart';

/// Hard upper bound shared by Progress and Inventory policy evaluations.
const int playerSyncRawSnapshotMaximumPerDomain = 10;

enum PlayerSyncRawSnapshotLifecycleStatus {
  evaluated,
  invalidConfiguration,
  invalidIdentity,
  catalogFailed,
  domainMismatch,
  scopeMismatch,
  uncertainRecords,
  ambiguousOrdering,
}

enum PlayerSyncRawSnapshotLifecycleClassification {
  verified,
  unverified,
  corrupted,
  invalid,
  unreadable,
}

enum PlayerSyncRawSnapshotLifecycleDisposition { retain, reviewCandidate }

enum PlayerSyncRawSnapshotLifecycleReason {
  withinLimit,
  newestVerified,
  onlyVerified,
  otherVerified,
  unverified,
  corrupted,
  invalid,
  unreadable,
  uncertainEvaluation,
}

/// Per-domain policy input. A stricter limit may be configured, but it cannot
/// exceed the centrally defined maximum. If multiple snapshots verify, the
/// caller must identify the newest record from a trustworthy external ordering
/// source; record IDs themselves are opaque and not chronological.
final class PlayerSyncRawSnapshotLifecycleConfiguration {
  const PlayerSyncRawSnapshotLifecycleConfiguration({
    this.maximumSnapshotCount = playerSyncRawSnapshotMaximumPerDomain,
    required this.expectedIdentity,
    this.newestVerifiedRecordId,
  });

  final int maximumSnapshotCount;
  final PlayerIdentitySnapshot expectedIdentity;
  final RecoveryRecordId? newestVerifiedRecordId;
}

final class PlayerSyncRawSnapshotLifecycleRecord {
  const PlayerSyncRawSnapshotLifecycleRecord({
    required this.recordId,
    required this.classification,
    required this.disposition,
    required this.reason,
  });

  final RecoveryRecordId recordId;
  final PlayerSyncRawSnapshotLifecycleClassification classification;
  final PlayerSyncRawSnapshotLifecycleDisposition disposition;
  final PlayerSyncRawSnapshotLifecycleReason reason;

  bool get isReviewCandidate =>
      disposition == PlayerSyncRawSnapshotLifecycleDisposition.reviewCandidate;
}

/// Immutable, payload-free result of evaluating one catalog/domain.
final class PlayerSyncRawSnapshotLifecyclePlan {
  PlayerSyncRawSnapshotLifecyclePlan({
    required this.domain,
    required this.status,
    required this.maximumSnapshotCount,
    required this.currentSnapshotCount,
    required this.isWithinLimit,
    required this.numberOverLimit,
    required this.canSafelySatisfyLimit,
    required Iterable<PlayerSyncRawSnapshotLifecycleRecord> records,
  }) : records = List.unmodifiable(records);

  final RecoveryDomain domain;
  final PlayerSyncRawSnapshotLifecycleStatus status;
  final int maximumSnapshotCount;

  /// Null means catalog validation/discovery did not establish a count.
  final int? currentSnapshotCount;
  final bool? isWithinLimit;
  final int? numberOverLimit;
  final bool canSafelySatisfyLimit;
  final List<PlayerSyncRawSnapshotLifecycleRecord> records;

  List<PlayerSyncRawSnapshotLifecycleRecord> get retainedRecords =>
      List.unmodifiable(records.where((record) => !record.isReviewCandidate));

  List<PlayerSyncRawSnapshotLifecycleRecord> get reviewCandidates =>
      List.unmodifiable(records.where((record) => record.isReviewCandidate));

  /// Candidate classification is advisory and never authorizes deletion.
  bool get deletionAuthorized => false;
}

/// Pure evaluator over already inspected catalog metadata. It never performs
/// storage access or mutation and never sees snapshot payload bytes.
abstract final class PlayerSyncRawSnapshotLifecycleEvaluator {
  static PlayerSyncRawSnapshotLifecyclePlan evaluate({
    required PlayerSyncRawSnapshotCatalogResult catalog,
    required RecoveryDomain domain,
    required PlayerSyncRawSnapshotLifecycleConfiguration configuration,
  }) {
    final maximum = configuration.maximumSnapshotCount;
    if (maximum < 1 || maximum > playerSyncRawSnapshotMaximumPerDomain) {
      return _failed(
        domain,
        maximum,
        PlayerSyncRawSnapshotLifecycleStatus.invalidConfiguration,
        records: catalog.records,
      );
    }
    final expectedBinding = PlayerSyncRawSnapshotScopeBinding.forIdentity(
      configuration.expectedIdentity,
    );
    if (expectedBinding == null) {
      return _failed(
        domain,
        maximum,
        PlayerSyncRawSnapshotLifecycleStatus.invalidIdentity,
        records: catalog.records,
      );
    }
    if (catalog.status != PlayerSyncRawSnapshotCatalogStatus.complete) {
      final failureStatus = switch (catalog.status) {
        PlayerSyncRawSnapshotCatalogStatus.invalidIdentity =>
          PlayerSyncRawSnapshotLifecycleStatus.invalidIdentity,
        PlayerSyncRawSnapshotCatalogStatus.storeScopeMismatch =>
          PlayerSyncRawSnapshotLifecycleStatus.scopeMismatch,
        PlayerSyncRawSnapshotCatalogStatus.domainMismatch =>
          PlayerSyncRawSnapshotLifecycleStatus.domainMismatch,
        PlayerSyncRawSnapshotCatalogStatus.discoveryFailed =>
          PlayerSyncRawSnapshotLifecycleStatus.catalogFailed,
        PlayerSyncRawSnapshotCatalogStatus.complete =>
          PlayerSyncRawSnapshotLifecycleStatus.evaluated,
      };
      return _failed(domain, maximum, failureStatus, records: catalog.records);
    }
    if (catalog.scopeBinding == null ||
        !catalog.scopeBinding!.matches(configuration.expectedIdentity) ||
        catalog.scopeKind != expectedBinding.scopeKind) {
      return _failed(
        domain,
        maximum,
        PlayerSyncRawSnapshotLifecycleStatus.scopeMismatch,
        records: catalog.records,
      );
    }
    if (catalog.domain != domain ||
        catalog.records.any((record) => record.expectedDomain != domain)) {
      return _failed(
        domain,
        maximum,
        PlayerSyncRawSnapshotLifecycleStatus.domainMismatch,
      );
    }

    final sorted = catalog.records.toList()
      ..sort(
        (first, second) =>
            first.recordId.value.compareTo(second.recordId.value),
      );
    if (sorted.map((record) => record.recordId.value).toSet().length !=
        sorted.length) {
      return _failed(
        domain,
        maximum,
        PlayerSyncRawSnapshotLifecycleStatus.uncertainRecords,
        records: sorted,
      );
    }

    final classifications =
        <String, PlayerSyncRawSnapshotLifecycleClassification>{};
    var uncertain = false;
    var scopeMismatch = false;
    for (final record in sorted) {
      final classification = switch (record.status) {
        PlayerSyncRawSnapshotInspectionStatus.verified =>
          record.scopeKind == null || record.snapshotVersion == null
              ? PlayerSyncRawSnapshotLifecycleClassification.unverified
              : record.scopeKind == expectedBinding.scopeKind
              ? PlayerSyncRawSnapshotLifecycleClassification.verified
              : PlayerSyncRawSnapshotLifecycleClassification.unverified,
        PlayerSyncRawSnapshotInspectionStatus.corrupted =>
          PlayerSyncRawSnapshotLifecycleClassification.corrupted,
        PlayerSyncRawSnapshotInspectionStatus.invalid =>
          PlayerSyncRawSnapshotLifecycleClassification.invalid,
        PlayerSyncRawSnapshotInspectionStatus.unreadable =>
          PlayerSyncRawSnapshotLifecycleClassification.unreadable,
      };
      classifications[record.recordId.value] = classification;
      if (record.status == PlayerSyncRawSnapshotInspectionStatus.verified &&
          record.scopeKind != null &&
          record.scopeKind != expectedBinding.scopeKind) {
        scopeMismatch = true;
      }
      if (classification !=
          PlayerSyncRawSnapshotLifecycleClassification.verified) {
        uncertain = true;
      }
    }

    final count = sorted.length;
    final withinLimit = count <= maximum;
    final overLimit = withinLimit ? 0 : count - maximum;
    final verifiedIds = sorted
        .where(
          (record) =>
              classifications[record.recordId.value] ==
              PlayerSyncRawSnapshotLifecycleClassification.verified,
        )
        .map((record) => record.recordId)
        .toList(growable: false);

    if (scopeMismatch) {
      return _plan(
        domain: domain,
        status: PlayerSyncRawSnapshotLifecycleStatus.scopeMismatch,
        maximum: maximum,
        count: count,
        withinLimit: withinLimit,
        overLimit: overLimit,
        canSatisfy: false,
        records: sorted,
        classifications: classifications,
        verifiedCount: verifiedIds.length,
      );
    }

    if (uncertain) {
      return _plan(
        domain: domain,
        status: PlayerSyncRawSnapshotLifecycleStatus.uncertainRecords,
        maximum: maximum,
        count: count,
        withinLimit: withinLimit,
        overLimit: overLimit,
        canSatisfy: withinLimit,
        records: sorted,
        classifications: classifications,
        verifiedCount: verifiedIds.length,
      );
    }

    final requestedNewest = configuration.newestVerifiedRecordId;
    if (requestedNewest != null && !verifiedIds.contains(requestedNewest)) {
      return _plan(
        domain: domain,
        status: PlayerSyncRawSnapshotLifecycleStatus.ambiguousOrdering,
        maximum: maximum,
        count: count,
        withinLimit: withinLimit,
        overLimit: overLimit,
        canSatisfy: withinLimit,
        records: sorted,
        classifications: classifications,
        verifiedCount: verifiedIds.length,
      );
    }
    if (withinLimit) {
      return _plan(
        domain: domain,
        status: PlayerSyncRawSnapshotLifecycleStatus.evaluated,
        maximum: maximum,
        count: count,
        withinLimit: true,
        overLimit: 0,
        canSatisfy: true,
        records: sorted,
        classifications: classifications,
        verifiedCount: verifiedIds.length,
        newest:
            requestedNewest ??
            (verifiedIds.length == 1 ? verifiedIds.single : null),
      );
    }

    final RecoveryRecordId? newest;
    if (verifiedIds.length == 1) {
      newest = verifiedIds.single;
    } else if (verifiedIds.isEmpty) {
      newest = null;
    } else {
      if (requestedNewest == null || !verifiedIds.contains(requestedNewest)) {
        return _plan(
          domain: domain,
          status: PlayerSyncRawSnapshotLifecycleStatus.ambiguousOrdering,
          maximum: maximum,
          count: count,
          withinLimit: withinLimit,
          overLimit: overLimit,
          canSatisfy: withinLimit,
          records: sorted,
          classifications: classifications,
          verifiedCount: verifiedIds.length,
        );
      }
      newest = requestedNewest;
    }

    final canSatisfy =
        withinLimit ||
        verifiedIds.length - (newest == null ? 0 : 1) >= overLimit;
    return _plan(
      domain: domain,
      status: PlayerSyncRawSnapshotLifecycleStatus.evaluated,
      maximum: maximum,
      count: count,
      withinLimit: withinLimit,
      overLimit: overLimit,
      canSatisfy: canSatisfy,
      records: sorted,
      classifications: classifications,
      verifiedCount: verifiedIds.length,
      newest: newest,
      enableCandidates: !withinLimit && canSatisfy,
    );
  }

  static PlayerSyncRawSnapshotLifecyclePlan _failed(
    RecoveryDomain domain,
    int maximum,
    PlayerSyncRawSnapshotLifecycleStatus status, {
    List<PlayerSyncRawSnapshotInspection> records = const [],
  }) => PlayerSyncRawSnapshotLifecyclePlan(
    domain: domain,
    status: status,
    maximumSnapshotCount: maximum,
    currentSnapshotCount: null,
    isWithinLimit: null,
    numberOverLimit: null,
    canSafelySatisfyLimit: false,
    records: records
        .map(
          (record) => PlayerSyncRawSnapshotLifecycleRecord(
            recordId: record.recordId,
            classification: _classification(record.status),
            disposition: PlayerSyncRawSnapshotLifecycleDisposition.retain,
            reason: PlayerSyncRawSnapshotLifecycleReason.uncertainEvaluation,
          ),
        )
        .toList(growable: false),
  );

  static PlayerSyncRawSnapshotLifecyclePlan _plan({
    required RecoveryDomain domain,
    required PlayerSyncRawSnapshotLifecycleStatus status,
    required int maximum,
    required int count,
    required bool withinLimit,
    required int overLimit,
    required bool canSatisfy,
    required List<PlayerSyncRawSnapshotInspection> records,
    required Map<String, PlayerSyncRawSnapshotLifecycleClassification>
    classifications,
    required int verifiedCount,
    RecoveryRecordId? newest,
    bool enableCandidates = false,
  }) => PlayerSyncRawSnapshotLifecyclePlan(
    domain: domain,
    status: status,
    maximumSnapshotCount: maximum,
    currentSnapshotCount: count,
    isWithinLimit: withinLimit,
    numberOverLimit: overLimit,
    canSafelySatisfyLimit: canSatisfy,
    records: records
        .map((record) {
          final classification = classifications[record.recordId.value]!;
          final isNewest = record.recordId == newest;
          final candidate =
              enableCandidates &&
              classification ==
                  PlayerSyncRawSnapshotLifecycleClassification.verified &&
              !isNewest;
          final reason = switch (classification) {
            PlayerSyncRawSnapshotLifecycleClassification.verified =>
              verifiedCount == 1
                  ? PlayerSyncRawSnapshotLifecycleReason.onlyVerified
                  : isNewest
                  ? PlayerSyncRawSnapshotLifecycleReason.newestVerified
                  : candidate
                  ? PlayerSyncRawSnapshotLifecycleReason.otherVerified
                  : PlayerSyncRawSnapshotLifecycleReason.withinLimit,
            PlayerSyncRawSnapshotLifecycleClassification.unverified =>
              PlayerSyncRawSnapshotLifecycleReason.unverified,
            PlayerSyncRawSnapshotLifecycleClassification.corrupted =>
              PlayerSyncRawSnapshotLifecycleReason.corrupted,
            PlayerSyncRawSnapshotLifecycleClassification.invalid =>
              PlayerSyncRawSnapshotLifecycleReason.invalid,
            PlayerSyncRawSnapshotLifecycleClassification.unreadable =>
              PlayerSyncRawSnapshotLifecycleReason.unreadable,
          };
          return PlayerSyncRawSnapshotLifecycleRecord(
            recordId: record.recordId,
            classification: classification,
            disposition: candidate
                ? PlayerSyncRawSnapshotLifecycleDisposition.reviewCandidate
                : PlayerSyncRawSnapshotLifecycleDisposition.retain,
            reason: reason,
          );
        })
        .toList(growable: false),
  );

  static PlayerSyncRawSnapshotLifecycleClassification _classification(
    PlayerSyncRawSnapshotInspectionStatus status,
  ) => switch (status) {
    PlayerSyncRawSnapshotInspectionStatus.verified =>
      PlayerSyncRawSnapshotLifecycleClassification.verified,
    PlayerSyncRawSnapshotInspectionStatus.corrupted =>
      PlayerSyncRawSnapshotLifecycleClassification.corrupted,
    PlayerSyncRawSnapshotInspectionStatus.invalid =>
      PlayerSyncRawSnapshotLifecycleClassification.invalid,
    PlayerSyncRawSnapshotInspectionStatus.unreadable =>
      PlayerSyncRawSnapshotLifecycleClassification.unreadable,
  };
}
