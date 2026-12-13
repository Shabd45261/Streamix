import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'app_state.dart';
import 'models.dart';
import 'player/player_controller.dart';
import 'services/feed_engine.dart';
import 'services/youtube.dart';
import 'utils/chapters.dart';

class SubtitleCue {
  final Duration start;
  final Duration end;
  final String text;
  const SubtitleCue(this.start, this.end, this.text);
  bool activeAt(Duration pos) => pos >= start && pos <= end;
}

/// Keeps a single video alive across the full-screen player and the mini bar,
/// and owns playback state (quality, audio track, subtitles, resume position).
class PlayerSession extends ChangeNotifier implements PlayerController {
  PlayerSession(this.appState);

  final AppState appState;
  EpisodeItem? currentEpisode;
  VideoPlayerController? controller;
  MediaItem? item;
  String streamUrl = '';
  bool minimized = false;
  bool loading = false;
  String? error;

  List<StreamOption> streams = [];
  int streamIndex = -1;
  bool switchingSource = false;
  bool allSourcesFailed = false;
  bool _recovering = false;
  bool _pausedForAd = false;

  static const _ua = 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  List<VideoAudioTrack> audioTracks = [];
  String? audioTrackId;

  String subtitleLang = '';
  List<SubtitleCue> cues = [];
  Duration captionOffset = Duration.zero;
  double subtitleSize = 14;
  Color subtitleColor = Colors.white;
  bool subtitleBackground = true;

  Duration resumePosition = Duration.zero;
  bool resumePrompt = false;

  double speed = 1.0;
  Timer? _saveTimer;
  SharedPreferences? _sp;

  double _volume = 1.0;
  bool _muted = false;

  @override
  bool get hasVideo => controller != null && controller!.value.isInitialized;

  // ---------------------------------------------------- PlayerController API
  // UI code uses these (and buildSurface/playbackTicker) instead of touching
  // the engine controller.

  static const _silent = _SilentListenable();

  @override
  PlayerCapabilities get capabilities => PlayerCapabilities(
        hasQualityList: streams.length > 1,
        hasAudioTracks: audioTracks.isNotEmpty,
        hasSubtitleTracks: cues.isNotEmpty,
        hasChapters: chapters.length >= 3,
        hasNextEpisode: currentEpisode != null,
        // Android Picture-in-picture is native; desktop has no PiP backend yet,
        // so the UI hides the control there instead of pretending.
        supportsPiP: Platform.isAndroid,
      );

  /// Chapter markers parsed from the current item's description.
  List<ChapterMark> get chapters => parseChapters(item?.description ?? '');

  @override
  bool get isPlaying => controller?.value.isPlaying ?? false;

  @override
  bool get isBuffering => controller?.value.isBuffering ?? loading;

  @override
  Duration get position => controller?.value.position ?? Duration.zero;

  @override
  Duration get duration => controller?.value.duration ?? Duration.zero;

  @override
  double get aspectRatio {
    final ratio = controller?.value.aspectRatio ?? 0;
    return ratio <= 0 ? 16 / 9 : ratio;
  }

  @override
  List<PlayerBufferedRange> get buffered {
    final ranges = controller?.value.buffered ?? const <DurationRange>[];
    return [for (final r in ranges) PlayerBufferedRange(r.start, r.end)];
  }

  @override
  double get volume => _volume;

  @override
  bool get muted => _muted;

  @override
  Listenable get playbackTicker => controller ?? _silent;

  @override
  Size get videoSize => controller?.value.size ?? Size.zero;

  @override
  Widget buildSurface(BuildContext context) {
    final c = controller;
    if (c == null || !c.value.isInitialized) return const SizedBox.shrink();
    return VideoPlayer(c);
  }

  @override
  void play() => controller?.play();

  @override
  void pause() => controller?.pause();

  String _resumeKey(MediaItem media, EpisodeItem? episode) =>
      episode == null ? 'pos_${media.id}' : 'pos_${media.id}_${episode.season}_${episode.episode}';

  Future<void> open(
    MediaItem media,
    String url, {
    Map<String, String> headers = const {},
    List<StreamOption>? qualities,
    EpisodeItem? episode,
    Duration? startAt,
    bool recordHistory = true,
  }) async {
    _saveTimer?.cancel();
    _savePosition();
    if (controller != null) {
      await controller!.dispose();
      controller = null;
    }
    item = media;
    currentEpisode = episode;
    FeedEngine.instance.recordOpen(FeedEngine.profileForType(media.type), id: media.id, title: media.title, channel: media.channelName);
    // Pre-roll ad for every video play (not shorts, not trailers, not internal source switches).
    if (recordHistory && !media.id.startsWith('trailer-')) {
      appState.maybeTriggerVideoAd(
        media.type,
        episode != null ? '${media.id}:${episode.season}:${episode.episode}' : media.id,
      );
    }
    if (recordHistory && !media.id.startsWith('trailer-')) {
      final historyId = episode != null ? '${media.id}:${episode.season}:${episode.episode}' : media.id;
      final historyTitle = episode != null ? '${media.title} ? S${episode.season}E${episode.episode}' : media.title;
      appState.addHistory(
        HistoryEntry(
          id: historyId,
          title: historyTitle,
          poster: media.poster.isNotEmpty ? media.poster : media.backdrop,
          type: media.type,
          watchedAt: DateTime.now().millisecondsSinceEpoch,
          subtitle: episode?.title ?? media.subtitle,
          channelName: media.channelName,
          channelId: media.channelId,
          channelAvatar: media.channelAvatar,
          views: media.views,
          duration: media.duration,
        ),
        forProfile: profileForContent(media.type),
      );
    }
    streams = [...?qualities];
    if (streams.isEmpty) streams = [StreamOption(url: url, label: 'Auto', headers: headers)];
    streamIndex = streams.indexWhere((s) => s.url == url);
    if (streamIndex < 0) {
      streams.insert(0, StreamOption(url: url, label: 'Auto', headers: headers));
      streamIndex = 0;
    }
    streamUrl = url;
    minimized = false;
    loading = true;
    error = null;
    switchingSource = false;
    allSourcesFailed = false;
    resumePrompt = false;
    resumePosition = Duration.zero;
    cues = [];
    subtitleLang = '';
    notifyListeners();

    final tried = <int>{};
    var index = streamIndex;
    Object? lastError;
    while (index >= 0) {
      tried.add(index);
      VideoPlayerController? candidate;
      try {
        final source = streams[index];
        candidate = source.url.startsWith('file://')
            ? VideoPlayerController.file(File(Uri.parse(source.url).toFilePath()))
            : VideoPlayerController.networkUrl(
                Uri.parse(source.url),
                httpHeaders: {'User-Agent': _ua, ...source.headers},
              );
        await candidate.initialize().timeout(const Duration(seconds: 15));
        await candidate.setVolume(_muted ? 0 : _volume);
        controller = candidate;
        streamIndex = index;
        streamUrl = streams[index].url;
        candidate.addListener(_onTick);
        _sp ??= await SharedPreferences.getInstance();
        final memoryId = episode != null ? '${media.id}:${episode.season}:${episode.episode}' : media.id;
        final savedSpeed = _sp?.getDouble('speed_$memoryId');
        if (savedSpeed != null && savedSpeed >= .25 && savedSpeed <= 3) {
          speed = savedSpeed;
          await candidate.setPlaybackSpeed(savedSpeed);
        }
        if (startAt != null && startAt > Duration.zero) {
          await candidate.seekTo(startAt);
        } else {
          final saved = _sp?.getInt(_resumeKey(media, episode)) ?? 0;
          if (saved > 5000 && saved < candidate.value.duration.inMilliseconds - 5000) {
            resumePosition = Duration(milliseconds: saved);
            resumePrompt = true;
          }
        }
        await candidate.play();
        // Don't play behind a pre-roll ad; resume as soon as it closes.
        if (appState.showAd) {
          await candidate.pause();
          _pausedForAd = true;
          appState.addListener(_resumeAfterAd);
        }
        await loadAudioTracks();
        final savedAudio = _sp?.getString('audio_$memoryId');
        if (savedAudio != null && audioTracks.any((t) => t.id == savedAudio) && savedAudio != audioTrackId) {
          await selectAudioTrack(savedAudio);
        }
        _startSaveTimer();
        error = null;
        break;
      } catch (e) {
        lastError = e;
        await candidate?.dispose();
      }
      // Try at most 4 sources automatically on the first open.
      if (tried.length >= 3) break;
      index = _nextCandidate(index, tried);
      if (index >= 0) {
        switchingSource = true;
        notifyListeners();
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
    if (controller == null) {
      error = lastError?.toString() ?? 'Playback failed.';
      allSourcesFailed = true;
    }
    switchingSource = false;
    loading = false;
    notifyListeners();
  }

  /// Opens a feed item from inside the player (the "Up next" list).
  Future<bool> openMedia(MediaItem media) async {
    var url = media.streamUrl;
    var qualities = const <StreamOption>[];
    if (url.isEmpty && media.id.isNotEmpty) {
      qualities = await YoutubeService.streamOptions(media.id);
      if (qualities.isNotEmpty) url = qualities.first.url;
    }
    if (url.isEmpty) return false;
    final headers = url.contains('fikfap') || media.type == 'adult'
        ? {'Referer': 'https://fikfap.com/', 'Origin': 'https://fikfap.com'}
        : <String, String>{};
    await open(media, url, headers: headers, qualities: qualities);
    return true;
  }

  int _nextCandidate(int from, Set<int> tried) {
    for (var step = 1; step <= streams.length; step++) {
      final i = (from + step) % streams.length;
      if (!tried.contains(i)) return i;
    }
    return -1;
  }

  void _onTick() {
    final c = controller;
    if (c == null) return;
    if (c.value.hasError && !_recovering && !switchingSource) {
      _recovering = true;
      final position = c.value.position;
      _recover(position, {streamIndex}).whenComplete(() => _recovering = false);
    }
  }

  /// Automatically jumps to the next source when the current one dies. Gives
  /// up (and lets the player close) once every source has been tried.
  Future<void> _recover(Duration position, Set<int> tried) async {
    if (tried.length >= 4) {
      _failAllSources();
      return;
    }
    final next = _nextCandidate(streamIndex, tried);
    if (next < 0) {
      _failAllSources();
      return;
    }
    tried.add(next);
    switchingSource = true;
    error = null;
    notifyListeners();
    final old = controller;
    controller = null;
    await old?.dispose();
    VideoPlayerController? candidate;
    try {
      candidate = streams[next].url.startsWith('file://')
          ? VideoPlayerController.file(File(Uri.parse(streams[next].url).toFilePath()))
          : VideoPlayerController.networkUrl(
              Uri.parse(streams[next].url),
              httpHeaders: {'User-Agent': _ua, ...streams[next].headers},
            );
      await candidate.initialize().timeout(const Duration(seconds: 15));
      controller = candidate;
      streamIndex = next;
      streamUrl = streams[next].url;
      candidate.addListener(_onTick);
      if (position > Duration.zero) await candidate.seekTo(position);
      await candidate.play();
      switchingSource = false;
      notifyListeners();
      return;
    } catch (_) {
      await candidate?.dispose();
    }
    await _recover(position, tried);
  }

  void _failAllSources() {
    switchingSource = false;
    allSourcesFailed = true;
    error = 'No working source found.';
    notifyListeners();
  }

  Future<void> loadAudioTracks() async {
    try {
      audioTracks = await controller?.getAudioTracks() ?? [];
      audioTrackId = audioTracks.isNotEmpty ? audioTracks.first.id : null;
    } catch (_) {
      audioTracks = [];
    }
  }

  Future<void> selectAudioTrack(String id) async {
    try {
      await controller?.selectAudioTrack(id);
      audioTrackId = id;
      final memory = _memoryId;
      if (memory != null) _sp?.setString('audio_$memory', id);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> switchStream(int index) async {
    if (index < 0 || index >= streams.length) return;
    final pos = controller?.value.position ?? Duration.zero;
    final wasPlaying = controller?.value.isPlaying ?? false;
    final s = streams[index];
    await open(item!, s.url, headers: s.headers, qualities: streams, episode: currentEpisode, startAt: pos > Duration.zero ? pos : null, recordHistory: false);
    if (!wasPlaying) await controller?.pause();
    notifyListeners();
  }

  Future<void> loadSubtitle(SubtitleOption option) async {
    try {
      final res = await http.get(Uri.parse(option.url), headers: const {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 12));
      cues = parseSubtitles(res.body);
      subtitleLang = option.lang;
      notifyListeners();
    } catch (_) {}
  }

  void clearSubtitle() {
    cues = [];
    subtitleLang = '';
    notifyListeners();
  }

  SubtitleCue? activeCue() {
    final c = controller;
    if (c == null || cues.isEmpty) return null;
    final pos = c.value.position - captionOffset;
    for (final cue in cues) {
      if (cue.activeAt(pos)) return cue;
    }
    return null;
  }

  static List<SubtitleCue> parseSubtitles(String raw) {
    final out = <SubtitleCue>[];
    final blocks = raw.replaceAll('\r', '').split(RegExp(r'\n\n+'));
    final ts = RegExp(r'(\d{1,2}):(\d{2}):(\d{2})[.,](\d{1,3})\s*-->\s*(\d{1,2}):(\d{2}):(\d{2})[.,](\d{1,3})');
    for (final b in blocks) {
      final m = ts.firstMatch(b);
      if (m == null) continue;
      final start = Duration(hours: int.parse(m.group(1)!), minutes: int.parse(m.group(2)!), seconds: int.parse(m.group(3)!), milliseconds: int.parse(m.group(4)!.padRight(3, '0')));
      final end = Duration(hours: int.parse(m.group(5)!), minutes: int.parse(m.group(6)!), seconds: int.parse(m.group(7)!), milliseconds: int.parse(m.group(8)!.padRight(3, '0')));
      final lines = b.split('\n').where((l) => !l.contains('-->') && !RegExp(r'^\d+$').hasMatch(l.trim()) && !l.trim().startsWith('WEBVTT')).join('\n').trim();
      if (lines.isNotEmpty) out.add(SubtitleCue(start, end, lines));
    }
    return out;
  }

  /// Per-title memory key (episode-aware) for speed and audio choices.
  String? get _memoryId {
    final it = item;
    if (it == null) return null;
    final ep = currentEpisode;
    return ep != null ? '${it.id}:${ep.season}:${ep.episode}' : it.id;
  }

  @override
  void setSpeed(double value) {
    speed = value;
    controller?.setPlaybackSpeed(value);
    final id = _memoryId;
    if (id != null) _sp?.setDouble('speed_$id', value);
    notifyListeners();
  }

  @override
  void setVolume(double value) {
    _volume = value.clamp(0.0, 1.0);
    if (_muted && _volume > 0) _muted = false;
    controller?.setVolume(_muted ? 0 : _volume);
    notifyListeners();
  }

  @override
  void setMuted(bool value) {
    _muted = value;
    controller?.setVolume(_muted ? 0 : _volume);
    notifyListeners();
  }

  void bump() => notifyListeners();

  @override
  void seekTo(Duration d) {
    controller?.seekTo(d);
    notifyListeners();
  }

  Future<void> applyResume() async {
    if (controller != null && resumePosition > Duration.zero) {
      if (!await safeSeek(resumePosition)) await controller!.seekTo(Duration.zero);
    }
    resumePrompt = false;
    notifyListeners();
  }

  void dismissResume() {
    resumePrompt = false;
    notifyListeners();
  }

  void _startSaveTimer() {
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _savePosition());
  }

  Future<void> _savePosition() async {
    final c = controller;
    final it = item;
    final ep = currentEpisode;
    if (c == null || it == null || !c.value.isInitialized) return;
    final pos = c.value.position.inMilliseconds;
    if (pos < 3000) return;
    _sp ??= await SharedPreferences.getInstance();
    await _sp?.setInt(_resumeKey(it, ep), pos);
    await appState.saveProgress(item: it, position: c.value.position, duration: c.value.duration, episode: ep);
  }

  void minimize() {
    minimized = true;
    notifyListeners();
  }

  void expand() {
    minimized = false;
    notifyListeners();
  }

  Future<void> close() async {
    final c = controller;
    if (c != null && c.value.isInitialized && c.value.duration.inMilliseconds > 0) {
      FeedEngine.instance.recordWatch(
        FeedEngine.profileForType(item?.type ?? ''),
        id: item?.id ?? '',
        title: item?.title ?? '',
        channel: item?.channelName ?? '',
        fraction: (c.value.position.inMilliseconds / c.value.duration.inMilliseconds).clamp(0.0, 1.0),
      );
    }
    await _savePosition();
    _saveTimer?.cancel();
    _detachAdResume();
    await controller?.dispose();
    controller = null;
    item = null;
    minimized = false;
    switchingSource = false;
    allSourcesFailed = false;
    error = null;
    notifyListeners();
  }

  /// Resumes the video once the pre-roll ad overlay closes, so an ad never
  /// leaves playback stuck on a paused frame.
  void _resumeAfterAd() {
    if (appState.showAd || !_pausedForAd) return;
    _detachAdResume();
    final c = controller;
    if (c != null && c.value.isInitialized && !c.value.isPlaying) {
      c.play();
      notifyListeners();
    }
  }

  void _detachAdResume() {
    if (!_pausedForAd) return;
    _pausedForAd = false;
    appState.removeListener(_resumeAfterAd);
  }

  @override
  void togglePlay() {    final c = controller;
    if (c == null) return;
    c.value.isPlaying ? c.pause() : c.play();
    notifyListeners();
  }

  @override
  Future<bool> seekBy(int seconds) async {
    final c = controller;
    if (c == null) return false;
    final target = c.value.position + Duration(seconds: seconds);
    final clamped = target < Duration.zero ? Duration.zero : (target > c.value.duration ? c.value.duration : target);
    final ok = await seekWithFailover(clamped);
    await HapticFeedback.selectionClick();
    notifyListeners();
    return ok;
  }

  /// Seeks, and if this source cannot seek, tries up to two other sources
  /// before restoring the original one. Returns true when the target was
  /// reached.
  Future<bool> seekWithFailover(Duration target) async {
    final c = controller;
    if (c == null || !c.value.isInitialized) return false;
    final clamped = target > c.value.duration ? c.value.duration : (target < Duration.zero ? Duration.zero : target);
    if (await safeSeek(clamped)) return true;
    if (streams.length < 2 || item == null) return false;
    final original = streamIndex;
    final tried = <int>{original};
    var next = _nextCandidate(original, tried);
    var attempts = 0;
    switchingSource = true;
    notifyListeners();
    while (next >= 0 && attempts < 2) {
      attempts++;
      tried.add(next);
      await open(item!, streams[next].url, headers: streams[next].headers, qualities: streams, episode: currentEpisode, startAt: clamped, recordHistory: false);
      if (controller != null && await safeSeek(clamped)) {
        switchingSource = false;
        notifyListeners();
        return true;
      }
      next = _nextCandidate(next, tried);
    }
    await open(item!, streams[original].url, headers: streams[original].headers, qualities: streams, episode: currentEpisode, recordHistory: false);
    switchingSource = false;
    notifyListeners();
    return false;
  }

  /// Seeks, verifies the position actually moved, and restores the previous
  /// position when the stream cannot seek (otherwise some HLS streams restart
  /// from the beginning).
  ///
  /// Engines accept a seek immediately but report the new position only after
  /// the decoder flushes, which can take seconds on HLS. The wait therefore
  /// lasts up to 9 s while the player is buffering, and bails out early only
  /// when playback clearly continues from the old position (the seek was
  /// ignored) or the stream restarted from zero.
  Future<bool> safeSeek(Duration target) async {
    final c = controller;
    if (c == null || !c.value.isInitialized) return false;
    final before = c.value.position;
    if ((target - before).abs() < const Duration(seconds: 1)) return true;
    try {
      await c.seekTo(target);
    } catch (_) {
      return false;
    }
    for (var i = 0; i < 60; i++) {
      await Future.delayed(const Duration(milliseconds: 150));
      final pos = c.value.position;
      if ((pos - target).abs() < const Duration(seconds: 3)) return true;
      if (pos < const Duration(seconds: 2) && target > const Duration(seconds: 8)) {
        try {
          await c.seekTo(before);
        } catch (_) {}
        return false;
      }
      if (!c.value.isBuffering &&
          i >= 6 &&
          pos > before &&
          pos - before > const Duration(seconds: 3)) {
        // Playback moved on from the old spot without jumping: ignored seek.
        return false;
      }
    }
    return false;
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _detachAdResume();
    _savePosition();
    controller?.dispose();
    super.dispose();
  }
}

/// A [Listenable] that never fires, for when no engine controller exists.
class _SilentListenable implements Listenable {
  const _SilentListenable();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}
