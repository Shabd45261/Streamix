import 'dart:async';
import 'dart:convert';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../models.dart';
import 'fuzzy.dart';
import 'http.dart';

/// YouTube via direct extraction (youtube_explode_dart).
class YoutubeService {
  static YoutubeExplode _yt = YoutubeExplode();

  /// Uses the signed-in session's cookies for every YouTube request.
  /// Passing null returns to the anonymous client.
  static void configureAuth(String? cookie) {
    final c = (cookie ?? '').trim();
    _yt = c.isEmpty ? YoutubeExplode() : YoutubeExplode(_SignedInHttpClient(c));
    _streamCache.clear();
    _searchCache.clear();
    _avatarCache.clear();
    _channelCache.clear();
    _shortsCache = null;
    _shortsAt = null;
  }
  static final Map<String, String> _streamCache = {};
  static final Map<String, String> _avatarCache = {};
  static final Map<String, Channel> _channelCache = {};
  static final Set<String> _badQueries = {};
  static final Map<String, ({DateTime at, List<Video> videos})> _searchCache = {};
  static final Map<String, ({DateTime at, List<String> items})> _suggestionCache = {};
  static const _cacheTtl = Duration(minutes: 10);

  // YouTube throttles bursts of search requests; keep at most 3 in flight.
  static int _activeSearches = 0;
  static final List<Completer<void>> _searchQueue = [];

  static Future<T> _limited<T>(Future<T> Function() action) async {
    if (_activeSearches >= 3) {
      final waiter = Completer<void>();
      _searchQueue.add(waiter);
      await waiter.future;
    }
    _activeSearches++;
    try {
      return await action();
    } finally {
      _activeSearches--;
      if (_searchQueue.isNotEmpty) _searchQueue.removeAt(0).complete();
    }
  }

  static Future<List<MediaItem>> search(String query, {bool withChannelAvatars = true}) async {
    final videos = await _searchVideos(query);
    if (videos.isEmpty) return [];
    var items = videos.map(_video).toList();
    if (withChannelAvatars) items = await _withAvatars(items);
    return items;
  }

  /// Search that survives YouTube pages the parser can't read. Some queries
  /// (e.g. "Men Of Culture") throw while parsing a result; retrying with a
  /// slightly different query returns normal results.
  static Future<List<Video>> _searchVideos(String query, {int limit = 24}) async {
    final cacheKey = query.trim().toLowerCase();
    final cached = _searchCache[cacheKey];
    if (cached != null && DateTime.now().difference(cached.at) < _cacheTtl) {
      return cached.videos.take(limit).toList();
    }

    final variants = <String>[];
    final seen = <String>{};
    void add(String q) {
      final v = q.trim();
      if (v.isNotEmpty && seen.add(v.toLowerCase())) variants.add(v);
    }

    // Keep the original first; " video" is the known-good fallback. Only ask
    // for autocomplete suggestions after those fail - it is an extra network
    // round trip on every search otherwise.
    add(query);
    add('$query video');
    var suggestionsAdded = false;

    var attempts = 0;
    var index = 0;
    while (index < variants.length) {
      if (attempts++ >= 8) break;
      final q = variants[index++];
      if (_badQueries.contains(q)) continue;
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final results = await _limited(() => _yt.search.search(q)).timeout(const Duration(seconds: 15));
          final videos = results.whereType<Video>().take(limit).toList();
          if (videos.isNotEmpty) {
            _searchCache[cacheKey] = (at: DateTime.now(), videos: videos);
            return videos;
          }
          break;
        } catch (_) {
          if (attempt == 1) {
            _badQueries.add(q);
          } else {
            await Future.delayed(const Duration(milliseconds: 300));
          }
        }
      }
      // Fetch suggestions lazily, after the cheap variants failed.
      if (!suggestionsAdded && index >= 2) {
        suggestionsAdded = true;
        for (final s in await _suggestions(query)) {
          add(s);
        }
        for (final v in Fuzzy.variants(query)) {
          add(v);
        }
      }
      await Future.delayed(const Duration(milliseconds: 100));
    }
    return [];
  }

  /// YouTube autocomplete suggestions give us queries that actually return
  /// results when the literal query trips the extractor.
  static Future<List<String>> _suggestions(String query) async {
    final key = query.trim().toLowerCase();
    final cached = _suggestionCache[key];
    if (cached != null && DateTime.now().difference(cached.at) < _cacheTtl) {
      return cached.items;
    }
    try {
      final raw = await Http.getText(
        'https://suggestqueries.google.com/complete/search?client=youtube&ds=yt&hl=en&q=${Uri.encodeQueryComponent(query)}',
        timeout: 8,
      );
      final start = raw.indexOf('(');
      final end = raw.lastIndexOf(')');
      if (start < 0 || end <= start) return [];
      final data = json.decode(raw.substring(start + 1, end));
      if (data is List && data.length > 1 && data[1] is List) {
        final items = (data[1] as List)
            .map((e) => e is List && e.isNotEmpty ? e.first.toString() : '')
            .where((e) => e.isNotEmpty)
            .take(6)
            .toList();
        _suggestionCache[key] = (at: DateTime.now(), items: items);
        return items;
      }
    } catch (_) {}
    return [];
  }

  static MediaItem _video(Video v) {
    final dur = v.duration?.inSeconds ?? 0;
    final thumb = v.thumbnails.highResUrl.isNotEmpty
        ? v.thumbnails.highResUrl
        : (v.thumbnails.mediumResUrl.isNotEmpty ? v.thumbnails.mediumResUrl : 'https://img.youtube.com/vi/${v.id.value}/hqdefault.jpg');
    return MediaItem(
      id: v.id.value,
      title: v.title,
      poster: thumb,
      backdrop: thumb,
      type: dur > 0 && dur <= 90 ? 'short' : 'youtube',
      subtitle: v.author,
      channelName: v.author,
      channelAvatar: _avatarCache[v.channelId.value] ?? '',
      channelId: v.channelId.value,
      duration: _fmtDuration(v.duration),
      views: _count(v.engagement.viewCount),
    );
  }

  static Future<List<MediaItem>> _withAvatars(List<MediaItem> items) async {
    final ids = <String>{};
    for (final m in items) {
      if (m.channelId.isEmpty || _avatarCache.containsKey(m.channelId)) continue;
      ids.add(m.channelId);
      if (ids.length >= 10) break;
    }
    final list = ids.toList();
    await Future.wait(list.map((id) async {
      try {
        final ch = await _yt.channels.get(id).timeout(const Duration(seconds: 4));
        _avatarCache[id] = ch.logoUrl;
        _channelCache[id] = ch;
      } catch (_) {
        _avatarCache[id] = '';
      }
    }));
    return items
        .map((m) {
          final avatar = _avatarCache[m.channelId] ?? '';
          return avatar.isEmpty ? m : m.copyWith(channelAvatar: avatar);
        })
        .toList();
  }

  static Future<String> channelAvatar(String channelId) async {
    final cached = _avatarCache[channelId];
    if (cached != null) return cached;
    try {
      final ch = await _yt.channels.get(channelId).timeout(const Duration(seconds: 6));
      _channelCache[channelId] = ch;
      _avatarCache[channelId] = ch.logoUrl;
      return ch.logoUrl;
    } catch (_) {
      _avatarCache[channelId] = '';
      return '';
    }
  }

  static String _fmtDuration(Duration? d) {
    if (d == null) return '';
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  static String _count(int v) {
    if (v <= 0) return '';
    if (v >= 1000000000) return '${(v / 1000000000).toStringAsFixed(1)}B views';
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M views';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}K views';
    return '$v views';
  }

  /// Extract unique channels from video results, prioritizing names matching [query].
  static List<MediaItem> channelsFromVideos(List<MediaItem> videos, String query) {
    final q = query.toLowerCase().trim();
    final seen = <String>{};
    final out = <MediaItem>[];
    for (final v in videos) {
      final id = v.channelId.trim();
      final name = v.channelName.trim();
      if (id.isEmpty || name.isEmpty || !seen.add(id)) continue;
      out.add(MediaItem(
        id: id,
        title: name,
        poster: v.channelAvatar,
        backdrop: v.channelAvatar,
        type: 'channel',
        subtitle: 'Channel',
        channelName: name,
        channelId: id,
        channelAvatar: v.channelAvatar,
      ));
    }
    out.sort((a, b) {
      final am = a.title.toLowerCase().contains(q) ? 0 : 1;
      final bm = b.title.toLowerCase().contains(q) ? 0 : 1;
      return am.compareTo(bm);
    });
    return out.take(10).toList();
  }

  static Future<List<MediaItem>> trending({String region = 'US'}) => search('trending videos');

  static Future<List<MediaItem>> homeRows(String seed) async {
    final queries = [seed, '$seed music', '$seed gaming', '$seed tech', '$seed comedy'];
    final lists = await Future.wait(queries.map(search));
    return lists.expand((e) => e).toList();
  }

  static List<ShortItem>? _shortsCache;
  static DateTime? _shortsAt;

  static Future<List<ShortItem>> shortsFeed() async {
    if (_shortsCache != null && _shortsAt != null && DateTime.now().difference(_shortsAt!).inMinutes < 15) {
      return _shortsCache!;
    }
    final queries = ['#shorts viral', '#shorts trending'];
    final seen = <String>{};
    final out = <ShortItem>[];
    for (final q in queries) {
      try {
        final list = await search(q).timeout(const Duration(seconds: 15));
        for (final v in list) {
          if (!seen.add(v.id)) continue;
          out.add(ShortItem(
            id: v.id,
            title: v.title,
            thumbnail: v.poster,
            channelName: v.channelName,
            channelAvatar: v.channelAvatar,
            channelUrl: v.channelId,
            channelId: v.channelId,
            views: v.views,
            source: 'youtube',
          ));
        }
      } catch (_) {}
    }
    if (out.isNotEmpty) {
      _shortsCache = out;
      _shortsAt = DateTime.now();
    }
    return out;
  }

  static Future<List<ShortItem>> searchShorts(String q) async {
    final items = await search(q, withChannelAvatars: true);
    return items
        .map((v) => ShortItem(
              id: v.id,
              title: v.title,
              thumbnail: v.poster,
              channelName: v.channelName,
              channelAvatar: v.channelAvatar,
              channelUrl: v.channelId,
              channelId: v.channelId,
              views: v.views,
              source: 'youtube',
            ))
        .toList();
  }

  static Future<Map<String, dynamic>?> channel(String channelId) async {
    try {
      Channel? ch = _channelCache[channelId];
      for (var attempt = 0; attempt < 2 && ch == null; attempt++) {
        try {
          ch = await _yt.channels.get(channelId).timeout(const Duration(seconds: 10));
        } catch (_) {
          if (attempt == 0) await Future.delayed(const Duration(milliseconds: 400));
        }
      }
      if (ch == null) return null;
      _channelCache[channelId] = ch;
      _avatarCache[channelId] = ch.logoUrl;

      final uploads = <Video>[];
      final seen = <String>{};
      void addAll(Iterable<Video> vids) {
        for (final v in vids) {
          if (v.channelId.value != channelId) continue;
          if (seen.add(v.id.value)) uploads.add(v);
        }
      }

      // The uploads playlist endpoint is sometimes empty; fall back to search.
      try {
        await for (final v in _yt.channels.getUploads(channelId).timeout(const Duration(seconds: 8))) {
          addAll([v]);
          if (uploads.length >= 60) break;
        }
      } catch (_) {}
      if (uploads.length < 8) {
        for (final q in [ch.title, '${ch.title} shorts', '${ch.title} videos', '${ch.title} latest']) {
          addAll(await _searchVideos(q));
          if (uploads.length >= 30) break;
        }
      }

      String description = '';
      try {
        final about = await _yt.channels.getAboutPage(channelId).timeout(const Duration(seconds: 6));
        description = about.description ?? '';
      } catch (_) {}

      return {
        'name': ch.title,
        'avatarUrl': ch.logoUrl,
        'bannerUrl': ch.bannerUrl,
        'subscriberCount': ch.subscribersCount,
        'description': description,
        'relatedStreams': uploads
            .map((v) => {
                  'url': '/watch?v=${v.id.value}',
                  'title': v.title,
                  'thumbnail': v.thumbnails.highResUrl.isNotEmpty ? v.thumbnails.highResUrl : v.thumbnails.mediumResUrl,
                  'uploaderName': v.author,
                  'duration': v.duration?.inSeconds ?? 0,
                  'viewCount': v.engagement.viewCount,
                })
            .toList(),
      };
    } catch (_) {
      return null;
    }
  }

  /// All playable qualities for a video: adaptive HLS first, then the muxed
  /// (video+audio) renditions sorted by resolution.
  static Future<List<StreamOption>> streamOptions(String videoId) async {
    final out = <StreamOption>[];
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final yt = attempt == 0 ? _yt : YoutubeExplode();
        final manifest = await yt.videos.streamsClient.getManifest(videoId).timeout(const Duration(seconds: 20));
        if (attempt == 1) yt.close();
        // Prefer muxed (video+audio) for reliability; HLS as an option too.
        final muxed = manifest.muxed.toList()
          ..sort((a, b) => b.videoResolution.height.compareTo(a.videoResolution.height));
        for (final s in muxed) {
          final h = s.videoResolution.height;
          final label = s.qualityLabel.isNotEmpty ? s.qualityLabel : (h > 0 ? '${h}p' : 'Muxed');
          final url = s.url.toString();
          if (url.isEmpty) continue;
          out.add(StreamOption(url: url, label: '$label (muxed)', quality: h));
        }
        if (manifest.hls.isNotEmpty) {
          final hls = manifest.hls.first.url.toString();
          if (hls.isNotEmpty) out.insert(0, StreamOption(url: hls, label: 'Auto (HLS)', quality: 10000));
        }
        if (out.isNotEmpty) {
          _streamCache[videoId] = out.first.url;
          return out;
        }
      } catch (_) {
        // retry with a fresh client
      }
    }
    final url = await streamUrl(videoId, forceRefresh: true);
    if (url.isNotEmpty) out.add(StreamOption(url: url, label: 'Auto', quality: 0));
    return out;
  }

  static Future<String> streamUrl(String videoId, {bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final cached = _streamCache[videoId];
      if (cached != null && cached.isNotEmpty) return cached;
    }
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final yt = attempt == 0 ? _yt : YoutubeExplode();
        final manifest = await yt.videos.streamsClient.getManifest(videoId).timeout(const Duration(seconds: 15));
        if (attempt == 1) yt.close();
        if (manifest.muxed.isNotEmpty) {
          final url = manifest.muxed.withHighestBitrate().url.toString();
          if (url.isNotEmpty) {
            _streamCache[videoId] = url;
            return url;
          }
        }
        if (manifest.hls.isNotEmpty) {
          final hls = manifest.hls.first.url.toString();
          if (hls.isNotEmpty) {
            _streamCache[videoId] = hls;
            return hls;
          }
        }
        final audioVideo = manifest.audioOnly.isNotEmpty && manifest.videoOnly.isNotEmpty ? manifest.videoOnly.withHighestBitrate().url.toString() : '';
        if (audioVideo.isNotEmpty) {
          _streamCache[videoId] = audioVideo;
          return audioVideo;
        }
      } catch (_) {}
    }
    return '';
  }

  static Future<String> trailerStream(String title, {String year = ''}) async {
    final queries = [
      '$title $year official trailer',
      '$title trailer',
      '$title $year movie trailer',
    ];
    for (final q in queries) {
      final results = await search(q);
      for (final r in results.take(4)) {
        final url = await streamUrl(r.id);
        if (url.isNotEmpty) return url;
      }
    }
    return '';
  }

  static String videoIdFromUrl(String url) {
    if (url.isEmpty) return '';
    if (url.contains('/shorts/')) return url.split('/shorts/').last.split('?').first;
    final u = Uri.tryParse(url.startsWith('http') ? url : 'https://x.com$url');
    return u?.queryParameters['v'] ?? url.split('v=').last.split('&').first;
  }

  static String channelIdFromUrl(String url) {
    if (url.isEmpty) return '';
    final parts = url.split('/').where((e) => e.isNotEmpty).toList();
    final i = parts.indexOf('channel');
    if (i >= 0 && i + 1 < parts.length) return parts[i + 1];
    return parts.isEmpty ? '' : parts.last;
  }
  /// Comments on a video (first page).
  static Future<List<Comment>> comments(String videoId) async {
    final video = await _yt.videos.get(videoId);
    final list = await _yt.videos.comments.getComments(video);
    return list?.toList() ?? const [];
  }

  /// Related videos as feed items.
  static Future<List<MediaItem>> related(String videoId) async {
    final video = await _yt.videos.get(videoId);
    final list = await _yt.videos.getRelatedVideos(video);
    if (list == null) return const [];
    return list.map((v) => MediaItem(
      id: v.id.value,
      title: v.title,
      poster: v.thumbnails.highResUrl,
      type: 'youtube',
      subtitle: v.author,
      channelName: v.author,
      channelId: v.channelId.value,
      duration: _durationText(v.duration),
    )).toList();
  }

  static String _durationText(Duration? d) {
    if (d == null || d == Duration.zero) return '';
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
  }

}


/// Adds the signed-in account's cookies to the library's default headers.
class _SignedInHttpClient extends YoutubeHttpClient {
  final String cookie;
  _SignedInHttpClient(this.cookie);

  @override
  Map<String, String> get headers => {
        ...super.headers,
        'cookie': cookie,
        'x-goog-authuser': '0',
      };
}
