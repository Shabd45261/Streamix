import 'package:flutter/services.dart';

class SystemChannel {
  static const _channel = MethodChannel('streamix/system');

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

  static Future<bool> enterPip() async {
    try {
      return await _channel.invokeMethod<bool>('enterPip') ?? false;
    } catch (_) {
      return false;
    }
  }
}
