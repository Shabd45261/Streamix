import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class SystemChannel {
  static const _channel = MethodChannel('streamix/system');

  static final ValueNotifier<bool> _pipMode = ValueNotifier<bool>(false);

  /// True while Android is showing the activity in a picture-in-picture
  /// window. The player hides its controls instead of cropping them.
  static ValueListenable<bool> get pipMode {
    _ensurePipHandler();
    return _pipMode;
  }

  static bool _pipHandlerSet = false;

  static void _ensurePipHandler() {
    if (_pipHandlerSet) return;
    _pipHandlerSet = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'pipModeChanged') {
        _pipMode.value = call.arguments == true;
      }
      return null;
    });
  }

  static Future<void> setVolume(double value) async {
    try {
      await _channel.invokeMethod('setVolume', value.clamp(0.0, 1.0));
    } catch (_) {}
  }

  static Future<void> setBrightness(double value) async {
    try {
      await _channel.invokeMethod('setBrightness', value.clamp(0.0, 1.0));
    } catch (_) {}
  }

  static Future<void> keepScreenOn(bool on) async {
    try {
      await _channel.invokeMethod('keepScreenOn', on);
    } catch (_) {}
  }

  /// The platform WebView user agent (Google refuses embedded-WebView sign-in).
  static Future<String?> webViewUserAgent() async {
    try {
      return await _channel.invokeMethod<String>('webViewUserAgent');
    } catch (_) {
      return null;
    }
  }

  /// The WebView cookie header for [url] (used to take over a YouTube
  /// sign-in from the in-app browser).
  static Future<String?> getCookie(String url) async {
    try {
      return await _channel.invokeMethod<String>('getCookie', url);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearCookies() async {
    try {
      await _channel.invokeMethod('clearCookies');
    } catch (_) {}
  }

  static Future<bool> enterPip({double aspectRatio = 16 / 9}) async {
    try {
      await setPipEnabled(false, aspectRatio: aspectRatio);
      return await _channel.invokeMethod<bool>('enterPip') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Lets Android enter PiP automatically when the user swipes home while the
  /// player is open. [aspectRatio] keeps the PiP window shaped like the video.
  static Future<void> setPipEnabled(
    bool enabled, {
    double aspectRatio = 16 / 9,
  }) async {
    try {
      await _channel.invokeMethod('setPipEnabled', {
        'enabled': enabled,
        'aspect': aspectRatio,
      });
    } catch (_) {}
  }
}
