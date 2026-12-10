import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Bottom space screens should leave for the floating bar (bar + margins).
const double kBottomNavSpace = 96;

class ExpressiveNavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  const ExpressiveNavItem({required this.icon, required this.selectedIcon, required this.label});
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

  const ExpressiveNavBar({super.key, required this.items, required this.index, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;
    final safeIndex = items.isEmpty ? 0 : index.clamp(0, items.length - 1).toInt();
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
                constraints: const BoxConstraints(maxWidth: 360),
                child: Container(
                  height: 60,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    // Flat tonal capsule: no outline, no shadow.
                    color: scheme.surfaceContainerHighest,
                    shape: BoxShape.rectangle,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < items.length; i++)
                          _NavItem(
                            item: items[i],
                            selected: i == safeIndex,
                            onTap: () {
                              if (i == safeIndex) return;
                              HapticFeedback.selectionClick();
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

class _NavItem extends StatefulWidget {
  final ExpressiveNavItem item;
  final bool selected;
  final VoidCallback onTap;
  const _NavItem({required this.item, required this.selected, required this.onTap});

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final selected = widget.selected;
    final duration = reduceMotion ? Duration.zero : const Duration(milliseconds: 220);
    return Semantics(
      label: widget.item.label,
      selected: selected,
      button: true,
      container: true,
      excludeSemantics: true,
      child: FocusableActionDetector(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            widget.onTap();
            return null;
          }),
        },
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _pressed ? .9 : 1,
            duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: AnimatedSize(
              duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 260),
              curve: Curves.easeOutBack,
              alignment: Alignment.center,
              child: Container(
                height: 48,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: EdgeInsets.symmetric(horizontal: selected ? 16 : 12),
                decoration: BoxDecoration(
                  color: selected ? scheme.primaryContainer : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  border: _focused && !selected ? Border.all(color: scheme.primary.withValues(alpha: .8), width: 2) : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    AnimatedSwitcher(
                      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 150),
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(scale: Tween(begin: .8, end: 1.0).animate(anim), child: child),
                      ),
                      child: Icon(
                        selected ? widget.item.selectedIcon : widget.item.icon,
                        key: ValueKey(selected),
                        size: 24,
                        color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                      ),
                    ),
                    AnimatedSwitcher(
                        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
                        reverseDuration: reduceMotion ? Duration.zero : const Duration(milliseconds: 90),
                        switchInCurve: Curves.easeOut,
                        switchOutCurve: Curves.easeIn,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: SizeTransition(sizeFactor: anim, axis: Axis.horizontal, child: child),
                        ),
                        child: selected
                            ? Row(
                                key: const ValueKey('label'),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(width: 8),
                                  Text(
                                    widget.item.label,
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.fade,
                                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                          color: scheme.onPrimaryContainer,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ],
                              )
                            : const SizedBox.shrink(key: ValueKey('no-label')),
                      ),
                  ],
                ),
              ),
            ),
          ),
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
