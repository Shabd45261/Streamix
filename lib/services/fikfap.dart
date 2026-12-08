import 'dart:math';
import '../models.dart';
import 'fuzzy.dart';
import 'http.dart';

/// FikFap adult shorts feed (anonymous auth), ported from the Kotlin scraper.
class FikfapService {
  static const api = 'https://api.fikfap.com';
  static const web = 'https://fikfap.com';
  static final _rand = Random();
  static final _anon = '${_hex(8)}-${_hex(4)}-4${_hex(3)}-8${_hex(3)}-${_hex(12)}';

  static String _hex(int n) => List.generate(n, (_) => '0123456789abcdef'[_rand.nextInt(16)]).join();

  static List<ShortItem>? _cachedFeed;
  static DateTime? _cachedAt;

  static Map<String, String> get _headers => {
        'Accept': 'application/json, text/plain, */*',
        'Origin': web,
        'Referer': '$web/',
        'Authorization-Anonymous': _anon,
      };

  static Future<List<ShortItem>> feed({int amount = 24, String? afterId}) async {
    if (afterId == null && _cachedFeed != null && _cachedAt != null && DateTime.now().difference(_cachedAt!).inMinutes < 20) {
      return _cachedFeed!;
    }
    try {
      final url = '$api/posts?amount=$amount${afterId != null ? '&afterId=$afterId' : '&_=${DateTime.now().millisecondsSinceEpoch}'}';
      final data = await Http.getJson(url, headers: _headers);
      final items = _mapPosts(_list(data));
      if (afterId == null && items.isNotEmpty) {
        _cachedFeed = items;
        _cachedAt = DateTime.now();
      }
      return items;
    } catch (_) {
      return _cachedFeed ?? [];
    }
  }

  static Future<List<ShortItem>> search(String query) async {
    for (final variant in Fuzzy.variants(query)) {
      final q = Uri.encodeQueryComponent(variant);
      for (final url in ['$api/posts?amount=24&query=$q', '$api/search?query=$q']) {
        try {
          final data = await Http.getJson(url, headers: _headers);
          final items = _mapPosts(_list(data));
          if (items.isNotEmpty) return items;
        } catch (_) {}
      }
    }
    return [];
  }

  static List<ShortItem> _mapPosts(List<dynamic> posts) {
    final out = <ShortItem>[];
    for (final p in posts.whereType<Map>()) {
      final item = _mapPost(p);
      if (item != null) out.add(item);
    }
    return out;
  }

  static ShortItem? _mapPost(Map p) {
    if (p['isAdvertisement'] == true || p['isAd'] == true) return null;
    final id = (p['postId'] ?? p['id'] ?? p['videoId'] ?? '').toString();
    final stream = _pick(p, ['videoStreamUrl', 'streamUrl', 'videoUrl', 'url']);
    if (id.isEmpty || !stream.startsWith('http')) return null;
    final author = (p['author'] ?? p['user'] ?? p['creator']);
    final authorMap = author is Map ? author : const {};
    var authorName = _pick(authorMap, ['username', 'name', 'displayName']);
    if (authorName.isEmpty) authorName = 'FikFap';
    final avatar = _normalize(_pick(authorMap, ['thumbnailUrl', 'thumbnailLargeUrl', 'avatar', 'avatarUrl', 'profilePicture', 'profilePictureUrl', 'picture', 'photo', 'image']));
    final thumb = _normalize(_pick(p, ['thumbnailStreamUrl', 'thumbnailUrl', 'thumbUrl', 'posterUrl', 'coverUrl', 'thumbnail']));
    final rawTitle = _pick(p, ['label', 'title', 'description', 'caption']);
    final title = _clean(rawTitle);
    final views = _count(p['viewsCount'] ?? p['views'] ?? p['viewCount']);
    return ShortItem(
      id: id,
      title: title.isEmpty ? '@$authorName' : title,
      thumbnail: thumb,
      streamUrl: stream,
      channelName: '@$authorName',
      channelAvatar: avatar,
      channelUrl: '$web/user/$authorName',
      channelId: authorName,
      views: views,
      source: 'adult',
    );
  }

  static List<dynamic> _list(dynamic data) {
    if (data is List) return data;
    if (data is Map) {
      for (final k in ['posts', 'data', 'items']) {
        final v = data[k];
        if (v is List) return v;
        if (v is Map) {
          for (final k2 in ['posts', 'items', 'data']) {
            final vv = v[k2];
            if (vv is List) return vv;
          }
        }
      }
    }
    return [];
  }

  static String _pick(Map m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v is String && v.trim().isNotEmpty && v.trim() != 'null') return v.trim();
      if (v is Map) {
        for (final kk in ['url', 'streamUrl', 'videoStreamUrl', 'thumbnailUrl']) {
          final vv = v[kk];
          if (vv is String && vv.trim().isNotEmpty && vv.trim() != 'null') return vv.trim();
        }
      }
    }
    return '';
  }

  static String _normalize(String u) {
    final s = u.trim();
    if (s.isEmpty || s == 'null') return '';
    if (s.startsWith('http://') || s.startsWith('https://')) return s;
    if (s.startsWith('//')) return 'https:$s';
    if (s.startsWith('/')) return '$web$s';
    return s;
  }

  static String _clean(String raw) {
    var t = raw
        .replaceAll(RegExp(r'https?://\S+'), ' ')
        .replaceAll(RegExp(r'[#@]\w+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (t.length > 90) t = '${t.substring(0, 87).trim()}...';
    return t;
  }

  static String _count(dynamic v) {
    final n = v is int ? v : int.tryParse(v?.toString() ?? '') ?? 0;
    if (n <= 0) return '';
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return '$n';
  }
}
