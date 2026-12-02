import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';

/// Seamless, zero-rebuild 60fps Khmer + JAKI atmospheric background for [WelcomePage].
///
/// Uses `CustomPainter(repaint: animation)` with integer-harmonic waves,
/// smooth cubic Bézier Mekong ribbons, filled curved-frond Khmer sugar palms,
/// an arched Independence Monument silhouette, seamless edge-to-edge clouds,
/// and subtle rising dawn light motes. Freezes cleanly at `phase = 0.25` under
/// reduced motion or widget tests so `pumpAndSettle()` never hangs.
class WelcomeKhmerBackdrop extends StatefulWidget {
  const WelcomeKhmerBackdrop({super.key, this.forceAnimateForTest = false});

  /// Enables continuous ticker animation even under `WidgetTester` for
  /// explicit motion tests.
  final bool forceAnimateForTest;

  @override
  State<WelcomeKhmerBackdrop> createState() => _WelcomeKhmerBackdropState();
}

class _WelcomeKhmerBackdropState extends State<WelcomeKhmerBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isTestBinding = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('Test');
    final shouldAnimate =
        !disableAnimations && (!isTestBinding || widget.forceAnimateForTest);

    if (shouldAnimate) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      if (_controller.isAnimating) {
        _controller.stop();
      }
      _controller.value = 0.25;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _WelcomeKhmerBackdropPainter(animation: _controller),
        isComplex: true,
        willChange: _controller.isAnimating,
      ),
    );
  }
}

class _WelcomeKhmerBackdropPainter extends CustomPainter {
  _WelcomeKhmerBackdropPainter({required Animation<double> animation})
    : _animation = animation,
      super(repaint: animation);

  final Animation<double> _animation;

  final Paint _basePaint = Paint()..color = AppColors.paper;
  final Paint _cloudPaintA = Paint()
    ..color = Colors.white.withValues(alpha: 0.78);
  final Paint _cloudPaintB = Paint()
    ..color = const Color(0xFFDDF0F2).withValues(alpha: 0.62);
  final Paint _monumentPaint = Paint()
    ..color = AppColors.teal.withValues(alpha: 0.11);
  final Paint _monumentPortalPaint = Paint()
    ..color = AppColors.paper.withValues(alpha: 0.72);
  final Paint _palmTealPaint = Paint()
    ..color = AppColors.teal.withValues(alpha: 0.11);
  final Paint _palmSaffronPaint = Paint()
    ..color = AppColors.saffron.withValues(alpha: 0.16);
  final Paint _wavePaintSky = Paint()
    ..color = const Color(0xFFDDF0F2).withValues(alpha: 0.62);
  final Paint _wavePaintMint = Paint()
    ..color = const Color(0xFFDFF4EE).withValues(alpha: 0.72);
  final Paint _wavePaintSaffron = Paint()
    ..color = const Color(0xFFFCEBD0).withValues(alpha: 0.68);
  final Paint _moteTealPaint = Paint()
    ..color = AppColors.teal.withValues(alpha: 0.16);
  final Paint _moteSaffronPaint = Paint()
    ..color = AppColors.saffron.withValues(alpha: 0.28);
  final Paint _haloPaint = Paint()
    ..color = Colors.white.withValues(alpha: 0.45);

  Size? _cachedGlowSize;
  Shader? _mintGlowShader;
  Shader? _saffronGlowShader;

  void _ensureGlowShaders(Size size) {
    if (_cachedGlowSize == size &&
        _mintGlowShader != null &&
        _saffronGlowShader != null) {
      return;
    }
    _cachedGlowSize = size;
    final glowRect = Rect.fromCircle(
      center: Offset.zero,
      radius: size.longestSide * 0.62,
    );
    _mintGlowShader = RadialGradient(
      colors: [
        const Color(0xFFDFF4EE).withValues(alpha: 0.85),
        AppColors.paper.withValues(alpha: 0.0),
      ],
    ).createShader(glowRect);
    _saffronGlowShader = RadialGradient(
      colors: [
        const Color(0xFFFCEBD0).withValues(alpha: 0.78),
        AppColors.paper.withValues(alpha: 0.0),
      ],
    ).createShader(glowRect);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final phase = _animation.value;
    final theta = phase * math.pi * 2;
    final rect = Offset.zero & size;

    canvas.drawRect(rect, _basePaint);
    _ensureGlowShaders(size);

    // 1. Pre-built radial atmospheric glows translated smoothly (zero shader allocs/frame).
    final glowRadius = size.longestSide * 0.62;
    canvas.save();
    canvas.translate(
      size.width * 0.28 + math.sin(theta) * 28,
      size.height * 0.14 + math.cos(theta) * 16,
    );
    canvas.drawCircle(
      Offset.zero,
      glowRadius,
      Paint()..shader = _mintGlowShader,
    );
    canvas.restore();

    canvas.save();
    canvas.translate(
      size.width * 0.78 - math.sin(theta) * 28,
      size.height * 0.84 + math.cos(theta) * 14,
    );
    canvas.drawCircle(
      Offset.zero,
      glowRadius,
      Paint()..shader = _saffronGlowShader,
    );
    canvas.restore();

    // Subtle breathing halo behind the center logo crest.
    final haloRadius =
        (size.width * 0.28).clamp(90.0, 140.0) * (1.0 + math.sin(theta) * 0.04);
    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.31),
      haloRadius,
      _haloPaint,
    );

    // 2. Seamless full-span drifting clouds (exact loop at phase 0.0 == 1.0).
    final cloudSpan = size.width + 200;
    _drawCloud(
      canvas,
      Offset(
        ((size.width * 0.18 + phase * cloudSpan) % cloudSpan) - 100,
        size.height * 0.12 + math.sin(theta) * 3,
      ),
      width: 90,
      paint: _cloudPaintA,
    );
    _drawCloud(
      canvas,
      Offset(
        ((size.width * 0.72 + phase * cloudSpan) % cloudSpan) - 100,
        size.height * 0.19 + math.cos(theta) * 3,
      ),
      width: 68,
      paint: _cloudPaintB,
    );

    // 3. Refined curved-eave Independence Monument & filled Khmer sugar palms.
    final horizonY = size.height * 0.76;
    final scale = (size.width / 390).clamp(0.85, 1.25);
    _drawMonumentSilhouette(
      canvas,
      centerX: size.width * 0.16,
      baseY: horizonY,
      scale: scale,
    );
    _drawFilledPalm(
      canvas,
      base: Offset(size.width * 0.88, horizonY + 12),
      height: 84 * scale,
      sway: math.sin(theta) * 3.4 + math.sin(theta * 2) * 1.1,
      paint: _palmTealPaint,
    );
    _drawFilledPalm(
      canvas,
      base: Offset(size.width * 0.79, horizonY + 16),
      height: 58 * scale,
      sway: math.cos(theta) * 2.5 + math.sin(theta * 2) * 0.8,
      paint: _palmSaffronPaint,
    );

    // 4. Smooth cubic Bezier Mekong pastel river ribbons (integer harmonics).
    _drawBezierWave(
      canvas,
      size,
      baseY: size.height * 0.76,
      amp1: math.sin(theta) * 14,
      amp2: math.cos(theta) * 12,
      paint: _wavePaintSky,
    );
    _drawBezierWave(
      canvas,
      size,
      baseY: size.height * 0.82,
      amp1: math.cos(theta + 1.2) * 13,
      amp2: -math.sin(theta + 0.6) * 11,
      paint: _wavePaintMint,
    );
    _drawBezierWave(
      canvas,
      size,
      baseY: size.height * 0.89,
      amp1: -math.sin(theta * 2) * 8,
      amp2: math.cos(theta) * 10,
      paint: _wavePaintSaffron,
    );

    // 5. Whisper-subtle rising dawn bokeh motes along outer margins.
    _drawMote(
      canvas,
      Offset(
        size.width * 0.10 + math.sin(theta) * 5,
        size.height * 0.36 + math.cos(theta) * 8,
      ),
      radius: 4.5,
      paint: _moteTealPaint,
    );
    _drawMote(
      canvas,
      Offset(
        size.width * 0.90 + math.cos(theta) * 6,
        size.height * 0.43 + math.sin(theta * 2) * 6,
      ),
      radius: 5.5,
      paint: _moteSaffronPaint,
    );
    _drawMote(
      canvas,
      Offset(
        size.width * 0.14 + math.cos(theta) * 4,
        size.height * 0.59 + math.sin(theta) * 7,
      ),
      radius: 3.8,
      paint: _moteSaffronPaint,
    );
    _drawMote(
      canvas,
      Offset(
        size.width * 0.86 + math.sin(theta) * 4,
        size.height * 0.29 + math.cos(theta * 2) * 5,
      ),
      radius: 4.0,
      paint: _moteTealPaint,
    );
  }

  void _drawBezierWave(
    Canvas canvas,
    Size size, {
    required double baseY,
    required double amp1,
    required double amp2,
    required Paint paint,
  }) {
    final path = Path()
      ..moveTo(0, baseY + amp1 * 0.4)
      ..cubicTo(
        size.width * 0.30,
        baseY - amp1 - 12,
        size.width * 0.68,
        baseY + amp2 + 12,
        size.width,
        baseY - amp2 * 0.35,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  void _drawCloud(
    Canvas canvas,
    Offset center, {
    required double width,
    required Paint paint,
  }) {
    final h = width * 0.32;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: width, height: h),
        Radius.circular(h / 2),
      ),
      paint,
    );
    canvas.drawCircle(
      Offset(center.dx - width * 0.16, center.dy - h * 0.35),
      h * 0.52,
      paint,
    );
    canvas.drawCircle(
      Offset(center.dx + width * 0.14, center.dy - h * 0.28),
      h * 0.44,
      paint,
    );
  }

  void _drawMonumentSilhouette(
    Canvas canvas, {
    required double centerX,
    required double baseY,
    required double scale,
  }) {
    // Stepped Independence Monument base + curved lotus-eave tiers + portal.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          centerX - 24 * scale,
          baseY - 10 * scale,
          48 * scale,
          10 * scale,
        ),
        Radius.circular(2 * scale),
      ),
      _monumentPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(
        centerX - 15 * scale,
        baseY - 36 * scale,
        30 * scale,
        26 * scale,
      ),
      _monumentPaint,
    );
    // Arched inner portal
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          centerX - 4.5 * scale,
          baseY - 26 * scale,
          9 * scale,
          16 * scale,
        ),
        Radius.circular(3 * scale),
      ),
      _monumentPortalPaint,
    );

    // 4 curved-eave lotus tiers rising to a spire
    const tierWidths = [38.0, 31.0, 24.0, 16.0];
    for (var i = 0; i < tierWidths.length; i++) {
      final w = tierWidths[i] * scale;
      final bottom = baseY - (36 + i * 10) * scale;
      final top = bottom - 9 * scale;
      final path = Path()
        ..moveTo(centerX - w / 2, bottom)
        ..quadraticBezierTo(
          centerX - w * 0.42,
          top,
          centerX - w * 0.28,
          top,
        )
        ..lineTo(centerX + w * 0.28, top)
        ..quadraticBezierTo(
          centerX + w * 0.42,
          top,
          centerX + w / 2,
          bottom,
        )
        ..close();
      canvas.drawPath(path, _monumentPaint);
    }

    // Lotus spire pinnacle
    final spire = Path()
      ..moveTo(centerX - 4 * scale, baseY - 76 * scale)
      ..lineTo(centerX, baseY - 92 * scale)
      ..lineTo(centerX + 4 * scale, baseY - 76 * scale)
      ..close();
    canvas.drawPath(spire, _monumentPaint);
  }

  void _drawFilledPalm(
    Canvas canvas, {
    required Offset base,
    required double height,
    required double sway,
    required Paint paint,
  }) {
    final top = Offset(base.dx + sway, base.dy - height);
    // Tapered curved trunk
    final trunk = Path()
      ..moveTo(base.dx - 3.2, base.dy)
      ..quadraticBezierTo(
        base.dx + sway * 0.45 - 2.0,
        base.dy - height * 0.5,
        top.dx - 1.2,
        top.dy,
      )
      ..lineTo(top.dx + 1.2, top.dy)
      ..quadraticBezierTo(
        base.dx + sway * 0.45 + 2.0,
        base.dy - height * 0.5,
        base.dx + 3.2,
        base.dy,
      )
      ..close();
    canvas.drawPath(trunk, paint);

    // Filled curved palm blades
    const angles = [-2.65, -2.0, -1.25, -0.45, 0.25];
    for (final a in angles) {
      final len = height * 0.34;
      final tip = Offset(
        top.dx + math.cos(a) * len + sway * 0.25,
        top.dy + math.sin(a) * (len * 0.72) + 7,
      );
      final mid = Offset(
        (top.dx + tip.dx) * 0.5,
        (top.dy + tip.dy) * 0.5 - 5,
      );
      final blade = Path()
        ..moveTo(top.dx, top.dy)
        ..quadraticBezierTo(mid.dx, mid.dy - 4, tip.dx, tip.dy)
        ..quadraticBezierTo(mid.dx, mid.dy + 3, top.dx, top.dy)
        ..close();
      canvas.drawPath(blade, paint);
    }
  }

  void _drawMote(
    Canvas canvas,
    Offset center, {
    required double radius,
    required Paint paint,
  }) {
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(covariant _WelcomeKhmerBackdropPainter oldDelegate) =>
      oldDelegate._animation != _animation;
}
