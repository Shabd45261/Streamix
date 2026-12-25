import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:streamix_app/app_version.dart';
import 'package:streamix_app/services/update_service.dart';

void main() {
  group('Release version', () {
    test('pubspec, app_version and UpdateService agree', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$', multiLine: true).firstMatch(pubspec);
      expect(match, isNotNull, reason: 'pubspec.yaml needs version: X.Y.Z+N');
      expect(match!.group(1), kAppVersion);
      expect(match.group(2), kAppBuild);
      expect(UpdateService.currentVersion, kAppVersion);
      expect(kAppVersionLabel, '$kAppVersion+$kAppBuild');
      expect(kAppUserAgent, 'Streamix/$kAppVersion');
    });

    test('normalizeVersion extracts the numeric release from tags', () {
      expect(UpdateService.normalizeVersion('v1.2.3-pc'), '1.2.3');
      expect(UpdateService.normalizeVersion('1.10.0-flutter'), '1.10.0');
      expect(UpdateService.normalizeVersion('nightly'), '');
    });

    test('compareVersions orders numeric components', () {
      expect(UpdateService.compareVersions('1.1.2', '1.1.1'), greaterThan(0));
      expect(UpdateService.compareVersions('1.1.2', '1.1.2'), 0);
      expect(UpdateService.compareVersions('1.2.0', '1.10.0'), lessThan(0));
      expect(UpdateService.compareVersions('1.1.10', '1.1.9'), greaterThan(0));
    });

    test('pickAssetUrl ranks Windows installer above zip regardless of order', () {
      final assets = <Map>[
        {'name': 'StreamixSetup.exe.blockmap', 'browser_download_url': 'https://x/blockmap'},
        {'name': 'Streamix-windows-latest.zip', 'browser_download_url': 'https://x/zip'},
        {'name': 'StreamixSetup.exe', 'browser_download_url': 'https://x/exe'},
      ];
      expect(UpdateService.pickAssetUrl(assets, isWindows: true), 'https://x/exe');
      expect(UpdateService.pickAssetUrl(assets.reversed.toList(), isWindows: true), 'https://x/exe');
      expect(
        UpdateService.pickAssetUrl([
          {'name': 'Streamix-windows-latest.zip', 'browser_download_url': 'https://x/zip'},
        ], isWindows: true),
        'https://x/zip',
      );
      expect(UpdateService.pickAssetUrl(const [], isWindows: true), isNull);
    });

    test('pickAssetUrl prefers the phone APK on Android', () {
      final assets = <Map>[
        {'name': 'Streamix-androidtv-latest.apk', 'browser_download_url': 'https://x/tv'},
        {'name': 'Streamix-flutter-latest.apk', 'browser_download_url': 'https://x/phone'},
        {'name': 'app-release.apk', 'browser_download_url': 'https://x/other'},
      ];
      expect(UpdateService.pickAssetUrl(assets, isWindows: false), 'https://x/phone');
      expect(
        UpdateService.pickAssetUrl(assets.sublist(0, 1), isWindows: false),
        'https://x/tv',
      );
      expect(
        UpdateService.pickAssetUrl(assets.sublist(2), isWindows: false),
        'https://x/other',
      );
      expect(UpdateService.pickAssetUrl(const [], isWindows: false), isNull);
    });
  });

  group('Source text hygiene', () {
    test('no replacement characters or UTF-8 mojibake in lib/', () {
      final bad = RegExp('\uFFFD|\u00e2\u20ac|\u00c2\u00b7');
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final text = entity.readAsStringSync();
        if (bad.hasMatch(text)) offenders.add(entity.path);
      }
      expect(offenders, isEmpty);
    });
  });
}
