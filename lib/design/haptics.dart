import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Central haptics helper. Every tappable surface calls one of these instead
/// of touching HapticFeedback directly, so one toggle silences them all and
/// desktop/web (where there is no vibration motor) is a no-op.
abstract final class Haptics {
  static bool enabled = true;

  static bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static void selection() => _fire(HapticFeedback.selectionClick);
  static void light() => _fire(HapticFeedback.lightImpact);
  static void medium() => _fire(HapticFeedback.mediumImpact);
  static void heavy() => _fire(HapticFeedback.heavyImpact);
  static void success() => _fire(HapticFeedback.mediumImpact);

  static void _fire(Future<void> Function() feedback) {
    if (!enabled || !_supported) return;
    feedback();
  }
}
