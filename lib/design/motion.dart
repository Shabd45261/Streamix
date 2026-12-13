import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// One motion token: a physical spring for controller-driven motion plus a
/// duration/curve pair for the implicit animations that cannot take a spring.
@immutable
class MotionToken {
  final String id;
  final SpringDescription spring;
  final Duration duration;
  final Curve curve;

  const MotionToken(this.id, this.spring, this.duration, this.curve);

  SpringSimulation simulation({double from = 0, double to = 1, double velocity = 0}) =>
      SpringSimulation(spring, from, to, velocity);
}

/// Spatial tokens move position/size/scale/shape; effects tokens move
/// colour/opacity. Values follow the Orion report and are tuned by feel.
abstract final class MotionTokens {
  static final spatialFast = MotionToken(
    'spatial.fast',
    SpringDescription.withDampingRatio(mass: 1, stiffness: 800, ratio: .6),
    Duration(milliseconds: 160),
    Curves.easeOutCubic,
  );
  static final spatialDefault = MotionToken(
    'spatial.default',
    SpringDescription.withDampingRatio(mass: 1, stiffness: 380, ratio: .8),
    Duration(milliseconds: 260),
    Curves.easeOutCubic,
  );
  static final spatialSlow = MotionToken(
    'spatial.slow',
    SpringDescription.withDampingRatio(mass: 1, stiffness: 200, ratio: .8),
    Duration(milliseconds: 420),
    Curves.easeOutCubic,
  );
  static final effectsFast = MotionToken(
    'effects.fast',
    SpringDescription.withDampingRatio(mass: 1, stiffness: 3800, ratio: 1),
    Duration(milliseconds: 120),
    Curves.easeOut,
  );
  static final effectsDefault = MotionToken(
    'effects.default',
    SpringDescription.withDampingRatio(mass: 1, stiffness: 1600, ratio: 1),
    Duration(milliseconds: 200),
    Curves.easeOut,
  );
  static final effectsSlow = MotionToken(
    'effects.slow',
    SpringDescription.withDampingRatio(mass: 1, stiffness: 800, ratio: 1),
    Duration(milliseconds: 320),
    Curves.easeOut,
  );

  static final effectsTheme = MotionToken(
    'effects.theme',
    SpringDescription.withDampingRatio(mass: 1, stiffness: 1600, ratio: 1),
    Duration(milliseconds: 400),
    Curves.easeOut,
  );

  static final all = [spatialFast, spatialDefault, spatialSlow, effectsFast, effectsDefault, effectsSlow, effectsTheme];

  /// Profile/theme switch: the accent cross-fade in MaterialApp's theme
  /// animation and the circular reveal over the previous frame both run for
  /// this token's duration so the two read as one gesture.
  static final themeSwitch = effectsTheme;

  /// Entrance stagger: each item rises [revealRise] dp, one [revealStep] after
  /// the previous, and the delay stops growing at item [revealMaxIndex] so a
  /// long list never waits on its own tail.
  static const double revealRise = 28;
  static const Duration revealStep = Duration(milliseconds: 45);
  static const int revealMaxIndex = 8;
}

/// Carries the one global "calm" flag (user setting or OS reduce-motion).
class MotionScope extends InheritedWidget {
  final bool calm;

  const MotionScope({super.key, required this.calm, required super.child});

  static MotionScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MotionScope>();

  static bool calmOf(BuildContext context) =>
      maybeOf(context)?.calm ?? MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  @override
  bool updateShouldNotify(MotionScope oldWidget) => oldWidget.calm != calm;
}

/// Spring-driven value host. Children rebuild with the current animated value.
class _SpringHost extends StatefulWidget {
  final double value;
  final MotionToken token;
  final Widget Function(BuildContext context, double value) builder;

  const _SpringHost({required this.value, required this.token, required this.builder});

  @override
  State<_SpringHost> createState() => _SpringHostState();
}

class _SpringHostState extends State<_SpringHost> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: widget.value);

  @override
  void didUpdateWidget(_SpringHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;
    if (MotionScope.calmOf(context)) {
      _c.value = widget.value;
    } else {
      _c.animateWith(widget.token.simulation(from: _c.value, to: widget.value));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => widget.builder(context, _c.value),
      );
}

/// Scales its child with a spatial spring toward [scale].
class SpringScale extends StatelessWidget {
  final double scale;
  final MotionToken? token;
  final Widget child;

  const SpringScale({super.key, required this.scale, this.token, required this.child});

  @override
  Widget build(BuildContext context) => _SpringHost(
        value: scale,
        token: token ?? MotionTokens.spatialFast,
        builder: (_, v) => Transform.scale(scale: v, child: child),
      );
}

/// Generic spring container: [builder] receives the animated value.
class SpringContainer extends StatelessWidget {
  final double value;
  final MotionToken? token;
  final Widget Function(BuildContext context, double value) builder;

  const SpringContainer({super.key, required this.value, this.token, required this.builder});

  @override
  Widget build(BuildContext context) => _SpringHost(value: value, token: token ?? MotionTokens.spatialDefault, builder: builder);
}

/// AnimatedSwitcher with a spring-flavoured scale + fade transition.
class SpringSwitcher extends StatelessWidget {
  final Widget child;
  final MotionToken? token;

  const SpringSwitcher({super.key, required this.child, this.token});

  @override
  Widget build(BuildContext context) {
    final calm = MotionScope.calmOf(context);
    final t = token ?? MotionTokens.effectsDefault;
    return AnimatedSwitcher(
      duration: calm ? Duration.zero : t.duration,
      switchInCurve: t.curve,
      switchOutCurve: t.curve,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: Tween(begin: .9, end: 1.0).animate(animation), child: child),
      ),
      child: child,
    );
  }
}

