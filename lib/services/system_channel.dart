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

  static Future<bool> enterPip() async {
    try {
      return await _channel.invokeMethod<bool>('enterPip') ?? false;
    } catch (_) {
      return false;
    }
  }
}
