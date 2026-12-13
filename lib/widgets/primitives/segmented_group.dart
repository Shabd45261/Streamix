import 'package:flutter/material.dart';

import '../../design/motion.dart';
import '../../design/shapes.dart';
import '../../design/tokens.dart';
import 'spring_tap.dart';

/// One choice inside a [SegmentedGroup].
class SegmentedItem<T> {
  final T value;
  final String label;
  final IconData? icon;

  const SegmentedItem({required this.value, required this.label, this.icon});
}

/// M3 Expressive segmented control: stacked (or laid-out) rows with [Radii.inner]
/// corners and a 2dp gap, where the selected row morphs to [Radii.group] on
/// both ends and fills with the primary tonal colour.
///
/// This replaces the flat switch rows of the old Settings screen.
class SegmentedGroup<T> extends StatelessWidget {
  final List<SegmentedItem<T>> items;
  final T value;
  final ValueChanged<T> onChanged;
  final Axis axis;
  final String? semanticsLabel;

  const SegmentedGroup({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    this.axis = Axis.vertical,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final selected = items.indexWhere((item) => item.value == value);
    final count = items.length;
    final rows = [
      for (var i = 0; i < count; i++)
        _SegmentedRow<T>(
          item: items[i],
          index: i,
          count: count,
          axis: axis,
          selected: i == selected,
          onTap: () => onChanged(items[i].value),
        ),
    ];
    return Semantics(
      container: true,
      label: semanticsLabel,
      child: axis == Axis.vertical
          ? Column(mainAxisSize: MainAxisSize.min, children: _withGaps(rows))
          : Row(mainAxisSize: MainAxisSize.min, children: _withGaps(rows)),
    );
  }

  List<Widget> _withGaps(List<Widget> rows) {
    final gap = axis == Axis.vertical
        ? const SizedBox(height: Space.xxs)
        : const SizedBox(width: Space.xxs);
    final out = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) out.add(gap);
      out.add(rows[i]);
    }
    return out;
  }
}

class _SegmentedRow<T> extends StatelessWidget {
  final SegmentedItem<T> item;
  final int index;
  final int count;
  final Axis axis;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentedRow({
    required this.item,
    required this.index,
    required this.count,
    required this.axis,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final calm = MotionScope.calmOf(context);
    final token = MotionTokens.spatialDefault;
    final text = Theme.of(context).textTheme;
    final radius = axis == Axis.vertical
        ? StreamixShapes.segmentedRadius(index, count, selected: selected)
        : StreamixShapes.segmentedRowRadius(index, count);
    final foreground = selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;

    return SpringTap(
      onTap: onTap,
      haptic: true,
      selected: selected,
      semanticsLabel: item.label,
      ringRadius: radius,
      child: AnimatedContainer(
        key: ValueKey('segmented-${item.value}'),
        duration: calm ? Duration.zero : token.duration,
        curve: token.curve,
        padding: EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
        decoration: BoxDecoration(
          color: selected ? scheme.primaryContainer : Colors.transparent,
          borderRadius: radius,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item.icon != null) ...[
              Icon(item.icon, size: Sizes.icon, color: foreground),
              const SizedBox(width: Space.s),
            ],
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.labelLarge?.copyWith(color: foreground, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}
