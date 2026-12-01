part of '../main.dart';

class OrbitDashApp extends StatelessWidget {
  const OrbitDashApp({
    super.key,
    this.audioController,
    this.identityService,
    this.identityServiceFactory,
    this.playerLifecycleCoordinatorFactory,
  });

  final GameAudioController? audioController;
  final PlayerIdentityService? identityService;
  final Future<PlayerIdentityService> Function()? identityServiceFactory;
  final PlayerLifecycleCoordinator Function(PlayerIdentityService service)?
  playerLifecycleCoordinatorFactory;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Orbit Dash',
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: const Color(0xff070b18),
      colorScheme: const ColorScheme.dark(primary: Color(0xff55e7ff)),
    ),
    home: PlayerAuthenticationGate(
      audioController: audioController,
      identityService: identityService,
      identityServiceFactory:
          identityServiceFactory ?? createFirebasePlayerIdentityService,
      playerLifecycleCoordinatorFactory: playerLifecycleCoordinatorFactory,
    ),
  );
}

class PlayerAuthenticationGate extends StatefulWidget {
  const PlayerAuthenticationGate({
    super.key,
    required this.audioController,
    required this.identityServiceFactory,
    this.identityService,
    this.playerLifecycleCoordinatorFactory,
  });

  final GameAudioController? audioController;
  final PlayerIdentityService? identityService;
  final Future<PlayerIdentityService> Function() identityServiceFactory;
  final PlayerLifecycleCoordinator Function(PlayerIdentityService service)?
  playerLifecycleCoordinatorFactory;

  @override
  State<PlayerAuthenticationGate> createState() =>
      _PlayerAuthenticationGateState();
}

class _PlayerAuthenticationGateState extends State<PlayerAuthenticationGate> {
  PlayerIdentityService? _identityService;
  StreamSubscription<PlayerIdentitySnapshot>? _identitySubscription;
  PlayerLifecycleCoordinator? _playerLifecycleCoordinator;
  StreamSubscription<PlayerLifecycleState>? _playerLifecycleSubscription;
  PlayerIdentitySnapshot _identityState = const PlayerIdentitySnapshot(
    status: PlayerIdentityStatus.initializing,
  );
  PlayerLifecycleState _playerLifecycleState =
      const PlayerLifecycleState.initializingIdentity();
  bool _requestInProgress = false;
  bool _playerRetryInProgress = false;
  bool _creatingService = false;
  bool _disposed = false;
  bool _ownsIdentityService = false;
  int _identityUpdateVersion = 0;
  String? _message;

  @override
  void initState() {
    super.initState();
    final injectedService = widget.identityService;
    if (injectedService != null) {
      _attachService(injectedService, owned: false);
    } else {
      unawaited(_createAndAttachService());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final identitySubscription = _identitySubscription;
    final lifecycleSubscription = _playerLifecycleSubscription;
    final coordinator = _playerLifecycleCoordinator;
    final service = _ownsIdentityService ? _identityService : null;
    _identitySubscription = null;
    _playerLifecycleSubscription = null;
    _playerLifecycleCoordinator = null;
    _identityService = null;
    unawaited(
      _disposeOwnedResources(
        coordinator,
        service,
        identitySubscription: identitySubscription,
        lifecycleSubscription: lifecycleSubscription,
      ),
    );
    super.dispose();
  }

  Future<void> _createAndAttachService() async {
    if (_disposed || !mounted || _creatingService) return;
    setState(() {
      _creatingService = true;
      _message = null;
      _identityState = const PlayerIdentitySnapshot(
        status: PlayerIdentityStatus.initializing,
      );
    });
    try {
      final service = await widget.identityServiceFactory();
      if (_disposed || !mounted) {
        await _disposeService(service);
        return;
      }
      _attachService(service, owned: true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _identityState = const PlayerIdentitySnapshot(
            status: PlayerIdentityStatus.unavailable,
            failureCode: PlayerIdentityFailureCode.unavailable,
          );
          _message = 'Sign-in is temporarily unavailable. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _creatingService = false);
    }
  }

  void _attachService(PlayerIdentityService service, {required bool owned}) {
    if (_disposed || !mounted) {
      if (owned) unawaited(_disposeService(service));
      return;
    }
    if (identical(service, _identityService) &&
        _playerLifecycleCoordinator != null) {
      return;
    }
    unawaited(_identitySubscription?.cancel());
    unawaited(_playerLifecycleSubscription?.cancel());
    final previousCoordinator = _playerLifecycleCoordinator;
    final previousService = _ownsIdentityService ? _identityService : null;
    if (previousCoordinator != null ||
        (previousService != null && !identical(previousService, service))) {
      unawaited(
        _disposeOwnedResources(
          previousCoordinator,
          identical(previousService, service) ? null : previousService,
        ),
      );
    }
    final coordinator =
        widget.playerLifecycleCoordinatorFactory?.call(service) ??
        PlayerLifecycleCoordinator(identityService: service);
    setState(() {
      _identityService = service;
      _ownsIdentityService = owned;
      _identityState = service.state;
      _playerLifecycleCoordinator = coordinator;
      _playerLifecycleState = coordinator.state;
      _playerRetryInProgress = false;
      _message = null;
    });
    _identitySubscription = service.states.listen((state) {
      if (!mounted || !identical(service, _identityService)) return;
      _identityUpdateVersion++;
      setState(() {
        _identityState = state;
        if (state.status == PlayerIdentityStatus.authenticated) {
          _message = null;
        } else if (state.failureCode == PlayerIdentityFailureCode.canceled) {
          _message = 'Sign-in was canceled. Choose an account to continue.';
        } else if (state.status == PlayerIdentityStatus.unavailable) {
          _message = 'Sign-in is temporarily unavailable. Please try again.';
        } else if (state.status == PlayerIdentityStatus.unauthenticated) {
          _message = state.failureCode == PlayerIdentityFailureCode.canceled
              ? 'Sign-in was canceled. Choose an account to continue.'
              : null;
        }
      });
    });
    _playerLifecycleSubscription = coordinator.states.listen((state) {
      if (!mounted || !identical(coordinator, _playerLifecycleCoordinator)) {
        return;
      }
      setState(() => _playerLifecycleState = state);
    });
    unawaited(coordinator.start());
    unawaited(_initializeService(service));
  }

  Future<void> _initializeService(PlayerIdentityService service) async {
    final identityUpdateVersion = _identityUpdateVersion;
    try {
      await service.initialize().timeout(const Duration(seconds: 45));
    } on TimeoutException {
      if (_canApplyFailure(service, identityUpdateVersion)) {
        setState(() {
          _identityState = const PlayerIdentitySnapshot(
            status: PlayerIdentityStatus.unavailable,
            failureCode: PlayerIdentityFailureCode.unavailable,
          );
          _message = 'Sign-in took too long. Check your connection and retry.';
        });
      }
    } catch (_) {
      if (_canApplyFailure(service, identityUpdateVersion)) {
        setState(() {
          _identityState = const PlayerIdentitySnapshot(
            status: PlayerIdentityStatus.unavailable,
            failureCode: PlayerIdentityFailureCode.unavailable,
          );
          _message = 'Sign-in is temporarily unavailable. Please try again.';
        });
      }
    }
  }

  Future<void> _retryPlayerLifecycle() async {
    if (_disposed || !mounted || _playerRetryInProgress) return;
    final coordinator = _playerLifecycleCoordinator;
    if (coordinator == null) return;
    setState(() => _playerRetryInProgress = true);
    try {
      await coordinator.retry();
    } finally {
      if (mounted && identical(coordinator, _playerLifecycleCoordinator)) {
        setState(() => _playerRetryInProgress = false);
      }
    }
  }

  Future<void> _retryAuthentication() async {
    if (_disposed || !mounted || _requestInProgress || _creatingService) {
      return;
    }
    final service = _identityService;
    if (service == null || service is UnavailablePlayerIdentityService) {
      await _createAndAttachService();
      return;
    }

    final identityUpdateVersion = _identityUpdateVersion;
    setState(() {
      _requestInProgress = true;
      _message = null;
      _identityState = const PlayerIdentitySnapshot(
        status: PlayerIdentityStatus.initializing,
      );
    });
    try {
      await service.signInWithGoogle().timeout(const Duration(seconds: 45));
    } on TimeoutException {
      if (_canApplyFailure(service, identityUpdateVersion)) {
        setState(() {
          _identityState = const PlayerIdentitySnapshot(
            status: PlayerIdentityStatus.unavailable,
            failureCode: PlayerIdentityFailureCode.unavailable,
          );
          _message = 'Sign-in took too long. Check your connection and retry.';
        });
      }
    } on PlayerIdentityException catch (error) {
      if (_canApplyFailure(service, identityUpdateVersion) &&
          error.code == PlayerIdentityFailureCode.canceled) {
        setState(() {
          _identityState = const PlayerIdentitySnapshot(
            status: PlayerIdentityStatus.unauthenticated,
            failureCode: PlayerIdentityFailureCode.canceled,
          );
          _message = 'Sign-in was canceled. Choose an account to continue.';
        });
      } else if (_canApplyFailure(service, identityUpdateVersion)) {
        setState(() {
          _identityState = const PlayerIdentitySnapshot(
            status: PlayerIdentityStatus.unavailable,
            failureCode: PlayerIdentityFailureCode.unavailable,
          );
          _message = 'Sign-in failed. Check your connection and try again.';
        });
      }
    } catch (_) {
      if (_canApplyFailure(service, identityUpdateVersion)) {
        setState(() {
          _identityState = const PlayerIdentitySnapshot(
            status: PlayerIdentityStatus.unavailable,
            failureCode: PlayerIdentityFailureCode.unavailable,
          );
          _message = 'Sign-in failed. Check your connection and try again.';
        });
      }
    } finally {
      if (mounted && !_disposed && identical(service, _identityService)) {
        setState(() => _requestInProgress = false);
      }
    }
  }

  bool _canApplyFailure(
    PlayerIdentityService service,
    int identityUpdateVersion,
  ) =>
      mounted &&
      !_disposed &&
      identical(service, _identityService) &&
      !(_identityUpdateVersion > identityUpdateVersion &&
          _identityState.isAuthenticated);

  Future<void> _disposeService(PlayerIdentityService service) async {
    if (service is! DisposablePlayerIdentityService) return;
    try {
      await (service as DisposablePlayerIdentityService).dispose();
    } catch (error, stackTrace) {
      debugPrint('Failed to dispose player identity service: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> _disposeOwnedResources(
    PlayerLifecycleCoordinator? coordinator,
    PlayerIdentityService? service, {
    StreamSubscription<PlayerIdentitySnapshot>? identitySubscription,
    StreamSubscription<PlayerLifecycleState>? lifecycleSubscription,
  }) async {
    final coordinatorDisposal = coordinator?.dispose();
    final identityCancellation = identitySubscription?.cancel();
    final lifecycleCancellation = lifecycleSubscription?.cancel();
    await Future.wait([
      _finishDisposalStep(
        coordinatorDisposal,
        'Failed to dispose player lifecycle coordinator',
      ),
      _finishDisposalStep(
        identityCancellation,
        'Failed to cancel player identity subscription',
      ),
      _finishDisposalStep(
        lifecycleCancellation,
        'Failed to cancel player lifecycle subscription',
      ),
      if (service != null) _disposeService(service),
    ]);
  }

  Future<void> _finishDisposalStep(
    Future<void>? operation,
    String failureMessage,
  ) async {
    try {
      await operation;
    } catch (error, stackTrace) {
      debugPrint('$failureMessage: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_identityState.hasRecoverableIdentity) {
      final identity = _identityState.requireRecoverableIdentity();
      final lifecycle = _playerLifecycleState;
      final session = lifecycle.session;
      if (lifecycle.phase == PlayerLifecyclePhase.ready &&
          session?.identity.id == identity.id) {
        return OrbitGamePage(
          key: ValueKey<String>(identity.id),
          audioController: widget.audioController,
          session: session,
        );
      }
      if (lifecycle.phase == PlayerLifecyclePhase.failed) {
        return _lifecycleFailureScreen(lifecycle.failure!);
      }
      return _PlayerLifecycleLoadingScreen(
        message: _lifecycleLoadingMessage(lifecycle.phase),
      );
    }
    if (_playerLifecycleState.failure?.stage ==
            PlayerLifecycleStage.identityInitialization &&
        _identityState.status == PlayerIdentityStatus.initializing) {
      return _AuthenticationMessageScreen(
        message: 'We could not verify your Google account. Please try again.',
        actionLabel: 'RETRY',
        onAction: _retryAuthentication,
        busy: _requestInProgress,
      );
    }
    if (_identityState.status == PlayerIdentityStatus.initializing ||
        _creatingService ||
        _requestInProgress) {
      return const _AuthenticationLoadingScreen();
    }
    if (_identityState.status == PlayerIdentityStatus.unavailable) {
      return _AuthenticationMessageScreen(
        message:
            _message ?? 'Sign-in is temporarily unavailable. Please try again.',
        actionLabel: 'RETRY',
        onAction: _retryAuthentication,
        busy: false,
      );
    }
    return _GoogleSignInScreen(
      message: _message,
      busy: false,
      onSignIn: _retryAuthentication,
    );
  }

  String _lifecycleLoadingMessage(PlayerLifecyclePhase phase) =>
      switch (phase) {
        PlayerLifecyclePhase.initializingIdentity => 'CHECKING YOUR ACCOUNT',
        PlayerLifecyclePhase.loadingProfile => 'LOADING YOUR PILOT PROFILE',
        PlayerLifecyclePhase.creatingProfile => 'SETTING UP YOUR PILOT PROFILE',
        PlayerLifecyclePhase.loadingPlayerData => 'SYNCING YOUR PLAYER DATA',
        PlayerLifecyclePhase.unauthenticated => 'WAITING FOR GOOGLE SIGN-IN',
        PlayerLifecyclePhase.ready => 'PREPARING YOUR SESSION',
        PlayerLifecyclePhase.failed => 'PLAYER DATA NEEDS ATTENTION',
        PlayerLifecyclePhase.disposed => 'PLAYER SESSION CLOSED',
      };

  Widget _lifecycleFailureScreen(PlayerLifecycleFailure failure) {
    final identityFailure =
        failure.stage == PlayerLifecycleStage.identityInitialization;
    return _AuthenticationMessageScreen(
      message: identityFailure
          ? 'We could not verify your Google account. Please try again.'
          : 'We could not load your player data. Check your connection and retry.',
      actionLabel: 'RETRY',
      onAction: identityFailure ? _retryAuthentication : _retryPlayerLifecycle,
      busy: identityFailure ? _requestInProgress : _playerRetryInProgress,
    );
  }
}

class _PlayerLifecycleLoadingScreen extends StatelessWidget {
  const _PlayerLifecycleLoadingScreen({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _OrbitBrandMark(),
            const SizedBox(height: 28),
            const SizedBox(
              width: 30,
              height: 30,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(height: 18),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xffa7b1c6),
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _AuthenticationLoadingScreen extends StatelessWidget {
  const _AuthenticationLoadingScreen();

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _OrbitBrandMark(),
          SizedBox(height: 28),
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('CHECKING YOUR ACCOUNT'),
        ],
      ),
    ),
  );
}

class _GoogleSignInScreen extends StatelessWidget {
  const _GoogleSignInScreen({
    required this.message,
    required this.busy,
    required this.onSignIn,
  });

  final String? message;
  final bool busy;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const _OrbitBrandMark(),
                const SizedBox(height: 36),
                const Text(
                  'YOUR RUN STARTS HERE',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xff55e7ff),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2.2,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Sign in to Orbit Dash',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Use your Google account to continue to the game.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xffa7b1c6), height: 1.5),
                ),
                if (message != null) ...[
                  const SizedBox(height: 22),
                  Text(
                    message!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xffffb4ab)),
                  ),
                ],
                const SizedBox(height: 30),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: FilledButton.icon(
                    onPressed: busy ? null : onSignIn,
                    icon: const Icon(Icons.account_circle_outlined),
                    label: Text(busy ? 'CONNECTING…' : 'CONTINUE WITH GOOGLE'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _AuthenticationMessageScreen extends StatelessWidget {
  const _AuthenticationMessageScreen({
    required this.message,
    required this.actionLabel,
    required this.onAction,
    required this.busy,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final bool busy;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _OrbitBrandMark(),
              const SizedBox(height: 28),
              const Icon(
                Icons.wifi_off_rounded,
                size: 38,
                color: Color(0xffffb4ab),
              ),
              const SizedBox(height: 16),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: busy ? null : onAction,
                child: Text(actionLabel),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _OrbitBrandMark extends StatelessWidget {
  const _OrbitBrandMark();

  @override
  Widget build(BuildContext context) => Container(
    width: 78,
    height: 78,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: const Color(0xff55e7ff), width: 2),
      boxShadow: const [
        BoxShadow(color: Color(0x3355e7ff), blurRadius: 24, spreadRadius: 3),
      ],
    ),
    child: const Icon(Icons.blur_circular, color: Color(0xff55e7ff), size: 42),
  );
}

