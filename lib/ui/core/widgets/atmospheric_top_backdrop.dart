import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Shared subtle Mekong Teal atmospheric wash fading smoothly into Warm Ivory
/// (`AppColors.paper`), with an optional warm saffron-cream bloom.
class AtmosphericTopBackdrop extends StatelessWidget {
  const AtmosphericTopBackdrop({super.key, this.showSaffronBloom = false});

  final bool showSaffronBloom;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _AtmosphericTopBackdropPainter(
          showSaffronBloom: showSaffronBloom,
        ),
      ),
    );
  }
}

class _AtmosphericTopBackdropPainter extends CustomPainter {
  const _AtmosphericTopBackdropPainter({required this.showSaffronBloom});

  final bool showSaffronBloom;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = AppColors.paper);

    final topWash = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.24, 0.44],
        colors: [Color(0xFFD6F1EA), Color(0xFFEDF8F4), AppColors.paper],
      ).createShader(rect);
    canvas.drawRect(rect, topWash);

    final arcPath = Path()
      ..moveTo(0, size.height * 0.16)
      ..quadraticBezierTo(
        size.width * 0.45,
        size.height * 0.24,
        size.width,
        size.height * 0.12,
      )
      ..lineTo(size.width, 0)
      ..lineTo(0, 0)
      ..close();
    canvas.drawPath(
      arcPath,
      Paint()..color = AppColors.tealSoft.withValues(alpha: 0.45),
    );

    if (showSaffronBloom) {
      final saffronBloom = Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.65, -0.08),
          radius: 0.8,
          colors: [
            const Color(0xFFFCEBD0).withValues(alpha: 0.55),
            AppColors.paper.withValues(alpha: 0.0),
          ],
        ).createShader(rect);
      canvas.drawRect(rect, saffronBloom);
    }
  }

  @override
  bool shouldRepaint(covariant _AtmosphericTopBackdropPainter oldDelegate) =>
      oldDelegate.showSaffronBloom != showSaffronBloom;
}
