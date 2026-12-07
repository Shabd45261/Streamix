import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// Small on-device learning layer for the Home rows and Shorts feed.
///
/// It remembers which channels, title keywords and individual items the user
/// opens, likes, dislikes or actually watches, and ranks fresh content with
/// those signals. Everything stays on the device in SharedPreferences.
class FeedEngine {
  FeedEngine._();
  static final FeedEngine instance = FeedEngine._();

  static const _storageKey = 'feed_learning_v1';
  static const _stop = {
    'the', 'of', 'a', 'an', 'and', 'in', 'on', 'for', 'to', 'with', 'at', 'by',
    'this', 'that', 'you', 'your', 'my', 'me', 'is', 'are', 'was', 'be', 'it',
    'official', 'video', 'videos', 'shorts', 'short', 'full', 'hd', 'new',
    'best', 'top', 'how', 'what', 'why', 'from', 'vs', 'ft', 'feat',
  };

  final Map<String, _ProfilePrefs> _data = {};
  final List<void Function()> _pending = [];
  bool _loaded = false;
  Future<void>? _loading;

  static String profileForType(String type) {
    if (type == 'adult') return 'adult';
    if (type == 'youtube' || type == 'short' || type == 'channel') return 'youtube';
    return 'movies';
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loading ??= _load();
    await _loading;
  }

  Future<void> _load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = json.decode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            if (entry.value is Map) {
              _data[entry.key.toString()] = _ProfilePrefs.fromJson(Map<String, dynamic>.from(entry.value as Map));
            }
          }
        }
      }
    } catch (_) {}
    _loaded = true;
    final queued = List.of(_pending);
    _pending.clear();
    for (final action in queued) {
      try {
        action();
      } catch (_) {}
    }
  }

  void _withLoaded(void Function() action) {
    if (_loaded) {
      action();
      return;
    }
    _pending.add(action);
    ensureLoaded();
  }

  Future<void> _save() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(
        _storageKey,
        json.encode({for (final e in _data.entries) e.key: e.value.toJson()}),
      );
    } catch (_) {}
  }

  _ProfilePrefs _p(String profile) => _data.putIfAbsent(profile, () => _ProfilePrefs());

  bool hasHistory(String profile) {
    final p = _data[profile];
    if (p == null) return false;
    return p.channels.values.any((v) => v > 0) || p.items.values.any((v) => v > 0);
  }

  void recordOpen(String profile, {required String id, required String title, required String channel}) {
    _withLoaded(() {
      final p = _p(profile);
      p.items[id] = (p.items[id] ?? 0) + 0.6;
      if (channel.isNotEmpty) p.channels[channel] = (p.channels[channel] ?? 0) + 1.0;
      _bumpKeywords(p, '$title $channel', 0.5);
      _trim(p);
      _save();
    });
  }

  void recordLike(String profile, {required String id, required String title, required String channel}) {
    _withLoaded(() {
      final p = _p(profile);
      p.items[id] = (p.items[id] ?? 0) + 2.0;
      if (channel.isNotEmpty) p.channels[channel] = (p.channels[channel] ?? 0) + 4.0;
      _bumpKeywords(p, '$title $channel', 1.2);
      _trim(p);
      _save();
    });
  }

  void recordDislike(String profile, {required String id, required String title, required String channel}) {
    _withLoaded(() {
      final p = _p(profile);
      p.items[id] = (p.items[id] ?? 0) - 2.0;
      if (channel.isNotEmpty) p.channels[channel] = (p.channels[channel] ?? 0) - 3.0;
      _bumpKeywords(p, '$title $channel', -0.8);
      _trim(p);
      _save();
    });
  }

  void recordWatch(String profile, {required String id, required String title, required String channel, required double fraction}) {
    if (fraction <= 0) return;
    _withLoaded(() {
      final p = _p(profile);
      final weight = fraction >= 0.9 ? 2.5 : fraction >= 0.5 ? 1.2 : 0.3;
      p.items[id] = (p.items[id] ?? 0) + weight * 0.8;
      if (channel.isNotEmpty) p.channels[channel] = (p.channels[channel] ?? 0) + weight;
      _bumpKeywords(p, '$title $channel', weight * 0.4);
      _trim(p);
      _save();
    });
  }

  double score(String profile, {required String id, required String title, required String channel}) {
    final p = _data[profile];
    if (p == null) return 0;
    var s = (p.items[id] ?? 0) * 1.2;
    if (channel.isNotEmpty) s += (p.channels[channel] ?? 0) * 1.6;
    var keyword = 0.0;
    for (final token in _tokens('$title $channel')) {
      keyword += p.keywords[token] ?? 0;
    }
    if (keyword > 12) keyword = 12;
    if (keyword < -8) keyword = -8;
    return s + keyword * 0.35;
  }

  List<MediaItem> rankMedia(String profile, List<MediaItem> items) {
    if (items.length < 2 || _data[profile] == null) return items;
    final indexed = items.asMap().entries.toList();
    indexed.sort((a, b) {
      final cmp = score(profile, id: b.value.id, title: b.value.title, channel: b.value.channelName)
          .compareTo(score(profile, id: a.value.id, title: a.value.title, channel: a.value.channelName));
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });
    return indexed.map((e) => e.value).toList();
  }

  List<ShortItem> rankShorts(String profile, List<ShortItem> items) {
    if (items.length < 2 || _data[profile] == null) return items;
    final indexed = items.asMap().entries.toList();
    indexed.sort((a, b) {
      final cmp = score(profile, id: b.value.id, title: b.value.title, channel: b.value.channelName)
          .compareTo(score(profile, id: a.value.id, title: a.value.title, channel: a.value.channelName));
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });
    return indexed.map((e) => e.value).toList();
  }

  void clearProfile(String profile) {
    _withLoaded(() {
      _data.remove(profile);
      _save();
    });
  }

  void _bumpKeywords(_ProfilePrefs p, String text, double amount) {
    for (final token in _tokens(text)) {
      p.keywords[token] = (p.keywords[token] ?? 0) + amount;
    }
  }

  static List<String> _tokens(String text) {
    return text
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 3 && !_stop.contains(t) && !RegExp(r'^\d+$').hasMatch(t))
        .toSet()
        .toList();
  }

  void _trim(_ProfilePrefs p) {
    void trim(Map<String, double> map) {
      if (map.length <= 250) return;
      final entries = map.entries.toList()..sort((a, b) => b.value.abs().compareTo(a.value.abs()));
      map
        ..clear()
        ..addEntries(entries.take(200));
    }

    trim(p.channels);
    trim(p.keywords);
    trim(p.items);
  }
}

class _ProfilePrefs {
  final Map<String, double> channels;
  final Map<String, double> keywords;
  final Map<String, double> items;

  _ProfilePrefs({Map<String, double>? channels, Map<String, double>? keywords, Map<String, double>? items})
      : channels = channels ?? {},
        keywords = keywords ?? {},
        items = items ?? {};

  Map<String, dynamic> toJson() => {
        'channels': channels,
        'keywords': keywords,
        'items': items,
      };

  factory _ProfilePrefs.fromJson(Map<String, dynamic> json) {
    Map<String, double> read(String key) {
      final raw = json[key];
      if (raw is! Map) return {};
      final out = <String, double>{};
      raw.forEach((k, v) {
        final d = v is num ? v.toDouble() : double.tryParse(v.toString());
        if (d != null && d != 0) out[k.toString()] = d;
      });
      return out;
    }

    return _ProfilePrefs(channels: read('channels'), keywords: read('keywords'), items: read('items'));
  }
}
