import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'account_scoped_preferences.dart';
import 'gem_wallet.dart';
import 'player_sync_contracts.dart';

/// Account-scoped source of truth for cosmetic ownership.
///
/// The GemWallet purchase ledger remains authoritative for purchase history and
/// currency accounting; this store is only the gameplay ownership projection.
final class CosmeticsOwnershipStore {
  CosmeticsOwnershipStore({
    String playerId = AccountScopedPreferences.localPlayerId,
    Future<SharedPreferences> Function()? loadPreferences,
  }) : _keys = AccountScopedPreferences(playerId),
       _loadPreferences = loadPreferences ?? SharedPreferences.getInstance;

  static const stateKey = 'orbit_dash_cosmetics_ownership_v1';
  static const schemaVersion = 1;

  final AccountScopedPreferences _keys;
  final Future<SharedPreferences> Function() _loadPreferences;
  final Set<String> _ownedItemIds = {...PlayerSyncInventory.defaultItemIds};
  bool _loaded = false;
  Future<void> _tail = Future<void>.value();

  String get playerId => _keys.playerId;
  bool get isLoaded => _loaded;
  Set<String> get ownedItemIds => Set.unmodifiable(_ownedItemIds);
  Future<void> flush() => _tail;

  bool owns(String itemId) => _ownedItemIds.contains(itemId);

  /// Imports known legacy purchases without changing the wallet or its ledger.
  /// Repeating this operation is safe and only writes when the projection changes.
  Future<void> load({GemWallet? legacyWallet}) => _serialize(() async {
    if (legacyWallet != null &&
        (!legacyWallet.isLoaded || legacyWallet.playerId != playerId)) {
      throw ArgumentError('Legacy wallet must be loaded for this player UID.');
    }
    final legacyPurchasedItemIds =
        legacyWallet?.purchasedItemIds ?? const <String>{};
    final preferences = await _loadPreferences();
    final key = _keys.key(stateKey);
    final raw = preferences.get(key);
    final persisted = _decode(raw);
    final next = <String>{
      ...PlayerSyncInventory.defaultItemIds,
      ...?persisted,
      ...legacyPurchasedItemIds.where(
        PlayerSyncInventory.catalogSlots.containsKey,
      ),
    };
    if (persisted == null || !_setEquals(persisted, next)) {
      await _save(preferences, key, next);
    }
    _ownedItemIds
      ..clear()
      ..addAll(next);
    _loaded = true;
  });

  /// Grants ownership after the existing wallet purchase has succeeded.
  Future<bool> grantPurchasedItem(String itemId) => _serialize(() async {
    _requireLoaded();
    if (!PlayerSyncInventory.catalogSlots.containsKey(itemId)) return false;
    if (_ownedItemIds.contains(itemId)) return true;
    final next = {..._ownedItemIds, itemId};
    final preferences = await _loadPreferences();
    await _save(preferences, _keys.key(stateKey), next);
    _ownedItemIds
      ..clear()
      ..addAll(next);
    return true;
  });

  /// Applies a fully validated sync ownership set without touching wallet data.
  Future<void> replaceOwnedItemIds(Set<String> itemIds) => _serialize(() async {
    _requireLoaded();
    if (itemIds.any(
      (id) => !PlayerSyncInventory.catalogSlots.containsKey(id),
    )) {
      throw ArgumentError('Ownership contains an unknown cosmetic ID.');
    }
    final next = {...PlayerSyncInventory.defaultItemIds, ...itemIds};
    if (_setEquals(_ownedItemIds, next)) return;
    final preferences = await _loadPreferences();
    await _save(preferences, _keys.key(stateKey), next);
    _ownedItemIds
      ..clear()
      ..addAll(next);
  });

  Set<String>? _decode(Object? raw) {
    if (raw == null) return null;
    if (raw is! String) {
      throw StateError('Stored cosmetic ownership has an invalid type.');
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded.keys.toSet().length != 2 ||
        !decoded.keys.toSet().containsAll(const {'version', 'ownedItemIds'}) ||
        decoded['version'] != schemaVersion ||
        decoded['ownedItemIds'] is! List) {
      throw StateError('Stored cosmetic ownership has an invalid shape.');
    }
    final ids = decoded['ownedItemIds'] as List;
    final result = <String>{};
    for (final value in ids) {
      if (value is! String ||
          !PlayerSyncInventory.catalogSlots.containsKey(value) ||
          !result.add(value)) {
        throw StateError('Stored cosmetic ownership contains invalid IDs.');
      }
    }
    if (!result.containsAll(PlayerSyncInventory.defaultItemIds)) {
      throw StateError('Stored cosmetic ownership is missing default items.');
    }
    return result;
  }

  Future<void> _save(
    SharedPreferences preferences,
    String key,
    Set<String> itemIds,
  ) async {
    final serialized = jsonEncode({
      'version': schemaVersion,
      'ownedItemIds': itemIds.toList()..sort(),
    });
    if (!await preferences.setString(key, serialized)) {
      throw StateError('Cosmetic ownership was not persisted.');
    }
  }

  void _requireLoaded() {
    if (!_loaded) {
      throw StateError('Cosmetic ownership must be loaded before use.');
    }
  }

  bool _setEquals(Set<String> first, Set<String> second) =>
      first.length == second.length && first.containsAll(second);

  Future<T> _serialize<T>(Future<T> Function() action) async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    await previous;
    try {
      return await action();
    } finally {
      done.complete();
    }
  }
}
