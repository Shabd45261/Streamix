import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../design/motion.dart';

/// Entrance animation for list content: the child rises [MotionTokens.revealRise]
/// dp and fades in, staggered [MotionTokens.revealStep] after the previous
/// item. The delay stops growing at item [MotionTokens.revealMaxIndex], so a
/// long list never waits on its own tail, and calm mode shows everything
/// immediately.
///
/// Wrap each item of a lane or grid: `Reveal(index: i, child: card)`.
class Reveal extends StatefulWidget {
  final int index;
  final Widget child;
  final double rise;

  const Reveal({
    super.key,
    required this.index,
    required this.child,
    this.rise = MotionTokens.revealRise,
  });

  /// Stagger delay for [index], clamped to the cap.
  static Duration delayFor(int index) =>
      MotionTokens.revealStep * (index < 0 ? 0 : math.min(index, MotionTokens.revealMaxIndex));

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  AnimationController? _c;
  bool _calm = false;

  /// Fraction of the controller's duration spent waiting before easing starts.
  double get _start {
    final duration = _c?.duration;
    if (duration == null || duration == Duration.zero) return 0;
    final delay = Reveal.delayFor(widget.index);
    return (delay.inMicroseconds / duration.inMicroseconds).clamp(0.0, 1.0).toDouble();
  }

  void _configure() {
    final token = MotionTokens.spatialDefault;
    final total = Reveal.delayFor(widget.index) + token.duration;
    final c = _c!;
    c.duration = total;
    if (_calm) c.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final calm = MotionScope.calmOf(context);
    final first = _c == null;
    if (first) _c = AnimationController(vsync: this);
    _calm = calm;
    _configure();
    if (first && !calm) _c!.forward();
  }

  @override
  void didUpdateWidget(covariant Reveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index && oldWidget.rise == widget.rise) return;
    _configure();
    if (_calm) {
      _c?.value = 1;
    } else {
      _c?.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    final c = _c;
    if (_calm || c == null) return child;
    final token = MotionTokens.spatialDefault;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final t = c.value;
        final start = _start;
        final local = t <= start ? 0.0 : ((t - start) / (1 - start)).clamp(0.0, 1.0).toDouble();
        final eased = token.curve.transform(local);
        if (eased >= 1) return child;
        return IgnorePointer(
          child: Opacity(
            opacity: eased,
            child: Transform.translate(offset: Offset(0, widget.rise * (1 - eased)), child: child),
          ),
        );
      },
    );
  }
}
