import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:xml/xml.dart';
import '../theme.dart';

const _vastUrl = 'https://s.magsrv.com/v1/vast.php?idz=6091728';

class _AdCreative {
  final String mediaUrl;
  final String clickUrl;
  const _AdCreative(this.mediaUrl, this.clickUrl);
}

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
  String _clickUrl = '';
  bool _redirected = false;

  @override
  void initState() {
    super.initState();
    _loadWatchdog = Timer(const Duration(seconds: 12), _fallback);
    _loadAd();
  }

  void _fallback() {
    if (!mounted || !_loading) return;
    _failed = true;
    _loading = false;
    _seconds = 2;
    _startTimer();
    setState(() {});
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _seconds--);
      if (_seconds <= 0) {
        t.cancel();
        _finish();
      }
    });
  }

  Future<void> _openClick() async {
    final url = _clickUrl.trim();
    if (url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Future<void> _finish() async {
    if (_redirected) return;
    _redirected = true;
    if (_clickUrl.isNotEmpty) {
      await _openClick();
    }
    if (mounted) widget.onClose();
  }

  Future<void> _onAdTapped() async {
    if (_clickUrl.isEmpty) return;
    await _openClick();
  }

  static const _ua = 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';
  static const _vastHeaders = {'User-Agent': _ua, 'Accept': 'application/xml,text/xml,*/*'};

  static String? _cachedMedia;
  static String? _cachedClick;
  static DateTime? _cachedAt;
  static bool _cacheLoaded = false;

  static Future<void> _ensureCacheLoaded() async {
    if (_cacheLoaded) return;
    _cacheLoaded = true;
    try {
      final sp = await SharedPreferences.getInstance();
      _cachedMedia = sp.getString('ad_cached_media');
      _cachedClick = sp.getString('ad_cached_click');
      final ts = sp.getInt('ad_cached_at');
      if (ts != null) _cachedAt = DateTime.fromMillisecondsSinceEpoch(ts);
    } catch (_) {}
  }

  static Future<void> _saveCache(_AdCreative creative) async {
    _cachedMedia = creative.mediaUrl;
    _cachedClick = creative.clickUrl;
    _cachedAt = DateTime.now();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString('ad_cached_media', creative.mediaUrl);
      await sp.setString('ad_cached_click', creative.clickUrl);
      await sp.setInt('ad_cached_at', _cachedAt!.millisecondsSinceEpoch);
    } catch (_) {}
  }

  Future<void> _loadAd() async {
    await _ensureCacheLoaded();
    var candidates = <_AdCreative>[];
    for (var attempt = 0; attempt < 4 && candidates.isEmpty; attempt++) {
      try {
        candidates = await _resolveVast('$_vastUrl&cb=${DateTime.now().millisecondsSinceEpoch}&a=$attempt&r=$attempt', 0);
      } catch (_) {}
      if (candidates.isEmpty) {
        await Future<void>.delayed(Duration(milliseconds: 350 * (attempt + 1)));
      }
    }
    final cached = _cachedMedia;
    if (candidates.isEmpty && cached != null && cached.isNotEmpty) {
      candidates = [_AdCreative(cached, _cachedClick ?? '')];
    }

    for (final creative in candidates.take(5)) {
      VideoPlayerController? vc;
      try {
        vc = VideoPlayerController.networkUrl(
          Uri.parse(creative.mediaUrl),
          httpHeaders: const {'User-Agent': _ua},
        );
        await vc.initialize().timeout(const Duration(seconds: 12));
        await vc.play();
        _clickUrl = creative.clickUrl;
        _saveCache(creative);
        _vc = vc;
        _loading = false;
        _seconds = 15;
        _startTimer();
        if (mounted) setState(() {});
        vc.addListener(() {
          final v = vc;
          if (v == null || !mounted) return;
          if (v.value.isInitialized && !v.value.isPlaying && v.value.position >= v.value.duration && v.value.duration > Duration.zero) {
            _finish();
          }
        });
        return;
      } catch (_) {
        await vc?.dispose();
      }
    }

    _failed = true;
    _loading = false;
    _seconds = 2;
    _startTimer();
    if (mounted) setState(() {});
  }

  Future<List<_AdCreative>> _resolveVast(String url, int depth) async {
    if (depth > 3) return [];
    final res = await http.get(Uri.parse(url), headers: _vastHeaders).timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) return [];
    final body = res.body;
    var wrapper = '';
    var click = '';
    final found = <(int, String)>[];
    try {
      final doc = XmlDocument.parse(body);
      for (final n in doc.findAllElements('ClickThrough')) {
        final v = n.innerText.trim();
        if (v.startsWith('http')) { click = v; break; }
      }
      for (final n in doc.findAllElements('CompanionClickThrough')) {
        if (click.isNotEmpty) break;
        final v = n.innerText.trim();
        if (v.startsWith('http')) { click = v; break; }
      }
      for (final n in doc.findAllElements('VASTAdTagURI')) {
        final v = n.innerText.trim();
        if (v.startsWith('http')) { wrapper = v; break; }
      }
      for (final n in doc.findAllElements('MediaFile')) {
        final v = n.innerText.trim();
        if (!v.startsWith('http')) continue;
        final type = (n.getAttribute('type') ?? '').toLowerCase();
        if (type.contains('javascript') || type.contains('html') || type.contains('vpaid')) continue;
        final lower = v.toLowerCase();
        final score = type.contains('mp4') || lower.contains('.mp4') ? 0 : (type.contains('webm') ? 1 : (lower.contains('.m3u8') ? 2 : 3));
        found.add((score, v));
      }
    } catch (_) {
      for (final m in RegExp(r'https?://[^\s<"]+').allMatches(body)) {
        final v = m.group(0)!;
        if (v.contains('.mp4') || v.contains('.webm')) found.add((2, v));
      }
      final clickMatch = RegExp(r'<ClickThrough[^>]*>\s*<!\[CDATA\[(.*?)\]\]>\s*</ClickThrough>|<ClickThrough[^>]*>(.*?)</ClickThrough>').firstMatch(body);
      if (clickMatch != null) {
        click = (clickMatch.group(1) ?? clickMatch.group(2) ?? '').trim();
      }
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    final urls = <String>[];
    for (final f in found) {
      if (!urls.contains(f.$2)) urls.add(f.$2);
    }
    if (urls.isNotEmpty) return urls.map((u) => _AdCreative(u, click)).toList();
    if (wrapper.isNotEmpty) return _resolveVast(wrapper, depth + 1);
    return [];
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
    final isVideoAd = widget.reason == 'video';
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
                        : isVideoAd
                            ? 'Ad before your video'
                            : 'Ad break',
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ]),
              ),
              FilledButton(
                onPressed: canClose && !_loading ? _finish : null,
                child: Text(_loading ? 'Loading ad...' : canClose ? 'Continue' : 'Wait ${_seconds}s'),
              ),
            ]),
            const SizedBox(height: 16),
            Expanded(
              child: Center(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _onAdTapped,
                  child: _vc != null && _vc!.value.isInitialized
                      ? Stack(alignment: Alignment.bottomRight, children: [
                          AspectRatio(
                            aspectRatio: _vc!.value.aspectRatio == 0 ? 16 / 9 : _vc!.value.aspectRatio,
                            child: VideoPlayer(_vc!),
                          ),
                          if (_clickUrl.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.all(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(999)),
                                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                                  Icon(Icons.open_in_new_rounded, size: 14),
                                  SizedBox(width: 6),
                                  Text('Visit site', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                ]),
                              ),
                            ),
                        ])
                      : _loading
                          ? const Column(mainAxisSize: MainAxisSize.min, children: [
                              CircularProgressIndicator(),
                              SizedBox(height: 12),
                              Text('Loading ad...', style: TextStyle(color: AppColors.muted)),
                            ])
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
            ),
            const SizedBox(height: 8),
            Text(
              _clickUrl.isNotEmpty ? 'Tap the ad to visit the advertiser. You will be redirected when the ad ends.' : 'Support Streamix by watching this short ad.',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ]),
        ),
      ),
    );
  }
}
