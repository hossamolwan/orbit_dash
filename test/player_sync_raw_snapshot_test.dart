import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/account_scoped_preferences.dart';
import 'package:orbit_dash/cosmetics_ownership_store.dart';
import 'package:orbit_dash/gem_wallet.dart';
import 'package:orbit_dash/local_data_preflight.dart';
import 'package:orbit_dash/player_identity.dart';
import 'package:orbit_dash/player_statistics.dart';
import 'package:orbit_dash/player_sync_raw_snapshot.dart';
import 'package:orbit_dash/player_sync_recovery_storage.dart';
import 'package:orbit_dash/player_sync_mappers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:orbit_dash/skins.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('PlayerSyncRawSnapshotCapture', () {
    test('captures exact Progress keys before store initialization', () async {
      const uid = 'raw-progress-user';
      final prefs = await SharedPreferences.getInstance();
      final scoped = AccountScopedPreferences(uid);
      await prefs.setInt(scoped.key(PlayerStatisticsStore.runsStartedKey), 11);
      await prefs.setInt(scoped.key(PlayerStatisticsStore.lossesKey), 3);
      await prefs.setInt(
        scoped.key(PlayerStatisticsStore.shieldAbsorptionsKey),
        5,
      );
      await prefs.setInt(scoped.key(PlayerStatisticsStore.bestRunKey), 42);
      await prefs.setInt(scoped.key(PlayerStatisticsStore.maxOrbitKey), 4);
      await prefs.setInt(scoped.key(SurvivalKeys.best), 45);
      await prefs.setStringList(
        scoped.key(PlayerStatisticsStore.completedStagesKey),
        ['5', '1', '3'],
      );
      final store = PlayerStatisticsStore(playerId: uid);
      final before = {for (final key in prefs.getKeys()) key: prefs.get(key)};

      final result = await _capture(uid).capture(
        domain: RecoveryDomain.progress,
        recordId: RecoveryRecordId('progress-raw-1'),
      );

      expect(result.isCaptured, isTrue);
      expect(store.isLoaded, isFalse);
      final snapshot = result.snapshot!;
      expect(snapshot.entries.map((entry) => entry.key), [
        for (final key in PlayerSyncRawSnapshot.keysFor(
          RecoveryDomain.progress,
        ))
          scoped.key(key),
      ]);
      expect(snapshot.entries.map((entry) => entry.runtimeTypeName), [
        'integer',
        'integer',
        'integer',
        'integer',
        'integer',
        'integer',
        'stringList',
      ]);
      expect(snapshot.entries.last.value, ['5', '1', '3']);
      expect({for (final key in prefs.getKeys()) key: prefs.get(key)}, before);
      expect(prefs.getKeys(), before.keys.toSet());
    });

    test(
      'captures exact Inventory raw values including malformed wallet text',
      () async {
        const uid = 'raw-inventory-user';
        final prefs = await SharedPreferences.getInstance();
        final scoped = AccountScopedPreferences(uid);
        const malformedWallet = '{"balance":17,"rewardLedger":["raw"';
        await prefs.setString(scoped.key(GemKeys.state), malformedWallet);
        await prefs.setString(
          scoped.key('orbit_dash_selected_skin_v2'),
          'ship.fox',
        );
        await prefs.setString(scoped.key(AppearanceKeys.orbit), 'orbit.plasma');
        await prefs.setString(scoped.key(AppearanceKeys.core), 'core.ember');
        await prefs.setStringList(scoped.key(AppearanceKeys.trail), ['a', 'b']);

        final result = await _capture(uid).capture(
          domain: RecoveryDomain.inventory,
          recordId: RecoveryRecordId('inventory-raw-1'),
        );

        expect(result.isCaptured, isTrue);
        final snapshot = result.snapshot!;
        expect(snapshot.entries.map((entry) => entry.key), [
          for (final key in PlayerSyncRawSnapshot.keysFor(
            RecoveryDomain.inventory,
          ))
            scoped.key(key),
        ]);
        expect(snapshot.entries.first.value, malformedWallet);
        expect(snapshot.entries.first.runtimeTypeName, 'string');
        expect(snapshot.entries.last.value, ['a', 'b']);
        final serialized = snapshot.serialize();
        final envelope = jsonDecode(serialized) as Map<String, dynamic>;
        final rawEntries = envelope['keys'] as List<dynamic>;
        final rawWallet = rawEntries.first as Map<String, dynamic>;
        expect(rawWallet['value'], malformedWallet);
        expect(rawWallet.keys, {'key', 'present', 'type', 'value'});
        expect(envelope.keys, {
          'version',
          'scopeId',
          'scopeKind',
          'domain',
          'recordId',
          'keys',
          'checksum',
        });
        // Wallet fields stay inside the opaque local string value.
        expect(envelope.containsKey('balance'), isFalse);
        expect(envelope.containsKey('rewardLedger'), isFalse);
      },
    );

    test(
      'wallet balance and reward ledger stay local to the raw snapshot',
      () async {
        const uid = 'local-wallet-only';
        final prefs = await SharedPreferences.getInstance();
        final walletKey = AccountScopedPreferences(uid).key(GemKeys.state);
        final rawWallet = jsonEncode({
          'version': 3,
          'balance': 17,
          'dailyRewardLedger': [
            {
              'date': '2026-11-29',
              'ids': ['daily-one'],
            },
          ],
          'purchases': <String, int>{},
        });
        await prefs.setString(walletKey, rawWallet);

        final captured = await _capture(uid).capture(
          domain: RecoveryDomain.inventory,
          recordId: RecoveryRecordId('wallet-local-only'),
        );
        expect(captured.isCaptured, isTrue);
        expect(captured.snapshot!.entries.first.value, rawWallet);

        final wallet = GemWallet(playerId: uid);
        final ownership = CosmeticsOwnershipStore(playerId: uid);
        final ship = SkinStore(playerId: uid);
        final appearance = AppearanceStore(playerId: uid);
        await wallet.load();
        await ownership.load(legacyWallet: wallet);
        await ship.load(ownedItemIds: ownership.ownedItemIds);
        await appearance.load(ownedItemIds: ownership.ownedItemIds);
        final cloudInventory = PlayerSyncMappers.inventory(
          ownershipStore: ownership,
          shipStore: ship,
          appearanceStore: appearance,
        ).toMap();
        expect(cloudInventory.containsKey('balance'), isFalse);
        expect(cloudInventory.containsKey('dailyRewardLedger'), isFalse);
        expect(jsonEncode(cloudInventory), isNot(contains('daily-one')));
        expect(jsonEncode(cloudInventory), isNot(contains('balance')));
      },
    );

    test('preserves missing versus present values and runtime types', () async {
      const uid = 'raw-types-user';
      final prefs = await SharedPreferences.getInstance();
      final scoped = AccountScopedPreferences(uid);
      await prefs.setString(
        scoped.key(PlayerStatisticsStore.runsStartedKey),
        '11',
      );
      await prefs.setBool(scoped.key(PlayerStatisticsStore.lossesKey), true);
      await prefs.setDouble(
        scoped.key(PlayerStatisticsStore.shieldAbsorptionsKey),
        2.5,
      );
      await prefs.setInt(scoped.key(PlayerStatisticsStore.bestRunKey), 0);

      final result = await _capture(uid).capture(
        domain: RecoveryDomain.progress,
        recordId: RecoveryRecordId('types-raw'),
      );
      final entries = result.snapshot!.entries;

      expect(entries[0].runtimeTypeName, 'string');
      expect(entries[0].value, '11');
      expect(entries[1].runtimeTypeName, 'boolean');
      expect(entries[1].value, isTrue);
      expect(entries[2].runtimeTypeName, 'double');
      expect(entries[2].value, 2.5);
      expect(entries[3].runtimeTypeName, 'integer');
      expect(entries[3].value, 0);
      expect(entries[4].isPresent, isFalse);
      expect(entries[4].runtimeTypeName, 'missing');
      expect(entries[4].value, isNull);
    });

    test(
      'serialization and checksum are deterministic and verifiable',
      () async {
        const uid = 'deterministic-user';
        final prefs = await SharedPreferences.getInstance();
        final scoped = AccountScopedPreferences(uid);
        await prefs.setStringList(
          scoped.key(PlayerStatisticsStore.completedStagesKey),
          ['4', '2', '1'],
        );
        final id = RecoveryRecordId('stable-record');
        final capturedA = await _capture(uid)
            .capture(domain: RecoveryDomain.progress, recordId: id);
        final capturedB = await _capture(uid)
            .capture(domain: RecoveryDomain.progress, recordId: id);
        final serialized = capturedA.snapshot!.serialize();

        expect(serialized, capturedB.snapshot!.serialize());
        expect(
          PlayerSyncRawSnapshotVerifier.verify(
            serialized: serialized,
            identity: _authenticated(uid),
            domain: RecoveryDomain.progress,
            recordId: id,
          ).isVerified,
          isTrue,
        );
        expect(jsonDecode(serialized), containsPair('version', 1));
        expect(
          PlayerSyncRawSnapshotVerifier.verify(
            serialized: serialized.replaceFirst(
              '"recordId":"stable-record"',
              '"recordId":"changed-record"',
            ),
            identity: _authenticated(uid),
            domain: RecoveryDomain.progress,
            recordId: id,
          ).failure,
          PlayerSyncRawSnapshotVerificationFailure.checksumMismatch,
        );
      },
    );

    test(
      'binds authenticated UID and local scope without relabeling',
      () async {
        final local = PlayerIdentitySnapshot(
          status: PlayerIdentityStatus.unauthenticated,
        );
        final localResult = await PlayerSyncRawSnapshotCapture(identity: local)
            .capture(
              domain: RecoveryDomain.inventory,
              recordId: RecoveryRecordId('local-record'),
            );
        expect(
          localResult.snapshot!.scopeId,
          AccountScopedPreferences.localPlayerId,
        );
        expect(
          localResult.snapshot!.scopeKind,
          PlayerSyncRawSnapshotScopeKind.local,
        );

        final serialized = localResult.snapshot!.serialize();
        expect(
          PlayerSyncRawSnapshotVerifier.verify(
            serialized: serialized,
            identity: local,
            domain: RecoveryDomain.inventory,
            recordId: RecoveryRecordId('local-record'),
          ).isVerified,
          isTrue,
        );
        expect(
          PlayerSyncRawSnapshotVerifier.verify(
            serialized: serialized,
            identity: _authenticated('different-uid'),
            domain: RecoveryDomain.inventory,
            recordId: RecoveryRecordId('local-record'),
          ).failure,
          PlayerSyncRawSnapshotVerificationFailure.identityMismatch,
        );
      },
    );

    test('verifier rejects wrong domain and record ID', () async {
      const uid = 'binding-user';
      final id = RecoveryRecordId('bound-id');
      final result = await _capture(uid)
          .capture(domain: RecoveryDomain.progress, recordId: id);
      final serialized = result.snapshot!.serialize();
      expect(
        PlayerSyncRawSnapshotVerifier.verify(
          serialized: serialized,
          identity: _authenticated(uid),
          domain: RecoveryDomain.inventory,
          recordId: id,
        ).failure,
        PlayerSyncRawSnapshotVerificationFailure.domainMismatch,
      );
      expect(
        PlayerSyncRawSnapshotVerifier.verify(
          serialized: serialized,
          identity: _authenticated(uid),
          domain: RecoveryDomain.progress,
          recordId: RecoveryRecordId('other-id'),
        ).failure,
        PlayerSyncRawSnapshotVerificationFailure.recordIdMismatch,
      );
    });

    test(
      'rejects invalid identity, unsupported value, and read failures',
      () async {
        final initializing = PlayerIdentitySnapshot(
          status: PlayerIdentityStatus.initializing,
        );
        expect(
          (await PlayerSyncRawSnapshotCapture(identity: initializing).capture(
            domain: RecoveryDomain.progress,
            recordId: RecoveryRecordId('invalid-identity'),
          )).failure,
          PlayerSyncRawSnapshotFailure.invalidIdentity,
        );
        expect(
          (await PlayerSyncRawSnapshotCapture(identity: _authenticated('local'))
                  .capture(
                    domain: RecoveryDomain.progress,
                    recordId: RecoveryRecordId('reserved-local'),
                  ))
              .failure,
          PlayerSyncRawSnapshotFailure.invalidIdentity,
        );
        expect(
          (await PlayerSyncRawSnapshotCapture(
                identity: _authenticated('load-failure'),
                loadPreferences: () =>
                    Future.error(StateError('private detail')),
              ).capture(
                domain: RecoveryDomain.progress,
                recordId: RecoveryRecordId('load-failure'),
              ))
              .failure,
          PlayerSyncRawSnapshotFailure.preferencesUnavailable,
        );
        expect(
          (await PlayerSyncRawSnapshotCapture(
                identity: _authenticated('read-failure'),
                loadPreferences: () async => _FailingPreferences(),
              ).capture(
                domain: RecoveryDomain.progress,
                recordId: RecoveryRecordId('read-failure'),
              ))
              .failure,
          PlayerSyncRawSnapshotFailure.sourceReadFailed,
        );

        SharedPreferences.setMockInitialValues({
          AccountScopedPreferences.keyFor(
            'unsupported-user',
            PlayerStatisticsStore.runsStartedKey,
          ): DateTime.utc(
            2020,
          ),
        });
        expect(
          (await _capture('unsupported-user').capture(
            domain: RecoveryDomain.progress,
            recordId: RecoveryRecordId('unsupported-value'),
          )).failure,
          PlayerSyncRawSnapshotFailure.unsupportedValueType,
        );
      },
    );

    test('Progress capture excludes Inventory keys and vice versa', () async {
      const uid = 'isolated-keys';
      final progress = await _capture(uid).capture(
        domain: RecoveryDomain.progress,
        recordId: RecoveryRecordId('progress-only'),
      );
      final inventory = await _capture(uid).capture(
        domain: RecoveryDomain.inventory,
        recordId: RecoveryRecordId('inventory-only'),
      );
      expect(
        progress.snapshot!.entries.map((entry) => entry.key),
        isNot(contains(AccountScopedPreferences(uid).key(GemKeys.state))),
      );
      expect(
        inventory.snapshot!.entries.map((entry) => entry.key),
        isNot(
          contains(
            AccountScopedPreferences(uid).key(PlayerStatisticsStore.bestRunKey),
          ),
        ),
      );
    });
  });
}

PlayerSyncRawSnapshotCapture _capture(String uid) =>
    PlayerSyncRawSnapshotCapture(identity: _authenticated(uid));

PlayerIdentitySnapshot _authenticated(String uid) => PlayerIdentitySnapshot(
  status: PlayerIdentityStatus.authenticated,
  identity: PlayerIdentity(id: uid),
);

final class _FailingPreferences implements SharedPreferences {
  @override
  Set<String> getKeys() => throw StateError('private read failure');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
