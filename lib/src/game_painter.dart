part of '../main.dart';

class _Hazard {
  _Hazard(this.angle, this.lane);
  double angle;
  final int lane;
  double relativeAngleTravel = 0;
}

class _ShieldPickup {
  const _ShieldPickup(this.angle, this.lane);

  final double angle;
  final int lane;
}

class _Star {
  const _Star(this.x, this.y, this.radius, this.paint);

  final double x;
  final double y;
  final double radius;
  final Paint paint;
}

class _OrbitPainter extends CustomPainter {
  static const _spectrumColors = [
    Color(0xffff68d2),
    Color(0xff51eaff),
    Color(0xffffd45c),
  ];
  static final Map<TrailSkinId, List<Paint>> _trailParticlePaints = {
    for (final entry in trailVisualStyles.entries)
      entry.key: List<Paint>.generate(3, (index) {
        final color = entry.value.pattern == TrailPattern.spectrum
            ? _spectrumColors[index]
            : Color(entry.value.color);
        return Paint()
          ..color = color.withValues(
            alpha: entry.value.particleAlpha + .06 * index,
          );
      }),
  };
  static final Map<TrailSkinId, List<Paint>> _trailGlowPaints = {
    for (final entry in trailVisualStyles.entries)
      entry.key: List<Paint>.generate(3, (index) {
        final color = entry.value.pattern == TrailPattern.spectrum
            ? _spectrumColors[index]
            : Color(entry.value.color);
        return Paint()
          ..color = color.withValues(
            alpha: entry.value.glowAlpha * (index + 1) / 3,
          );
      }),
  };
  static final Map<TrailSkinId, Paint> _trailAccentPaints = {
    for (final entry in trailVisualStyles.entries)
      entry.key: Paint()
        ..color = Color(entry.value.accentColor).withValues(alpha: .86),
  };
  static final List<_Star> _stars = List<_Star>.generate(70, (i) {
    final x = (math.sin(i * 127.1) * 43758.5).abs() % 1;
    final y = (math.sin(i * 71.7 + 2) * 11923.4).abs() % 1;
    final alpha = .12 + (i % 5) * .025;
    return _Star(
      x,
      y,
      i % 9 == 0 ? 1.2 : .65,
      Paint()..color = Colors.white.withValues(alpha: alpha),
    );
  });

  const _OrbitPainter({
    required this.angle,
    required this.lane,
    required this.orbitCount,
    this.highlightedOrbitLane,
    required this.hazards,
    required this.gemAngle,
    required this.gemLane,
    required this.shieldAngle,
    required this.shieldLane,
    required this.shieldActive,
    required this.playerSkin,
    required this.trailSkin,
    required this.orbitSkin,
    required this.coreSkin,
  });
  final double angle, gemAngle;
  final int lane, gemLane, orbitCount;
  final int? highlightedOrbitLane;
  final List<_Hazard> hazards;
  final double? shieldAngle;
  final int? shieldLane;
  final bool shieldActive;
  final ShipSkinId playerSkin;
  final TrailSkinId trailSkin;
  final OrbitSkinId orbitSkin;
  final CoreSkinId coreSkin;

  @override
  void paint(Canvas canvas, Size size) {
    final geometry = OrbitGeometry.forSizeAndCount(
      size,
      orbitCount: orbitCount,
    );
    final center = geometry.center;
    final radius = geometry.outerRadius;
    final bg = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xff111b37).withValues(alpha: .75),
          const Color(0xff070b18).withValues(alpha: 0),
        ],
        stops: const [0, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 1.7));
    canvas.drawCircle(center, radius * 1.7, bg);
    final orbitColors = _orbitPalette(orbitSkin);
    for (final star in _stars) {
      canvas.drawCircle(
        Offset(star.x * size.width, star.y * size.height),
        star.radius,
        star.paint,
      );
    }
    for (final r in geometry.radii) {
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = orbitColors.glow.withValues(alpha: .055)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7,
      );
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = orbitColors.stroke.withValues(alpha: .64)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35,
      );
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = orbitColors.highlight.withValues(alpha: .12)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .55,
      );
      if (orbitColors.pattern == OrbitPattern.prism) {
        const prismColors = [
          Color(0xffff6fcf),
          Color(0xffffc857),
          Color(0xffa5ff79),
          Color(0xff50e6ff),
          Color(0xff7284ff),
          Color(0xffc678ff),
        ];
        for (var i = 0; i < prismColors.length; i++) {
          canvas.drawArc(
            Rect.fromCircle(center: center, radius: r),
            i * _fullTurn / prismColors.length,
            _fullTurn / prismColors.length * .72,
            false,
            Paint()
              ..color = prismColors[i].withValues(alpha: .85)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.7,
          );
        }
      } else if (orbitColors.pattern == OrbitPattern.eclipse) {
        _drawEclipseOrbit(canvas, center, r, orbitColors);
      } else if (orbitColors.pattern == OrbitPattern.plasma) {
        _drawPlasmaOrbit(canvas, center, r, orbitColors);
      }
    }
    final highlightLane = highlightedOrbitLane;
    if (highlightLane != null &&
        highlightLane >= 0 &&
        highlightLane < geometry.radii.length) {
      final highlightRadius = geometry.radiusForLane(highlightLane);
      canvas.drawCircle(
        center,
        highlightRadius - 2,
        Paint()
          ..color = const Color(0xff55eaff).withValues(alpha: .72)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1),
      );
      canvas.drawCircle(
        center,
        highlightRadius,
        Paint()
          ..color = const Color(0xffc9fbff)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4,
      );
    }
    _orbitMarkers(canvas, center, geometry.radii);
    _planet(canvas, center, radius * (orbitCount == 2 ? .40 : .10));
    if (shieldActive) {
      _shieldAura(canvas, center, geometry.radiusForLane(lane), angle);
    }
    _playerShip(canvas, center, geometry.radiusForLane(lane), angle);
    for (final hazard in hazards) {
      _orbitalThing(
        canvas,
        center,
        geometry.radiusForLane(hazard.lane),
        hazard.angle,
        const Color(0xffff445d),
        9,
        glow: true,
      );
    }
    _gem(canvas, center, geometry.radiusForLane(gemLane), gemAngle);
    if (shieldAngle != null && shieldLane != null) {
      _shieldPickup(
        canvas,
        center,
        geometry.radiusForLane(shieldLane!),
        shieldAngle!,
      );
    }
  }

  void _shieldAura(Canvas canvas, Offset center, double radius, double a) {
    final player = center + Offset(math.cos(a) * radius, math.sin(a) * radius);
    canvas.drawCircle(
      player,
      15,
      Paint()
        ..color = const Color(0xff45eaff).withValues(alpha: .46)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    canvas.drawCircle(
      player,
      19,
      Paint()
        ..color = const Color(0xff8c77ff).withValues(alpha: .32)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  void _drawEclipseOrbit(
    Canvas canvas,
    Offset center,
    double radius,
    _OrbitColors colors,
  ) {
    final bounds = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(
      bounds,
      -math.pi * .82,
      math.pi * .72,
      false,
      Paint()
        ..color = colors.glow.withValues(alpha: .78)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    canvas.drawArc(
      bounds,
      math.pi * .18,
      math.pi * .52,
      false,
      Paint()
        ..color = colors.highlight.withValues(alpha: .9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    canvas.drawArc(
      bounds,
      math.pi * .36,
      math.pi * .2,
      false,
      Paint()
        ..color = colors.stroke.withValues(alpha: .95)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );
  }

  void _drawPlasmaOrbit(
    Canvas canvas,
    Offset center,
    double radius,
    _OrbitColors colors,
  ) {
    Offset point(double angle, double radialOffset) =>
        center +
        Offset(
          math.cos(angle) * (radius + radialOffset),
          math.sin(angle) * (radius + radialOffset),
        );

    final arcPaint = Paint()
      ..color = colors.highlight.withValues(alpha: .92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final sparkPaint = Paint()..color = colors.marker.withValues(alpha: .9);
    for (var i = 0; i < 8; i++) {
      final start = i * _fullTurn / 8;
      final step = _fullTurn / 32;
      final path = Path()
        ..moveTo(point(start, -1.5).dx, point(start, -1.5).dy)
        ..lineTo(point(start + step, 1.7).dx, point(start + step, 1.7).dy)
        ..lineTo(
          point(start + step * 2, -.8).dx,
          point(start + step * 2, -.8).dy,
        )
        ..lineTo(
          point(start + step * 3, 1.4).dx,
          point(start + step * 3, 1.4).dy,
        )
        ..lineTo(point(start + step * 4, 0).dx, point(start + step * 4, 0).dy);
      canvas.drawPath(path, arcPaint);
      final spark = point(start + step * 2, -.8);
      canvas.drawCircle(spark, 1.15, sparkPaint);
    }
  }

  void _shieldPickup(Canvas canvas, Offset center, double radius, double a) {
    final p = center + Offset(math.cos(a) * radius, math.sin(a) * radius);
    canvas.drawCircle(
      p,
      14,
      Paint()..color = const Color(0xff53edff).withValues(alpha: .2),
    );
    final shieldPath = Path()
      ..moveTo(p.dx, p.dy - 9)
      ..lineTo(p.dx + 7, p.dy - 6)
      ..lineTo(p.dx + 6, p.dy + 2)
      ..quadraticBezierTo(p.dx + 4, p.dy + 7, p.dx, p.dy + 9)
      ..quadraticBezierTo(p.dx - 4, p.dy + 7, p.dx - 6, p.dy + 2)
      ..lineTo(p.dx - 7, p.dy - 6)
      ..close();
    canvas.drawPath(
      shieldPath,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xffc5fbff), Color(0xff31aaff), Color(0xff715cff)],
        ).createShader(Rect.fromCenter(center: p, width: 16, height: 20)),
    );
    canvas.drawPath(
      shieldPath,
      Paint()
        ..color = const Color(0xffe7ffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  void _orbitMarkers(Canvas canvas, Offset center, List<double> radii) {
    final colors = _orbitPalette(orbitSkin);
    final paint = Paint()
      ..color = colors.marker.withValues(alpha: .35)
      ..strokeWidth = 1;
    for (int i = 0; i < 12; i++) {
      final angle = i * _fullTurn / 12;
      if (colors.pattern == OrbitPattern.prism) {
        const markerColors = [
          Color(0xffff6fcf),
          Color(0xffffc857),
          Color(0xffa5ff79),
          Color(0xff50e6ff),
          Color(0xff7284ff),
          Color(0xffc678ff),
        ];
        paint.color = markerColors[i % markerColors.length].withValues(
          alpha: .62,
        );
      } else if (colors.pattern == OrbitPattern.radiant) {
        paint.color = colors.marker.withValues(alpha: i.isEven ? .72 : .35);
      }
      if (radii.length == 2) {
        _radialMark(
          canvas,
          center,
          radii.first - 2,
          i % 3 == 0 ? radii.last + 5 : radii.first + 2,
          angle,
          paint,
        );
      } else if (i % 3 == 0) {
        _radialMark(
          canvas,
          center,
          radii.first - 2,
          radii.last + 5,
          angle,
          paint,
        );
      } else {
        for (final radius in radii) {
          _radialMark(canvas, center, radius - 2, radius + 2, angle, paint);
        }
      }
      if (colors.pattern == OrbitPattern.pulsar && i % 3 == 0) {
        for (final radius in radii) {
          final pulse =
              center +
              Offset(math.cos(angle) * radius, math.sin(angle) * radius);
          canvas.drawCircle(
            pulse,
            1.7,
            Paint()..color = colors.highlight.withValues(alpha: .9),
          );
        }
      } else if (colors.pattern == OrbitPattern.ion && i % 4 == 0) {
        for (final radius in radii) {
          final spark =
              center +
              Offset(math.cos(angle) * radius, math.sin(angle) * radius);
          canvas.drawLine(
            spark + const Offset(-2, 0),
            spark + const Offset(2, 0),
            Paint()
              ..color = colors.highlight
              ..strokeWidth = 1.2,
          );
        }
      }
    }
  }

  void _radialMark(
    Canvas canvas,
    Offset center,
    double startRadius,
    double endRadius,
    double angle,
    Paint paint,
  ) {
    canvas.drawLine(
      center +
          Offset(math.cos(angle) * startRadius, math.sin(angle) * startRadius),
      center + Offset(math.cos(angle) * endRadius, math.sin(angle) * endRadius),
      paint,
    );
  }

  void _planet(Canvas c, Offset center, double r) {
    final colors = _corePalette(coreSkin);
    c.drawCircle(
      center,
      r * 1.25,
      Paint()..color = colors.glow.withValues(alpha: .11),
    );
    c.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(-.4, -.5),
          colors: colors.gradient,
          stops: [0, .35, .78, 1],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );
    final clip = Path()..addOval(Rect.fromCircle(center: center, radius: r));
    c.save();
    c.clipPath(clip);
    for (int i = 0; i < 4; i++) {
      final y = center.dy + (i - 1.5) * r * .42;
      final band = Path()
        ..moveTo(center.dx - r, y)
        ..quadraticBezierTo(
          center.dx - r * .15,
          y - r * .18,
          center.dx + r,
          y + r * .04,
        );
      c.drawPath(
        band,
        Paint()
          ..color = colors.band.withValues(alpha: .13)
          ..style = PaintingStyle.stroke
          ..strokeWidth = i.isEven ? r * .09 : r * .045,
      );
    }
    // Small, clipped craters add surface detail without blur filters.
    for (final crater in [
      Offset(-.34, -.12),
      Offset(.28, .18),
      Offset(-.08, .48),
    ]) {
      final craterCenter = center + Offset(crater.dx * r, crater.dy * r);
      c.drawCircle(
        craterCenter,
        r * .095,
        Paint()..color = colors.crater.withValues(alpha: .28),
      );
      c.drawArc(
        Rect.fromCircle(center: craterCenter, radius: r * .095),
        math.pi * 1.1,
        math.pi * .9,
        false,
        Paint()
          ..color = colors.craterRim.withValues(alpha: .3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .65,
      );
    }
    switch (colors.detail) {
      case CoreDetail.classic:
        break;
      case CoreDetail.toxic:
        for (final bubble in [
          const Offset(-.42, .12),
          const Offset(.38, -.32),
          const Offset(.08, .46),
        ]) {
          final point = center + Offset(bubble.dx * r, bubble.dy * r);
          c.drawCircle(
            point,
            r * .09,
            Paint()
              ..color = colors.highlight.withValues(alpha: .74)
              ..style = PaintingStyle.stroke
              ..strokeWidth = .8,
          );
          c.drawCircle(
            point + Offset(r * .025, -r * .025),
            r * .025,
            Paint()..color = colors.band.withValues(alpha: .8),
          );
        }
      case CoreDetail.voidCore:
        c.drawCircle(
          center + Offset(r * .12, r * .08),
          r * .3,
          Paint()..color = colors.crater.withValues(alpha: .82),
        );
        for (final spark in [
          const Offset(-.48, -.08),
          const Offset(.43, -.25),
          const Offset(-.12, .53),
        ]) {
          final point = center + Offset(spark.dx * r, spark.dy * r);
          c.drawCircle(
            point,
            r * .045,
            Paint()..color = colors.highlight.withValues(alpha: .9),
          );
        }
      case CoreDetail.magma:
        final cracks = [
          [
            const Offset(-.58, -.15),
            const Offset(-.2, -.08),
            const Offset(-.05, .1),
            const Offset(.28, .16),
          ],
          [
            const Offset(.05, -.58),
            const Offset(.1, -.22),
            const Offset(-.08, -.06),
            const Offset(-.18, .25),
          ],
        ];
        for (final points in cracks) {
          final crack = Path()
            ..moveTo(
              center.dx + points.first.dx * r,
              center.dy + points.first.dy * r,
            );
          for (final point in points.skip(1)) {
            crack.lineTo(center.dx + point.dx * r, center.dy + point.dy * r);
          }
          c.drawPath(
            crack,
            Paint()
              ..color = colors.highlight.withValues(alpha: .86)
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * .055,
          );
        }
      case CoreDetail.ocean:
        for (var i = 0; i < 3; i++) {
          final y = center.dy + (i - 1) * r * .38;
          final wave = Path()
            ..moveTo(center.dx - r, y)
            ..cubicTo(
              center.dx - r * .5,
              y - r * .22,
              center.dx + r * .1,
              y + r * .24,
              center.dx + r,
              y - r * .06,
            );
          c.drawPath(
            wave,
            Paint()
              ..color = colors.highlight.withValues(alpha: .36)
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * .07,
          );
        }
      case CoreDetail.rose:
        for (var i = 0; i < 5; i++) {
          final angle = i * _fullTurn / 5;
          final petal =
              center +
              Offset(math.cos(angle) * r * .48, math.sin(angle) * r * .48);
          c.drawCircle(
            petal,
            r * .12,
            Paint()
              ..color = colors.highlight.withValues(alpha: .36)
              ..style = PaintingStyle.stroke
              ..strokeWidth = .8,
          );
        }
      case CoreDetail.stellar:
        for (final star in [
          const Offset(-.38, -.28),
          const Offset(.36, -.1),
          const Offset(-.1, .43),
        ]) {
          final point = center + Offset(star.dx * r, star.dy * r);
          c.drawLine(
            point - Offset(r * .12, 0),
            point + Offset(r * .12, 0),
            Paint()
              ..color = colors.highlight.withValues(alpha: .85)
              ..strokeWidth = .8,
          );
          c.drawLine(
            point - Offset(0, r * .12),
            point + Offset(0, r * .12),
            Paint()
              ..color = colors.highlight.withValues(alpha: .85)
              ..strokeWidth = .8,
          );
          c.drawCircle(point, r * .035, Paint()..color = Colors.white);
        }
      case CoreDetail.quantum:
        final lattice = Path()
          ..moveTo(center.dx, center.dy - r * .55)
          ..lineTo(center.dx + r * .48, center.dy + r * .3)
          ..lineTo(center.dx - r * .48, center.dy + r * .3)
          ..close()
          ..moveTo(center.dx - r * .48, center.dy - r * .3)
          ..lineTo(center.dx + r * .48, center.dy - r * .3)
          ..lineTo(center.dx, center.dy + r * .55);
        c.drawPath(
          lattice,
          Paint()
            ..color = colors.highlight.withValues(alpha: .56)
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * .035,
        );
        c.drawCircle(
          center,
          r * .16,
          Paint()
            ..color = colors.band.withValues(alpha: .7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * .05,
        );
    }
    c.restore();
    c.drawArc(
      Rect.fromCircle(center: center, radius: r - .8),
      math.pi * 1.08,
      math.pi * .72,
      false,
      Paint()
        ..color = colors.highlight.withValues(alpha: .48)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    c.drawCircle(
      center,
      r,
      Paint()
        ..color = colors.outline.withValues(alpha: .35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  void _orbitalThing(
    Canvas c,
    Offset center,
    double r,
    double a,
    Color color,
    double dot, {
    bool glow = false,
    bool trail = false,
  }) {
    final p = center + Offset(math.cos(a) * r, math.sin(a) * r);
    if (trail) {
      for (int i = 3; i >= 1; i--) {
        final trailAngle = a - i * .055;
        final trailPoint =
            center + Offset(math.cos(trailAngle) * r, math.sin(trailAngle) * r);
        c.drawCircle(
          trailPoint,
          dot * (1 - i * .16),
          Paint()
            ..color = const Color(0xff60efff)
                .withValues(alpha: .10 + .06 * (3 - i)),
        );
      }
    }
    if (glow) {
      c.drawCircle(
        p,
        dot * 1.65,
        Paint()..color = color.withValues(alpha: .16),
      );
    }
    if (color == const Color(0xffff445d)) {
      c.drawCircle(
        p,
        dot + 1.5,
        Paint()
          ..color = const Color(0xffffb0b8).withValues(alpha: .72)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
    c.drawCircle(p, dot, Paint()..color = color);
    c.drawCircle(
      p,
      dot * .48,
      Paint()..color = Colors.white.withValues(alpha: .9),
    );
  }

  void _playerShip(Canvas canvas, Offset center, double radius, double angle) {
    final position =
        center + Offset(math.cos(angle) * radius, math.sin(angle) * radius);
    final shipStyle = shipVisualStyles[playerSkin]!;
    final color = Color(shipStyle.color);
    final accent = Color(shipStyle.accent);
    final trailStyle = trailVisualStyles[trailSkin]!;
    final particlePaints = _trailParticlePaints[trailSkin]!;
    final glowPaints = _trailGlowPaints[trailSkin]!;
    for (var i = 3; i >= 1; i--) {
      final particleIndex = 3 - i;
      final trailAngle = angle - i * .055;
      final trailPoint =
          center +
          Offset(math.cos(trailAngle) * radius, math.sin(trailAngle) * radius);
      final particleRadius = 8 * (1 - i * .16);
      if (trailSkin != TrailSkinId.classic) {
        canvas.drawCircle(
          trailPoint,
          particleRadius * 1.8,
          glowPaints[particleIndex],
        );
      }
      canvas.drawCircle(
        trailPoint,
        particleRadius,
        particlePaints[particleIndex],
      );
      final accentPaint = _trailAccentPaints[trailSkin]!;
      switch (trailStyle.pattern) {
        case TrailPattern.classic:
        case TrailPattern.aurora:
        case TrailPattern.solar:
          break;
        case TrailPattern.frost:
          canvas.drawLine(
            trailPoint + const Offset(-1.8, -1.8),
            trailPoint + const Offset(1.8, 1.8),
            accentPaint,
          );
          canvas.drawLine(
            trailPoint + const Offset(-1.8, 1.8),
            trailPoint + const Offset(1.8, -1.8),
            accentPaint,
          );
        case TrailPattern.phantom:
          canvas.drawCircle(
            trailPoint + Offset(-particleRadius * .4, particleRadius * .3),
            particleRadius * .45,
            accentPaint,
          );
        case TrailPattern.electric:
          canvas.drawLine(
            trailPoint + const Offset(-2.8, .8),
            trailPoint + const Offset(2.8, -.8),
            accentPaint..strokeWidth = 1.2,
          );
        case TrailPattern.ember:
          canvas.drawCircle(
            trailPoint + Offset(particleRadius * .45, particleRadius * .5),
            particleRadius * .32,
            accentPaint,
          );
        case TrailPattern.stardust:
          canvas.drawCircle(
            trailPoint + const Offset(2, -1.8),
            .8,
            accentPaint,
          );
        case TrailPattern.toxic:
          canvas.drawCircle(
            trailPoint + Offset(-particleRadius * .45, -particleRadius * .4),
            particleRadius * .36,
            accentPaint
              ..style = PaintingStyle.stroke
              ..strokeWidth = .65,
          );
        case TrailPattern.spectrum:
          canvas.drawCircle(
            trailPoint + const Offset(0, -2),
            particleRadius * .32,
            accentPaint,
          );
      }
    }
    canvas.drawCircle(
      position,
      13.2,
      Paint()..color = color.withValues(alpha: .16),
    );
    final path = Path();
    switch (shipStyle.silhouette) {
      case ShipSilhouette.orb:
        canvas.drawCircle(position, 8, Paint()..color = color);
        break;
      case ShipSilhouette.diamond:
        path
          ..moveTo(position.dx, position.dy - 8)
          ..lineTo(position.dx + 7, position.dy)
          ..lineTo(position.dx, position.dy + 8)
          ..lineTo(position.dx - 7, position.dy)
          ..close();
        canvas.drawPath(path, Paint()..color = color);
        break;
      case ShipSilhouette.nebula:
        canvas.drawCircle(
          position,
          7,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
        canvas.drawCircle(position, 3, Paint()..color = color);
        canvas.drawCircle(
          position +
              Offset(
                math.cos(angle + math.pi / 2) * 6.5,
                math.sin(angle + math.pi / 2) * 6.5,
              ),
          1.6,
          Paint()..color = Colors.white,
        );
        break;
      case ShipSilhouette.solarStar:
        _shipStar(canvas, position, angle, color, points: 8, innerRadius: 5.5);
        break;
      case ShipSilhouette.supernova:
        _shipStar(canvas, position, angle, color, points: 10, innerRadius: 3.8);
        break;
      case ShipSilhouette.obsidian:
        path.addPolygon(_shipPolygon(position, angle, 6, 8, 8), true);
        canvas.drawPath(path, Paint()..color = color);
        canvas.drawPath(
          path,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.35,
        );
        canvas.drawPath(
          Path()
            ..moveTo(position.dx, position.dy - 4)
            ..lineTo(position.dx + 3.5, position.dy)
            ..lineTo(position.dx, position.dy + 4)
            ..lineTo(position.dx - 3.5, position.dy)
            ..close(),
          Paint()..color = accent,
        );
        break;
      case ShipSilhouette.prism:
        final vertices = _shipPolygon(position, angle, 6, 8, 8);
        path.addPolygon(vertices, true);
        canvas.drawPath(path, Paint()..color = color);
        final facets = [
          const Color(0xffff71ce),
          const Color(0xffffd45e),
          const Color(0xff55f4db),
        ];
        for (var i = 0; i < 3; i++) {
          final facet = Path()
            ..moveTo(position.dx, position.dy)
            ..lineTo(vertices[i * 2].dx, vertices[i * 2].dy)
            ..lineTo(
              vertices[(i * 2 + 1) % vertices.length].dx,
              vertices[(i * 2 + 1) % vertices.length].dy,
            )
            ..close();
          canvas.drawPath(
            facet,
            Paint()..color = facets[i].withValues(alpha: .72),
          );
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
        break;
      case ShipSilhouette.inferno:
        path
          ..moveTo(position.dx, position.dy - 9)
          ..quadraticBezierTo(
            position.dx + 8,
            position.dy - 3,
            position.dx + 5.5,
            position.dy + 5,
          )
          ..quadraticBezierTo(
            position.dx,
            position.dy + 10,
            position.dx - 5.5,
            position.dy + 5,
          )
          ..quadraticBezierTo(
            position.dx - 8,
            position.dy - 3,
            position.dx,
            position.dy - 9,
          )
          ..close();
        canvas.drawPath(path, Paint()..color = color);
        canvas.drawPath(
          Path()
            ..moveTo(position.dx, position.dy - 4)
            ..quadraticBezierTo(
              position.dx + 4,
              position.dy + 1,
              position.dx,
              position.dy + 5,
            )
            ..quadraticBezierTo(
              position.dx - 3,
              position.dy + 1,
              position.dx,
              position.dy - 4,
            )
            ..close(),
          Paint()..color = accent,
        );
        break;
      case ShipSilhouette.frostbite:
        final crystal = _shipPolygon(position, angle, 8, 8, 2.8);
        path.addPolygon(crystal, true);
        canvas.drawPath(path, Paint()..color = color);
        canvas.drawPath(
          path,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
        for (var i = 0; i < 4; i++) {
          final tip = crystal[i * 2];
          canvas.drawLine(position, tip, Paint()..color = accent);
        }
        break;
      case ShipSilhouette.phantom:
        canvas.drawCircle(position, 7.5, Paint()..color = color);
        canvas.drawCircle(
          position + const Offset(4, -2),
          6.5,
          Paint()..color = const Color(0xff070b18),
        );
        canvas.drawArc(
          Rect.fromCircle(center: position, radius: 8.5),
          math.pi * .8,
          math.pi * 1.25,
          false,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
        canvas.drawCircle(
          position + const Offset(-3, 2),
          1.3,
          Paint()..color = accent,
        );
        break;
    }
    canvas.drawCircle(
      position,
      2.8,
      Paint()..color = Colors.white.withValues(alpha: .92),
    );
  }

  List<Offset> _shipPolygon(
    Offset center,
    double rotation,
    int points,
    double outerRadius,
    double innerRadius,
  ) => [
    for (var i = 0; i < points; i++)
      center +
          Offset(
            math.cos(rotation + i * _fullTurn / points - math.pi / 2) *
                (i.isEven ? outerRadius : innerRadius),
            math.sin(rotation + i * _fullTurn / points - math.pi / 2) *
                (i.isEven ? outerRadius : innerRadius),
          ),
  ];

  void _shipStar(
    Canvas canvas,
    Offset center,
    double rotation,
    Color color, {
    required int points,
    required double innerRadius,
  }) {
    final path = Path();
    for (var i = 0; i < points; i++) {
      final radius = i.isEven ? 8.0 : innerRadius;
      final angle = rotation + i * math.pi / points - math.pi / 2;
      final point =
          center + Offset(math.cos(angle) * radius, math.sin(angle) * radius);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _gem(Canvas c, Offset center, double r, double a) {
    final p = center + Offset(math.cos(a) * r, math.sin(a) * r);
    final color = const Color(0xffffd66e);
    final pulse = .5 + .5 * math.sin(angle * 5);
    final glowRadius = 10 + pulse * 2;
    c.drawCircle(
      p,
      glowRadius,
      Paint()..color = color.withValues(alpha: .12 + pulse * .10),
    );
    final path = Path()
      ..moveTo(p.dx, p.dy - 8)
      ..lineTo(p.dx + 6, p.dy)
      ..lineTo(p.dx, p.dy + 8)
      ..lineTo(p.dx - 6, p.dy)
      ..close();
    c.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xffffffc0), Color(0xffffa82e)],
        ).createShader(Rect.fromCenter(center: p, width: 14, height: 18)),
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter oldDelegate) => true;
}

