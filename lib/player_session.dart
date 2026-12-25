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
import 'services/playback_resolver.dart';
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

  static const _ua = 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  List<VideoAudioTrack> audioTracks = [];
  String? audioTrackId;
  String? _audioPreferred;

  String subtitleLang = '';
  List<SubtitleCue> cues = [];
  SubtitleOption? _subtitleOption;
  bool subtitleLoading = false;
  String? subtitleError;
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

  final _PlaybackTicker _ticker = _PlaybackTicker();

  /// Serial number of the latest [open]/[start] call. Older attempts bail out
  /// as soon as a newer request supersedes them, so double taps never race.
  int _openSerial = 0;
  Future<void> Function()? _retryAction;

  /// Label shown on the loading frame while sources are resolved/connected.
  String phaseLabel = '';

  /// The series being watched, when the current title is an episode.
  MediaItem? get series => currentEpisode != null ? item : null;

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
  Listenable get playbackTicker => _ticker;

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

  /// Resolves streams for [media] (showing a loading state right away) and
  /// plays the first working one. Failure keeps the error/retry state instead
  /// of silently leaving the player empty.
  Future<void> start(
    MediaItem media, {
    EpisodeItem? episode,
    required Future<List<StreamOption>> Function() loader,
    Duration? startAt,
    bool recordHistory = true,
  }) async {
    final serial = ++_openSerial;
    _saveTimer?.cancel();
    _savePosition();
    if (controller != null) {
      final old = controller;
      controller = null;
      try {
        await old!.dispose();
      } catch (_) {}
    }
    final sameItem = item?.id == media.id && currentEpisode?.season == episode?.season && currentEpisode?.episode == episode?.episode;
    item = media;
    currentEpisode = episode;
    streams = [];
    streamIndex = -1;
    streamUrl = '';
    loading = true;
    error = null;
    switchingSource = false;
    allSourcesFailed = false;
    resumePrompt = false;
    resumePosition = Duration.zero;
    phaseLabel = 'Finding sources…';
    if (!sameItem) {
      cues = [];
      subtitleLang = '';
      _subtitleOption = null;
      subtitleError = null;
    }
    _retryAction = () => start(media, episode: episode, loader: loader, startAt: startAt, recordHistory: recordHistory);
    notifyListeners();

    List<StreamOption> options;
    try {
      options = await loader().timeout(const Duration(seconds: 75));
    } catch (e) {
      debugPrint('[player] stream lookup failed: $e');
      options = const [];
    }
    if (serial != _openSerial) return;
    if (options.isEmpty) {
      loading = false;
      allSourcesFailed = true;
      phaseLabel = '';
      error = 'No working source was found for this title.';
      notifyListeners();
      return;
    }
    await open(
      media,
      options.first.url,
      headers: options.first.headers,
      qualities: options,
      episode: episode,
      startAt: startAt,
      recordHistory: recordHistory,
    );
  }

  /// Retries the last failed [start]/[open] attempt.
  Future<void> retry() async {
    final action = _retryAction;
    if (action != null) {
      await action();
      return;
    }
    if (item != null && streams.isNotEmpty) {
      final s = streams[streamIndex >= 0 && streamIndex < streams.length ? streamIndex : 0];
      await open(item!, s.url, headers: s.headers, qualities: streams, episode: currentEpisode, recordHistory: false);
    }
  }

  Future<void> open(
    MediaItem media,
    String url, {
    Map<String, String> headers = const {},
    List<StreamOption>? qualities,
    EpisodeItem? episode,
    Duration? startAt,
    bool recordHistory = true,
  }) async {
    final serial = ++_openSerial;
    _saveTimer?.cancel();
    _savePosition();
    if (controller != null) {
      final old = controller;
      controller = null;
      try {
        await old!.dispose();
      } catch (_) {}
    }
    final previousItemId = item?.id;
    final previousEpisodeKey = currentEpisode == null ? '' : '${currentEpisode!.season}:${currentEpisode!.episode}';
    final nextEpisodeKey = episode == null ? '' : '${episode.season}:${episode.episode}';
    item = media;
    currentEpisode = episode;
    FeedEngine.instance.recordOpen(FeedEngine.profileForType(media.type), id: media.id, title: media.title, channel: media.channelName);
    if (recordHistory && !media.id.startsWith('trailer-')) {
      final historyId = episode != null ? '${media.id}:${episode.season}:${episode.episode}' : media.id;
      final historyTitle = episode != null ? '${media.title} • S${episode.season}E${episode.episode}' : media.title;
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
    phaseLabel = 'Connecting to source…';
    if (previousItemId != media.id || previousEpisodeKey != nextEpisodeKey) {
      cues = [];
      subtitleLang = '';
      _subtitleOption = null;
      subtitleError = null;
    }
    notifyListeners();

    final tried = <int>{};
    var index = streamIndex;
    Object? lastError;
    while (index >= 0) {
      if (serial != _openSerial) return;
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
        if (serial != _openSerial) {
          try {
            await candidate.dispose();
          } catch (_) {}
          return;
        }
        await candidate.setVolume(_muted ? 0 : _volume);
        controller = candidate;
        streamIndex = index;
        streamUrl = streams[index].url;
        candidate.addListener(_onTick);
        _sp ??= await SharedPreferences.getInstance();
        final memoryId = episode != null ? '${media.id}:${episode.season}:${episode.episode}' : media.id;
        final savedSpeed = _sp?.getDouble('speed_$memoryId');
        speed = (savedSpeed != null && savedSpeed >= .25 && savedSpeed <= 3) ? savedSpeed : 1.0;
        if (speed != 1.0) await candidate.setPlaybackSpeed(speed);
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
        await loadAudioTracks();
        final savedAudio = _sp?.getString('audio_$memoryId');
        if (savedAudio != null && audioTracks.isNotEmpty && savedAudio != audioTrackId) {
          final match = audioTracks.where((t) => t.id == savedAudio || audioKey(t) == savedAudio);
          if (match.isNotEmpty) await selectAudioTrack(match.first.id);
        }
        if (_subtitleOption != null) {
          unawaited(loadSubtitle(_subtitleOption!, quiet: true));
        }
        _startSaveTimer();
        error = null;
        break;
      } catch (e) {
        lastError = e;
        try {
          await candidate?.dispose();
        } catch (_) {}
      }
      if (serial != _openSerial) return;
      // Try at most 3 sources automatically on the first open.
      if (tried.length >= 3) break;
      index = _nextCandidate(index, tried);
      if (index >= 0) {
        switchingSource = true;
        phaseLabel = 'Connecting to source ${tried.length + 1}…';
        notifyListeners();
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
    if (serial != _openSerial) return;
    if (controller == null) {
      error = _friendlyError(lastError);
      allSourcesFailed = true;
    }
    switchingSource = false;
    loading = false;
    phaseLabel = '';
    notifyListeners();
  }

  String _friendlyError(Object? e) {
    final raw = e?.toString() ?? '';
    final lower = raw.toLowerCase();
    if (lower.contains('timeout') || lower.contains('timed out')) {
      return 'The source took too long to respond.';
    }
    if (lower.contains('socket') || lower.contains('network') || lower.contains('failed host lookup') || lower.contains('connection')) {
      return 'Could not reach the source. Check your connection and try again.';
    }
    if (lower.contains('403') || lower.contains('401')) {
      return 'The source refused this stream (it may be geo-blocked or expired).';
    }
    if (lower.contains('404')) return 'The source no longer has this stream.';
    return raw.length > 180 ? '${raw.substring(0, 180)}…' : (raw.isEmpty ? 'Playback failed.' : raw);
  }

  /// Opens a feed item from inside the player (the "Up next" list) through
  /// the same resolver as every other entry point, so extension and adult
  /// items resolve with their proper backend/headers.
  Future<bool> openMedia(MediaItem media) async {
    await start(media, loader: () => resolveStreams(media));
    return hasVideo;
  }

  int _nextCandidate(int from, Set<int> tried) {
    for (var step = 1; step <= streams.length; step++) {
      final i = (from + step) % streams.length;
      if (!tried.contains(i)) return i;
    }
    return -1;
  }

  void _onTick() {
    _ticker.tick();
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
      await candidate.setVolume(_muted ? 0 : _volume);
      if (speed != 1.0) await candidate.setPlaybackSpeed(speed);
      if (position > Duration.zero) await candidate.seekTo(position);
      await candidate.play();
      await loadAudioTracks();
      if (_audioPreferred != null && audioTracks.isNotEmpty) {
        final match = audioTracks.where((t) => audioKey(t) == _audioPreferred || t.id == _audioPreferred);
        if (match.isNotEmpty) await selectAudioTrack(match.first.id);
      }
      switchingSource = false;
      notifyListeners();
      return;
    } catch (_) {
      try {
        await candidate?.dispose();
      } catch (_) {}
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
      final tracks = await controller?.getAudioTracks() ?? const <VideoAudioTrack>[];
      audioTracks = tracks;
      final selected = tracks.where((t) => t.isSelected);
      audioTrackId = selected.isNotEmpty ? selected.first.id : (tracks.isNotEmpty ? tracks.first.id : null);
    } catch (_) {
      audioTracks = [];
      audioTrackId = null;
    }
    notifyListeners();
  }

  /// Stable description of an audio track across stream switches (track ids
  /// from ExoPlayer are per-session, language/codec/label are not).
  static String audioKey(VideoAudioTrack t) =>
      '${t.language ?? ''}|${t.label ?? ''}|${t.codec ?? ''}';

  Future<void> selectAudioTrack(String id) async {
    try {
      final match = audioTracks.where((t) => t.id == id);
      final key = match.isNotEmpty ? audioKey(match.first) : id;
      await controller?.selectAudioTrack(id);
      audioTrackId = id;
      _audioPreferred = key;
      final memory = _memoryId;
      if (memory != null) _sp?.setString('audio_$memory', key);
      notifyListeners();
    } catch (e) {
      debugPrint('[player] audio track switch failed: $e');
    }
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

  Future<void> loadSubtitle(SubtitleOption option, {bool quiet = false}) async {
    subtitleLoading = true;
    if (!quiet) subtitleError = null;
    notifyListeners();
    try {
      final res = await http.get(Uri.parse(option.url), headers: const {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 12));
      final parsed = parseSubtitles(res.body);
      if (parsed.isEmpty) throw StateError('empty subtitle');
      cues = parsed;
      subtitleLang = option.lang;
      _subtitleOption = option;
      subtitleError = null;
      subtitleLoading = false;
      notifyListeners();
    } catch (_) {
      subtitleLoading = false;
      subtitleError = 'Could not load $option.lang subtitles.';
      notifyListeners();
    }
  }

  void clearSubtitle() {
    cues = [];
    subtitleLang = '';
    _subtitleOption = null;
    subtitleError = null;
    subtitleLoading = false;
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
    await controller?.dispose();
    controller = null;
    item = null;
    minimized = false;
    switchingSource = false;
    allSourcesFailed = false;
    error = null;
    notifyListeners();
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
    _savePosition();
    controller?.dispose();
    super.dispose();
  }
}

/// Stable ticker that survives controller swaps (source failover, quality
/// changes): the session calls [tick] from whichever engine controller is
/// currently attached, so player UI never goes stale after a swap.
class _PlaybackTicker implements Listenable {
  final List<VoidCallback> _listeners = [];
  @override
  void addListener(VoidCallback listener) => _listeners.add(listener);
  @override
  void removeListener(VoidCallback listener) => _listeners.remove(listener);
  void tick() {
    for (final l in List<VoidCallback>.of(_listeners)) {
      l();
    }
  }
}

/// Human-readable language name for an audio track (ISO 639-1/2 codes).
String audioLanguageName(String? raw) {
  final code = (raw ?? '').trim().toLowerCase();
  if (code.isEmpty) return '';
  final primary = code.split(RegExp(r'[-_]')).first;
  const names = {
    'en': 'English', 'eng': 'English', 'hi': 'Hindi', 'hin': 'Hindi',
    'es': 'Spanish', 'spa': 'Spanish', 'fr': 'French', 'fre': 'French', 'fra': 'French',
    'de': 'German', 'ger': 'German', 'deu': 'German', 'it': 'Italian', 'ita': 'Italian',
    'pt': 'Portuguese', 'por': 'Portuguese', 'ru': 'Russian', 'rus': 'Russian',
    'ja': 'Japanese', 'jpn': 'Japanese', 'jap': 'Japanese', 'ko': 'Korean', 'kor': 'Korean',
    'zh': 'Chinese', 'chi': 'Chinese', 'zho': 'Chinese', 'ar': 'Arabic', 'ara': 'Arabic',
    'ta': 'Tamil', 'tam': 'Tamil', 'te': 'Telugu', 'tel': 'Telugu', 'ml': 'Malayalam', 'mal': 'Malayalam',
    'kn': 'Kannada', 'kan': 'Kannada', 'mr': 'Marathi', 'mar': 'Marathi', 'bn': 'Bengali', 'ben': 'Bengali',
    'gu': 'Gujarati', 'guj': 'Gujarati', 'pa': 'Punjabi', 'pan': 'Punjabi', 'ur': 'Urdu', 'urd': 'Urdu',
    'tr': 'Turkish', 'tur': 'Turkish', 'id': 'Indonesian', 'ind': 'Indonesian', 'th': 'Thai', 'tha': 'Thai',
    'vi': 'Vietnamese', 'vie': 'Vietnamese', 'nl': 'Dutch', 'dut': 'Dutch', 'nld': 'Dutch',
    'pl': 'Polish', 'pol': 'Polish', 'sv': 'Swedish', 'swe': 'Swedish', 'uk': 'Ukrainian', 'ukr': 'Ukrainian',
    'und': '',
  };
  return names[primary] ?? names[code] ?? raw!.trim();
}

/// Best display label for an audio track: label, language name, then codec.
String audioTrackLabel(VideoAudioTrack t) {
  final label = (t.label ?? '').trim();
  final lang = audioLanguageName(t.language);
  if (label.isNotEmpty) {
    // Avoid "English • English" when the label already repeats the language.
    if (lang.isNotEmpty && label.toLowerCase() == lang.toLowerCase()) return label;
    return label;
  }
  if (lang.isNotEmpty) return lang;
  final codec = (t.codec ?? '').trim();
  if (codec.isNotEmpty) return codec.toUpperCase();
  return 'Audio track';
}
