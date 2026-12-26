import 'package:flutter_test/flutter_test.dart';
import 'package:streamix_app/services/update_service.dart';

void main() {
  group('UpdateService', () {
    test('normalizeVersion extracts semver from tags', () {
      expect(UpdateService.normalizeVersion('v1.2.3-pc'), '1.2.3');
      expect(UpdateService.normalizeVersion('1.2.3'), '1.2.3');
      expect(UpdateService.normalizeVersion('release-2.0.1'), '2.0.1');
      expect(UpdateService.normalizeVersion('nope'), '');
    });

    test('compareVersions orders semver correctly', () {
      expect(UpdateService.compareVersions('1.2.3', '1.2.3'), 0);
      expect(UpdateService.compareVersions('1.2.4', '1.2.3'), greaterThan(0));
      expect(UpdateService.compareVersions('1.3.0', '1.2.9'), greaterThan(0));
      expect(UpdateService.compareVersions('2.0.0', '1.9.9'), greaterThan(0));
      expect(UpdateService.compareVersions('1.2.3', '1.2.4'), lessThan(0));
    });

    test('pickChecksumUrl selects platform checksum asset', () {
      final assets = [
        {'name': 'StreamixSetup.exe', 'browser_download_url': 'https://example.com/StreamixSetup.exe'},
        {'name': 'StreamixSetup.exe.sha256', 'browser_download_url': 'https://example.com/StreamixSetup.exe.sha256'},
        {'name': 'Streamix-flutter-latest.apk.sha256', 'browser_download_url': 'https://example.com/app.sha256'},
      ];
      expect(UpdateService.pickChecksumUrl(assets, isWindows: true), 'https://example.com/StreamixSetup.exe.sha256');
      expect(UpdateService.pickChecksumUrl(assets, isWindows: false), 'https://example.com/app.sha256');
    });
  });
}
