import 'dart:math';
import '../models.dart';
import 'fuzzy.dart';
import 'http.dart';

/// RedGifs adult source used as a fallback when FikFap is unreachable.
class RedgifsService {
  static String? _token;
  static final _rand = Random();

  static const _queries = ['trending', 'popular', 'hot'];

  static Future<String?> _auth() async {
    if (_token != null) return _token;
    try {
      final data = await Http.getJson('https://api.redgifs.com/v2/auth/temporary', headers: {'User-Agent': 'Mozilla/5.0'});
      _token = data is Map ? data['token']?.toString() : null;
      return _token;
    } catch (_) {
      return null;
    }
  }

  static Future<List<ShortItem>> feed({int page = 1}) async {
    final token = await _auth();
    if (token == null) return [];
    final q = _queries[_rand.nextInt(_queries.length)];
    return search(q, page: page);
  }

  static Future<List<ShortItem>> search(String query, {int page = 1, int count = 30}) async {
    final token = await _auth();
    if (token == null) return [];
    for (final variant in Fuzzy.variants(query)) {
      try {
        final data = await Http.getJson(
          'https://api.redgifs.com/v2/gifs/search?search_text=${Uri.encodeQueryComponent(variant)}&page=$page&count=$count',
          headers: {'Authorization': 'Bearer $token', 'User-Agent': 'Mozilla/5.0'},
        );
        final gifs = data is Map ? data['gifs'] as List? ?? [] : [];
        final out = <ShortItem>[];
        for (final g in gifs.whereType<Map>()) {
          final urls = g['urls'] is Map ? g['urls'] as Map : const {};
          var stream = (urls['hd'] ?? urls['sd'] ?? '').toString();
          if (stream.isEmpty) stream = (g['hlsUrl'] ?? '').toString();
          if (stream.isEmpty) continue;
          final user = (g['userName'] ?? 'RedGifs').toString();
          out.add(ShortItem(
            id: (g['id'] ?? '').toString(),
            title: (g['description'] ?? '').toString().trim().isEmpty ? '@$user' : (g['description'] ?? '').toString(),
            thumbnail: (urls['poster'] ?? urls['thumbnail'] ?? '').toString(),
            streamUrl: stream,
            channelName: '@$user',
            channelUrl: (g['userProfileUrl'] ?? 'https://www.redgifs.com/users/$user').toString(),
            channelId: user,
            views: _count(g['views']),
            likes: _count(g['likes']),
            source: 'adult',
          ));
        }
        if (out.isNotEmpty) return out;
      } catch (_) {}
    }
    return [];
  }

  static String _count(dynamic v) {
    final n = v is int ? v : int.tryParse(v?.toString() ?? '') ?? 0;
    if (n <= 0) return '';
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return '$n';
  }
}
