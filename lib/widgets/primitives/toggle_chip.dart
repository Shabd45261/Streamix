import 'package:flutter/material.dart';

import '../../design/motion.dart';
import '../../design/tokens.dart';
import 'spring_tap.dart';

/// Pill toggle used for filters, quick toggles and chip rows. Selected chips
/// fill with the primary tonal colour; the press is the shared [SpringTap]
/// spring with a selection haptic.
class ToggleChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final MotionToken? token;
  final bool enabled;

  const ToggleChip({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
    this.icon,
    this.token,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final calm = MotionScope.calmOf(context);
    final t = token ?? MotionTokens.spatialDefault;
    final foreground = selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;

    return SpringTap(
      onTap: onTap,
      haptic: true,
      enabled: enabled,
      selected: selected,
      semanticsLabel: label,
      ringRadius: const BorderRadius.all(Radius.circular(Radii.pill)),
      child: AnimatedContainer(
        duration: calm ? Duration.zero : t.duration,
        curve: t.curve,
        padding: EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
        decoration: BoxDecoration(
          color: selected ? scheme.primaryContainer : scheme.surfaceContainerHigh,
          borderRadius: const BorderRadius.all(Radius.circular(Radii.pill)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: Sizes.iconSmall, color: foreground),
              const SizedBox(width: Space.xs),
            ],
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(color: foreground, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}
