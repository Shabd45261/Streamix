import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Checks the matching GitHub repository for a newer release and offers the
/// right download for this platform.
class UpdateService {
  static const currentVersion = '1.0.0';
  static const androidRepo = 'Shabd45261/Streamix';
  static const pcRepo = 'Shabd45261/Streamix-PC';

  static bool _prompted = false;

  static String get repo => Platform.isWindows ? pcRepo : androidRepo;

  static Future<UpdateInfo?> check() async {
    try {
      final res = await http
          .get(
            Uri.parse('https://api.github.com/repos/$repo/releases/latest'),
            headers: const {'Accept': 'application/vnd.github+json', 'User-Agent': 'Streamix'},
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final data = json.decode(res.body);
      if (data is! Map) return null;
      final tag = (data['tag_name'] ?? '').toString();
      final version = _normalize(tag);
      if (version.isEmpty || _compare(version, currentVersion) <= 0) return null;

      var url = (data['html_url'] ?? 'https://github.com/$repo/releases').toString();
      final assets = (data['assets'] as List? ?? []).whereType<Map>();
      for (final a in assets) {
        final name = (a['name'] ?? '').toString().toLowerCase();
        final download = (a['browser_download_url'] ?? '').toString();
        if (download.isEmpty) continue;
        final matches = Platform.isWindows
            ? (name.endsWith('.exe') || name.endsWith('.msix') || name.endsWith('.zip'))
            : name.endsWith('.apk');
        if (matches) {
          url = download;
          break;
        }
      }
      return UpdateInfo(
        version: version,
        tag: tag,
        url: url,
        notes: (data['body'] ?? '').toString().trim(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Shows the update dialog at most once per app session.
  static Future<void> checkAndPrompt(BuildContext context) async {
    if (_prompted) return;
    _prompted = true;
    final info = await check();
    if (info == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(children: [
          Icon(Icons.system_update_rounded),
          SizedBox(width: 8),
          Text('Update available'),
        ]),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Streamix ${info.version} is available. You have $currentVersion.'),
            if (info.notes.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(info.notes, maxLines: 6, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Later')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              launchUrl(Uri.parse(info.url), mode: LaunchMode.externalApplication);
            },
            child: const Text('Download'),
          ),
        ],
      ),
    );
  }

  static String _normalize(String tag) {
    final m = RegExp(r'(\d+)\.(\d+)\.(\d+)').firstMatch(tag);
    if (m == null) return '';
    return '${m.group(1)}.${m.group(2)}.${m.group(3)}';
  }

  static int _compare(String a, String b) {
    final pa = a.split('.').map(int.tryParse).map((e) => e ?? 0).toList();
    final pb = b.split('.').map(int.tryParse).map((e) => e ?? 0).toList();
    for (var i = 0; i < 3; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }
}

class UpdateInfo {
  final String version;
  final String tag;
  final String url;
  final String notes;
  const UpdateInfo({required this.version, required this.tag, required this.url, required this.notes});
}
