import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'player_sync_contracts.dart';

class ServerInventorySnapshot {
  const ServerInventorySnapshot({required this.revision, required this.inventory});

  final int revision;
  final PlayerSyncInventory inventory;
}

abstract interface class ServerInventoryGateway {
  Future<ServerInventorySnapshot?> fetchInventory(String uid);
}

class FirestoreServerInventoryGateway implements ServerInventoryGateway {
  FirestoreServerInventoryGateway({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  @override
  Future<ServerInventorySnapshot?> fetchInventory(String uid) async {
    try {
      final document = await _firestore
          .collection('players')
          .doc(uid)
          .collection('inventory')
          .doc('data')
          .get();

      if (!document.exists) return null;
      final data = document.data();
      final sync = data?['sync'];
      if (sync is! Map) {
        throw const FormatException('Invalid server inventory envelope.');
      }
      final revision = sync['revision'];
      final payload = sync['payload'];
      if (revision is! int || revision < 1 || payload is! Map) {
        throw const FormatException('Invalid server inventory envelope.');
      }

      final decoded = PlayerSyncInventory.decode(exists: true, data: payload);
      if (decoded.status != PlayerSyncDataStatus.valid || decoded.value == null) {
        throw const FormatException('Invalid server inventory payload.');
      }
      return ServerInventorySnapshot(revision: revision, inventory: decoded.value!);
    } on FormatException {
      rethrow;
    } on FirebaseException catch (error) {
      throw ServerInventoryAccessException(
        'Inventory request failed (Firestore ${error.code}).',
      );
    } catch (error) {
      throw ServerInventoryAccessException(
        'Inventory request failed (${error.runtimeType}).',
      );
    }
  }
}

class ServerInventoryAccessException implements Exception {
  const ServerInventoryAccessException(this.message);

  final String message;

  @override
  String toString() => 'ServerInventoryAccessException: $message';
}

/// Read-only inventory boundary. Independent of wallet balances and local GemWallet.
class ServerInventoryRepository {
  ServerInventoryRepository({
    required this.uid,
    FirebaseAuth? auth,
    ServerInventoryGateway? gateway,
    bool Function()? isAuthenticatedForUid,
  })  : _auth = auth,
        _gateway = gateway ?? FirestoreServerInventoryGateway(),
        _isAuthenticatedForUid = isAuthenticatedForUid;

  final String uid;
  final FirebaseAuth? _auth;
  final ServerInventoryGateway _gateway;
  final bool Function()? _isAuthenticatedForUid;

  bool get isCurrentUserAuthenticated =>
      uid.isNotEmpty &&
      (_isAuthenticatedForUid?.call() ?? _auth?.currentUser?.uid == uid);

  Future<ServerInventorySnapshot?> load() async {
    if (!isCurrentUserAuthenticated) {
      throw StateError('Authenticated player does not match inventory UID.');
    }
    final snapshot = await _gateway.fetchInventory(uid);
    if (!isCurrentUserAuthenticated) {
      throw StateError('Player identity changed during inventory request.');
    }
    return snapshot;
  }
}
