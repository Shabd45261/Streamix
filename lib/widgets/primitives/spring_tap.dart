import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../design/haptics.dart';
import '../../design/motion.dart';
import '../../design/tokens.dart';

/// The one tap surface in the app. The child scales to [pressedScale] (0.94)
/// while the pointer is down and springs back with [MotionTokens.spatialFast],
/// a focus ring follows the child's own corners for keyboard/D-pad navigation,
/// and every haptic goes through [Haptics] so one setting silences them all.
///
/// Cards, chips, segmented rows and list tiles all wrap their child in this,
/// so press feedback is identical everywhere in the app.
class SpringTap extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Scale of the child while the pointer is held down.
  final double pressedScale;

  /// Motion token for the press/release spring; defaults to spatial fast.
  final MotionToken? token;

  /// Fire a selection haptic on tap. Off by default so ordinary cards stay
  /// silent; controls (chips, segmented rows) turn it on.
  final bool haptic;

  /// Shape of the focus ring — match it to the child's own corners.
  final BorderRadius ringRadius;

  final bool enabled;
  final String? semanticsLabel;
  final bool selected;

  const SpringTap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = .94,
    this.token,
    this.haptic = false,
    this.ringRadius = const BorderRadius.all(Radius.circular(Radii.group)),
    this.enabled = true,
    this.semanticsLabel,
    this.selected = false,
  });

  @override
  State<SpringTap> createState() => _SpringTapState();
}

class _SpringTapState extends State<SpringTap> {
  bool _pressed = false;
  bool _focused = false;
  bool _hover = false;

  bool get _interactive => widget.enabled && (widget.onTap != null || widget.onLongPress != null);

  void _setPressed(bool value) {
    if (_pressed == value || !mounted) return;
    setState(() => _pressed = value);
  }

  void _tap() {
    if (widget.onTap == null) return;
    if (widget.haptic) Haptics.selection();
    widget.onTap!();
  }

  void _longPress() {
    if (widget.onLongPress == null) return;
    Haptics.medium();
    widget.onLongPress!();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final token = widget.token ?? MotionTokens.spatialFast;
    final calm = MotionScope.calmOf(context);

    if (!_interactive) return widget.child;

    final ring = BoxDecoration(
      border: Border.all(
        color: _focused
            ? scheme.primary.withValues(alpha: .85)
            : _hover
                ? scheme.primary.withValues(alpha: .22)
                : Colors.transparent,
        width: 2,
      ),
      borderRadius: widget.ringRadius,
    );

    return Semantics(
      label: widget.semanticsLabel,
      button: true,
      selected: widget.selected,
      excludeSemantics: widget.semanticsLabel != null,
      child: FocusableActionDetector(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            _tap();
            return null;
          }),
        },
        onShowFocusHighlight: (value) {
          if (mounted && _focused != value) setState(() => _focused = value);
        },
        mouseCursor: SystemMouseCursors.click,
        child: MouseRegion(
          onEnter: (_) {
            if (mounted) setState(() => _hover = true);
          },
          onExit: (_) {
            if (mounted) setState(() => _hover = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _setPressed(true),
            onTapUp: (_) => _setPressed(false),
            onTapCancel: () => _setPressed(false),
            onTap: _tap,
            onLongPressStart: widget.onLongPress == null ? null : (_) => _setPressed(true),
            onLongPressEnd: widget.onLongPress == null ? null : (_) => _setPressed(false),
            onLongPress: widget.onLongPress == null ? null : _longPress,
            child: SpringScale(
              scale: _pressed ? widget.pressedScale : 1,
              token: token,
              child: AnimatedContainer(
                duration: calm ? Duration.zero : token.duration,
                curve: token.curve,
                foregroundDecoration: ring,
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
