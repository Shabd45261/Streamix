import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Desktop/touch input layer:
/// - keyboard shortcuts (tabs, profile, search, help, back)
/// - mouse back/forward buttons and right-drag tab switching
/// - two-finger tap and three-finger swipes on touch screens
///
/// Ordinary two-finger scrolling is left to the platform and the normal
/// Flutter scrollables.
class DesktopInput extends StatefulWidget {
  final Widget child;
  final VoidCallback onNextTab;
  final VoidCallback onPrevTab;
  final VoidCallback onNextProfile;
  final VoidCallback onPrevProfile;
  final VoidCallback onSearch;
  final VoidCallback onHome;
  final VoidCallback? onTwoFingerTap;

  const DesktopInput({
    super.key,
    required this.child,
    required this.onNextTab,
    required this.onPrevTab,
    required this.onNextProfile,
    required this.onPrevProfile,
    required this.onSearch,
    required this.onHome,
    this.onTwoFingerTap,
  });

  @override
  State<DesktopInput> createState() => _DesktopInputState();
}

class _DesktopInputState extends State<DesktopInput> {
  final Map<int, Offset> _touches = {};
  Offset? _initialCentroid;
  int _maxTouches = 0;
  DateTime _touchStart = DateTime.now();
  Offset? _rightDragStart;

  Offset get _centroid {
    if (_touches.isEmpty) return Offset.zero;
    var sum = Offset.zero;
    for (final p in _touches.values) {
      sum += p;
    }
    return sum / _touches.length.toDouble();
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.touch) {
      _touches[event.pointer] = event.position;
      if (_touches.length > _maxTouches) {
        _maxTouches = _touches.length;
        _initialCentroid = _centroid;
        _touchStart = DateTime.now();
      }
      return;
    }
    if (event.kind == PointerDeviceKind.mouse) {
      if (event.buttons == kBackMouseButton) {
        Navigator.of(context).maybePop();
      }
      if (event.buttons == kSecondaryMouseButton) {
        _rightDragStart = event.position;
      }
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_touches.containsKey(event.pointer)) _touches[event.pointer] = event.position;
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.kind == PointerDeviceKind.mouse && _rightDragStart != null) {
      final dx = event.position.dx - _rightDragStart!.dx;
      _rightDragStart = null;
      if (dx > 70) {
        widget.onPrevTab();
      } else if (dx < -70) {
        widget.onNextTab();
      }
      return;
    }
    if (!_touches.containsKey(event.pointer)) return;
    final finalCentroid = _centroid;
    _touches.remove(event.pointer);
    if (_touches.isNotEmpty) return;

    final start = _initialCentroid;
    final maxTouches = _maxTouches;
    final elapsed = DateTime.now().difference(_touchStart).inMilliseconds;
    _initialCentroid = null;
    _maxTouches = 0;
    if (start == null) return;
    final delta = finalCentroid - start;

    if (maxTouches == 2 && delta.distance < 26 && elapsed < 400) {
      widget.onTwoFingerTap?.call();
      return;
    }
    if (maxTouches >= 3 && delta.distance > 70) {
      if (delta.dx.abs() > delta.dy.abs()) {
        if (delta.dx < 0) {
          widget.onNextTab();
        } else {
          widget.onPrevTab();
        }
      } else {
        if (delta.dy < 0) {
          widget.onNextProfile();
        } else {
          widget.onPrevProfile();
        }
      }
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _touches.remove(event.pointer);
    if (_touches.isEmpty) {
      _initialCentroid = null;
      _maxTouches = 0;
    }
    _rightDragStart = null;
  }

  void _showHelp() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keyboard & gestures'),
        content: const SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Keyboard', style: TextStyle(fontWeight: FontWeight.w800)),
            SizedBox(height: 4),
            Text('Ctrl + Tab / Ctrl + Right  -  next tab'),
            Text('Ctrl + Shift + Tab / Ctrl + Left  -  previous tab'),
            Text('Ctrl + P  -  switch profile'),
            Text('Ctrl + F  -  search'),
            Text('F1  -  this help'),
            Text('Esc  -  back / close'),
            SizedBox(height: 12),
            Text('Mouse', style: TextStyle(fontWeight: FontWeight.w800)),
            SizedBox(height: 4),
            Text('Wheel  -  scroll'),
            Text('Drag  -  scroll horizontal shelves and the pager'),
            Text('Back / Forward buttons  -  back / forward'),
            Text('Right-drag left or right  -  switch tab'),
            SizedBox(height: 12),
            Text('Touch', style: TextStyle(fontWeight: FontWeight.w800)),
            SizedBox(height: 4),
            Text('2 fingers  -  scroll / pan (native)'),
            Text('2-finger tap  -  play / pause'),
            Text('3-finger swipe left/right  -  switch tab'),
            Text('3-finger swipe up/down  -  switch profile'),
            SizedBox(height: 8),
            Text('In the player: Space play/pause, arrows seek and volume, F resize, S player menu, P picture-in-picture, Esc close.', style: TextStyle(fontSize: 12)),
            Text('In shorts: Space play/pause, Up/Down next/previous, L like, D dislike, Esc close.', style: TextStyle(fontSize: 12)),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Got it'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: Focus(
        autofocus: true,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.tab, control: true): widget.onNextTab,
            const SingleActivator(LogicalKeyboardKey.tab, control: true, shift: true): widget.onPrevTab,
            const SingleActivator(LogicalKeyboardKey.arrowRight, control: true): widget.onNextTab,
            const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true): widget.onPrevTab,
            const SingleActivator(LogicalKeyboardKey.keyP, control: true): widget.onNextProfile,
            const SingleActivator(LogicalKeyboardKey.keyP, control: true, shift: true): widget.onPrevProfile,
            const SingleActivator(LogicalKeyboardKey.keyF, control: true): widget.onSearch,
            const SingleActivator(LogicalKeyboardKey.f1): _showHelp,
            const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop(),
          },
          child: widget.child,
        ),
      ),
    );
  }
}
