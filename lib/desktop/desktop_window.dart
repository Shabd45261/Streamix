import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../services/provider_registry.dart';

/// Desktop window policy.
///
/// One window for every desktop size: the app adapts through [WindowClass],
/// never by opening a different shell. This class only owns the OS-level
/// concerns — minimum size, a hidden native title bar with the app's own
/// chrome, and bounds that survive a restart.
///
/// Bounds are written three ways so a crash or a hard kill can never lose a
/// resize: on every resize/move event (debounced), on a 5 s heartbeat, and
/// right before a close. Close is intercepted with `setPreventClose` so the
/// async save finishes before the window is destroyed.
abstract final class DesktopWindow {
  static const Size minSize = Size(480, 640);

  static bool get supported =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  static SharedPreferences? _prefs;
  static Timer? _saveTimer;
  static bool _ready = false;

  /// Windows talks to the native runner for full screen: the window_manager
  /// plugin leaves the taskbar visible when the window was maximised and gets
  /// confused by the hidden title bar.
  static const _windowChannel = MethodChannel('streamix/window');
  static bool get _nativeFullScreen => !kIsWeb && Platform.isWindows;

  /// Whether the window is currently in OS full screen. Widgets that draw
  /// their own chrome (title bar, app header) listen to this and hide.
  static final ValueNotifier<bool> fullScreen = ValueNotifier<bool>(false);

  static Future<void> init() async {
    if (!supported) return;
    await windowManager.ensureInitialized();
    _prefs = await SharedPreferences.getInstance();

    final savedWidth = _prefs?.getDouble('window.width');
    final savedHeight = _prefs?.getDouble('window.height');
    final savedX = _prefs?.getDouble('window.x');
    final savedY = _prefs?.getDouble('window.y');
    final hasSaved = savedWidth != null && savedHeight != null;
    // Windows reports a minimized window as -32000,-32000; a monitor that no
    // longer exists leaves other off-screen coordinates. Only restore a
    // position that is plausibly on screen, otherwise the window would start
    // invisible with just a taskbar entry.
    final savedPosValid = savedX != null &&
        savedY != null &&
        savedX > -1000 &&
        savedY > -1000 &&
        savedX < 32000 &&
        savedY < 32000;
    // A corrupt position means the whole saved geometry came from a
    // minimized/hidden window, so the size is not trustworthy either.
    final restoreSaved = hasSaved && savedPosValid;

    final options = WindowOptions(
      size: restoreSaved
          ? Size(
              savedWidth.clamp(minSize.width, 10000),
              savedHeight.clamp(minSize.height, 10000),
            )
          : const Size(1280, 820),
      minimumSize: minSize,
      center: !restoreSaved,
      backgroundColor: Colors.black,
      skipTaskbar: false,
      title: 'Streamix',
      titleBarStyle: TitleBarStyle.hidden,
    );

    await windowManager.waitUntilReadyToShow(options, () async {
      // Intercept WM_CLOSE so the bounds are written before the window goes.
      await windowManager.setPreventClose(true);
      await windowManager.show();
      await windowManager.focus();
      if (restoreSaved) {
        try {
          await windowManager.setPosition(Offset(savedX, savedY));
        } catch (_) {
          // Off-screen coordinates from a removed monitor: stay centred.
        }
      }
    });

    _ready = true;
    windowManager.addListener(_WindowBounds());
    if (_nativeFullScreen) {
      try {
        fullScreen.value =
            await _windowChannel.invokeMethod<bool>('isFullScreen') ?? false;
      } catch (_) {
        fullScreen.value = false;
      }
    } else {
      fullScreen.value = await windowManager.isFullScreen();
    }
    Timer.periodic(const Duration(seconds: 5), (_) => save());
    // Keep the very first launch's default bounds on disk too.
    save();
  }

  /// Writes the current bounds immediately. Skipped while maximised or in
  /// full screen so the restore opens at the last normal size.
  static Future<void> save() async {
    if (!supported || !_ready) return;
    try {
      if (fullScreen.value) return;
      if (await windowManager.isMaximized()) return;
      if (await windowManager.isFullScreen()) return;
      // Minimized windows report -32000,-32000: saving that would restore the
      // app off-screen on the next launch.
      if (await windowManager.isMinimized()) return;
      final size = await windowManager.getSize();
      final pos = await windowManager.getPosition();
      if (pos.dx <= -1000 || pos.dy <= -1000) return;
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      final same = prefs.getDouble('window.width') == size.width &&
          prefs.getDouble('window.height') == size.height &&
          prefs.getDouble('window.x') == pos.dx &&
          prefs.getDouble('window.y') == pos.dy;
      if (same) return;
      await prefs.setDouble('window.width', size.width);
      await prefs.setDouble('window.height', size.height);
      await prefs.setDouble('window.x', pos.dx);
      await prefs.setDouble('window.y', pos.dy);
    } catch (_) {}
  }

  /// Debounced save for resize/move storms.
  static void saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), save);
  }

  static Future<void> toggleFullScreen() async {
    if (!supported) return;
    if (_nativeFullScreen) {
      final next = !fullScreen.value;
      try {
        final actual =
            await _windowChannel.invokeMethod<bool>('setFullScreen', next);
        fullScreen.value = actual ?? next;
      } catch (_) {
        fullScreen.value = next;
      }
      return;
    }
    final full = await windowManager.isFullScreen();
    await windowManager.setFullScreen(!full);
    fullScreen.value = !full;
  }
}

class _WindowBounds extends WindowListener {
  static bool _closing = false;

  @override
  void onWindowResize() => DesktopWindow.saveSoon();

  @override
  void onWindowResized() => DesktopWindow.saveSoon();

  @override
  void onWindowMove() => DesktopWindow.saveSoon();

  @override
  void onWindowMoved() => DesktopWindow.saveSoon();

  @override
  void onWindowEnterFullScreen() => DesktopWindow.fullScreen.value = true;

  @override
  void onWindowLeaveFullScreen() => DesktopWindow.fullScreen.value = false;

  @override
  void onWindowClose() {
    _close();
  }

  /// Saves, releases the close guard and lets the OS close the window through
  /// the normal path. Calling `destroy()` straight from the WM_CLOSE callback
  /// tears the engine down mid-frame and crashes inside flutter_windows.dll.
  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    await DesktopWindow.save();
    // Stop the desktop extension host JVM explicitly instead of relying on
    // stdin closing when the process dies.
    try {
      await ProviderRegistry.instance.shutdown();
    } catch (_) {}
    try {
      await windowManager.setPreventClose(false);
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await windowManager.close();
  }
}
