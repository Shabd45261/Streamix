import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';
import 'youtube_auth.dart';

/// YouTube pages read with the signed-in session's cookies: subscriptions,
/// recommendations, history, liked videos and Watch Later.
class YoutubeAccount {
  static const _ua = 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  static Map<String, String> get _headers => {
        'cookie': YoutubeAuth.instance.cookie ?? '',
        'user-agent': _ua,
        'accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'accept-language': 'en-US,en;q=0.9',
      };

  static bool get available => YoutubeAuth.instance.signedIn;

  static Future<List<MediaItem>> subscriptions() => _videos('https://www.youtube.com/feed/subscriptions');
  static Future<List<MediaItem>> home() => _videos('https://www.youtube.com/');
  static Future<List<MediaItem>> history() => _videos('https://www.youtube.com/feed/history');
  static Future<List<MediaItem>> liked() => _videos('https://www.youtube.com/playlist?list=LL');
  static Future<List<MediaItem>> watchLater() => _videos('https://www.youtube.com/playlist?list=WL');

  static Future<List<MediaItem>> _videos(String url) async {
    if (!available) return [];
    try {
      final res = await http.get(Uri.parse(url), headers: _headers).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return [];
      final data = _initialData(res.body);
      if (data == null) return [];
      final out = <MediaItem>[];
      final seen = <String>{};
      _walk(data, out, seen);
      return out;
    } catch (_) {
      return [];
    }
  }

  /// Reads `ytInitialData = {...}` out of a YouTube page, brace-matched so
  /// strings containing braces don't cut it short.
  static dynamic _initialData(String html) {
    final m = RegExp(r'ytInitialData\s*=\s*').firstMatch(html);
    if (m == null) return null;
    final start = m.end;
    var depth = 0;
    var inStr = false;
    var esc = false;
    for (var i = start; i < html.length; i++) {
      final ch = html[i];
      if (inStr) {
        if (esc) {
          esc = false;
        } else if (ch == '\\') {
          esc = true;
        } else if (ch == '"') {
          inStr = false;
        }
        continue;
      }
      if (ch == '"') {
        inStr = true;
      } else if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) {
          try {
            return jsonDecode(html.substring(start, i + 1));
          } catch (_) {
            return null;
          }
        }
      }
    }
    return null;
  }

  static const _rendererKeys = [
    'videoRenderer',
    'gridVideoRenderer',
    'compactVideoRenderer',
    'playlistVideoRenderer',
    'reelItemRenderer',
    'richItemRenderer',
  ];

  static void _walk(dynamic node, List<MediaItem> out, Set<String> seen) {
    if (node is Map) {
      for (final key in _rendererKeys) {
        final v = node[key];
        if (v is Map) {
          final item = _renderer(key, v);
          if (item != null && seen.add(item.id)) out.add(item);
        }
      }
      for (final v in node.values) {
        _walk(v, out, seen);
      }
    } else if (node is List) {
      for (final v in node) {
        _walk(v, out, seen);
      }
    }
  }

  static String _text(dynamic node) {
    if (node == null) return '';
    if (node is String) return node;
    if (node is Map) {
      if (node['simpleText'] is String) return node['simpleText'] as String;
      final runs = node['runs'];
      if (runs is List) {
        return runs.map((r) => (r is Map ? r['text'] : '') ?? '').join();
      }
    }
    return '';
  }

  static MediaItem? _renderer(String key, Map v) {
    if (key == 'richItemRenderer') {
      final content = v['content'];
      if (content is Map) {
        for (final k in _rendererKeys) {
          final inner = content[k];
          if (inner is Map) return _renderer(k, inner);
        }
      }
      return null;
    }
    final id = (v['videoId'] ?? v['id'] ?? '') as String;
    if (id.isEmpty) return null;
    final title = _text(v['title'] ?? v['headline']);
    if (title.isEmpty) return null;
    var thumb = '';
    final thumbs = v['thumbnail']?['thumbnails'];
    if (thumbs is List && thumbs.isNotEmpty) {
      thumb = (thumbs.last['url'] ?? '') as String;
    }
    if (thumb.isEmpty) thumb = 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
    final byline = v['longBylineText'] ?? v['ownerText'] ?? v['shortBylineText'];
    final channel = _text(byline);
    var channelId = '';
    if (byline is Map && byline['runs'] is List && (byline['runs'] as List).isNotEmpty) {
      final endpoint = byline['runs'][0]['navigationEndpoint'];
      channelId = (endpoint?['browseEndpoint']?['browseId'] ?? '') as String;
    }
    final views = _text(v['viewCountText'] ?? v['shortViewCountText']);
    final uploaded = _text(v['publishedTimeText']);
    return MediaItem(
      id: id,
      title: title,
      poster: thumb,
      type: 'youtube',
      subtitle: channel,
      channelName: channel,
      channelId: channelId,
      views: views,
      uploaded: uploaded,
    );
  }
}
