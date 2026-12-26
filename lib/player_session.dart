import 'dart:async';
import 'dart:convert';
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
import 'services/provider_registry.dart';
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

  // Simple up-next queue (session-local). Used by mini-player next/prev.
  List<MediaItem> queue = const [];
  int queueIndex = -1;
  bool get hasNext => queue.isNotEmpty && queueIndex >= 0 && queueIndex < queue.length - 1;
  bool get hasPrevious => queue.isNotEmpty && queueIndex > 0;

  static const _ua = 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  List<VideoAudioTrack> audioTracks = [];
  String? audioTrackId;
  String? _audioPreferred;
  AudioTrackAvailability audioAvailability = AudioTrackAvailability.unknown;
  String? audioError;

  String subtitleLang = '';
  List<SubtitleCue> cues = [];
  SubtitleOption? _subtitleOption;
  bool subtitleLoading = false;
  String? subtitleError;

  /// Subtitle tracks returned by the stream provider with the current title.
  List<SubtitleOption> providerSubtitles = const [];

  /// Subtitle tracks discovered by the player menu (for example Castle).
  List<SubtitleOption> extraSubtitles = const [];

  /// Parsed cues per subtitle URL so switching back is instant and failover
  /// does not refetch.
  final Map<String, List<SubtitleCue>> _subtitleCache = {};
  Duration captionOffset = Duration.zero;
  double subtitleSize = 14;
  Color subtitleColor = Colors.white;
  bool subtitleBackground = true;

  Future<void> setCaptionOffset(Duration value) async {
    captionOffset = value;
    notifyListeners();
    _sp ??= await SharedPreferences.getInstance();
    await _sp!.setInt('sub_offset_ms', value.inMilliseconds);
  }

  Future<void> setSubtitleAppearance({double? size, Color? color, bool? background}) async {
    if (size != null) subtitleSize = size;
    if (color != null) subtitleColor = color;
    if (background != null) subtitleBackground = background;
    notifyListeners();
    _sp ??= await SharedPreferences.getInstance();
    await _sp!.setDouble('sub_size', subtitleSize);
    await _sp!.setInt('sub_color', subtitleColor.toARGB32());
    await _sp!.setBool('sub_bg', subtitleBackground);
  }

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
  double _defaultSpeedPref = 1.0;
  bool _askResumePref = true;

  void configurePlaybackDefaults({double? defaultSpeed, bool? askResume}) {
    if (defaultSpeed != null) _defaultSpeedPref = defaultSpeed.clamp(0.25, 3.0).toDouble();
    if (askResume != null) _askResumePref = askResume;
  }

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
    double defaultSpeed = 1.0,
    bool askResume = true,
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
      providerSubtitles = const [];
      extraSubtitles = const [];
    }
    _sp ??= await SharedPreferences.getInstance();
    final ds = defaultSpeed ?? _sp?.getDouble('ui_default_speed') ?? _defaultSpeedPref;
    final ar = askResume ?? _sp?.getBool('ui_ask_resume') ?? _askResumePref;
    _defaultSpeedPref = ds;
    _askResumePref = ar;
    captionOffset = Duration(milliseconds: _sp?.getInt('sub_offset_ms') ?? captionOffset.inMilliseconds);
    subtitleSize = _sp?.getDouble('sub_size') ?? subtitleSize;
    final subColor = _sp?.getInt('sub_color');
    if (subColor != null) subtitleColor = Color(subColor);
    subtitleBackground = _sp?.getBool('sub_bg') ?? subtitleBackground;
    _retryAction = () => start(media, episode: episode, loader: loader, startAt: startAt, recordHistory: recordHistory, defaultSpeed: ds, askResume: ar);
    notifyListeners();

    List<StreamOption> options;
    Object? lookupError;
    try {
      options = await loader().timeout(const Duration(seconds: 75));
    } catch (e) {
      lookupError = e;
      debugPrint('[player] stream lookup failed: $e');
      options = const [];
    }
    if (serial != _openSerial) return;
    if (options.isEmpty) {
      loading = false;
      allSourcesFailed = true;
      phaseLabel = '';
      final extension = media.source.startsWith('ext:');
      final detail = lookupError != null
          ? _friendlyError(lookupError)
          : (extension ? ProviderRegistry.instance.lastError : null);
      error = detail != null && detail.isNotEmpty
          ? 'No working source was found for this title.\n$detail'
          : 'No working source was found for this title.';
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
      defaultSpeed: ds,
      askResume: ar,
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
    double defaultSpeed = 1.0,
    bool askResume = true,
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
    final changedMedia = previousItemId != media.id || previousEpisodeKey != nextEpisodeKey;
    if (changedMedia) {
      cues = [];
      subtitleLang = '';
      _subtitleOption = null;
      subtitleError = null;
      extraSubtitles = const [];
    }
    providerSubtitles = _dedupeSubtitles([for (final s in streams) ...s.subtitles]);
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
        final ds = defaultSpeed ?? _defaultSpeedPref;
    final fallbackSpeed = (ds >= .25 && ds <= 3) ? ds : 1.0;
        speed = (savedSpeed != null && savedSpeed >= .25 && savedSpeed <= 3) ? savedSpeed : fallbackSpeed;
        if (speed != 1.0) await candidate.setPlaybackSpeed(speed);
        if (startAt != null && startAt > Duration.zero) {
          await candidate.seekTo(startAt);
        } else {
          final saved = _sp?.getInt(_resumeKey(media, episode)) ?? 0;
          if (saved > 5000 && saved < candidate.value.duration.inMilliseconds - 5000) {
            resumePosition = Duration(milliseconds: saved);
            if (askResume ?? _askResumePref) {
              resumePrompt = true;
            } else {
              await candidate.seekTo(resumePosition);
            }
          }
        }
        await candidate.play();
        await loadAudioTracks();
        final savedAudio = _sp?.getString('audio_$memoryId');
        if (savedAudio != null && audioTracks.isNotEmpty && savedAudio != audioKeyForId(audioTrackId) && savedAudio != audioTrackId) {
          final match = audioTracks.where((t) => t.id == savedAudio || audioKey(t) == savedAudio);
          if (match.isNotEmpty) await selectAudioTrack(match.first.id);
        }
        if (_subtitleOption != null) {
          unawaited(loadSubtitle(_subtitleOption!, quiet: true));
        } else if (changedMedia) {
          final savedSub = _sp?.getString('sub_$memoryId');
          if (savedSub != null && savedSub.isNotEmpty) {
            final match = subtitleOptions.where((o) => o.lang == savedSub);
            if (match.isNotEmpty) unawaited(loadSubtitle(match.first, quiet: true));
          }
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
    var raw = e?.toString() ?? '';
    raw = raw.replaceFirst(RegExp(r'^(Bad state|Exception|StateError):\s*'), '').trim();
    final lower = raw.toLowerCase();
    if (lower.contains('is not loaded') || lower.startsWith('the extension')) {
      return raw;
    }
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
      final extra = streams[next].subtitles;
      if (extra.isNotEmpty) {
        providerSubtitles = _dedupeSubtitles([...providerSubtitles, ...extra]);
      }
      if (_subtitleOption != null) {
        unawaited(loadSubtitle(_subtitleOption!, quiet: true));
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
    if (controller == null) {
      audioTracks = [];
      audioTrackId = null;
      audioAvailability = AudioTrackAvailability.unknown;
      notifyListeners();
      return;
    }
    try {
      final tracks = await controller!.getAudioTracks();
      audioTracks = tracks;
      audioAvailability = AudioTrackAvailability.supported;
      // Prefer the track the engine already plays, not whichever comes first.
      final selected = tracks.where((t) => t.isSelected);
      audioTrackId = selected.isNotEmpty
          ? selected.first.id
          : (tracks.isNotEmpty ? tracks.first.id : null);
    } catch (e) {
      // Desktop (media_kit) does not implement audio track listing at all.
      audioTracks = [];
      audioTrackId = null;
      audioAvailability = AudioTrackAvailability.unsupported;
      debugPrint('[player] audio track listing unavailable on this engine: $e');
    }
    notifyListeners();
  }

  /// Stable description of an audio track across stream switches (track ids
  /// from ExoPlayer are per-session; language, channel count and codec are
  /// not, so the persisted choice matches again after failover).
  static String audioKey(VideoAudioTrack t) =>
      '${t.language ?? ''}|${t.label ?? ''}|${t.codec ?? ''}|${t.channelCount ?? ''}';

  String? audioKeyForId(String? id) {
    if (id == null) return null;
    final match = audioTracks.where((t) => t.id == id);
    return match.isNotEmpty ? audioKey(match.first) : null;
  }

  /// Index of the track currently selected by the engine.
  int get selectedAudioIndex {
    final byId = audioTracks.indexWhere((t) => t.id == audioTrackId);
    if (byId >= 0) return byId;
    final byFlag = audioTracks.indexWhere((t) => t.isSelected);
    return byFlag;
  }

  Future<void> selectAudioTrack(String id) async {
    final previous = audioTrackId;
    try {
      final match = audioTracks.where((t) => t.id == id);
      final key = match.isNotEmpty ? audioKey(match.first) : id;
      await controller?.selectAudioTrack(id);
      audioTrackId = id;
      _audioPreferred = key;
      audioAvailability = AudioTrackAvailability.supported;
      audioError = null;
      final memory = _memoryId;
      if (memory != null) await _sp?.setString('audio_$memory', key);
      notifyListeners();
    } catch (e) {
      audioTrackId = previous;
      audioError = 'Could not switch audio track on this stream.';
      debugPrint('[player] audio track switch failed: $e');
      notifyListeners();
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

  /// All subtitle tracks for the current title: provider tracks first, then
  /// tracks discovered by the player menu. Duplicate languages collapse.
  List<SubtitleOption> get subtitleOptions => _dedupeSubtitles([...providerSubtitles, ...extraSubtitles]);

  static List<SubtitleOption> _dedupeSubtitles(Iterable<SubtitleOption> options) {
    final out = <SubtitleOption>[];
    for (final o in options) {
      if (o.url.isEmpty) continue;
      if (out.any((x) => x.url == o.url || (x.lang == o.lang && x.lang.isNotEmpty))) continue;
      out.add(o);
    }
    return out;
  }

  Future<void> loadSubtitle(SubtitleOption option, {bool quiet = false}) async {
    final cached = _subtitleCache[option.url];
    if (cached != null && cached.isNotEmpty) {
      cues = cached;
      subtitleLang = option.lang;
      _subtitleOption = option;
      subtitleError = null;
      subtitleLoading = false;
      notifyListeners();
      return;
    }
    subtitleLoading = true;
    if (!quiet) subtitleError = null;
    notifyListeners();
    try {
      final res = await http.get(Uri.parse(option.url), headers: const {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 12));
      final parsed = parseSubtitles(res.body);
      if (parsed.isEmpty) throw StateError('empty subtitle');
      _subtitleCache[option.url] = parsed;
      cues = parsed;
      subtitleLang = option.lang;
      _subtitleOption = option;
      subtitleError = null;
      subtitleLoading = false;
      final id = _memoryId;
      if (id != null) unawaited(_sp?.setString('sub_$id', option.lang) ?? Future<void>.value());
      notifyListeners();
    } catch (_) {
      subtitleLoading = false;
      subtitleError = 'Could not load ${option.lang} subtitles.';
      notifyListeners();
    }
  }

  void clearSubtitle() {
    cues = [];
    subtitleLang = '';
    _subtitleOption = null;
    subtitleError = null;
    subtitleLoading = false;
    final id = _memoryId;
    if (id != null) unawaited(_sp?.remove('sub_$id') ?? Future<void>.value());
    notifyListeners();
  }

  /// V key / CC button: cycles Off -> first track -> ... -> Off.
  Future<void> cycleSubtitle() async {
    final list = subtitleOptions;
    if (list.isEmpty) {
      if (cues.isEmpty) return;
      clearSubtitle();
      return;
    }
    SubtitleOption? active = _subtitleOption;
    if (active == null && subtitleLang.isNotEmpty) {
      for (final o in list) {
        if (o.lang == subtitleLang) {
          active = o;
          break;
        }
      }
    }
    if (active == null) {
      await loadSubtitle(list.first);
      return;
    }
    final chosen = active;
    final idx = list.indexWhere((o) => o.url == chosen.url || (o.lang == chosen.lang && o.lang.isNotEmpty));
    if (idx < 0 || idx + 1 >= list.length) {
      clearSubtitle();
      return;
    }
    await loadSubtitle(list[idx + 1]);
  }

  /// Short label for the CC button: the active language or 'CC'.
  String get subtitleBadge {
    if (subtitleLoading) return '…';
    if (subtitleLang.isNotEmpty) return subtitleLang.toUpperCase();
    return 'CC';
  }

  SubtitleCue? activeCue() {
    final c = controller;
    if (c == null || cues.isEmpty) return null;
    final pos = c.value.position - captionOffset;
    // Cues are sorted by start time: binary search for the cue covering pos,
    // then scan back a little for overlapping/stacked cues.
    var lo = 0;
    var hi = cues.length - 1;
    var lastBefore = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final cue = cues[mid];
      if (pos < cue.start) {
        hi = mid - 1;
      } else if (pos > cue.end) {
        lastBefore = mid;
        lo = mid + 1;
      } else {
        return cue;
      }
    }
    for (var i = lastBefore; i >= 0 && i >= lastBefore - 4; i--) {
      if (cues[i].activeAt(pos)) return cues[i];
    }
    return null;
  }

  static final RegExp _subTimestamp = RegExp(
    r'(?:(\d{1,3}):)?(\d{1,2}):(\d{2})[.,](\d{1,3})\s*-->\s*(?:(\d{1,3}):)?(\d{1,2}):(\d{2})[.,](\d{1,3})',
  );
  static final RegExp _subTags = RegExp(r'<[^>]*>|\{[^}]*\}');
  static final RegExp _subIndexLine = RegExp(r'^\d+$');

  /// Parses SRT and WebVTT (including `mm:ss.mmm` timestamps), strips HTML
  /// and ASS style tags, and returns cues sorted by start time.
  static List<SubtitleCue> parseSubtitles(String raw) {
    final out = <SubtitleCue>[];
    final cleaned = raw.replaceAll('\r', '').replaceAll('\uFEFF', '');
    final blocks = cleaned.split(RegExp(r'\n\s*\n+'));
    for (final b in blocks) {
      final m = _subTimestamp.firstMatch(b);
      if (m == null) continue;
      int h(String? v) => v == null ? 0 : int.parse(v);
      final start = Duration(
        hours: h(m.group(1)),
        minutes: int.parse(m.group(2)!),
        seconds: int.parse(m.group(3)!),
        milliseconds: int.parse(m.group(4)!.padRight(3, '0')),
      );
      final end = Duration(
        hours: h(m.group(5)),
        minutes: int.parse(m.group(6)!),
        seconds: int.parse(m.group(7)!),
        milliseconds: int.parse(m.group(8)!.padRight(3, '0')),
      );
      final text = b
          .split('\n')
          .where((l) {
            final t = l.trim();
            return t.isNotEmpty &&
                !t.contains('-->') &&
                !_subIndexLine.hasMatch(t) &&
                !t.startsWith('WEBVTT') &&
                !t.startsWith('NOTE ') &&
                !t.startsWith('Kind:') &&
                !t.startsWith('Language:');
          })
          .map((l) => l
              .replaceAll(_subTags, '')
              .replaceAll(r'\N', '\n')
              .replaceAll(r'\n', '\n')
              .replaceAll(r'\h', ' ')
              .trim())
          .where((l) => l.isNotEmpty)
          .join('\n')
          .trim();
      if (text.isNotEmpty) out.add(SubtitleCue(start, end, text));
    }
    out.sort((a, b) => a.start.compareTo(b.start));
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

  static const _queueKey = 'player_queue_v1';

  Map<String, dynamic> _queueItemToJson(MediaItem m) => {
        'id': m.id,
        'title': m.title,
        'poster': m.poster,
        'backdrop': m.backdrop,
        'logo': m.logo,
        'type': m.type,
        'subtitle': m.subtitle,
        'description': m.description,
        'streamUrl': m.streamUrl,
        'channelName': m.channelName,
        'channelAvatar': m.channelAvatar,
        'channelId': m.channelId,
        'duration': m.duration,
        'rating': m.rating,
        'views': m.views,
        'uploaded': m.uploaded,
        'trailerId': m.trailerId,
        'source': m.source,
      };

  MediaItem _queueItemFromJson(Map<String, dynamic> j) => MediaItem(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        poster: (j['poster'] ?? '').toString(),
        backdrop: (j['backdrop'] ?? '').toString(),
        logo: (j['logo'] ?? '').toString(),
        type: (j['type'] ?? 'movie').toString(),
        subtitle: (j['subtitle'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        streamUrl: (j['streamUrl'] ?? '').toString(),
        channelName: (j['channelName'] ?? '').toString(),
        channelAvatar: (j['channelAvatar'] ?? '').toString(),
        channelId: (j['channelId'] ?? '').toString(),
        duration: (j['duration'] ?? '').toString(),
        rating: (j['rating'] ?? '').toString(),
        views: (j['views'] ?? '').toString(),
        uploaded: (j['uploaded'] ?? '').toString(),
        trailerId: (j['trailerId'] ?? '').toString(),
        source: (j['source'] ?? '').toString(),
      );

  Future<void> _saveQueue() async {
    try {
      _sp ??= await SharedPreferences.getInstance();
      final data = {
        'index': queueIndex,
        'items': queue.map(_queueItemToJson).toList(),
      };
      await _sp!.setString(_queueKey, jsonEncode(data));
    } catch (_) {}
  }

  Future<void> restoreQueue() async {
    try {
      _sp ??= await SharedPreferences.getInstance();
      final raw = _sp!.getString(_queueKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final items = (decoded['items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => _queueItemFromJson(Map<String, dynamic>.from(e)))
          .toList();
      if (items.isEmpty) return;
      queue = items;
      queueIndex = ((decoded['index'] as num?)?.toInt() ?? 0).clamp(0, items.length - 1);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= queue.length) return;
    if (newIndex < 0 || newIndex > queue.length) return;
    final items = List<MediaItem>.from(queue);
    var target = newIndex;
    if (oldIndex < target) target -= 1;
    final item = items.removeAt(oldIndex);
    items.insert(target.clamp(0, items.length), item);
    // keep current item index stable
    final currentId = (queueIndex >= 0 && queueIndex < queue.length) ? queue[queueIndex].id : null;
    queue = items;
    if (currentId != null) {
      final found = queue.indexWhere((e) => e.id == currentId);
      queueIndex = found >= 0 ? found : queueIndex.clamp(0, queue.length - 1);
    }
    await _saveQueue();
    notifyListeners();
  }

  Future<void> playQueue(List<MediaItem> items, int index, {Map<String, dynamic>? initialData}) async {
    queue = List<MediaItem>.from(items);
    queueIndex = index.clamp(0, items.isEmpty ? 0 : items.length - 1);
    await _saveQueue();
    if (queue.isEmpty) return;
    final media = queue[queueIndex];
    await start(media, loader: () => resolveStreams(media));
  }

  Future<void> playNext() async {
    if (!hasNext) return;
    queueIndex += 1;
    await _saveQueue();
    final media = queue[queueIndex];
    await start(media, loader: () => resolveStreams(media));
  }

  Future<void> playPrevious() async {
    if (!hasPrevious) return;
    queueIndex -= 1;
    await _saveQueue();
    final media = queue[queueIndex];
    await start(media, loader: () => resolveStreams(media));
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
    currentEpisode = null;
    minimized = false;
    switchingSource = false;
    allSourcesFailed = false;
    error = null;
    audioTracks = [];
    audioTrackId = null;
    audioAvailability = AudioTrackAvailability.unknown;
    audioError = null;
    cues = [];
    subtitleLang = '';
    _subtitleOption = null;
    subtitleError = null;
    subtitleLoading = false;
    providerSubtitles = const [];
    extraSubtitles = const [];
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
  final rawLabel = (t.label ?? '').trim();
  final lang = audioLanguageName(t.language);
  var label = rawLabel;
  // Some engines report the raw language code as the label ("eng", "hi").
  if (rawLabel.isNotEmpty && RegExp(r'^[a-zA-Z]{2,3}$').hasMatch(rawLabel)) {
    final mapped = audioLanguageName(rawLabel);
    if (mapped.isNotEmpty) label = mapped;
  }
  if (label.isNotEmpty) {
    // Avoid "English · English" when the label already names the language.
    if (lang.isEmpty || label.toLowerCase() == lang.toLowerCase() || label.toLowerCase().contains(lang.toLowerCase())) {
      return label;
    }
    return '$lang · $label';
  }
  if (lang.isNotEmpty) return lang;
  final codec = (t.codec ?? '').trim();
  if (codec.isNotEmpty) return codec.toUpperCase();
  return 'Audio track';
}

/// Whether the current player engine can list/switch audio tracks.
enum AudioTrackAvailability { unknown, supported, unsupported }
