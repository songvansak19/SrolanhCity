import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';

/// Subtle, continuous 60fps Khmer + JAKI atmospheric background for [WelcomePage].
///
/// Renders slow-drifting pastel waves, a soft Phnom Penh horizon silhouette
/// (Independence Monument + sugar palms), and gentle floating civic map pins
/// using the exact carousel color palette (`#DFF4EE`, `#FCEBD0`, `#DDF0F2`).
/// Automatically freezes at a calm static frame under reduced motion or widget
/// tests so `pumpAndSettle()` never hangs.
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
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _WelcomeKhmerBackdropPainter(phase: _controller.value),
            isComplex: true,
            willChange: _controller.isAnimating,
          );
        },
      ),
    );
  }
}

class _WelcomeKhmerBackdropPainter extends CustomPainter {
  const _WelcomeKhmerBackdropPainter({required this.phase});

  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final theta = phase * math.pi * 2;

    // Warm Ivory base + soft atmospheric mint/saffron radial washes.
    canvas.drawRect(rect, Paint()..color = AppColors.paper);

    final topGlow = Paint()
      ..shader = RadialGradient(
        center: Alignment(
          -0.35 + (math.sin(theta) * 0.12),
          -0.85 + (math.cos(theta) * 0.06),
        ),
        radius: 1.05,
        colors: [
          const Color(0xFFDFF4EE).withValues(alpha: 0.78),
          AppColors.paper.withValues(alpha: 0.0),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, topGlow);

    final bottomGlow = Paint()
      ..shader = RadialGradient(
        center: Alignment(
          0.45 - (math.sin(theta) * 0.12),
          0.88 + (math.cos(theta) * 0.05),
        ),
        radius: 1.0,
        colors: [
          const Color(0xFFFCEBD0).withValues(alpha: 0.72),
          AppColors.paper.withValues(alpha: 0.0),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, bottomGlow);

    // Subtle drifting clouds in the upper sky.
    _drawCloud(
      canvas,
      Offset(
        ((size.width * 0.18 + phase * size.width * 0.35) % (size.width + 120)) -
            60,
        size.height * 0.13,
      ),
      width: 84,
      color: Colors.white.withValues(alpha: 0.7),
    );
    _drawCloud(
      canvas,
      Offset(
        ((size.width * 0.68 + phase * size.width * 0.22) % (size.width + 140)) -
            70,
        size.height * 0.21,
      ),
      width: 66,
      color: const Color(0xFFDDF0F2).withValues(alpha: 0.55),
    );

    // Low-opacity Phnom Penh horizon silhouette (Independence Monument + palms)
    // placed in the lower-middle band so foreground text keeps high contrast.
    final horizonY = size.height * 0.74;
    _drawMonumentSilhouette(
      canvas,
      centerX: size.width * 0.16,
      baseY: horizonY,
      scale: (size.width / 390).clamp(0.85, 1.25),
      color: AppColors.teal.withValues(alpha: 0.09),
    );
    _drawPalmSilhouette(
      canvas,
      base: Offset(size.width * 0.87, horizonY + 8),
      height: 74,
      sway: math.sin(theta) * 3.2,
      color: AppColors.teal.withValues(alpha: 0.09),
    );
    _drawPalmSilhouette(
      canvas,
      base: Offset(size.width * 0.78, horizonY + 12),
      height: 52,
      sway: math.cos(theta) * 2.4,
      color: AppColors.saffron.withValues(alpha: 0.14),
    );

    // Layered drifting pastel waves matching carousel palette.
    _drawWave(
      canvas,
      size,
      baseY: size.height * 0.75,
      amplitude: 16,
      phaseShift: theta,
      color: const Color(0xFFDDF0F2).withValues(alpha: 0.55),
    );
    _drawWave(
      canvas,
      size,
      baseY: size.height * 0.81,
      amplitude: 13,
      phaseShift: -theta + 1.6,
      color: const Color(0xFFDFF4EE).withValues(alpha: 0.62),
    );
    _drawWave(
      canvas,
      size,
      baseY: size.height * 0.88,
      amplitude: 11,
      phaseShift: theta * 1.1 + 3.1,
      color: const Color(0xFFFCEBD0).withValues(alpha: 0.58),
    );

    // Gentle floating civic map pins along outer margins (never behind text).
    _drawFloatingPin(
      canvas,
      Offset(size.width * 0.11, size.height * 0.34 + math.sin(theta) * 7),
      radius: 10,
      fillColor: AppColors.teal.withValues(alpha: 0.16),
      dotColor: AppColors.saffron.withValues(alpha: 0.45),
    );
    _drawFloatingPin(
      canvas,
      Offset(
        size.width * 0.89,
        size.height * 0.44 + math.cos(theta + 1.2) * 8,
      ),
      radius: 9,
      fillColor: AppColors.saffron.withValues(alpha: 0.22),
      dotColor: AppColors.teal.withValues(alpha: 0.35),
    );
    _drawFloatingPin(
      canvas,
      Offset(
        size.width * 0.14,
        size.height * 0.61 + math.sin(theta + 2.4) * 6,
      ),
      radius: 8,
      fillColor: AppColors.teal.withValues(alpha: 0.13),
      dotColor: Colors.white.withValues(alpha: 0.6),
    );
  }

  void _drawWave(
    Canvas canvas,
    Size size, {
    required double baseY,
    required double amplitude,
    required double phaseShift,
    required Color color,
  }) {
    final path = Path()..moveTo(0, baseY);
    const steps = 28;
    for (var i = 0; i <= steps; i++) {
      final x = (i / steps) * size.width;
      final y =
          baseY +
          math.sin((i / steps) * math.pi * 2.2 + phaseShift) * amplitude;
      path.lineTo(x, y);
    }
    path
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _drawCloud(
    Canvas canvas,
    Offset center, {
    required double width,
    required Color color,
  }) {
    final paint = Paint()..color = color;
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
    required Color color,
  }) {
    final paint = Paint()..color = color;
    // Stepped Khmer lotus monument silhouette
    final tiers = [
      (w: 44.0 * scale, h: 10.0 * scale, y: baseY - 10 * scale),
      (w: 28.0 * scale, h: 24.0 * scale, y: baseY - 34 * scale),
      (w: 36.0 * scale, h: 10.0 * scale, y: baseY - 44 * scale),
      (w: 30.0 * scale, h: 10.0 * scale, y: baseY - 54 * scale),
      (w: 22.0 * scale, h: 10.0 * scale, y: baseY - 64 * scale),
      (w: 14.0 * scale, h: 10.0 * scale, y: baseY - 74 * scale),
      (w: 5.0 * scale, h: 12.0 * scale, y: baseY - 86 * scale),
    ];
    for (final t in tiers) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(centerX - t.w / 2, t.y, t.w, t.h),
          Radius.circular(2 * scale),
        ),
        paint,
      );
    }
  }

  void _drawPalmSilhouette(
    Canvas canvas, {
    required Offset base,
    required double height,
    required double sway,
    required Color color,
  }) {
    final trunkPaint = Paint()
      ..color = color
      ..strokeWidth = 3.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final top = Offset(base.dx + sway, base.dy - height);
    final trunk = Path()
      ..moveTo(base.dx, base.dy)
      ..quadraticBezierTo(
        base.dx + sway * 0.5,
        base.dy - height * 0.5,
        top.dx,
        top.dy,
      );
    canvas.drawPath(trunk, trunkPaint);

    final frondPaint = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const angles = [-2.5, -1.9, -1.1, -0.4, 0.3];
    for (final a in angles) {
      final tip = Offset(
        top.dx + math.cos(a) * (height * 0.32),
        top.dy + math.sin(a) * (height * 0.25) + 6,
      );
      canvas.drawLine(top, tip, frondPaint);
    }
  }

  void _drawFloatingPin(
    Canvas canvas,
    Offset center, {
    required double radius,
    required Color fillColor,
    required Color dotColor,
  }) {
    final pinPaint = Paint()..color = fillColor;
    final path = Path()
      ..addOval(Rect.fromCircle(center: center, radius: radius))
      ..moveTo(center.dx - radius * 0.65, center.dy + radius * 0.5)
      ..lineTo(center.dx, center.dy + radius * 1.65)
      ..lineTo(center.dx + radius * 0.65, center.dy + radius * 0.5)
      ..close();
    canvas.drawPath(path, pinPaint);
    canvas.drawCircle(center, radius * 0.38, Paint()..color = dotColor);
  }

  @override
  bool shouldRepaint(covariant _WelcomeKhmerBackdropPainter oldDelegate) =>
      oldDelegate.phase != phase;
}
