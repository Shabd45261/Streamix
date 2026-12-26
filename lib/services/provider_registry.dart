import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../models.dart';
import 'extension_bridge.dart';
import 'extension_manager.dart';

/// One provider (a site) registered by a loaded CloudStream extension.
class ExtensionProvider {
  final String apiName;
  final String mainUrl;
  final String lang;
  final bool hasMainPage;
  final String plugin;

  /// CloudStream `TvType` names this provider can serve (Movie, TvSeries,
  /// Anime, NSFW, …). Empty when the runtime did not report them.
  final List<String> supportedTypes;

  const ExtensionProvider({
    required this.apiName,
    this.mainUrl = '',
    this.lang = '',
    this.hasMainPage = false,
    this.plugin = '',
    this.supportedTypes = const [],
  });

  factory ExtensionProvider.fromJson(Map<String, dynamic> j) => ExtensionProvider(
        apiName: (j['name'] ?? '').toString(),
        mainUrl: (j['mainUrl'] ?? '').toString(),
        lang: (j['lang'] ?? '').toString(),
        hasMainPage: j['hasMainPage'] == true,
        plugin: (j['plugin'] ?? '').toString(),
        supportedTypes: (j['supportedTypes'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
      );
}

/// A row returned by an extension's home page.
class ExtensionHomeRow {
  final String name;
  final List<MediaItem> items;
  const ExtensionHomeRow(this.name, this.items);
}

/// One page of extension search results.
class ExtensionSearchPage {
  final List<MediaItem> items;
  final bool hasNext;
  const ExtensionSearchPage({required this.items, this.hasNext = false});
}

/// A selectable content source: the profile's built-in scrapers or one
/// CloudStream extension provider.
class ProviderOption {
  final String id;
  final String name;
  final String subtitle;
  final bool isExtension;
  const ProviderOption({
    required this.id,
    required this.name,
    this.subtitle = '',
    this.isExtension = false,
  });
}

/// Diagnostics switch: on in debug builds and in builds started with
/// `--dart-define=EXTENSION_DEBUG=true` (used to exercise extensions on a
/// release install without a debug kernel blob).
const bool _extensionDebug = bool.fromEnvironment('EXTENSION_DEBUG', defaultValue: kDebugMode);

/// Bridges the CloudStream extension runtime to the rest of the app: on
/// Android through the `streamix/extensions` MethodChannel, on Windows through
/// the bundled JVM host (see [ExtensionBridge]).
///
/// Every profile has one active provider; when it is an extension, home,
/// search, detail and stream loading try it first and fall back to the
/// profile's built-in scrapers when it is unavailable or yields nothing.
class ProviderRegistry extends ChangeNotifier {
  ProviderRegistry._();
  static final ProviderRegistry instance = ProviderRegistry._();

  static const _activePrefix = 'provider_';

  static DesktopExtensionBridge? _desktop;
  static ChannelExtensionBridge _channelBridge = const ChannelExtensionBridge();

  /// Overrides the transport in tests.
  @visibleForTesting
  static set debugBridge(ExtensionBridge? bridge) {
    _debugBridge = bridge;
  }

  static ExtensionBridge? _debugBridge;

  static ExtensionBridge get _bridge {
    if (_debugBridge != null) return _debugBridge!;
    // Only the real Windows build has the JVM host. In `flutter test` the
    // default target platform is Android even on a Windows machine, so gate on
    // defaultTargetPlatform as well as Platform.
    if (!kIsWeb && Platform.isWindows && defaultTargetPlatform == TargetPlatform.windows) {
      return _desktop ??= DesktopExtensionBridge();
    }
    return _channelBridge;
  }

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          (defaultTargetPlatform == TargetPlatform.windows && Platform.isWindows));

  /// True when this build can execute CloudStream extensions (Android and
  /// Windows PC).
  bool get extensionsSupported => supported;

  /// Backwards-compatible alias for older call sites.
  bool get isAndroidRuntime => supported;

  String? _runtimeError;

  /// Error from the runtime itself (for example `listProviders` failing).
  String? get runtimeError => _runtimeError;

  String? _lastError;

  /// Why the most recent extension data call (search/home/load/links) failed
  /// or came back empty, so screens can show the real reason instead of a
  /// generic message. Cleared as soon as a call succeeds.
  String? get lastError => _lastError;

  /// Turns a bridge exception into a short human-readable sentence.
  static String describeError(Object e) {
    if (e is MissingPluginException) return 'The extension runtime is not available on this device.';
    if (e is PlatformException) {
      final msg = (e.message ?? '').trim();
      return msg.isNotEmpty ? msg : e.code;
    }
    final raw = e
        .toString()
        .replaceFirst(RegExp(r'^(Bad state|Exception|StateError):\s*'), '')
        .trim();
    if (raw.isEmpty) return 'Unknown extension error.';
    return raw.length > 220 ? '${raw.substring(0, 220)}…' : raw;
  }

  /// True when the extension at [path] is loaded in the runtime.
  bool isPathLoaded(String path) => _loadedPaths.containsKey(path);

  /// True while the extension at [path] is being loaded.
  bool isPathLoading(String path) => _loadingPaths.contains(path);

  /// Load error for the extension at [path], or null when healthy or not tried.
  String? errorForPath(String path) => _pluginErrors[path];

  /// True while installed extensions are being loaded into the runtime.
  bool get isLoading => _loading != null;

  final List<ExtensionProvider> _extensions = [];
  final Map<String, String> _loadedPaths = {}; // cs3 path -> plugin name
  final Map<ProfileType, String?> _active = {for (final p in ProfileType.values) p: null};
  final Map<ProfileType, String?> _pendingActive = {};
  final Map<String, String> _pluginErrors = {};
  final Set<String> _loadingPaths = {};

  Future<void>? _loading;
  String _installedSignature = '';
  bool _managerListening = false;
  bool _initializing = false;
  bool _hostExitHooked = false;
  int _restartAttempts = 0;
  DateTime? _lastRestart;

  /// The desktop JVM host died (crash, killed, OOM). Its loaded-extension
  /// table is gone, so drop our bookkeeping and let the next access restart
  /// the host and reload the installed extensions.
  void _onHostExit() {
    if (_loadedPaths.isEmpty && _extensions.isEmpty) return;
    final now = DateTime.now();
    if (_lastRestart == null || now.difference(_lastRestart!) > const Duration(minutes: 2)) {
      _restartAttempts = 0;
    }
    _restartAttempts += 1;
    _lastRestart = now;
    debugPrint('[providers] extension runtime exited; scheduling reload (attempt $_restartAttempts)');
    _loadedPaths.clear();
    _extensions.clear();
    _pluginErrors.clear();
    _runtimeError = _restartAttempts > 5
        ? 'The extension runtime stopped repeatedly. Open Settings > Extensions and tap Reload providers.'
        : 'The extension runtime stopped and is restarting.';
    _installedSignature = '';
    _loading = null;
    notifyListeners();
    if (_restartAttempts > 5) return;
    final delayMs = (400 * (1 << (_restartAttempts - 1).clamp(0, 4))).clamp(400, 8000);
    Future<void>.delayed(Duration(milliseconds: delayMs), () {
      if (!supported || _loadedPaths.isNotEmpty) return;
      ensureLoaded().catchError(
        (Object e) => debugPrint('[providers] reload after host exit failed: $e'),
      );
    });
  }

  List<ExtensionProvider> get extensions => List.unmodifiable(_extensions);
  Map<String, String> get pluginErrors => Map.unmodifiable(_pluginErrors);

  /// The built-in scraper label for a profile.
  static String defaultName(ProfileType profile) => switch (profile) {
        ProfileType.movies => 'Castle',
        ProfileType.adult => 'PornHat',
        ProfileType.youtube => 'YouTube',
      };

  /// Whether [p] declares support for the content types of [profile].
  static bool supportsProfile(ExtensionProvider p, ProfileType profile) {
    if (p.supportedTypes.isEmpty) return profile != ProfileType.youtube;
    switch (profile) {
      case ProfileType.movies:
        // Anything that is not exclusively adult or live-TV content.
        return p.supportedTypes.any(
          (t) => t != 'NSFW' && t != 'Live' && t != 'Torrent',
        );
      case ProfileType.adult:
        return p.supportedTypes.contains('NSFW');
      case ProfileType.youtube:
        return false;
    }
  }

  /// The active extension provider for [profile], or null when the profile
  /// uses its built-in scrapers (or the selected one is no longer loaded or
  /// does not support this profile's content types).
  ExtensionProvider? activeProvider(ProfileType profile) {
    final name = _active[profile];
    if (name == null) return null;
    for (final p in _extensions) {
      if (p.apiName == name) return supportsProfile(p, profile) ? p : null;
    }
    return null;
  }

  /// Provider resolved from a [MediaItem.source] tag (`ext:<apiName>`).
  ExtensionProvider? providerFromSource(String source) {
    if (!source.startsWith('ext:')) return null;
    final name = source.substring(4);
    for (final p in _extensions) {
      if (p.apiName == name) return p;
    }
    return null;
  }

  String activeName(ProfileType profile) => activeProvider(profile)?.apiName ?? defaultName(profile);

  List<ProviderOption> optionsFor(ProfileType profile) {
    return [
      ProviderOption(id: '', name: defaultName(profile), subtitle: 'Built-in'),
      for (final p in _extensions.where((p) => supportsProfile(p, profile)))
        ProviderOption(
          id: p.apiName,
          name: p.apiName,
          subtitle: p.mainUrl.isNotEmpty ? p.mainUrl : p.plugin,
          isExtension: true,
        ),
    ];
  }

  /// Loads every installed, enabled extension once and restores the active
  /// provider per profile. Safe to await repeatedly; the work happens once.
  Future<void> ensureLoaded() => _loading ??= _load().whenComplete(() {
        // Keep successful results cached; retry after a real failure.
        if (_extensions.isEmpty && _loadedPaths.isEmpty) _loading = null;
      });

  Future<void> _load() async {
    if (!supported) return;
    _initializing = true;
    try {
      final bridge = _bridge;
      if (bridge is DesktopExtensionBridge && !_hostExitHooked) {
        _hostExitHooked = true;
        bridge.addExitListener(_onHostExit);
      }
      final manager = ExtensionManager.instance;
      if (!_managerListening) {
        _managerListening = true;
        manager.addListener(_onManagerChanged);
      }
      await manager.loadCached();
      final prefs = await SharedPreferences.getInstance();
      for (final profile in ProfileType.values) {
        _active[profile] = prefs.getString('$_activePrefix${profile.name}');
      }
      await _syncInstalled(manager.installed.where((e) => e.enabled).toList());
    } finally {
      _initializing = false;
    }
  }

  bool _syncing = false;
  bool _syncDirty = false;

  /// Re-reads the installed extension list and brings the runtime in line.
  /// Syncing is serialized: a change that arrives mid-sync only marks the
  /// state dirty and the latest list is processed once the current sync ends.
  void _onManagerChanged() {
    if (!supported || _initializing) return;
    if (_syncing) {
      _syncDirty = true;
      return;
    }
    final enabled = ExtensionManager.instance.installed.where((e) => e.enabled).toList();
    final signature = enabled.map((e) => '${e.path}:${e.version}').join('|');
    if (signature == _installedSignature) return;
    _syncing = true;
    _syncInstalled(enabled).catchError((Object e) {
      debugPrint('[providers] sync failed: $e');
    }).whenComplete(() {
      _syncing = false;
      if (_syncDirty) {
        _syncDirty = false;
        _onManagerChanged();
      }
    });
  }

  /// Forces a fresh load of installed extensions (Settings "Reload" button).
  Future<void> reload() async {
    if (!supported) return;
    try {
      await _loading;
    } catch (_) {}
    _loading = null;
    _installedSignature = '';
    await ensureLoaded();
  }

  /// Stops the desktop host JVM (if any) when the app exits.
  Future<void> shutdown() async {
    final bridge = _desktop;
    _desktop = null;
    _hostExitHooked = false;
    _loadedPaths.clear();
    _extensions.clear();
    _pluginErrors.clear();
    _runtimeError = null;
    _installedSignature = '';
    if (bridge != null) {
      try {
        await bridge.dispose();
      } catch (e) {
        debugPrint('[providers] host shutdown failed: $e');
      }
    }
  }

  /// Human-readable runtime state for the diagnostics export.
  String diagnostics() {
    final bridge = _desktop;
    final errors = _pluginErrors.entries.map((e) => '  ${e.key}: ${e.value}').join('\n');
    return 'extensions supported: $supported\n'
        'loaded: ${_loadedPaths.values.join(', ')}\n'
        'runtime error: ${_runtimeError ?? '(none)'}\n'
        'plugin errors:\n${errors.isEmpty ? '  (none)' : errors}\n'
        '${bridge?.diagnostics ?? 'desktop host: not started on this platform'}';
  }

  Future<void> _syncInstalled(List<InstalledExtension> enabled) async {
    final wanted = {for (final e in enabled) e.path: e};
    for (final path in _loadedPaths.keys.where((p) => !wanted.containsKey(p)).toList()) {
      await _unloadPath(path);
    }
    for (final entry in wanted.entries) {
      if (_loadedPaths.containsKey(entry.key)) continue;
      await _loadPath(entry.key);
    }
    // A failed load is retried once even when other extensions loaded, so a
    // transient runtime hiccup does not leave a provider dead until restart.
    for (final entry in wanted.entries) {
      if (_loadedPaths.containsKey(entry.key)) continue;
      await _loadPath(entry.key);
    }
    _installedSignature = enabled.map((e) => '${e.path}:${e.version}').join('|');
    await _refreshProviders();
  }

  Future<bool> _loadPath(String path) async {
    if (_loadedPaths.containsKey(path)) return true;
    if (!_loadingPaths.add(path)) return false;
    try {
      final res = await _bridge.invoke<Map>('loadExtension', {'path': path});
      final ok = res?['ok'] == true;
      if (ok) {
        _loadedPaths[path] = (res?['name'] ?? '').toString();
        _pluginErrors.remove(path);
        debugPrint('[providers] loaded ${res?['name']} v${res?['version']} (${res?['providers']} providers) from $path');
      } else {
        _pluginErrors[path] = (res?['error'] ?? 'load failed').toString();
        debugPrint('[providers] failed $path: ${_pluginErrors[path]}');
      }
      return ok;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      _pluginErrors[path] = e.message ?? e.code;
      debugPrint('[providers] failed $path: $e');
      return false;
    } catch (e) {
      _pluginErrors[path] = '$e';
      debugPrint('[providers] failed $path: $e');
      return false;
    } finally {
      _loadingPaths.remove(path);
    }
  }

  Future<void> _unloadPath(String path) async {
    _loadedPaths.remove(path);
    try {
      await _bridge.invoke<Map>('unloadExtension', {'path': path});
    } catch (_) {}
  }

  Future<void> _refreshProviders() async {
    if (_loadedPaths.isEmpty) {
      _extensions.clear();
      _runtimeError = null;
      notifyListeners();
      return;
    }
    try {
      final list = await _bridge.invoke<List>('listProviders') ?? const [];
      _extensions
        ..clear()
        ..addAll(list
            .whereType<Map>()
            .map((e) => ExtensionProvider.fromJson(Map<String, dynamic>.from(e)))
            .where((p) => p.apiName.isNotEmpty));
      _runtimeError = null;
      debugPrint('[providers] available: ${_extensions.map((e) => e.apiName).join(', ')}');
    } catch (e) {
      // Never keep showing providers the runtime can no longer enumerate.
      _extensions.clear();
      _runtimeError = 'Could not read providers from the extension runtime: $e';
      debugPrint('[providers] listProviders failed: $e');
    }
    // A pending selection becomes active once its provider appears.
    for (final entry in _pendingActive.entries.toList()) {
      final name = entry.value;
      if (name == null || _extensions.any((p) => p.apiName == name)) {
        _active[entry.key] = name;
        _pendingActive.remove(entry.key);
      }
    }
    notifyListeners();
  }

  Future<void> setActive(ProfileType profile, String? apiName) async {
    if (apiName == null || apiName.isEmpty) {
      _active[profile] = null;
    } else if (_extensions.any((p) => p.apiName == apiName)) {
      _active[profile] = apiName;
    } else {
      _pendingActive[profile] = apiName;
      _active[profile] = null;
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (apiName == null || apiName.isEmpty) {
        await prefs.remove('$_activePrefix${profile.name}');
      } else {
        await prefs.setString('$_activePrefix${profile.name}', apiName);
      }
    } catch (_) {}
  }

  // ----------------------------------------------------------- debug helpers

  /// Debug builds load .cs3 files pushed to
  /// `Android/data/<app>/files/extensions` so the runtime can be exercised
  /// without walking the whole settings UI. No-op on other platforms.
  Future<void> debugLoadExternalExtensions() async {
    if (!supported || !_extensionDebug) return;
    try {
      final dir = await getExternalStorageDirectory();
      if (dir == null) return;
      final extensions = Directory('${dir.path}${Platform.pathSeparator}extensions');
      if (!await extensions.exists()) return;
      for (final file in extensions.listSync().whereType<File>()) {
        if (!file.path.endsWith('.cs3') && !file.path.endsWith('.zip')) continue;
        await _loadPath(file.path);
      }
      await _refreshProviders();
    } catch (e) {
      debugPrint('[providers] debug load failed: $e');
    }
  }

  /// Runs one home call and prints the result; used by the device check.
  Future<void> debugProbe(ExtensionProvider provider) async {
    final rows = await getHome(provider, 1);
    debugPrint('[providers] probe ${provider.apiName}: ${rows.length} rows, '
        '${rows.fold<int>(0, (n, r) => n + r.items.length)} items');
    for (final row in rows.take(3)) {
      debugPrint('[providers]   ${row.name}: ${row.items.take(3).map((e) => e.title).join(' | ')}');
    }
  }

  /// Debug-only end-to-end check on a real device: loads the .cs3 files
  /// pushed to the external extensions folder, then walks
  /// home -> search -> detail -> links for each provider and logs every step.
  Future<void> debugBootstrap() async {
    await debugLoadExternalExtensions();
    // Every extension is loaded (see the log lines above); only the first
    // two are probed so a dead site cannot stall the device check.
    for (final provider in _extensions.take(2)) {
      debugPrint('[providers] === ${provider.apiName} (${provider.mainUrl})');
      final rows = await getHome(provider, 1);
      final count = rows.fold<int>(0, (n, r) => n + r.items.length);
      debugPrint('[providers] home: ${rows.length} rows, $count items');
      final found = await search(provider, 'love');
      debugPrint('[providers] search "love": ${found.length} items'
          '${found.isNotEmpty ? ' first="${found.first.title}"' : ''}');
      if (rows.isEmpty) continue;
      MediaItem? detail;
      var detailUrl = '';
      for (final item in rows.expand((r) => r.items).take(4)) {
        debugPrint('[providers] try: "${item.title}" ${item.id}');
        detail = await load(provider, item.id);
        if (detail != null) {
          detailUrl = item.id;
          break;
        }
      }
      final loaded = detail;
      if (loaded == null) {
        debugPrint('[providers] no loadable item');
        continue;
      }
      debugPrint('[providers] detail: "${loaded.title}" episodes=${loaded.episodes.length} data="${loaded.streamUrl}"');
      final data = loaded.episodes.isNotEmpty ? loaded.episodes.first.data : loaded.streamUrl;
      final links = await loadLinks(provider, detailUrl, data);
      debugPrint('[providers] links: ${links.length} ${links.take(2).map((e) => '${e.label} ${e.url}').toList()}');
    }
  }

  // ------------------------------------------------------------- data calls

  Future<List<ExtensionHomeRow>> getHome(ExtensionProvider provider, int page) async {
    return (await getHomePage(provider, page)).rows;
  }

  Future<List<MediaItem>> search(ExtensionProvider provider, String query) async {
    return (await searchPage(provider, query)).items;
  }

  /// One page of extension search results plus whether the provider has more.
  Future<ExtensionSearchPage> searchPage(ExtensionProvider provider, String query, {int page = 1}) async {
    _lastError = null;
    try {
      final res = await _bridge.invoke<Map>('search', {
        'apiName': provider.apiName,
        'query': query,
        'page': page,
      });
      final items = ((res?['items'] as List? ?? const []))
          .whereType<Map>()
          .map((e) => mediaFromSearch(Map<String, dynamic>.from(e), provider.apiName))
          .where((e) => e.id.isNotEmpty)
          .toList();
      return ExtensionSearchPage(items: items, hasNext: res?['hasNext'] == true);
    } catch (e) {
      _lastError = describeError(e);
      debugPrint('[providers] search(${provider.apiName}) failed: $e');
      return const ExtensionSearchPage(items: [], hasNext: false);
    }
  }

  /// One page of an extension home page plus whether the provider has more.
  Future<({List<ExtensionHomeRow> rows, bool hasNext})> getHomePage(ExtensionProvider provider, int page) async {
    _lastError = null;
    try {
      final res = await _bridge.invoke<Map>('getHome', {'apiName': provider.apiName, 'page': page});
      final rows = <ExtensionHomeRow>[];
      for (final row in (res?['items'] as List? ?? const []).whereType<Map>()) {
        final items = (row['items'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => mediaFromSearch(Map<String, dynamic>.from(e), provider.apiName))
            .where((e) => e.id.isNotEmpty)
            .toList();
        if (items.isNotEmpty) rows.add(ExtensionHomeRow((row['name'] ?? '').toString(), items));
      }
      return (rows: rows, hasNext: res?['hasNext'] == true);
    } catch (e) {
      _lastError = describeError(e);
      debugPrint('[providers] getHome(${provider.apiName}) failed: $e');
      return (rows: const <ExtensionHomeRow>[], hasNext: false);
    }
  }

  /// Opens a detail page and returns it as a [MediaItem] carrying the
  /// extension's episodes; null when the extension could not load it.
  Future<MediaItem?> load(ExtensionProvider provider, String url) async {
    _lastError = null;
    try {
      final res = await _bridge.invoke<Map>('load', {'apiName': provider.apiName, 'url': url});
      if (res == null || res['name'] == null) {
        _lastError = '${provider.apiName} did not return any details for this title.';
        return null;
      }
      final type = _mediaType((res['type'] ?? '').toString());
      final episodes = (res['episodes'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => EpisodeItem(
                id: (e['data'] ?? '').toString(),
                title: (e['name'] ?? 'Episode').toString(),
                season: (e['season'] as num?)?.toInt() ?? 1,
                episode: (e['episode'] as num?)?.toInt() ?? 1,
                thumbnail: (e['posterUrl'] ?? '').toString(),
                description: (e['description'] ?? '').toString(),
                data: (e['data'] ?? '').toString(),
              ))
          .where((e) => e.id.isNotEmpty)
          .toList();
      final score = (res['score'] ?? '').toString();
      final isSeries = type == 'series';
      final actors = (res['actors'] as List? ?? const []).whereType<Map>().toList();
      final cast = actors.map((a) => (a['name'] ?? '').toString()).where((e) => e.isNotEmpty).toList();
      final castPhotos = actors.map((a) => (a['image'] ?? '').toString()).toList();
      // Movie-like pages carry their single playable payload in a pseudo
      // episode; expose it as streamUrl so the player can call loadLinks.
      final movieData = !isSeries && episodes.isNotEmpty ? episodes.first.id : '';
      return MediaItem(
        id: url,
        title: (res['name'] ?? '').toString(),
        poster: (res['posterUrl'] ?? '').toString(),
        backdrop: (res['backgroundPosterUrl'] ?? res['posterUrl'] ?? '').toString(),
        logo: (res['logoUrl'] ?? '').toString(),
        type: type,
        subtitle: (res['year'] ?? '').toString(),
        description: (res['plot'] ?? '').toString(),
        rating: score,
        duration: (res['duration'] ?? '').toString(),
        genres: (res['tags'] as List? ?? const []).map((e) => e.toString()).toList(),
        cast: cast,
        castPhotos: castPhotos,
        trailerId: (res['trailerId'] ?? '').toString(),
        streamUrl: isSeries ? '' : (movieData.isNotEmpty ? movieData : url),
        episodes: isSeries ? episodes : const [],
        source: 'ext:${provider.apiName}',
      );
    } catch (e) {
      _lastError = describeError(e);
      debugPrint('[providers] load(${provider.apiName}, $url) failed: $e');
      return null;
    }
  }

  Future<List<StreamOption>> loadLinks(ExtensionProvider provider, String url, String data) async {
    _lastError = null;
    try {
      final res = await _bridge.invoke<Map>('loadLinks', {
        'apiName': provider.apiName,
        'url': url,
        'data': data,
      });
      final out = <StreamOption>[];
      final seen = <String>{};
      for (final link in (res?['links'] as List? ?? const []).whereType<Map>()) {
        final linkUrl = (link['url'] ?? '').toString();
        if (!linkUrl.startsWith('http') || !seen.add(linkUrl)) continue;
        final source = (link['source'] ?? '').toString();
        final name = (link['name'] ?? '').toString();
        final quality = (link['quality'] as num?)?.toInt() ?? 0;
        final headers = <String, String>{};
        final rawHeaders = link['headers'];
        if (rawHeaders is Map) {
          rawHeaders.forEach((k, v) => headers[k.toString()] = v.toString());
        }
        final referer = (link['referer'] ?? '').toString();
        if (referer.isNotEmpty && !headers.keys.any((k) => k.toLowerCase() == 'referer')) {
          headers['referer'] = referer;
        }
        out.add(StreamOption(
          url: linkUrl,
          label: [source, name].where((e) => e.isNotEmpty).join(' - '),
          quality: quality,
          headers: headers,
        ));
      }
      // CloudStream reports subtitles separately from the streams; attach the
      // provider's subtitle list to every link so the player can offer them.
      final subtitles = <SubtitleOption>[];
      final seenSub = <String>{};
      for (final sub in (res?['subtitles'] as List? ?? const []).whereType<Map>()) {
        final subUrl = (sub['url'] ?? '').toString();
        if (!subUrl.startsWith('http') || !seenSub.add(subUrl)) continue;
        subtitles.add(SubtitleOption(url: subUrl, lang: (sub['lang'] ?? '').toString()));
      }
      if (subtitles.isNotEmpty) {
        for (var i = 0; i < out.length; i++) {
          final link = out[i];
          out[i] = StreamOption(
            url: link.url,
            label: link.label,
            quality: link.quality,
            headers: link.headers,
            subtitles: subtitles,
          );
        }
      }
      out.sort((a, b) => b.quality.compareTo(a.quality));
      if (out.isEmpty) _lastError = '${provider.apiName} returned no playable sources for this title.';
      return out;
    } catch (e) {
      _lastError = describeError(e);
      debugPrint('[providers] loadLinks(${provider.apiName}) failed: $e');
      return const [];
    }
  }

  // -------------------------------------------------------------- converting

  static String _mediaType(String tvType) {
    switch (tvType) {
      case 'TvSeries':
      case 'Anime':
      case 'OVA':
      case 'Cartoon':
        return 'series';
      case 'NSFW':
        return 'adult';
      default:
        return 'movie';
    }
  }

  MediaItem mediaFromSearch(Map<String, dynamic> j, String apiName) {
    final type = _mediaType((j['type'] ?? '').toString());
    final score = (j['score'] ?? '').toString();
    return MediaItem(
      id: (j['url'] ?? '').toString(),
      title: (j['name'] ?? '').toString(),
      poster: (j['posterUrl'] ?? '').toString(),
      backdrop: (j['posterUrl'] ?? '').toString(),
      type: type,
      subtitle: [apiName, (j['quality'] ?? '').toString()].where((e) => e.isNotEmpty && e != 'null').join(' - '),
      rating: score,
      description: '',
      source: 'ext:$apiName',
    );
  }
}
