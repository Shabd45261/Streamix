import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

class ExpressiveNavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  const ExpressiveNavItem({required this.icon, required this.selectedIcon, required this.label});
}

/// Floating capsule navigation bar in the Material 3 Expressive style:
/// the selected destination grows into a filled pill with its label, the
/// others stay compact icons. Works with touch, mouse and D-pad.
class ExpressiveNavBar extends StatelessWidget {
  final List<ExpressiveNavItem> items;
  final int index;
  final ValueChanged<int> onSelect;

  const ExpressiveNavBar({super.key, required this.items, required this.index, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Container(
          height: 72,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: Colors.white.withValues(alpha: .06)),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: .45), blurRadius: 24, offset: const Offset(0, 10)),
            ],
          ),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  flex: i == index ? 7 : 5,
                  child: _NavSlot(
                    item: items[i],
                    selected: i == index,
                    onTap: () => onSelect(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavSlot extends StatefulWidget {
  final ExpressiveNavItem item;
  final bool selected;
  final VoidCallback onTap;
  const _NavSlot({required this.item, required this.selected, required this.onTap});

  @override
  State<_NavSlot> createState() => _NavSlotState();
}

class _NavSlotState extends State<_NavSlot> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = widget.selected;
    return FocusableActionDetector(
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
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
            border: _focused ? Border.all(color: scheme.primary, width: 2) : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? widget.item.selectedIcon : widget.item.icon,
                size: 22,
                color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
              ),
              if (selected) ...[
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    widget.item.label,
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
