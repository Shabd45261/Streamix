import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:streamix_app/app_state.dart';
import 'package:streamix_app/app_version.dart';
import 'package:streamix_app/models.dart';
import 'package:streamix_app/player_session.dart';
import 'package:streamix_app/services/diagnostics.dart';
import 'package:streamix_app/services/extension_bridge.dart';
import 'package:streamix_app/services/extension_manager.dart';

void main() {
  group('DesktopExtensionBridge runtime discovery', () {
    test('jar candidates are ordered env, bundled, dev output', () {
      final list = DesktopExtensionBridge.jarCandidates(
        exeDir: r'C:\App',
        cwd: r'C:\Work',
        env: const {'STREAMIX_EXTHOST_JAR': r'D:\custom\host.jar'},
      );
      expect(list.first, r'D:\custom\host.jar');
      expect(list[1], 'C:\\App\\exthost\\streamix-exthost.jar');
      expect(list[2], 'C:\\App\\streamix-exthost.jar');
      expect(list[3], 'C:\\Work\\exthost\\streamix-exthost.jar');
      expect(list[4], 'C:\\Work\\desktop_ext_host\\build\\dist\\streamix-exthost.jar');
      // Without the env override the bundled path wins.
      final plain = DesktopExtensionBridge.jarCandidates(exeDir: r'C:\App', cwd: r'C:\Work', env: const {});
      expect(plain.first, 'C:\\App\\exthost\\streamix-exthost.jar');
    });

    test('java candidates prefer the bundled runtime over JAVA_HOME', () {
      final list = DesktopExtensionBridge.javaCandidates(
        exeDir: r'C:\App',
        cwd: r'C:\Work',
        env: const {'JAVA_HOME': r'C:\Java'},
        exeName: 'java.exe',
      );
      expect(list, [
        'C:\\App\\exthost\\runtime\\bin\\java.exe',
        'C:\\Work\\exthost\\runtime\\bin\\java.exe',
        'C:\\Work\\desktop_ext_host\\runtime\\bin\\java.exe',
        'C:\\Java\\bin\\java.exe',
      ]);
      final withOverride = DesktopExtensionBridge.javaCandidates(
        exeDir: r'C:\App',
        cwd: r'C:\Work',
        env: const {'STREAMIX_JAVA_EXE': r'D:\jdk\bin\java.exe'},
        exeName: 'java.exe',
      );
      expect(withOverride.first, r'D:\jdk\bin\java.exe');
    });

    test('locateJar and locateJava find files under a temp root', () async {
      final tmp = await Directory.systemTemp.createTemp('streamix_exthost_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });
      final exeDir = Directory('${tmp.path}${Platform.pathSeparator}app').path;
      final runtimeBin = Directory('$exeDir${Platform.pathSeparator}exthost${Platform.pathSeparator}runtime${Platform.pathSeparator}bin');
      await runtimeBin.create(recursive: true);
      final javaFile = File('${runtimeBin.path}${Platform.pathSeparator}java.exe');
      await javaFile.writeAsString('stub');
      final jarFile = File('$exeDir${Platform.pathSeparator}exthost${Platform.pathSeparator}${DesktopExtensionBridge.jarName}');
      await jarFile.writeAsString('stub');
      final cwd = Directory('${tmp.path}${Platform.pathSeparator}empty').path;

      expect(await DesktopExtensionBridge.locateJar(exeDir: exeDir, cwd: cwd, env: const {}), jarFile.absolute.path);
      expect(
        await DesktopExtensionBridge.locateJava(exeDir: exeDir, cwd: cwd, env: const {}, exeName: 'java.exe', probePath: false),
        javaFile.path,
      );
      // Nothing at all → null rather than a throw.
      expect(
        await DesktopExtensionBridge.locateJar(exeDir: cwd, cwd: cwd, env: const {}),
        isNull,
      );
    });
  });

  group('ExtensionManager.verifyFileHash', () {
    final bytes = utf8.encode('streamix extension payload');
    final md5Hex = md5.convert(bytes).toString();
    final shaHex = sha256.convert(bytes).toString();

    test('accepts matching md5 and sha256 digests, case-insensitively', () {
      expect(ExtensionManager.verifyFileHash(md5Hex, bytes), isTrue);
      expect(ExtensionManager.verifyFileHash(md5Hex.toUpperCase(), bytes), isTrue);
      expect(ExtensionManager.verifyFileHash(shaHex, bytes), isTrue);
      expect(ExtensionManager.verifyFileHash('  $shaHex  ', bytes), isTrue);
    });

    test('rejects mismatched digests', () {
      expect(ExtensionManager.verifyFileHash('0' * 32, bytes), isFalse);
      expect(ExtensionManager.verifyFileHash('0' * 64, bytes), isFalse);
    });

    test('empty or unknown digest formats do not block installs', () {
      expect(ExtensionManager.verifyFileHash('', bytes), isTrue);
      expect(ExtensionManager.verifyFileHash('   ', bytes), isTrue);
      expect(ExtensionManager.verifyFileHash('not-a-real-hash', bytes), isTrue);
    });
  });

  group('PlayerSession.parseSubtitles', () {
    test('parses SRT, strips HTML/ASS tags and sorts cues', () {
      const raw = '2\r\n00:00:05,500 --> 00:00:07,000\r\n<i>Second</i> line\r\n\r\n'
          '1\r\n00:00:01,000 --> 00:00:03,250\r\n{\\an8}First\r\n';
      final cues = PlayerSession.parseSubtitles(raw);
      expect(cues, hasLength(2));
      expect(cues.first.text, 'First');
      expect(cues.first.start, const Duration(seconds: 1));
      expect(cues.first.end, const Duration(seconds: 3, milliseconds: 250));
      expect(cues.last.text, 'Second line');
    });

    test('parses WebVTT with mm:ss timestamps and multi-line text', () {
      const raw = 'WEBVTT\n\n00:01.000 --> 00:02.500\nHello\nworld\n\n'
          '00:00:10.000 --> 00:00:12.000\nLater\n';
      final cues = PlayerSession.parseSubtitles(raw);
      expect(cues, hasLength(2));
      expect(cues.first.start, const Duration(seconds: 1));
      expect(cues.first.text, 'Hello\nworld');
      expect(cues.last.start, const Duration(seconds: 10));
    });

    test('ignores blocks without a timestamp', () {
      expect(PlayerSession.parseSubtitles('just some text\n\nmore text'), isEmpty);
    });
  });

  group('Diagnostics', () {
    test('ring buffer keeps the newest lines and reports app version', () async {
      final d = Diagnostics.instance;
      for (var i = 0; i < 400; i++) {
        d.log('line $i');
      }
      expect(d.lines.length, lessThanOrEqualTo(300));
      final report = await d.buildReport();
      expect(report, contains('Streamix diagnostics'));
      expect(report, contains('line 399'));
    });
  });

  group('Release docs consistency', () {
    test('README and release notes describe this version', () {
      final readme = File('README.md').readAsStringSync();
      final notes = File('RELEASE_NOTES.md').readAsStringSync();
      expect(readme, contains(kAppVersion));
      expect(notes, contains('# Streamix $kAppVersion'));
      expect(notes, contains(kAppVersionLabel));
    });

    test('installer script version matches app_version', () {
      final nsi = File('../installer/Streamix.nsi');
      if (!nsi.existsSync()) return;
      final text = nsi.readAsStringSync();
      expect(text, contains('!define VERSION "$kAppVersion"'));
      expect(text, contains('VIProductVersion "$kAppVersion.0"'));
    });
  });

  group('AppState backup/import', () {
    test('exports and restores profile data and playback prefs', () async {
      SharedPreferences.setMockInitialValues({
        'pos_movie1': 123000,
        'ui_default_speed': 1.5,
        'provider_movies': 'provX',
      });
      final app = AppState();
      await app.init();
      app.addToWatchlist(SavedEntry(id: 'm1', title: 'Movie 1', type: 'movie', poster: '', subtitle: '', savedAt: DateTime(2026, 1, 1).millisecondsSinceEpoch));
      final backup = app.exportUserData();

      SharedPreferences.setMockInitialValues({});
      final restored = AppState();
      await restored.init();
      final msg = await restored.importUserData(backup);
      expect(msg, contains('Imported data'));
      expect(restored.watchlist.any((e) => e.id == 'm1'), isTrue);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getInt('pos_movie1'), 123000);
      expect(sp.getDouble('ui_default_speed'), 1.5);
      expect(sp.getString('provider_movies'), 'provX');
    });
  });
}
