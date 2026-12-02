import 'player_identity.dart';

/// Immutable identity boundary for one synchronization attempt.
class PlayerSyncSession {
  const PlayerSyncSession({
    required this.uid,
    required this.identityService,
    required this.isCurrent,
  });

  final String uid;
  final PlayerIdentityService identityService;
  final bool Function() isCurrent;

  bool get isValid {
    if (uid.isEmpty || !isCurrent()) return false;
    final identity = identityService.state;
    return identity.isAuthenticated && identity.identity?.id == uid;
  }
}
