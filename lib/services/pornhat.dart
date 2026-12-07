import '../models.dart';
import 'fuzzy.dart';
import 'http.dart';

/// PornHat provider ported from the original Kotlin CloudStream extension
/// (the primary "normal videos" source on the adult home screen).
class PornHatService {
  static const base = 'https://www.pornhat.com';

  static const rows = <String, String>{
    '/': 'All videos',
    '/popular/': 'Popular',
    '/trending/': 'Trending',
    '/tags/big-tits-porn/': 'Big Tits',
    '/tags/latina-amateur/': 'Latina',
    '/sites/nubiles-porn/': 'Nubiles',
    '/sites/mom-lover/': 'Mom Lover',
  };

  static Future<List<MediaItem>> list(String path) async {
    try {
      final html = await Http.getText('$base$path', timeout: 15);
      return _parseVideos(html);
    } catch (_) {
      return [];
    }
  }

  static Future<List<MediaItem>> search(String query) async {
    for (final variant in Fuzzy.variants(query)) {
      try {
        // PornHat rejects %20-encoded spaces with 403; the query form (+)
        // is the one that works.
        final html = await Http.getText('$base/search/${Uri.encodeQueryComponent(variant)}/1/', timeout: 15);
        final items = _parseVideos(html);
        if (items.isNotEmpty) return items;
      } catch (_) {}
    }
    return [];
  }

  static List<MediaItem> _parseVideos(String html) {
    final out = <MediaItem>[];
    final seen = <String>{};
    final re = RegExp(r'href="(/video/[^"]+)"\s+title="([^"]+)"[\s\S]{0,1400}?data-original="([^"]+)"');
    for (final m in re.allMatches(html)) {
      final href = m.group(1)!;
      if (!seen.add(href)) continue;
      out.add(MediaItem(
        id: '$base$href',
        title: _decode(m.group(2)!),
        poster: m.group(3)!,
        backdrop: m.group(3)!,
        type: 'adult',
        subtitle: 'PornHat',
      ));
    }
    return out;
  }

  static Future<MediaItem?> details(MediaItem item) async {
    try {
      final html = await Http.getText(item.id, timeout: 15, headers: {'Referer': base});
      final title = _meta(html, 'og:title') ?? item.title;
      final poster = _meta(html, 'og:image') ?? item.poster;
      final plot = RegExp(r'<div class="desc[^"]*">([\s\S]*?)</div>').firstMatch(html)?.group(1)?.replaceAll(RegExp(r'<[^>]+>'), ' ').trim();
      return MediaItem(
        id: item.id,
        title: _decode(title),
        poster: poster,
        backdrop: poster,
        type: 'adult',
        subtitle: 'PornHat',
        description: plot ?? '',
      );
    } catch (_) {
      return item;
    }
  }

  static Future<List<StreamOption>> streams(String url) async {
    try {
      final html = await Http.getText(url, timeout: 15, headers: {'Referer': base});
      final sources = <({String url, String label})>[];
      final seen = <String>{};
      final re = RegExp(r'''<source\s+src=["']([^"']+)["'][^>]*?(?:title=["']([^"']*)["'])?[^>]*>''');
      for (final m in re.allMatches(html)) {
        final src = m.group(1)!;
        if (!seen.add(src)) continue;
        sources.add((url: src, label: (m.group(2) ?? '').trim()));
      }
      // Fallback: sometimes links appear differently.
      if (sources.isEmpty) {
        final re2 = RegExp(r'''file\s*:\s*["']([^"']+\.m3u8[^"']*|[^"']+\.mp4[^"']*)["']''');
        for (final m in re2.allMatches(html)) {
          final src = m.group(1)!;
          if (seen.add(src)) sources.add((url: src, label: ''));
        }
      }

      final out = <StreamOption>[];
      final outSeen = <String>{};
      for (final s in sources) {
        final resolved = await _resolve(s.url, s.label, referer: url);
        for (final opt in resolved) {
          // Signed URLs for the same rendition differ by token; dedupe by
          // quality + path so the picker doesn't show 720p three times.
          final key = '${opt.quality}|${opt.url.split('?').first}';
          if (outSeen.add(key)) out.add(opt);
        }
      }
      out.sort((a, b) => b.quality.compareTo(a.quality));
      return out;
    } catch (_) {
      return [];
    }
  }

  static Future<List<StreamOption>> _resolve(String src, String label, {required String referer}) async {
    try {
      final body = await Http.getText(src, timeout: 12, headers: {'Referer': referer});
      // Master or media HLS playlist.
      if (body.contains('#EXTM3U')) {
        final variants = _parseM3u8(body, baseUrl: src);
        if (variants.isNotEmpty) return variants;
        // It's a media playlist (playable directly) - keep but make sure URL is usable.
        final q = _qualityFrom(label.isNotEmpty ? label : src);
        return [StreamOption(url: src, label: label.isEmpty ? (q > 0 ? '${q}p' : 'Auto') : label, quality: q, headers: {'Referer': referer})];
      }
    } catch (_) {
      // Not text / not reachable as text; fall back to direct URL.
    }
    final q = _qualityFrom(label.isNotEmpty ? label : src);
    return [StreamOption(url: src, label: label.isEmpty ? (q > 0 ? '${q}p' : 'Auto') : label, quality: q, headers: {'Referer': referer})];
  }

  static List<StreamOption> _parseM3u8(String body, {required String baseUrl}) {
    final lines = body.split(RegExp(r'\r?\n')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final out = <StreamOption>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
      // next non-comment line is the variant URL
      String? urlLine;
      for (var j = i + 1; j < lines.length; j++) {
        if (lines[j].startsWith('#')) continue;
        urlLine = lines[j];
        break;
      }
      if (urlLine == null) continue;
      final res = RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(line)?.group(1);
      final bw = RegExp(r'BANDWIDTH=(\d+)').firstMatch(line)?.group(1);
      final h = int.tryParse(res ?? '') ?? 0;
      final label = h > 0 ? '${h}p' : (bw != null ? '${(int.parse(bw) / 1000).round()} kbps' : 'Auto');
      out.add(StreamOption(url: _absUrl(urlLine, baseUrl), label: label, quality: h, headers: {'Referer': 'https://www.pornhat.com/'}));
    }
    return out;
  }

  static String _absUrl(String maybe, String baseUrl) {
    if (maybe.startsWith('http://') || maybe.startsWith('https://')) return maybe;
    final base = Uri.parse(baseUrl);
    return base.resolve(maybe).toString();
  }

  static int _qualityFrom(String s) => int.tryParse(RegExp(r'(\d{3,4})p').firstMatch(s)?.group(1) ?? '') ?? 0;

  static String? _meta(String html, String property) {
    final m = RegExp('<meta[^>]+property="$property"[^>]+content="([^"]*)"').firstMatch(html) ??
        RegExp('<meta[^>]+content="([^"]*)"[^>]+property="$property"').firstMatch(html);
    return m?.group(1);
  }

  static String _decode(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&#039;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');
}
