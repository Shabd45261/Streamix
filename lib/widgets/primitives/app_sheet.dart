import 'package:flutter/material.dart';

import '../../design/shapes.dart';
import '../../design/tokens.dart';

/// Opens the app's one bottom-sheet style: tonal surface, [StreamixShapes.sheet],
/// drag handle, capped at [Sizes.sheetMaxWidth], safe under the keyboard and
/// the system bar. Every `showModalBottomSheet` in the app should go through
/// this so sheets cannot drift apart.
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useRootNavigator = false,
  bool dismissible = true,
}) {
  final scheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useRootNavigator: useRootNavigator,
    isDismissible: dismissible,
    enableDrag: dismissible,
    backgroundColor: scheme.surfaceContainer,
    showDragHandle: true,
    shape: StreamixShapes.sheet,
    constraints: const BoxConstraints(maxWidth: Sizes.sheetMaxWidth),
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: builder(sheetContext),
      ),
    ),
  );
}

/// Content wrapper for sheets opened with [showAppSheet]: page padding and a
/// column that hugs its content.
class AppSheet extends StatelessWidget {
  final List<Widget> children;
  final CrossAxisAlignment alignment;
  final EdgeInsetsGeometry padding;

  const AppSheet({
    super.key,
    required this.children,
    this.alignment = CrossAxisAlignment.stretch,
    this.padding = const EdgeInsets.fromLTRB(Space.xl, Space.xs, Space.xl, Space.xl),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: alignment, children: children),
    );
  }
}
