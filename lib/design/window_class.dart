import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Material window width classes, read from the window the app actually has
/// (split screen and freeform windows count as their own size).
enum WindowClass {
  compact,
  medium,
  expanded,
  large;

  static WindowClass ofWidth(double width) {
    if (width < 600) return compact;
    if (width < 840) return medium;
    if (width < 1200) return expanded;
    return large;
  }

  static WindowClass of(BuildContext context) => ofWidth(MediaQuery.sizeOf(context).width);

  bool get isCompact => this == WindowClass.compact;
  bool get wide => this != WindowClass.compact;
}

extension WindowClassContext on BuildContext {
  WindowClass get windowClass => WindowClass.of(this);
}

/// Centres a single column and caps it at [maxWidth], so tablets and desktop
/// windows never stretch cards into ribbons. No-op on phones.
class AdaptiveContent extends StatelessWidget {
  final double maxWidth;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const AdaptiveContent({super.key, this.maxWidth = 1200, this.padding, required this.child});

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
        ),
      );
}

/// Side padding that keeps full-width rows in the same readable column.
double readableGutter(double width, {double max = 840}) => math.max(0, (width - max) / 2);
