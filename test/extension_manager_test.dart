import 'package:flutter_test/flutter_test.dart';

import 'package:streamix_app/services/extension_manager.dart';

void main() {
  group('ExtensionManager.resolve', () {
    test('expands known shortcodes', () {
      final url = ExtensionManager.instance.resolve('cspr');
      expect(url, startsWith('https://'));
      expect(url, contains('repo.json'));
    });

    test('keeps full URLs', () {
      const url = 'https://example.com/repo.json';
      expect(ExtensionManager.instance.resolve(url), url);
    });

    test('adds https to bare hosts', () {
      expect(ExtensionManager.instance.resolve('example.com/repo.json'), 'https://example.com/repo.json');
    });

    test('ignores blank input', () {
      expect(ExtensionManager.instance.resolve('   '), '');
    });

    test('expands cloudstreamrepo install links', () {
      expect(
        ExtensionManager.instance.resolve('cloudstreamrepo://raw.githubusercontent.com/self-similarity/MegaRepo/builds/repo.json'),
        'https://raw.githubusercontent.com/self-similarity/MegaRepo/builds/repo.json',
      );
      expect(
        ExtensionManager.instance.resolve('cloudstreamrepo://https://example.com/repo.json'),
        'https://example.com/repo.json',
      );
    });
  });

  group('repository models', () {
    test('repo round-trips through JSON', () {
      const repo = ExtensionRepo(
        url: 'https://example.com/repo.json',
        name: 'Example',
        description: 'Test repo',
        iconUrl: 'https://example.com/icon.png',
        pluginLists: ['https://example.com/plugins.json'],
      );
      final back = ExtensionRepo.fromJson(repo.toJson());
      expect(back.url, repo.url);
      expect(back.name, repo.name);
      expect(back.pluginLists, repo.pluginLists);
    });

    test('plugin parses a CloudStream plugin entry', () {
      final plugin = ExtensionPlugin.fromJson({
        'url': 'https://example.com/builds/Test.cs3',
        'status': 1,
        'version': 7,
        'name': 'Test Provider',
        'internalName': 'TestProvider',
        'authors': ['someone'],
        'description': 'A provider',
        'language': 'en',
        'tvTypes': ['Movie', 'TvSeries'],
        'iconUrl': 'https://example.com/icon.png',
        'apiVersion': 1,
        'fileHash': 'sha256-abc',
      }, repoName: 'Example');
      expect(plugin.internalName, 'TestProvider');
      expect(plugin.version, 7);
      expect(plugin.tvTypes, ['Movie', 'TvSeries']);
      expect(plugin.working, isTrue);
      expect(plugin.repoName, 'Example');
    });

    test('installed extension round-trips and keeps enabled state', () {
      const ext = InstalledExtension(
        internalName: 'TestProvider',
        name: 'Test Provider',
        version: 7,
        path: r'D:\ext\TestProvider-7.cs3',
        authors: ['someone'],
        enabled: false,
      );
      final back = InstalledExtension.fromJson(ext.toJson());
      expect(back.internalName, ext.internalName);
      expect(back.enabled, isFalse);
      expect(back.copyWith(enabled: true).enabled, isTrue);
    });
  });
}
