part of 'main.dart';

const winterIntensityLabels = <String, String>{
  'light': '轻柔',
  'normal': '适中',
  'heavy': '浓郁',
};

const winterSnowPositionLabels = <String, String>{
  'outside': '窗口外顶',
  'top': '窗口顶沿',
  'bar': '顶栏下沿',
};

Map<String, String> winterSnowPositionsFor({required bool supportsOutside}) =>
    supportsOutside
    ? winterSnowPositionLabels
    : const {'top': '窗口顶沿', 'bar': '顶栏下沿'};

class WinterConfig {
  const WinterConfig({
    this.enabled = false,
    this.snowfall = true,
    this.snowdrift = true,
    this.frost = true,
    this.intensity = 'normal',
    this.snowPosition = 'top',
  });

  final bool enabled;
  final bool snowfall;
  final bool snowdrift;
  final bool frost;
  final String intensity;
  final String snowPosition;

  bool get active => enabled && (snowfall || snowdrift || frost);

  double get intensityScale => switch (intensity) {
    'light' => 0.72,
    'heavy' => 1.26,
    _ => 1.0,
  };

  factory WinterConfig.fromUi(J ui, {bool supportsOutside = false}) {
    final defaultPos = supportsOutside ? 'outside' : 'top';
    final raw = ui['winter'];
    if (raw is! Map) return WinterConfig(snowPosition: defaultPos);
    final intensity = raw['intensity'];
    final snowPosition = raw['snowPosition'];
    final allowedPos = winterSnowPositionsFor(supportsOutside: supportsOutside);
    final resolvedPos = allowedPos.containsKey(snowPosition)
        ? snowPosition as String
        : (snowPosition == 'outside' && !supportsOutside ? 'top' : defaultPos);
    return WinterConfig(
      enabled: raw['enabled'] == true,
      snowfall: raw['snowfall'] != false,
      snowdrift: raw['snowdrift'] != false,
      frost: raw['frost'] != false,
      intensity: winterIntensityLabels.containsKey(intensity)
          ? intensity as String
          : 'normal',
      snowPosition: resolvedPos,
    );
  }

  J toJson() => <String, dynamic>{
    'enabled': enabled,
    'snowfall': snowfall,
    'snowdrift': snowdrift,
    'frost': frost,
    'intensity': intensity,
    'snowPosition': snowPosition,
  };

  WinterConfig copyWith({
    bool? enabled,
    bool? snowfall,
    bool? snowdrift,
    bool? frost,
    String? intensity,
    String? snowPosition,
  }) => WinterConfig(
    enabled: enabled ?? this.enabled,
    snowfall: snowfall ?? this.snowfall,
    snowdrift: snowdrift ?? this.snowdrift,
    frost: frost ?? this.frost,
    intensity: intensity ?? this.intensity,
    snowPosition: snowPosition ?? this.snowPosition,
  );

  @override
  bool operator ==(Object other) =>
      other is WinterConfig &&
      other.enabled == enabled &&
      other.snowfall == snowfall &&
      other.snowdrift == snowdrift &&
      other.frost == frost &&
      other.intensity == intensity &&
      other.snowPosition == snowPosition;

  @override
  int get hashCode =>
      Object.hash(enabled, snowfall, snowdrift, frost, intensity, snowPosition);
}

class _WinterPalette {
  const _WinterPalette({
    required this.dark,
    required this.snowCore,
    required this.snowMid,
    required this.snowEdgeFill,
    required this.snowRim,
    required this.snowBack,
    required this.snowShadow,
    required this.snowGlint,
    required this.flakeCore,
    required this.flakeCenter,
    required this.flakeGlow,
    required this.frostMistCore,
    required this.frostMistMid,
    required this.frostCrystal,
    required this.frostCrystalSoft,
    required this.frostHighlight,
    required this.frostGrain,
  });

  final bool dark;
  final Color snowCore;
  final Color snowMid;
  final Color snowEdgeFill;
  final Color snowRim;
  final Color snowBack;
  final Color snowShadow;
  final Color snowGlint;
  final Color flakeCore;
  final Color flakeCenter;
  final Color flakeGlow;
  final Color frostMistCore;
  final Color frostMistMid;
  final Color frostCrystal;
  final Color frostCrystalSoft;
  final Color frostHighlight;
  final Color frostGrain;

  factory _WinterPalette.resolve({
    required bool dark,
    required Color topBg,
    required Color accent,
  }) {
    if (dark) {
      final coolTint = Color.lerp(const Color(0xFF9AC9F8), accent, 0.08)!;
      return _WinterPalette(
        dark: true,
        snowCore: const Color(0xFFF3F9FF),
        snowMid: const Color(0xFFCDE4FC),
        snowEdgeFill: const Color(0xFF9BC8F4),
        snowRim: coolTint,
        snowBack: const Color(0xFF79AEDF),
        snowShadow: const Color(0xFF538CC8),
        snowGlint: const Color(0xFFFFFFFF),
        flakeCore: const Color(0xFFDCEEFF),
        flakeCenter: const Color(0xFFFFFFFF),
        flakeGlow: const Color(0xFF8CC3F8),
        frostMistCore: const Color(0xFFE6F3FF),
        frostMistMid: const Color(0xFF87BEF2),
        frostCrystal: const Color(0xFFC2E2FF),
        frostCrystalSoft: const Color(0xFF7CB4EA),
        frostHighlight: const Color(0xFFFFFFFF),
        frostGrain: const Color(0xFFD2EAFF),
      );
    }
    final rim = Color.lerp(const Color(0xFF82B2E4), topBg, 0.06)!;
    return _WinterPalette(
      dark: false,
      snowCore: const Color(0xFFFAFDFF),
      snowMid: const Color(0xFFD6E9FD),
      snowEdgeFill: const Color(0xFFB3D3F5),
      snowRim: rim,
      snowBack: const Color(0xFFA8CCF0),
      snowShadow: const Color(0xFF6B9ED4),
      snowGlint: const Color(0xFFFFFFFF),
      flakeCore: const Color(0xFF83B3E6),
      flakeCenter: const Color(0xFFEEF7FF),
      flakeGlow: const Color(0xFFA9CEF4),
      frostMistCore: const Color(0xFFF7FBFF),
      frostMistMid: const Color(0xFFC2DDF8),
      frostCrystal: const Color(0xFF75A8DF),
      frostCrystalSoft: const Color(0xFFA7CBF0),
      frostHighlight: const Color(0xFFF4FAFF),
      frostGrain: const Color(0xFF82B2E4),
    );
  }
}

class _WinterRng {
  _WinterRng(int seed) : _state = seed & 0x7fffffff {
    if (_state == 0) _state = 0x51a7f3;
  }

  int _state;

  double nextDouble() {
    _state = ((_state * 1103515245) + 12345) & 0x7fffffff;
    return _state / 0x7fffffff;
  }

  double range(double min, double max) => min + (max - min) * nextDouble();
}

enum _FrostCorner { topRight, bottomLeft, bottomRight }

// Bakes each individual frosted corner once into a tiny pre-rasterized GPU
// ui.Image so painting costs a single texture blit with zero vector replay,
// zero MaskFilter.blur, and zero full-window transparent overdraw.
class _FrostCornerRasterCache {
  final Map<_FrostCorner, ui_image.Image> _images = {};
  double _s = -1;
  double _dpr = -1;
  bool _dark = false;
  String _intensity = '';
  int _topBgValue = 0;
  int _accentValue = 0;

  static Size cornerBoxSize(_FrostCorner corner, Size windowSize, double s) {
    final (baseRx, baseRy, maxWF, maxHF) = switch (corner) {
      _FrostCorner.topRight => (198.0, 154.0, 0.28, 0.28),
      _FrostCorner.bottomRight => (178.0, 134.0, 0.25, 0.24),
      _FrostCorner.bottomLeft => (152.0, 114.0, 0.22, 0.20),
    };
    final rx = math.min(windowSize.width * maxWF, baseRx * s);
    final ry = math.min(windowSize.height * maxHF, baseRy * s);
    return Size(
      (rx * 1.24 + 4.0).clamp(16.0, windowSize.width),
      (ry * 1.22 + 4.0).clamp(16.0, windowSize.height),
    );
  }

  ui_image.Image? obtain({
    required _FrostCorner corner,
    required Size boxSize,
    required double dpr,
    required _WinterPalette palette,
    required WinterConfig config,
    required Color topBg,
    required Color accent,
    required double scaleFactor,
  }) {
    final topBgVal = topBg.toARGB32();
    final accentVal = accent.toARGB32();
    final quantizedScale = (scaleFactor * 20.0).round() / 20.0;
    final quantizedDpr = (dpr * 4.0).round() / 4.0;
    if ((_s - quantizedScale).abs() > 0.001 ||
        (_dpr - quantizedDpr).abs() > 0.001 ||
        _dark != palette.dark ||
        _intensity != config.intensity ||
        _topBgValue != topBgVal ||
        _accentValue != accentVal) {
      _clear();
      _s = quantizedScale;
      _dpr = quantizedDpr;
      _dark = palette.dark;
      _intensity = config.intensity;
      _topBgValue = topBgVal;
      _accentValue = accentVal;
    }

    final existing = _images[corner];
    if (existing != null) return existing;

    final physW = (boxSize.width * quantizedDpr).ceil().clamp(1, 1024);
    final physH = (boxSize.height * quantizedDpr).ceil().clamp(1, 1024);
    final recorder = ui_gfx.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, physW.toDouble(), physH.toDouble()),
    );
    canvas.scale(quantizedDpr, quantizedDpr);

    final (density, seed) = switch (corner) {
      _FrostCorner.topRight => (1.0, 0x5A17C3),
      _FrostCorner.bottomRight => (0.92, 0x9E31B7),
      _FrostCorner.bottomLeft => (0.82, 0xC4B92D),
    };
    final rx = math.max(12.0, (boxSize.width - 4.0) / 1.24);
    final ry = math.max(12.0, (boxSize.height - 4.0) / 1.22);

    _paintCorner(
      canvas: canvas,
      boxSize: boxSize,
      corner: corner,
      rx: rx,
      ry: ry,
      density: density,
      seed: seed,
      palette: palette,
      intensityScale: config.intensityScale,
    );

    final picture = recorder.endRecording();
    final image = picture.toImageSync(physW, physH);
    picture.dispose();
    _images[corner] = image;
    return image;
  }

  void _clear() {
    for (final img in _images.values) {
      img.dispose();
    }
    _images.clear();
  }

  void dispose() => _clear();

  static void _paintCorner({
    required Canvas canvas,
    required Size boxSize,
    required _FrostCorner corner,
    required double rx,
    required double ry,
    required double density,
    required int seed,
    required _WinterPalette palette,
    required double intensityScale,
  }) {
    final rng = _WinterRng(seed);
    canvas.save();
    switch (corner) {
      case _FrostCorner.topRight:
        canvas.translate(boxSize.width, 0);
        canvas.scale(-1, 1);
      case _FrostCorner.bottomRight:
        canvas.translate(boxSize.width, boxSize.height);
        canvas.scale(-1, -1);
      case _FrostCorner.bottomLeft:
        canvas.translate(0, boxSize.height);
        canvas.scale(1, -1);
    }

    final alphaBoost = (0.78 + 0.22 * intensityScale).clamp(0.70, 1.18);
    final isDark = palette.dark;

    _paintCornerMist(canvas, rx, ry, palette, isDark, alphaBoost * density);
    _paintIcePlatelets(
      canvas,
      rng,
      rx,
      ry,
      palette,
      isDark,
      alphaBoost * density,
    );
    _paintDendriticFerns(
      canvas,
      rng,
      rx,
      ry,
      density,
      palette,
      isDark,
      alphaBoost,
    );
    _paintFrostGranules(
      canvas,
      rng,
      rx,
      ry,
      density,
      palette,
      isDark,
      alphaBoost,
    );
    _paintCornerRim(canvas, rx, ry, palette, isDark, alphaBoost * density);

    canvas.restore();
  }

  static void _paintCornerMist(
    Canvas canvas,
    double rx,
    double ry,
    _WinterPalette palette,
    bool isDark,
    double weight,
  ) {
    final maxR = math.max(rx, ry);
    final mistAlpha = (isDark ? 0.14 : 0.24) * weight;

    canvas.save();
    canvas.scale(1.0, ry / rx);
    final mainPaint = Paint()
      ..shader = ui_gfx.Gradient.radial(
        Offset.zero,
        rx * 1.02,
        [
          palette.frostMistCore.withValues(
            alpha: (mistAlpha * 1.05).clamp(0, 0.34),
          ),
          palette.frostMistMid.withValues(
            alpha: (mistAlpha * 0.72).clamp(0, 0.26),
          ),
          palette.frostMistMid.withValues(
            alpha: (mistAlpha * 0.24).clamp(0, 0.12),
          ),
          palette.frostMistMid.withValues(alpha: 0.0),
        ],
        const [0.0, 0.28, 0.62, 1.0],
      );
    canvas.drawCircle(Offset.zero, rx * 1.02, mainPaint);
    canvas.restore();

    final hRx = rx * 1.22;
    final hRy = math.min(36.0, ry * 0.28);
    canvas.save();
    canvas.scale(1.0, hRy / hRx);
    canvas.drawCircle(
      Offset.zero,
      hRx,
      Paint()
        ..shader = ui_gfx.Gradient.radial(
          Offset.zero,
          hRx,
          [
            palette.frostMistCore.withValues(
              alpha: (mistAlpha * 0.50).clamp(0, 0.20),
            ),
            palette.frostMistMid.withValues(
              alpha: (mistAlpha * 0.26).clamp(0, 0.12),
            ),
            palette.frostMistMid.withValues(alpha: 0.0),
          ],
          const [0.0, 0.48, 1.0],
        ),
    );
    canvas.restore();

    final vRx = math.min(36.0, rx * 0.26);
    final vRy = ry * 1.20;
    canvas.save();
    canvas.scale(vRx / vRy, 1.0);
    canvas.drawCircle(
      Offset.zero,
      vRy,
      Paint()
        ..shader = ui_gfx.Gradient.radial(
          Offset.zero,
          vRy,
          [
            palette.frostMistCore.withValues(
              alpha: (mistAlpha * 0.48).clamp(0, 0.20),
            ),
            palette.frostMistMid.withValues(
              alpha: (mistAlpha * 0.24).clamp(0, 0.12),
            ),
            palette.frostMistMid.withValues(alpha: 0.0),
          ],
          const [0.0, 0.48, 1.0],
        ),
    );
    canvas.restore();

    final apexR = maxR * 0.20;
    canvas.drawCircle(
      Offset.zero,
      apexR,
      Paint()
        ..shader = ui_gfx.Gradient.radial(
          Offset.zero,
          apexR,
          [
            palette.frostHighlight.withValues(
              alpha: (isDark ? 0.13 : 0.24) * weight,
            ),
            palette.frostMistMid.withValues(
              alpha: (isDark ? 0.05 : 0.10) * weight,
            ),
            palette.frostHighlight.withValues(alpha: 0.0),
          ],
          const [0.0, 0.45, 1.0],
        ),
    );
  }

  static void _paintIcePlatelets(
    Canvas canvas,
    _WinterRng rng,
    double rx,
    double ry,
    _WinterPalette palette,
    bool isDark,
    double weight,
  ) {
    final count = (12 * weight).round().clamp(7, 18);
    for (var i = 0; i < count; i++) {
      final edgePick = rng.nextDouble();
      late double cx;
      late double cy;
      late double radius;
      if (edgePick < 0.40) {
        final t = math.pow(rng.nextDouble(), 1.5).toDouble();
        cx = t * rx * 0.55;
        cy = rng.range(0, ry * 0.16 * (1 - t * 0.7));
        radius = (1.0 - t * 0.65) * rx * 0.14;
      } else if (edgePick < 0.80) {
        final t = math.pow(rng.nextDouble(), 1.5).toDouble();
        cx = rng.range(0, rx * 0.16 * (1 - t * 0.7));
        cy = t * ry * 0.55;
        radius = (1.0 - t * 0.65) * ry * 0.14;
      } else {
        final a = rng.range(0.18, math.pi * 0.42);
        final dist =
            math.pow(rng.nextDouble(), 1.4).toDouble() *
            math.min(rx, ry) *
            0.36;
        cx = math.cos(a) * dist;
        cy = math.sin(a) * dist;
        radius = rng.range(10, 24);
      }

      // Pure radial-gradient frost patches (zero MaskFilter.blur cost).
      final alpha = (isDark ? 0.06 : 0.10) * weight * rng.range(0.6, 1.2);
      final c = i.isEven ? palette.frostHighlight : palette.frostCrystalSoft;
      canvas.drawCircle(
        Offset(cx, cy),
        radius,
        Paint()
          ..shader = ui_gfx.Gradient.radial(
            Offset(cx, cy),
            radius,
            [
              c.withValues(alpha: alpha.clamp(0.0, 0.18)),
              c.withValues(alpha: 0.0),
            ],
          ),
      );
    }
  }

  static void _paintDendriticFerns(
    Canvas canvas,
    _WinterRng rng,
    double rx,
    double ry,
    double density,
    _WinterPalette palette,
    bool isDark,
    double alphaBoost,
  ) {
    final stems = <({Offset start, double angle, double length, double strength})>[];

    final apexCount = (7 * density).round().clamp(5, 9);
    for (var i = 0; i < apexCount; i++) {
      final frac = (i + 0.5) / apexCount;
      final angle = (0.14 + frac * 1.28) + rng.range(-0.07, 0.07);
      final dirLen = _ellipseReach(rx, ry, angle);
      final length = dirLen * rng.range(0.46, 0.88);
      final offsetDist = rng.range(0.0, 6.0);
      stems.add((
        start: Offset(
          math.cos(angle) * offsetDist * 0.35,
          math.sin(angle) * offsetDist * 0.35,
        ),
        angle: angle,
        length: length,
        strength: rng.range(0.76, 1.0),
      ));
    }

    final hCount = (9 * density).round().clamp(6, 12);
    for (var i = 0; i < hCount; i++) {
      final u = math.pow((i + rng.range(0.15, 0.85)) / hCount, 1.18).toDouble();
      final x = 6.0 + u * (rx * 0.94);
      final envelope = math.pow(1.0 - u * 0.86, 1.15).toDouble();
      final angle = rng.range(0.62, 1.48);
      final length = ry * (0.20 + 0.56 * envelope) * rng.range(0.65, 1.15);
      stems.add((
        start: Offset(x, 0.0),
        angle: angle,
        length: length,
        strength: (0.48 + 0.52 * envelope) * rng.range(0.78, 1.05),
      ));
    }

    final vCount = (8 * density).round().clamp(5, 11);
    for (var i = 0; i < vCount; i++) {
      final u = math.pow((i + rng.range(0.15, 0.85)) / vCount, 1.18).toDouble();
      final y = 6.0 + u * (ry * 0.92);
      final envelope = math.pow(1.0 - u * 0.86, 1.15).toDouble();
      final angle = rng.range(0.08, 0.92);
      final length = rx * (0.20 + 0.54 * envelope) * rng.range(0.65, 1.15);
      stems.add((
        start: Offset(0.0, y),
        angle: angle,
        length: length,
        strength: (0.48 + 0.52 * envelope) * rng.range(0.78, 1.05),
      ));
    }

    final tuftCount = (12 * density).round().clamp(8, 16);
    for (var i = 0; i < tuftCount; i++) {
      final onH = i.isEven;
      final t = math.pow(rng.nextDouble(), 1.35).toDouble() * 0.52;
      final start = onH ? Offset(t * rx, 0) : Offset(0, t * ry);
      final angle = onH ? rng.range(0.42, 1.35) : rng.range(0.20, 1.15);
      final length = rng.range(14.0, 34.0) * (1.0 - t * 0.5);
      stems.add((
        start: start,
        angle: angle,
        length: length,
        strength: rng.range(0.55, 0.88),
      ));
    }

    final baseAlpha = (isDark ? 0.44 : 0.54) * alphaBoost;

    for (final stem in stems) {
      _drawSingleFern(
        canvas: canvas,
        rng: rng,
        start: stem.start,
        angle: stem.angle,
        length: stem.length,
        strength: stem.strength,
        baseAlpha: baseAlpha,
        palette: palette,
        isDark: isDark,
      );
    }
  }

  static double _ellipseReach(double rx, double ry, double angle) {
    final c = math.cos(angle);
    final s = math.sin(angle);
    return (rx * ry) / math.sqrt((ry * c) * (ry * c) + (rx * s) * (rx * s));
  }

  static void _drawSingleFern({
    required Canvas canvas,
    required _WinterRng rng,
    required Offset start,
    required double angle,
    required double length,
    required double strength,
    required double baseAlpha,
    required _WinterPalette palette,
    required bool isDark,
  }) {
    if (length < 8.0) return;

    final segments = (length / 14.0).round().clamp(3, 7);
    final segLen = length / segments;
    final curveBias = rng.range(-0.045, 0.045);

    var cur = start;
    var curAngle = angle;
    final spinePoints = <Offset>[cur];
    final spineAngles = <double>[];

    for (var i = 0; i < segments; i++) {
      curAngle += curveBias + rng.range(-0.032, 0.032);
      final next = Offset(
        cur.dx + math.cos(curAngle) * segLen,
        cur.dy + math.sin(curAngle) * segLen,
      );
      spinePoints.add(next);
      spineAngles.add(curAngle);
      cur = next;
    }

    final end = spinePoints.last;
    final spinePath = Path()..moveTo(start.dx, start.dy);
    for (var i = 1; i < spinePoints.length; i++) {
      spinePath.lineTo(spinePoints[i].dx, spinePoints[i].dy);
    }

    final spineAlpha = (baseAlpha * strength).clamp(0.0, 0.72);
    final rootWidth = (0.64 + (length / 115.0) * 0.48).clamp(0.58, 1.18);

    canvas.drawPath(
      spinePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = rootWidth + 1.4
        ..shader = ui_gfx.Gradient.linear(
          start,
          end,
          [
            palette.frostCrystalSoft.withValues(alpha: spineAlpha * 0.32),
            palette.frostCrystalSoft.withValues(alpha: spineAlpha * 0.12),
            palette.frostCrystalSoft.withValues(alpha: 0.0),
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    canvas.drawPath(
      spinePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = rootWidth
        ..shader = ui_gfx.Gradient.linear(
          start,
          end,
          [
            palette.frostCrystal.withValues(alpha: spineAlpha),
            palette.frostCrystal.withValues(alpha: spineAlpha * 0.56),
            palette.frostCrystal.withValues(alpha: 0.0),
          ],
          const [0.0, 0.60, 1.0],
        ),
    );

    if (length > 32.0) {
      final midIdx = math.max(1, spinePoints.length ~/ 2);
      final hiPath = Path()..moveTo(start.dx, start.dy);
      for (var i = 1; i <= midIdx; i++) {
        hiPath.lineTo(spinePoints[i].dx, spinePoints[i].dy);
      }
      canvas.drawPath(
        hiPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = rootWidth * 0.50
          ..shader = ui_gfx.Gradient.linear(
            start,
            spinePoints[midIdx],
            [
              palette.frostHighlight.withValues(
                alpha: (isDark ? 0.46 : 0.58) * strength,
              ),
              palette.frostHighlight.withValues(alpha: 0.0),
            ],
          ),
      );
    }

    final stepDist = (length > 55 ? 7.2 : 5.8).clamp(5.0, 9.0);
    final branchSteps = (length / stepDist).floor().clamp(2, 16);

    for (var step = 1; step < branchSteps; step++) {
      final t = step / branchSteps;
      if (t < 0.10 || t > 0.90) continue;

      final segPos = t * segments;
      final segIdx = segPos.floor().clamp(0, segments - 1);
      final segLocal = segPos - segIdx;
      final origin = Offset.lerp(
        spinePoints[segIdx],
        spinePoints[segIdx + 1],
        segLocal,
      )!;
      final localAngle = spineAngles[segIdx];

      final envelope = math.pow(math.sin(t * math.pi), 0.72).toDouble();
      final maxBranch = length * 0.30 * envelope * (1.0 - t * 0.28);
      if (maxBranch < 3.2) continue;

      for (final side in const [-1.0, 1.0]) {
        if (rng.nextDouble() < 0.10) continue;
        final spread = rng.range(0.88, 1.08);
        final bAngle = localAngle + side * spread;
        final bLen = maxBranch * rng.range(0.68, 1.16);
        final bEnd = Offset(
          origin.dx + math.cos(bAngle) * bLen,
          origin.dy + math.sin(bAngle) * bLen,
        );
        final bAlpha = spineAlpha * (1.0 - t * 0.62) * rng.range(0.68, 0.96);
        final bWidth = (rootWidth * (0.64 - t * 0.24)).clamp(0.35, 0.80);

        canvas.drawLine(
          origin,
          bEnd,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = bWidth
            ..shader = ui_gfx.Gradient.linear(
              origin,
              bEnd,
              [
                palette.frostCrystal.withValues(alpha: bAlpha),
                palette.frostCrystal.withValues(alpha: bAlpha * 0.35),
                palette.frostCrystal.withValues(alpha: 0.0),
              ],
              const [0.0, 0.58, 1.0],
            ),
        );

        if (bLen > 10.5 && bAlpha > 0.12) {
          final barbCount = (bLen / 6.2).floor().clamp(1, 4);
          final barbPaint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 0.42
            ..color = palette.frostCrystal.withValues(alpha: bAlpha * 0.48);

          for (var k = 1; k <= barbCount; k++) {
            final u = k / (barbCount + 1);
            final bPt = Offset.lerp(origin, bEnd, u)!;
            final barbLen =
                bLen * 0.32 * (1.0 - u * 0.5) * rng.range(0.7, 1.1);
            for (final bSide in const [-1.0, 1.0]) {
              final tAngle = bAngle + bSide * 0.98;
              canvas.drawLine(
                bPt,
                Offset(
                  bPt.dx + math.cos(tAngle) * barbLen,
                  bPt.dy + math.sin(tAngle) * barbLen,
                ),
                barbPaint,
              );
            }
          }
        }
      }
    }
  }

  static void _paintFrostGranules(
    Canvas canvas,
    _WinterRng rng,
    double rx,
    double ry,
    double density,
    _WinterPalette palette,
    bool isDark,
    double alphaBoost,
  ) {
    final grainCount = (155 * density).round().clamp(90, 200);
    final paint = Paint()..style = PaintingStyle.fill;

    for (var i = 0; i < grainCount; i++) {
      final mode = rng.nextDouble();
      late double x;
      late double y;
      late double falloff;
      if (mode < 0.56) {
        final angle = rng.range(0.02, math.pi * 0.48);
        final distNorm = math.pow(rng.nextDouble(), 1.85).toDouble();
        final reach = _ellipseReach(rx, ry, angle);
        x = math.cos(angle) * reach * distNorm;
        y = math.sin(angle) * reach * distNorm;
        falloff = 1.0 - distNorm;
      } else if (mode < 0.78) {
        final u = math.pow(rng.nextDouble(), 1.35).toDouble();
        final v = math.pow(rng.nextDouble(), 1.9).toDouble();
        x = u * rx * 1.05;
        y = v * ry * 0.24 * (1.0 - u * 0.65);
        falloff = (1.0 - u * 0.78) * (1.0 - v * 0.8);
      } else {
        final u = math.pow(rng.nextDouble(), 1.35).toDouble();
        final v = math.pow(rng.nextDouble(), 1.9).toDouble();
        x = v * rx * 0.24 * (1.0 - u * 0.65);
        y = u * ry * 1.05;
        falloff = (1.0 - u * 0.78) * (1.0 - v * 0.8);
      }

      final isPuff = i % 7 == 0;
      final r = isPuff ? rng.range(1.8, 3.4) : rng.range(0.45, 1.3);
      final alpha =
          (isPuff ? (isDark ? 0.07 : 0.10) : (isDark ? 0.38 : 0.42)) *
          falloff *
          alphaBoost *
          rng.range(0.45, 1.0);
      if (alpha < 0.015) continue;

      paint.color = (i % 3 == 0 ? palette.frostHighlight : palette.frostGrain)
          .withValues(alpha: alpha.clamp(0.0, 0.52));
      canvas.drawCircle(Offset(x, y), r, paint);
    }

    final starCount = (8 * density).round().clamp(5, 11);
    final starPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.65;
    for (var i = 0; i < starCount; i++) {
      final angle = rng.range(0.08, math.pi * 0.45);
      final d = math.pow(rng.nextDouble(), 1.6).toDouble() * 0.58;
      final reach = _ellipseReach(rx, ry, angle);
      final center = Offset(
        math.cos(angle) * reach * d,
        math.sin(angle) * reach * d,
      );
      final r = rng.range(2.2, 4.0);
      final rot = rng.range(0, math.pi / 3);
      final a = ((isDark ? 0.44 : 0.48) * (1.0 - d) * alphaBoost).clamp(
        0.0,
        0.56,
      );
      starPaint.color = palette.frostHighlight.withValues(alpha: a);
      for (var k = 0; k < 3; k++) {
        final theta = rot + k * (math.pi / 3);
        final dx = math.cos(theta) * r;
        final dy = math.sin(theta) * r;
        canvas.drawLine(
          Offset(center.dx - dx, center.dy - dy),
          Offset(center.dx + dx, center.dy + dy),
          starPaint,
        );
      }
    }
  }

  static void _paintCornerRim(
    Canvas canvas,
    double rx,
    double ry,
    _WinterPalette palette,
    bool isDark,
    double weight,
  ) {
    final rimAlpha = ((isDark ? 0.38 : 0.52) * weight).clamp(0.0, 0.62);
    canvas.drawLine(
      const Offset(0, 0.7),
      Offset(rx * 1.12, 0.7),
      Paint()
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round
        ..shader = ui_gfx.Gradient.linear(
          Offset.zero,
          Offset(rx * 1.12, 0),
          [
            palette.frostHighlight.withValues(alpha: rimAlpha),
            palette.frostCrystal.withValues(alpha: rimAlpha * 0.50),
            palette.frostCrystal.withValues(alpha: 0.0),
          ],
          const [0.0, 0.45, 1.0],
        ),
    );
    canvas.drawLine(
      const Offset(0.7, 0),
      Offset(0.7, ry * 1.12),
      Paint()
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round
        ..shader = ui_gfx.Gradient.linear(
          Offset.zero,
          Offset(0, ry * 1.12),
          [
            palette.frostHighlight.withValues(alpha: rimAlpha),
            palette.frostCrystal.withValues(alpha: rimAlpha * 0.50),
            palette.frostCrystal.withValues(alpha: 0.0),
          ],
          const [0.0, 0.45, 1.0],
        ),
    );
  }
}

class _FrostCornerPainter extends CustomPainter {
  _FrostCornerPainter({
    required this.cache,
    required this.corner,
    required this.dpr,
    required this.palette,
    required this.config,
    required this.topBg,
    required this.accent,
    required this.scaleFactor,
  });

  final _FrostCornerRasterCache cache;
  final _FrostCorner corner;
  final double dpr;
  final _WinterPalette palette;
  final WinterConfig config;
  final Color topBg;
  final Color accent;
  final double scaleFactor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final img = cache.obtain(
      corner: corner,
      boxSize: size,
      dpr: dpr,
      palette: palette,
      config: config,
      topBg: topBg,
      accent: accent,
      scaleFactor: scaleFactor,
    );
    if (img == null) return;
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(covariant _FrostCornerPainter old) =>
      old.palette.dark != palette.dark ||
      old.config.intensity != config.intensity ||
      old.topBg != topBg ||
      old.accent != accent ||
      (old.scaleFactor - scaleFactor).abs() > 0.01 ||
      (old.dpr - dpr).abs() > 0.05;
}

class _Snowflake {
  _Snowflake({
    required this.x,
    required this.y,
    required this.radius,
    required this.vy,
    required this.driftAmp,
    required this.driftFreq,
    required this.phase,
    required this.depth,
    required this.alpha,
    required this.spin,
    required this.spinSpeed,
    required this.isCrystal,
  });

  double x;
  double y;
  double radius;
  double vy;
  double driftAmp;
  double driftFreq;
  double phase;
  double depth;
  double alpha;
  double spin;
  double spinSpeed;
  bool isCrystal;
}

class _SnowImpact {
  _SnowImpact({required this.x, required this.y, required this.radius});
  final double x;
  final double y;
  final double radius;
  double age = 0.0;
  static const double lifetime = 0.34;
}

class _SnowSimulation {
  _SnowSimulation() : _rng = _WinterRng(0x20261224);

  final _WinterRng _rng;
  final ChangeNotifier flakeSignal = ChangeNotifier();
  final ChangeNotifier driftSignal = ChangeNotifier();

  double _width = 0.0;
  double _bandHeight = 112.0;
  double _barHeight = 43.0;
  String _effectivePosition = 'top';
  WinterConfig _config = const WinterConfig();

  List<double> _baseProfile = const [];
  List<double> _backProfile = const [];
  List<double> _deposit = const [];
  List<({double xFrac, double yFrac, double phase, double size})> _glints =
      const [];
  final List<_Snowflake> _flakes = [];
  final List<_SnowImpact> _impacts = [];

  double _time = 0.0;
  double _driftPulseTimer = 0.0;
  double _driftNotifyTimer = 0.0;
  bool _driftDirty = true;

  // Cached snowdrift geometry so we never rebuild Paths unless deposits change.
  Path? _cachedBackPath;
  Path? _cachedFrontPath;
  Path? _cachedContourPath;
  Path? _cachedHighlightPath;

  double get width => _width;
  double get bandHeight => _bandHeight;
  double get barHeight => _barHeight;
  String get effectivePosition => _effectivePosition;
  List<({double xFrac, double yFrac, double phase, double size})> get glints =>
      _glints;
  List<_Snowflake> get flakes => _flakes;
  List<_SnowImpact> get impacts => _impacts;
  double get time => _time;

  Path? get backPath => _cachedBackPath;
  Path? get frontPath => _cachedFrontPath;
  Path? get contourPath => _cachedContourPath;
  Path? get highlightPath => _cachedHighlightPath;

  void configure({
    required double width,
    required double bandHeight,
    required double barHeight,
    required String effectivePosition,
    required WinterConfig config,
  }) {
    final widthChanged = (_width - width).abs() > 1.0;
    final bandChanged = (_bandHeight - bandHeight).abs() > 0.5;
    final barChanged = (_barHeight - barHeight).abs() > 0.5;
    final intensityChanged = _config.intensity != config.intensity;
    final posChanged = _effectivePosition != effectivePosition;

    _width = width;
    _bandHeight = bandHeight;
    _barHeight = barHeight;
    _effectivePosition = effectivePosition;
    _config = config;

    if (width <= 0 || bandHeight <= 0) return;

    if (_baseProfile.isEmpty || widthChanged || intensityChanged || posChanged) {
      _rebuildDriftProfiles();
      _rebuildDriftPaths();
    }
    if (_flakes.isEmpty ||
        widthChanged ||
        bandChanged ||
        barChanged ||
        intensityChanged ||
        posChanged) {
      _syncFlakeCount();
    }
  }

  void _rebuildDriftProfiles() {
    final width = _width;
    final bins = (width / 8.0).round().clamp(56, 220);
    final scale = _config.intensityScale;

    final prevDeposit = _deposit;
    final nextBase = List<double>.filled(bins, 0.0);
    final nextBack = List<double>.filled(bins, 0.0);
    final nextDeposit = List<double>.filled(bins, 0.0);

    final minH = 4.0 * scale;
    final spanH = 6.2 * scale;

    for (var i = 0; i < bins; i++) {
      final t = i / (bins - 1);
      final x = t * width;

      final leftFade = _smoothstep(0.0, 24.0, x);
      final rightFade = _smoothstep(0.0, 16.0, width - x);
      final taper = (0.34 + 0.66 * leftFade) * (0.48 + 0.52 * rightFade);

      final n =
          0.25 * _valueNoise1D(x / 180.0, 17) +
          0.28 * _valueNoise1D(x / 72.0, 53) +
          0.24 * _valueNoise1D(x / 29.0, 109) +
          0.14 * _valueNoise1D(x / 13.0, 211) +
          0.09 * _valueNoise1D(x / 6.5, 347);

      final nBack =
          0.30 * _valueNoise1D((x + 63.0) / 155.0, 79) +
          0.32 * _valueNoise1D((x + 29.0) / 58.0, 163) +
          0.24 * _valueNoise1D((x + 11.0) / 23.0, 271) +
          0.14 * _valueNoise1D((x + 5.0) / 10.5, 419);

      nextBase[i] = (minH + spanH * n) * taper;
      nextBack[i] = (minH * 0.96 + (spanH + 2.2 * scale) * nBack) * taper;

      if (prevDeposit.isNotEmpty) {
        final srcIdx = (t * (prevDeposit.length - 1)).round().clamp(
          0,
          prevDeposit.length - 1,
        );
        nextDeposit[i] = prevDeposit[srcIdx].clamp(0.0, 2.8 * scale);
      } else {
        nextDeposit[i] = 0.55 * scale * _valueNoise1D(x / 46.0, 521) * taper;
      }
    }

    _baseProfile = nextBase;
    _backProfile = nextBack;
    _deposit = nextDeposit;

    final glintRng = _WinterRng(0x88317);
    final glintCount = (width / 64.0).round().clamp(10, 24);
    _glints = List.generate(
      glintCount,
      (_) => (
        xFrac: glintRng.range(0.03, 0.97),
        yFrac: glintRng.range(0.20, 0.66),
        phase: glintRng.range(0.0, math.pi * 2),
        size: glintRng.range(0.75, 1.3),
      ),
    );
  }

  void _rebuildDriftPaths() {
    _driftDirty = false;
    final bins = _baseProfile.length;
    if (bins < 3 || _width <= 0) return;

    const stripH = 26.0;
    final dx = _width / (bins - 1);
    final isBar = _effectivePosition == 'bar';
    final anchorY = isBar ? stripH : 0.0;
    final dir = isBar ? -1.0 : 1.0;

    final backPath = Path()..moveTo(0, anchorY);
    final frontPath = Path()..moveTo(0, anchorY);
    final contourPath = Path();
    final hiPath = Path();

    double prevBx = 0, prevBy = 0;
    double prevFx = 0, prevFy = 0;
    double prevHx = 0, prevHy = 0;

    for (var i = 0; i < bins; i++) {
      final x = i * dx;
      final hf = _baseProfile[i] + _deposit[i];
      final hb = math.max(_backProfile[i] + _deposit[i] * 0.72, hf + 1.0);
      final by = anchorY + dir * hb;
      final fy = anchorY + dir * hf;
      final hy = anchorY + dir * math.max(0.0, hf - 1.25);

      if (i == 0) {
        backPath.lineTo(x, by);
        frontPath.lineTo(x, fy);
        contourPath.moveTo(x, fy);
        hiPath.moveTo(x, hy);
      } else {
        backPath.quadraticBezierTo(prevBx, prevBy, (prevBx + x) * 0.5, (prevBy + by) * 0.5);
        frontPath.quadraticBezierTo(prevFx, prevFy, (prevFx + x) * 0.5, (prevFy + fy) * 0.5);
        contourPath.quadraticBezierTo(prevFx, prevFy, (prevFx + x) * 0.5, (prevFy + fy) * 0.5);
        hiPath.quadraticBezierTo(prevHx, prevHy, (prevHx + x) * 0.5, (prevHy + hy) * 0.5);
      }
      prevBx = x;
      prevBy = by;
      prevFx = x;
      prevFy = fy;
      prevHx = x;
      prevHy = hy;
    }

    backPath
      ..lineTo(_width, prevBy)
      ..lineTo(_width, anchorY)
      ..close();
    frontPath
      ..lineTo(_width, prevFy)
      ..lineTo(_width, anchorY)
      ..close();
    contourPath.lineTo(_width, prevFy);
    hiPath.lineTo(_width, prevHy);

    _cachedBackPath = backPath;
    _cachedFrontPath = frontPath;
    _cachedContourPath = contourPath;
    _cachedHighlightPath = hiPath;
  }

  void _syncFlakeCount() {
    final widthFactor = (_width / 1100.0).clamp(0.55, 1.45);
    final target = switch (_config.intensity) {
      'light' => (18 * widthFactor).round().clamp(12, 26),
      'heavy' => (44 * widthFactor).round().clamp(28, 64),
      _ => (28 * widthFactor).round().clamp(18, 42),
    };
    while (_flakes.length > target) {
      _flakes.removeLast();
    }
    while (_flakes.length < target) {
      _flakes.add(_spawnFlake(randomY: true));
    }
  }

  _Snowflake _spawnFlake({required bool randomY}) {
    final depth = _rng.nextDouble();
    final radius = 1.05 + depth * 1.85;
    final vy = 15.0 + depth * 22.0;
    final maxY = math.max(12.0, _bandHeight - 4.0);
    final y = randomY ? _rng.range(0.0, maxY) : _rng.range(-8.0, 1.0);

    return _Snowflake(
      x: _rng.range(0.0, math.max(1.0, _width)),
      y: y,
      radius: radius,
      vy: vy,
      driftAmp: _rng.range(6.0, 17.0) * (0.55 + depth * 0.65),
      driftFreq: _rng.range(0.55, 1.35),
      phase: _rng.range(0.0, math.pi * 2),
      depth: depth,
      alpha: (0.42 + depth * 0.48).clamp(0.35, 0.92),
      spin: _rng.range(0.0, math.pi * 2),
      spinSpeed: _rng.range(-0.9, 0.9),
      isCrystal: depth > 0.78,
    );
  }

  double heightAt(double x) {
    if (_baseProfile.isEmpty || _width <= 0) return 0.0;
    final pos = (x / _width).clamp(0.0, 1.0) * (_baseProfile.length - 1);
    final i0 = pos.floor();
    final i1 = math.min(i0 + 1, _baseProfile.length - 1);
    final f = pos - i0;
    final h0 = _baseProfile[i0] + _deposit[i0];
    final h1 = _baseProfile[i1] + _deposit[i1];
    return h0 + (h1 - h0) * f;
  }

  void _addDeposit(double x, double amount) {
    if (_deposit.isEmpty || _width <= 0) return;
    final bins = _deposit.length;
    final center = ((x / _width).clamp(0.0, 1.0) * (bins - 1)).round();
    final cap = 3.0 * _config.intensityScale;
    const kernel = [0.22, 0.65, 1.0, 0.65, 0.22];
    for (var k = -2; k <= 2; k++) {
      final idx = center + k;
      if (idx < 1 || idx >= bins - 1) continue;
      final edgeX = (idx / (bins - 1)) * _width;
      final edgeFade = _smoothstep(0.0, 24.0, math.min(edgeX, _width - edgeX));
      _deposit[idx] = (_deposit[idx] + amount * kernel[k + 2] * edgeFade).clamp(
        0.0,
        cap,
      );
    }
    _driftDirty = true;
  }

  void _relaxDeposit(double dt) {
    final n = _deposit.length;
    if (n < 4) return;
    final smoothRate = (dt * 0.95).clamp(0.0, 0.22);
    final meltRate = (dt * 0.035).clamp(0.0, 0.05);
    for (var i = 1; i < n - 1; i++) {
      final avg = (_deposit[i - 1] + _deposit[i] * 2.0 + _deposit[i + 1]) * 0.25;
      _deposit[i] =
          (_deposit[i] + (avg - _deposit[i]) * smoothRate) * (1.0 - meltRate);
    }
    _driftDirty = true;
  }

  void step(double dt) {
    if (_width <= 0 || _bandHeight <= 0) return;
    final clampedDt = dt.clamp(0.0, 0.06);
    _time += clampedDt;

    final isBar = _effectivePosition == 'bar';
    final hasDrift = _config.snowdrift;

    for (var i = 0; i < _flakes.length; i++) {
      final f = _flakes[i];
      final sway = math.sin(_time * f.driftFreq + f.phase) * f.driftAmp;
      f.x += (sway + 4.2 * (0.4 + f.depth * 0.6)) * clampedDt;
      f.y += f.vy * clampedDt;
      f.spin += f.spinSpeed * clampedDt;

      if (f.x < -6.0) f.x += _width + 12.0;
      if (f.x > _width + 6.0) f.x -= _width + 12.0;

      if (isBar) {
        final surfaceY = _barHeight - (hasDrift ? heightAt(f.x) * 0.92 : 0.0);
        if (f.y >= surfaceY) {
          if (hasDrift) {
            _addDeposit(f.x, 0.28 + f.depth * 0.28);
            if (_impacts.length < 16) {
              _impacts.add(
                _SnowImpact(x: f.x, y: surfaceY, radius: f.radius * 1.4),
              );
            }
          }
          _flakes[i] = _spawnFlake(randomY: false);
        }
      } else if (f.y > _bandHeight + 6.0) {
        _flakes[i] = _spawnFlake(randomY: false);
      }
    }

    if (!isBar && hasDrift) {
      _driftPulseTimer += clampedDt;
      if (_driftPulseTimer >= 0.55) {
        _driftPulseTimer = 0.0;
        _addDeposit(_rng.range(16.0, math.max(18.0, _width - 16.0)), 0.20);
      }
    }

    for (var i = _impacts.length - 1; i >= 0; i--) {
      _impacts[i].age += clampedDt;
      if (_impacts[i].age >= _SnowImpact.lifetime) {
        _impacts.removeAt(i);
      }
    }

    // Repaint the tiny top snowfall band.
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    flakeSignal.notifyListeners();

    // Throttle snowdrift path rebuilds to ~7 Hz (huge GPU/CPU savings).
    if (hasDrift) {
      _driftNotifyTimer += clampedDt;
      if (_driftNotifyTimer >= 0.14) {
        _relaxDeposit(_driftNotifyTimer);
        _driftNotifyTimer = 0.0;
        if (_driftDirty) {
          _rebuildDriftPaths();
          // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
          driftSignal.notifyListeners();
        }
      }
    }
  }

  void dispose() {
    flakeSignal.dispose();
    driftSignal.dispose();
  }

  static double _smoothstep(double edge0, double edge1, double x) {
    final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  static double _hash1D(int n, int seed) {
    var x = (n * 374761393 + seed * 668265263) & 0x7fffffff;
    x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
    return ((x ^ (x >> 16)) & 0x7fffffff) / 0x7fffffff;
  }

  static double _valueNoise1D(double x, int seed) {
    final i = x.floor();
    final f = x - i;
    final u = f * f * (3.0 - 2.0 * f);
    final a = _hash1D(i, seed);
    final b = _hash1D(i + 1, seed);
    return a + (b - a) * u;
  }
}

// Paints ONLY the compact 26px top snowdrift strip — zero MaskFilter.blur,
// zero clipPath, cached Bezier paths, updated at <= 7 Hz.
class _SnowdriftPainter extends CustomPainter {
  _SnowdriftPainter({
    required this.simulation,
    required this.palette,
    required this.config,
    required this.effectivePosition,
  }) : super(repaint: simulation.driftSignal);

  final _SnowSimulation simulation;
  final _WinterPalette palette;
  final WinterConfig config;
  final String effectivePosition;

  @override
  void paint(Canvas canvas, Size size) {
    if (!config.snowdrift || size.isEmpty) return;
    final backPath = simulation.backPath;
    final frontPath = simulation.frontPath;
    final contourPath = simulation.contourPath;
    final hiPath = simulation.highlightPath;
    if (backPath == null ||
        frontPath == null ||
        contourPath == null ||
        hiPath == null) {
      return;
    }

    final isBar = effectivePosition == 'bar';
    final anchorY = isBar ? size.height : 0.0;
    final dir = isBar ? -1.0 : 1.0;
    final maxH = 14.0 * config.intensityScale;

    // 1. Soft depth halo via cheap wide translucent stroke (zero Gaussian blur pass).
    canvas.drawPath(
      contourPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = palette.snowShadow.withValues(alpha: palette.dark ? 0.14 : 0.15),
    );

    // 2. Secondary back snowbank ridge.
    canvas.drawPath(
      backPath,
      Paint()
        ..shader = ui_gfx.Gradient.linear(
          Offset(0, anchorY),
          Offset(0, anchorY + dir * maxH),
          [
            palette.snowMid.withValues(alpha: palette.dark ? 0.42 : 0.52),
            palette.snowBack.withValues(alpha: palette.dark ? 0.34 : 0.48),
          ],
        ),
    );

    // 3. Main powdery snowdrift fill.
    canvas.drawPath(
      frontPath,
      Paint()
        ..shader = ui_gfx.Gradient.linear(
          Offset(0, anchorY),
          Offset(0, anchorY + dir * maxH),
          [
            palette.snowCore.withValues(alpha: palette.dark ? 0.94 : 0.97),
            palette.snowMid.withValues(alpha: palette.dark ? 0.88 : 0.92),
            palette.snowEdgeFill.withValues(alpha: palette.dark ? 0.78 : 0.86),
          ],
          const [0.0, 0.56, 1.0],
        ),
    );

    // 4. Crisp Antigravity icy-blue outer contour stroke.
    canvas.drawPath(
      contourPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = palette.snowRim.withValues(alpha: palette.dark ? 0.68 : 0.84),
    );

    // 5. Delicate inner snow sheen without clipPath.
    canvas.drawPath(
      hiPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = palette.snowGlint.withValues(alpha: palette.dark ? 0.42 : 0.66),
    );

    // 6. Subtle static/gently-twinkling snow glints.
    final glintPaint = Paint()..style = PaintingStyle.fill;
    for (final g in simulation.glints) {
      final gx = g.xFrac * size.width;
      final h = simulation.heightAt(gx);
      if (h < 3.0) continue;
      final gy = anchorY + dir * (h * g.yFrac);
      final twinkle = 0.45 + 0.55 * math.sin(simulation.time * 1.6 + g.phase);
      glintPaint.color = palette.snowGlint.withValues(
        alpha: (palette.dark ? 0.56 : 0.80) * twinkle,
      );
      canvas.drawCircle(Offset(gx, gy), g.size, glintPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _SnowdriftPainter old) =>
      old.palette.dark != palette.dark ||
      old.config != config ||
      old.effectivePosition != effectivePosition;
}

// Paints ONLY the compact top snowfall band (<= 118px) at ~30fps with zero
// per-frame Paint/Path/Shader allocations — zero full-screen terminal overdraw.
class _SnowfallBandPainter extends CustomPainter {
  _SnowfallBandPainter({
    required this.simulation,
    required this.palette,
    required this.config,
    required this.effectivePosition,
  }) : super(repaint: simulation.flakeSignal);

  final _SnowSimulation simulation;
  final _WinterPalette palette;
  final WinterConfig config;
  final String effectivePosition;

  final Paint _glowPaint = Paint()..style = PaintingStyle.fill;
  final Paint _corePaint = Paint()..style = PaintingStyle.fill;
  final Paint _centerPaint = Paint()..style = PaintingStyle.fill;
  final Paint _crystalPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 0.65;
  final Paint _impactPaint = Paint()..style = PaintingStyle.fill;

  @override
  void paint(Canvas canvas, Size size) {
    if (!config.snowfall || size.isEmpty) return;
    final isBar = effectivePosition == 'bar';
    final isDark = palette.dark;

    for (final f in simulation.flakes) {
      if (f.y < -5.0 || f.y > size.height + 5.0) continue;
      final topFade = (f.y / 9.0).clamp(0.0, 1.0);
      final bottomFade = isBar
          ? 1.0
          : ((size.height - f.y) / 48.0).clamp(0.0, 1.0);
      final a = (f.alpha * topFade * bottomFade).clamp(0.0, 0.92);
      if (a < 0.02) continue;

      final pos = Offset(f.x, f.y);
      _glowPaint.color = palette.flakeGlow.withValues(
        alpha: a * (isDark ? 0.24 : 0.22),
      );
      canvas.drawCircle(pos, f.radius * (isDark ? 1.9 : 1.7), _glowPaint);

      _corePaint.color = palette.flakeCore.withValues(
        alpha: a * (isDark ? 0.88 : 0.84),
      );
      canvas.drawCircle(pos, f.radius, _corePaint);

      if (isDark) {
        _centerPaint.color = palette.flakeCenter.withValues(alpha: a * 0.90);
        canvas.drawCircle(pos, f.radius * 0.50, _centerPaint);
      }

      if (f.isCrystal && f.radius >= 2.35) {
        final arm = f.radius * 1.40;
        _crystalPaint.color = (isDark ? palette.flakeCenter : palette.flakeCore)
            .withValues(alpha: a * (isDark ? 0.50 : 0.42));
        for (var k = 0; k < 3; k++) {
          final theta = f.spin + k * (math.pi / 3);
          final dx = math.cos(theta) * arm;
          final dy = math.sin(theta) * arm;
          canvas.drawLine(
            Offset(f.x - dx, f.y - dy),
            Offset(f.x + dx, f.y + dy),
            _crystalPaint,
          );
        }
      }
    }

    if (config.snowdrift && simulation.impacts.isNotEmpty) {
      for (final imp in simulation.impacts) {
        final t = (imp.age / _SnowImpact.lifetime).clamp(0.0, 1.0);
        final alpha = (1.0 - t) * (1.0 - t) * (isDark ? 0.45 : 0.55);
        final r = imp.radius * (0.7 + t * 1.25);
        _impactPaint.color = palette.snowGlint.withValues(alpha: alpha);
        canvas.drawCircle(Offset(imp.x, imp.y), r, _impactPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SnowfallBandPainter old) =>
      old.palette.dark != palette.dark ||
      old.config != config ||
      old.effectivePosition != effectivePosition;
}

class WinterOverlay extends StatefulWidget {
  const WinterOverlay({
    super.key,
    required this.config,
    required this.dark,
    required this.topBg,
    required this.accent,
    required this.barHeight,
    required this.maximized,
    required this.supportsOutsideCrown,
  });

  final WinterConfig config;
  final bool dark;
  final Color topBg;
  final Color accent;
  final double barHeight;
  final bool maximized;
  final bool supportsOutsideCrown;

  @override
  State<WinterOverlay> createState() => _WinterOverlayState();
}

class _WinterOverlayState extends State<WinterOverlay>
    with TickerProviderStateMixin {
  final _FrostCornerRasterCache _frostCache = _FrostCornerRasterCache();
  final _SnowSimulation _simulation = _SnowSimulation();
  Ticker? _ticker;
  Duration _lastTick = Duration.zero;
  double _accumDt = 0.0;
  String _lastCrownSignature = '';
  bool _crownEverEnabled = false;

  static const double _targetStepSec = 1.0 / 30.0;

  bool get _useExternalCrown =>
      widget.supportsOutsideCrown &&
      widget.config.enabled &&
      widget.config.snowPosition == 'outside' &&
      !widget.maximized &&
      (widget.config.snowdrift || widget.config.snowfall);

  // When external crown is active, internal snow/drift doesn't need to render.
  // When maximized in 'outside' mode, gracefully fall back to inside 'top'.
  String get _effectiveInternalPosition =>
      widget.config.snowPosition == 'bar' ? 'bar' : 'top';

  bool get _showInternalSnowdrift =>
      widget.config.enabled && widget.config.snowdrift && !_useExternalCrown;

  bool get _showInternalSnowfall =>
      widget.config.enabled && widget.config.snowfall && !_useExternalCrown;

  @override
  void initState() {
    super.initState();
    _syncNativeCrown();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant WinterOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncNativeCrown();
    _syncTicker();
  }

  void _syncNativeCrown() {
    if (!widget.supportsOutsideCrown) return;
    final enableCrown =
        widget.config.enabled &&
        widget.config.snowPosition == 'outside' &&
        !widget.maximized &&
        (widget.config.snowdrift || widget.config.snowfall);
    if (!enableCrown && !_crownEverEnabled) return;
    final sig =
        '$enableCrown|${widget.config.snowfall}|${widget.config.snowdrift}|'
        '${widget.dark}|${widget.config.intensity}';
    if (sig == _lastCrownSignature) return;
    _lastCrownSignature = sig;
    if (enableCrown) _crownEverEnabled = true;
    unawaited(
      platform
          .invokeMethod<void>('setWinterCrown', {
            'enabled': enableCrown,
            'snowfall': widget.config.snowfall,
            'snowdrift': widget.config.snowdrift,
            'dark': widget.dark,
            'intensity': widget.config.intensity,
          })
          .catchError((Object _) {}),
    );
  }

  void _syncTicker() {
    if (_showInternalSnowfall) {
      if (_ticker == null) {
        _lastTick = Duration.zero;
        _accumDt = 0.0;
        _ticker = createTicker(_onTick)..start();
      } else if (!_ticker!.isActive) {
        _lastTick = Duration.zero;
        _accumDt = 0.0;
        _ticker!.start();
      }
    } else if (_ticker?.isActive == true) {
      _ticker!.stop();
      _lastTick = Duration.zero;
      _accumDt = 0.0;
    }
  }

  void _onTick(Duration elapsed) {
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }
    final dt = (elapsed - _lastTick).inMicroseconds / 1000000.0;
    _lastTick = elapsed;
    if (dt <= 0) return;
    _accumDt += dt.clamp(0.0, 0.05);
    if (_accumDt >= _targetStepSec) {
      final step = _accumDt;
      _accumDt = 0.0;
      _simulation.step(step);
    }
  }

  @override
  void dispose() {
    if (widget.supportsOutsideCrown && _lastCrownSignature.startsWith('true|')) {
      unawaited(
        platform
            .invokeMethod<void>('setWinterCrown', {'enabled': false})
            .catchError((Object _) {}),
      );
    }
    _ticker?.dispose();
    _frostCache.dispose();
    _simulation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.config.active) return const SizedBox.shrink();

    final showFrost = widget.config.frost;
    final showDrift = _showInternalSnowdrift;
    final showFlakes = _showInternalSnowfall;
    if (!showFrost && !showDrift && !showFlakes) {
      return const SizedBox.shrink();
    }

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final palette = _WinterPalette.resolve(
      dark: widget.dark,
      topBg: widget.topBg,
      accent: widget.accent,
    );

    return IgnorePointer(
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (_, box) {
            final winSize = box.biggest;
            if (winSize.width < 40 || winSize.height < 40) {
              return const SizedBox.shrink();
            }

            final minDim = math.min(winSize.width, winSize.height);
            final responsive = (minDim / 680.0).clamp(0.56, 1.15);
            final frostScale = widget.config.intensityScale * responsive;

            final effectivePos = _effectiveInternalPosition;
            final isBar = effectivePos == 'bar';
            final bandHeight = isBar
                ? widget.barHeight
                : math.min(winSize.height, widget.barHeight + 74.0);

            if (showDrift || showFlakes) {
              _simulation.configure(
                width: winSize.width,
                bandHeight: bandHeight,
                barHeight: widget.barHeight,
                effectivePosition: effectivePos,
                config: widget.config,
              );
            }

            Widget cornerWidget(_FrostCorner corner) {
              final cSize = _FrostCornerRasterCache.cornerBoxSize(
                corner,
                winSize,
                frostScale,
              );
              final paint = RepaintBoundary(
                child: SizedBox(
                  width: cSize.width,
                  height: cSize.height,
                  child: CustomPaint(
                    painter: _FrostCornerPainter(
                      cache: _frostCache,
                      corner: corner,
                      dpr: dpr,
                      palette: palette,
                      config: widget.config,
                      topBg: widget.topBg,
                      accent: widget.accent,
                      scaleFactor: frostScale,
                    ),
                  ),
                ),
              );
              return switch (corner) {
                _FrostCorner.topRight => Positioned(top: 0, right: 0, child: paint),
                _FrostCorner.bottomRight => Positioned(
                  bottom: 0,
                  right: 0,
                  child: paint,
                ),
                _FrostCorner.bottomLeft => Positioned(
                  bottom: 0,
                  left: 0,
                  child: paint,
                ),
              };
            }

            return Stack(
              fit: StackFit.expand,
              children: [
                if (showFrost) ...[
                  KeyedSubtree(
                    key: const ValueKey('winter-frost-layer'),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        cornerWidget(_FrostCorner.topRight),
                        cornerWidget(_FrostCorner.bottomRight),
                        cornerWidget(_FrostCorner.bottomLeft),
                      ],
                    ),
                  ),
                ],
                if (showFlakes)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: bandHeight,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const ValueKey('winter-snowfall-layer'),
                        painter: _SnowfallBandPainter(
                          simulation: _simulation,
                          palette: palette,
                          config: widget.config,
                          effectivePosition: effectivePos,
                        ),
                      ),
                    ),
                  ),
                if (showDrift)
                  Positioned(
                    top: isBar ? math.max(0.0, widget.barHeight - 26.0) : 0.0,
                    left: 0,
                    right: 0,
                    height: 26.0,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const ValueKey('winter-snow-layer'),
                        painter: _SnowdriftPainter(
                          simulation: _simulation,
                          palette: palette,
                          config: widget.config,
                          effectivePosition: effectivePos,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
