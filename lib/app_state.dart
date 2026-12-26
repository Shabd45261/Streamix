import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'services/feed_engine.dart';

enum ProfileType { movies, adult, youtube }

extension ProfileTypeX on ProfileType {
  String get label => switch (this) {
        ProfileType.movies => 'Movies',
        ProfileType.adult => 'Adult',
        ProfileType.youtube => 'YouTube',
      };
  String get letter => label.substring(0, 1).toUpperCase();
}

ProfileType profileForContent(String type) {
  if (type == 'adult') return ProfileType.adult;
  if (type == 'youtube' || type == 'short' || type == 'channel') return ProfileType.youtube;
  return ProfileType.movies;
}

/// Older builds labelled every vertical clip as "short". Use the media host
/// to tell Adult shorts apart from YouTube shorts when migrating.
ProfileType profileForHistory(HistoryEntry entry) {
  final id = entry.id.toLowerCase();
  final poster = entry.poster.toLowerCase();
  final stream = entry.streamUrl.toLowerCase();
  // Strong id signals first.
  if (id.startsWith('tt') || id.startsWith('tmdb:')) return ProfileType.movies;
  if (id.startsWith('http')) {
    if (id.contains('youtube') || id.contains('youtu.be')) return ProfileType.youtube;
    return ProfileType.adult;
  }
  if (entry.type == 'short') {
    if (poster.contains('b-cdn') ||
        poster.contains('fikfap') ||
        poster.contains('redgifs') ||
        stream.contains('fikfap') ||
        RegExp(r'^\d+$').hasMatch(entry.id)) {
      return ProfileType.adult;
    }
    return ProfileType.youtube;
  }
  return profileForContent(entry.type);
}

class HistoryEntry {
  final String id;
  final String title;
  final String poster;
  final String type;
  final int watchedAt;
  final String subtitle;
  final String channelName;
  final String channelId;
  final String streamUrl;
  final String channelAvatar;
  final String views;
  final String duration;
  final bool isShort;

  /// Backend that produced the item (`ext:<provider>` for a CloudStream
  /// extension, empty for built-in scrapers). Needed to replay an extension
  /// title from History after an app restart.
  final String source;
  const HistoryEntry({
    required this.id,
    required this.title,
    required this.poster,
    required this.type,
    required this.watchedAt,
    this.subtitle = '',
    this.channelName = '',
    this.channelId = '',
    this.streamUrl = '',
    this.channelAvatar = '',
    this.views = '',
    this.duration = '',
    this.isShort = false,
    this.source = '',
  });
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'poster': poster,
        'type': type,
        'watchedAt': watchedAt,
        'subtitle': subtitle,
        'channelName': channelName,
        'channelId': channelId,
        'streamUrl': streamUrl,
        'channelAvatar': channelAvatar,
        'views': views,
        'duration': duration,
        'isShort': isShort,
        'source': source,
      };
  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
        id: j['id'] ?? '',
        title: j['title'] ?? '',
        poster: j['poster'] ?? '',
        type: j['type'] ?? '',
        watchedAt: j['watchedAt'] ?? 0,
        subtitle: j['subtitle'] ?? '',
        channelName: j['channelName'] ?? '',
        channelId: j['channelId'] ?? '',
        streamUrl: j['streamUrl'] ?? '',
        channelAvatar: j['channelAvatar'] ?? '',
        views: j['views'] ?? '',
        duration: j['duration'] ?? '',
        isShort: j['isShort'] ?? (j['type'] == 'short'),
        source: j['source'] ?? '',
      );
}

/// A lightweight saved media record used by Watchlist, Liked and collections.
class SavedEntry {
  final String id;
  final String title;
  final String poster;
  final String type;
  final String subtitle;
  final String channelName;
  final String channelId;
  final int savedAt;

  /// Backend + stream info kept so a saved title can be played again from
  /// Library after an app restart (extension items, direct-URL items,
  /// YouTube / Shorts links). Older rows default to empty strings.
  final String source;
  final String streamUrl;
  final String duration;
  final String views;
  final String channelAvatar;
  const SavedEntry({
    required this.id,
    required this.title,
    this.poster = '',
    this.type = 'movie',
    this.subtitle = '',
    this.channelName = '',
    this.channelId = '',
    this.savedAt = 0,
    this.source = '',
    this.streamUrl = '',
    this.duration = '',
    this.views = '',
    this.channelAvatar = '',
  });

  factory SavedEntry.fromHistory(HistoryEntry h) => SavedEntry(
        id: h.id,
        title: h.title,
        poster: h.poster,
        type: h.type,
        subtitle: h.subtitle,
        channelName: h.channelName,
        channelId: h.channelId,
        savedAt: DateTime.now().millisecondsSinceEpoch,
        source: h.source,
        streamUrl: h.streamUrl,
        duration: h.duration,
        views: h.views,
        channelAvatar: h.channelAvatar,
      );

  factory SavedEntry.fromMedia(MediaItem m) => SavedEntry(
        id: m.id,
        title: m.title,
        poster: m.poster.isNotEmpty ? m.poster : m.backdrop,
        type: m.type,
        subtitle: m.subtitle,
        channelName: m.channelName,
        channelId: m.channelId,
        savedAt: DateTime.now().millisecondsSinceEpoch,
        source: m.source,
        streamUrl: m.streamUrl,
        duration: m.duration,
        views: m.views,
        channelAvatar: m.channelAvatar,
      );

  MediaItem toMedia() => MediaItem(
        id: id,
        title: title,
        poster: poster,
        backdrop: poster,
        type: type,
        subtitle: subtitle,
        channelName: channelName,
        channelId: channelId,
        source: source,
        streamUrl: streamUrl,
        duration: duration,
        views: views,
        channelAvatar: channelAvatar,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'poster': poster,
        'type': type,
        'subtitle': subtitle,
        'channelName': channelName,
        'channelId': channelId,
        'savedAt': savedAt,
        'source': source,
        'streamUrl': streamUrl,
        'duration': duration,
        'views': views,
        'channelAvatar': channelAvatar,
      };
  factory SavedEntry.fromJson(Map<String, dynamic> j) => SavedEntry(
        id: j['id'] ?? '',
        title: j['title'] ?? '',
        poster: j['poster'] ?? '',
        type: j['type'] ?? 'movie',
        subtitle: j['subtitle'] ?? '',
        channelName: j['channelName'] ?? '',
        channelId: j['channelId'] ?? '',
        savedAt: j['savedAt'] ?? 0,
        source: j['source'] ?? '',
        streamUrl: j['streamUrl'] ?? '',
        duration: j['duration'] ?? '',
        views: j['views'] ?? '',
        channelAvatar: j['channelAvatar'] ?? '',
      );
}

/// Playback position for one title, used by Continue watching.
class WatchEntry {
  final String id;
  final String title;
  final String poster;
  final String type;
  final String subtitle;
  final String channelName;
  final String channelId;
  final int positionMs;
  final int durationMs;
  final int updatedAt;
  final String seasonLabel;
  final String episodeTitle;
  final int season;
  final int episode;
  final int nextSeason;
  final int nextEpisode;
  final String nextEpisodeTitle;

  /// Backend + payload of the item that was playing, so Continue watching can
  /// resume extension titles and series episodes (which need their
  /// [EpisodeItem.data] handle) after a restart.
  final String source;
  final String streamUrl;
  final String episodeData;

  const WatchEntry({
    required this.id,
    required this.title,
    this.poster = '',
    this.type = 'movie',
    this.subtitle = '',
    this.channelName = '',
    this.channelId = '',
    this.positionMs = 0,
    this.durationMs = 0,
    this.updatedAt = 0,
    this.seasonLabel = '',
    this.episodeTitle = '',
    this.season = 0,
    this.episode = 0,
    this.nextSeason = 0,
    this.nextEpisode = 0,
    this.nextEpisodeTitle = '',
    this.source = '',
    this.streamUrl = '',
    this.episodeData = '',
  });

  bool get finished => durationMs > 0 && positionMs >= durationMs * 0.92;
  bool get hasNextEpisode => nextSeason > 0 && nextEpisode > 0;
  double get fraction => durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0);
  int get remainingMs => max(0, durationMs - positionMs);

  String get remainingLabel {
    if (durationMs <= 0) return '';
    if (finished) return 'Finished';
    final mins = (remainingMs / 60000).ceil();
    if (mins >= 60) {
      final h = mins ~/ 60;
      final m = mins % 60;
      return '${h}h ${m}m left';
    }
    return '${max(1, mins)} min left';
  }

  MediaItem toMedia() => MediaItem(
        id: id,
        title: title,
        poster: poster,
        backdrop: poster,
        type: type,
        subtitle: subtitle,
        channelName: channelName,
        channelId: channelId,
        source: source,
        streamUrl: streamUrl,
        duration: durationMs > 0 ? '${(durationMs / 1000).round()}' : '',
      );

  WatchEntry copyWith({int? positionMs, int? durationMs, int? updatedAt}) => WatchEntry(
        id: id,
        title: title,
        poster: poster,
        type: type,
        subtitle: subtitle,
        channelName: channelName,
        channelId: channelId,
        positionMs: positionMs ?? this.positionMs,
        durationMs: durationMs ?? this.durationMs,
        updatedAt: updatedAt ?? this.updatedAt,
        seasonLabel: seasonLabel,
        episodeTitle: episodeTitle,
        season: season,
        episode: episode,
        nextSeason: nextSeason,
        nextEpisode: nextEpisode,
        nextEpisodeTitle: nextEpisodeTitle,
        source: source,
        streamUrl: streamUrl,
        episodeData: episodeData,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'poster': poster,
        'type': type,
        'subtitle': subtitle,
        'channelName': channelName,
        'channelId': channelId,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'updatedAt': updatedAt,
        'seasonLabel': seasonLabel,
        'episodeTitle': episodeTitle,
        'season': season,
        'episode': episode,
        'nextSeason': nextSeason,
        'nextEpisode': nextEpisode,
        'nextEpisodeTitle': nextEpisodeTitle,
        'source': source,
        'streamUrl': streamUrl,
        'episodeData': episodeData,
      };

  factory WatchEntry.fromJson(Map<String, dynamic> j) => WatchEntry(
        id: j['id'] ?? '',
        title: j['title'] ?? '',
        poster: j['poster'] ?? '',
        type: j['type'] ?? 'movie',
        subtitle: j['subtitle'] ?? '',
        channelName: j['channelName'] ?? '',
        channelId: j['channelId'] ?? '',
        positionMs: j['positionMs'] ?? 0,
        durationMs: j['durationMs'] ?? 0,
        updatedAt: j['updatedAt'] ?? 0,
        seasonLabel: j['seasonLabel'] ?? '',
        episodeTitle: j['episodeTitle'] ?? '',
        season: j['season'] ?? 0,
        episode: j['episode'] ?? 0,
        nextSeason: j['nextSeason'] ?? 0,
        nextEpisode: j['nextEpisode'] ?? 0,
        nextEpisodeTitle: j['nextEpisodeTitle'] ?? '',
        source: j['source'] ?? '',
        streamUrl: j['streamUrl'] ?? '',
        episodeData: j['episodeData'] ?? '',
      );
}

class AppState extends ChangeNotifier {
  ProfileType profile = ProfileType.movies;
  final Map<ProfileType, bool> hidden = {for (final p in ProfileType.values) p: false};

  final Map<ProfileType, List<HistoryEntry>> _history = {};
  final Map<ProfileType, Map<String, SavedEntry>> _liked = {};
  final Map<ProfileType, Map<String, SavedEntry>> _watchlist = {};
  final Map<ProfileType, Map<String, WatchEntry>> _progress = {};
  final Map<ProfileType, List<String>> _recent = {};
  final Map<ProfileType, Set<String>> _hiddenItems = {};
  final Map<ProfileType, Set<String>> _hiddenChannels = {};
  final Map<ProfileType, Set<String>> _subscriptions = {};
  final Map<ProfileType, Map<String, List<SavedEntry>>> _collections = {};

  final Map<ProfileType, bool> _historyPaused = {};
  String _pin = '';
  bool adultUnlocked = false;

  bool ready = false;
  SharedPreferences? _sp;

  List<HistoryEntry> get history => _history[profile] ?? const [];
  Set<String> get liked => (_liked[profile] ?? const {}).keys.toSet();
  List<SavedEntry> get likedEntries => (_liked[profile] ?? const {}).values.toList();
  List<SavedEntry> get watchlist => (_watchlist[profile] ?? const {}).values.toList();
  List<WatchEntry> get continueWatching => progress;
  Future<void> removeContinueWatching(String id) async {
    final p = profile;
    _progressFor(p).remove(id);
    notifyListeners();
    await _saveProgress(p);
  }
  List<WatchEntry> get progress {
    final list = (_progress[profile] ?? const {}).values.toList();
    // Most recently watched first; the map keeps insertion order, which is
    // the opposite of what Continue Watching needs.
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }
  List<String> get recentSearches => _recent[profile] ?? const [];
  bool get hasPin => _pin.isNotEmpty;

  /// Whether new watch history is being recorded for the active profile.
  bool get historyPaused => _historyPaused[profile] ?? false;

  bool _pausedFor(ProfileType p) => _historyPaused[p] ?? false;

  List<HistoryEntry> _historyFor(ProfileType p) => _history.putIfAbsent(p, () => []);
  Map<String, SavedEntry> _likedFor(ProfileType p) => _liked.putIfAbsent(p, () => {});
  Map<String, SavedEntry> _watchlistFor(ProfileType p) => _watchlist.putIfAbsent(p, () => {});
  Map<String, WatchEntry> _progressFor(ProfileType p) => _progress.putIfAbsent(p, () => {});
  List<String> _recentFor(ProfileType p) => _recent.putIfAbsent(p, () => []);
  Set<String> _hiddenItemsFor(ProfileType p) => _hiddenItems.putIfAbsent(p, () => {});
  Set<String> _hiddenChannelsFor(ProfileType p) => _hiddenChannels.putIfAbsent(p, () => {});
  Set<String> _subscriptionsFor(ProfileType p) => _subscriptions.putIfAbsent(p, () => {});
  Map<String, List<SavedEntry>> _collectionsFor(ProfileType p) => _collections.putIfAbsent(p, () => {});

  Future<void> init() async {
    if (ready) return;
    final sp = await SharedPreferences.getInstance();
    _sp = sp;
    final p = sp.getString('profile');
    profile = ProfileType.values.firstWhere((e) => e.name == p, orElse: () => ProfileType.movies);
    for (final e in ProfileType.values) {
      hidden[e] = sp.getBool('hide_${e.name}') ?? false;
      _loadProfile(sp, e);
    }
    final legacyPaused = sp.getBool('history_paused') ?? false;
    for (final e in ProfileType.values) {
      _historyPaused[e] = sp.getBool('history_paused_${e.name}') ?? legacyPaused;
    }
    _pin = sp.getString('adult_pin') ?? '';
    _migrateLegacy(sp);
    ready = true;
    notifyListeners();
  }

  void _loadProfile(SharedPreferences sp, ProfileType p) {
    try {
      final h = sp.getString('history_${p.name}');
      if (h != null) {
        _history[p] = (json.decode(h) as List).map((e) => HistoryEntry.fromJson(Map<String, dynamic>.from(e))).toList();
      }
      final l = sp.getString('liked_${p.name}');
      if (l != null) {
        _liked[p] = {for (final e in (json.decode(l) as List)) SavedEntry.fromJson(Map<String, dynamic>.from(e)).id: SavedEntry.fromJson(Map<String, dynamic>.from(e))};
      }
      final w = sp.getString('watchlist_${p.name}');
      if (w != null) {
        _watchlist[p] = {for (final e in (json.decode(w) as List)) SavedEntry.fromJson(Map<String, dynamic>.from(e)).id: SavedEntry.fromJson(Map<String, dynamic>.from(e))};
      }
      final pr = sp.getString('progress_${p.name}');
      if (pr != null) {
        _progress[p] = {for (final e in (json.decode(pr) as List)) WatchEntry.fromJson(Map<String, dynamic>.from(e)).id: WatchEntry.fromJson(Map<String, dynamic>.from(e))};
      }
      final r = sp.getString('recent_${p.name}');
      if (r != null) _recent[p] = (json.decode(r) as List).map((e) => e.toString()).toList();
      _hiddenItems[p] = (sp.getStringList('hidden_items_${p.name}') ?? []).toSet();
      _hiddenChannels[p] = (sp.getStringList('hidden_channels_${p.name}') ?? []).toSet();
      _subscriptions[p] = (sp.getStringList('subscriptions_${p.name}') ?? []).toSet();
      final c = sp.getString('collections_${p.name}');
      if (c != null) {
        final decoded = json.decode(c) as Map;
        _collections[p] = {
          for (final e in decoded.entries)
            e.key.toString(): (e.value as List).map((x) => SavedEntry.fromJson(Map<String, dynamic>.from(x))).toList(),
        };
      }
    } catch (_) {}
  }

  /// Old builds stored one global history/liked list. v2 moved it into the
  /// selected profile; v3 splits it by content type so movie history can no
  /// longer leak into the YouTube or Adult libraries.
  void _migrateLegacy(SharedPreferences sp) {
    var changed = false;
    try {
      if (sp.getBool('profiles_migrated_v2') != true) {
        final h = sp.getString('history');
        if (h != null && (_history[profile]?.isEmpty ?? true)) {
          _history[profile] = (json.decode(h) as List).map((e) => HistoryEntry.fromJson(Map<String, dynamic>.from(e))).toList();
        }
        final l = sp.getStringList('liked');
        if (l != null && (_liked[profile]?.isEmpty ?? true)) {
          _liked[profile] = {for (final id in l) id: SavedEntry(id: id, title: id, savedAt: DateTime.now().millisecondsSinceEpoch)};
        }
        sp.setBool('profiles_migrated_v2', true);
        changed = true;
      }
      // v3: re-import the old global history once, into the right profiles.
      if (sp.getBool('profiles_migrated_v3') != true) {
        final h = sp.getString('history');
        if (h != null) {
          try {
            for (final raw in json.decode(h) as List) {
              final entry = HistoryEntry.fromJson(Map<String, dynamic>.from(raw));
              if (entry.id.isEmpty) continue;
              final list = _historyFor(profileForHistory(entry));
              if (!list.any((e) => e.id == entry.id)) list.add(entry);
            }
          } catch (_) {}
        }
        sp.setBool('profiles_migrated_v3', true);
        changed = true;
      }
      // v4: move anything saved under the wrong profile to its real one.
      // This keeps Adult shorts out of the YouTube library (and vice versa).
      if (sp.getBool('profiles_migrated_v5') != true) {
        for (final p in ProfileType.values) {
          final movedHistory = <HistoryEntry>[];
          _history[p]?.removeWhere((e) {
            final target = profileForHistory(e);
            if (target == p) return false;
            movedHistory.add(e);
            return true;
          });
          for (final e in movedHistory) {
            final list = _historyFor(profileForHistory(e));
            if (!list.any((x) => x.id == e.id)) list.add(e);
          }

          final movedProgress = <WatchEntry>[];
          _progress[p]?.removeWhere((_, e) {
            if (profileForContent(e.type) == p) return false;
            movedProgress.add(e);
            return true;
          });
          for (final e in movedProgress) {
            _progressFor(profileForContent(e.type))[e.id] = e;
          }

          final movedLiked = <SavedEntry>[];
          _liked[p]?.removeWhere((_, e) {
            if (e.type.isEmpty || profileForContent(e.type) == p) return false;
            movedLiked.add(e);
            return true;
          });
          for (final e in movedLiked) {
            _likedFor(profileForContent(e.type))[e.id] = e;
          }

          final movedWatchlist = <SavedEntry>[];
          _watchlist[p]?.removeWhere((_, e) {
            if (e.type.isEmpty || profileForContent(e.type) == p) return false;
            movedWatchlist.add(e);
            return true;
          });
          for (final e in movedWatchlist) {
            _watchlistFor(profileForContent(e.type))[e.id] = e;
          }
        }
        // Recovery: an earlier migration could have dropped movie history
        // instead of moving it. Re-import only when Movies is still empty.
        if (_history[ProfileType.movies]?.isEmpty ?? true) {
          final h = sp.getString('history');
          if (h != null) {
            try {
              for (final raw in json.decode(h) as List) {
                final entry = HistoryEntry.fromJson(Map<String, dynamic>.from(raw));
                if (profileForHistory(entry) != ProfileType.movies) continue;
                final list = _historyFor(ProfileType.movies);
                if (!list.any((e) => e.id == entry.id)) list.add(entry);
              }
            } catch (_) {}
          }
        }
        for (final p in ProfileType.values) {
          _history[p]?.sort((a, b) => b.watchedAt.compareTo(a.watchedAt));
        }
        sp.setBool('profiles_migrated_v5', true);
        changed = true;
      }
      if (changed) _saveAll();
    } catch (_) {}
  }

  Future<void> _saveAll() async {
    for (final p in ProfileType.values) {
      await _saveHistory(p);
      await _saveLiked(p);
      await _saveWatchlist(p);
      await _saveProgress(p);
      await _saveRecent(p);
    }
  }

  Future<void> _saveHistory(ProfileType p) async => _sp?.setString('history_${p.name}', json.encode((_history[p] ?? []).map((e) => e.toJson()).toList()));
  Future<void> _saveLiked(ProfileType p) async => _sp?.setString('liked_${p.name}', json.encode((_liked[p] ?? {}).values.map((e) => e.toJson()).toList()));
  Future<void> _saveWatchlist(ProfileType p) async => _sp?.setString('watchlist_${p.name}', json.encode((_watchlist[p] ?? {}).values.map((e) => e.toJson()).toList()));
  Future<void> _saveProgress(ProfileType p) async => _sp?.setString('progress_${p.name}', json.encode((_progress[p] ?? {}).values.map((e) => e.toJson()).toList()));
  Future<void> _saveRecent(ProfileType p) async => _sp?.setString('recent_${p.name}', json.encode(_recent[p] ?? []));
  Future<void> _saveHidden(ProfileType p) async {
    await _sp?.setStringList('hidden_items_${p.name}', (_hiddenItems[p] ?? <String>{}).toList());
    await _sp?.setStringList('hidden_channels_${p.name}', (_hiddenChannels[p] ?? <String>{}).toList());
  }

  Future<void> _saveSubscriptions(ProfileType p) async => _sp?.setStringList('subscriptions_${p.name}', (_subscriptions[p] ?? <String>{}).toList());
  Future<void> _saveCollections(ProfileType p) async => _sp?.setString(
        'collections_${p.name}',
        json.encode({for (final e in (_collections[p] ?? {}).entries) e.key: e.value.map((x) => x.toJson()).toList()}),
      );

  Future<void> setProfile(ProfileType p) async {
    if (p == profile) return;
    if (profile == ProfileType.adult) adultUnlocked = false;
    profile = p;
    await _sp?.setString('profile', p.name);
    notifyListeners();
  }

  Future<void> setHidden(ProfileType p, bool v) async {
    hidden[p] = v;
    await _sp?.setBool('hide_${p.name}', v);
    if (hidden[profile] == true) {
      profile = ProfileType.values.firstWhere((e) => hidden[e] != true, orElse: () => ProfileType.movies);
      await _sp?.setString('profile', profile.name);
    }
    notifyListeners();
  }

  List<ProfileType> get visibleProfiles => ProfileType.values.where((p) => hidden[p] != true).toList();

  void cycleProfile(int direction) {
    final list = visibleProfiles;
    if (list.isEmpty) return;
    final i = list.indexOf(profile);
    final next = list[(i + direction) % list.length];
    setProfile(next);
  }

  // ---------------------------------------------------------------- history

  Future<void> addHistory(HistoryEntry e, {ProfileType? forProfile}) async {
    final p = forProfile ?? profile;
    if (_pausedFor(p)) return;
    final list = _historyFor(p);
    list.removeWhere((h) => h.id == e.id);
    list.insert(0, e);
    if (list.length > 150) list.removeRange(150, list.length);
    await _saveHistory(p);
    notifyListeners();
  }

  Future<void> removeHistory(String id) async {
    _historyFor(profile).removeWhere((h) => h.id == id);
    _progressFor(profile).remove(id);
    await _saveHistory(profile);
    await _saveProgress(profile);
    notifyListeners();
  }

  Future<void> clearHistory() async {
    _historyFor(profile).clear();
    _progressFor(profile).clear();
    await _saveHistory(profile);
    await _saveProgress(profile);
    notifyListeners();
  }

  /// Clears the active profile's history and returns the previous entries so
  /// the caller can offer Undo via [restoreHistory].
  Future<List<HistoryEntry>> clearHistoryUndoable() async {
    final entries = [..._historyFor(profile)];
    await clearHistory();
    return entries;
  }

  Future<void> restoreHistory(List<HistoryEntry> entries) async {
    if (entries.isEmpty) return;
    final list = _historyFor(profile);
    for (final e in entries.reversed) {
      if (!list.any((x) => x.id == e.id)) list.add(e);
    }
    await _saveHistory(profile);
    notifyListeners();
  }

  /// Clears only Continue Watching (all watch progress) for the active
  /// profile and returns a snapshot for Undo.
  Future<void> clearProgress() async { await clearProgressUndoable(); }

  Future<List<WatchEntry>> clearProgressUndoable() async {
    final entries = _progressFor(profile).values.toList();
    _progressFor(profile).clear();
    await _saveProgress(profile);
    notifyListeners();
    return entries;
  }

  Future<void> restoreProgress(List<WatchEntry> entries) async {
    if (entries.isEmpty) return;
    final map = _progressFor(profile);
    for (final e in entries) {
      map[e.id] = e;
    }
    await _saveProgress(profile);
    notifyListeners();
  }

  /// Clears the Library (watch later) for the active profile and returns a
  /// snapshot for Undo.
  Future<void> clearWatchlist() async { await clearWatchlistUndoable(); }

  Future<List<SavedEntry>> clearWatchlistUndoable() async {
    final entries = _watchlistFor(profile).values.toList();
    _watchlistFor(profile).clear();
    await _saveWatchlist(profile);
    notifyListeners();
    return entries;
  }

  Future<void> restoreWatchlist(List<SavedEntry> entries) async {
    if (entries.isEmpty) return;
    final map = _watchlistFor(profile);
    for (final e in entries) {
      map[e.id] = e;
    }
    await _saveWatchlist(profile);
    notifyListeners();
  }

  /// Clears liked items for the active profile and returns a snapshot for Undo.
  Future<void> clearLiked() async { await clearLikedUndoable(); }

  Future<List<SavedEntry>> clearLikedUndoable() async {
    final entries = _likedFor(profile).values.toList();
    _likedFor(profile).clear();
    await _saveLiked(profile);
    notifyListeners();
    return entries;
  }

  Future<void> restoreLiked(List<SavedEntry> entries) async {
    if (entries.isEmpty) return;
    final map = _likedFor(profile);
    for (final e in entries) {
      map[e.id] = e;
    }
    await _saveLiked(profile);
    notifyListeners();
  }

  Future<void> setHistoryPaused(bool value) async {
    _historyPaused[profile] = value;
    await _sp?.setBool('history_paused_${profile.name}', value);
    notifyListeners();
  }

  // ---------------------------------------------------------------- progress

  Future<void> saveProgress({
    required MediaItem item,
    required Duration position,
    required Duration duration,
    EpisodeItem? episode,
  }) async {
    final p = profileForContent(item.type);
    if (_pausedFor(p) || duration.inMilliseconds <= 0) return;
    EpisodeItem? next;
    if (episode != null && item.episodes.isNotEmpty) {
      final idx = item.episodes.indexWhere((e) => e.season == episode.season && e.episode == episode.episode);
      if (idx >= 0 && idx + 1 < item.episodes.length) next = item.episodes[idx + 1];
    }
    final entry = WatchEntry(
      id: item.id,
      title: item.title,
      poster: item.poster.isNotEmpty ? item.poster : item.backdrop,
      type: item.type,
      subtitle: item.subtitle,
      channelName: item.channelName,
      channelId: item.channelId,
      positionMs: position.inMilliseconds,
      durationMs: duration.inMilliseconds,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      seasonLabel: episode != null ? 'S${episode.season} E${episode.episode}' : '',
      episodeTitle: episode?.title ?? '',
      season: episode?.season ?? 0,
      episode: episode?.episode ?? 0,
      nextSeason: next?.season ?? 0,
      nextEpisode: next?.episode ?? 0,
      nextEpisodeTitle: next?.title ?? '',
      source: item.source,
      streamUrl: item.streamUrl,
      episodeData: episode?.data ?? '',
    );
    final map = _progressFor(p);
    final previous = map[item.id];
    map[item.id] = entry;
    await _saveProgress(p);
    final material = previous == null ||
        previous.finished != entry.finished ||
        previous.season != entry.season ||
        previous.episode != entry.episode ||
        (entry.positionMs - previous.positionMs).abs() >= 10000;
    if (material) notifyListeners();
  }

  WatchEntry? progressFor(String id) => _progressFor(profile)[id];

  Future<void> removeProgress(String id, {String? type}) async {
    final p = type == null || type.isEmpty ? profile : profileForContent(type);
    _progressFor(p).remove(id);
    await _saveProgress(p);
    notifyListeners();
  }

  Future<void> markWatched(MediaItem item) async {
    final p = profileForContent(item.type);
    _progressFor(p)[item.id] = WatchEntry(
      id: item.id,
      title: item.title,
      poster: item.poster.isNotEmpty ? item.poster : item.backdrop,
      type: item.type,
      subtitle: item.subtitle,
      channelName: item.channelName,
      channelId: item.channelId,
      positionMs: 1,
      durationMs: 1,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _saveProgress(p);
    notifyListeners();
  }

  Future<void> markUnwatched(String id) async {
    for (final p in ProfileType.values) {
      if (_progress[p]?.containsKey(id) == true) {
        _progress[p]!.remove(id);
        await _saveProgress(p);
      }
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------- saved

  ProfileType _savedProfile(SavedEntry? entry, {String? type}) {
    final t = (entry?.type ?? type ?? '').trim();
    return t.isEmpty ? profile : profileForContent(t);
  }

  Future<void> toggleLiked(String id, {SavedEntry? entry, String? type}) async {
    final p = _savedProfile(entry, type: type);
    final map = _likedFor(p);
    if (map.containsKey(id)) {
      map.remove(id);
    } else {
      map[id] = entry ?? SavedEntry(id: id, title: id, savedAt: DateTime.now().millisecondsSinceEpoch);
    }
    await _saveLiked(p);
    notifyListeners();
  }

  /// Sets the liked state explicitly for the profile that owns [type].
  Future<void> setLiked(String id, bool liked, {SavedEntry? entry, String? type}) async {
    final p = _savedProfile(entry, type: type);
    final map = _likedFor(p);
    if (liked) {
      map[id] = entry ?? map[id] ?? SavedEntry(id: id, title: id, savedAt: DateTime.now().millisecondsSinceEpoch);
    } else {
      map.remove(id);
    }
    await _saveLiked(p);
    notifyListeners();
  }

  bool isLiked(String id, {String? type}) {
    if (type != null && type.isNotEmpty) return _likedFor(profileForContent(type)).containsKey(id);
    return _likedFor(profile).containsKey(id);
  }

  Future<void> addToWatchlist(SavedEntry entry) async {
    final p = _savedProfile(entry);
    _watchlistFor(p)[entry.id] = entry;
    await _saveWatchlist(p);
    notifyListeners();
  }

  Future<void> removeFromWatchlist(String id, {String? type}) async {
    final p = _savedProfile(null, type: type);
    _watchlistFor(p).remove(id);
    await _saveWatchlist(p);
    notifyListeners();
  }

  bool inWatchlist(String id, {String? type}) {
    if (type != null && type.isNotEmpty) return _watchlistFor(profileForContent(type)).containsKey(id);
    return _watchlistFor(profile).containsKey(id);
  }

  Future<void> toggleWatchlist(SavedEntry entry) async {
    final p = _savedProfile(entry);
    final map = _watchlistFor(p);
    if (map.containsKey(entry.id)) {
      map.remove(entry.id);
    } else {
      map[entry.id] = entry;
    }
    await _saveWatchlist(p);
    notifyListeners();
  }

  /// Sets the Library (watch later) state explicitly for the profile that
  /// owns [entry.type]. Returns true when the entry was added.
  Future<bool> setWatchlisted(SavedEntry entry, bool saved) async {
    final p = _savedProfile(entry);
    final map = _watchlistFor(p);
    if (saved) {
      map[entry.id] = entry;
    } else {
      map.remove(entry.id);
    }
    await _saveWatchlist(p);
    notifyListeners();
    return saved;
  }

  // ---------------------------------------------------------------- recent

  Future<void> addRecentSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final list = _recentFor(profile);
    list.removeWhere((e) => e.toLowerCase() == q.toLowerCase());
    list.insert(0, q);
    if (list.length > 10) list.removeRange(10, list.length);
    await _saveRecent(profile);
    notifyListeners();
  }

  Future<void> clearRecentSearches() async {
    _recentFor(profile).clear();
    await _saveRecent(profile);
    notifyListeners();
  }

  // ---------------------------------------------------------------- hiding

  bool isHiddenItem(String id) => _hiddenItemsFor(profile).contains(id);
  bool isHiddenChannel(String id) => id.isNotEmpty && _hiddenChannelsFor(profile).contains(id);

  Future<void> hideItem(String id) async {
    _hiddenItemsFor(profile).add(id);
    await _saveHidden(profile);
    notifyListeners();
  }

  Future<void> unhideItem(String id) async {
    _hiddenItemsFor(profile).remove(id);
    await _saveHidden(profile);
    notifyListeners();
  }

  Future<void> unhideAllItems() async {
    _hiddenItemsFor(profile).clear();
    await _saveHidden(profile);
    notifyListeners();
  }

  List<String> get hiddenItemIds => (_hiddenItems[profile] ?? const <String>{}).toList();

  Future<void> hideChannel(String id) async {
    if (id.isEmpty) return;
    _hiddenChannelsFor(profile).add(id);
    await _saveHidden(profile);
    notifyListeners();
  }

  Future<void> unhideChannel(String id) async {
    if (id.isEmpty) return;
    _hiddenChannelsFor(profile).remove(id);
    await _saveHidden(profile);
    notifyListeners();
  }

  Future<void> unhideAllChannels() async {
    _hiddenChannelsFor(profile).clear();
    await _saveHidden(profile);
    notifyListeners();
  }

  List<String> get hiddenChannelIds => (_hiddenChannels[profile] ?? const <String>{}).toList();

  // ---------------------------------------------------------------- channels

  bool isSubscribed(String channelId) => channelId.isNotEmpty && _subscriptionsFor(profile).contains(channelId);

  List<String> get subscribedChannels => (_subscriptionsFor(profile).toList()..sort());

  Future<void> setSubscribed(String channelId, bool subscribed) async {
    if (channelId.isEmpty) return;
    final set = _subscriptionsFor(profile);
    if (subscribed) {
      set.add(channelId);
    } else {
      set.remove(channelId);
    }
    await _saveSubscriptions(profile);
    notifyListeners();
  }

  Future<void> toggleSubscription(String channelId) async {
    if (channelId.isEmpty) return;
    final set = _subscriptionsFor(profile);
    if (!set.add(channelId)) set.remove(channelId);
    await _saveSubscriptions(profile);
    notifyListeners();
  }

  // ---------------------------------------------------------------- collections

  List<String> get collectionNames => (_collections[profile] ?? {}).keys.toList();

  Future<void> addToCollection(String name, SavedEntry entry) async {
    final map = _collectionsFor(profile);
    final list = map.putIfAbsent(name, () => []);
    list.removeWhere((e) => e.id == entry.id);
    list.insert(0, entry);
    await _saveCollections(profile);
    notifyListeners();
  }

  Future<void> createCollection(String name) async {
    _collectionsFor(profile).putIfAbsent(name, () => []);
    await _saveCollections(profile);
    notifyListeners();
  }

  List<SavedEntry> collectionEntries(String name) => _collectionsFor(profile)[name] ?? const [];

  Future<void> removeFromCollection(String name, String id) async {
    _collectionsFor(profile)[name]?.removeWhere((e) => e.id == id);
    await _saveCollections(profile);
    notifyListeners();
  }

  bool isInCollection(String name, String id) => collectionEntries(name).any((e) => e.id == id);

  /// Collections that already contain [id], for "In playlists" chips.
  List<String> collectionsContaining(String id) =>
      collectionNames.where((n) => collectionEntries(n).any((e) => e.id == id)).toList();

  /// Renames a collection (and moves its entries). Returns false when the
  /// name is empty or already taken by another collection.
  Future<bool> renameCollection(String oldName, String newName) async {
    final clean = newName.trim();
    if (clean.isEmpty || oldName == clean) return false;
    final map = _collectionsFor(profile);
    if (!map.containsKey(oldName) || map.containsKey(clean)) return false;
    final entries = map.remove(oldName) ?? [];
    map[clean] = entries;
    await _saveCollections(profile);
    notifyListeners();
    return true;
  }

  Future<void> deleteCollection(String name) async {
    _collectionsFor(profile).remove(name);
    await _saveCollections(profile);
    notifyListeners();
  }

  /// Moves the entry at [from] to [to] inside a collection (reorder).
  Future<void> reorderCollectionEntry(String name, int from, int to) async {
    final list = _collectionsFor(profile)[name];
    if (list == null || from < 0 || from >= list.length) return;
    final item = list.removeAt(from);
    list.insert(to.clamp(0, list.length), item);
    await _saveCollections(profile);
    notifyListeners();
  }

  /// Inserts [entry] at [index] (used to undo a removal from a collection).
  Future<void> addToCollectionAt(String name, SavedEntry entry, int index) async {
    final list = _collectionsFor(profile).putIfAbsent(name, () => []);
    list.removeWhere((e) => e.id == entry.id);
    list.insert(index.clamp(0, list.length), entry);
    await _saveCollections(profile);
    notifyListeners();
  }

  /// Moves the collection at [index] by [delta] (-1 up, +1 down).
  Future<void> reorderCollection(int index, int delta) async {
    final map = _collectionsFor(profile);
    final keys = map.keys.toList();
    final target = index + delta;
    if (index < 0 || index >= keys.length || target < 0 || target >= keys.length) return;
    final moved = keys.removeAt(index);
    keys.insert(target, moved);
    final reordered = <String, List<SavedEntry>>{for (final k in keys) k: map[k] ?? []};
    _collections[profile] = reordered;
    await _saveCollections(profile);
    notifyListeners();
  }

  // ---------------------------------------------------------------- privacy

  static const _pinPrefix = 'sha256:';

  static String _hashPin(String pin, String salt) {
    final digest = sha256.convert(utf8.encode('$salt:$pin'));
    return '$_pinPrefix$salt:$digest';
  }

  static String _newSalt() {
    final r = Random.secure();
    final bytes = List<int>.generate(16, (_) => r.nextInt(256));
    return base64Url.encode(bytes);
  }

  static bool _isHashedPin(String value) => value.startsWith(_pinPrefix);

  Future<void> _persistPin(String value) async {
    _pin = value;
    await _sp?.setString('adult_pin', value);
  }

  Future<void> setPin(String pin) async {
    await _persistPin(_hashPin(pin, _newSalt()));
    notifyListeners();
  }

  Future<void> clearPin() async {
    _pin = '';
    await _sp?.remove('adult_pin');
    adultUnlocked = false;
    notifyListeners();
  }

  bool verifyPin(String pin) {
    if (_pin.isEmpty) return false;
    if (_isHashedPin(_pin)) {
      final parts = _pin.split(':');
      if (parts.length != 3) return false;
      final salt = parts[1];
      final expected = _hashPin(pin, salt);
      final ok = expected == _pin;
      return ok;
    }
    // Legacy plaintext PIN (pre-1.1.4): accept once, then migrate to hash.
    final ok = pin == _pin;
    if (ok) {
      final migrated = _hashPin(pin, _newSalt());
      _pin = migrated;
      unawaited(_sp?.setString('adult_pin', migrated) ?? Future<void>.value());
    }
    return ok;
  }

  void unlockAdult() {
    adultUnlocked = true;
    notifyListeners();
  }

  void lockAdult() {
    adultUnlocked = false;
    notifyListeners();
  }

  /// Exports local user data (no secrets) as a JSON map for backup.
  Map<String, dynamic> exportUserData() {
    final prefs = <String, dynamic>{};
    final keys = _sp?.getKeys() ?? const <String>{};
    for (final k in keys) {
      if (k.startsWith('pos_') || k.startsWith('speed_') || k.startsWith('audio_') || k.startsWith('sub_') || k.startsWith('ui_') || k.startsWith('provider_')) {
        final v = _sp?.get(k);
        if (v is int || v is double || v is String || v is bool) prefs[k] = v;
      }
    }
    return {
      'schema': 1,
      'appVersion': '1.1.3+288',
      'exportedAt': DateTime.now().toIso8601String(),
      'profile': profile.name,
      'playbackPrefs': prefs,
      'profiles': {
        for (final p in ProfileType.values)
          p.name: {
            'hidden': hidden[p] == true,
            'historyPaused': _historyPaused[p] == true,
            'history': (_history[p] ?? const []).map((e) => e.toJson()).toList(),
            'watchlist': (_watchlist[p] ?? const {}).values.map((e) => e.toJson()).toList(),
            'liked': (_liked[p] ?? const {}).values.map((e) => e.toJson()).toList(),
            'progress': (_progress[p] ?? const {}).values.map((e) => e.toJson()).toList(),
            'recentSearches': _recent[p] ?? const <String>[],
            'hiddenItems': (_hiddenItems[p] ?? const <String>{}).toList(),
            'hiddenChannels': (_hiddenChannels[p] ?? const <String>{}).toList(),
            'subscriptions': (_subscriptions[p] ?? const <String>{}).toList(),
            'collections': {
              for (final entry in (_collections[p] ?? const <String, List<SavedEntry>>{}).entries)
                entry.key: entry.value.map((e) => e.toJson()).toList(),
            },
          },
      },
    };
  }

  /// Imports local user data from [data]. Returns a summary message.
  Future<String> importUserData(Map<String, dynamic> data) async {
    final profiles = data['profiles'];
    if (profiles is! Map) throw const FormatException('Backup file is missing profile data.');
    var imported = 0;
    for (final p in ProfileType.values) {
      final raw = profiles[p.name];
      if (raw is! Map) continue;
      final map = raw.cast<String, dynamic>();
      hidden[p] = map['hidden'] == true;
      _historyPaused[p] = map['historyPaused'] == true;
      List<T> readList<T>(String key, T Function(dynamic) parse) {
        final v = map[key];
        if (v is! List) return <T>[];
        final out = <T>[];
        for (final item in v) {
          try { out.add(parse(item)); } catch (_) {}
        }
        return out;
      }
      _history[p] = readList('history', (e) => HistoryEntry.fromJson((e as Map).cast<String, dynamic>()));
      _watchlist[p] = {for (final e in readList('watchlist', (e) => SavedEntry.fromJson((e as Map).cast<String, dynamic>()))) e.id: e};
      _liked[p] = {for (final e in readList('liked', (e) => SavedEntry.fromJson((e as Map).cast<String, dynamic>()))) e.id: e};
      _progress[p] = {for (final e in readList('progress', (e) => WatchEntry.fromJson((e as Map).cast<String, dynamic>()))) e.id: e};
      final recent = map['recentSearches'];
      _recent[p] = recent is List ? recent.whereType<String>().toList() : <String>[];
      final hiddenItems = map['hiddenItems'];
      _hiddenItems[p] = hiddenItems is List ? hiddenItems.whereType<String>().toSet() : <String>{};
      final hiddenChannels = map['hiddenChannels'];
      _hiddenChannels[p] = hiddenChannels is List ? hiddenChannels.whereType<String>().toSet() : <String>{};
      final subs = map['subscriptions'];
      _subscriptions[p] = subs is List ? subs.whereType<String>().toSet() : <String>{};
      final cols = map['collections'];
      final colMap = <String, List<SavedEntry>>{};
      if (cols is Map) {
        for (final entry in cols.entries) {
          final name = entry.key.toString().trim();
          if (name.isEmpty || entry.value is! List) continue;
          final items = <SavedEntry>[];
          for (final item in (entry.value as List)) {
            try { items.add(SavedEntry.fromJson((item as Map).cast<String, dynamic>())); } catch (_) {}
          }
          colMap[name] = items;
        }
      }
      _collections[p] = colMap;
      await _saveHistory(p);
      await _saveLiked(p);
      await _saveWatchlist(p);
      await _saveProgress(p);
      await _saveRecent(p);
      await _saveHidden(p);
      await _saveSubscriptions(p);
      await _saveCollections(p);
      await _sp?.setBool('hide_${p.name}', hidden[p] == true);
      await _sp?.setBool('history_paused_${p.name}', _historyPaused[p] == true);
      imported++;
    }
    final requested = data['profile'];
    if (requested is String) {
      final next = ProfileType.values.where((p) => p.name == requested).firstOrNull;
      if (next != null) profile = next;
      await _sp?.setString('profile', profile.name);
    }
    final playbackPrefs = data['playbackPrefs'];
    if (playbackPrefs is Map) {
      for (final entry in playbackPrefs.entries) {
        final k = entry.key.toString();
        if (!(k.startsWith('pos_') || k.startsWith('speed_') || k.startsWith('audio_') || k.startsWith('sub_') || k.startsWith('ui_') || k.startsWith('provider_'))) continue;
        final v = entry.value;
        if (v is int) await _sp?.setInt(k, v);
        else if (v is double) await _sp?.setDouble(k, v);
        else if (v is String) await _sp?.setString(k, v);
        else if (v is bool) await _sp?.setBool(k, v);
      }
    }
    notifyListeners();
    return 'Imported data for $imported profile${imported == 1 ? '' : 's'}.';
  }

  Future<void> clearEverything(ProfileType p) async {
    _history[p]?.clear();
    _liked[p]?.clear();
    _watchlist[p]?.clear();
    _progress[p]?.clear();
    _recent[p]?.clear();
    _hiddenItems[p]?.clear();
    _hiddenChannels[p]?.clear();
    _subscriptions[p]?.clear();
    _collections[p]?.clear();
    await _saveHistory(p);
    await _saveLiked(p);
    await _saveWatchlist(p);
    await _saveProgress(p);
    await _saveRecent(p);
    await _saveHidden(p);
    await _saveSubscriptions(p);
    await _saveCollections(p);
    FeedEngine.instance.clearProfile(p.name);
    notifyListeners();
  }
}
