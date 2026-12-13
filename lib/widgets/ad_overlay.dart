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
  final List<String> impressions;
  final Map<String, List<String>> tracking;
  const _AdCreative(this.mediaUrl, this.clickUrl, {this.impressions = const [], this.tracking = const {}});
}

class AdOverlay extends StatefulWidget {
  final String reason;
  final VoidCallback onClose;
  const AdOverlay({super.key, required this.reason, required this.onClose});

  /// Drops the cached creative (memory and disk) so the next ad is fetched
  /// fresh. Used by Settings → Storage.
  static Future<void> clearCache() async {
    _AdOverlayState._cachedMedia = null;
    _AdOverlayState._cachedClick = null;
    _AdOverlayState._cachedAt = null;
    _AdOverlayState._cacheLoaded = true;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.remove('ad_cached_media');
      await sp.remove('ad_cached_click');
      await sp.remove('ad_cached_at');
    } catch (_) {}
  }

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

  /// VAST beacons for the creative currently playing: fired once each, so the
  /// ad server actually counts the impression even though the creative is
  /// shown inside our own overlay.
  final List<String> _impressions = [];
  final Map<String, List<String>> _tracking = {};
  final Set<String> _fired = {};

  @override
  void initState() {
    super.initState();
    _loadWatchdog = Timer(const Duration(seconds: 30), _fallback);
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
    // The ad is over: open the advertiser in the browser. Whether the user
    // stays on the page or closes it is entirely up to them.
    final url = _clickUrl.trim();
    if (url.isNotEmpty) {
      final uri = Uri.tryParse(url);
      if (uri != null) {
        try {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } catch (_) {}
      }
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

  /// Fires a VAST beacon without blocking the ad UI.
  void _fire(String url) {
    if (url.isEmpty) return;
    unawaited(
      http
          .get(Uri.parse(url), headers: _vastHeaders)
          .timeout(const Duration(seconds: 5))
          .then((_) {}, onError: (_) {}),
    );
  }

  void _fireOnce(String key, String url) {
    if (url.isEmpty || !_fired.add(key)) return;
    _fire(url);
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
    final cachedClick = _cachedClick ?? '';
    final cacheFresh = _cachedAt != null && DateTime.now().difference(_cachedAt!).inHours < 24;
    if (candidates.isEmpty && cacheFresh && cached != null && cached.isNotEmpty && cachedClick.isNotEmpty) {
      candidates = [_AdCreative(cached, cachedClick)];
    }

    for (final creative in candidates.take(5)) {
      VideoPlayerController? vc;
      // The click-through is known as soon as the creative is parsed; keep it
      // even if the video itself cannot initialise.
      if (creative.clickUrl.isNotEmpty) _clickUrl = creative.clickUrl;
      try {
        vc = VideoPlayerController.networkUrl(
          Uri.parse(creative.mediaUrl),
          httpHeaders: const {'User-Agent': _ua},
        );
        await vc.initialize().timeout(const Duration(seconds: 20));
        await vc.play();
        _impressions
          ..clear()
          ..addAll(creative.impressions);
        _tracking
          ..clear()
          ..addAll(creative.tracking);
        _fired.clear();
        for (final url in _impressions) {
          _fire(url);
        }
        _fireOnce('start', _tracking['start']?.first ?? '');
        _saveCache(creative);
        _vc = vc;
        _loading = false;
        final adLength = vc.value.duration;
        _seconds = adLength > Duration.zero
            ? (adLength.inMilliseconds / 1000).ceil().clamp(1, 120)
            : 15;
        _startTimer();
        if (mounted) setState(() {});
        vc.addListener(() {
          final v = vc;
          if (v == null || !mounted) return;
          if (!v.value.isInitialized || v.value.duration <= Duration.zero) return;
          final progress = v.value.position.inMilliseconds / v.value.duration.inMilliseconds;
          if (progress >= .25) _fireOnce('firstQuartile', _tracking['firstQuartile']?.first ?? '');
          if (progress >= .50) _fireOnce('midpoint', _tracking['midpoint']?.first ?? '');
          if (progress >= .75) _fireOnce('thirdQuartile', _tracking['thirdQuartile']?.first ?? '');
          if (!v.value.isPlaying && v.value.position >= v.value.duration) {
            _fireOnce('complete', _tracking['complete']?.first ?? '');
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
    var errorUrl = '';
    final impressions = <String>[];
    final tracking = <String, List<String>>{};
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
      for (final n in doc.findAllElements('Impression')) {
        final v = n.innerText.trim();
        if (v.startsWith('http')) impressions.add(v);
      }
      for (final n in doc.findAllElements('Tracking')) {
        final event = n.getAttribute('event') ?? '';
        final v = n.innerText.trim();
        if (event.isEmpty || !v.startsWith('http')) continue;
        (tracking[event] ??= []).add(v);
      }
      for (final n in doc.findAllElements('Error')) {
        final v = n.innerText.trim();
        if (v.startsWith('http')) { errorUrl = v; break; }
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
    if (urls.isNotEmpty) {
      return urls.map((u) => _AdCreative(u, click, impressions: impressions, tracking: tracking)).toList();
    }
    if (wrapper.isNotEmpty) return _resolveVast(wrapper, depth + 1);
    // Nothing playable: tell the ad server too, otherwise the request looks
    // like it was served and silently ignored.
    _fire(errorUrl);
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
    final host = Uri.tryParse(_clickUrl)?.host ?? '';
    return Semantics(
      label: 'Advertisement',
      container: true,
      child: FocusScope(
        autofocus: true,
        child: Material(
      color: Colors.black.withValues(alpha: .94),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFC400),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text('AD', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.black)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  host.isEmpty ? 'Advertisement' : host,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.lock_clock_rounded, size: 13, color: Colors.white70),
                  const SizedBox(width: 6),
                  Text(
                    _loading ? 'Loading ad…' : 'Ad · ${_seconds.clamp(0, 999)}s',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ]),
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
              _clickUrl.isNotEmpty ? 'The advertiser opens in your browser when the ad ends.' : 'Support Streamix by watching this short ad.',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ]),
        ),
      ),
        ),
      ),
    );
  }
}
