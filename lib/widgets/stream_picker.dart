import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../models.dart';
import '../services/http.dart' as svc;
import '../theme.dart';

/// Stream picker with live reachability dots:
/// green = source responds, red = source is down.
class StreamPickerSheet extends StatefulWidget {
  final String title;
  final Future<List<StreamOption>> Function()? loader;
  final List<StreamOption>? direct;
  final void Function(StreamOption option, List<StreamOption> all) onPick;
  final bool allowSkip;

  /// Extra context shown when the loader returns an empty list (for example
  /// "Provider X returned no playable sources.").
  final String? Function()? emptyReason;
  const StreamPickerSheet({super.key, required this.title, this.loader, this.direct, required this.onPick, this.allowSkip = false, this.emptyReason});

  @override
  State<StreamPickerSheet> createState() => _StreamPickerSheetState();
}

class _StreamPickerSheetState extends State<StreamPickerSheet> {
  List<StreamOption> streams = [];
  final Map<String, bool?> status = {};
  bool loading = true;
  bool failed = false;
  String? _error;
  bool _picked = false;
  bool _picking = false;

  static String _describe(Object e) {
    var raw = e.toString().replaceFirst(RegExp(r'^(Bad state|Exception|StateError):\s*'), '').trim();
    if (raw.isEmpty) raw = 'Unknown error';
    return raw.length > 200 ? '${raw.substring(0, 200)}…' : raw;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_picking) return;
    _picking = true;
    try {
      final list = widget.direct ??
          await (widget.loader?.call() ?? Future.value(const <StreamOption>[]))
              .timeout(const Duration(seconds: 75));
      if (!mounted) return;
      setState(() {
        streams = list;
        loading = false;
        failed = false;
        _error = null;
      });
      for (final s in list) {
        _probe(s);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        failed = true;
        _error = _describe(e);
      });
    } finally {
      _picking = false;
    }
  }

  Future<void> _probe(StreamOption s) async {
    if (!mounted) return;
    setState(() => status[s.url] = null);
    bool ok = false;
    final client = http.Client();
    try {
      // HEAD lies often enough that we always read the first bytes.
      final req = http.Request('GET', Uri.parse(s.url))
        ..headers.addAll({
          'User-Agent': svc.kUserAgent,
          'Range': 'bytes=0-2047',
          'Accept': '*/*',
          ...s.headers,
        });
      final resp = await client.send(req).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200 || resp.statusCode == 206) {
        final bytes = <int>[];
        await for (final chunk in resp.stream.timeout(const Duration(seconds: 5), onTimeout: (sink) => sink.close())) {
          bytes.addAll(chunk);
          if (bytes.length > 900) break;
        }
        final head = String.fromCharCodes(bytes.take(700)).trimLeft();
        final contentType = (resp.headers['content-type'] ?? '').toLowerCase();
        final lower = head.toLowerCase();
        final looksHtml = lower.startsWith('<!doctype') || lower.startsWith('<html') || contentType.contains('text/html');
        final looksHls = head.contains('#EXTM3U');
        final looksDash = head.contains('<MPD') || contentType.contains('dash');
        final looksMedia = contentType.startsWith('video/') ||
            contentType.contains('mpegurl') ||
            contentType.contains('octet-stream') ||
            contentType.contains('mp2t') ||
            contentType.contains('mp4');
        ok = !looksHtml && (looksHls || looksDash || looksMedia || head.isEmpty);
      }
    } catch (_) {
      ok = false;
    } finally {
      client.close();
    }
    if (mounted) setState(() => status[s.url] = ok);
  }

  @override
  Widget build(BuildContext context) {
    final sorted = [...streams];
    sorted.sort((a, b) {
      final sa = status[a.url];
      final sb = status[b.url];
      final ra = sa == true ? 0 : sa == false ? 2 : 1;
      final rb = sb == true ? 0 : sb == false ? 2 : 1;
      if (ra != rb) return ra.compareTo(rb);
      return b.quality.compareTo(a.quality);
    });
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .7),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('Green = source is responding, red = source is down.', style: TextStyle(color: AppColors.muted, fontSize: 11.5)),
            const SizedBox(height: 10),
            if (loading)
              const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
            else if (streams.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                    failed
                        ? 'Could not load streams${_error != null ? ': $_error' : '. Check your connection and try again.'}'
                        : (widget.emptyReason?.call() ?? 'No streams found for this title right now.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.muted),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(onPressed: () {
                    setState(() {
                      loading = true;
                      failed = false;
                      _error = null;
                    });
                    _load();
                  }, icon: const Icon(Icons.refresh, size: 16), label: const Text('Retry')),
                ]),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: sorted.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final s = sorted[i];
                    final st = status[s.url];
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppColors.surface2,
                        child: Text(s.quality > 0 ? '${s.quality}' : 'HD', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                      ),
                      title: Text(s.label.isEmpty ? s.url.split('/').last : s.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(s.url.split('/').length > 3 ? s.url.split('/')[2] : s.url, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        _dot(st),
                        const SizedBox(width: 6),
                        const Icon(Icons.play_arrow_rounded),
                      ]),
                      onTap: _picked
                          ? null
                          : () {
                              // Lock after the first tap so a double tap can
                              // never open two players.
                              _picked = true;
                              widget.onPick(s, streams);
                            },
                    );
                  },
                ),
              ),
            if (widget.allowSkip) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _dot(bool? ok) {
    final color = ok == null ? Colors.amber : ok ? AppColors.green : AppColors.accent;
    return Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
