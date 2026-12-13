import 'package:flutter/material.dart';

import '../../design/haptics.dart';
import '../../design/tokens.dart';

/// The intent of an [AppMessage], which picks its icon and tonal colour.
enum AppMessageTone { neutral, success, error }

/// The app's one inline message style, shown through the scaffold messenger.
/// Replaces bare `SnackBar(content: Text(...))` calls so every toast carries
/// the same tonal icon, radius and spacing.
void showAppMessage(
  BuildContext context,
  String message, {
  AppMessageTone tone = AppMessageTone.neutral,
  IconData? icon,
  SnackBarAction? action,
  Duration duration = const Duration(seconds: 3),
}) {
  final scheme = Theme.of(context).colorScheme;
  final resolvedIcon = icon ??
      switch (tone) {
        AppMessageTone.neutral => Icons.info_outline_rounded,
        AppMessageTone.success => Icons.check_circle_outline_rounded,
        AppMessageTone.error => Icons.error_outline_rounded,
      };
  final tint = switch (tone) {
    AppMessageTone.neutral => scheme.primary,
    AppMessageTone.success => scheme.tertiary,
    AppMessageTone.error => scheme.error,
  };
  Haptics.selection();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      duration: duration,
      action: action,
      content: Row(children: [
        Icon(resolvedIcon, size: Sizes.iconSmall, color: tint),
        const SizedBox(width: Space.m),
        Expanded(child: Text(message, style: TextStyle(color: scheme.onSurface, fontSize: 13))),
      ]),
    ),
  );
}
