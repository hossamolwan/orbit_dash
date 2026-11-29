import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/player_sync_contracts.dart';
import 'package:orbit_dash/player_sync_reconciliation.dart';

void main() {
  group('reconcilePlayerSyncProgress', () {
    test('keeps local-only values and reports source', () {
      final local = _progress(
        highScore: 15,
        runsStarted: 7,
        losses: 2,
        shieldAbsorptions: 3,
        maxOrbit: 4,
      );
      final result = reconcilePlayerSyncProgress(
        local: _valid(local),
        cloud: _missing<PlayerSyncProgress>(),
      );
      expect(result.status, PlayerSyncReconciliationStatus.localOnly);
      expect(result.source, PlayerSyncReconciliationSource.local);
      expect(result.value!.toMap(), local.toMap());
    });

    test('keeps cloud-only values and reports source', () {
      final cloud = _progress(
        highScore: 31,
        runsStarted: 11,
        losses: 4,
        shieldAbsorptions: 5,
        maxOrbit: 5,
      );
      final result = reconcilePlayerSyncProgress(
        local: _missing<PlayerSyncProgress>(),
        cloud: _valid(cloud),
      );
      expect(result.status, PlayerSyncReconciliationStatus.cloudOnly);
      expect(result.source, PlayerSyncReconciliationSource.cloud);
      expect(result.value!.toMap(), cloud.toMap());
    });

    test('merges fields by max and never sums counters', () {
      final result = reconcilePlayerSyncProgress(
        local: _valid(
          _progress(
            highScore: 50,
            runsStarted: 8,
            losses: 5,
            shieldAbsorptions: 2,
            maxOrbit: 5,
          ),
        ),
        cloud: _valid(
          _progress(
            highScore: 40,
            runsStarted: 12,
            losses: 3,
            shieldAbsorptions: 9,
            maxOrbit: 4,
          ),
        ),
      );
      expect(result.status, PlayerSyncReconciliationStatus.merged);
      expect(result.source, PlayerSyncReconciliationSource.both);
      expect(result.value!.toMap(), {
        'schemaVersion': 1,
        'highScore': 50,
        'runsStarted': 12,
        'losses': 5,
        'shieldAbsorptions': 9,
        'maxOrbit': 5,
      });
      expect(result.value!.runsStarted, isNot(20));
    });

    test('higher cloud score and orbit win independently', () {
      final result = reconcilePlayerSyncProgress(
        local: _valid(_progress(highScore: 10, maxOrbit: 3)),
        cloud: _valid(_progress(highScore: 20, maxOrbit: 5)),
      );
      expect(result.value!.highScore, 20);
      expect(result.value!.maxOrbit, 5);
    });

    test('counters from a sole source remain unchanged', () {
      final localOnly = reconcilePlayerSyncProgress(
        local: _valid(
          _progress(runsStarted: 13, losses: 4, shieldAbsorptions: 8),
        ),
        cloud: _missing<PlayerSyncProgress>(),
      );
      final cloudOnly = reconcilePlayerSyncProgress(
        local: _missing<PlayerSyncProgress>(),
        cloud: _valid(
          _progress(runsStarted: 2, losses: 1, shieldAbsorptions: 1),
        ),
      );
      expect(localOnly.value!.runsStarted, 13);
      expect(localOnly.value!.losses, 4);
      expect(localOnly.value!.shieldAbsorptions, 8);
      expect(cloudOnly.value!.runsStarted, 2);
      expect(cloudOnly.value!.losses, 1);
      expect(cloudOnly.value!.shieldAbsorptions, 1);
    });

    test('missing on both sides yields explicit bootstrap defaults', () {
      final result = reconcilePlayerSyncProgress(
        local: _missing<PlayerSyncProgress>(),
        cloud: _missing<PlayerSyncProgress>(),
      );
      expect(result.status, PlayerSyncReconciliationStatus.bootstrapRequired);
      expect(result.source, PlayerSyncReconciliationSource.none);
      expect(result.value!.toMap(), PlayerSyncProgress.defaults().toMap());
      expect(result.isSafeToApply, isTrue);
    });

    test('invalid local or cloud input blocks Progress reconciliation', () {
      final invalid = PlayerSyncProgress.decode(
        exists: true,
        data: {...PlayerSyncProgress.defaults().toMap(), 'schemaVersion': 7},
      );
      for (final inputs in [
        (invalid, _valid(PlayerSyncProgress.defaults())),
        (_valid(PlayerSyncProgress.defaults()), invalid),
        (invalid, invalid),
      ]) {
        final result = reconcilePlayerSyncProgress(
          local: inputs.$1,
          cloud: inputs.$2,
        );
        expect(result.status, PlayerSyncReconciliationStatus.invalidInput);
        expect(result.value, isNull);
        expect(result.isSafeToApply, isFalse);
        expect(result.issues, isNotEmpty);
      }
    });

    test('repeated calls are deterministic', () {
      final local = _valid(_progress(highScore: 21, runsStarted: 5));
      final cloud = _valid(_progress(highScore: 22, runsStarted: 3));
      final first = reconcilePlayerSyncProgress(local: local, cloud: cloud);
      final second = reconcilePlayerSyncProgress(local: local, cloud: cloud);
      expect(second.status, first.status);
      expect(second.source, first.source);
      expect(second.value!.toMap(), first.value!.toMap());
    });
  });

  group('reconcilePlayerSyncInventory', () {
    test('preserves local-only and cloud-only snapshots', () {
      final local = _inventory(owned: {'ship.emerald'}, ship: 'ship.emerald');
      final cloud = _inventory(owned: {'orbit.aurora'}, orbit: 'orbit.aurora');
      final localResult = reconcilePlayerSyncInventory(
        local: _valid(local),
        cloud: _missing<PlayerSyncInventory>(),
      );
      final cloudResult = reconcilePlayerSyncInventory(
        local: _missing<PlayerSyncInventory>(),
        cloud: _valid(cloud),
      );
      expect(localResult.status, PlayerSyncReconciliationStatus.localOnly);
      expect(localResult.value!.equipped.ship, 'ship.emerald');
      expect(cloudResult.status, PlayerSyncReconciliationStatus.cloudOnly);
      expect(cloudResult.value!.equipped.orbit, 'orbit.aurora');
      expect(
        cloudResult.details!.equipped.choices[CosmeticSlot.orbit],
        PlayerSyncEquippedChoice.cloud,
      );
    });

    test('unions ownership and preserves valid local equipped selections', () {
      final local = _inventory(
        owned: {'ship.emerald', 'orbit.aurora'},
        ship: 'ship.emerald',
        orbit: 'orbit.aurora',
      );
      final cloud = _inventory(
        owned: {'core.crimson', 'trail.aurora'},
        core: 'core.crimson',
        trail: 'trail.aurora',
      );
      final result = reconcilePlayerSyncInventory(
        local: _valid(local),
        cloud: _valid(cloud),
      );
      final value = result.value!;
      expect(result.status, PlayerSyncReconciliationStatus.merged);
      expect(value.ownedItemIds, {
        ...PlayerSyncInventory.defaultItemIds,
        'ship.emerald',
        'orbit.aurora',
        'core.crimson',
        'trail.aurora',
      });
      expect(value.equipped.ship, 'ship.emerald');
      expect(value.equipped.orbit, 'orbit.aurora');
      expect(value.equipped.core, 'core.defaultCore');
      expect(value.equipped.trail, 'trail.classic');
      expect(
        result.details!.addedFromCloud,
        containsAll(['core.crimson', 'trail.aurora']),
      );
      expect(
        result.details!.equipped.choices[CosmeticSlot.ship],
        PlayerSyncEquippedChoice.local,
      );
    });

    test('set ownership uses set semantics', () {
      final itemId = 'ship.emerald';
      final ids = <String>{itemId, itemId};
      final inventory = _inventory(owned: ids);
      expect(
        inventory.ownedItemIds.where((id) => id == 'ship.emerald').length,
        1,
      );
      final result = reconcilePlayerSyncInventory(
        local: _valid(inventory),
        cloud: _valid(inventory),
      );
      expect(
        result.value!.ownedItemIds.where((id) => id == 'ship.emerald').length,
        1,
      );
    });

    test('uses cloud equipped selections when local Inventory is missing', () {
      final cloud = _inventory(owned: {'ship.emerald'}, ship: 'ship.emerald');
      final result = reconcilePlayerSyncInventory(
        local: _missing<PlayerSyncInventory>(),
        cloud: _valid(cloud),
      );
      expect(result.value!.equipped.ship, 'ship.emerald');
      expect(
        result.details!.equipped.choices[CosmeticSlot.ship],
        PlayerSyncEquippedChoice.cloud,
      );
    });

    test(
      'missing on both sides yields bootstrap defaults and baseline ownership',
      () {
        final result = reconcilePlayerSyncInventory(
          local: _missing<PlayerSyncInventory>(),
          cloud: _missing<PlayerSyncInventory>(),
        );
        expect(result.status, PlayerSyncReconciliationStatus.bootstrapRequired);
        expect(result.value!.ownedItemIds, PlayerSyncInventory.defaultItemIds);
        expect(result.value!.equipped.toMap(), {
          'ship': 'ship.defaultSkin',
          'orbit': 'orbit.defaultOrbit',
          'core': 'core.defaultCore',
          'trail': 'trail.classic',
        });
        expect(
          result.details!.equipped.choices.values,
          everyElement(PlayerSyncEquippedChoice.defaultItem),
        );
      },
    );

    test('invalid plus valid blocks the whole domain in either direction', () {
      final badSchema = PlayerSyncInventory.decode(
        exists: true,
        data: {...PlayerSyncInventory.defaults().toMap(), 'schemaVersion': 3},
      );
      final unknownId = PlayerSyncInventory.decode(
        exists: true,
        data: {
          ...PlayerSyncInventory.defaults().toMap(),
          'ownedItemIds': [
            ...PlayerSyncInventory.defaultItemIds,
            'ship.future',
          ],
        },
      );
      final valid = _valid(PlayerSyncInventory.defaults());
      for (final inputs in [
        (badSchema, valid),
        (valid, unknownId),
        (badSchema, unknownId),
      ]) {
        final result = reconcilePlayerSyncInventory(
          local: inputs.$1,
          cloud: inputs.$2,
        );
        expect(result.status, PlayerSyncReconciliationStatus.invalidInput);
        expect(result.value, isNull);
        expect(result.details, isNull);
        expect(result.isSafeToApply, isFalse);
        expect(result.issues, isNotEmpty);
      }
    });

    test('blocked Inventory does not prevent independent Progress success', () {
      final invalidInventory = PlayerSyncInventory.decode(
        exists: true,
        data: {...PlayerSyncInventory.defaults().toMap(), 'schemaVersion': 99},
      );
      final inventoryResult = reconcilePlayerSyncInventory(
        local: invalidInventory,
        cloud: _valid(PlayerSyncInventory.defaults()),
      );
      final progressResult = reconcilePlayerSyncProgress(
        local: _valid(_progress(highScore: 14)),
        cloud: _valid(_progress(highScore: 18)),
      );

      expect(
        inventoryResult.status,
        PlayerSyncReconciliationStatus.invalidInput,
      );
      expect(progressResult.status, PlayerSyncReconciliationStatus.merged);
      expect(progressResult.value!.highScore, 18);
    });

    test(
      'wrong-slot and unowned equipped items fail strict contract validation',
      () {
        final defaults = PlayerSyncInventory.defaults().toMap();
        final wrongSlot = PlayerSyncInventory.decode(
          exists: true,
          data: {
            ...defaults,
            'ownedItemIds': [
              ...PlayerSyncInventory.defaultItemIds,
              'orbit.aurora',
            ],
            'equipped': {
              ...(defaults['equipped']! as Map<String, Object?>),
              'ship': 'orbit.aurora',
            },
          },
        );
        final unowned = PlayerSyncInventory.decode(
          exists: true,
          data: {
            ...defaults,
            'equipped': {
              ...(defaults['equipped']! as Map<String, Object?>),
              'ship': 'ship.emerald',
            },
          },
        );
        expect(wrongSlot.status, PlayerSyncDataStatus.invalid);
        expect(unowned.status, PlayerSyncDataStatus.invalid);
        expect(
          () => PlayerSyncInventory(
            ownedItemIds: {
              ...PlayerSyncInventory.defaultItemIds,
              'ship.future',
            },
            equipped: PlayerSyncInventory.defaults().equipped,
          ),
          throwsA(isA<PlayerSyncValidationException>()),
        );
      },
    );

    test(
      'result collections are immutable and reconciliation is deterministic',
      () {
        final local = _valid(
          _inventory(owned: {'ship.emerald'}, ship: 'ship.emerald'),
        );
        final cloud = _valid(
          _inventory(owned: {'core.crimson'}, core: 'core.crimson'),
        );
        final first = reconcilePlayerSyncInventory(local: local, cloud: cloud);
        final second = reconcilePlayerSyncInventory(local: local, cloud: cloud);
        expect(second.value!.toMap(), first.value!.toMap());
        expect(second.details!.addedFromLocal, first.details!.addedFromLocal);
        expect(second.details!.addedFromCloud, first.details!.addedFromCloud);
        expect(
          second.details!.equipped.choices,
          first.details!.equipped.choices,
        );
        expect(
          () => first.value!.ownedItemIds.add('ship.phantom'),
          throwsUnsupportedError,
        );
        expect(
          () => first.details!.equipped.choices[CosmeticSlot.ship] =
              PlayerSyncEquippedChoice.cloud,
          throwsUnsupportedError,
        );
        expect(
          () => first.details!.addedFromCloud.add('ship.phantom'),
          throwsUnsupportedError,
        );
      },
    );
  });
}

PlayerSyncProgress _progress({
  int highScore = 0,
  int runsStarted = 0,
  int losses = 0,
  int shieldAbsorptions = 0,
  int maxOrbit = 2,
}) => PlayerSyncProgress(
  highScore: highScore,
  runsStarted: runsStarted,
  losses: losses,
  shieldAbsorptions: shieldAbsorptions,
  maxOrbit: maxOrbit,
);

PlayerSyncInventory _inventory({
  Set<String> owned = const {},
  String ship = 'ship.defaultSkin',
  String orbit = 'orbit.defaultOrbit',
  String core = 'core.defaultCore',
  String trail = 'trail.classic',
}) => PlayerSyncInventory(
  ownedItemIds: {...PlayerSyncInventory.defaultItemIds, ...owned},
  equipped: PlayerSyncEquippedCosmetics(
    ship: ship,
    orbit: orbit,
    core: core,
    trail: trail,
  ),
);

PlayerSyncDecodeResult<T> _valid<T>(T value) =>
    PlayerSyncDecodeResult<T>.valid(value);

PlayerSyncDecodeResult<T> _missing<T>() => PlayerSyncDecodeResult<T>.missing();
