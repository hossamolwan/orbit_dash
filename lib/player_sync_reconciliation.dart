import 'player_sync_contracts.dart';

enum PlayerSyncReconciliationStatus {
  merged,
  localOnly,
  cloudOnly,
  bootstrapRequired,
  invalidInput,
}

enum PlayerSyncReconciliationSource { local, cloud, both, none }

enum PlayerSyncReconciliationInput { local, cloud }

class PlayerSyncReconciliationIssue {
  const PlayerSyncReconciliationIssue({
    required this.input,
    required this.path,
    required this.message,
  });

  final PlayerSyncReconciliationInput input;
  final String path;
  final String message;
}

/// Immutable common result. A null value only occurs for invalid input.
class PlayerSyncReconciliationResult<T> {
  PlayerSyncReconciliationResult({
    required this.status,
    required this.source,
    required this.value,
    required Iterable<PlayerSyncReconciliationIssue> issues,
    required this.isSafeToApply,
  }) : issues = List.unmodifiable(issues);

  final PlayerSyncReconciliationStatus status;
  final PlayerSyncReconciliationSource source;
  final T? value;
  final List<PlayerSyncReconciliationIssue> issues;

  /// Indicates the returned contract is valid for a later application
  /// decision. It does not mean the value has been backed up or persisted.
  final bool isSafeToApply;
}

typedef PlayerSyncProgressReconciliationResult =
    PlayerSyncReconciliationResult<PlayerSyncProgress>;

/// Reconciles decoded inputs without treating invalid data as missing.
PlayerSyncProgressReconciliationResult reconcilePlayerSyncProgress({
  required PlayerSyncDecodeResult<PlayerSyncProgress> local,
  required PlayerSyncDecodeResult<PlayerSyncProgress> cloud,
}) {
  final issues = _issues(local, cloud);
  if (issues.isNotEmpty) {
    return PlayerSyncReconciliationResult(
      status: PlayerSyncReconciliationStatus.invalidInput,
      source: PlayerSyncReconciliationSource.none,
      value: null,
      issues: issues,
      isSafeToApply: false,
    );
  }

  final localValue = local.value;
  final cloudValue = cloud.value;
  if (localValue != null && cloudValue != null) {
    return PlayerSyncReconciliationResult(
      status: PlayerSyncReconciliationStatus.merged,
      source: PlayerSyncReconciliationSource.both,
      value: PlayerSyncProgress(
        highScore: _max(localValue.highScore, cloudValue.highScore),
        runsStarted: _max(localValue.runsStarted, cloudValue.runsStarted),
        losses: _max(localValue.losses, cloudValue.losses),
        shieldAbsorptions: _max(
          localValue.shieldAbsorptions,
          cloudValue.shieldAbsorptions,
        ),
        maxOrbit: _max(localValue.maxOrbit, cloudValue.maxOrbit),
      ),
      issues: const [],
      isSafeToApply: true,
    );
  }
  if (localValue != null) {
    return _progressResult(
      PlayerSyncReconciliationStatus.localOnly,
      PlayerSyncReconciliationSource.local,
      localValue,
    );
  }
  if (cloudValue != null) {
    return _progressResult(
      PlayerSyncReconciliationStatus.cloudOnly,
      PlayerSyncReconciliationSource.cloud,
      cloudValue,
    );
  }
  return _progressResult(
    PlayerSyncReconciliationStatus.bootstrapRequired,
    PlayerSyncReconciliationSource.none,
    PlayerSyncProgress.defaults(),
  );
}

enum PlayerSyncEquippedChoice { local, cloud, defaultItem }

class PlayerSyncEquippedDecisions {
  PlayerSyncEquippedDecisions(
    Map<CosmeticSlot, PlayerSyncEquippedChoice> choices,
  ) : choices = Map.unmodifiable(choices);

  final Map<CosmeticSlot, PlayerSyncEquippedChoice> choices;
}

class PlayerSyncInventoryReconciliationDetails {
  PlayerSyncInventoryReconciliationDetails({
    required Set<String> addedFromLocal,
    required Set<String> addedFromCloud,
    required this.equipped,
  }) : addedFromLocal = Set.unmodifiable(addedFromLocal),
       addedFromCloud = Set.unmodifiable(addedFromCloud);

  /// IDs in the result that were absent from the cloud input.
  final Set<String> addedFromLocal;

  /// IDs in the result that were absent from the local input.
  final Set<String> addedFromCloud;
  final PlayerSyncEquippedDecisions equipped;
}

class PlayerSyncInventoryReconciliationResult
    extends PlayerSyncReconciliationResult<PlayerSyncInventory> {
  PlayerSyncInventoryReconciliationResult({
    required super.status,
    required super.source,
    required super.value,
    required super.issues,
    required super.isSafeToApply,
    required this.details,
  });

  final PlayerSyncInventoryReconciliationDetails? details;
}

/// Reconciles the Inventory domain independently from Progress.
///
/// If either input is invalid the full domain is blocked: no source is
/// discarded, repaired, or replaced with defaults. Selection fallback is
/// only relevant between valid snapshots; strict contract decoding normally
/// ensures every valid snapshot has a catalog-valid, owned selection.
PlayerSyncInventoryReconciliationResult reconcilePlayerSyncInventory({
  required PlayerSyncDecodeResult<PlayerSyncInventory> local,
  required PlayerSyncDecodeResult<PlayerSyncInventory> cloud,
}) {
  final issues = _issues(local, cloud);
  if (issues.isNotEmpty) {
    return PlayerSyncInventoryReconciliationResult(
      status: PlayerSyncReconciliationStatus.invalidInput,
      source: PlayerSyncReconciliationSource.none,
      value: null,
      issues: issues,
      isSafeToApply: false,
      details: null,
    );
  }

  final localValue = local.value;
  final cloudValue = cloud.value;
  if (localValue == null && cloudValue == null) {
    final value = PlayerSyncInventory.defaults();
    return _inventoryResult(
      status: PlayerSyncReconciliationStatus.bootstrapRequired,
      source: PlayerSyncReconciliationSource.none,
      value: value,
      local: null,
      cloud: null,
      choices: {
        for (final slot in CosmeticSlot.values)
          slot: PlayerSyncEquippedChoice.defaultItem,
      },
    );
  }
  if (localValue == null) {
    return _inventoryResult(
      status: PlayerSyncReconciliationStatus.cloudOnly,
      source: PlayerSyncReconciliationSource.cloud,
      value: cloudValue!,
      local: null,
      cloud: cloudValue,
      choices: {
        for (final slot in CosmeticSlot.values)
          slot: PlayerSyncEquippedChoice.cloud,
      },
    );
  }
  if (cloudValue == null) {
    return _inventoryResult(
      status: PlayerSyncReconciliationStatus.localOnly,
      source: PlayerSyncReconciliationSource.local,
      value: localValue,
      local: localValue,
      cloud: null,
      choices: {
        for (final slot in CosmeticSlot.values)
          slot: PlayerSyncEquippedChoice.local,
      },
    );
  }

  final owned = <String>{
    ...localValue.ownedItemIds,
    ...cloudValue.ownedItemIds,
    ...PlayerSyncInventory.defaultItemIds,
  };
  final selections = <CosmeticSlot, String>{};
  final choices = <CosmeticSlot, PlayerSyncEquippedChoice>{};
  for (final slot in CosmeticSlot.values) {
    final localId = localValue.equipped.forSlot(slot);
    final cloudId = cloudValue.equipped.forSlot(slot);
    if (_validSelection(localId, slot, owned)) {
      selections[slot] = localId;
      choices[slot] = PlayerSyncEquippedChoice.local;
    } else if (_validSelection(cloudId, slot, owned)) {
      selections[slot] = cloudId;
      choices[slot] = PlayerSyncEquippedChoice.cloud;
    } else {
      final fallback = _defaultFor(slot);
      selections[slot] = fallback;
      choices[slot] = PlayerSyncEquippedChoice.defaultItem;
    }
  }

  final merged = PlayerSyncInventory(
    ownedItemIds: owned,
    equipped: PlayerSyncEquippedCosmetics(
      ship: selections[CosmeticSlot.ship]!,
      orbit: selections[CosmeticSlot.orbit]!,
      core: selections[CosmeticSlot.core]!,
      trail: selections[CosmeticSlot.trail]!,
    ),
  );
  return _inventoryResult(
    status: PlayerSyncReconciliationStatus.merged,
    source: PlayerSyncReconciliationSource.both,
    value: merged,
    local: localValue,
    cloud: cloudValue,
    choices: choices,
  );
}

PlayerSyncInventoryReconciliationResult _inventoryResult({
  required PlayerSyncReconciliationStatus status,
  required PlayerSyncReconciliationSource source,
  required PlayerSyncInventory value,
  required PlayerSyncInventory? local,
  required PlayerSyncInventory? cloud,
  required Map<CosmeticSlot, PlayerSyncEquippedChoice> choices,
}) {
  final localIds = local?.ownedItemIds ?? const <String>{};
  final cloudIds = cloud?.ownedItemIds ?? const <String>{};
  return PlayerSyncInventoryReconciliationResult(
    status: status,
    source: source,
    value: value,
    issues: const [],
    isSafeToApply: true,
    details: PlayerSyncInventoryReconciliationDetails(
      addedFromLocal: local == null && cloud == null
          ? const {}
          : value.ownedItemIds.difference(cloudIds),
      addedFromCloud: local == null && cloud == null
          ? const {}
          : value.ownedItemIds.difference(localIds),
      equipped: PlayerSyncEquippedDecisions(choices),
    ),
  );
}

bool _validSelection(String id, CosmeticSlot slot, Set<String> owned) =>
    PlayerSyncInventory.catalogSlots[id] == slot && owned.contains(id);

String _defaultFor(CosmeticSlot slot) => switch (slot) {
  CosmeticSlot.ship => 'ship.defaultSkin',
  CosmeticSlot.orbit => 'orbit.defaultOrbit',
  CosmeticSlot.core => 'core.defaultCore',
  CosmeticSlot.trail => 'trail.classic',
};

List<PlayerSyncReconciliationIssue> _issues<T>(
  PlayerSyncDecodeResult<T> local,
  PlayerSyncDecodeResult<T> cloud,
) {
  final result = <PlayerSyncReconciliationIssue>[];
  for (final (input, decoded) in [
    (PlayerSyncReconciliationInput.local, local),
    (PlayerSyncReconciliationInput.cloud, cloud),
  ]) {
    if (decoded.status == PlayerSyncDataStatus.invalid &&
        decoded.issues.isEmpty) {
      result.add(
        PlayerSyncReconciliationIssue(
          input: input,
          path: r'$result',
          message: 'Input is invalid.',
        ),
      );
    }
    for (final issue in decoded.issues) {
      result.add(
        PlayerSyncReconciliationIssue(
          input: input,
          path: issue.path,
          message: issue.message,
        ),
      );
    }
    if (decoded.status == PlayerSyncDataStatus.valid && decoded.value == null) {
      result.add(
        PlayerSyncReconciliationIssue(
          input: input,
          path: r'$result',
          message: 'Valid decode result has no value.',
        ),
      );
    }
  }
  return result;
}

PlayerSyncProgressReconciliationResult _progressResult(
  PlayerSyncReconciliationStatus status,
  PlayerSyncReconciliationSource source,
  PlayerSyncProgress value,
) => PlayerSyncReconciliationResult(
  status: status,
  source: source,
  value: value,
  issues: const [],
  isSafeToApply: true,
);

int _max(int first, int second) => first >= second ? first : second;
