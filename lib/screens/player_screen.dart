import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import '../models.dart';
import '../player_session.dart';
import '../services/castle.dart';
import '../services/youtube.dart';
import '../services/system_channel.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/stream_picker.dart';

class PlayerScreen extends StatefulWidget {
  final MediaItem? series;
  final EpisodeItem? currentEpisode;
  const PlayerScreen({super.key, this.series, this.currentEpisode});
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  bool _controls = true;
  Timer? _hideTimer;
  bool _locked = false;
  bool _closingExhausted = false;
  _FitMode _fitMode = _FitMode.normal;
  double _zoom = 1;

  String? _bubble;
  IconData? _bubbleIcon;
  Duration? _scrubTarget;
  Duration _scrubStart = Duration.zero;
  double _scrubDx = 0;

  double? _gestureValue;
  String _gestureLabel = '';
  IconData _gestureIcon = Icons.volume_up_rounded;

  bool _longPressBoost = false;
  bool _showRemaining = false;

  Timer? _sleepTimer;
  DateTime? _sleepAt;
  Timer? _nextTimer;
  int _nextCountdown = 0;

  Offset? _lastTap;
  DateTime _lastTapTime = DateTime.fromMillisecondsSinceEpoch(0);

  PlayerSession get session => context.read<PlayerSession>();

  bool get _mobilePlatform => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    if (_mobilePlatform) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    SystemChannel.keepScreenOn(true);
    _scheduleHide();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      session.controller?.addListener(_tick);
      session.addListener(_onSession);
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _sleepTimer?.cancel();
    _nextTimer?.cancel();
    session.controller?.removeListener(_tick);
    session.removeListener(_onSession);
    if (_mobilePlatform) {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    SystemChannel.keepScreenOn(false);
    SystemChannel.setBrightness(0);
    super.dispose();
  }

  void _tick() {
    final c = session.controller;
    if (c == null || !mounted) return;
    final v = c.value;
    if (v.duration > Duration.zero && v.position >= v.duration - const Duration(milliseconds: 400) && widget.series != null) {
      _maybeAutoplayNext();
    }
    if (mounted) setState(() {});
  }

  void _onSession() {
    if (mounted) setState(() {});
  }

  Future<void> _minimizeAndPop() async {
    if (_mobilePlatform) await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    if (session.hasVideo) session.minimize();
    if (mounted) Navigator.of(context).pop();
  }

  void _showKeyboardHelp() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Player shortcuts'),
        content: const SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Space / K  -  play or pause'),
            Text('J / L or Left / Right  -  seek 10 seconds'),
            Text('Up / Down  -  volume'),
            Text('F  -  resize mode'),
            Text('S  -  player menu (quality, audio, subtitles, speed)'),
            Text('P  -  picture in picture'),
            Text(', / .  -  speed down / up'),
            Text('Home / End  -  start / end'),
            Text('Esc  -  close player'),
            Text('Tab / Shift+Tab  -  move between controls'),
            SizedBox(height: 8),
            Text('Press ? anytime to show this again.', style: TextStyle(fontSize: 11)),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_controls) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    _scheduleHide();
  }

  void _bubbleFor(String text, IconData icon) {
    setState(() {
      _bubble = text;
      _bubbleIcon = icon;
    });
    Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() {
        _bubble = null;
        _bubbleIcon = null;
      });
    });
  }

  void _doubleTap(TapDownDetails details, Size size) {
    if (_locked) return;
    final now = DateTime.now();
    final pos = details.localPosition;
    if (_lastTap != null && now.difference(_lastTapTime) < const Duration(milliseconds: 320) && (_lastTap! - pos).distance < 90) {
      if (pos.dx < size.width * .35) {
        session.seekBy(-10);
        _bubbleFor('-10s', Icons.replay_10_rounded);
      } else if (pos.dx > size.width * .65) {
        session.seekBy(10);
        _bubbleFor('+10s', Icons.forward_10_rounded);
      } else {
        session.togglePlay();
        _bubbleFor(session.controller?.value.isPlaying == true ? 'Play' : 'Pause', Icons.play_arrow_rounded);
      }
      _lastTap = null;
      return;
    }
    _lastTap = pos;
    _lastTapTime = now;
    Timer(const Duration(milliseconds: 330), () {
      if (mounted && _lastTap != null) {
        _toggleControls();
        _lastTap = null;
      }
    });
  }

  Future<void> _openSheet() async {
    final c = session.controller;
    if (c == null) return;
    final subs = session.item != null && session.item!.isMovieLike
        ? await CastleService.subtitles(session.item!, episode: widget.currentEpisode)
        : <SubtitleOption>[];
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sheetCtx) => _PlayerSheet(
        session: session,
        subtitles: subs,
        onSleep: _setSleep,
        onPip: _pip,
        onCast: _cast,
        onFit: () => setState(() => _fitMode = _fitMode.next),
      ),
    );
    _scheduleHide();
  }

  void _setSleep(int? minutes) {
    _sleepTimer?.cancel();
    if (minutes == null) {
      _sleepAt = null;
      return;
    }
    _sleepAt = DateTime.now().add(Duration(minutes: minutes));
    _sleepTimer = Timer(Duration(minutes: minutes), () {
      session.controller?.pause();
      setState(() => _sleepAt = null);
    });
    setState(() {});
  }

  Future<void> _pip() async {
    await SystemChannel.enterPip();
  }

  void _cast() {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No cast devices found on this network.')));
  }

  Future<void> _maybeAutoplayNext() async {
    if (_nextTimer != null) return;
    final series = widget.series;
    if (series == null) return;
    final eps = series.episodes;
    final idx = eps.indexWhere((e) => e.season == widget.currentEpisode?.season && e.episode == widget.currentEpisode?.episode);
    if (idx < 0 || idx + 1 >= eps.length) return;
    final next = eps[idx + 1];
    _nextCountdown = 5;
    setState(() {});
    _nextTimer = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _nextCountdown--);
      if (_nextCountdown <= 0) {
        t.cancel();
        _nextTimer = null;
        final streams = await CastleService.streams(series, episode: next);
        if (streams.isEmpty || !mounted) return;
        await session.open(series, streams.first.url, headers: streams.first.headers, qualities: streams);
        setState(() {});
      }
    });
  }

  Future<void> _openEpisodes() async {
    final series = widget.series;
    if (series == null) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * .7,
          child: ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: series.episodes.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final ep = series.episodes[i];
              final active = ep.season == widget.currentEpisode?.season && ep.episode == widget.currentEpisode?.episode;
              return ListTile(
                selected: active,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(width: 84, height: 48, child: NetImage(ep.thumbnail, fallback: Icons.play_circle_outline)),
                ),
                title: Text('S${ep.season} E${ep.episode} • ${ep.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text(ep.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                trailing: active ? const Icon(Icons.equalizer_rounded, size: 18) : const Icon(Icons.play_arrow_rounded, size: 18),
                onTap: () async {
                  Navigator.pop(ctx);
                  final streams = await CastleService.streams(series, episode: ep);
                  if (streams.isEmpty || !mounted) return;
                  await session.open(series, streams.first.url, headers: streams.first.headers, qualities: streams);
                  setState(() {});
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _openComments() async {
    final id = session.item?.id ?? '';
    if (id.isEmpty) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _YoutubeSheet(
        title: 'Comments',
        load: () async {
          final comments = await YoutubeService.comments(id);
          if (comments.isEmpty) return [const ListTile(title: Text('No comments loaded.'))];
          return [
            for (final c in comments)
              ListTile(
                leading: CircleAvatar(child: Text(c.author.isEmpty ? '?' : c.author[0].toUpperCase())),
                title: Text(c.author, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.text, style: const TextStyle(fontSize: 12.5)),
                  const SizedBox(height: 4),
                  Text('${c.publishedTime}  ?  ${c.likeCount} likes  ?  ${c.replyCount} replies', style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
                ]),
              ),
          ];
        },
      ),
    );
  }

  Future<void> _openUpNext() async {
    final id = session.item?.id ?? '';
    if (id.isEmpty) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _YoutubeSheet(
        title: 'Up next',
        load: () async {
          final related = await YoutubeService.related(id);
          if (related.isEmpty) return [const ListTile(title: Text('Nothing to recommend.'))];
          return [
            for (final m in related.take(30))
              ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(width: 96, height: 54, child: NetImage(m.poster, fallback: Icons.play_circle_outline)),
                ),
                title: Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                subtitle: Text(m.channelName, style: const TextStyle(fontSize: 10.5)),
                onTap: () {
                  Navigator.pop(ctx);
                  session.openMedia(m);
                },
              ),
          ];
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<PlayerSession>();
    if (!session.allSourcesFailed) {
      _closingExhausted = false;
    } else if (!_closingExhausted) {
      _closingExhausted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No working source found. Closing player.')));
        Navigator.of(context).pop();
      });
    }
    final c = session.controller;
    final size = MediaQuery.of(context).size;
    final value = c?.value;
    final pos = _scrubTarget ?? value?.position ?? Duration.zero;
    final dur = value?.duration ?? Duration.zero;
    final cue = session.activeCue();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _minimizeAndPop();
      },
      child: Focus(
        autofocus: true,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.space): session.togglePlay,
            const SingleActivator(LogicalKeyboardKey.keyK): session.togglePlay,
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () => session.seekBy(-10),
            const SingleActivator(LogicalKeyboardKey.keyJ): () => session.seekBy(-10),
            const SingleActivator(LogicalKeyboardKey.arrowRight): () => session.seekBy(10),
            const SingleActivator(LogicalKeyboardKey.keyL): () => session.seekBy(10),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () {
              _volumeVal = (_volumeVal + .05).clamp(0.0, 1.0);
              SystemChannel.setVolume(_volumeVal);
              setState(() {});
            },
            const SingleActivator(LogicalKeyboardKey.arrowDown): () {
              _volumeVal = (_volumeVal - .05).clamp(0.0, 1.0);
              SystemChannel.setVolume(_volumeVal);
              setState(() {});
            },
            const SingleActivator(LogicalKeyboardKey.keyF): () => setState(() => _fitMode = _fitMode.next),
            const SingleActivator(LogicalKeyboardKey.keyS): _openSheet,
            const SingleActivator(LogicalKeyboardKey.keyI, control: true): _openSheet,
            const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () => session.seekBy(-30),
            const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () => session.seekBy(30),
            const SingleActivator(LogicalKeyboardKey.keyP): _pip,
            const SingleActivator(LogicalKeyboardKey.escape): _minimizeAndPop,
            const SingleActivator(LogicalKeyboardKey.comma): () => session.setSpeed((session.speed - .25).clamp(.5, 2.0)),
            const SingleActivator(LogicalKeyboardKey.period): () => session.setSpeed((session.speed + .25).clamp(.5, 2.0)),
            const SingleActivator(LogicalKeyboardKey.home): () => session.seekTo(Duration.zero),
            const SingleActivator(LogicalKeyboardKey.end): () {
              final d = session.controller?.value.duration;
              if (d != null) session.seekTo(d);
            },
            const SingleActivator(LogicalKeyboardKey.slash, shift: true): _showKeyboardHelp,
          },
          child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _doubleTap(d, size),
            onLongPressStart: (_) {
              if (_locked || c == null) return;
              setState(() => _longPressBoost = true);
              c.setPlaybackSpeed(2);
              HapticFeedback.mediumImpact();
            },
            onLongPressEnd: (_) {
              if (!_longPressBoost) return;
              setState(() => _longPressBoost = false);
              c?.setPlaybackSpeed(session.speed);
            },
            onHorizontalDragStart: (d) {
              if (_locked || c == null) return;
              _scrubStart = c.value.position;
              _scrubDx = 0;
              setState(() => _scrubTarget = _scrubStart);
            },
            onHorizontalDragUpdate: (d) {
              if (_locked || c == null || _scrubTarget == null) return;
              _scrubDx += d.delta.dx;
              final delta = Duration(milliseconds: (_scrubDx / size.width * dur.inMilliseconds * 1.2).round());
              var t = _scrubStart + delta;
              if (t < Duration.zero) t = Duration.zero;
              if (t > dur) t = dur;
              setState(() => _scrubTarget = t);
            },
            onHorizontalDragEnd: (_) {
              if (_scrubTarget != null) {
                c?.seekTo(_scrubTarget!);
                HapticFeedback.selectionClick();
              }
              setState(() => _scrubTarget = null);
            },
            onVerticalDragStart: (d) {
              if (_locked) return;
              _adjustingBrightness = d.localPosition.dx < size.width / 2;
              setState(() {
                _gestureValue = _adjustingBrightness ? _brightVal : _volumeVal;
                _gestureLabel = _adjustingBrightness
                    ? 'Brightness ${(_brightVal * 100).round()}%'
                    : 'Volume ${(_volumeVal * 100).round()}%';
                _gestureIcon = _adjustingBrightness ? Icons.brightness_6_rounded : (_volumeVal == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded);
              });
            },
            onVerticalDragUpdate: (d) {
              if (_locked || _gestureValue == null) return;
              final current = _adjustingBrightness ? _brightVal : _volumeVal;
              final next = (current - d.delta.dy / (size.height * .6)).clamp(0.0, 1.0);
              if (_adjustingBrightness) {
                _brightVal = next;
                SystemChannel.setBrightness(next);
              } else {
                _volumeVal = next;
                SystemChannel.setVolume(next);
              }
              setState(() {
                _gestureValue = next;
                _gestureLabel = _adjustingBrightness ? 'Brightness ${(next * 100).round()}%' : 'Volume ${(next * 100).round()}%';
                _gestureIcon = _adjustingBrightness ? Icons.brightness_6_rounded : (next == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded);
              });
            },
            onVerticalDragEnd: (_) {
              Timer(const Duration(milliseconds: 700), () {
                if (mounted) setState(() => _gestureValue = null);
              });
            },
            child: Stack(fit: StackFit.expand, children: [
              if (value != null && value.isInitialized)
                GestureDetector(
                  onScaleStart: (_) => _zoom = 1,
                  onScaleUpdate: (d) => setState(() => _zoom = d.scale.clamp(1.0, 3.0)),
                  child: Transform.scale(
                    scale: _zoom,
                    child: FittedBox(
                      fit: _fitMode.box,
                      child: SizedBox(
                        width: value.size.width > 0 ? value.size.width : 1920,
                        height: value.size.height > 0 ? value.size.height : 1080,
                        child: VideoPlayer(c!),
                      ),
                    ),
                  ),
                )
              else
                _loadingFrame(session),
              if (cue != null && !_locked)
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: _controls ? 120 : 42,
                  child: Center(
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: session.subtitleBackground ? 8 : 0, vertical: session.subtitleBackground ? 3 : 0),
                      decoration: BoxDecoration(
                        color: session.subtitleBackground ? Colors.black.withValues(alpha: .62) : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        cue.text,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: session.subtitleSize, color: session.subtitleColor, fontWeight: FontWeight.w600, shadows: const [Shadow(color: Colors.black, blurRadius: 4)]),
                      ),
                    ),
                  ),
                ),
              if (_bubble != null)
                Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: .6, end: 1.2),
                      duration: const Duration(milliseconds: 350),
                      builder: (_, v, child) => Transform.scale(scale: v, child: child),
                      child: Icon(_bubbleIcon ?? Icons.play_arrow_rounded, size: 64, color: Colors.white.withValues(alpha: .9), shadows: const [Shadow(color: Colors.black54, blurRadius: 16)]),
                    ),
                    Text(_bubble!, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  ]),
                ),
              if (_longPressBoost)
                Positioned(top: 90, left: 0, right: 0, child: Center(child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(999)),
                  child: const Text('2x ▶▶', style: TextStyle(fontWeight: FontWeight.w800)),
                ))),
              if (_gestureValue != null)
                Center(child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(999)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(_gestureIcon, size: 18),
                    const SizedBox(width: 8),
                    Text(_gestureLabel, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                  ]),
                )),
              if (_scrubTarget != null)
                Positioned(
                  top: size.height * .18,
                  left: size.width * .3,
                  right: size.width * .3,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                    child: Text('${_fmt(_scrubTarget!)} / ${_fmt(dur)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                  ),
                ),
            ]),
          ),
          // Controls overlay
          AnimatedOpacity(
            opacity: _controls && !_locked ? 1 : 0,
            duration: const Duration(milliseconds: 220),
            child: IgnorePointer(
              ignoring: !_controls || _locked,
              child: Column(children: [
                Container(
                  padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 4, left: 6, right: 10, bottom: 10),
                  decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withValues(alpha: .7), Colors.transparent])),
                  child: Row(children: [
                    IconButton(icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30), onPressed: _minimizeAndPop),
                    Expanded(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 500),
                        builder: (_, v, child) => Opacity(opacity: v, child: child),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(session.item?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                          Text(
                            [session.item?.subtitle ?? '', widget.currentEpisode != null ? 'S${widget.currentEpisode!.season}E${widget.currentEpisode!.episode}' : ''].where((e) => e.isNotEmpty).join(' ? '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppColors.muted, fontSize: 11),
                          ),
                        ]),
                      ),
                    ),
                    IconButton(icon: const Icon(Icons.cast_rounded), onPressed: _cast),
                    IconButton(icon: Icon(session.speed != 1 ? Icons.speed_rounded : Icons.more_vert_rounded), onPressed: _openSheet),
                  ]),
                ),
                const Spacer(),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IconButton(iconSize: 30, icon: const Icon(Icons.replay_10_rounded), onPressed: () => session.seekBy(-10)),
                  const SizedBox(width: 24),
                  _MorphPlayButton(
                    playing: value?.isPlaying ?? false,
                    onTap: () {
                      session.togglePlay();
                      HapticFeedback.lightImpact();
                      _scheduleHide();
                    },
                  ),
                  const SizedBox(width: 24),
                  IconButton(iconSize: 30, icon: const Icon(Icons.forward_10_rounded), onPressed: () => session.seekBy(10)),
                ]),
                const Spacer(),
                Container(
                  padding: EdgeInsets.fromLTRB(10, 10, 10, MediaQuery.of(context).padding.bottom + 6),
                  decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black.withValues(alpha: .85), Colors.transparent])),
                  child: Column(children: [
                    if (session.resumePrompt)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: GestureDetector(
                            onTap: session.applyResume,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(999)),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                const Icon(Icons.history, size: 14),
                                const SizedBox(width: 6),
                                Text('Continue from ${_fmt(session.resumePosition)}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                                const SizedBox(width: 8),
                                GestureDetector(onTap: session.dismissResume, child: const Icon(Icons.close, size: 14)),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    _SeekBar(
                      position: pos,
                      duration: dur,
                      buffered: value?.buffered ?? const [],
                      onChanged: (d) => setState(() => _scrubTarget = d),
                      onChangeEnd: (d) async {
                        final ok = await session.seekWithFailover(d);
                        if (!ok && mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("This stream can't jump to that timestamp.")));
                        }
                        if (mounted) setState(() => _scrubTarget = null);
                        _scheduleHide();
                      },
                    ),
                    Row(children: [
                      GestureDetector(
                        onTap: () => setState(() => _showRemaining = !_showRemaining),
                        child: Text(_showRemaining ? '-${_fmt(dur - pos)}' : _fmt(pos), style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                      ),
                      const SizedBox(width: 8),
                      Text('/ ${_fmt(dur)}', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                      const Spacer(),
                      if (pos < const Duration(seconds: 90))
                        TextButton.icon(
                          onPressed: () async {
                            final ok = await session.seekWithFailover(const Duration(seconds: 90));
                            if (!ok && mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("This stream can't skip intro right now.")));
                            }
                          },
                          icon: const Icon(Icons.skip_next_rounded, size: 16),
                          label: const Text('Skip intro', style: TextStyle(fontSize: 11.5)),
                        ),
                      if (widget.series != null)
                        TextButton.icon(
                          onPressed: _openEpisodes,
                          icon: const Icon(Icons.list_rounded, size: 16),
                          label: const Text('Episodes', style: TextStyle(fontSize: 11.5)),
                        ),
                      if (session.item?.type == 'youtube') ...[
                        TextButton.icon(
                          onPressed: _openComments,
                          icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                          label: const Text('Comments', style: TextStyle(fontSize: 11.5)),
                        ),
                        TextButton.icon(
                          onPressed: _openUpNext,
                          icon: const Icon(Icons.playlist_play_rounded, size: 16),
                          label: const Text('Up next', style: TextStyle(fontSize: 11.5)),
                        ),
                      ],
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(_fitMode.icon, size: 19),
                        tooltip: _fitMode.label,
                        onPressed: () => setState(() => _fitMode = _fitMode.next),
                      ),
                      IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.lock_outline_rounded, size: 19), onPressed: () => setState(() {
                        _locked = true;
                        _controls = false;
                      })),
                    ]),
                  ]),
                ),
              ]),
            ),
          ),
          if (_locked)
            Positioned(
              right: 12,
              bottom: MediaQuery.of(context).padding.bottom + 14,
              child: IconButton.filledTonal(icon: const Icon(Icons.lock_open_rounded), onPressed: () => setState(() {
                _locked = false;
                _controls = true;
                _scheduleHide();
              })),
            ),
          if (_nextTimer != null)
            Positioned(
              right: 16,
              bottom: 90,
              child: Material(
                color: AppColors.surface2,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.skip_next_rounded),
                    const SizedBox(width: 8),
                    Text('Next episode in $_nextCountdown s'),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () {
                        _nextTimer?.cancel();
                        _nextTimer = null;
                        setState(() {});
                      },
                      child: const Icon(Icons.close, size: 16),
                    ),
                  ]),
                ),
              ),
            ),
          if (_sleepAt != null)
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              right: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(999)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.bedtime_outlined, size: 13),
                  const SizedBox(width: 5),
                  Text('Sleep ${_sleepAt!.difference(DateTime.now()).inMinutes + 1}m', style: const TextStyle(fontSize: 10.5)),
                ]),
              ),
            ),
        ]),
      ),
        ),
      ),
    );
  }

  double _brightVal = .5;
  double _volumeVal = .5;
  bool _adjustingBrightness = true;

  Widget _loadingFrame(PlayerSession session) {
    return Stack(fit: StackFit.expand, children: [
      if (session.item?.poster.isNotEmpty == true)
        ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: NetImage(session.item!.poster, fit: BoxFit.cover),
        ),
      Container(color: Colors.black45),
      Center(
        child: session.error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.error_outline, size: 48, color: AppColors.muted),
                  const SizedBox(height: 10),
                  Text('Playback failed.\n${session.error}', textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
                ]),
              )
            : const CircularProgressIndicator(),
      ),
      if (session.switchingSource)
        Positioned(
          top: MediaQuery.of(context).padding.top + 16,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .65), borderRadius: BorderRadius.circular(99)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 8),
                Text('Source failed - switching?', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        ),
      if (session.error != null)
        Positioned(
          left: 24,
          right: 24,
          bottom: 90,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            OutlinedButton.icon(
              onPressed: () {
                session.error = null;
                session.bump();
                session.controller?.play();
              },
              icon: const Icon(Icons.refresh, size: 17),
              label: const Text('Retry'),
            ),
            if (session.streams.isNotEmpty) ...[
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: _switchSource,
                icon: const Icon(Icons.swap_horiz, size: 17),
                label: const Text('Switch source'),
              ),
            ],
          ]),
        ),
    ]);
  }

  Future<void> _switchSource() async {
    final s = context.read<PlayerSession>();
    await showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StreamPickerSheet(
        title: 'Switch source',
        direct: s.streams,
        onPick: (option, all) async {
          Navigator.pop(ctx);
          final idx = all.indexOf(option);
          if (idx >= 0) await s.switchStream(idx);
        },
      ),
    );
  }

  String _fmt(Duration d) {
    if (d < Duration.zero) d = Duration.zero;
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
  }
}

class _MorphPlayButton extends StatelessWidget {
  final bool playing;
  final VoidCallback onTap;
  const _MorphPlayButton({required this.playing, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutBack,
        width: 74,
        height: 74,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .92),
          borderRadius: BorderRadius.circular(playing ? 22 : 999),
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
          child: Icon(
            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            key: ValueKey(playing),
            size: 40,
            color: Colors.black,
          ),
        ),
      ),
    );
  }
}

class _SeekBar extends StatelessWidget {
  final Duration position;
  final Duration duration;
  final List<DurationRange> buffered;
  final ValueChanged<Duration> onChanged;
  final ValueChanged<Duration> onChangeEnd;
  const _SeekBar({required this.position, required this.duration, required this.buffered, required this.onChanged, required this.onChangeEnd});

  @override
  Widget build(BuildContext context) {
    final max = duration.inMilliseconds.toDouble().clamp(1.0, double.infinity).toDouble();
    final val = position.inMilliseconds.toDouble().clamp(0.0, max).toDouble();
    return SizedBox(
      height: 32,
      child: LayoutBuilder(builder: (ctx, box) {
        return Stack(alignment: Alignment.center, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: CustomPaint(
              size: Size(box.maxWidth - 28, 4),
              painter: _BufferedPainter(buffered: buffered, duration: duration, played: position),
            ),
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              activeTrackColor: AppColors.accent,
              inactiveTrackColor: Colors.white12,
              thumbColor: AppColors.accent,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
              trackShape: const RoundedRectSliderTrackShape(),
            ),
            child: Slider(
              value: val,
              max: max,
              onChanged: (v) => onChanged(Duration(milliseconds: v.round())),
              onChangeEnd: (v) => onChangeEnd(Duration(milliseconds: v.round())),
            ),
          ),
        ]);
      }),
    );
  }
}

class _BufferedPainter extends CustomPainter {
  final List<DurationRange> buffered;
  final Duration duration;
  final Duration played;
  _BufferedPainter({required this.buffered, required this.duration, required this.played});
  @override
  void paint(Canvas canvas, Size size) {
    if (duration.inMilliseconds <= 0) return;
    final paint = Paint()..color = Colors.white.withValues(alpha: .32);
    for (final range in buffered) {
      final start = range.start.inMilliseconds / duration.inMilliseconds * size.width;
      final end = range.end.inMilliseconds / duration.inMilliseconds * size.width;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(start, 1, end, size.height - 1), const Radius.circular(2)), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BufferedPainter old) => old.buffered != buffered || old.played != played;
}

class _PlayerSheet extends StatefulWidget {
  final PlayerSession session;
  final List<SubtitleOption> subtitles;
  final void Function(int?) onSleep;
  final VoidCallback onPip;
  final VoidCallback onCast;
  final VoidCallback onFit;
  const _PlayerSheet({required this.session, required this.subtitles, required this.onSleep, required this.onPip, required this.onCast, required this.onFit});
  @override
  State<_PlayerSheet> createState() => _PlayerSheetState();
}

class _PlayerSheetState extends State<_PlayerSheet> {
  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        children: [
          _title('Playback speed'),
          Wrap(spacing: 8, children: [
            for (final v in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
              ChoiceChip(label: Text('${v}x'), selected: s.speed == v, onSelected: (_) {
                s.setSpeed(v);
                setState(() {});
              }),
          ]),
          if (s.streams.isNotEmpty) ...[
            _title('Quality'),
            for (var i = 0; i < s.streams.length; i++)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(s.streamIndex == i ? Icons.radio_button_checked : Icons.radio_button_off, size: 18),
                title: Text(s.streams[i].label.isEmpty ? 'Stream ${i + 1}' : s.streams[i].label, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () async {
                  await s.switchStream(i);
                  if (mounted) setState(() {});
                },
              ),
          ],
          if (s.audioTracks.isNotEmpty) ...[
            _title('Audio'),
            for (final a in s.audioTracks)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(s.audioTrackId == a.id ? Icons.radio_button_checked : Icons.radio_button_off, size: 18),
                title: Text((a.label ?? '').isEmpty ? (a.language ?? 'Track') : a.label!, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () async {
                  await s.selectAudioTrack(a.id);
                  if (mounted) setState(() {});
                },
              ),
          ],
          _title('Subtitles'),
          if (widget.subtitles.isEmpty)
            const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('No subtitles available for this title.', style: TextStyle(color: AppColors.muted, fontSize: 12)))
          else
            Wrap(spacing: 8, runSpacing: 6, children: [
              ChoiceChip(label: const Text('Off'), selected: s.subtitleLang.isEmpty, onSelected: (_) {
                s.clearSubtitle();
                setState(() {});
              }),
              for (final sub in widget.subtitles)
                ChoiceChip(label: Text(sub.lang), selected: s.subtitleLang == sub.lang, onSelected: (_) async {
                  await s.loadSubtitle(sub);
                  if (mounted) setState(() {});
                }),
            ]),
          if (s.cues.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(children: [
              const Text('Size', style: TextStyle(fontSize: 12)),
              Expanded(child: Slider(value: s.subtitleSize, min: 10, max: 26, onChanged: (v) { s.subtitleSize = v; s.bump(); setState(() {}); })),
              const Text('Color', style: TextStyle(fontSize: 12)),
              const SizedBox(width: 6),
              for (final color in [Colors.white, Colors.yellow, Colors.cyanAccent])
                GestureDetector(
                  onTap: () { s.subtitleColor = color; s.bump(); setState(() {}); },
                  child: Container(margin: const EdgeInsets.symmetric(horizontal: 3), width: 18, height: 18, decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: s.subtitleColor == color ? Border.all(color: Colors.white, width: 2) : null)),
                ),
            ]),
            Row(children: [
              const Text('Offset', style: TextStyle(fontSize: 12)),
              IconButton(icon: const Icon(Icons.remove, size: 16), onPressed: () { s.captionOffset -= const Duration(milliseconds: 250); s.bump(); setState(() {}); }),
              Text('${s.captionOffset.inMilliseconds}ms', style: const TextStyle(fontSize: 11)),
              IconButton(icon: const Icon(Icons.add, size: 16), onPressed: () { s.captionOffset += const Duration(milliseconds: 250); s.bump(); setState(() {}); }),
              const Spacer(),
              Switch(value: s.subtitleBackground, onChanged: (v) { s.subtitleBackground = v; s.bump(); setState(() {}); }),
              const Text('BG', style: TextStyle(fontSize: 11)),
            ]),
          ],
          _title('More'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            ActionChip(avatar: const Icon(Icons.aspect_ratio, size: 16), label: const Text('Fit / Fill'), onPressed: widget.onFit),
            ActionChip(avatar: const Icon(Icons.picture_in_picture_alt_outlined, size: 16), label: const Text('Picture-in-picture'), onPressed: widget.onPip),
            ActionChip(avatar: const Icon(Icons.cast, size: 16), label: const Text('Cast'), onPressed: widget.onCast),
            ActionChip(avatar: const Icon(Icons.bedtime_outlined, size: 16), label: const Text('Sleep 15m'), onPressed: () => widget.onSleep(15)),
            ActionChip(avatar: const Icon(Icons.bedtime_outlined, size: 16), label: const Text('Sleep 30m'), onPressed: () => widget.onSleep(30)),
            ActionChip(avatar: const Icon(Icons.close, size: 16), label: const Text('Cancel sleep'), onPressed: () => widget.onSleep(null)),
          ]),
        ],
      ),
    );
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
      );
}


enum _FitMode {
  normal,
  zoom,
  fit;

  BoxFit get box => switch (this) {
        _FitMode.normal => BoxFit.contain,
        _FitMode.zoom => BoxFit.cover,
        _FitMode.fit => BoxFit.fitWidth,
      };

  IconData get icon => switch (this) {
        _FitMode.normal => Icons.aspect_ratio_rounded,
        _FitMode.zoom => Icons.zoom_out_map_rounded,
        _FitMode.fit => Icons.fit_screen_rounded,
      };

  String get label => switch (this) {
        _FitMode.normal => 'Resize: Normal',
        _FitMode.zoom => 'Resize: Zoom',
        _FitMode.fit => 'Resize: Fit to screen',
      };

  _FitMode get next => _FitMode.values[(index + 1) % _FitMode.values.length];
}


/// A bottom sheet that loads its content on open.
class _YoutubeSheet extends StatefulWidget {
  final String title;
  final Future<List<Widget>> Function() load;
  const _YoutubeSheet({required this.title, required this.load});

  @override
  State<_YoutubeSheet> createState() => _YoutubeSheetState();
}

class _YoutubeSheetState extends State<_YoutubeSheet> {
  late final Future<List<Widget>> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Row(children: [
              Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const Spacer(),
              IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
            ]),
          ),
          Expanded(
            child: FutureBuilder<List<Widget>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return Center(child: Text('Could not load. ${snap.error}', textAlign: TextAlign.center));
                }
                final children = snap.data ?? const <Widget>[];
                return ListView(children: children);
              },
            ),
          ),
        ]),
      ),
    );
  }
}
