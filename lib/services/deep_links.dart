import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Receives `cloudstreamrepo://...` links handed to the app by Android
/// intents or Windows command-line arguments.
class DeepLinks {
  static const _windowsChannel = MethodChannel('streamix/window');
  static const _androidChannel = MethodChannel('streamix/deeplinks');

  /// Returns pending repository links once (consumed).
  static Future<List<String>> takePending() async {
    try {
      if (!kIsWeb && Platform.isWindows && defaultTargetPlatform == TargetPlatform.windows) {
        final link = await _windowsChannel.invokeMethod<String>('takeLaunchLink');
        return (link == null || link.isEmpty) ? const [] : [link];
      }
      final list = await _androidChannel.invokeListMethod<String>('takePending');
      return list ?? const [];
    } on MissingPluginException {
      return const [];
    } catch (e) {
      debugPrint('[deeplinks] takePending failed: $e');
      return const [];
    }
  }
}
