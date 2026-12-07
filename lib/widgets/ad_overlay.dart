import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';
import 'package:xml/xml.dart';
import '../theme.dart';

const _vastUrl = 'https://s.magsrv.com/v1/vast.php?idz=6091728';

class AdOverlay extends StatefulWidget {
  final String reason;
  final VoidCallback onClose;
  const AdOverlay({super.key, required this.reason, required this.onClose});

  @override
  State<AdOverlay> createState() => _AdOverlayState();
}

class _AdOverlayState extends State<AdOverlay> {
  int _seconds = 15;
  Timer? _timer;
  Timer? _loadWatchdog;
  VideoPlayerController? _vc;
  bool _failed = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    // Never leave the overlay stuck on "Loading ad..." if the ad network or
    // the media server stops responding.
    _loadWatchdog = Timer(const Duration(seconds: 12), _fallback);
    _loadAd();
  }

  void _fallback() {
    if (!mounted || !_loading) return;
    _failed = true;
    _loading = false;
    _seconds = 4;
    _startTimer();
    setState(() {});
  }

  void _startTimer() {
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _seconds--);
      if (_seconds <= 0) {
        t.cancel();
        // A failed ad should not block the user once the short fallback ends.
        if (_failed && mounted) widget.onClose();
      }
    });
  }

  static const _ua = 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';
  static const _vastHeaders = {'User-Agent': _ua, 'Accept': 'application/xml,text/xml,*/*'};

  Future<void> _loadAd() async {
    try {
      final media = await _resolveVast('$_vastUrl&cb=${DateTime.now().millisecondsSinceEpoch}', 0);
      if (media.isEmpty) throw Exception('no media');
      final vc = VideoPlayerController.networkUrl(Uri.parse(media), httpHeaders: const {'User-Agent': _ua});
      await vc.initialize().timeout(const Duration(seconds: 15));
      await vc.play();
      _loadWatchdog?.cancel();
      _vc = vc;
      _loading = false;
      _seconds = 15;
      _startTimer();
      if (mounted) setState(() {});
    } catch (_) {
      _loadWatchdog?.cancel();
      _failed = true;
      _loading = false;
      // Never trap the user when the ad network has no fill.
      _seconds = 4;
      _startTimer();
      if (mounted) setState(() {});
    }
  }

  /// Reads a VAST response, follows one or two wrappers, and returns the
  /// first playable media URL.
  Future<String> _resolveVast(String url, int depth) async {
    if (depth > 2) return '';
    final res = await http.get(Uri.parse(url), headers: _vastHeaders).timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) return '';
    final body = res.body;
    var wrapper = '';
    final candidates = <String>[];
    try {
      final doc = XmlDocument.parse(body);
      for (final n in doc.findAllElements('VASTAdTagURI')) {
        final v = n.innerText.trim();
        if (v.startsWith('http')) {
          wrapper = v;
          break;
        }
      }
      for (final n in doc.findAllElements('MediaFile')) {
        final v = n.innerText.trim();
        if (!v.startsWith('http')) continue;
        final type = (n.getAttribute('type') ?? '').toLowerCase();
        if (type.contains('mp4') || v.contains('.mp4')) return v;
        candidates.add(v);
      }
    } catch (_) {
      for (final m in RegExp(r'https?://[^\s<"]+').allMatches(body)) {
        final v = m.group(0)!;
        if (v.contains('.mp4') || v.contains('.m3u8')) candidates.add(v);
      }
    }
    if (candidates.isNotEmpty) return candidates.first;
    if (wrapper.isNotEmpty) return _resolveVast(wrapper, depth + 1);
    return '';
  }

  @override
  void dispose() {
    _timer?.cancel();
    _loadWatchdog?.cancel();
    _vc?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canClose = _seconds <= 0;
    return Material(
      color: Colors.black.withValues(alpha: .94),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Sponsored', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  Text(
                    widget.reason == 'launch'
                        ? 'Welcome to Streamix'
                        : widget.reason == 'profile_change'
                            ? 'Loading profile'
                            : 'Ad break',
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ]),
              ),
              FilledButton(
                onPressed: canClose && !_loading ? widget.onClose : null,
                child: Text(_loading ? 'Loading ad...' : canClose ? 'Continue' : 'Wait ${_seconds}s'),
              ),
            ]),
            const SizedBox(height: 16),
            Expanded(
              child: Center(
                child: _vc != null && _vc!.value.isInitialized
                    ? AspectRatio(
                        aspectRatio: _vc!.value.aspectRatio == 0 ? 16 / 9 : _vc!.value.aspectRatio,
                        child: VideoPlayer(_vc!),
                      )
                    : _loading
                        ? const CircularProgressIndicator()
                        : Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.campaign_outlined, size: 44, color: AppColors.muted),
                              const SizedBox(height: 8),
                              Text(
                                _failed ? 'Ad could not be loaded right now.\nYou can continue in a moment.' : 'Loading ad...',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: AppColors.muted),
                              ),
                            ]),
                          ),
              ),
            ),
            const SizedBox(height: 8),
            const Text('Support Streamix by watching this short ad.', style: TextStyle(color: AppColors.muted, fontSize: 12)),
          ]),
        ),
      ),
    );
  }
}
