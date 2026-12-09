import 'package:material_ui/material_ui.dart';

/// Fades the start and/or end edges of a scrollable widget so users can tell
/// at a glance that more content is available off-screen.
class EdgeFade extends StatelessWidget {
  const EdgeFade({
    super.key,
    required this.child,
    this.axis = Axis.horizontal,
    this.fadeStart = false,
    this.fadeEnd = true,
    this.fadeFraction = 0.12,
  });

  final Widget child;
  final Axis axis;
  final bool fadeStart;
  final bool fadeEnd;
  final double fadeFraction;

  @override
  Widget build(BuildContext context) {
    if (!fadeStart && !fadeEnd) return child;
    final isVertical = axis == Axis.vertical;
    final clamped = fadeFraction.clamp(0.01, 0.45).toDouble();

    return ShaderMask(
      shaderCallback: (Rect bounds) {
        return LinearGradient(
          begin: isVertical ? Alignment.topCenter : Alignment.centerLeft,
          end: isVertical ? Alignment.bottomCenter : Alignment.centerRight,
          colors: <Color>[
            fadeStart ? const Color(0x00FFFFFF) : const Color(0xFFFFFFFF),
            const Color(0xFFFFFFFF),
            const Color(0xFFFFFFFF),
            fadeEnd ? const Color(0x00FFFFFF) : const Color(0xFFFFFFFF),
          ],
          stops: <double>[0.0, clamped, 1.0 - clamped, 1.0],
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: child,
    );
  }
}
