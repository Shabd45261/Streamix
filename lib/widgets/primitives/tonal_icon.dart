import 'package:flutter/material.dart';

import '../../design/motion.dart';
import '../../design/tokens.dart';
import 'spring_tap.dart';

/// Rounded-square tonal icon container: header actions, stat cells and bento
/// tiles all use it so every icon button in the app sits on the same tonal
/// plate. With [onTap] it becomes a [SpringTap] button.
class TonalIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  final double iconSize;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool selected;
  final String? semanticsLabel;
  final MotionToken? token;

  const TonalIcon({
    super.key,
    required this.icon,
    this.size = Sizes.avatar,
    this.iconSize = Sizes.icon,
    this.onTap,
    this.tooltip,
    this.selected = false,
    this.semanticsLabel,
    this.token,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final calm = MotionScope.calmOf(context);
    final t = token ?? MotionTokens.spatialDefault;
    final background = selected ? scheme.primaryContainer : scheme.surfaceContainerHigh;
    final foreground = selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;

    Widget plate = AnimatedContainer(
      duration: calm ? Duration.zero : t.duration,
      curve: t.curve,
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background,
        borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
      ),
      child: Icon(icon, size: iconSize, color: foreground),
    );

    if (tooltip != null) plate = Tooltip(message: tooltip!, child: plate);
    if (onTap != null) {
      plate = SpringTap(
        onTap: onTap,
        haptic: true,
        selected: selected,
        semanticsLabel: semanticsLabel ?? tooltip,
        ringRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
        token: token,
        child: plate,
      );
    }
    return plate;
  }
}
