part of '../main.dart';

class _CosmeticPreviewDialog extends StatelessWidget {
  const _CosmeticPreviewDialog({
    required this.name,
    required this.category,
    required this.rarity,
    required this.playerSkin,
    required this.trailSkin,
    required this.orbitSkin,
    required this.coreSkin,
  });

  final String name;
  final CosmeticShopCategory category;
  final CosmeticRarity rarity;
  final ShipSkinId playerSkin;
  final TrailSkinId trailSkin;
  final OrbitSkinId orbitSkin;
  final CoreSkinId coreSkin;

  String get _sceneLabel =>
      'Preview scene: ship=${playerSkin.name}; orbit=${orbitSkin.name}; core=${coreSkin.name}; trail=${trailSkin.name}';

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: const Color(0xed0d1427),
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(24),
      side: const BorderSide(color: Color(0x9955e7ff)),
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: SizedBox(
        width: double.infinity,
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final sceneSize = math.min(220.0, constraints.maxWidth);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        key: const ValueKey('cosmetic-preview-close'),
                        tooltip: 'Close preview',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ),
                    Text(
                      name,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: '${category.label} | '),
                          TextSpan(
                            text: rarity.label,
                            style: TextStyle(
                              color: _cosmeticRarityColor(rarity),
                            ),
                          ),
                        ],
                      ),
                      key: const ValueKey('cosmetic-preview-category-rarity'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xffffd66e),
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      label: _sceneLabel,
                      child: RepaintBoundary(
                        key: const ValueKey('cosmetic-preview-scene'),
                        child: CustomPaint(
                          size: Size.square(sceneSize),
                          painter: _OrbitPainter(
                            angle: -math.pi / 2,
                            lane: 0,
                            orbitCount: 2,
                            hazards: const [],
                            gemAngle: math.pi / 3,
                            gemLane: 1,
                            shieldAngle: null,
                            shieldLane: null,
                            shieldActive: false,
                            playerSkin: playerSkin,
                            trailSkin: trailSkin,
                            orbitSkin: orbitSkin,
                            coreSkin: coreSkin,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Preview only. This does not purchase or equip the cosmetic.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xffaebbd2),
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back_rounded, size: 16),
                      label: const Text('BACK TO SHOP'),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xff65eaff),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}

class _FeatureWriteFailure {
  const _FeatureWriteFailure(this.error, this.stackTrace);

  final Object error;
  final StackTrace stackTrace;
}

class _OrbitColors {
  const _OrbitColors(
    this.glow,
    this.stroke,
    this.marker,
    this.highlight,
    this.pattern,
  );
  final Color glow;
  final Color stroke;
  final Color marker;
  final Color highlight;
  final OrbitPattern pattern;
}

class _CoreColors {
  const _CoreColors({
    required this.glow,
    required this.gradient,
    required this.band,
    required this.crater,
    required this.craterRim,
    required this.highlight,
    required this.outline,
    required this.detail,
  });
  final Color glow;
  final List<Color> gradient;
  final Color band;
  final Color crater;
  final Color craterRim;
  final Color highlight;
  final Color outline;
  final CoreDetail detail;
}

final Map<OrbitSkinId, _OrbitColors> _orbitPalettes = {
  for (final entry in orbitVisualStyles.entries)
    entry.key: _OrbitColors(
      Color(entry.value.glow),
      Color(entry.value.stroke),
      Color(entry.value.marker),
      Color(entry.value.highlight),
      entry.value.pattern,
    ),
};

_OrbitColors _orbitPalette(OrbitSkinId skin) => _orbitPalettes[skin]!;

final Map<CoreSkinId, _CoreColors> _corePalettes = {
  for (final entry in coreVisualStyles.entries)
    entry.key: _CoreColors(
      glow: Color(entry.value.glow),
      gradient: entry.value.gradient.map(Color.new).toList(growable: false),
      band: Color(entry.value.band),
      crater: Color(entry.value.crater),
      craterRim: Color(entry.value.craterRim),
      highlight: Color(entry.value.highlight),
      outline: Color(entry.value.outline),
      detail: entry.value.detail,
    ),
};

_CoreColors _corePalette(CoreSkinId skin) => _corePalettes[skin]!;

Color _orbitColor(OrbitSkinId skin) => _orbitPalette(skin).glow;

Color _coreColor(CoreSkinId skin) => _corePalette(skin).outline;

extension on CosmeticShopCategory {
  String get label => switch (this) {
    CosmeticShopCategory.ship => 'SHIP',
    CosmeticShopCategory.orbit => 'ORBIT',
    CosmeticShopCategory.core => 'CORE',
    CosmeticShopCategory.trail => 'TRAIL',
  };

  String get sectionTitle => switch (this) {
    CosmeticShopCategory.ship => 'SHIP SKINS',
    CosmeticShopCategory.orbit => 'ORBIT SKINS',
    CosmeticShopCategory.core => 'CORE SKINS',
    CosmeticShopCategory.trail => 'TRAIL SKINS',
  };
}

Color _trailColor(TrailSkinId skin) => Color(trailVisualStyles[skin]!.color);
Color _skinColor(ShipSkinId skin) => Color(shipVisualStyles[skin]!.color);


