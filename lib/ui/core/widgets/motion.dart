import 'package:material_ui/material_ui.dart';

/// Shared motion tokens for SrolanhCity, grounded in strong ease-out
/// entrances/exits and crisp drawer/morph curves.
class AppMotion {
  const AppMotion._();

  /// Strong UI ease-out for entering and exiting elements.
  static const Curve easeOut = Cubic(0.23, 1.0, 0.32, 1.0);

  /// Strong ease-in-out for on-screen morphing and sliding indicators.
  static const Curve easeInOut = Cubic(0.77, 0.0, 0.175, 1.0);

  /// Crisp iOS/drawer-like curve for modal sheets and slide-up routes.
  static const Curve drawer = Cubic(0.32, 0.72, 0.0, 1.0);

  static const Duration press = Duration(milliseconds: 120);
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration standard = Duration(milliseconds: 240);
  static const Duration route = Duration(milliseconds: 260);
  static const Duration routeReverse = Duration(milliseconds: 210);
  static const Duration sheet = Duration(milliseconds: 280);
}

/// Instant page switch with no slide/zoom for web & desktop platforms.
class SrolanhNoOpPageTransitionsBuilder extends PageTransitionsBuilder {
  const SrolanhNoOpPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

/// App-wide subtle shared-axis slide + fade route transition respecting
/// OS reduced-motion preferences (`MediaQuery.disableAnimationsOf`).
class SrolanhPageTransitionsBuilder extends PageTransitionsBuilder {
  const SrolanhPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final fade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: animation,
        curve: const Interval(0.0, 0.75, curve: AppMotion.easeOut),
        reverseCurve: AppMotion.easeOut,
      ),
    );

    if (MediaQuery.disableAnimationsOf(context)) {
      return FadeTransition(opacity: fade, child: child);
    }

    final curved = CurvedAnimation(
      parent: animation,
      curve: AppMotion.easeOut,
      reverseCurve: AppMotion.easeOut,
    );
    final slide = Tween<Offset>(
      begin: const Offset(0.05, 0.0),
      end: Offset.zero,
    ).animate(curved);

    return FadeTransition(
      opacity: fade,
      child: SlideTransition(position: slide, child: child),
    );
  }
}

/// Crisp modal-style slide-up + fade route for launching the Report Wizard.
class SrolanhSlideUpRoute<T> extends PageRouteBuilder<T> {
  SrolanhSlideUpRoute({required WidgetBuilder builder, super.settings})
    : super(
        transitionDuration: AppMotion.route,
        reverseTransitionDuration: AppMotion.routeReverse,
        pageBuilder: (context, animation, secondaryAnimation) =>
            builder(context),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final fade = Tween<double>(begin: 0.0, end: 1.0).animate(
            CurvedAnimation(
              parent: animation,
              curve: const Interval(0.0, 0.65, curve: AppMotion.easeOut),
              reverseCurve: AppMotion.easeOut,
            ),
          );
          if (MediaQuery.disableAnimationsOf(context)) {
            return FadeTransition(opacity: fade, child: child);
          }
          final curved = CurvedAnimation(
            parent: animation,
            curve: AppMotion.drawer,
            reverseCurve: AppMotion.easeOut,
          );
          return FadeTransition(
            opacity: fade,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.0, 0.06),
                end: Offset.zero,
              ).animate(curved),
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.97, end: 1.0).animate(curved),
                child: child,
              ),
            ),
          );
        },
      );
}

/// Tactile press-scale micro-interaction (`1.0 → 0.97`) for hero CTAs,
/// banner cards, quick-report tiles, and the center `+` FAB.
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.pressedScale = 0.97,
    this.duration = AppMotion.press,
  });

  final Widget child;
  final double pressedScale;
  final Duration duration;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  void _setPressed(bool next) {
    if (_pressed == next) return;
    setState(() => _pressed = next);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: (!reduceMotion && _pressed) ? widget.pressedScale : 1.0,
        duration: reduceMotion ? Duration.zero : widget.duration,
        curve: AppMotion.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Finite one-shot fade + gentle upward entrance animation for cards & sections.
/// Drops vertical movement when reduced-motion is active and settles cleanly in tests.
class FadeSlideEntrance extends StatelessWidget {
  const FadeSlideEntrance({
    super.key,
    required this.child,
    this.duration = AppMotion.standard,
    this.verticalOffset = 10.0,
  });

  final Widget child;
  final Duration duration;
  final double verticalOffset;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: duration,
      curve: AppMotion.easeOut,
      builder: (context, value, content) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1.0 - value) * verticalOffset),
          child: content,
        ),
      ),
      child: child,
    );
  }
}
