part of '../main.dart';

enum RunState {
  ready,
  playing,
  paused,
  over,
  achievements,
  skins,
  statistics,
  dailyChallenges,
}

enum CosmeticShopCategory { ship, orbit, core, trail }

bool isDebugCosmeticTestingEnabled({
  required bool isDebugBuild,
  required bool requested,
}) => isDebugBuild && requested;

/// Deterministic controls and observations for game-cycle widget tests.
class OrbitGameTestDriver {
  OrbitGameTestDriver({
    this.achievementPreferencesLoader,
    this.preflightPreferencesLoader,
    this.preflightPlayerIdOverride,
    this.quarantineWrite,
    this.walletWriteString,
  });

  final Future<SharedPreferences> Function()? achievementPreferencesLoader;
  final Future<SharedPreferences> Function()? preflightPreferencesLoader;
  final String? preflightPlayerIdOverride;
  final Future<bool> Function(SharedPreferences, String, Object)?
  quarantineWrite;
  final Future<bool> Function(SharedPreferences, String, String)?
  walletWriteString;
  int _lifecycleFlushCount = 0;
  int get lifecycleFlushCount => _lifecycleFlushCount;

  late void Function() _placeShieldAtPlayer;
  late void Function() _placeHazardAtPlayer;
  late void Function() _placeGemAtPlayer;
  late void Function() _moveGemAwayFromPlayer;
  late bool Function() _readShieldActive;
  late Duration Function() _readShieldRemaining;
  late int Function() _readHazardCount;
  late int Function() _readScore;
  late int Function() _readOrbitCount;
  late RunState Function() _readRunState;
  late int Function() _readTotalGems;
  late int Function() _readWalletBalance;
  late String Function() _readPlayerId;
  late bool Function(AchievementId id) _readAchievementUnlocked;
  late Future<void> Function() _flushAchievements;
  late int Function() _readRunsStarted;
  late int Function() _readShieldAbsorptions;
  late int Function() _readLosses;
  late ShipSkinId Function() _readSelectedSkin;
  late OrbitSkinId Function() _readSelectedOrbit;
  late CoreSkinId Function() _readSelectedCore;
  late TrailSkinId Function() _readSelectedTrail;
  late bool Function(ShipSkinId id) _readSkinUnlocked;
  late Future<void> Function() _flushProgress;
  late void Function(Future<void> Function()) _enqueueFeatureWrite;
  late LocalDataInventorySnapshot? Function() _readPreflightSnapshot;
  late bool Function() _readFeatureStoreLoadFailed;
  late void Function() _retryFeatureStores;

  bool get shieldActive => _readShieldActive();
  Duration get shieldRemaining => _readShieldRemaining();
  int get hazardCount => _readHazardCount();
  int get score => _readScore();
  int get orbitCount => _readOrbitCount();
  RunState get runState => _readRunState();
  int get totalGems => _readTotalGems();
  int get walletBalance => _readWalletBalance();
  String get playerId => _readPlayerId();
  bool achievementUnlocked(AchievementId id) => _readAchievementUnlocked(id);
  Future<void> flushAchievements() => _flushAchievements();
  int get runsStarted => _readRunsStarted();
  int get shieldAbsorptions => _readShieldAbsorptions();
  int get losses => _readLosses();
  ShipSkinId get selectedSkin => _readSelectedSkin();
  OrbitSkinId get selectedOrbit => _readSelectedOrbit();
  CoreSkinId get selectedCore => _readSelectedCore();
  TrailSkinId get selectedTrail => _readSelectedTrail();
  bool skinUnlocked(ShipSkinId id) => _readSkinUnlocked(id);
  Future<void> flushProgress() => _flushProgress();
  LocalDataInventorySnapshot? get preflightSnapshot => _readPreflightSnapshot();
  bool get featureStoreLoadFailed => _readFeatureStoreLoadFailed();
  void retryFeatureStores() => _retryFeatureStores();
  void queueFeatureWrite(Future<void> Function() write) =>
      _enqueueFeatureWrite(write);

  void placeShieldAtPlayer() => _placeShieldAtPlayer();
  void placeHazardAtPlayer() => _placeHazardAtPlayer();
  void placeGemAtPlayer() => _placeGemAtPlayer();
  void moveGemAwayFromPlayer() => _moveGemAwayFromPlayer();

  void _attach({
    required void Function() placeShieldAtPlayer,
    required void Function() placeHazardAtPlayer,
    required void Function() placeGemAtPlayer,
    required void Function() moveGemAwayFromPlayer,
    required bool Function() readShieldActive,
    required Duration Function() readShieldRemaining,
    required int Function() readHazardCount,
    required int Function() readScore,
    required int Function() readOrbitCount,
    required RunState Function() readRunState,
    required int Function() readTotalGems,
    required int Function() readWalletBalance,
    required String Function() readPlayerId,
    required bool Function(AchievementId id) readAchievementUnlocked,
    required Future<void> Function() flushAchievements,
    required int Function() readRunsStarted,
    required int Function() readShieldAbsorptions,
    required int Function() readLosses,
    required ShipSkinId Function() readSelectedSkin,
    required OrbitSkinId Function() readSelectedOrbit,
    required CoreSkinId Function() readSelectedCore,
    required TrailSkinId Function() readSelectedTrail,
    required bool Function(ShipSkinId id) readSkinUnlocked,
    required Future<void> Function() flushProgress,
    required void Function(Future<void> Function()) enqueueFeatureWrite,
    required LocalDataInventorySnapshot? Function() readPreflightSnapshot,
    required bool Function() readFeatureStoreLoadFailed,
    required void Function() retryFeatureStores,
  }) {
    _placeShieldAtPlayer = placeShieldAtPlayer;
    _placeHazardAtPlayer = placeHazardAtPlayer;
    _placeGemAtPlayer = placeGemAtPlayer;
    _moveGemAwayFromPlayer = moveGemAwayFromPlayer;
    _readShieldActive = readShieldActive;
    _readShieldRemaining = readShieldRemaining;
    _readHazardCount = readHazardCount;
    _readScore = readScore;
    _readOrbitCount = readOrbitCount;
    _readRunState = readRunState;
    _readTotalGems = readTotalGems;
    _readWalletBalance = readWalletBalance;
    _readPlayerId = readPlayerId;
    _readAchievementUnlocked = readAchievementUnlocked;
    _flushAchievements = flushAchievements;
    _readRunsStarted = readRunsStarted;
    _readShieldAbsorptions = readShieldAbsorptions;
    _readLosses = readLosses;
    _readSelectedSkin = readSelectedSkin;
    _readSelectedOrbit = readSelectedOrbit;
    _readSelectedCore = readSelectedCore;
    _readSelectedTrail = readSelectedTrail;
    _readSkinUnlocked = readSkinUnlocked;
    _flushProgress = flushProgress;
    _enqueueFeatureWrite = enqueueFeatureWrite;
    _readPreflightSnapshot = readPreflightSnapshot;
    _readFeatureStoreLoadFailed = readFeatureStoreLoadFailed;
    _retryFeatureStores = retryFeatureStores;
  }
}

class OrbitGamePage extends StatefulWidget {
  const OrbitGamePage({
    super.key,
    this.audioController,
    this.session,
    this.testDriver,
    this.onLocalDataInventoryReady,
    this.dailyChallengesNow,
    this.orbitUnlockNotificationDuration = const Duration(milliseconds: 2000),
  });

  final GameAudioController? audioController;
  final PlayerSessionSnapshot? session;
  final OrbitGameTestDriver? testDriver;
  final ValueChanged<LocalDataInventorySnapshot>? onLocalDataInventoryReady;
  final DateTime Function()? dailyChallengesNow;
  final Duration orbitUnlockNotificationDuration;

  @override
  State<OrbitGamePage> createState() => _OrbitGamePageState();
}

class _OrbitGamePageState extends State<OrbitGamePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final GlobalKey _orbitCanvasKey = GlobalKey();
  late final GameAudioController _audio;
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  RunState _state = RunState.ready;
  int _score = 0;
  int _best = 0;
  int _orbitCount = 2;
  int _highestOrbitCount = 2;
  String? _orbitUnlockMessage;
  Timer? _orbitUnlockTimer;
  int _orbitUnlockNotificationGeneration = 0;
  bool _newRecord = false;
  static const _survivalBestKey = 'orbit_dash_survival_best';
  late final String _playerId;
  late final PlayerStatisticsStore _statisticsStore;
  late final SkinStore _skinStore;
  late final AppearanceStore _appearanceStore;
  late final GemWallet _wallet;
  late final CosmeticsOwnershipStore _cosmeticsOwnershipStore;
  late final GemPurchaseService? _gemPurchaseService;
  late final CloudInventorySyncService? _cloudInventorySyncService;
  bool get _debugCosmeticTestingEnabled => isDebugCosmeticTestingEnabled(
    isDebugBuild: kDebugMode,
    requested: _debugCosmeticTestingRequested,
  );
  ShipSkinId get _activeShipSkin =>
      _debugCosmeticTestingEnabled && _debugShipSkin != null
      ? _debugShipSkin!
      : _skinStore.selectedSkin;
  OrbitSkinId get _activeOrbitSkin =>
      _debugCosmeticTestingEnabled && _debugOrbitSkin != null
      ? _debugOrbitSkin!
      : _appearanceStore.selectedOrbit;
  CoreSkinId get _activeCoreSkin =>
      _debugCosmeticTestingEnabled && _debugCoreSkin != null
      ? _debugCoreSkin!
      : _appearanceStore.selectedCore;
  TrailSkinId get _activeTrailSkin =>
      _debugCosmeticTestingEnabled && _debugTrailSkin != null
      ? _debugTrailSkin!
      : _appearanceStore.selectedTrail;
  int _pickupSequence = 0;
  int _runToken = 0;
  bool _appIsActive = true;
  Future<void> _backgroundProgressFlushes = Future<void>.value();
  bool _purchaseInProgress = false;
  String? _purchasingItemId;
  String? _shopFeedbackMessage;
  bool _shopFeedbackIsError = false;
  bool _debugCosmeticTestingRequested = false;
  ShipSkinId? _debugShipSkin;
  OrbitSkinId? _debugOrbitSkin;
  CoreSkinId? _debugCoreSkin;
  TrailSkinId? _debugTrailSkin;
  CosmeticShopCategory _selectedShopCategory = CosmeticShopCategory.ship;
  late final DailyChallengeStore _dailyChallengeStore;
  bool _dailyChallengesLoaded = false;
  bool _dailyChallengesLoadFailed = false;
  bool _featureStoresLoaded = false;
  bool _featureStoreLoadFailed = false;
  late Future<void> _featureStoresReady;
  LocalDataInventorySnapshot? _localDataInventory;
  late final AchievementStore _achievementStore;
  Future<void> _achievementUpdates = Future<void>.value();
  Future<void> _pendingFeatureWrites = Future<void>.value();
  final List<_FeatureWriteFailure> _featureWriteFailures = [];
  bool _achievementsLoaded = false;
  bool _achievementsLoadFailed = false;
  bool _achievementsLoading = false;
  int _lane = 0;
  double _angle = -math.pi / 2;
  double _gemAngle = 0.7;
  int _gemLane = 1;
  final List<_Hazard> _hazards = [];
  double _spawnClock = 0;
  final TemporaryShield _shield = TemporaryShield();
  final math.Random _random = math.Random();
  _ShieldPickup? _shieldPickup;
  double _shieldSpawnClock = 0;
  double _nextShieldSpawnAt = 12;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _playerId =
        widget.session?.identity.id ?? AccountScopedPreferences.localPlayerId;
    _statisticsStore = PlayerStatisticsStore(playerId: _playerId);
    _skinStore = SkinStore(playerId: _playerId);
    _appearanceStore = AppearanceStore(playerId: _playerId);
    _wallet = GemWallet(
      playerId: _playerId,
      writeString: widget.testDriver?.walletWriteString,
    );
    _cosmeticsOwnershipStore = CosmeticsOwnershipStore(playerId: _playerId);
    _gemPurchaseService = _createGemPurchaseService(
      widget.session?.identity.id,
    );
    final session = widget.session;
    _cloudInventorySyncService =
        session == null || session.identity.id != _playerId
        ? null
        : CloudInventorySyncService(
            repository: session.repository,
            uid: session.identity.id,
            isAuthenticatedForUid: _isCloudInventorySyncIdentityCurrent,
          );
    _achievementStore = AchievementStore(
      playerId: _playerId,
      loadPreferences: widget.testDriver?.achievementPreferencesLoader,
    );
    _audio = widget.audioController ?? GameAudioManager();
    _dailyChallengeStore = DailyChallengeStore(
      playerId: _playerId,
      now: widget.dailyChallengesNow,
    );
    _audio.addListener(_audioSettingsChanged);
    unawaited(
      _audio.initialize().then((_) {
        if (mounted) _audio.setGameState(_audioStateFor(_state));
      }),
    );
    _ticker = createTicker(_tick);
    widget.testDriver?._attach(
      placeShieldAtPlayer: () => setState(() {
        _shieldPickup = _ShieldPickup(_angle, _lane);
      }),
      placeHazardAtPlayer: () => setState(() {
        _hazards.add(_Hazard(_angle, _lane));
      }),
      placeGemAtPlayer: () => setState(() {
        _gemAngle = _angle;
        _gemLane = _lane;
      }),
      moveGemAwayFromPlayer: () => setState(() {
        _gemLane = (_lane + 1) % _orbitCount;
        _gemAngle = _angle;
      }),
      readShieldActive: () => _shield.isActive,
      readShieldRemaining: () => _shield.remaining,
      readHazardCount: () => _hazards.length,
      readScore: () => _score,
      readOrbitCount: () => _orbitCount,
      readRunState: () => _state,
      readTotalGems: () => _achievementStore.totalGems,
      readWalletBalance: () => _wallet.balance,
      readPlayerId: () => _playerId,
      readAchievementUnlocked: _achievementStore.isUnlocked,
      flushAchievements: _flushAchievements,
      readRunsStarted: () => _statisticsStore.runsStarted,
      readShieldAbsorptions: () => _statisticsStore.shieldAbsorptions,
      readLosses: () => _statisticsStore.losses,
      readSelectedSkin: () => _activeShipSkin,
      readSelectedOrbit: () => _activeOrbitSkin,
      readSelectedCore: () => _activeCoreSkin,
      readSelectedTrail: () => _activeTrailSkin,
      readSkinUnlocked: (id) =>
          id == ShipSkinId.defaultSkin ||
          _cosmeticsOwnershipStore.owns('ship.${id.name}'),
      flushProgress: _flushProgress,
      enqueueFeatureWrite: _queueFeatureWrite,
      readPreflightSnapshot: () => _localDataInventory,
      readFeatureStoreLoadFailed: () => _featureStoreLoadFailed,
      retryFeatureStores: _retryFeatureStores,
    );
    _featureStoresReady = _preflightThenLoadFeatureStores();
    unawaited(_featureStoresReady);
  }

  GemPurchaseService? _createGemPurchaseService(String? sessionUid) {
    if (sessionUid == null || sessionUid.isEmpty || sessionUid != _playerId) {
      return null;
    }
    try {
      if (Firebase.apps.isEmpty ||
          FirebaseAuth.instance.currentUser?.uid != sessionUid) {
        return null;
      }
      return GooglePlayGemPurchaseService(
        uid: sessionUid,
        wallet: _wallet,
        auth: FirebaseAuth.instance,
        onBalanceChanged: (_) {
          if (mounted) setState(() {});
        },
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _preflightThenLoadFeatureStores() async {
    try {
      _featureStoresLoaded = false;
      final inventory = await LocalDataPreflight(
        playerId: widget.testDriver?.preflightPlayerIdOverride ?? _playerId,
        loadPreferences: widget.testDriver?.preflightPreferencesLoader,
      ).inspect();
      if (!mounted) return;
      _localDataInventory = inventory;
      if (!inventory.isComplete || inventory.playerId != _playerId) {
        throw StateError('Local data preflight was incomplete or mismatched.');
      }
      widget.onLocalDataInventoryReady?.call(inventory);
      final invalidDomains = LocalDataDomain.values.where(
        (domain) =>
            inventory.domains[domain]?.presence == LocalDataPresence.invalid,
      );
      if (invalidDomains.isNotEmpty) {
        if (invalidDomains.contains(LocalDataDomain.gemWallet)) {
          final preferences =
              await (widget.testDriver?.preflightPreferencesLoader?.call() ??
                  SharedPreferences.getInstance());
          await LocalDataQuarantine.preserveInvalidWallet(
            preferences: preferences,
            playerId: _playerId,
            writeValue: widget.testDriver?.quarantineWrite,
          );
        }
        throw StateError(
          'Invalid local player data requires protection before loading.',
        );
      }
      final preferences = await SharedPreferences.getInstance();
      final bestScore = preferences.getInt(
        AccountScopedPreferences.keyFor(_playerId, _survivalBestKey),
      );
      if (!mounted) return;
      setState(() => _best = bestScore ?? 0);
      await _loadFeatureStores();
    } catch (error) {
      debugPrint('Failed to inspect local player data: $error');
      if (mounted) setState(() => _featureStoreLoadFailed = true);
    }
  }

  Future<void> _loadFeatureStores() async {
    await _loadDailyChallenges();
    await _loadAchievements();
    try {
      await _wallet.load();
      await _cosmeticsOwnershipStore.load(legacyWallet: _wallet);
      if (!_achievementsLoaded) {
        throw StateError('Lifetime gem progress is unavailable.');
      }
      await _statisticsStore.load();
      await _skinStore.load(
        ownedItemIds: _cosmeticsOwnershipStore.ownedItemIds,
      );
      await _appearanceStore.load(
        ownedItemIds: _cosmeticsOwnershipStore.ownedItemIds,
      );
      if (mounted) {
        setState(() {
          _featureStoresLoaded = true;
          _featureStoreLoadFailed = false;
        });
        unawaited(_syncCloudInventory());
      }
    } catch (error) {
      debugPrint('Failed to load skin and statistics progress: $error');
      if (mounted) setState(() => _featureStoreLoadFailed = true);
    }
  }

  bool _isCloudInventorySyncIdentityCurrent(String uid) {
    final session = widget.session;
    if (session == null || uid != _playerId || session.identity.id != uid) {
      return false;
    }
    try {
      return Firebase.apps.isNotEmpty &&
          FirebaseAuth.instance.currentUser?.uid == uid;
    } catch (_) {
      return false;
    }
  }

  bool _canBootstrapCloudInventory() {
    final inventory = _localDataInventory;
    if (inventory == null ||
        !_featureStoresLoaded ||
        _featureStoreLoadFailed ||
        !inventory.isComplete ||
        inventory.playerId != _playerId ||
        inventory.legacy.presence != LocalDataPresence.missing ||
        inventory.legacy.detectedKeys.isNotEmpty ||
        inventory.domains.values.any(
          (domain) => domain.presence == LocalDataPresence.invalid,
        )) {
      return false;
    }

    const requiredDomains = [
      LocalDataDomain.gemWallet,
      LocalDataDomain.cosmeticsOwnership,
      LocalDataDomain.skin,
      LocalDataDomain.appearance,
    ];
    if (requiredDomains.any(
      (domain) =>
          inventory.domains[domain]?.presence != LocalDataPresence.present,
    )) {
      return false;
    }

    return _wallet.isLoaded &&
        _cosmeticsOwnershipStore.isLoaded &&
        _skinStore.isLoaded &&
        _appearanceStore.isLoaded &&
        _wallet.playerId == _playerId &&
        _skinStore.playerId == _playerId &&
        _appearanceStore.playerId == _playerId;
  }

  Future<void> _syncCloudInventory() async {
    final service = _cloudInventorySyncService;
    if (service == null || !service.isEnabled) return;
    if (!_featureStoresLoaded ||
        _featureStoreLoadFailed ||
        !_isCloudInventorySyncIdentityCurrent(_playerId)) {
      return;
    }

    try {
      final localInventory = PlayerSyncMappers.inventory(
        ownershipStore: _cosmeticsOwnershipStore,
        shipStore: _skinStore,
        appearanceStore: _appearanceStore,
      );
      final result = await service.sync(
        localInventory: localInventory,
        canBootstrapCloud: _canBootstrapCloudInventory(),
      );
      if (!result.isSuccessful &&
          result.status != CloudInventorySyncStatus.disabled) {
        debugPrint('Cloud inventory sync skipped: ${result.status.name}');
      }
    } catch (error) {
      // Cloud inventory sync must never interrupt local gameplay.
      debugPrint('Cloud inventory sync failed nonfatally: $error');
    }
  }

  Future<void> _loadDailyChallenges() async {
    try {
      await _dailyChallengeStore.load();
      _dailyChallengesLoaded = true;
      _dailyChallengesLoadFailed = false;
    } catch (error) {
      debugPrint('Failed to load daily challenges: $error');
      _dailyChallengesLoaded = false;
      _dailyChallengesLoadFailed = true;
    }
  }

  void _retryFeatureStores() {
    _featureStoreLoadFailed = false;
    _featureStoresReady = _preflightThenLoadFeatureStores();
    unawaited(_featureStoresReady);
  }

  Future<void> _flushProgress() async {
    await _featureStoresReady;
    await _flushAchievements();
    await _pendingFeatureWrites;
    await _statisticsStore.flush();
    await _skinStore.flush();
    await _appearanceStore.flush();
    await _wallet.flush();
    await _cosmeticsOwnershipStore.flush();
    await _dailyChallengeStore.flush();
    if (_featureWriteFailures.isNotEmpty) {
      final failure = _featureWriteFailures.removeAt(0);
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
  }

  void _queueFeatureWrite(Future<void> Function() write) {
    _pendingFeatureWrites = _pendingFeatureWrites
        .then((_) => write())
        .catchError((Object error, StackTrace stackTrace) {
          debugPrint('Queued feature write failed: $error');
          _featureWriteFailures.add(_FeatureWriteFailure(error, stackTrace));
        });
  }

  Future<void> _loadAchievements() async {
    final inventory = _localDataInventory;
    if (inventory == null ||
        !inventory.isComplete ||
        inventory.playerId != _playerId ||
        inventory.domains.values.any(
          (result) => result.presence == LocalDataPresence.invalid,
        )) {
      _achievementsLoadFailed = true;
      _featureStoreLoadFailed = true;
      if (mounted) setState(() {});
      return;
    }
    if (_achievementsLoading || _achievementsLoaded) return;
    _achievementsLoading = true;
    try {
      await _achievementStore.load();
      if (mounted) {
        setState(() {
          _achievementsLoaded = true;
          _achievementsLoadFailed = false;
        });
      }
    } catch (error) {
      debugPrint('Failed to load achievements: $error');
      if (mounted) setState(() => _achievementsLoadFailed = true);
    } finally {
      _achievementsLoading = false;
      if (mounted) setState(() {});
    }
  }

  void _queueAchievementUpdate(
    Future<List<AchievementId>> update, {
    bool notify = true,
  }) {
    _achievementUpdates = _achievementUpdates.then((_) async {
      try {
        final newlyUnlocked = await update;
        if (!mounted) return;
        if (newlyUnlocked.isNotEmpty) setState(() {});
        if (notify) {
          for (final id in newlyUnlocked) {
            _showAchievementNotice(id);
          }
        }
      } catch (error) {
        debugPrint('Failed to update achievements: $error');
      }
    });
  }

  Future<void> _flushAchievements() async {
    await _achievementStore.flush();
    await _achievementUpdates;
  }

  void _showAchievementNotice(AchievementId id) {
    final definition = achievementDefinitions.firstWhere(
      (achievement) => achievement.id == id,
    );
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: ValueKey('achievement-notice-${id.name}'),
          duration: const Duration(seconds: 3),
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xff17243a),
          content: Row(
            children: [
              const Icon(Icons.emoji_events_rounded, color: Color(0xffffd66e)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${definition.title} unlocked!',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      );
  }

  void _showShopFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _shopFeedbackMessage = message;
      _shopFeedbackIsError = isError;
    });
  }

  void _clearShopFeedback() {
    _shopFeedbackMessage = null;
    _shopFeedbackIsError = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isResumed = state == AppLifecycleState.resumed;
    _audio.setAppActive(isResumed);
    if (isResumed) {
      _appIsActive = true;
      return;
    }
    if (!_appIsActive) return;
    _appIsActive = false;
    if (_state == RunState.playing) _pause(playEffect: false);
    if (widget.testDriver != null) {
      widget.testDriver!._lifecycleFlushCount++;
    }
    _backgroundProgressFlushes = _backgroundProgressFlushes.then((_) async {
      try {
        await _flushProgress();
      } catch (error, stackTrace) {
        debugPrint('Failed to flush gameplay progress in background: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
    });
  }

  void _audioSettingsChanged() {
    if (mounted) setState(() {});
  }

  void _tick(Duration now) {
    if (_state != RunState.playing) return;
    final dt = _lastTick == Duration.zero
        ? 0.0
        : ((now - _lastTick).inMicroseconds / 1000000)
              .clamp(0.0, 0.05)
              .toDouble();
    _lastTick = now;
    setState(() {
      final shieldWasActive = _shield.isActive;
      _shield.advance(Duration(microseconds: (dt * 1000000).round()));
      final speed = playerSpeedForScore(_score);
      _angle += speed * dt;
      _spawnClock += dt;
      if (_spawnClock > hazardSpawnIntervalForScore(_score)) {
        _spawnClock = 0;
        _hazards.add(
          _Hazard(
            (_angle + math.pi + 0.4) % (math.pi * 2),
            hazardLaneForScore(_score, _lane, _orbitCount),
          ),
        );
      }
      _updateShieldSpawn(dt);
      final pickup = _shieldPickup;
      if (!shieldWasActive && !_shield.isActive && pickup != null) {
        if (shouldCollectShield(
          playerLane: _lane,
          shieldLane: pickup.lane,
          playerAngle: _angle,
          shieldAngle: pickup.angle,
        )) {
          _shield.activate();
          _shieldPickup = null;
          _shieldSpawnClock = 0;
        }
      }
      final absorbedHazards = <_Hazard>[];
      for (final hazard in _hazards) {
        hazard.angle = (hazard.angle + speed * 0.7 * dt) % (math.pi * 2);
        final collision = isLaneCollision(
          playerLane: _lane,
          hazardLane: hazard.lane,
          playerAngle: _angle,
          hazardAngle: hazard.angle,
        );
        final collisionResponse = shieldCollisionResponse(
          _shield,
          collision: collision,
        );
        if (collisionResponse != ShieldCollisionResponse.noCollision) {
          if (collisionResponse == ShieldCollisionResponse.absorbed) {
            absorbedHazards.add(hazard);
            _queueFeatureWrite(_recordShieldAbsorption);
            _queueFeatureWrite(
              () => _recordDailyChallengeEvent(
                DailyChallengeEvent.shieldAbsorbed,
              ),
            );
            _queueAchievementUpdate(
              _achievementStore.unlock(AchievementId.savedByShield),
            );
            continue;
          }
          _finish();
          return;
        }
        hazard.relativeAngleTravel += speed * 0.3 * dt;
      }
      _hazards.removeWhere(
        (h) =>
            absorbedHazards.contains(h) ||
            hazardLifetimeExpired(h.relativeAngleTravel),
      );
      if (shouldCollectGem(
        playerLane: _lane,
        gemLane: _gemLane,
        playerAngle: _angle,
        gemAngle: _gemAngle,
      )) {
        _score++;
        _audio.playEffect(GameSoundEffect.gemCollect);
        final updatedOrbitCount = survivalOrbitCountForScore(_score);
        if (updatedOrbitCount > _orbitCount) {
          _orbitCount = updatedOrbitCount;
          _showOrbitUnlockNotification(updatedOrbitCount);
        }
        _highestOrbitCount = math.max(_highestOrbitCount, _orbitCount);
        final placement = randomizedGemPlacement(
          orbitCount: _orbitCount,
          random: _random,
          avoidAngle: _angle,
        );
        _gemAngle = placement.angle;
        _gemLane = placement.lane;
        _queueAchievementUpdate(_recordGemProgress());
        final pickupId = 'pickup:$_runToken:${++_pickupSequence}';
        _queueFeatureWrite(() async {
          await _wallet.creditPickupOnce(pickupId, 1);
        });
        _queueFeatureWrite(
          () => _recordDailyChallengeEvent(DailyChallengeEvent.gemCollected),
        );
        _queueAchievementUpdate(
          _achievementStore.recordRunProgress(_score, _highestOrbitCount),
        );
        if (_score == 10) {
          _queueFeatureWrite(
            () => _recordDailyChallengeEvent(DailyChallengeEvent.orbitReached),
          );
        }
      }
    });
  }

  void _updateShieldSpawn(double dt) {
    if (_shield.isActive || _shieldPickup != null) {
      _shieldSpawnClock = 0;
      return;
    }
    _shieldSpawnClock += dt;
    if (_shieldSpawnClock < _nextShieldSpawnAt) return;

    _shieldSpawnClock = 0;
    _nextShieldSpawnAt = 12 + _random.nextDouble() * 8;
    _shieldPickup = _ShieldPickup(
      (_angle + 0.4 + _random.nextDouble() * 1.4) % _fullTurn,
      _random.nextInt(_orbitCount),
    );
  }

  void _showOrbitUnlockNotification(int orbitCount) {
    _orbitUnlockTimer?.cancel();
    final generation = ++_orbitUnlockNotificationGeneration;
    _orbitUnlockMessage = 'ORBIT $orbitCount UNLOCKED';
    _orbitUnlockTimer = Timer(widget.orbitUnlockNotificationDuration, () {
      if (!mounted || generation != _orbitUnlockNotificationGeneration) return;
      setState(() {
        _orbitUnlockMessage = null;
        _orbitUnlockTimer = null;
      });
    });
  }

  void _clearOrbitUnlockNotification() {
    _orbitUnlockTimer?.cancel();
    _orbitUnlockTimer = null;
    _orbitUnlockNotificationGeneration++;
    _orbitUnlockMessage = null;
  }

  void _start() {
    if (!_featureStoresLoaded || _featureStoreLoadFailed) return;
    if (_state == RunState.playing) return;
    setState(() {
      _clearOrbitUnlockNotification();
      _orbitCount = 2;
      _highestOrbitCount = 2;
      _wallet.beginPickupSession();
      _runToken = DateTime.now().microsecondsSinceEpoch;
      _pickupSequence = 0;
      _score = 0;
      _lane = 0;
      _angle = -math.pi / 2;
      _spawnClock = 0;
      _hazards.clear();
      _shield.reset();
      _shieldPickup = null;
      _shieldSpawnClock = 0;
      _nextShieldSpawnAt = 12 + _random.nextDouble() * 8;
      final placement = randomizedGemPlacement(
        orbitCount: _orbitCount,
        random: _random,
        avoidAngle: _angle,
      );
      _gemAngle = placement.angle;
      _gemLane = placement.lane;
      _newRecord = false;
      _state = RunState.playing;
      _lastTick = Duration.zero;
    });
    _ticker.start();
    _audio.setGameState(AudioRunState.playing);
    _audio.playEffect(GameSoundEffect.start);
    _queueFeatureWrite(_recordRunStarted);
    _queueFeatureWrite(
      () => _recordDailyChallengeEvent(DailyChallengeEvent.runStarted),
    );
  }

  void _finish() {
    if (_state != RunState.playing) return;
    _state = RunState.over;
    _ticker.stop();
    _shield.reset();
    _shieldPickup = null;
    _audio.setGameState(AudioRunState.over);
    _audio.playEffect(GameSoundEffect.collision);
    _saveBestScore();
    _queueFeatureWrite(
      () => _statisticsStore.recordSurvivalRun(_score, _highestOrbitCount),
    );
    _queueFeatureWrite(_recordLoss);
  }

  void _saveBestScore() {
    if (_score <= _best) return;
    _best = _score;
    _newRecord = true;
    final bestScore = _score;
    _queueFeatureWrite(() async {
      final preferences = await SharedPreferences.getInstance();
      final persisted = await preferences.setInt(
        AccountScopedPreferences.keyFor(_playerId, _survivalBestKey),
        bestScore,
      );
      if (!persisted) {
        throw StateError('Survival best score was not persisted.');
      }
    });
  }

  Future<List<AchievementId>> _recordGemProgress() async {
    final newlyUnlocked = await _achievementStore.recordGem();
    return newlyUnlocked;
  }

  Future<void> _recordRunStarted() async {
    try {
      await _statisticsStore.recordRunStarted();
      if (mounted) setState(() {});
    } catch (error) {
      debugPrint('Failed to save started-run statistic: $error');
      rethrow;
    }
  }

  Future<void> _recordShieldAbsorption() async {
    try {
      await _statisticsStore.recordShieldAbsorption();
      if (mounted) setState(() {});
    } catch (error) {
      debugPrint('Failed to save shield statistic: $error');
      rethrow;
    }
  }

  Future<void> _recordLoss() async {
    try {
      await _statisticsStore.recordLoss();
      if (mounted) setState(() {});
    } catch (error) {
      debugPrint('Failed to save loss statistic: $error');
      rethrow;
    }
  }

  Future<void> _recordDailyChallengeEvent(DailyChallengeEvent event) async {
    try {
      await _dailyChallengeStore.recordEvent(event);
      if (mounted) setState(() {});
    } catch (error) {
      debugPrint('Failed to save daily challenge progress: $error');
    }
  }

  void _pause({bool playEffect = true}) {
    setState(() => _state = RunState.paused);
    _ticker.stop();
    _audio.setGameState(AudioRunState.paused);
    if (playEffect) _audio.playEffect(GameSoundEffect.pause);
  }

  void _resume() {
    setState(() => _state = RunState.playing);
    _lastTick = Duration.zero;
    _ticker.start();
    _audio.setGameState(AudioRunState.playing);
    _audio.playEffect(GameSoundEffect.resume);
  }

  void _returnToMenu() {
    _clearShopFeedback();
    _ticker.stop();
    _hazards.clear();
    _spawnClock = 0;
    _shield.reset();
    _shieldPickup = null;
    _shieldSpawnClock = 0;
    _lastTick = Duration.zero;
    setState(() => _state = RunState.ready);
    _audio.setGameState(AudioRunState.menu);
  }

  void _openAchievements() {
    setState(() => _state = RunState.achievements);
    _audio.setGameState(AudioRunState.menu);
  }

  void _openSkins() {
    setState(() {
      _state = RunState.skins;
      _selectedShopCategory = CosmeticShopCategory.ship;
    });
    _audio.setGameState(AudioRunState.menu);
  }

  void _openGemShop() {
    _clearShopFeedback();
    showDialog<void>(
      context: context,
      builder: (_) => GemShopDialog(
        balance: _wallet.balance,
        service: _gemPurchaseService ?? const UnavailableGemPurchaseService(),
      ),
    ).then((_) {
      if (mounted) setState(() {});
    });
  }

  Widget _getGemsButton({required bool compactWidth}) => Semantics(
    label: 'Get Gems',
    button: true,
    child: Tooltip(
      message: 'Get Gems',
      child: SizedBox(
        width: compactWidth ? 68 : 88,
        height: 48,
        child: TextButton(
          key: const ValueKey('get-gems-button'),
          onPressed: _openGemShop,
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xffffd66e),
            padding: EdgeInsets.zero,
            overlayColor: const Color(0x22ffd66e),
            textStyle: TextStyle(
              fontSize: compactWidth ? 9 : 10,
              letterSpacing: compactWidth ? .15 : .6,
              fontWeight: FontWeight.w900,
            ),
          ),
          child: const Text('GET GEMS'),
        ),
      ),
    ),
  );

  void _openStatistics() {
    setState(() => _state = RunState.statistics);
    _audio.setGameState(AudioRunState.menu);
  }

  void _openDailyChallenges() {
    setState(() {
      _state = RunState.dailyChallenges;
      _dailyChallengesLoaded = false;
      _dailyChallengesLoadFailed = false;
    });
    _audio.setGameState(AudioRunState.menu);
    unawaited(_refreshDailyChallenges());
  }

  Future<void> _refreshDailyChallenges() async {
    await _loadDailyChallenges();
    if (mounted) setState(() {});
  }

  Future<void> _claimDailyChallengeReward(String id) async {
    try {
      await _dailyChallengeStore.claimReward(
        id,
        onGrant: (reward, date) async {
          final credited = await _wallet.creditDailyRewardOnce(
            dateKey: date,
            challengeId: id,
            amount: reward,
          );
          return credited || _wallet.hasDailyReward(date, id);
        },
      );
      if (mounted) setState(() {});
    } catch (error) {
      debugPrint('Failed to claim daily challenge reward: $error');
    }
  }

  Future<void> _selectSkin(ShipSkinId id) async {
    if (_debugCosmeticTestingEnabled) {
      setState(() => _debugShipSkin = id);
      return;
    }
    final skin = shipSkins.firstWhere((item) => item.id == id);
    final owned =
        id == ShipSkinId.defaultSkin ||
        _cosmeticsOwnershipStore.owns(skin.itemId);
    if (!owned) {
      await _purchaseSkin(skin);
      return;
    }
    try {
      final selected = await _skinStore.select(
        id,
        ownedItemIds: {
          'ship.defaultSkin',
          ..._cosmeticsOwnershipStore.ownedItemIds,
        },
      );
      if (!mounted) return;
      if (selected) {
        setState(() {});
        _showShopFeedback('Cosmetic equipped.');
      } else {
        _showShopFeedback(
          'Could not equip this cosmetic. Please try again.',
          isError: true,
        );
      }
    } catch (error) {
      debugPrint('Failed to save selected ship skin: $error');
      _showShopFeedback(
        'Could not equip this cosmetic. Please try again.',
        isError: true,
      );
    }
  }

  Future<bool> _purchaseCosmetic({
    required String itemId,
    required int price,
  }) async {
    // Recover safely if the wallet write succeeded but ownership persistence
    // failed on the previous attempt. Never charge the same item twice.
    if (!_wallet.purchasedItemIds.contains(itemId)) {
      final charged = await _wallet.purchase(itemId: itemId, price: price);
      if (!charged) return false;
    }
    return _cosmeticsOwnershipStore.grantPurchasedItem(itemId);
  }

  Future<void> _purchaseSkin(ShipSkin skin) async {
    if (_purchaseInProgress ||
        skin.price <= 0 ||
        _cosmeticsOwnershipStore.owns(skin.itemId)) {
      return;
    }
    _clearShopFeedback();
    _purchaseInProgress = true;
    _purchasingItemId = skin.itemId;
    if (mounted) setState(() {});
    try {
      final purchased = await _purchaseCosmetic(
        itemId: skin.itemId,
        price: skin.price,
      );
      if (!mounted) return;
      if (purchased) {
        setState(() {});
        _showShopFeedback('Cosmetic purchased. Select it again to equip.');
      } else {
        _showShopFeedback(
          'Purchase could not be completed. Check your Gems and try again.',
          isError: true,
        );
      }
    } catch (error) {
      debugPrint('Failed to purchase ship skin: $error');
      _showShopFeedback(
        'Could not finish saving cosmetic ownership. Retry; recorded purchases will not be charged again.',
        isError: true,
      );
    } finally {
      _purchaseInProgress = false;
      _purchasingItemId = null;
      if (mounted) setState(() {});
    }
  }

  Future<void> _selectOrbitSkin(OrbitSkinId id) async {
    if (_debugCosmeticTestingEnabled) {
      setState(() => _debugOrbitSkin = id);
      return;
    }
    final skin = orbitSkins.firstWhere((item) => item.id == id);
    if (id != OrbitSkinId.defaultOrbit &&
        !_cosmeticsOwnershipStore.owns(skin.itemId)) {
      if (_purchaseInProgress) return;
      _clearShopFeedback();
      _purchaseInProgress = true;
      _purchasingItemId = skin.itemId;
      if (mounted) setState(() {});
      try {
        final purchased = await _purchaseCosmetic(
          itemId: skin.itemId,
          price: skin.price,
        );
        if (!mounted) return;
        if (purchased) {
          setState(() {});
          _showShopFeedback('Cosmetic purchased. Select it again to equip.');
        } else {
          _showShopFeedback(
            'Purchase could not be completed. Check your Gems and try again.',
            isError: true,
          );
        }
      } catch (error) {
        debugPrint('Failed to purchase orbit skin: $error');
        _showShopFeedback(
          'Could not finish saving cosmetic ownership. Retry; recorded purchases will not be charged again.',
          isError: true,
        );
      } finally {
        _purchaseInProgress = false;
        _purchasingItemId = null;
        if (mounted) setState(() {});
      }
      return;
    }
    try {
      final selected = await _appearanceStore.selectOrbit(
        id,
        ownedItemIds: _cosmeticsOwnershipStore.ownedItemIds,
      );
      if (!mounted) return;
      if (selected) {
        setState(() {});
        _showShopFeedback('Cosmetic equipped.');
      } else {
        _showShopFeedback(
          'Could not equip this cosmetic. Please try again.',
          isError: true,
        );
      }
    } catch (error) {
      debugPrint('Failed to save selected orbit skin: $error');
      _showShopFeedback(
        'Could not equip this cosmetic. Please try again.',
        isError: true,
      );
    }
  }

  Future<void> _selectCoreSkin(CoreSkinId id) async {
    if (_debugCosmeticTestingEnabled) {
      setState(() => _debugCoreSkin = id);
      return;
    }
    final skin = coreSkins.firstWhere((item) => item.id == id);
    if (id != CoreSkinId.defaultCore &&
        !_cosmeticsOwnershipStore.owns(skin.itemId)) {
      if (_purchaseInProgress) return;
      _clearShopFeedback();
      _purchaseInProgress = true;
      _purchasingItemId = skin.itemId;
      if (mounted) setState(() {});
      try {
        final purchased = await _purchaseCosmetic(
          itemId: skin.itemId,
          price: skin.price,
        );
        if (!mounted) return;
        if (purchased) {
          setState(() {});
          _showShopFeedback('Cosmetic purchased. Select it again to equip.');
        } else {
          _showShopFeedback(
            'Purchase could not be completed. Check your Gems and try again.',
            isError: true,
          );
        }
      } catch (error) {
        debugPrint('Failed to purchase core skin: $error');
        _showShopFeedback(
          'Could not finish saving cosmetic ownership. Retry; recorded purchases will not be charged again.',
          isError: true,
        );
      } finally {
        _purchaseInProgress = false;
        _purchasingItemId = null;
        if (mounted) setState(() {});
      }
      return;
    }
    try {
      final selected = await _appearanceStore.selectCore(
        id,
        ownedItemIds: _cosmeticsOwnershipStore.ownedItemIds,
      );
      if (!mounted) return;
      if (selected) {
        setState(() {});
        _showShopFeedback('Cosmetic equipped.');
      } else {
        _showShopFeedback(
          'Could not equip this cosmetic. Please try again.',
          isError: true,
        );
      }
    } catch (error) {
      debugPrint('Failed to save selected core skin: $error');
      _showShopFeedback(
        'Could not equip this cosmetic. Please try again.',
        isError: true,
      );
    }
  }

  Future<void> _selectTrailSkin(TrailSkinId id) async {
    if (_debugCosmeticTestingEnabled) {
      setState(() => _debugTrailSkin = id);
      return;
    }
    final skin = trailSkins.firstWhere((item) => item.id == id);
    if (id != TrailSkinId.classic &&
        !_cosmeticsOwnershipStore.owns(skin.itemId)) {
      if (_purchaseInProgress) return;
      _clearShopFeedback();
      _purchaseInProgress = true;
      _purchasingItemId = skin.itemId;
      if (mounted) setState(() {});
      try {
        final purchased = await _purchaseCosmetic(
          itemId: skin.itemId,
          price: skin.price,
        );
        if (!mounted) return;
        if (purchased) {
          setState(() {});
          _showShopFeedback('Cosmetic purchased. Select it again to equip.');
        } else {
          _showShopFeedback(
            'Purchase could not be completed. Check your Gems and try again.',
            isError: true,
          );
        }
      } catch (error) {
        debugPrint('Failed to purchase trail skin: $error');
        _showShopFeedback(
          'Could not finish saving cosmetic ownership. Retry; recorded purchases will not be charged again.',
          isError: true,
        );
      } finally {
        _purchaseInProgress = false;
        _purchasingItemId = null;
        if (mounted) setState(() {});
      }
      return;
    }
    try {
      final selected = await _appearanceStore.selectTrail(
        id,
        ownedItemIds: _cosmeticsOwnershipStore.ownedItemIds,
      );
      if (!mounted) return;
      if (selected) {
        setState(() {});
        _showShopFeedback('Cosmetic equipped.');
      } else {
        _showShopFeedback(
          'Could not equip this cosmetic. Please try again.',
          isError: true,
        );
      }
    } catch (error) {
      debugPrint('Failed to save selected trail skin: $error');
      _showShopFeedback(
        'Could not equip this cosmetic. Please try again.',
        isError: true,
      );
    }
  }

  void _tapGame(Offset globalPosition) {
    if (_state == RunState.playing) {
      final canvas =
          _orbitCanvasKey.currentContext!.findRenderObject()! as RenderBox;
      final selectedLane = laneAfterOrbitTouch(
        _lane,
        OrbitGeometry.forSizeAndCount(canvas.size, orbitCount: _orbitCount),
        canvas.globalToLocal(globalPosition),
      );
      if (selectedLane == _lane) return;
      setState(() => _lane = selectedLane);
      _audio.playEffect(GameSoundEffect.orbitSwitch);
    }
  }

  AudioRunState _audioStateFor(RunState state) => switch (state) {
    // The ready overlay is the app's actual start/menu screen.
    RunState.ready ||
    RunState.achievements ||
    RunState.skins ||
    RunState.statistics ||
    RunState.dailyChallenges => AudioRunState.menu,
    RunState.playing => AudioRunState.playing,
    RunState.paused => AudioRunState.paused,
    RunState.over => AudioRunState.over,
  };

  void _toggleMusic() {
    unawaited(_audio.setMusicEnabled(!_audio.musicEnabled));
  }

  void _toggleEffects() {
    unawaited(_audio.setEffectsEnabled(!_audio.effectsEnabled));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _orbitUnlockTimer?.cancel();
    final gemPurchaseService = _gemPurchaseService;
    if (gemPurchaseService != null) unawaited(gemPurchaseService.dispose());
    _ticker.dispose();
    _audio.removeListener(_audioSettingsChanged);
    unawaited(_audio.shutdown());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compactWidth = constraints.maxWidth < 400;
          final compactHud =
              constraints.maxWidth < 360 || constraints.maxHeight < 600;
          final highlightedOrbitLane = _orbitUnlockMessage == null
              ? null
              : _orbitCount - 1;
          final side = math.min(
            constraints.maxWidth,
            constraints.maxHeight * 0.87,
          );
          final headerLeading = <Widget>[
            Container(
              key: const ValueKey('gem-balance-display'),
              padding: EdgeInsets.symmetric(
                horizontal: compactWidth ? 2 : 8,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: const Color(0xff1b2233),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0x66ffd66e)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.diamond_rounded,
                    color: Color(0xffffd66e),
                    size: 17,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '${_wallet.balance} G',
                    key: const ValueKey('main-menu-gem-balance'),
                    style: const TextStyle(
                      color: Color(0xffffd66e),
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
            if (_state == RunState.ready) ...[
              SizedBox(width: compactWidth ? 0 : 7),
              _getGemsButton(compactWidth: compactWidth),
            ],
            SizedBox(width: compactWidth ? 0 : 9),
            if (!compactWidth)
              Text(
                'ORBIT DASH',
                style: TextStyle(
                  letterSpacing: constraints.maxWidth < 760 ? 1 : 3,
                  fontWeight: FontWeight.w800,
                  fontSize: constraints.maxWidth < 760 ? 11 : 14,
                ),
              ),
          ];
          final headerTrailing = <Widget>[
            if (_state == RunState.ready)
              IconButton(
                onPressed: _openAchievements,
                tooltip: 'Achievements',
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.emoji_events_rounded,
                  color: Color(0xffffd66e),
                ),
              ),
            if (_state == RunState.ready)
              IconButton(
                onPressed: _openDailyChallenges,
                tooltip: 'Daily challenges',
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.calendar_today_rounded,
                  color: Color(0xff65eaff),
                ),
              ),
            if (_state == RunState.ready) ...[
              IconButton(
                onPressed: _openSkins,
                tooltip: 'Cosmetic shop',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.palette_rounded,
                  color: _skinColor(_activeShipSkin),
                ),
              ),
              IconButton(
                onPressed: _openStatistics,
                tooltip: 'Player statistics',
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.query_stats_rounded,
                  color: Color(0xff65eaff),
                ),
              ),
            ],
            if (_state != RunState.playing && constraints.maxWidth >= 400) ...[
              IconButton(
                onPressed: _toggleMusic,
                tooltip: _audio.musicEnabled ? 'Music on' : 'Music off',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  _audio.musicEnabled
                      ? Icons.music_note_rounded
                      : Icons.music_off_rounded,
                  color: _audio.musicEnabled
                      ? const Color(0xff65eaff)
                      : Colors.white38,
                ),
              ),
              IconButton(
                onPressed: _toggleEffects,
                tooltip: _audio.effectsEnabled
                    ? 'Sound effects on'
                    : 'Sound effects off',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  _audio.effectsEnabled
                      ? Icons.volume_up_rounded
                      : Icons.volume_off_rounded,
                  color: _audio.effectsEnabled
                      ? const Color(0xff65eaff)
                      : Colors.white38,
                ),
              ),
            ],
            if (_state == RunState.playing) ...[
              _scorePill('BEST', '$_best'),
              const SizedBox(width: 10),
              IconButton(
                onPressed: _pause,
                tooltip: 'Pause',
                icon: const Icon(Icons.pause_rounded, color: Colors.white70),
              ),
            ],
          ];
          return Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  compactWidth ? 12 : 18,
                  14,
                  compactWidth ? 12 : 18,
                  compactWidth ? 2 : 4,
                ),
                child: constraints.maxWidth < 300
                    ? Wrap(
                        spacing: 2,
                        runSpacing: 2,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [...headerLeading, ...headerTrailing],
                      )
                    : Row(
                        children: [
                          ...headerLeading,
                          const Spacer(),
                          ...headerTrailing,
                        ],
                      ),
              ),
              Expanded(
                child: GestureDetector(
                  key: const ValueKey('game-area'),
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) => _tapGame(details.globalPosition),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        key: _orbitCanvasKey,
                        width: side,
                        height: side,
                        child: KeyedSubtree(
                          key: ValueKey('orbit-lane-$_lane'),
                          child: KeyedSubtree(
                            key: ValueKey(
                              'orbit-style-${_activeOrbitSkin.name}-${_activeCoreSkin.name}',
                            ),
                            child: KeyedSubtree(
                              key: ValueKey(
                                'cosmetic-selection-${_activeShipSkin.name}-${_activeOrbitSkin.name}-${_activeCoreSkin.name}-${_activeTrailSkin.name}',
                              ),
                              child: KeyedSubtree(
                                key: ValueKey(
                                  'orbit-painter-highlight-${highlightedOrbitLane ?? 'none'}',
                                ),
                                child: CustomPaint(
                                  key: _shield.isActive
                                      ? const ValueKey('shield-aura-visible')
                                      : null,
                                  size: Size.square(side),
                                  painter: _OrbitPainter(
                                    angle: _angle,
                                    lane: _lane,
                                    orbitCount: _orbitCount,
                                    highlightedOrbitLane: highlightedOrbitLane,
                                    hazards: List.of(_hazards),
                                    gemAngle: _gemAngle,
                                    gemLane: _gemLane,
                                    shieldAngle: _shieldPickup?.angle,
                                    shieldLane: _shieldPickup?.lane,
                                    shieldActive: _shield.isActive,
                                    playerSkin: _activeShipSkin,
                                    trailSkin: _activeTrailSkin,
                                    orbitSkin: _activeOrbitSkin,
                                    coreSkin: _activeCoreSkin,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_state == RunState.playing)
                        Positioned(
                          top: 2,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  key: const ValueKey(
                                    'survival-status-container',
                                  ),
                                  height: 18,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  decoration: _orbitUnlockMessage == null
                                      ? null
                                      : BoxDecoration(
                                          color: Color(0x9910192d),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color: Color(0x5587eaff),
                                          ),
                                        ),
                                  child: Center(
                                    child: Text(
                                      _orbitUnlockMessage ??
                                          'SURVIVAL | ORBITS $_orbitCount | $_score GEMS',
                                      key: const ValueKey('survival-status'),
                                      maxLines: 1,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Color(0xffe9f8ff),
                                        letterSpacing: 0.7,
                                        fontSize: compactHud ? 10 : 11,
                                        fontWeight: FontWeight.w800,
                                        shadows: [
                                          Shadow(
                                            color: Color(0xaa000000),
                                            blurRadius: 4,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                if (_debugCosmeticTestingEnabled)
                                  const Text(
                                    'DEBUG COSMETIC TEST MODE',
                                    key: ValueKey(
                                      'debug-cosmetic-game-indicator',
                                    ),
                                    style: TextStyle(
                                      color: Color(0xff65eaff),
                                      fontSize: 8,
                                      letterSpacing: .7,
                                      fontWeight: FontWeight.w800,
                                      shadows: [
                                        Shadow(
                                          color: Color(0xaa000000),
                                          blurRadius: 4,
                                        ),
                                      ],
                                    ),
                                  ),
                                const SizedBox(height: 1),
                                Text(
                                  '$_score',
                                  key: const ValueKey('score'),
                                  style: TextStyle(
                                    fontSize: compactHud ? 42 : 48,
                                    fontWeight: FontWeight.w300,
                                    color: Colors.white,
                                    height: 1.12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (_state != RunState.playing) _overlay(),
                    ],
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.touch_app_rounded,
                      color: Color(0xff7d8ba5),
                      size: 17,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'TAP AN ORBIT TO MOVE',
                      style: TextStyle(
                        color: Color(0xff7d8ba5),
                        letterSpacing: 2,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _scorePill(String label, String value) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: const Color(0xff141b2e),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Colors.white10),
    ),
    child: Row(
      children: [
        Text(
          '$label  ',
          style: const TextStyle(
            color: Color(0xff71809d),
            fontSize: 9,
            letterSpacing: 1.4,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
      ],
    ),
  );

  Widget _overlay() {
    final ready = _state == RunState.ready;
    final paused = _state == RunState.paused;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 520;
        final horizontalPadding = constraints.maxWidth < 330 ? 20.0 : 24.0;
        final cardWidth = math.min(340.0, constraints.maxWidth - 28);
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: cardWidth,
              maxHeight: constraints.maxHeight - 24,
            ),
            child: SingleChildScrollView(
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(
                  horizontal: horizontalPadding,
                  vertical: compact ? 20 : 26,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xed0d1427),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: const Color(0x554fe7ff),
                    width: 1.2,
                  ),
                  boxShadow: const [
                    BoxShadow(color: Color(0x2600cfff), blurRadius: 24),
                  ],
                ),
                child: _overlayContent(
                  ready: ready,
                  paused: paused,
                  compact: compact,
                  showAudioControls: constraints.maxWidth < 400,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _overlayContent({
    required bool ready,
    required bool paused,
    required bool compact,
    required bool showAudioControls,
  }) {
    if (_state == RunState.achievements) {
      return _achievementContent(
        compact: compact,
        showAudioControls: showAudioControls,
      );
    }
    if (_state == RunState.skins) {
      return _skinsContent(
        compact: compact,
        showAudioControls: showAudioControls,
      );
    }
    if (_state == RunState.statistics) {
      return _statisticsContent(
        compact: compact,
        showAudioControls: showAudioControls,
      );
    }
    if (_state == RunState.dailyChallenges) {
      return _dailyChallengesContent(
        compact: compact,
        showAudioControls: showAudioControls,
      );
    }

    final lost = _state == RunState.over;
    final spacing = compact ? 10.0 : 14.0;
    final title = ready
        ? 'READY, PILOT?'
        : paused
        ? 'PAUSED'
        : lost
        ? 'RUN OVER'
        : 'RUN OVER';
    final subtitle = ready
        ? 'Dodge the red. Chase the glow.'
        : paused
        ? 'Your orbit is on hold.'
        : lost
        ? 'You collected $_score gems and reached $_highestOrbitCount orbits.'
        : 'Survive, collect gems, and unlock more orbits.';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          ready
              ? Icons.auto_awesome_rounded
              : paused
              ? Icons.pause_circle_outline_rounded
              : lost
              ? Icons.sports_score_rounded
              : Icons.sports_score_rounded,
          color: lost
              ? const Color(0xffff7180)
              : paused
              ? const Color(0xff65eaff)
              : ready
              ? const Color(0xff52e5ff)
              : const Color(0xffff7180),
          size: compact ? 30 : 36,
        ),
        SizedBox(height: compact ? 8 : 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: compact ? 16 : 18,
            letterSpacing: 2.2,
            fontWeight: FontWeight.w800,
          ),
        ),
        SizedBox(height: compact ? 5 : 8),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xffaebbd2),
            fontSize: 12,
            height: 1.45,
          ),
        ),
        if (ready) ...[
          SizedBox(height: spacing),
          Text(
            'SURVIVAL | STARTING ORBITS: 2',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xffd2deef),
              fontSize: 10,
              letterSpacing: 1,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'ORBIT UNLOCKS AT 10, 25, AND 45 GEMS',
            style: const TextStyle(
              color: Color(0xff8c9bb5),
              fontSize: 10,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: compact ? 6 : 8),
          _resultCard(label: 'BEST SURVIVAL', value: '$_best'),
        ],
        if (paused) ...[
          SizedBox(height: spacing),
          _resultCard(label: 'CURRENT SCORE', value: '$_score'),
          const SizedBox(height: 6),
          Text(
            'SURVIVAL | $_orbitCount ORBITS',
            style: const TextStyle(color: Color(0xff8c9bb5), fontSize: 10),
          ),
        ],
        if (lost) ...[
          SizedBox(height: compact ? 8 : 12),
          Text(
            'GEMS COLLECTED',
            style: const TextStyle(
              color: Color(0xff8c9bb5),
              fontSize: 10,
              letterSpacing: 2,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            '$_score',
            style: TextStyle(
              color: const Color(0xff61e9ff),
              fontSize: compact ? 50 : 58,
              height: 1.08,
              fontWeight: FontWeight.w300,
            ),
          ),
          Text(
            'HIGHEST ORBIT: $_highestOrbitCount',
            style: const TextStyle(color: Color(0xff65eaff), fontSize: 10),
          ),
          if (_newRecord)
            const Text(
              'NEW SURVIVAL RECORD!',
              style: TextStyle(
                color: Color(0xffffd66e),
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
          SizedBox(height: compact ? 6 : 10),
          _resultCard(label: 'BEST SURVIVAL', value: '$_best'),
        ],
        if (showAudioControls && !lost) ...[
          SizedBox(height: compact ? 8 : 12),
          _audioSettingsRow(),
        ],
        SizedBox(height: compact ? 12 : 18),
        _primaryButton(
          label: ready
              ? 'START RUN'
              : paused
              ? 'RESUME'
              : lost
              ? 'RETRY RUN'
              : 'PLAY AGAIN',
          onPressed: ready
              ? _start
              : paused
              ? _resume
              : _start,
        ),
        if (ready || paused || lost) ...[
          const SizedBox(height: 8),
          _secondaryButton(
            label: ready
                ? 'ACHIEVEMENTS'
                : paused
                ? 'RESTART RUN'
                : 'MAIN MENU',
            icon: ready
                ? Icons.emoji_events_rounded
                : paused
                ? Icons.replay_rounded
                : Icons.home_rounded,
            onPressed: ready
                ? _openAchievements
                : paused
                ? _start
                : _returnToMenu,
          ),
        ],
        if (paused) ...[
          const SizedBox(height: 8),
          _secondaryButton(
            label: 'MAIN MENU',
            icon: Icons.home_rounded,
            onPressed: _returnToMenu,
          ),
        ],
      ],
    );
  }

  Widget _achievementContent({
    required bool compact,
    required bool showAudioControls,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        Icons.emoji_events_rounded,
        color: const Color(0xffffd66e),
        size: compact ? 30 : 36,
      ),
      SizedBox(height: compact ? 7 : 10),
      Text(
        'ACHIEVEMENTS',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white,
          fontSize: compact ? 16 : 18,
          letterSpacing: 2,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 5),
      if (_achievementsLoaded) ...[
        Text(
          'Total gems: ${_achievementStore.totalGems}',
          style: const TextStyle(color: Color(0xffaebbd2), fontSize: 12),
        ),
        SizedBox(height: compact ? 9 : 13),
        for (final achievement in achievementDefinitions)
          _achievementRow(achievement),
      ] else if (_achievementsLoadFailed) ...[
        const SizedBox(height: 7),
        const Text(
          'Could not load saved achievements. Your saved progress is unchanged.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xffffb4a9), fontSize: 12),
        ),
        SizedBox(height: compact ? 9 : 13),
        _secondaryButton(
          label: 'RETRY',
          icon: Icons.refresh_rounded,
          onPressed: () => unawaited(_loadAchievements()),
        ),
      ] else
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text(
            'Loading saved progress...',
            style: TextStyle(color: Color(0xffaebbd2), fontSize: 12),
          ),
        ),
      if (showAudioControls) ...[
        SizedBox(height: compact ? 5 : 8),
        _audioSettingsRow(),
      ],
      SizedBox(height: compact ? 8 : 12),
      _secondaryButton(
        label: 'MAIN MENU',
        icon: Icons.home_rounded,
        onPressed: _returnToMenu,
      ),
    ],
  );

  Widget _achievementRow(AchievementDefinition achievement) {
    final unlocked = _achievementStore.isUnlocked(achievement.id);
    final progress = switch (achievement.id) {
      AchievementId.firstSteps || AchievementId.gemCollector =>
        '${math.min(_achievementStore.totalGems, achievement.gemGoal!)}/${achievement.gemGoal} gems',
      AchievementId.savedByShield =>
        unlocked ? 'Shield absorbed a collision' : 'No collision absorbed yet',
      AchievementId.orbitExplorer || AchievementId.survivalOrbit3 =>
        '${math.min(_highestOrbitCount, 3)}/3 orbits reached this run',
      AchievementId.orbitalMaster || AchievementId.survivalOrbit5 =>
        unlocked ? 'Five orbits reached' : 'Reach five orbits in one run',
      AchievementId.survivalOrbit4 =>
        '${math.min(_highestOrbitCount, 4)}/4 orbits reached this run',
      AchievementId.survivalRun10 ||
      AchievementId.survivalRun25 => 'Run goal: ${achievement.gemGoal} gems',
    };
    return Container(
      key: ValueKey('achievement-${achievement.id.name}'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xff151e33),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: unlocked ? const Color(0x6670e9ff) : const Color(0x337d8ba5),
        ),
      ),
      child: Row(
        children: [
          Icon(
            unlocked ? Icons.workspace_premium_rounded : Icons.lock_outline,
            color: unlocked ? const Color(0xffffd66e) : Colors.white38,
            size: 22,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  achievement.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  achievement.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xff9baac3),
                    fontSize: 9,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  progress,
                  style: const TextStyle(
                    color: Color(0xff65eaff),
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 7),
          Text(
            unlocked ? 'OPEN' : 'LOCKED',
            key: ValueKey('achievement-status-${achievement.id.name}'),
            style: TextStyle(
              color: unlocked ? const Color(0xffffd66e) : Colors.white38,
              fontSize: 8,
              letterSpacing: .7,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _skinsContent({
    required bool compact,
    required bool showAudioControls,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.palette_rounded, color: _skinColor(_activeShipSkin), size: 32),
      SizedBox(height: compact ? 7 : 10),
      Text(
        'COSMETIC SHOP',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white,
          fontSize: compact ? 16 : 18,
          letterSpacing: 2,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 5),
      const Text(
        'Choose a look. Every skin plays the same.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Color(0xffaebbd2), fontSize: 11),
      ),
      const SizedBox(height: 7),
      Text(
        'GEMS  ${_wallet.balance}',
        key: const ValueKey('wallet-balance'),
        style: const TextStyle(
          color: Color(0xffffd66e),
          fontSize: 13,
          fontWeight: FontWeight.w900,
        ),
      ),
      const SizedBox(height: 4),
      TextButton.icon(
        key: const ValueKey('cosmetic-get-gems-button'),
        onPressed: _purchaseInProgress ? null : _openGemShop,
        icon: const Icon(Icons.diamond_rounded, size: 15),
        label: const Text('GET MORE GEMS'),
        style: TextButton.styleFrom(
          foregroundColor: const Color(0xffffd66e),
          visualDensity: VisualDensity.compact,
          textStyle: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w900,
            letterSpacing: .7,
          ),
        ),
      ),
      if (_shopFeedbackMessage != null) ...[
        const SizedBox(height: 6),
        Container(
          key: const ValueKey('shop-feedback'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: _shopFeedbackIsError
                ? const Color(0x337f2938)
                : const Color(0x33173c3a),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _shopFeedbackIsError
                  ? const Color(0xffd66b7a)
                  : const Color(0xff4caa91),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _shopFeedbackIsError
                    ? Icons.error_outline_rounded
                    : Icons.check_circle_outline_rounded,
                size: 16,
                color: _shopFeedbackIsError
                    ? const Color(0xffff9aa8)
                    : const Color(0xff78d9b8),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _shopFeedbackMessage!,
                  key: const ValueKey('shop-feedback-message'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _shopFeedbackIsError
                        ? const Color(0xffffb5bf)
                        : const Color(0xffa5f0d4),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      if (kDebugMode) ...[
        const SizedBox(height: 7),
        OutlinedButton.icon(
          key: const ValueKey('debug-cosmetic-test-toggle'),
          onPressed: () => setState(() {
            _debugCosmeticTestingRequested = !_debugCosmeticTestingEnabled;
            _debugShipSkin = null;
            _debugOrbitSkin = null;
            _debugCoreSkin = null;
            _debugTrailSkin = null;
          }),
          icon: Icon(
            _debugCosmeticTestingEnabled
                ? Icons.science_rounded
                : Icons.science_outlined,
            size: 15,
          ),
          label: Text(
            _debugCosmeticTestingEnabled
                ? 'DISABLE COSMETIC TEST MODE'
                : 'ENABLE ALL COSMETIC TESTING',
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xff65eaff),
            visualDensity: VisualDensity.compact,
            textStyle: const TextStyle(fontSize: 9, letterSpacing: .7),
          ),
        ),
        if (_debugCosmeticTestingEnabled)
          const Text(
            'TEMPORARY DEBUG COSMETIC TESTING ACTIVE',
            key: ValueKey('debug-cosmetic-test-active'),
            style: TextStyle(
              color: Color(0xff65eaff),
              fontSize: 8,
              letterSpacing: .6,
              fontWeight: FontWeight.w800,
            ),
          ),
      ],
      SizedBox(height: compact ? 9 : 12),
      if (!_featureStoresLoaded)
        _progressStoreMessage()
      else ...[
        _cosmeticCategoryTabs(),
        _cosmeticSectionTitle(_selectedShopCategory.sectionTitle),
        if (_selectedShopCategory == CosmeticShopCategory.ship)
          for (final skin in _skinsByRarity(
            shipSkins,
            (skin) => skin.rarity,
            (skin) => skin.price,
          ))
            _cosmeticItemWithPreview(
              key: 'ship-${skin.id.name}',
              name: skin.name,
              option: _skinOption(skin),
              onPreview: () => _showCosmeticPreview(
                name: skin.name,
                category: CosmeticShopCategory.ship,
                rarity: skin.rarity,
                playerSkin: skin.id,
                trailSkin: _activeTrailSkin,
                orbitSkin: _activeOrbitSkin,
                coreSkin: _activeCoreSkin,
              ),
            )
        else if (_selectedShopCategory == CosmeticShopCategory.orbit)
          for (final skin in _skinsByRarity(
            orbitSkins,
            (skin) => skin.rarity,
            (skin) => skin.price,
          ))
            _cosmeticItemWithPreview(
              key: 'orbit-${skin.id.name}',
              name: skin.name,
              option: _appearanceOption(
                key: 'orbit-option-${skin.id.name}',
                name: skin.name,
                description: skin.description,
                rarity: skin.rarity,
                price: skin.price,
                itemId: skin.itemId,
                owned:
                    _debugCosmeticTestingEnabled ||
                    skin.id == OrbitSkinId.defaultOrbit ||
                    _cosmeticsOwnershipStore.owns(skin.itemId),
                selected: _activeOrbitSkin == skin.id,
                accent: _orbitColor(skin.id),
                temporaryTesting: _debugCosmeticTestingEnabled,
                onSelect: () => _selectOrbitSkin(skin.id),
              ),
              onPreview: () => _showCosmeticPreview(
                name: skin.name,
                category: CosmeticShopCategory.orbit,
                rarity: skin.rarity,
                playerSkin: _activeShipSkin,
                trailSkin: _activeTrailSkin,
                orbitSkin: skin.id,
                coreSkin: _activeCoreSkin,
              ),
            )
        else if (_selectedShopCategory == CosmeticShopCategory.core)
          for (final skin in _skinsByRarity(
            coreSkins,
            (skin) => skin.rarity,
            (skin) => skin.price,
          ))
            _cosmeticItemWithPreview(
              key: 'core-${skin.id.name}',
              name: skin.name,
              option: _appearanceOption(
                key: 'core-option-${skin.id.name}',
                name: skin.name,
                description: skin.description,
                rarity: skin.rarity,
                price: skin.price,
                itemId: skin.itemId,
                owned:
                    _debugCosmeticTestingEnabled ||
                    skin.id == CoreSkinId.defaultCore ||
                    _cosmeticsOwnershipStore.owns(skin.itemId),
                selected: _activeCoreSkin == skin.id,
                accent: _coreColor(skin.id),
                temporaryTesting: _debugCosmeticTestingEnabled,
                onSelect: () => _selectCoreSkin(skin.id),
              ),
              onPreview: () => _showCosmeticPreview(
                name: skin.name,
                category: CosmeticShopCategory.core,
                rarity: skin.rarity,
                playerSkin: _activeShipSkin,
                trailSkin: _activeTrailSkin,
                orbitSkin: _activeOrbitSkin,
                coreSkin: skin.id,
              ),
            )
        else if (_selectedShopCategory == CosmeticShopCategory.trail)
          for (final skin in _skinsByRarity(
            trailSkins,
            (skin) => skin.rarity,
            (skin) => skin.price,
          ))
            _cosmeticItemWithPreview(
              key: 'trail-${skin.id.name}',
              name: skin.name,
              option: _appearanceOption(
                key: 'trail-option-${skin.id.name}',
                name: skin.name,
                description: skin.description,
                rarity: skin.rarity,
                price: skin.price,
                itemId: skin.itemId,
                owned:
                    _debugCosmeticTestingEnabled ||
                    skin.id == TrailSkinId.classic ||
                    _cosmeticsOwnershipStore.owns(skin.itemId),
                selected: _activeTrailSkin == skin.id,
                accent: _trailColor(skin.id),
                temporaryTesting: _debugCosmeticTestingEnabled,
                onSelect: () => _selectTrailSkin(skin.id),
              ),
              onPreview: () => _showCosmeticPreview(
                name: skin.name,
                category: CosmeticShopCategory.trail,
                rarity: skin.rarity,
                playerSkin: _activeShipSkin,
                trailSkin: skin.id,
                orbitSkin: _activeOrbitSkin,
                coreSkin: _activeCoreSkin,
              ),
            ),
      ],
      if (showAudioControls) ...[
        SizedBox(height: compact ? 5 : 8),
        _audioSettingsRow(),
      ],
      SizedBox(height: compact ? 8 : 12),
      _secondaryButton(
        label: 'MAIN MENU',
        icon: Icons.home_rounded,
        onPressed: _returnToMenu,
      ),
    ],
  );

  Widget _cosmeticItemWithPreview({
    required String key,
    required String name,
    required Widget option,
    required VoidCallback onPreview,
  }) => Row(
    children: [
      Expanded(child: option),
      IconButton(
        key: ValueKey('preview-$key'),
        tooltip: 'Preview $name',
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 36, height: 48),
        onPressed: onPreview,
        icon: const Icon(
          Icons.visibility_rounded,
          color: Color(0xff65eaff),
          size: 19,
        ),
      ),
    ],
  );

  void _showCosmeticPreview({
    required String name,
    required CosmeticShopCategory category,
    required CosmeticRarity rarity,
    required ShipSkinId playerSkin,
    required TrailSkinId trailSkin,
    required OrbitSkinId orbitSkin,
    required CoreSkinId coreSkin,
  }) {
    showDialog<void>(
      context: context,
      builder: (context) => _CosmeticPreviewDialog(
        name: name,
        category: category,
        rarity: rarity,
        playerSkin: playerSkin,
        trailSkin: trailSkin,
        orbitSkin: orbitSkin,
        coreSkin: coreSkin,
      ),
    );
  }

  List<T> _skinsByRarity<T>(
    List<T> skins,
    CosmeticRarity Function(T) rarityOf,
    int Function(T) priceOf,
  ) => [...skins]
    ..sort((a, b) {
      final rarityOrder = rarityOf(a).index.compareTo(rarityOf(b).index);
      return rarityOrder != 0 ? rarityOrder : priceOf(a).compareTo(priceOf(b));
    });

  Widget _cosmeticCategoryTabs() => SingleChildScrollView(
    key: const ValueKey('cosmetic-category-tabs-scroll'),
    scrollDirection: Axis.horizontal,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final category in CosmeticShopCategory.values)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: SizedBox(
              width: 72,
              child: InkWell(
                key: ValueKey('cosmetic-tab-${category.name}'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _selectedShopCategory = category),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: _selectedShopCategory == category
                        ? const Color(0x3355e7ff)
                        : const Color(0x221b2233),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _selectedShopCategory == category
                          ? const Color(0x9955e7ff)
                          : const Color(0x337d8ba5),
                    ),
                  ),
                  child: Text(
                    category.label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _selectedShopCategory == category
                          ? const Color(0xff65eaff)
                          : const Color(0xffaebbd2),
                      fontSize: 10,
                      letterSpacing: 1,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
  Widget _cosmeticSectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 5),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        title,
        style: const TextStyle(
          color: Color(0xff65eaff),
          fontSize: 10,
          letterSpacing: 1.5,
          fontWeight: FontWeight.w900,
        ),
      ),
    ),
  );

  Widget _appearanceOption({
    required String key,
    required String name,
    required String description,
    required CosmeticRarity rarity,
    required int price,
    required String itemId,
    required bool owned,
    required bool selected,
    required Color accent,
    bool temporaryTesting = false,
    required Future<void> Function() onSelect,
  }) {
    final canAfford = _wallet.balance >= price;
    final isPurchasing = _purchaseInProgress && _purchasingItemId == itemId;
    final state = isPurchasing
        ? 'PURCHASING...'
        : selected
        ? 'EQUIPPED'
        : temporaryTesting
        ? 'TEST - EQUIP'
        : owned
        ? 'OWNED - EQUIP'
        : canAfford
        ? 'BUY - $price GEMS'
        : 'NEED ${price - _wallet.balance} MORE';
    final statusColor = isPurchasing
        ? const Color(0xffffd66e)
        : selected
        ? accent
        : temporaryTesting
        ? const Color(0xff65eaff)
        : owned
        ? Colors.white70
        : canAfford
        ? const Color(0xffffd66e)
        : Colors.white38;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: SizedBox(
        width: double.infinity,
        height: 58,
        child: OutlinedButton(
          key: ValueKey(key),
          onPressed: !_purchaseInProgress && (owned || canAfford)
              ? () => unawaited(onSelect())
              : null,
          style: OutlinedButton.styleFrom(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white38,
            side: BorderSide(
              color: selected
                  ? accent.withValues(alpha: .7)
                  : const Color(0x337d8ba5),
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Row(
            children: [
              Icon(
                owned ? Icons.auto_awesome_rounded : Icons.lock_outline,
                color: owned ? accent : _cosmeticRarityColor(rarity),
                size: 20,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: rarity.label,
                            style: TextStyle(
                              color: _cosmeticRarityColor(rarity),
                            ),
                          ),
                          const TextSpan(text: ' | '),
                          TextSpan(
                            text: '$price GEMS',
                            style: const TextStyle(color: Colors.white),
                          ),
                          TextSpan(text: ' | $description'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xff9baac3),
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ),
              if (state.startsWith('BUY - '))
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'BUY - ',
                        style: TextStyle(color: statusColor),
                      ),
                      TextSpan(
                        text: '$price GEMS',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 8,
                    letterSpacing: .5,
                    fontWeight: FontWeight.w800,
                  ),
                )
              else
                Text(
                  state,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 8,
                    letterSpacing: .5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _skinOption(ShipSkin skin) {
    final owned =
        _debugCosmeticTestingEnabled ||
        skin.id == ShipSkinId.defaultSkin ||
        _cosmeticsOwnershipStore.owns(skin.itemId);
    final selected = _activeShipSkin == skin.id;
    final canAfford = _wallet.balance >= skin.price;
    final isPurchasing =
        _purchaseInProgress && _purchasingItemId == skin.itemId;
    final state = isPurchasing
        ? 'PURCHASING...'
        : selected
        ? 'EQUIPPED'
        : _debugCosmeticTestingEnabled
        ? 'TEST - EQUIP'
        : owned
        ? 'OWNED - EQUIP'
        : canAfford
        ? 'BUY - ${skin.price} GEMS'
        : 'NEED ${skin.price - _wallet.balance} MORE';
    final statusColor = isPurchasing
        ? const Color(0xffffd66e)
        : selected
        ? _skinColor(skin.id)
        : owned
        ? Colors.white70
        : canAfford
        ? const Color(0xffffd66e)
        : Colors.white38;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: SizedBox(
        width: double.infinity,
        height: 58,
        child: OutlinedButton(
          key: ValueKey('skin-option-${skin.id.name}'),
          onPressed: !_purchaseInProgress && (owned || canAfford)
              ? () => unawaited(_selectSkin(skin.id))
              : null,
          style: OutlinedButton.styleFrom(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white38,
            side: BorderSide(
              color: selected
                  ? _skinColor(skin.id).withValues(alpha: .7)
                  : const Color(0x337d8ba5),
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Row(
            children: [
              Icon(
                owned ? _skinIcon(skin.id) : Icons.lock_outline,
                color: owned
                    ? _skinColor(skin.id)
                    : _cosmeticRarityColor(skin.rarity),
                size: 20,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      skin.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: skin.rarity.label,
                            style: TextStyle(
                              color: _cosmeticRarityColor(skin.rarity),
                            ),
                          ),
                          TextSpan(text: ' | ${skin.description}'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xff9baac3),
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ),
              if (state.startsWith('BUY - '))
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'BUY - ',
                        style: TextStyle(color: statusColor),
                      ),
                      TextSpan(
                        text: '${skin.price} GEMS',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 8,
                    letterSpacing: .5,
                    fontWeight: FontWeight.w800,
                  ),
                )
              else
                Text(
                  state,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 8,
                    letterSpacing: .5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statisticsContent({
    required bool compact,
    required bool showAudioControls,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.query_stats_rounded, color: const Color(0xff65eaff), size: 32),
      SizedBox(height: compact ? 7 : 10),
      Text(
        'PLAYER STATISTICS',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white,
          fontSize: compact ? 16 : 18,
          letterSpacing: 2,
          fontWeight: FontWeight.w800,
        ),
      ),
      SizedBox(height: compact ? 9 : 12),
      if (!_featureStoresLoaded)
        _progressStoreMessage()
      else ...[
        _resultCard(
          label: 'LIFETIME GEMS',
          value: '${_achievementStore.totalGems}',
        ),
        const SizedBox(height: 6),
        _resultCard(label: 'BEST SCORE', value: '$_best'),
        const SizedBox(height: 6),
        _resultCard(
          label: 'BEST SURVIVAL RUN',
          value: '${_statisticsStore.bestRun}',
        ),
        const SizedBox(height: 6),
        _resultCard(
          label: 'MAX ORBITS REACHED',
          value: '${_statisticsStore.maxOrbit}',
        ),
        const SizedBox(height: 6),
        _resultCard(
          label: 'RUNS STARTED',
          value: '${_statisticsStore.runsStarted}',
        ),
        const SizedBox(height: 6),
        _resultCard(
          label: 'HIGHEST ORBIT THIS RUN',
          value: '$_highestOrbitCount',
        ),
        const SizedBox(height: 6),
        _resultCard(
          label: 'SHIELD COLLISIONS ABSORBED',
          value: '${_statisticsStore.shieldAbsorptions}',
        ),
        const SizedBox(height: 6),
        _resultCard(label: 'LOSSES', value: '${_statisticsStore.losses}'),
      ],
      if (showAudioControls) ...[
        SizedBox(height: compact ? 5 : 8),
        _audioSettingsRow(),
      ],
      SizedBox(height: compact ? 8 : 12),
      _secondaryButton(
        label: 'MAIN MENU',
        icon: Icons.home_rounded,
        onPressed: _returnToMenu,
      ),
    ],
  );

  Widget _dailyChallengesContent({
    required bool compact,
    required bool showAudioControls,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        Icons.calendar_today_rounded,
        color: const Color(0xff65eaff),
        size: 32,
      ),
      SizedBox(height: compact ? 7 : 10),
      Text(
        'DAILY CHALLENGES',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white,
          fontSize: compact ? 16 : 18,
          letterSpacing: 2,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        _dailyChallengeStore.dateKey,
        key: const ValueKey('daily-challenge-date'),
        style: const TextStyle(color: Color(0xff8c9bb5), fontSize: 10),
      ),
      const SizedBox(height: 4),
      Text(
        'GEMS  ${_wallet.balance}',
        key: const ValueKey('daily-wallet-balance'),
        style: const TextStyle(
          color: Color(0xffffd66e),
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
      SizedBox(height: compact ? 8 : 11),
      if (!_dailyChallengesLoaded)
        Column(
          children: [
            Text(
              _dailyChallengesLoadFailed
                  ? 'Could not load daily challenges. Saved progress is unchanged.'
                  : 'Loading daily challenges...',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _dailyChallengesLoadFailed
                    ? const Color(0xffffb4a9)
                    : const Color(0xffaebbd2),
                fontSize: 11,
              ),
            ),
            if (_dailyChallengesLoadFailed)
              _secondaryButton(
                label: 'RETRY',
                icon: Icons.refresh_rounded,
                onPressed: () => unawaited(_refreshDailyChallenges()),
              ),
          ],
        )
      else ...[
        for (final challenge in _dailyChallengeStore.challenges)
          _dailyChallengeRow(challenge),
        Text(
          'Bonus gems granted: ${_dailyChallengeStore.bonusGemsGranted}',
          key: const ValueKey('daily-bonus-gems'),
          style: const TextStyle(color: Color(0xff8c9bb5), fontSize: 10),
        ),
      ],
      if (showAudioControls) ...[
        SizedBox(height: compact ? 5 : 8),
        _audioSettingsRow(),
      ],
      SizedBox(height: compact ? 8 : 12),
      _secondaryButton(
        label: 'MAIN MENU',
        icon: Icons.home_rounded,
        onPressed: _returnToMenu,
      ),
    ],
  );

  Widget _dailyChallengeRow(DailyChallenge challenge) {
    final definition = challenge.definition;
    final progressRatio = definition.goal <= 0
        ? 0.0
        : (challenge.progress / definition.goal).clamp(0.0, 1.0).toDouble();
    final displayedProgress = challenge.isComplete ? 1.0 : progressRatio;
    final status = challenge.rewardClaimed
        ? 'CLAIMED'
        : challenge.isComplete
        ? 'COMPLETE'
        : 'IN PROGRESS';
    return Container(
      key: ValueKey('daily-challenge-${definition.id}'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xff151e33),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: challenge.isComplete
              ? const Color(0x6670e9ff)
              : const Color(0x337d8ba5),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  definition.description,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${challenge.progress} / ${definition.goal} - ${definition.gemReward} gems',
                  key: ValueKey('daily-progress-${definition.id}'),
                  style: const TextStyle(
                    color: Color(0xffaebbd2),
                    fontSize: 10,
                  ),
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    key: ValueKey('daily-progress-bar-${definition.id}'),
                    value: displayedProgress,
                    minHeight: 4,
                    backgroundColor: const Color(0xff28334a),
                    color: const Color(0xff65eaff),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  status,
                  key: ValueKey('daily-status-${definition.id}'),
                  style: TextStyle(
                    color: challenge.isComplete
                        ? const Color(0xff65eaff)
                        : Colors.white54,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 36,
            child: OutlinedButton(
              key: ValueKey('daily-claim-${definition.id}'),
              onPressed: challenge.isComplete && !challenge.rewardClaimed
                  ? () => unawaited(_claimDailyChallengeReward(definition.id))
                  : null,
              child: Text(challenge.rewardClaimed ? 'CLAIMED' : 'CLAIM'),
            ),
          ),
        ],
      ),
    );
  }

  IconData _skinIcon(ShipSkinId id) => switch (id) {
    ShipSkinId.defaultSkin => Icons.blur_circular_rounded,
    ShipSkinId.emerald => Icons.diamond_rounded,
    ShipSkinId.nebula => Icons.auto_awesome_rounded,
    ShipSkinId.solar => Icons.wb_sunny_rounded,
    ShipSkinId.supernova => Icons.flare_rounded,
    ShipSkinId.obsidian => Icons.hexagon_rounded,
    ShipSkinId.prism => Icons.diamond_outlined,
    ShipSkinId.inferno => Icons.local_fire_department_rounded,
    ShipSkinId.frostbite => Icons.ac_unit_rounded,
    ShipSkinId.phantom => Icons.nights_stay_rounded,
  };

  Widget _progressStoreMessage() => Column(
    children: [
      Text(
        _featureStoreLoadFailed
            ? 'Could not load saved progress. Existing data was left unchanged.'
            : 'Loading saved progress...',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: _featureStoreLoadFailed
              ? const Color(0xffffb4a9)
              : const Color(0xffaebbd2),
          fontSize: 11,
        ),
      ),
      if (_featureStoreLoadFailed) ...[
        const SizedBox(height: 8),
        _secondaryButton(
          label: 'RETRY',
          icon: Icons.refresh_rounded,
          onPressed: _retryFeatureStores,
        ),
      ],
    ],
  );

  Widget _audioSettingsRow() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      IconButton(
        onPressed: _toggleMusic,
        tooltip: _audio.musicEnabled ? 'Music on' : 'Music off',
        visualDensity: VisualDensity.compact,
        icon: Icon(
          _audio.musicEnabled
              ? Icons.music_note_rounded
              : Icons.music_off_rounded,
          color: _audio.musicEnabled ? const Color(0xff65eaff) : Colors.white38,
        ),
      ),
      IconButton(
        onPressed: _toggleEffects,
        tooltip: _audio.effectsEnabled
            ? 'Sound effects on'
            : 'Sound effects off',
        visualDensity: VisualDensity.compact,
        icon: Icon(
          _audio.effectsEnabled
              ? Icons.volume_up_rounded
              : Icons.volume_off_rounded,
          color: _audio.effectsEnabled
              ? const Color(0xff65eaff)
              : Colors.white38,
        ),
      ),
    ],
  );

  Widget _primaryButton({
    required String label,
    required VoidCallback onPressed,
  }) => SizedBox(
    width: double.infinity,
    height: 56,
    child: FilledButton.icon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xff54e6ff),
        foregroundColor: const Color(0xff06101d),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      icon: const Icon(Icons.play_arrow_rounded, size: 23),
      label: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(
          letterSpacing: 1.3,
          fontWeight: FontWeight.w900,
          fontSize: 12,
        ),
      ),
    ),
  );

  Widget _secondaryButton({
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
  }) => SizedBox(
    width: double.infinity,
    height: 48,
    child: OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xffc3d0e6),
        side: const BorderSide(color: Color(0x557d8ba5)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      ),
      icon: Icon(icon, size: 19),
      label: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(
          letterSpacing: 1.1,
          fontWeight: FontWeight.w800,
          fontSize: 10,
        ),
      ),
    ),
  );
  Widget _resultCard({required String label, required String value}) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xff151e33),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0x334fe7ff)),
        ),
        child: Row(
          children: [
            const Icon(Icons.stars_rounded, color: Color(0xffffd66e), size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: Color(0xff9baac3),
                  fontSize: 10,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );
}
