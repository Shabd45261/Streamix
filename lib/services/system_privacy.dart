import 'package:flutter/services.dart';

/// Small bridge to the Android window flags used for the private profile.
class SystemPrivacy {
  static const _channel = MethodChannel('streamix/system');

  static Future<void> setSecure(bool enabled) async {
    try {
      await _channel.invokeMethod('setSecure', enabled);
    } catch (_) {}
  }
}
