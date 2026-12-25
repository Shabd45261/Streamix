import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../design/tokens.dart';
import '../desktop/desktop_window.dart';

/// The app's own title bar on desktop.
///
/// The native title bar is hidden, so this row provides the drag area, the app
/// identity and the three window buttons. It stays out of the app's routing:
/// the player and shorts still cover the content area only.
class DesktopTitleBar extends StatefulWidget {
  const DesktopTitleBar({super.key});

  @override
  State<DesktopTitleBar> createState() => _DesktopTitleBarState();
}

class _DesktopTitleBarState extends State<DesktopTitleBar> with WindowListener {
  bool _maximized = false;
  bool _fullScreen = false;

  @override
  void initState() {
    super.initState();
    if (!DesktopWindow.supported) {
      return;
    }
    windowManager.addListener(this);
    DesktopWindow.fullScreen.addListener(_onFullScreenChanged);
    _refresh();
  }

  @override
  void dispose() {
    if (DesktopWindow.supported) {
      windowManager.removeListener(this);
      DesktopWindow.fullScreen.removeListener(_onFullScreenChanged);
    }
    super.dispose();
  }

  void _onFullScreenChanged() {
    if (mounted) setState(() => _fullScreen = DesktopWindow.fullScreen.value);
  }

  Future<void> _refresh() async {
    if (!DesktopWindow.supported) return;
    final max = await windowManager.isMaximized();
    // DesktopWindow is the single source of truth for full screen: on Windows
    // it is driven by the native runner, elsewhere by window_manager.
    final full = DesktopWindow.fullScreen.value;
    if (mounted) setState(() {
      _maximized = max;
      _fullScreen = full;
    });
  }

  @override
  void onWindowMaximize() => _refresh();

  @override
  void onWindowUnmaximize() => _refresh();

  @override
  void onWindowEnterFullScreen() => _refresh();

  @override
  void onWindowLeaveFullScreen() => _refresh();

  @override
  Widget build(BuildContext context) {
    if (!DesktopWindow.supported) return const SizedBox.shrink();
    // Full screen means full screen: no title bar, no window buttons. F11
    // (or the fullscreen button on the keyboard) is the way back.
    if (_fullScreen) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      child: SizedBox(
        height: 38,
        child: Row(children: [
          const SizedBox(width: Space.m),
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: const BorderRadius.all(Radius.circular(Radii.inner * 2)),
            ),
            alignment: Alignment.center,
            child: Text('S', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: scheme.onPrimary)),
          ),
          const SizedBox(width: Space.s),
          Text('Streamix', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant)),
          Expanded(
            child: DragToMoveArea(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onDoubleTap: () async {
                  if (await windowManager.isMaximized()) {
                    await windowManager.unmaximize();
                  } else {
                    await windowManager.maximize();
                  }
                },
                child: const SizedBox.expand(),
              ),
            ),
          ),
          _WindowButton(
            icon: Icons.remove_rounded,
            tooltip: 'Minimize',
            onTap: () => windowManager.minimize(),
          ),
          _WindowButton(
            icon: _maximized ? Icons.filter_none_rounded : Icons.crop_square_rounded,
            tooltip: _maximized ? 'Restore' : 'Maximize',
            onTap: () async {
              if (_maximized) {
                await windowManager.unmaximize();
              } else {
                await windowManager.maximize();
              }
            },
          ),
          _WindowButton(
            icon: _fullScreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
            tooltip: _fullScreen ? 'Exit full screen (F11)' : 'Full screen (F11)',
            onTap: DesktopWindow.toggleFullScreen,
          ),
          _WindowButton(
            icon: Icons.close_rounded,
            tooltip: 'Close',
            danger: true,
            onTap: () => windowManager.close(),
          ),
          const SizedBox(width: Space.xs),
        ]),
      ),
    );
  }
}

class _WindowButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool danger;

  const _WindowButton({required this.icon, required this.tooltip, required this.onTap, this.danger = false});

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = _hover
        ? (widget.danger ? scheme.error.withValues(alpha: .9) : scheme.onSurface.withValues(alpha: .08))
        : Colors.transparent;
    final fg = _hover && widget.danger ? scheme.onError : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Tooltip(
        message: widget.tooltip,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Container(
              width: 42,
              height: 30,
              decoration: BoxDecoration(color: bg, borderRadius: const BorderRadius.all(Radius.circular(Radii.inner * 2))),
              child: Icon(widget.icon, size: 16, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}
