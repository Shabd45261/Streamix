import 'dart:convert';

import '../app_version.dart';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One CloudStream extension repository (a `repo.json`).
class ExtensionRepo {
  final String url;
  final String name;
  final String description;
  final String iconUrl;
  final List<String> pluginLists;

  const ExtensionRepo({
    required this.url,
    this.name = '',
    this.description = '',
    this.iconUrl = '',
    this.pluginLists = const [],
  });

  Map<String, dynamic> toJson() => {
        'url': url,
        'name': name,
        'description': description,
        'iconUrl': iconUrl,
        'pluginLists': pluginLists,
      };

  factory ExtensionRepo.fromJson(Map<String, dynamic> j) => ExtensionRepo(
        url: j['url'] as String? ?? '',
        name: j['name'] as String? ?? '',
        description: j['description'] as String? ?? '',
        iconUrl: j['iconUrl'] as String? ?? '',
        pluginLists: (j['pluginLists'] as List? ?? const []).map((e) => e.toString()).toList(),
      );
}

/// One plugin entry from a repository's plugin list.
class ExtensionPlugin {
  final String internalName;
  final String name;
  final int version;
  final String description;
  final List<String> authors;
  final String language;
  final List<String> tvTypes;
  final String url;
  final int status;
  final int apiVersion;
  final String fileHash;
  final String iconUrl;
  final String repositoryUrl;
  final String repoName;
  final String repoUrl;
  final int fileSize;

  const ExtensionPlugin({
    required this.internalName,
    required this.name,
    required this.version,
    required this.url,
    this.description = '',
    this.authors = const [],
    this.language = '',
    this.tvTypes = const [],
    this.status = 1,
    this.apiVersion = 1,
    this.fileHash = '',
    this.iconUrl = '',
    this.repositoryUrl = '',
    this.repoName = '',
    this.repoUrl = '',
    this.fileSize = 0,
  });

  /// `status`: 0 down, 1 working, 2 slow, 3 beta only.
  bool get working => status == 1 || status == 3;

  factory ExtensionPlugin.fromJson(Map j, {String repoName = '', String repoUrl = ''}) => ExtensionPlugin(
        internalName: (j['internalName'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        version: int.tryParse((j['version'] ?? 0).toString()) ?? 0,
        description: (j['description'] ?? '').toString(),
        authors: (j['authors'] as List? ?? const []).map((e) => e.toString()).toList(),
        language: (j['language'] ?? '').toString(),
        tvTypes: (j['tvTypes'] as List? ?? const []).map((e) => e.toString()).toList(),
        url: (j['url'] ?? '').toString(),
        status: int.tryParse((j['status'] ?? 1).toString()) ?? 1,
        apiVersion: int.tryParse((j['apiVersion'] ?? 1).toString()) ?? 1,
        fileHash: (j['fileHash'] ?? '').toString(),
        iconUrl: (j['iconUrl'] ?? '').toString(),
        repositoryUrl: (j['repositoryUrl'] ?? '').toString(),
        repoName: repoName,
        repoUrl: repoUrl,
        fileSize: int.tryParse((j['fileSize'] ?? 0).toString()) ?? 0,
      );
}

/// A downloaded extension package (`.cs3`) on disk.
class InstalledExtension {
  final String internalName;
  final String name;
  final int version;
  final String path;
  final String iconUrl;
  final List<String> authors;
  final List<String> tvTypes;
  final String language;
  final bool enabled;
  final String repoUrl;

  const InstalledExtension({
    required this.internalName,
    required this.name,
    required this.version,
    required this.path,
    this.iconUrl = '',
    this.authors = const [],
    this.tvTypes = const [],
    this.language = '',
    this.enabled = true,
    this.repoUrl = '',
  });

  InstalledExtension copyWith({bool? enabled}) => InstalledExtension(
        internalName: internalName,
        name: name,
        version: version,
        path: path,
        iconUrl: iconUrl,
        authors: authors,
        tvTypes: tvTypes,
        language: language,
        enabled: enabled ?? this.enabled,
        repoUrl: repoUrl,
      );

  Map<String, dynamic> toJson() => {
        'internalName': internalName,
        'name': name,
        'version': version,
        'path': path,
        'iconUrl': iconUrl,
        'authors': authors,
        'tvTypes': tvTypes,
        'language': language,
        'enabled': enabled,
        'repoUrl': repoUrl,
      };

  factory InstalledExtension.fromJson(Map<String, dynamic> j) => InstalledExtension(
        internalName: j['internalName'] as String? ?? '',
        name: j['name'] as String? ?? '',
        version: (j['version'] as num?)?.toInt() ?? 0,
        path: j['path'] as String? ?? '',
        iconUrl: j['iconUrl'] as String? ?? '',
        authors: (j['authors'] as List? ?? const []).map((e) => e.toString()).toList(),
        tvTypes: (j['tvTypes'] as List? ?? const []).map((e) => e.toString()).toList(),
        language: j['language'] as String? ?? '',
        enabled: j['enabled'] as bool? ?? true,
        repoUrl: j['repoUrl'] as String? ?? '',
      );
}

/// CloudStream extension repositories, plugin lists and downloaded packages.
///
/// This is the data half of CloudStream's extension system: add a repository
/// by URL or shortcode, read its plugin lists, download/update/remove the
/// `.cs3` packages and remember which are enabled. Executing the packages
/// needs a native CloudStream runtime host (see the README in each repo); the
/// manager deliberately does not pretend to run them.
class ExtensionManager extends ChangeNotifier {
  ExtensionManager._();
  static final ExtensionManager instance = ExtensionManager._();

  static const _reposKey = 'ext_repos';
  static const _installedKey = 'ext_installed';

  /// Community shortcodes for the maintained repositories (the same list the
  /// CloudStream wiki documents). Anything else can be pasted as a full URL.
  static const shortcodes = <String, String>{
    'cspr': 'https://raw.githubusercontent.com/recloudstream/extensions/master/repo.json',
    'megarepo': 'https://raw.githubusercontent.com/self-similarity/MegaRepo/builds/repo.json',
    'csx': 'https://raw.githubusercontent.com/SaurabhKaperwan/CSX/builds/CS.json',
    'raghav766': 'https://raw.githubusercontent.com/KSHITIJ8473/raghav/builds/repo.json',
    'eclp1': 'https://cs.eclipsia.dpdns.org/repo.json',
    'indflix': 'https://raw.githubusercontent.com/dipender98/Indflix/builds/repo.json',
    'cloudx': 'https://raw.githubusercontent.com/Asm0d3usX/CloudX/builds/repo.json',
    'gior': 'https://raw.githubusercontent.com/doGior/doGiorsHadEnough/refs/heads/builds/repo.json',
    'cskarma': 'https://raw.githubusercontent.com/Kraptor123/cs-Karma/refs/heads/master/repo.json',
    'strr': 'https://raw.githubusercontent.com/redblacker8/storm-ext/refs/heads/builds/repo.json',
    'reflex1337': 'https://raw.githubusercontent.com/Reflex755/ReflexRepo/refs/heads/builds/repo.json',
    'flummox': 'https://raw.githubusercontent.com/FlummoxGamer/FLUMMOX-Repo/builds/repo.json',
    'luna712': 'https://raw.githubusercontent.com/Luna712/Luna712-CloudStream-Extensions/28885d17ceb7f24782b732b6056085c14c1fd027/repo.json',
    'redowan': 'https://raw.githubusercontent.com/redowan99/Redowan-CloudStream/master/repo.json',
    'arb': 'https://raw.githubusercontent.com/Abodabodd/re-3arabi/refs/heads/main/repo',
    'iq3': 'https://raw.githubusercontent.com/mo7AmMeD64/cs-ar/main/repo/repo.json',
    'mehdigm': 'https://raw.githubusercontent.com/mehdigm4life/mehdigm-stream/main/Mehdi.json',
    'cartoony': 'https://raw.githubusercontent.com/med1245/cartoonyrepo/builds/repo.json',
    'frpr': 'https://raw.githubusercontent.com/yorik100/Cloudstream/refs/heads/builds/repo.json',
    'gpr': 'https://raw.githubusercontent.com/Bnyro/GermanProviders/refs/heads/master/repo.json',
    'diegon7': 'https://pastebin.com/raw/qndZtL6D',
    'cakes': 'https://codeberg.org/CakesTwix/cloudstream-extensions-uk/raw/branch/master/repo.json',
    'lietrepo': 'https://raw.githubusercontent.com/lawlietbr/lietrepo/refs/heads/main/builds/repo.json',
    'anicompat': 'https://raw.githubusercontent.com/CranberrySoup/AniyomiCompatExtension/master/repo.json',
    'phisherrepo': 'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-phisher/refs/heads/builds/repo.json',
    'cncv': 'https://raw.githubusercontent.com/NivinCNC/CNCVerse-Cloud-Stream-Extension/refs/heads/builds/CNC.json',
    'saim': 'https://raw.githubusercontent.com/saimuelbr/saimuelrepo/refs/heads/main/builds/repo.json',
    'viet': 'https://gitlab.com/tearrs/cloudstream-vietnamese/-/raw/main/repo.json',
    'desi': 'https://raw.githubusercontent.com/Faisal0786/Desi/main/repo.json',
    'csgames': 'https://raw.githubusercontent.com/errorcode26/Ayu-CloudStream-Games/builds/repo.json',
    'plavio': 'https://raw.githubusercontent.com/kotlinsyd/plaviohd/builds/repo.json',
    'bigbullapp': 'https://raw.githubusercontent.com/F0Rextasy/bigbullapp-cs/refs/heads/master/repo.json',
  };

  static const _ua = '$kAppUserAgent (Flutter; CloudStream extension manager)';

  final List<ExtensionRepo> _repos = [];
  final Map<String, InstalledExtension> _installed = {};
  List<ExtensionPlugin> _available = const [];
  bool _loading = false;
  String? _error;
  String? _notice;
  bool _loaded = false;

  List<ExtensionRepo> get repos => List.unmodifiable(_repos);
  List<ExtensionPlugin> get available => _available;
  List<InstalledExtension> get installed => _installed.values.toList();
  bool get loading => _loading;
  String? get error => _error;

  /// Non-fatal warning from the last install (for example a plugin marked
  /// slow/beta or a file size that differs from the repository listing).
  String? get notice => _notice;

  Future<void> load() async {
    await loadCached();
    if (_repos.isNotEmpty) await refresh();
  }

  /// Reads the saved repositories and downloaded extensions from disk without
  /// touching the network. [load] calls this before refreshing; the provider
  /// registry uses it alone so a home-screen load never waits on repositories.
  Future<void> loadCached() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final sp = await SharedPreferences.getInstance();
      final repos = sp.getString(_reposKey);
      if (repos != null) {
        for (final e in (jsonDecode(repos) as List)) {
          if (e is Map) _repos.add(ExtensionRepo.fromJson(Map<String, dynamic>.from(e)));
        }
      }
      final installed = sp.getString(_installedKey);
      if (installed != null) {
        for (final e in (jsonDecode(installed) as List)) {
          if (e is Map) {
            final ext = InstalledExtension.fromJson(Map<String, dynamic>.from(e));
            if (ext.internalName.isNotEmpty) _installed[ext.internalName] = ext;
          }
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  /// Accepts a full repo URL, a bare host/path, a known shortcode or a
  /// `cloudstreamrepo://` install link.
  String resolve(String input) {
    var value = input.trim();
    if (value.isEmpty) return '';
    // CloudStream install links: cloudstreamrepo://<repo url without scheme>
    const scheme = 'cloudstreamrepo://';
    if (value.toLowerCase().startsWith(scheme)) {
      value = value.substring(scheme.length);
      if (value.startsWith('http://') || value.startsWith('https://')) return value;
      return 'https://$value';
    }
    final short = shortcodes[value.toLowerCase()];
    if (short != null) return short;
    if (value.startsWith('http://') || value.startsWith('https://')) return value;
    if (value.contains('.') || value.contains('/')) return 'https://$value';
    return value;
  }

  Future<bool> addRepo(String input) async {
    _error = null;
    final url = resolve(input);
    if (url.isEmpty || !url.startsWith('http')) {
      _error = 'Unknown shortcode. Paste the repository URL instead.';
      notifyListeners();
      return false;
    }
    if (_repos.any((r) => r.url == url)) {
      _error = 'That repository is already added.';
      notifyListeners();
      return false;
    }
    final (repo, error) = await _fetchRepo(url);
    if (repo == null) {
      _error = error ?? 'Could not read a CloudStream repository at that address.';
      notifyListeners();
      return false;
    }
    _repos.add(repo);
    await _saveRepos();
    await refresh();
    return true;
  }

  /// Adds several repositories in one run, refreshing the plugin lists once
  /// at the end. Used by the wiki index ("Add all").
  Future<int> addRepos(Iterable<String> urls) async {
    var added = 0;
    for (final input in urls) {
      final url = resolve(input);
      if (url.isEmpty || !url.startsWith('http')) continue;
      if (_repos.any((r) => r.url == url)) continue;
      final (repo, _) = await _fetchRepo(url);
      if (repo == null) continue;
      _repos.add(repo);
      added++;
    }
    if (added > 0) {
      await _saveRepos();
      await refresh();
    }
    return added;
  }

  Future<void> removeRepo(String url) async {
    _error = null;
    _notice = null;
    _repos.removeWhere((r) => r.url == url);
    await _saveRepos();
    // CloudStream deletes a repository's plugins together with the
    // repository, so an orphaned extension cannot keep pointing at it.
    for (final ext in _installed.values.where((e) => e.repoUrl == url).toList()) {
      await uninstall(ext.internalName);
    }
    await refresh();
  }

  Future<(ExtensionRepo?, String?)> _fetchRepo(String url) async {
    try {
      final res = await http
          .get(Uri.parse(url), headers: const {'User-Agent': _ua})
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) {
        return (null, 'The repository answered HTTP ${res.statusCode}.');
      }
      final data = jsonDecode(res.body);
      // A plugin list pasted directly (array, or {plugins: [...]}) is a
      // valid repository too: it is the same document the repo points to.
      if (data is List || (data is Map && data['plugins'] is List)) {
        return (ExtensionRepo(url: url, name: Uri.parse(url).host, pluginLists: [url]), null);
      }
      if (data is! Map) return (null, 'That link is not a CloudStream repository.');
      final manifest = (data['manifestVersion'] as num?)?.toInt() ?? 1;
      if (manifest > 1) {
        return (null, 'This repository needs a newer manifest (v$manifest) than this app supports.');
      }
      final lists = (data['pluginLists'] as List? ?? const [])
          .map((e) => e.toString())
          .where((e) => e.startsWith('http'))
          .toList();
      if (lists.isEmpty) return (null, 'The repository has no plugin lists.');
      return (
        ExtensionRepo(
          url: url,
          name: (data['name'] ?? url).toString(),
          description: (data['description'] ?? '').toString(),
          iconUrl: (data['iconUrl'] ?? '').toString(),
          pluginLists: lists,
        ),
        null
      );
    } catch (e) {
      final reason = e.toString().split('\n').first;
      return (null, 'Could not download the repository: $reason');
    }
  }

  Future<void> refresh() async {
    if (_repos.isEmpty) {
      _available = const [];
      notifyListeners();
      return;
    }
    _loading = true;
    _error = null;
    notifyListeners();
    final byName = <String, ExtensionPlugin>{};
    var lists = 0;
    var failed = 0;
    for (final repo in _repos) {
      for (final listUrl in repo.pluginLists) {
        lists++;
        try {
          final res = await http
              .get(Uri.parse(listUrl), headers: const {'User-Agent': _ua})
              .timeout(const Duration(seconds: 20));
          if (res.statusCode != 200) {
            failed++;
            continue;
          }
          final data = jsonDecode(res.body);
          List? entries;
          if (data is List) {
            entries = data;
          } else if (data is Map) {
            entries = data['plugins'] as List?;
            if (entries == null) {
              for (final value in data.values) {
                if (value is List) {
                  entries = value;
                  break;
                }
              }
            }
          }
          for (final e in (entries ?? const []).whereType<Map>()) {
            final plugin = ExtensionPlugin.fromJson(e, repoName: repo.name, repoUrl: repo.url);
            if (plugin.internalName.isEmpty || !plugin.url.startsWith('http')) continue;
            final old = byName[plugin.internalName];
            if (old == null || plugin.version > old.version) byName[plugin.internalName] = plugin;
          }
        } catch (_) {
          failed++;
        }
      }
    }
    if (lists > 0 && failed == lists && byName.isEmpty) {
      _error = 'Could not load any plugin list. Check the connection or the repository URL.';
    }
    _available = byName.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _loading = false;
    notifyListeners();
  }

  bool isInstalled(ExtensionPlugin p) => _installed.containsKey(p.internalName);

  bool hasUpdate(ExtensionPlugin p) {
    final current = _installed[p.internalName];
    return current != null && p.version > current.version;
  }

  /// Downloads every available update in one run (CloudStream's update all).
  Future<int> updateAll() async {
    _error = null;
    var count = 0;
    for (final plugin in _available.where(hasUpdate).toList()) {
      if (await install(plugin)) count++;
    }
    return count;
  }

  /// Verifies a downloaded package against the repository's `fileHash`.
  /// CloudStream repositories publish MD5 (32 hex) or SHA-256 (64 hex); any
  /// other format is ignored rather than rejecting a good download.
  @visibleForTesting
  static bool verifyFileHash(String hash, List<int> bytes) {
    final expected = hash.trim().toLowerCase();
    if (expected.isEmpty) return true;
    if (expected.length == 32) {
      return md5.convert(bytes).toString() == expected;
    }
    if (expected.length == 64) {
      return sha256.convert(bytes).toString() == expected;
    }
    return true;
  }

  Future<bool> install(ExtensionPlugin p) async {
    _error = null;
    _notice = null;
    try {
      final res = await http
          .get(Uri.parse(p.url), headers: const {'User-Agent': _ua})
          .timeout(const Duration(minutes: 2));
      final bytes = res.bodyBytes;
      if (res.statusCode != 200 || bytes.length < 1000) {
        _error = 'Download failed for ${p.name}.';
        notifyListeners();
        return false;
      }
      // A .cs3 is a ZIP: reject an HTML error page saved under a .cs3 name.
      if (!(bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B)) {
        _error = '${p.name} is not a valid extension package.';
        notifyListeners();
        return false;
      }
      if (!verifyFileHash(p.fileHash, bytes)) {
        _error = '${p.name} failed the integrity check (file hash mismatch). Try again later.';
        notifyListeners();
        return false;
      }
      final notices = <String>[];
      if (p.status == 0) {
        notices.add('${p.name} is marked as down by its repository.');
      } else if (p.status == 2) {
        notices.add('${p.name} is marked as slow by its repository.');
      } else if (p.status == 3) {
        notices.add('${p.name} is a beta extension.');
      }
      if (p.fileSize > 0 && p.fileSize != bytes.length) {
        notices.add('${p.name} size differs from the repository listing.');
      }
      _notice = notices.isEmpty ? null : notices.join(' ');
      final dir = await _extensionsDir();
      final file = File('${dir.path}${Platform.pathSeparator}${p.internalName}-${p.version}.cs3');
      await file.writeAsBytes(bytes);
      final previous = _installed[p.internalName];
      if (previous != null && previous.path != file.path) {
        try {
          await File(previous.path).delete();
        } catch (_) {}
      }
      _installed[p.internalName] = InstalledExtension(
        internalName: p.internalName,
        name: p.name,
        version: p.version,
        path: file.path,
        iconUrl: p.iconUrl,
        authors: p.authors,
        tvTypes: p.tvTypes,
        language: p.language,
        enabled: previous?.enabled ?? true,
        repoUrl: p.repoUrl,
      );
      await _saveInstalled();
      notifyListeners();
      return true;
    } catch (_) {
      _error = 'Download failed for ${p.name}.';
      notifyListeners();
      return false;
    }
  }

  Future<void> uninstall(String internalName) async {
    _error = null;
    _notice = null;
    final ext = _installed.remove(internalName);
    if (ext != null) {
      try {
        await File(ext.path).delete();
      } catch (_) {}
    }
    await _saveInstalled();
    notifyListeners();
  }

  Future<void> setEnabled(String internalName, bool enabled) async {
    _error = null;
    final ext = _installed[internalName];
    if (ext == null) return;
    _installed[internalName] = ext.copyWith(enabled: enabled);
    await _saveInstalled();
    notifyListeners();
  }

  Future<Directory> _loadedCacheDir() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}${Platform.pathSeparator}exthost${Platform.pathSeparator}loaded');
  }

  /// Size of the temporary unpacked-jar cache the desktop extension runtime
  /// keeps between launches (installed `.cs3` packages are not counted).
  Future<int> runtimeCacheBytes() async {
    try {
      final dir = await _loadedCacheDir();
      if (!await dir.exists()) return 0;
      var total = 0;
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) total += await entity.length();
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// Deletes the unpacked-jar cache; installed extensions are kept and are
  /// re-unpacked the next time the runtime loads them.
  Future<int> clearRuntimeCache() async {
    try {
      final dir = await _loadedCacheDir();
      if (!await dir.exists()) return 0;
      var freed = 0;
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) freed += await entity.length();
      }
      await dir.delete(recursive: true);
      return freed;
    } catch (_) {
      return 0;
    }
  }

  Future<Directory> _extensionsDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}extensions');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> _saveRepos() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_reposKey, jsonEncode(_repos.map((r) => r.toJson()).toList()));
    } catch (_) {}
  }

  Future<void> _saveInstalled() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_installedKey, jsonEncode(_installed.values.map((e) => e.toJson()).toList()));
    } catch (_) {}
  }
}
