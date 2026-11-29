import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_dash/player_identity.dart';
import 'package:orbit_dash/player_sync_recovery_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('SharedPreferencesPlayerSyncRecoveryStore', () {
    test('saves and reads the opaque payload unchanged', () async {
      final store = _store('uid-a', RecoveryDomain.progress);
      const payload = '{ "version": 1, "raw": "\n\u2603" }';
      final id = RecoveryRecordId('snapshot-01');

      await store.save(id, payload);

      expect(await store.read(id), payload);
    });

    test('returns null for a missing record', () async {
      expect(
        await _store(
          'uid-a',
          RecoveryDomain.progress,
        ).read(RecoveryRecordId('missing')),
        isNull,
      );
    });

    test('lists only records for the bound player and domain', () async {
      final progressA = _store('uid-a', RecoveryDomain.progress);
      await progressA.save(RecoveryRecordId('p-2'), 'two');
      await progressA.save(RecoveryRecordId('p-1'), 'one');
      await _store(
        'uid-a',
        RecoveryDomain.inventory,
      ).save(RecoveryRecordId('i-1'), 'inventory');
      await _store(
        'uid-b',
        RecoveryDomain.progress,
      ).save(RecoveryRecordId('p-3'), 'other player');

      expect((await progressA.listRecordIds()).map((id) => id.value), [
        'p-1',
        'p-2',
      ]);
    });

    test('records cannot be read or deleted through another scope', () async {
      final owner = _store('uid-a', RecoveryDomain.progress);
      final otherPlayer = _store('uid-b', RecoveryDomain.progress);
      final otherDomain = _store('uid-a', RecoveryDomain.inventory);
      final id = RecoveryRecordId('shared-id');
      await owner.save(id, 'owner payload');

      expect(await otherPlayer.read(id), isNull);
      expect(await otherDomain.read(id), isNull);
      expect(await otherPlayer.delete(id), isFalse);
      expect(await otherDomain.delete(id), isFalse);
      expect(await owner.read(id), 'owner payload');
    });

    test('does not overwrite an existing immutable record', () async {
      final store = _store('uid-a', RecoveryDomain.progress);
      final id = RecoveryRecordId('immutable');
      await store.save(id, 'first');

      await expectLater(
        store.save(id, 'replacement'),
        throwsA(
          isA<RecoveryStorageException>().having(
            (error) => error.code,
            'code',
            RecoveryStorageErrorCode.alreadyExists,
          ),
        ),
      );
      expect(await store.read(id), 'first');
    });

    test(
      'concurrent same-ID saves across instances allow only one payload',
      () async {
        final firstStore = _store('uid-a', RecoveryDomain.progress);
        final secondStore = _store('uid-a', RecoveryDomain.progress);
        final id = RecoveryRecordId('concurrent');
        final outcomes = <String>[];

        Future<void> attempt(
          String payload,
          PlayerSyncRecoveryStore store,
        ) async {
          try {
            await store.save(id, payload);
            outcomes.add('saved:$payload');
          } on RecoveryStorageException catch (error) {
            outcomes.add('rejected:${error.code.name}');
          }
        }

        await Future.wait([
          attempt('payload-a', firstStore),
          attempt('payload-b', secondStore),
        ]);
        expect(
          outcomes.where((result) => result.startsWith('saved:')),
          hasLength(1),
          reason: 'Outcomes: $outcomes',
        );
        expect(
          outcomes.where((result) => result == 'rejected:alreadyExists'),
          hasLength(1),
        );
        final storedPayload = await firstStore.read(id);
        expect(storedPayload, anyOf('payload-a', 'payload-b'));
        expect(outcomes, contains('saved:$storedPayload'));
      },
    );

    test('concurrent saves to different IDs enter independently', () async {
      var waitingLoads = 0;
      final bothLoadsStarted = Completer<void>();
      Future<SharedPreferences> loadPreferences() async {
        waitingLoads++;
        if (waitingLoads == 2) bothLoadsStarted.complete();
        await bothLoadsStarted.future;
        return SharedPreferences.getInstance();
      }

      final store = SharedPreferencesPlayerSyncRecoveryStore(
        identity: _identity('uid-a'),
        domain: RecoveryDomain.progress,
        loadPreferences: loadPreferences,
      );
      await Future.wait([
        store.save(RecoveryRecordId('independent-a'), 'payload-a'),
        store.save(RecoveryRecordId('independent-b'), 'payload-b'),
      ]).timeout(const Duration(seconds: 5));

      expect(await store.read(RecoveryRecordId('independent-a')), 'payload-a');
      expect(await store.read(RecoveryRecordId('independent-b')), 'payload-b');
    });

    test(
      'deletes only the requested record and reports missing as false',
      () async {
        final store = _store('uid-a', RecoveryDomain.progress);
        final first = RecoveryRecordId('first');
        final second = RecoveryRecordId('second');
        await store.save(first, 'one');
        await store.save(second, 'two');

        expect(await store.delete(first), isTrue);
        expect(await store.read(first), isNull);
        expect(await store.read(second), 'two');
        expect(await store.delete(first), isFalse);
      },
    );

    test(
      'wraps storage failures instead of returning an empty result',
      () async {
        final store = SharedPreferencesPlayerSyncRecoveryStore(
          identity: _identity('uid-a'),
          domain: RecoveryDomain.inventory,
          loadPreferences: () => Future<SharedPreferences>.error(
            StateError('storage unavailable'),
          ),
        );

        await expectLater(
          store.listRecordIds(),
          throwsA(
            isA<RecoveryStorageException>().having(
              (error) => error.operation,
              'operation',
              RecoveryStorageOperation.list,
            ),
          ),
        );
      },
    );

    test('requires an authenticated identity snapshot', () {
      expect(
        () => SharedPreferencesPlayerSyncRecoveryStore(
          identity: const PlayerIdentitySnapshot(
            status: PlayerIdentityStatus.unauthenticated,
          ),
          domain: RecoveryDomain.progress,
        ),
        throwsA(isA<PlayerIdentityException>()),
      );
    });
  });

  test('rejects invalid domains and record identifiers', () {
    expect(() => RecoveryDomain.parse('wallet'), throwsArgumentError);
    expect(() => RecoveryRecordId(''), throwsArgumentError);
    expect(() => RecoveryRecordId('../escape'), throwsArgumentError);
    expect(() => RecoveryRecordId('has space'), throwsArgumentError);
  });
}

PlayerIdentitySnapshot _identity(String uid) => PlayerIdentitySnapshot(
  status: PlayerIdentityStatus.authenticated,
  identity: PlayerIdentity(id: uid),
);

SharedPreferencesPlayerSyncRecoveryStore _store(
  String uid,
  RecoveryDomain domain,
) => SharedPreferencesPlayerSyncRecoveryStore(
  identity: _identity(uid),
  domain: domain,
);
