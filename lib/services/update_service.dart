import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../app_version.dart';
import 'app_http.dart';

/// Outcome of a single update check.
enum UpdateStatus { available, upToDate, failed }

class UpdateCheck {
  final UpdateStatus status;
  final UpdateInfo? info;
  const UpdateCheck._(this.status, this.info);
  const UpdateCheck.available(UpdateInfo info) : this._(UpdateStatus.available, info);
  const UpdateCheck.upToDate() : this._(UpdateStatus.upToDate, null);
  const UpdateCheck.failed() : this._(UpdateStatus.failed, null);
}

/// Checks the matching GitHub repository for a newer release and offers the
/// right download for this platform.
class UpdateService {
  static const currentVersion = kAppVersion;
  static const androidRepo = 'Shabd45261/Streamix';
  static const pcRepo = 'Shabd45261/Streamix-PC';

  static bool _prompted = false;
  static bool _checking = false;

  static String get repo => Platform.isWindows ? pcRepo : androidRepo;

  /// Looks up the latest release. Returns null when the app is up to date,
  /// when the platform is not published, or when the request failed.
  static Future<UpdateInfo?> check() async {
    final result = await checkStatus();
    return result.info;
  }

  /// Like [check] but distinguishes "up to date" from "could not check", so
  /// the manual button can tell the user what happened.
  static Future<UpdateCheck> checkStatus({bool? windows, http.Client? client}) async {
    final isWindows = windows ?? Platform.isWindows;
    final repository = isWindows ? pcRepo : androidRepo;
    final c = client ?? http.Client();
    final httpClient = AppHttp(client: c);
    try {
      final res = await httpClient.get(
        Uri.parse('https://api.github.com/repos/$repository/releases/latest'),
        headers: const {'Accept': 'application/vnd.github+json'},
        timeout: const Duration(seconds: 10),
        retries: 1,
      );
      if (res.statusCode != 200) return const UpdateCheck.failed();
      final data = json.decode(res.body);
      if (data is! Map) return const UpdateCheck.failed();
      final tag = (data['tag_name'] ?? '').toString();
      final version = normalizeVersion(tag);
      if (version.isEmpty) return const UpdateCheck.failed();
      if (compareVersions(version, currentVersion) <= 0) return const UpdateCheck.upToDate();

      final assets = (data['assets'] as List? ?? const []).whereType<Map>().toList(growable: false);
      final page = (data['html_url'] ?? 'https://github.com/$repository/releases').toString();
      final url = pickAssetUrl(assets, isWindows: isWindows) ?? page;
      final checksum = pickChecksumUrl(assets, isWindows: isWindows);
      return UpdateCheck.available(UpdateInfo(
        version: version,
        tag: tag,
        url: url,
        notes: (data['body'] ?? '').toString().trim(),
        checksumUrl: checksum,
      ));
    } catch (_) {
      return const UpdateCheck.failed();
    } finally {
      // AppHttp doesn't own external clients; close only when we created it.
      if (client == null) c.close();
    }
  }

  /// Picks the best checksum/metadata asset for the selected platform.
  static String? pickChecksumUrl(List<Map> assets, {required bool isWindows}) {
    for (final a in assets) {
      final name = (a['name'] ?? '').toString().toLowerCase().trim();
      final download = (a['browser_download_url'] ?? '').toString();
      if (download.isEmpty) continue;
      if (name.endsWith('.sha256') || name.endsWith('.sha256.txt') || name == 'checksums.txt') {
        if (isWindows && (name.contains('windows') || name.contains('setup') || name == 'checksums.txt')) return download;
        if (!isWindows && (name.contains('apk') || name.contains('android') || name == 'checksums.txt')) return download;
      }
    }
    return null;
  }

  /// Picks the best download among release assets.
  ///
  /// Windows: `StreamixSetup.exe` first, then any `.exe`, `.msix`, `.zip`.
  /// Android: `Streamix-flutter-latest.apk` first, then a phone `.apk`, and
  /// only then the TV alias. Checksums, blockmaps and metadata are ignored.
  static String? pickAssetUrl(List<Map> assets, {required bool isWindows}) {
    String? best;
    var bestRank = 99;
    for (final a in assets) {
      final name = (a['name'] ?? '').toString().toLowerCase().trim();
      final download = (a['browser_download_url'] ?? '').toString();
      if (name.isEmpty || download.isEmpty) continue;
      int rank;
      if (isWindows) {
        if (name == 'streamixsetup.exe') {
          rank = 0;
        } else if (name.endsWith('.exe')) {
          rank = 1;
        } else if (name.endsWith('.msix')) {
          rank = 2;
        } else if (name.endsWith('.zip')) {
          rank = 3;
        } else {
          continue;
        }
      } else {
        if (name.endsWith('.apk')) {
          if (name == 'streamix-flutter-latest.apk') {
            rank = 0;
          } else if (name.contains('androidtv') || name.contains('android-tv')) {
            rank = 2;
          } else {
            rank = 1;
          }
        } else {
          continue;
        }
      }
      if (rank < bestRank) {
        bestRank = rank;
        best = download;
      }
    }
    return best;
  }

  /// Shows the update dialog at most once per app session. A failed check
  /// (offline, rate limited) is not remembered, so the next start retries.
  static Future<void> checkAndPrompt(BuildContext context) async {
    if (_prompted || _checking) return;
    _checking = true;
    final result = await checkStatus();
    _checking = false;
    if (result.status != UpdateStatus.available) return;
    _prompted = true;
    if (!context.mounted) return;
    await _showDialog(context, result.info!);
  }

  /// User-triggered check from Settings: always reports an outcome.
  static Future<UpdateCheck> checkManually(BuildContext context) async {
    final result = await checkStatus();
    if (!context.mounted) return result;
    switch (result.status) {
      case UpdateStatus.available:
        _prompted = true;
        await _showDialog(context, result.info!);
      case UpdateStatus.upToDate:
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('Streamix is up to date.'), duration: Duration(seconds: 2)));
      case UpdateStatus.failed:
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('Could not check for updates. Try again later.'), duration: Duration(seconds: 3)));
    }
    return result;
  }

  static Future<void> _showDialog(BuildContext context, UpdateInfo info) {
    return showDialog<void>(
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
          if (info.checksumUrl != null)
            TextButton(
              onPressed: () => launchUrl(Uri.parse(info.checksumUrl!), mode: LaunchMode.externalApplication),
              child: const Text('Checksum'),
            ),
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

  /// Extracts `major.minor.patch` from a release tag such as `v1.1.2-pc`.
  static String normalizeVersion(String tag) {
    final m = RegExp(r'(\d+)\.(\d+)\.(\d+)').firstMatch(tag);
    if (m == null) return '';
    return '${m.group(1)}.${m.group(2)}.${m.group(3)}';
  }

  static int compareVersions(String a, String b) {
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
  final String? checksumUrl;
  const UpdateInfo({required this.version, required this.tag, required this.url, required this.notes, this.checksumUrl});
}
