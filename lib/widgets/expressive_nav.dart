import 'package:flutter/material.dart';

import '../../design/haptics.dart';
import '../../design/motion.dart';
import '../../design/tokens.dart';
import '../../design/ui_settings.dart';
import '../../profiles/profile_spec.dart';
import 'primitives/spring_tap.dart';

/// Bottom space screens should leave for the floating bar (bar + margins).
const double kBottomNavSpace = 96;

class ExpressiveNavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  const ExpressiveNavItem({required this.icon, required this.selectedIcon, required this.label});
}

/// Dock items for a profile, in the spec's tab order — the shell never
/// hard-codes a tab list, and the rail reuses the same items.
List<ExpressiveNavItem> navItemsForSpec(ProfileSpec spec) => [
      for (final destination in spec.tabs)
        switch (destination) {
          NavDestination.home => const ExpressiveNavItem(icon: Icons.home_outlined, selectedIcon: Icons.home_rounded, label: 'Home'),
          NavDestination.shorts => const ExpressiveNavItem(icon: Icons.slow_motion_video_outlined, selectedIcon: Icons.slow_motion_video_rounded, label: 'Shorts'),
          NavDestination.search => const ExpressiveNavItem(icon: Icons.search_rounded, selectedIcon: Icons.search_rounded, label: 'Search'),
          NavDestination.library => const ExpressiveNavItem(icon: Icons.video_library_outlined, selectedIcon: Icons.video_library_rounded, label: 'Library'),
          NavDestination.settings => const ExpressiveNavItem(icon: Icons.settings_outlined, selectedIcon: Icons.settings_rounded, label: 'Settings'),
        },
    ];

/// Scroll offset past which downward scrolling hides the dock:
/// dock height + bottom inset + 32dp.
double dockHideThreshold(double viewPaddingBottom) =>
    Sizes.dockHeight + viewPaddingBottom + Space.xxxl;

/// Hide-on-scroll logic for the floating dock: pure state, fed one offset at
/// a time by the shell, so the threshold behaviour is unit-testable without
/// widgets. The dock hides once the user scrolls down past [threshold]
/// (dock height + inset + 32dp) and returns on any upward scroll.
class DockHideTracker {
  DockHideTracker({required this.threshold});

  /// Offset past which downward scrolling hides the dock.
  double threshold;

  bool visible = true;
  double _lastOffset = 0;

  /// Forget the scroll history (tab or profile switch): dock shows again.
  void reset() {
    visible = true;
    _lastOffset = 0;
  }

  /// Feed the current vertical scroll [offset]. Returns true when [visible]
  /// changed and the shell should rebuild.
  bool onScroll(double offset) {
    final delta = offset - _lastOffset;
    _lastOffset = offset;
    if (delta > 0 && visible && offset > threshold) {
      visible = false;
      return true;
    }
    if (delta < 0 && !visible) {
      visible = true;
      return true;
    }
    return false;
  }
}

/// Floating capsule navigation bar in the Material 3 Expressive style of the
/// reference: a compact tonal pill that wraps its content, one expanded
/// primaryContainer pill for the selected destination (icon + label) and
/// tight icon-only targets for the rest. Purely visual: navigation is owned
/// by [onSelect].
class ExpressiveNavBar extends StatelessWidget {
  final List<ExpressiveNavItem> items;
  final int index;
  final ValueChanged<int> onSelect;

  /// Pill (default), labeled, icons-only or the classic full-width bar.
  final DockStyle style;

  const ExpressiveNavBar({super.key, required this.items, required this.index, required this.onSelect, this.style = DockStyle.pill});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;
    final safeIndex = items.isEmpty ? 0 : index.clamp(0, items.length - 1).toInt();
    final classic = style == DockStyle.classic;
    final iconsOnly = style == DockStyle.iconsOnly;
    final labeled = style == DockStyle.labeled;
    return SafeArea(
      top: false,
      minimum: EdgeInsets.only(bottom: safeBottom > 0 ? 12 : 16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 360),
            curve: Curves.easeOutCubic,
            builder: (context, t, child) => Transform.translate(
              offset: Offset(0, 24 * (1 - t)),
              child: Opacity(opacity: t, child: child),
            ),
            child: AnimatedSize(
              duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 280),
              curve: Curves.easeOutBack,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: classic ? double.infinity : 360),
                child: Container(
                  height: classic ? 72 : 60,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    // Flat tonal capsule: no outline, no shadow.
                    color: scheme.surfaceContainerHighest,
                    shape: BoxShape.rectangle,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: classic
                      ? Row(
                          children: [
                            for (var i = 0; i < items.length; i++)
                              Expanded(
                                child: _NavItem(
                                  item: items[i],
                                  selected: i == safeIndex,
                                  showLabel: true,
                                  stacked: true,
                                  onTap: () {
                                    if (i == safeIndex) return;
                                    Haptics.selection();
                                    onSelect(i);
                                  },
                                ),
                              ),
                          ],
                        )
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var i = 0; i < items.length; i++)
                                _NavItem(
                                  item: items[i],
                                  selected: i == safeIndex,
                                  showLabel: !iconsOnly && (labeled || i == safeIndex),
                                  stacked: false,
                                  onTap: () {
                                    if (i == safeIndex) return;
                                    Haptics.selection();
                                    onSelect(i);
                                  },
                                ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final ExpressiveNavItem item;
  final bool selected;
  final bool showLabel;
  final bool stacked;
  final VoidCallback onTap;
  const _NavItem({required this.item, required this.selected, required this.showLabel, required this.stacked, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final calm = MotionScope.calmOf(context);
    final token = MotionTokens.spatialDefault;
    final icon = Icon(
      selected ? item.selectedIcon : item.icon,
      size: stacked ? Sizes.icon : Sizes.icon,
      color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
    );
    final label = showLabel
        ? Text(
            item.label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  fontSize: stacked ? 11 : null,
                ),
          )
        : const SizedBox(width: 0, height: 0);
    // One tap surface (SpringTap) gives the 0.94 press, the focus ring and
    // the keyboard/D-pad activation; the inline label grows out of an
    // AnimatedSize instead of a nested AnimatedSwitcher, so the pill morphs
    // without the label drifting off-centre.
    return SpringTap(
      onTap: onTap,
      selected: selected,
      semanticsLabel: item.label,
      ringRadius: const BorderRadius.all(Radius.circular(Radii.pill)),
      child: AnimatedContainer(
        duration: calm ? Duration.zero : token.duration,
        curve: token.curve,
        height: stacked ? 62 : Sizes.dockItem,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: stacked
            ? const EdgeInsets.symmetric(horizontal: 4, vertical: 6)
            : EdgeInsets.symmetric(horizontal: selected && showLabel ? 16 : 12),
        decoration: BoxDecoration(
          color: selected ? (stacked ? scheme.secondaryContainer : scheme.primaryContainer) : Colors.transparent,
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        child: stacked
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  icon,
                  if (showLabel) ...[
                    const SizedBox(height: 2),
                    Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: label)),
                  ],
                ],
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  icon,
                  AnimatedSize(
                    duration: calm ? Duration.zero : token.duration,
                    curve: token.curve,
                    alignment: Alignment.centerLeft,
                    child: showLabel
                        ? Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: label,
                          )
                        : const SizedBox(width: 0, height: 0),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Gradient scrim that lets content fade out under the floating bar instead
/// of being cut off. Never intercepts touches.
class BottomBarScrim extends StatelessWidget {
  final double height;
  const BottomBarScrim({super.key, this.height = 120});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Container(
        height: height,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [scheme.surface.withValues(alpha: 0), scheme.surface.withValues(alpha: .85)],
          ),
        ),
      ),
    );
  }
}
