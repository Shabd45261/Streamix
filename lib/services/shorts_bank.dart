import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models.dart';

/// Disk bank for shorts, adapted from Su-Tube's ShortsBank idea: the next
/// unseen shorts are downloaded whole (one fixed quality) so they start
/// instantly from flash even right after the app opens. A seen short is
/// forgotten and its bytes go at the next cleanup.
class ShortsBank {
  /// How many unseen shorts are kept ready.
  static const int size = 10;

  /// Ranged pieces: one whole-file request gets throttled by YouTube.
  static const int _chunkBytes = 2 << 20;

  static const int _maxParallel = 2;

  static final Map<String, _BankEntry> _entries = {};
  static final Set<String> _downloading = {};
  static int _active = 0;

  static Directory? _dir;
  static File? _indexFile;
  static bool _loaded = false;

  static Future<void> init() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final support = await getApplicationSupportDirectory();
      _dir = Directory('${support.path}${Platform.pathSeparator}shorts_bank');
      if (!_dir!.existsSync()) _dir!.createSync(recursive: true);
      _indexFile = File('${support.path}${Platform.pathSeparator}shorts_bank.json');
      if (_indexFile!.existsSync()) {
        final json = jsonDecode(await _indexFile!.readAsString()) as Map<String, dynamic>;
        for (final e in (json['entries'] as List? ?? const [])) {
          final entry = _BankEntry.fromJson(e as Map<String, dynamic>);
          if (File(entry.path).existsSync()) _entries[entry.id] = entry;
        }
      }
    } catch (_) {
      _dir = null;
    }
  }

  static bool has(String id) => _entries.containsKey(id);

  static String? fileFor(String id) {
    final e = _entries[id];
    if (e == null) return null;
    return File(e.path).existsSync() ? e.path : null;
  }

  /// Drops a seen short: out of the bank for good (bytes go at cleanup).
  static void forget(String id) {
    if (_entries.remove(id) == null) return;
    _save();
  }

  /// Makes sure [item] is banked (or being downloaded). Downloads run in the
  /// background, at most [_maxParallel] at a time.
  static Future<void> ensure(ShortItem item, String url, {Map<String, String> headers = const {}}) async {
    await init();
    if (_dir == null || url.isEmpty) return;
    if (_entries.containsKey(item.id) || _downloading.contains(item.id)) return;
    // HLS playlists are not a single file; leave those to the network player.
    if (url.contains('.m3u8')) return;
    _downloading.add(item.id);
    while (_active >= _maxParallel) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (_downloading.contains(item.id) == false) return;
    }
    _active++;
    try {
      final path = await _download(item.id, url, headers);
      if (path == null) return;
      _entries[item.id] = _BankEntry(id: item.id, path: path, title: item.title, thumbnail: item.thumbnail, source: item.source, at: DateTime.now().millisecondsSinceEpoch);
      _evict();
      _save();
    } finally {
      _active--;
      _downloading.remove(item.id);
      await _cleanupFiles();
    }
  }

  static Future<String?> _download(String id, String url, Map<String, String> headers) async {
    final dir = _dir;
    if (dir == null) return null;
    final safeId = id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final tmp = File('${dir.path}${Platform.pathSeparator}$safeId.part');
    final out = File('${dir.path}${Platform.pathSeparator}$safeId.mp4');
    if (out.existsSync()) return out.path;
    final client = http.Client();
    try {
      final uri = Uri.parse(url);
      int? total;
      try {
        final probe = http.Request('GET', uri)..headers.addAll(headers);
        probe.headers['range'] = 'bytes=0-0';
        final res = await client.send(probe).timeout(const Duration(seconds: 12));
        final range = res.headers['content-range'];
        final m = range == null ? null : RegExp(r'/(\d+)$').firstMatch(range);
        if (m != null) total = int.tryParse(m.group(1)!);
        await res.stream.drain<void>();
      } catch (_) {}

      if (total != null && total > 0) {
        final sink = tmp.openWrite(mode: FileMode.writeOnly);
        var ok = true;
        try {
          for (var start = 0; start < total; start += _chunkBytes) {
            final end = min(start + _chunkBytes - 1, total - 1);
            final req = http.Request('GET', uri)
              ..headers.addAll(headers)
              ..headers['range'] = 'bytes=$start-$end';
            final res = await client.send(req).timeout(const Duration(seconds: 20));
            if (res.statusCode != 206) {
              ok = false;
              break;
            }
            await sink.addStream(res.stream);
          }
        } catch (_) {
          ok = false;
        }
        await sink.close();
        if (!ok || tmp.lengthSync() < total) {
          if (tmp.existsSync()) tmp.deleteSync();
          return null;
        }
      } else {
        final req = http.Request('GET', uri)..headers.addAll(headers);
        final res = await client.send(req).timeout(const Duration(seconds: 20));
        if (res.statusCode < 200 || res.statusCode >= 300) return null;
        final sink = tmp.openWrite(mode: FileMode.writeOnly);
        await sink.addStream(res.stream);
        await sink.close();
      }
      if (!tmp.existsSync() || tmp.lengthSync() == 0) return null;
      return (await tmp.rename(out.path)).path;
    } catch (_) {
      if (tmp.existsSync()) tmp.deleteSync();
      return null;
    } finally {
      client.close();
    }
  }

  static void _evict() {
    while (_entries.length > size) {
      final oldest = _entries.values.reduce((a, b) => a.at <= b.at ? a : b);
      _entries.remove(oldest.id);
    }
  }

  /// Deletes bytes nothing needs: neither banked nor half-downloaded.
  static Future<void> _cleanupFiles() async {
    final dir = _dir;
    if (dir == null) return;
    try {
      final keep = _entries.keys.map((id) => id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')).toSet();
      for (final f in dir.listSync().whereType<File>()) {
        final file = f.uri.pathSegments.last;
        if (file.endsWith('.part')) continue;
        final name = file.split('.').first;
        if (_downloading.any((id) => id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_') == name)) continue;
        if (!keep.contains(name)) {
          try {
            f.deleteSync();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  static void _save() {
    try {
      _indexFile?.writeAsStringSync(jsonEncode({
        'entries': _entries.values.map((e) => e.toJson()).toList(),
      }));
    } catch (_) {}
  }
}

class _BankEntry {
  final String id;
  final String path;
  final String title;
  final String thumbnail;
  final String source;
  final int at;
  const _BankEntry({required this.id, required this.path, required this.title, required this.thumbnail, required this.source, required this.at});

  Map<String, dynamic> toJson() => {'id': id, 'path': path, 'title': title, 'thumbnail': thumbnail, 'source': source, 'at': at};

  factory _BankEntry.fromJson(Map<String, dynamic> j) => _BankEntry(
        id: j['id'] as String,
        path: j['path'] as String,
        title: j['title'] as String? ?? '',
        thumbnail: j['thumbnail'] as String? ?? '',
        source: j['source'] as String? ?? 'youtube',
        at: j['at'] as int? ?? 0,
      );
}
