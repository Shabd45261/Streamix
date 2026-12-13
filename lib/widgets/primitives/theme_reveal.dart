import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../design/motion.dart';

/// Circular reveal used when the active profile switches. The shell captures
/// the frame that was on screen *before* the switch (see [ThemeReveal.capture])
/// and passes it as [snapshot]; the previous pixels stay visible **outside** a
/// circle growing from [origin] — normally the profile avatar — while the live
/// tree with the new accent shows through the middle. When the circle has
/// swallowed the screen the shell disposes the snapshot and this widget
/// collapses back to its child alone.
///
/// Calm mode never gets a snapshot: the shell skips the capture and this
/// widget renders [child] directly.
class ThemeReveal extends StatefulWidget {
  final Widget child;

  /// Pixels of the pre-switch frame, or null when no reveal is running.
  final ui.Image? snapshot;

  /// Circle centre in this widget's coordinate space.
  final Offset origin;

  /// Called once the circle covers everything, so the shell can drop the
  /// snapshot.
  final VoidCallback? onCompleted;

  const ThemeReveal({
    super.key,
    required this.child,
    this.snapshot,
    this.origin = Offset.zero,
    this.onCompleted,
  });

  /// Captures the current pixels behind [key]. Returns null when nothing has
  /// been painted yet (the reveal is simply skipped).
  static ui.Image? capture(GlobalKey key, {double pixelRatio = 1}) {
    final render = key.currentContext?.findRenderObject();
    if (render is! RenderRepaintBoundary) return null;
    try {
      return render.toImageSync(pixelRatio: pixelRatio);
    } catch (_) {
      return null;
    }
  }

  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal> with SingleTickerProviderStateMixin {
  AnimationController? _c;

  /// The snapshot the animation has already been started for, so a rebuild
  /// with the same image never restarts the circle.
  ui.Image? _startedWith;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: MotionTokens.themeSwitch.duration)
      ..addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) widget.onCompleted?.call();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Covers a snapshot that was already there on the very first build.
    _maybeStart();
  }

  @override
  void didUpdateWidget(covariant ThemeReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.snapshot != null && oldWidget.origin != widget.origin) {
      _startedWith = null;
    }
    _maybeStart();
  }

  void _maybeStart() {
    final snapshot = widget.snapshot;
    if (snapshot == null || identical(snapshot, _startedWith)) return;
    _startedWith = snapshot;
    if (MotionScope.calmOf(context)) {
      // No animation: hand the snapshot back on the next frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onCompleted?.call();
      });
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
    final image = widget.snapshot;
    final c = _c;
    if (image == null || c == null || c.value >= 1) return widget.child;
    return LayoutBuilder(builder: (context, constraints) {
      final size = constraints.biggest;
      if (!size.isFinite) return widget.child;
      return AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          final t = c.value;
          if (t >= 1) return widget.child;
          final radius = MotionTokens.themeSwitch.curve.transform(t) *
              InverseCircleClipper.maxRadius(size, widget.origin);
          return Stack(fit: StackFit.expand, children: [
            widget.child,
            // The old frame is a picture: never let it eat touches.
            IgnorePointer(
              child: ClipPath(
                clipper: InverseCircleClipper(center: widget.origin, radius: radius),
                child: RawImage(
                  image: image,
                  width: size.width,
                  height: size.height,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.low,
                ),
              ),
            ),
          ]);
        },
      );
    });
  }
}

/// Clip path of a rectangle with a circular hole: everything outside the
/// circle at [center] with [radius] survives the clip, the disc itself is
/// cut away so the live tree underneath shows through.
class InverseCircleClipper extends CustomClipper<Path> {
  const InverseCircleClipper({required this.center, required this.radius});

  final Offset center;
  final double radius;

  /// Distance from [center] to the furthest corner — the radius the circle
  /// needs to swallow [size] completely.
  static double maxRadius(Size size, Offset center) {
    final dx = center.dx > size.width / 2 ? center.dx : size.width - center.dx;
    final dy = center.dy > size.height / 2 ? center.dy : size.height - center.dy;
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  Path getClip(Size size) {
    final rect = Offset.zero & size;
    if (radius <= 0) return Path()..addRect(rect);
    return Path.combine(
      ui.PathOperation.difference,
      Path()..addRect(rect),
      Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
    );
  }

  @override
  bool shouldReclip(covariant InverseCircleClipper oldClipper) =>
      oldClipper.center != center || oldClipper.radius != radius;
}
