import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:streamix_app/services/extension_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fetch the official repo over the real network', () async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    final manager = ExtensionManager.instance;
    final ok = await manager.addRepo('cspr');
    // ignore: avoid_print
    print('ok=$ok error=${manager.error} repos=${manager.repos.length} available=${manager.available.length}');
    for (final plugin in manager.available.take(5)) {
      // ignore: avoid_print
      print('- ${plugin.name} v${plugin.version} ${plugin.tvTypes}');
    }
    expect(ok, isTrue);
    expect(manager.available, isNotEmpty);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
