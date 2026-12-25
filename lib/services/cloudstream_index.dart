import 'package:http/http.dart' as http;

import '../app_version.dart';
import 'extension_manager.dart';

/// One repository listed on the CloudStream wiki.
class IndexedRepo {
  final String name;
  final String url;
  final String shortcode;
  final bool nsfw;

  const IndexedRepo({required this.name, required this.url, this.shortcode = '', this.nsfw = false});

  String get host => Uri.tryParse(url)?.host ?? url;
}

/// The CloudStream wiki's repository index.
///
/// The wiki is the canonical list of maintained repositories, so reading it
/// means a repository (and every extension it ships) appears in the app as
/// soon as the community documents it - including the ones only listed on the
/// 18+ page. It is also what makes the "Mega" repository unnecessary: Mega is
/// a plugin that adds every repository at runtime, and here they are all
/// listed individually and can be added in one tap.
class CloudstreamIndex {
  static const listPage = 'https://cloudstream.miraheze.org/wiki/List_of_extensions?action=raw';
  static const nsfwPage = 'https://cloudstream.miraheze.org/wiki/18%2B?action=raw';

  static const _ua = '$kAppUserAgent (CloudStream repository index)';

  static Future<List<IndexedRepo>> load() async {
    final pages = await Future.wait([_fetch(listPage), _fetch(nsfwPage)]);
    final seen = <String>{};
    final out = <IndexedRepo>[];
    for (final entry in [
      ...parseWikitext(pages[0] ?? '', nsfw: false),
      ...parseWikitext(pages[1] ?? '', nsfw: true),
    ]) {
      if (entry.url.isEmpty || !seen.add(entry.url)) continue;
      out.add(entry);
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  static Future<String?> _fetch(String url) async {
    try {
      final res = await http
          .get(Uri.parse(url), headers: const {'User-Agent': _ua})
          .timeout(const Duration(seconds: 20));
      return res.statusCode == 200 ? res.body : null;
    } catch (_) {
      return null;
    }
  }

  /// One repository per heading block: the first `cloudstreamrepo://` link,
  /// or the block's shortcode resolved through [ExtensionManager.shortcodes].
  /// Pure, so it is unit-tested against real wiki snippets.
  static List<IndexedRepo> parseWikitext(String text, {bool nsfw = false}) {
    final heading = RegExp(r'^(={2,})\s*(.+?)\s*\1\s*$');
    final blocks = <(String, String)>[];
    String? name;
    final body = <String>[];
    for (final line in text.split('\n')) {
      final match = heading.firstMatch(line.trim());
      if (match != null) {
        if (name != null) blocks.add((name, body.join('\n')));
        name = _clean(match.group(2)!);
        body.clear();
      } else if (name != null) {
        body.add(line);
      }
    }
    if (name != null) blocks.add((name, body.join('\n')));

    final out = <IndexedRepo>[];
    for (final (blockName, blockBody) in blocks) {
      if (blockName.isEmpty) continue;
      var url = '';
      final link = RegExp(r'cloudstreamrepo://(\S+)').firstMatch(blockBody);
      if (link != null) {
        url = 'https://${link.group(1)!}';
      }
      var shortcode = _shortcode(blockBody);
      if (url.isEmpty && shortcode.isNotEmpty) {
        url = ExtensionManager.shortcodes[shortcode] ?? '';
      }
      if (shortcode.isEmpty) {
        for (final entry in ExtensionManager.shortcodes.entries) {
          if (entry.value == url) {
            shortcode = entry.key;
            break;
          }
        }
      }
      if (url.isEmpty) continue;
      out.add(IndexedRepo(name: blockName, url: url, shortcode: shortcode, nsfw: nsfw));
    }
    return out;
  }

  static String _shortcode(String body) {
    final known = ExtensionManager.shortcodes;
    for (final line in body.split('\n')) {
      final trimmed = line.trim();
      for (final pattern in [
        RegExp(r'^\*\s*([A-Za-z0-9_.-]+)\s*$'),
        RegExp(r'^\|\s*(?:rowspan="\d+"\s*\|)?\s*([A-Za-z0-9_.-]+)\s*$'),
      ]) {
        final match = pattern.firstMatch(trimmed);
        if (match == null) continue;
        final candidate = match.group(1)!.toLowerCase();
        if (known.containsKey(candidate)) return candidate;
      }
    }
    return '';
  }

  static String _clean(String value) => value
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll(RegExp(r"'{2,}"), '')
      .replaceAll('[', '')
      .replaceAll(']', '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
