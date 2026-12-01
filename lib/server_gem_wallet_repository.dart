import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

enum ServerGemWalletMigrationState { pending, complete, unknown }

class ServerGemWalletSnapshot {
  const ServerGemWalletSnapshot({
    required this.initialized,
    required this.migrationState,
    required this.legacyMigrationRequired,
    required this.earnedBalance,
    required this.paidBalance,
    required this.ownedItemIds,
  });

  final bool initialized;
  final ServerGemWalletMigrationState migrationState;
  final bool legacyMigrationRequired;
  final int earnedBalance;
  final int paidBalance;
  final Set<String> ownedItemIds;

  int get totalBalance => earnedBalance + paidBalance;

  factory ServerGemWalletSnapshot.fromMap(Map<String, dynamic> data) {
    final initialized = data['initialized'];
    final legacyRequired = data['legacyMigrationRequired'];
    final earned = data['earnedBalance'];
    final paid = data['paidBalance'];
    final rawOwned = data['ownedItemIds'];
    if (initialized is! bool ||
        legacyRequired is! bool ||
        earned is! int ||
        paid is! int ||
        earned < 0 ||
        paid < 0 ||
        rawOwned is! List ||
        rawOwned.any((id) => id is! String || id.trim().isEmpty)) {
      throw const FormatException('Invalid server wallet response.');
    }
    final migrationState = switch (data['migrationState']) {
      'complete' => ServerGemWalletMigrationState.complete,
      'pending' => ServerGemWalletMigrationState.pending,
      _ => ServerGemWalletMigrationState.unknown,
    };
    if (initialized &&
        (migrationState != ServerGemWalletMigrationState.complete ||
            legacyRequired ||
            earned > 2147483647 ||
            paid > 2147483647)) {
      throw const FormatException('Inconsistent initialized wallet response.');
    }
    if (!initialized && (earned != 0 || paid != 0)) {
      throw const FormatException('Uninitialized wallet must not expose balances.');
    }
    return ServerGemWalletSnapshot(
      initialized: initialized,
      migrationState: migrationState,
      legacyMigrationRequired: legacyRequired,
      earnedBalance: earned,
      paidBalance: paid,
      ownedItemIds: Set.unmodifiable(rawOwned.cast<String>()),
    );
  }
}

abstract interface class GemWalletStatusGateway {
  Future<Map<String, dynamic>> fetchStatus();
}

class FirebaseGemWalletStatusGateway implements GemWalletStatusGateway {
  FirebaseGemWalletStatusGateway({FirebaseFunctions? functions})
      : _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFunctions _functions;

  @override
  Future<Map<String, dynamic>> fetchStatus() async {
    final result = await _functions.httpsCallable('getGemWalletStatus').call<dynamic>();
    if (result.data is! Map) {
      throw const FormatException('Server wallet response is not an object.');
    }
    return Map<String, dynamic>.from(result.data as Map);
  }
}

/// Read-only client boundary for the authoritative server wallet.
/// It intentionally does not mutate the local legacy wallet.
class ServerGemWalletRepository {
  ServerGemWalletRepository({
    required this.uid,
    FirebaseAuth? auth,
    GemWalletStatusGateway? gateway,
    bool Function()? isAuthenticatedForUid,
  })  : _auth = auth,
        _gateway = gateway ?? FirebaseGemWalletStatusGateway(),
        _isAuthenticatedForUid = isAuthenticatedForUid;

  final String uid;
  final FirebaseAuth? _auth;
  final GemWalletStatusGateway _gateway;
  final bool Function()? _isAuthenticatedForUid;

  bool get isCurrentUserAuthenticated =>
      uid.isNotEmpty &&
      (_isAuthenticatedForUid?.call() ?? _auth?.currentUser?.uid == uid);

  Future<ServerGemWalletSnapshot> load() async {
    if (!isCurrentUserAuthenticated) {
      throw StateError('Authenticated player does not match wallet UID.');
    }
    final data = await _gateway.fetchStatus();
    if (!isCurrentUserAuthenticated) {
      throw StateError('Player identity changed during wallet request.');
    }
    return ServerGemWalletSnapshot.fromMap(data);
  }
}
