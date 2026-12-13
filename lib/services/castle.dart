import '../models.dart';
import 'fuzzy.dart';
import 'http.dart';

/// Castle provider, ported from the Castle CloudStream extension
/// (PlavioHD bridge): meta.plavio.site for catalog/meta/search and
/// hd.plavio.site for streams.
class CastleService {
  static const meta = 'https://meta.plavio.site';
  static const hd = 'https://hd.plavio.site';

  static const rows = <String, String>{
    'movie/trending-movies': 'Trending Movies',
    'series/trending-series': 'Trending Series',
    'movie/popular-movies': 'Popular Movies',
    'series/popular-series': 'Popular Series',
    'series/airing-today-series': 'Airing Today',
    'movie/critically-acclaimed-movies': 'Critically Acclaimed',
  };

  static Future<List<MediaItem>> catalog(String path) async {
    try {
      final data = await Http.getJson('$meta/catalog/$path.json');
      final metas = (data is Map ? data['metas'] : null) as List? ?? [];
      return metas.whereType<Map>().map((m) => _meta(m)).where((m) => m.id.startsWith('tt')).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<List<MediaItem>> search(String q) async {
    final all = <String, MediaItem>{};
    for (final variant in Fuzzy.variants(q)) {
      try {
        final data = await Http.getJson('$meta/search.json?q=${Uri.encodeQueryComponent(variant)}');
        final results = (data is Map ? data['results'] : null) as List? ?? [];
        for (final m in results.whereType<Map>()) {
          final item = _meta(m);
          if (item.id.isEmpty) continue;
          all.putIfAbsent(item.id, () => item);
        }
      } catch (_) {}
      // IMDb-backed entries are the reliable ones; stop as soon as we have them.
      final imdb = all.values.where((m) => m.id.startsWith('tt')).toList();
      if (imdb.isNotEmpty) return imdb;
      if (all.length >= 12) break;
    }
    return all.values.toList();
  }

  static Map _extras(Map m) => m['app_extras'] is Map ? m['app_extras'] as Map : const {};

  static String _rating(Map m) {
    final imdb = (m['imdbRating'] ?? '').toString();
    if (imdb.isNotEmpty) return imdb;
    final ratings = _extras(m)['ratings'];
    if (ratings is Map) {
      for (final v in ratings.values) {
        if (v is Map) {
          final rating = (v['rating'] ?? '').toString();
          if (rating.isNotEmpty) return rating;
        }
      }
    }
    return '';
  }

  static List<String> _genres(Map m) {
    final raw = m['genres'] ?? m['genre'];
    if (raw is List) return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    if (raw is String && raw.isNotEmpty) return [raw];
    return const [];
  }

  static List<String> _cast(Map m) {
    final names = (_extras(m)['cast'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => (e['name'] ?? '').toString())
        .where((e) => e.isNotEmpty)
        .toList();
    if (names.isNotEmpty) return names;
    return (m['cast'] as List? ?? const []).map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }

  static List<String> _castPhotos(Map m) =>
      (_extras(m)['cast'] as List? ?? const []).whereType<Map>().map((e) => (e['photo'] ?? '').toString()).toList();

  static String _trailerId(Map m) {
    final trailers = (m['trailers'] as List? ?? const []).whereType<Map>();
    return trailers.isEmpty ? '' : (trailers.first['source'] ?? '').toString();
  }

  static MediaItem _meta(Map m) {
    return MediaItem(
      id: (m['id'] ?? m['imdbId'] ?? '').toString(),
      title: (m['name'] ?? '').toString(),
      poster: (m['poster'] ?? '').toString(),
      backdrop: (m['background'] ?? '').toString(),
      logo: (m['logo'] ?? '').toString(),
      type: ((m['type'] ?? 'movie') == 'series') ? 'series' : 'movie',
      subtitle: (m['releaseInfo'] ?? '').toString(),
      description: (m['description'] ?? '').toString(),
      rating: _rating(m),
      duration: (m['runtime'] ?? '').toString(),
      genres: _genres(m),
      cast: _cast(m),
      castPhotos: _castPhotos(m),
      trailerId: _trailerId(m),
    );
  }

  static Future<MediaItem?> details(MediaItem item) async {
    try {
      final data = await Http.getJson('$meta/meta/${item.type}/${item.id}.json');
      final metaMap = data is Map ? data['meta'] : null;
      if (metaMap is! Map) return item;
      final videos = (metaMap['videos'] as List? ?? []).whereType<Map>();
      final episodes = videos
          .where((v) => v['season'] != null && v['episode'] != null)
          .map((v) => EpisodeItem(
                id: (v['id'] ?? '${item.id}:${v['season']}:${v['episode']}').toString(),
                title: (v['title'] ?? v['name'] ?? 'Episode ${v['episode']}').toString(),
                season: _int(v['season']),
                episode: _int(v['episode']),
                thumbnail: (v['thumbnail'] ?? '').toString(),
                description: (v['overview'] ?? '').toString(),
              ))
          .toList();
      final genres = _genres(metaMap);
      final cast = _cast(metaMap);
      final castPhotos = _castPhotos(metaMap);
      final trailers = (metaMap['trailers'] as List? ?? []).whereType<Map>().toList();
      final trailerId = trailers.isNotEmpty ? (trailers.first['source'] ?? '').toString() : '';
      final rating = _rating(metaMap);
      final runtime = (metaMap['runtime'] ?? '').toString();
      return MediaItem(
        id: item.id,
        title: (metaMap['name'] ?? item.title).toString(),
        poster: (metaMap['poster'] ?? item.poster).toString(),
        backdrop: (metaMap['background'] ?? item.backdrop).toString(),
        logo: (metaMap['logo'] ?? item.logo).toString(),
        type: item.type,
        subtitle: (metaMap['releaseInfo'] ?? item.subtitle).toString(),
        description: (metaMap['description'] ?? item.description).toString(),
        rating: rating.isNotEmpty ? rating : item.rating,
        duration: runtime.isNotEmpty ? runtime : item.duration,
        genres: genres.isNotEmpty ? genres : item.genres,
        cast: cast.isNotEmpty ? cast : item.cast,
        castPhotos: castPhotos.isNotEmpty ? castPhotos : item.castPhotos,
        trailerId: trailerId.isNotEmpty ? trailerId : item.trailerId,
        episodes: episodes,
      );
    } catch (_) {
      return item;
    }
  }

  /// Subtitles from the PlavioSubs addon (best effort).
  static Future<List<SubtitleOption>> subtitles(MediaItem item, {EpisodeItem? episode}) async {
    try {
      final id = item.type == 'series' && episode != null
          ? '${item.id}:${episode.season}:${episode.episode}'
          : item.id;
      final data = await Http.getJson('https://subs.plavio.site/subtitles/${item.type}/$id.json');
      final list = (data is Map ? data['subtitles'] : null) as List? ?? [];
      return list
          .whereType<Map>()
          .where((e) => (e['url'] ?? '').toString().isNotEmpty && (e['lang'] ?? '').toString().isNotEmpty)
          .map((e) => SubtitleOption(url: e['url'].toString(), lang: e['lang'].toString()))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static int _int(dynamic v) {
    if (v is int) return v;
    return int.tryParse(v?.toString() ?? '') ?? 1;
  }

  /// Fetch playable stream rows for a movie or an episode.
  static Future<List<StreamOption>> streams(MediaItem item, {EpisodeItem? episode}) async {
    final path = item.type == 'series' && episode != null
        ? '$hd/stream/series/${item.id}:${episode.season}:${episode.episode}.json'
        : '$hd/stream/movie/${item.id}.json';
    try {
      final data = await Http.getJson(path, timeout: 30);
      final rows = (data is Map ? data['streams'] : null) as List? ?? [];
      final out = <StreamOption>[];
      final seen = <String>{};
      for (final r in rows.whereType<Map>()) {
        final url = (r['url'] ?? '').toString();
        if (!url.startsWith('http') || !seen.add(url)) continue;
        final name = (r['name'] ?? 'Stream').toString();
        final title = (r['title'] ?? '').toString();
        final hints = r['behaviorHints'];
        Map<String, String> headers = {};
        if (hints is Map && hints['proxyHeaders'] is Map) {
          final req = (hints['proxyHeaders'] as Map)['request'];
          if (req is Map) headers = req.map((k, v) => MapEntry(k.toString(), v.toString()));
        }
        final text = '$name ${title}';
        int q = 0;
        final m = RegExp(r'(2160|1440|1080|720|480|360|240|144)\s*p', caseSensitive: false).firstMatch(text);
        if (m != null) q = int.tryParse(m.group(1) ?? '') ?? 0;
        out.add(StreamOption(
          url: url,
          label: title.isNotEmpty ? '${name.split('  ').first} • ${title.split('•').first.trim()}' : name,
          quality: q,
          headers: headers,
        ));
      }
      // Prefer formats the native player handles reliably (HLS, then MP4)
      // before DASH/unknown containers, then sort by quality.
      int rank(StreamOption s) {
        final u = s.url.toLowerCase();
        if (u.contains('.m3u8') || u.contains('m3u8')) return 0;
        if (u.contains('.mp4')) return 1;
        if (u.contains('.mpd') || u.contains('manifest.mpd')) return 3;
        return 2;
      }

      out.sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : b.quality.compareTo(a.quality);
      });
      return out;
    } catch (_) {
      return [];
    }
  }
}
