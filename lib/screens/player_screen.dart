import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models.dart';
import '../desktop/desktop_window.dart';
import '../player/seek_bar.dart';
import '../player_session.dart';
import '../services/playback_resolver.dart';
import '../design/ui_settings.dart';
import '../services/castle.dart';
import '../services/youtube.dart';
import '../services/system_channel.dart';
import '../theme.dart';
import '../utils/chapters.dart';
import '../widgets/common.dart';
import '../widgets/stream_picker.dart';

class PlayerScreen extends StatefulWidget {
  final MediaItem? series;
  final EpisodeItem? currentEpisode;
  const PlayerScreen({super.key, this.series, this.currentEpisode});
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with WidgetsBindingObserver {
  bool _controls = true;

  int get _seekSeconds {
    try { return context.read<UiSettings>().seekSeconds; } catch (_) { return 10; }
  }
  Timer? _hideTimer;
  bool _locked = false;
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
  double? _speedBeforeBoost;
  bool _showRemaining = false;

  /// Raw touch bookkeeping for pinch zoom and the two-finger play/pause tap.
  final Map<int, Offset> _touchPoints = {};
  double? _pinchStartDistance;
  double _pinchStartZoom = 1;
  Offset? _twoFingerStart;
  DateTime _twoFingerDownAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _twoFingerTap = false;
  bool _pipAspectSynced = false;

  Timer? _sleepTimer;
  DateTime? _sleepAt;
  Timer? _nextTimer;
  int _nextCountdown = 0;

  Offset? _lastTap;
  DateTime _lastTapTime = DateTime.fromMillisecondsSinceEpoch(0);

  /// Root focus for the player. It sits *inside* [CallbackShortcuts] so key
  /// events bubble up to the shortcut bindings; refocus it after dialogs.
  final FocusNode _playerFocus = FocusNode(debugLabel: 'player');
  late final Map<ShortcutActivator, VoidCallback> _shortcutBindings;
  bool _hovering = false;
  bool _completionLatched = false;
  bool _showBuffering = false;
  Timer? _bufferingTimer;

  PlayerSession get session => context.read<PlayerSession>();

  bool get _mobilePlatform => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    if (_mobilePlatform) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    SystemChannel.keepScreenOn(true);
    if (Platform.isAndroid) SystemChannel.setPipEnabled(true);
    _shortcutBindings = _bindings();
    WidgetsBinding.instance.addObserver(this);
    SystemChannel.pipMode.addListener(_onPipMode);
    _scheduleHide();
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      session.playbackTicker.addListener(_tick);
      session.addListener(_onSession);
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    _hideTimer?.cancel();
    if (!_mobilePlatform && DesktopWindow.fullScreen.value) {
      DesktopWindow.toggleFullScreen();
    }
    _sleepTimer?.cancel();
    _nextTimer?.cancel();
    _bufferingTimer?.cancel();
    _playerFocus.dispose();
    WidgetsBinding.instance.removeObserver(this);
    SystemChannel.pipMode.removeListener(_onPipMode);
    session.playbackTicker.removeListener(_tick);
    session.removeListener(_onSession);
    if (_mobilePlatform) {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    SystemChannel.keepScreenOn(false);
    SystemChannel.setBrightness(0);
    if (Platform.isAndroid) SystemChannel.setPipEnabled(false);
    super.dispose();
  }

  /// F11 is handled globally so it also works while a bottom sheet or dialog
  /// has focus (route-local shortcuts do not fire for covered routes).
  bool _handleGlobalKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey == LogicalKeyboardKey.f11 && !_mobilePlatform) {
      DesktopWindow.toggleFullScreen();
      return true;
    }
    return false;
  }

  void _tick() {
    if (!mounted || !session.hasVideo) return;
    final position = session.position;
    final duration = session.duration;
    final nearEnd = duration > Duration.zero &&
        position >= duration - const Duration(milliseconds: 400);
    if (!nearEnd) _completionLatched = false;
    if (nearEnd &&
        !_completionLatched &&
        (session.series != null || widget.series != null)) {
      _completionLatched = true;
      _maybeAutoplayNext();
    }
    _updateBuffering();
    if (mounted) setState(() {});
  }

  /// Shows a spinner only when buffering lasts longer than ~350 ms, so brief
  /// network hiccups do not flash an indicator.
  void _updateBuffering() {
    final buffering = session.hasVideo && session.isBuffering;
    if (buffering) {
      if (_showBuffering || _bufferingTimer != null) return;
      _bufferingTimer = Timer(const Duration(milliseconds: 350), () {
        _bufferingTimer = null;
        if (mounted && session.hasVideo && session.isBuffering) {
          setState(() => _showBuffering = true);
        }
      });
    } else {
      _bufferingTimer?.cancel();
      _bufferingTimer = null;
      if (_showBuffering && mounted) {
        setState(() => _showBuffering = false);
      } else {
        _showBuffering = false;
      }
    }
  }

  void _onSession() {
    if (session.allSourcesFailed || session.error != null) {
      _nextTimer?.cancel();
      _nextTimer = null;
    }
    if (session.hasVideo) _completionLatched = false;
    _updateBuffering();
    if (mounted) setState(() {});
    // Give Android the real video shape for the PiP window once it is known.
    if (Platform.isAndroid && !_pipAspectSynced && session.hasVideo) {
      _pipAspectSynced = true;
      SystemChannel.setPipEnabled(true, aspectRatio: session.aspectRatio);
    }
  }

  /// The PiP window has no controls to show: hiding them keeps the crop clean
  /// and restores them when the user returns to the full activity.
  void _onPipMode() {
    if (!mounted) return;
    if (SystemChannel.pipMode.value) {
      _hideTimer?.cancel();
      setState(() => _controls = false);
    } else {
      setState(() => _controls = true);
      _scheduleHide();
    }
  }

  /// Coming back from PiP (or from the home screen) re-arms auto-enter, which
  /// the explicit PiP button had to switch off.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !kIsWeb &&
        Platform.isAndroid &&
        mounted &&
        session.hasVideo) {
      SystemChannel.setPipEnabled(true, aspectRatio: session.aspectRatio);
    }
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final keys = HardwareKeyboard.instance;
    final dx = event.scrollDelta.dx;
    final dy = event.scrollDelta.dy;
    if (keys.isControlPressed) {
      setState(
        () => _zoom = (_zoom - dy * .002).clamp(1.0, 3.0),
      );
      _bubbleFor('Zoom ${(_zoom * 100).round()}%', Icons.zoom_in_rounded);
    } else if (keys.isShiftPressed) {
      session.seekBy(dy > 0 ? -5 : 5);
      _bubbleFor(
        dy > 0 ? '-5s' : '+5s',
        dy > 0 ? Icons.replay_5_rounded : Icons.forward_5_rounded,
      );
    } else if (dx.abs() > dy.abs()) {
      // Two-finger horizontal scroll on a trackpad scrubs the timeline.
      _trackpadSeek(dx);
    } else {
      final next = (session.volume - dy * .001).clamp(
        0.0,
        1.0,
      );
      session.setVolume(next);
      _bubbleFor(
        'Volume ${(next * 100).round()}%',
        next == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
      );
    }
  }

  double _trackSeekAccum = 0;

  /// Turns a two-finger horizontal trackpad gesture into 5 s seeks, one step
  /// per [step] logical pixels so a slow swipe does not fly through the video.
  void _trackpadSeek(double dx) {
    if (_locked || !session.hasVideo || dx == 0) return;
    _trackSeekAccum += dx;
    const step = 48.0;
    final steps = (_trackSeekAccum / step).truncate();
    if (steps == 0) return;
    _trackSeekAccum -= steps * step;
    final seconds = (steps * 5).clamp(-30, 30);
    if (seconds == 0) return;
    session.seekBy(seconds);
    _bubbleFor(
      seconds > 0 ? '+${seconds}s' : '${seconds}s',
      seconds > 0 ? Icons.forward_5_rounded : Icons.replay_5_rounded,
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch) return;
    _touchPoints[event.pointer] = event.position;
    if (_touchPoints.length != 2) return;
    final points = _touchPoints.values.toList();
    _pinchStartDistance = (points[0] - points[1]).distance;
    _pinchStartZoom = _zoom;
    _twoFingerStart = (points[0] + points[1]) / 2;
    _twoFingerDownAt = DateTime.now();
    _twoFingerTap = true;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_touchPoints.containsKey(event.pointer)) return;
    _touchPoints[event.pointer] = event.position;
    final start = _pinchStartDistance;
    if (start == null || start <= 0 || _touchPoints.length < 2) return;
    if (_locked || !session.hasVideo) return;
    final points = _touchPoints.values.toList();
    final distance = (points[0] - points[1]).distance;
    final centroid = (points[0] + points[1]) / 2;
    if ((centroid - (_twoFingerStart ?? centroid)).distance > 30) {
      _twoFingerTap = false;
    }
    final scale = distance / start;
    if ((scale - 1).abs() > .05) {
      _twoFingerTap = false;
      setState(() => _zoom = (_pinchStartZoom * scale).clamp(1.0, 4.0));
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    final tracked = _touchPoints.remove(event.pointer);
    if (tracked == null || _touchPoints.length >= 2) return;
    final tapped =
        _twoFingerTap &&
        DateTime.now().difference(_twoFingerDownAt).inMilliseconds < 400;
    _pinchStartDistance = null;
    _twoFingerStart = null;
    _twoFingerTap = false;
    if (!tapped || _locked || !session.hasVideo) return;
    session.togglePlay();
    _bubbleFor(
      session.isPlaying ? 'Play' : 'Pause',
      session.isPlaying ? Icons.play_arrow_rounded : Icons.pause_rounded,
    );
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _touchPoints.remove(event.pointer);
    if (_touchPoints.length < 2) {
      _pinchStartDistance = null;
      _twoFingerTap = false;
    }
  }

  /// D-pad and media keys. On phones/tablets nothing here fires; on Android TV
  /// the remote drives everything: arrows seek or move focus, select reveals
  /// controls, media keys play/pause and change chapters.
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final onControl =
        FocusManager.instance.primaryFocus != null &&
        FocusManager.instance.primaryFocus != node;

    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.gameButtonA) {
      if (_locked) return KeyEventResult.handled;
      if (!_controls) {
        setState(() => _controls = true);
        _scheduleHide();
        return KeyEventResult.handled;
      }
      if (onControl) return KeyEventResult.ignored;
      session.togglePlay();
      _bubbleFor(
        session.isPlaying ? 'Play' : 'Pause',
        session.isPlaying ? Icons.play_arrow_rounded : Icons.pause_rounded,
      );
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay) {
      session.play();
      _bubbleFor('Play', Icons.play_arrow_rounded);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPause ||
        key == LogicalKeyboardKey.mediaStop) {
      session.pause();
      _bubbleFor('Pause', Icons.pause_rounded);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaTrackNext) {
      _skipChapter(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaTrackPrevious) {
      _skipChapter(-1);
      return KeyEventResult.handled;
    }

    // Desktop keyboards keep the rich shortcut set in [_bindings]; only the
    // TV/remote arrows are handled here, and only while the controls are down.
    if (!_mobilePlatform) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      if (_controls) return KeyEventResult.ignored;
      if (key == LogicalKeyboardKey.arrowLeft) {
        session.seekBy(-_seekSeconds);
        _bubbleFor('-${_seekSeconds}s', Icons.replay_10_rounded);
      } else if (key == LogicalKeyboardKey.arrowRight) {
        session.seekBy(_seekSeconds);
        _bubbleFor('+${_seekSeconds}s', Icons.forward_10_rounded);
      } else if (key == LogicalKeyboardKey.arrowUp) {
        session.setVolume(session.volume + .05);
        _bubbleFor(
          'Volume ${(session.volume * 100).round()}%',
          Icons.volume_up_rounded,
        );
      } else {
        session.setVolume(session.volume - .05);
        _bubbleFor(
          'Volume ${(session.volume * 100).round()}%',
          Icons.volume_down_rounded,
        );
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _skipChapter(int direction) {
    final chapters = session.chapters;
    if (chapters.isEmpty) {
      session.seekBy(30 * direction);
      _bubbleFor(
        direction > 0 ? '+30s' : '-30s',
        direction > 0 ? Icons.forward_30_rounded : Icons.replay_30_rounded,
      );
      return;
    }
    _jumpChapter(direction);
  }

  Map<ShortcutActivator, VoidCallback> _bindings() {
    final map = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.space): session.togglePlay,
      const SingleActivator(LogicalKeyboardKey.keyK): session.togglePlay,
      const SingleActivator(LogicalKeyboardKey.keyJ): () => session.seekBy(-10),
      const SingleActivator(LogicalKeyboardKey.keyL): () => session.seekBy(10),
      const SingleActivator(LogicalKeyboardKey.keyM): () =>
          session.setMuted(!session.muted),
      const SingleActivator(LogicalKeyboardKey.keyF): _toggleFullScreen,
      const SingleActivator(LogicalKeyboardKey.keyS): _openSheet,
      const SingleActivator(LogicalKeyboardKey.keyI, control: true): _openSheet,
      const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () =>
          session.seekBy(-30),
      const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () =>
          session.seekBy(30),
      const SingleActivator(LogicalKeyboardKey.keyP): _pip,
      const SingleActivator(LogicalKeyboardKey.escape): _handleEscape,
      const SingleActivator(LogicalKeyboardKey.comma): () =>
          session.setSpeed((session.speed - .25).clamp(.25, 3.0)),
      const SingleActivator(LogicalKeyboardKey.period): () =>
          session.setSpeed((session.speed + .25).clamp(.25, 3.0)),
      const SingleActivator(LogicalKeyboardKey.keyV): _cycleSubtitle,
      const SingleActivator(LogicalKeyboardKey.enter, alt: true): _toggleFullScreen,
      const SingleActivator(LogicalKeyboardKey.numpadEnter, alt: true): _toggleFullScreen,
      const SingleActivator(LogicalKeyboardKey.home): () =>
          session.seekTo(Duration.zero),
      const SingleActivator(LogicalKeyboardKey.f11):
          DesktopWindow.toggleFullScreen,
      const SingleActivator(LogicalKeyboardKey.end): () {
        final d = session.duration;
        if (d > Duration.zero) session.seekTo(d);
      },
      const SingleActivator(LogicalKeyboardKey.slash, shift: true):
          _showKeyboardHelp,
    };
    if (!_mobilePlatform) {
      map.addAll({
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _nudgeSeek(-10),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _nudgeSeek(10),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _nudgeVolume(.05),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _nudgeVolume(-.05),
      });
    }
    return map;
  }

  Future<void> _cycleSubtitle() async {
    if (!session.hasVideo) return;
    await session.cycleSubtitle();
    if (!mounted) return;
    _bubbleFor(
      session.subtitleLang.isEmpty ? 'Subtitles off' : 'Subtitles: ${session.subtitleLang}',
      Icons.subtitles_rounded,
    );
    _scheduleHide();
  }

  void _nudgeSeek(int seconds) {
    session.seekBy(seconds);
    _bubbleFor(
      seconds > 0 ? '+${seconds}s' : '${seconds}s',
      seconds > 0 ? Icons.forward_10_rounded : Icons.replay_10_rounded,
    );
  }

  void _nudgeVolume(double delta) {
    session.setVolume(session.volume + delta);
    _bubbleFor(
      'Volume ${(session.volume * 100).round()}%',
      delta > 0 ? Icons.volume_up_rounded : Icons.volume_down_rounded,
    );
  }

  Future<void> _minimizeAndPop() async {
    if (_mobilePlatform)
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    if (!_mobilePlatform && DesktopWindow.fullScreen.value) {
      await DesktopWindow.toggleFullScreen();
    }
    if (session.hasVideo) session.minimize();
    if (mounted) Navigator.of(context).pop();
  }

  void _toggleFullScreen() {
    if (_mobilePlatform) return;
    DesktopWindow.toggleFullScreen();
    _scheduleHide();
  }

  /// Esc leaves full screen first; a second Esc closes the player.
  void _handleEscape() {
    if (!_mobilePlatform && DesktopWindow.fullScreen.value) {
      DesktopWindow.toggleFullScreen();
      return;
    }
    _minimizeAndPop();
  }

  void _showKeyboardHelp() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Player shortcuts'),
        content: const SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Space / K  -  play or pause'),
              Text('J / L or Left / Right  -  seek (configured step)'),
              Text('Up / Down  -  volume, M  -  mute'),
              Text(
                'Wheel  -  volume, Shift+Wheel  -  seek, Ctrl+Wheel  -  zoom',
              ),
              Text('F  -  full screen (resize mode is in the S menu)'),
              Text('S  -  player menu (quality, audio, subtitles, speed)'),
              Text('P  -  picture in picture (Android)'),
              Text(', / .  -  speed down / up'),
              Text('V  -  cycle subtitles (off / next track)'),
              Text('Alt+Enter  -  full screen'),
              Text('Home / End  -  start / end'),
              Text('F11  -  full screen'),
              Text('Esc  -  exit full screen / close player'),
              Text('Tab / Shift+Tab  -  move between controls'),
              SizedBox(height: 8),
              Text(
                'Press ? anytime to show this again.',
                style: TextStyle(fontSize: 11),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_controls) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      // Never pull the controls away mid-drag or while a mouse pointer rests
      // on the video; once the pointer leaves the countdown restarts.
      if (_scrubTarget != null || _gestureValue != null || _hovering) {
        _scheduleHide();
        return;
      }
      setState(() => _controls = false);
    });
  }

  /// Desktop: moving the mouse over the video brings the controls back and
  /// restarts the auto-hide countdown. The listener sits above the whole
  /// player, so hovering the controls themselves keeps them alive too.
  void _onHover(PointerHoverEvent event) {
    if (event.kind == PointerDeviceKind.touch || _locked) return;
    _hovering = true;
    if (!_controls) {
      setState(() => _controls = true);
    }
    _scheduleHide();
  }

  void _onHoverExit() {
    _hovering = false;
    _scheduleHide();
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
      if (mounted)
        setState(() {
          _bubble = null;
          _bubbleIcon = null;
        });
    });
  }

  void _doubleTap(TapDownDetails details, Size size) {
    if (_locked) return;
    final now = DateTime.now();
    final pos = details.localPosition;
    if (_lastTap != null &&
        now.difference(_lastTapTime) < const Duration(milliseconds: 320) &&
        (_lastTap! - pos).distance < 90) {
      if (pos.dx < size.width * .35) {
        session.seekBy(-5);
        _bubbleFor('-5s', Icons.replay_5_rounded);
      } else if (pos.dx > size.width * .65) {
        session.seekBy(5);
        _bubbleFor('+5s', Icons.forward_5_rounded);
      } else {
        session.togglePlay();
        _bubbleFor(
          session.isPlaying ? 'Play' : 'Pause',
          Icons.play_arrow_rounded,
        );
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

  void _jumpChapter(int direction) {
    final list = session.chapters;
    if (list.isEmpty) return;
    final pos = session.position;
    ChapterMark? target;
    if (direction > 0) {
      for (final c in list) {
        if (c.at > pos + const Duration(milliseconds: 400)) {
          target = c;
          break;
        }
      }
    } else {
      final current = chapterAt(list, pos);
      if (current != null && pos - current.at > const Duration(seconds: 3)) {
        target = current;
      } else {
        final index = current == null ? 0 : list.indexOf(current);
        if (index > 0) target = list[index - 1];
      }
    }
    if (target != null) {
      session.seekTo(target.at);
      _bubbleFor(target.title, Icons.bookmark_rounded);
    }
  }

  Future<void> _openSheet() async {
    if (!session.hasVideo) return;
    // The sheet opens immediately; the subtitle list loads inside it so the
    // S key responds instantly even when the subtitle endpoint is slow.
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetCtx) => _PlayerSheet(
        session: session,
        onSleep: _setSleep,
        onPip: _pip,
        onCast: _cast,
        onEscape: () {
          Navigator.pop(sheetCtx);
          _handleEscape();
        },
        onFit: () => setState(() {
          _fitMode = _fitMode.next;
          _zoom = 1;
        }),
      ),
    );
    _scheduleHide();
    _playerFocus.requestFocus();
  }

  Future<void> _openAudioSheet() async {
    final s = session;
    if (s.audioTracks.length < 2) return;
    await showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: ListenableBuilder(
          listenable: s,
          builder: (_, __) => ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
                child: Text(
                  'Audio track',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
              for (final a in s.audioTracks)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    s.audioTrackId == a.id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 18,
                  ),
                  title: Text(
                    audioTrackLabel(a),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: (a.channelCount != null || (a.codec ?? '').isNotEmpty)
                      ? Text(
                          [
                            if (a.codec != null && a.codec!.isNotEmpty)
                              a.codec!.toUpperCase(),
                            if (a.channelCount != null)
                              '${a.channelCount} channels',
                          ].join(' · '),
                          style: const TextStyle(fontSize: 11),
                        )
                      : null,
                  onTap: () async {
                    await s.selectAudioTrack(a.id);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                ),
            ],
          ),
        ),
      ),
    );
    _scheduleHide();
    _playerFocus.requestFocus();
  }

  void _setSleep(int? minutes) {
    _sleepTimer?.cancel();
    if (minutes == null) {
      _sleepAt = null;
      return;
    }
    _sleepAt = DateTime.now().add(Duration(minutes: minutes));
    _sleepTimer = Timer(Duration(minutes: minutes), () {
      session.pause();
      setState(() => _sleepAt = null);
    });
    setState(() {});
  }

  Future<void> _pip() async {
    final ok = await SystemChannel.enterPip(aspectRatio: session.aspectRatio);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Picture-in-picture is not available on this device.'),
        ),
      );
    }
  }

  void _cast() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('No cast devices found on this network.')),
    );
  }

  EpisodeItem? get _activeEpisode => session.currentEpisode ?? widget.currentEpisode;
  MediaItem? get _activeSeries => widget.series ?? session.series;

  /// Loads [episode] of [series] through the session's unified pipeline so the
  /// loading frame, error/retry state, history and resume key all stay right.
  Future<void> _playEpisode(MediaItem series, EpisodeItem episode) async {
    _nextTimer?.cancel();
    _nextTimer = null;
    _completionLatched = false;
    _hovering = false;
    final episodes = series.episodes;
    await session.start(
      series,
      episode: episode,
      loader: () => resolveStreams(series, episode: episode),
    );
    // Keep the screen's episode pointer in step with what the session actually
    // started (the session owns the current episode, including autoplay).
    if (mounted) {
      final cur = session.currentEpisode;
      if (cur != null && episodes.any((e) => e.id == cur.id)) setState(() {});
    }
  }

  /// The episode that follows the one currently playing, if any.
  EpisodeItem? get _nextEpisodeItem {
    final series = _activeSeries;
    if (series == null) return null;
    final eps = series.episodes;
    final current = _activeEpisode;
    final idx = eps.indexWhere(
      (e) => e.season == current?.season && e.episode == current?.episode,
    );
    if (idx < 0 || idx + 1 >= eps.length) return null;
    return eps[idx + 1];
  }

  void _playNextEpisode() {
    final series = _activeSeries;
    final next = _nextEpisodeItem;
    if (series == null || next == null) return;
    _playEpisode(series, next);
  }

  Future<void> _maybeAutoplayNext() async {
    if (_nextTimer != null) return;
    final series = _activeSeries;
    if (series == null) return;
    final next = _nextEpisodeItem;
    if (next == null) return;
    _nextCountdown = 5;
    setState(() {});
    _nextTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _nextCountdown--);
      if (_nextCountdown <= 0) {
        t.cancel();
        _nextTimer = null;
        _playEpisode(series, next);
      }
    });
  }

  Future<void> _openEpisodes() async {
    final series = _activeSeries;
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
              final active =
                  ep.season == _activeEpisode?.season &&
                  ep.episode == _activeEpisode?.episode;
              return ListTile(
                selected: active,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 84,
                    height: 48,
                    child: NetImage(
                      ep.thumbnail,
                      fallback: Icons.play_circle_outline,
                    ),
                  ),
                ),
                title: Text(
                  'S${ep.season} E${ep.episode} • ${ep.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  ep.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: active
                    ? const Icon(Icons.equalizer_rounded, size: 18)
                    : const Icon(Icons.play_arrow_rounded, size: 18),
                onTap: () {
                  Navigator.pop(ctx);
                  _playEpisode(series, ep);
                },
              );
            },
          ),
        ),
      ),
    );
    _scheduleHide();
    _playerFocus.requestFocus();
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
          if (comments.isEmpty)
            return [const ListTile(title: Text('No comments loaded.'))];
          return [
            for (final c in comments)
              ListTile(
                leading: CircleAvatar(
                  child: Text(
                    c.author.isEmpty ? '?' : c.author[0].toUpperCase(),
                  ),
                ),
                title: Text(
                  c.author,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.text, style: const TextStyle(fontSize: 12.5)),
                    const SizedBox(height: 4),
                    Text(
                      '${c.publishedTime}  •  ${c.likeCount} likes  •  ${c.replyCount} replies',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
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
          if (related.isEmpty)
            return [const ListTile(title: Text('Nothing to recommend.'))];
          return [
            for (final m in related.take(30))
              ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 96,
                    height: 54,
                    child: NetImage(
                      m.poster,
                      fallback: Icons.play_circle_outline,
                    ),
                  ),
                ),
                title: Text(
                  m.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  m.channelName,
                  style: const TextStyle(fontSize: 10.5),
                ),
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
    final size = MediaQuery.of(context).size;
    final pos = _scrubTarget ?? session.position;
    final dur = session.duration;
    final cue = session.activeCue();
    final episode = _activeEpisode;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _minimizeAndPop();
      },
      // CallbackShortcuts must sit *above* the focused subtree: key events
      // travel up from the primary focus, so a Focus wrapping the shortcuts
      // would swallow every binding before Shortcuts ever saw it.
      child: CallbackShortcuts(
        bindings: _shortcutBindings,
        child: Focus(
          focusNode: _playerFocus,
          autofocus: true,
          onKeyEvent: _onKeyEvent,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: MouseRegion(
              cursor: _controls && !_locked ? SystemMouseCursors.basic : SystemMouseCursors.none,
              onHover: _onHover,
              onExit: (_) => _onHoverExit(),
              child: Stack(
              fit: StackFit.expand,
              children: [
                Listener(
                  onPointerSignal: _onPointerSignal,
                  onPointerDown: _onPointerDown,
                  onPointerMove: _onPointerMove,
                  onPointerUp: _onPointerUp,
                  onPointerCancel: _onPointerCancel,
                  onPointerPanZoomStart: (_) => _trackSeekAccum = 0,
                  onPointerPanZoomUpdate: (e) => _trackpadSeek(e.panDelta.dx),
                  onPointerPanZoomEnd: (_) => _trackSeekAccum = 0,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => _doubleTap(d, size),
                    onLongPressStart: (_) {
                      if (_locked || !session.hasVideo) return;
                      setState(() => _longPressBoost = true);
                      _speedBeforeBoost = session.speed;
                      session.setSpeed(2);
                      HapticFeedback.mediumImpact();
                    },
                    onLongPressEnd: (_) {
                      if (!_longPressBoost) return;
                      setState(() => _longPressBoost = false);
                      session.setSpeed(_speedBeforeBoost ?? session.speed);
                    },
                    onHorizontalDragStart: (d) {
                      if (_locked || !session.hasVideo) return;
                      _scrubStart = session.position;
                      _scrubDx = 0;
                      setState(() => _scrubTarget = _scrubStart);
                    },
                    onHorizontalDragUpdate: (d) {
                      if (_locked || !session.hasVideo || _scrubTarget == null)
                        return;
                      _scrubDx += d.delta.dx;
                      final delta = Duration(
                        milliseconds:
                            (_scrubDx / size.width * dur.inMilliseconds * 1.2)
                                .round(),
                      );
                      var t = _scrubStart + delta;
                      if (t < Duration.zero) t = Duration.zero;
                      if (t > dur) t = dur;
                      setState(() => _scrubTarget = t);
                    },
                    onHorizontalDragEnd: (_) {
                      if (_scrubTarget != null) {
                        session.seekTo(_scrubTarget!);
                        HapticFeedback.selectionClick();
                      }
                      setState(() => _scrubTarget = null);
                    },
                    onVerticalDragStart: (d) {
                      if (_locked) return;
                      _adjustingBrightness =
                          _mobilePlatform &&
                          d.localPosition.dx < size.width / 2;
                      final level = _adjustingBrightness
                          ? _brightVal
                          : session.volume;
                      setState(() {
                        _gestureValue = level;
                        _gestureLabel = _adjustingBrightness
                            ? 'Brightness ${(level * 100).round()}%'
                            : 'Volume ${(level * 100).round()}%';
                        _gestureIcon = _adjustingBrightness
                            ? Icons.brightness_6_rounded
                            : (level == 0
                                  ? Icons.volume_off_rounded
                                  : Icons.volume_up_rounded);
                      });
                    },
                    onVerticalDragUpdate: (d) {
                      if (_locked || _gestureValue == null) return;
                      final current = _adjustingBrightness
                          ? _brightVal
                          : session.volume;
                      final next = (current - d.delta.dy / (size.height * .6))
                          .clamp(0.0, 1.0);
                      if (_adjustingBrightness) {
                        _brightVal = next;
                        SystemChannel.setBrightness(next);
                      } else {
                        session.setVolume(next);
                      }
                      setState(() {
                        _gestureValue = next;
                        _gestureLabel = _adjustingBrightness
                            ? 'Brightness ${(next * 100).round()}%'
                            : 'Volume ${(next * 100).round()}%';
                        _gestureIcon = _adjustingBrightness
                            ? Icons.brightness_6_rounded
                            : (next == 0
                                  ? Icons.volume_off_rounded
                                  : Icons.volume_up_rounded);
                      });
                    },
                    onVerticalDragEnd: (_) {
                      Timer(const Duration(milliseconds: 700), () {
                        if (mounted) setState(() => _gestureValue = null);
                      });
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (session.hasVideo)
                          Semantics(
                            container: true,
                            label: 'Video',
                            value: session.isPlaying ? 'Playing' : 'Paused',
                            child: Transform.scale(
                              scale: _zoom,
                              child: _fitMode == _FitMode.portrait
                                  ? Center(
                                      child: AspectRatio(
                                        aspectRatio: 9 / 16,
                                        child: FittedBox(
                                          fit: _fitMode.box,
                                          child: SizedBox(
                                            width: session.videoSize.width > 0
                                                ? session.videoSize.width
                                                : 1920,
                                            height: session.videoSize.height > 0
                                                ? session.videoSize.height
                                                : 1080,
                                            child: session.buildSurface(
                                              context,
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  : FittedBox(
                                      fit: _fitMode.box,
                                      child: SizedBox(
                                        width: session.videoSize.width > 0
                                            ? session.videoSize.width
                                            : 1920,
                                        height: session.videoSize.height > 0
                                            ? session.videoSize.height
                                            : 1080,
                                        child: session.buildSurface(context),
                                      ),
                                    ),
                            ),
                          )
                        else
                          _loadingFrame(session),
                        if (_showBuffering && session.hasVideo)
                          const Positioned.fill(
                            child: IgnorePointer(
                              child: Center(
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 3,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (cue != null && !_locked)
                          Positioned(
                            left: 24,
                            right: 24,
                            bottom: _controls ? 120 : 42,
                            child: Center(
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: session.subtitleBackground
                                      ? 8
                                      : 0,
                                  vertical: session.subtitleBackground ? 3 : 0,
                                ),
                                decoration: BoxDecoration(
                                  color: session.subtitleBackground
                                      ? Colors.black.withValues(alpha: .62)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  cue.text,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: session.subtitleSize,
                                    color: session.subtitleColor,
                                    fontWeight: FontWeight.w600,
                                    shadows: const [
                                      Shadow(
                                        color: Colors.black,
                                        blurRadius: 4,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (_bubble != null)
                          Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TweenAnimationBuilder<double>(
                                  tween: Tween(begin: .6, end: 1.2),
                                  duration: const Duration(milliseconds: 350),
                                  builder: (_, v, child) =>
                                      Transform.scale(scale: v, child: child),
                                  child: Icon(
                                    _bubbleIcon ?? Icons.play_arrow_rounded,
                                    size: 64,
                                    color: Colors.white.withValues(alpha: .9),
                                    shadows: const [
                                      Shadow(
                                        color: Colors.black54,
                                        blurRadius: 16,
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  _bubble!,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_longPressBoost)
                          Positioned(
                            top: 90,
                            left: 0,
                            right: 0,
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black54,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  '2x ▶▶',
                                  style: TextStyle(fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                          ),
                        if (_gestureValue != null)
                          Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(_gestureIcon, size: 18),
                                  const SizedBox(width: 8),
                                  Text(
                                    _gestureLabel,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (_scrubTarget != null)
                          Positioned(
                            top: size.height * .18,
                            left: size.width * .3,
                            right: size.width * .3,
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${_fmt(_scrubTarget!)} / ${_fmt(dur)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                  if (chapterAt(
                                        session.chapters,
                                        _scrubTarget!,
                                      )?.title
                                      case final String title)
                                    Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Colors.white70,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                // Controls overlay
                AnimatedOpacity(
                  opacity: _controls && !_locked && session.hasVideo ? 1 : 0,
                  duration: const Duration(milliseconds: 220),
                  child: IgnorePointer(
                    ignoring: !_controls || _locked || !session.hasVideo,
                    child: Column(
                      children: [
                        Container(
                          padding: EdgeInsets.only(
                            top: MediaQuery.of(context).padding.top + 4,
                            left: 6,
                            right: 10,
                            bottom: 10,
                          ),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: .7),
                                Colors.transparent,
                              ],
                            ),
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 30,
                                ),
                                onPressed: _minimizeAndPop,
                              ),
                              Expanded(
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(begin: 0, end: 1),
                                  duration: const Duration(milliseconds: 500),
                                  builder: (_, v, child) =>
                                      Opacity(opacity: v, child: child),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        session.item?.title ?? '',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                        ),
                                      ),
                                      Text(
                                        [
                                          session.item?.subtitle ?? '',
                                          episode != null
                                              ? 'S${episode.season}E${episode.episode}'
                                              : '',
                                        ].where((e) => e.isNotEmpty).join(' • '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppColors.muted,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (session.capabilities.supportsCast)
                                IconButton(
                                  icon: const Icon(Icons.cast_rounded),
                                  onPressed: _cast,
                                ),
                              IconButton(
                                tooltip: session.speed != 1
                                    ? 'Speed ${session.speed}x · Player menu'
                                    : 'Player menu',
                                icon: Icon(
                                  session.speed != 1
                                      ? Icons.speed_rounded
                                      : Icons.more_vert_rounded,
                                ),
                                onPressed: _openSheet,
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (session.capabilities.hasChapters)
                              IconButton(
                                iconSize: 26,
                                tooltip: 'Previous chapter',
                                icon: const Icon(Icons.skip_previous_rounded),
                                onPressed: () => _jumpChapter(-1),
                              ),
                            IconButton(
                              iconSize: 30,
                              icon: const Icon(Icons.replay_10_rounded),
                              onPressed: () => session.seekBy(-10),
                            ),
                            const SizedBox(width: 24),
                            _MorphPlayButton(
                              playing: session.isPlaying,
                              onTap: () {
                                session.togglePlay();
                                HapticFeedback.lightImpact();
                                _scheduleHide();
                              },
                            ),
                            const SizedBox(width: 24),
                            IconButton(
                              iconSize: 30,
                              icon: const Icon(Icons.forward_10_rounded),
                              onPressed: () => session.seekBy(10),
                            ),
                            if (session.capabilities.hasChapters)
                              IconButton(
                                iconSize: 26,
                                tooltip: 'Next chapter',
                                icon: const Icon(Icons.skip_next_rounded),
                                onPressed: () => _jumpChapter(1),
                              ),
                          ],
                        ),
                        const Spacer(),
                        Container(
                          padding: EdgeInsets.fromLTRB(
                            10,
                            10,
                            10,
                            MediaQuery.of(context).padding.bottom + 6,
                          ),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [
                                Colors.black.withValues(alpha: .85),
                                Colors.transparent,
                              ],
                            ),
                          ),
                          child: Column(
                            children: [
                              if (session.resumePrompt)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: GestureDetector(
                                      onTap: session.applyResume,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.surface2,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.history, size: 14),
                                            const SizedBox(width: 6),
                                            Text(
                                              'Continue from ${_fmt(session.resumePosition)}',
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            GestureDetector(
                                              onTap: session.dismissResume,
                                              child: const Icon(
                                                Icons.close,
                                                size: 14,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              PlayerSeekBar(
                                position: pos,
                                duration: dur,
                                buffered: session.buffered,
                                chapters: session.chapters,
                                onChanged: (d) =>
                                    setState(() => _scrubTarget = d),
                                onChangeEnd: (d) async {
                                  final ok = await session.seekWithFailover(d);
                                  if (!ok && mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          "This stream can't jump to that timestamp.",
                                        ),
                                      ),
                                    );
                                  }
                                  if (mounted)
                                    setState(() => _scrubTarget = null);
                                  _scheduleHide();
                                },
                              ),
                              Row(
                                children: [
                                  GestureDetector(
                                    onTap: () => setState(
                                      () => _showRemaining = !_showRemaining,
                                    ),
                                    child: Text(
                                      _showRemaining
                                          ? '-${_fmt(dur - pos)}'
                                          : _fmt(pos),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.muted,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '/ ${_fmt(dur)}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (session.capabilities.supportsVolume)
                                    _VolumeControl(
                                      session: session,
                                      compact: size.width < 700,
                                    ),
                                  if (pos < const Duration(seconds: 90))
                                    TextButton.icon(
                                      onPressed: () async {
                                        final ok = await session
                                            .seekWithFailover(
                                              const Duration(seconds: 90),
                                            );
                                        if (!ok && mounted) {
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                "This stream can't skip intro right now.",
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                      icon: const Icon(
                                        Icons.skip_next_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Skip intro',
                                        style: TextStyle(fontSize: 11.5),
                                      ),
                                    ),
                                  if (session.audioTracks.length > 1)
                                    TextButton.icon(
                                      onPressed: _openAudioSheet,
                                      icon: const Icon(
                                        Icons.audiotrack_rounded,
                                        size: 16,
                                      ),
                                      label: Text(
                                        'Audio · ${audioTrackLabel(session.audioTracks[session.selectedAudioIndex < 0 ? 0 : session.selectedAudioIndex])}',
                                        style: const TextStyle(fontSize: 11.5),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  if (_activeSeries != null)
                                    TextButton.icon(
                                      onPressed: _openEpisodes,
                                      icon: const Icon(
                                        Icons.list_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Episodes',
                                        style: TextStyle(fontSize: 11.5),
                                      ),
                                    ),
                                  if (_nextEpisodeItem != null)
                                    TextButton.icon(
                                      onPressed: _playNextEpisode,
                                      icon: const Icon(
                                        Icons.skip_next_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Next',
                                        style: TextStyle(fontSize: 11.5),
                                      ),
                                    ),
                                  if (session.subtitleOptions.isNotEmpty || session.cues.isNotEmpty || session.subtitleLoading)
                                    TextButton.icon(
                                      onPressed: _cycleSubtitle,
                                      icon: Icon(
                                        session.subtitleLang.isEmpty
                                            ? Icons.closed_caption_off_rounded
                                            : Icons.closed_caption_rounded,
                                        size: 16,
                                      ),
                                      label: Text(
                                        session.subtitleLang.isEmpty
                                            ? 'CC'
                                            : 'CC · ${session.subtitleBadge}',
                                        style: const TextStyle(fontSize: 11.5),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  if (session.speed != 1.0)
                                    TextButton(
                                      onPressed: _openSheet,
                                      child: Text(
                                        '${session.speed}x',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  if (session.item?.type == 'youtube') ...[
                                    TextButton.icon(
                                      onPressed: _openComments,
                                      icon: const Icon(
                                        Icons.chat_bubble_outline_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Comments',
                                        style: TextStyle(fontSize: 11.5),
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed: _openUpNext,
                                      icon: const Icon(
                                        Icons.playlist_play_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Up next',
                                        style: TextStyle(fontSize: 11.5),
                                      ),
                                    ),
                                  ],
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(_fitMode.icon, size: 19),
                                    tooltip: _fitMode.label,
                                    onPressed: () => setState(
                                      () => _fitMode = _fitMode.next,
                                    ),
                                  ),
                                  if (_mobilePlatform)
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        Icons.lock_outline_rounded,
                                        size: 19,
                                      ),
                                      onPressed: () => setState(() {
                                        _locked = true;
                                        _controls = false;
                                      }),
                                    )
                                  else
                                    ValueListenableBuilder<bool>(
                                      valueListenable: DesktopWindow.fullScreen,
                                      builder: (context, full, _) => IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: full
                                            ? 'Exit full screen (F11)'
                                            : 'Full screen (F11)',
                                        icon: Icon(
                                          full
                                              ? Icons.fullscreen_exit_rounded
                                              : Icons.fullscreen_rounded,
                                          size: 20,
                                        ),
                                        onPressed: () {
                                          DesktopWindow.toggleFullScreen();
                                          _scheduleHide();
                                        },
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_locked)
                  Positioned(
                    right: 12,
                    bottom: MediaQuery.of(context).padding.bottom + 14,
                    child: IconButton.filledTonal(
                      icon: const Icon(Icons.lock_open_rounded),
                      onPressed: () => setState(() {
                        _locked = false;
                        _controls = true;
                        _scheduleHide();
                      }),
                    ),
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
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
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
                          ],
                        ),
                      ),
                    ),
                  ),
                if (_sleepAt != null)
                  Positioned(
                    top: MediaQuery.of(context).padding.top + 8,
                    right: 16,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.bedtime_outlined, size: 13),
                          const SizedBox(width: 5),
                          Text(
                            'Sleep ${_sleepAt!.difference(DateTime.now()).inMinutes + 1}m',
                            style: const TextStyle(fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  double _brightVal = .5;
  bool _adjustingBrightness = true;

  Widget _loadingFrame(PlayerSession session) {
    final failed = session.error != null;
    final phase = session.phaseLabel.isNotEmpty
        ? session.phaseLabel
        : (session.switchingSource ? 'Trying another source…' : 'Loading…');
    return Stack(
      fit: StackFit.expand,
      children: [
        if (session.item?.poster.isNotEmpty == true)
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: NetImage(session.item!.poster, fit: BoxFit.cover),
          ),
        Container(color: Colors.black45),
        Center(
          child: failed
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 46,
                        color: AppColors.muted,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Playback failed',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        session.error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12.5,
                        ),
                      ),
                      if (session.switchingSource) ...[
                        const SizedBox(height: 12),
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: () => session.retry(),
                            icon: const Icon(Icons.refresh_rounded, size: 17),
                            label: const Text('Retry'),
                          ),
                          if (session.streams.length > 1)
                            OutlinedButton.icon(
                              onPressed: _switchSource,
                              icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                              label: const Text('Switch source'),
                            ),
                          OutlinedButton.icon(
                            onPressed: _minimizeAndPop,
                            icon: const Icon(Icons.arrow_back_rounded, size: 17),
                            label: const Text('Back'),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 38,
                        height: 38,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        phase,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _mobilePlatform
                            ? 'This can take a few seconds.'
                            : 'Press Esc to cancel',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Future<void> _switchSource() async {
    final s = context.read<PlayerSession>();
    await showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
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
    return Semantics(
      button: true,
      label: playing ? 'Pause' : 'Play',
      child: Tooltip(
        message: playing ? 'Pause (Space)' : 'Play (Space)',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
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
              transitionBuilder: (child, anim) =>
                  ScaleTransition(scale: anim, child: child),
              child: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                key: ValueKey(playing),
                size: 40,
                color: Colors.black,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VolumeControl extends StatelessWidget {
  final PlayerSession session;
  final bool compact;
  const _VolumeControl({required this.session, required this.compact});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final level = session.muted ? 0.0 : session.volume;
    final icon = level == 0
        ? Icons.volume_off_rounded
        : level < .5
        ? Icons.volume_down_rounded
        : Icons.volume_up_rounded;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: session.muted ? 'Unmute (M)' : 'Mute (M)',
          icon: Icon(icon, size: 19),
          onPressed: () => session.setMuted(!session.muted),
        ),
        if (!compact)
          SizedBox(
            width: 92,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2,
                activeTrackColor: scheme.primary,
                inactiveTrackColor: scheme.onSurface.withValues(alpha: .24),
                thumbColor: scheme.primary,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              ),
              child: Slider(value: level, onChanged: session.setVolume),
            ),
          ),
      ],
    );
  }
}

class _PlayerSheet extends StatefulWidget {
  final PlayerSession session;
  final void Function(int?) onSleep;
  final VoidCallback onPip;
  final VoidCallback onCast;
  final VoidCallback onEscape;
  final VoidCallback onFit;
  const _PlayerSheet({
    required this.session,
    required this.onSleep,
    required this.onPip,
    required this.onCast,
    required this.onEscape,
    required this.onFit,
  });
  @override
  State<_PlayerSheet> createState() => _PlayerSheetState();
}

class _PlayerSheetState extends State<_PlayerSheet> {
  List<SubtitleOption> _subtitles = const [];
  bool _subsLoading = false;
  bool _subsFailed = false;
  String _subsKey = '';

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSession);
    _loadSubs();
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSession);
    super.dispose();
  }

  void _onSession() {
    if (!mounted) return;
    final key = _mediaKey();
    if (key != _subsKey) {
      _loadSubs();
      return;
    }
    setState(() {});
  }

  String _mediaKey() {
    final item = widget.session.item;
    final ep = widget.session.currentEpisode;
    if (item == null) return '';
    return '${item.id}|${ep?.season ?? ''}:${ep?.episode ?? ''}';
  }

  /// Loads subtitle options inside the sheet so opening the menu never waits
  /// on the network. Failures show a retry row instead of an endless spinner.
  Future<void> _loadSubs() async {
    final key = _mediaKey();
    _subsKey = key;
    final s = widget.session;
    final item = s.item;
    final provider = s.providerSubtitles;
    if (item == null) {
      _subtitles = const [];
      _subsLoading = false;
      _subsFailed = false;
      if (mounted) setState(() {});
      return;
    }
    if (!item.isMovieLike) {
      // YouTube / adult titles only have the tracks the provider returned
      // (for example translated captions from an extension).
      _subtitles = provider;
      s.extraSubtitles = const [];
      _subsLoading = false;
      _subsFailed = false;
      if (mounted) setState(() {});
      return;
    }
    // Provider tracks are shown immediately; Castle's list is merged in when
    // it arrives so the sheet never waits on the network when it has options.
    _subsLoading = provider.isEmpty;
    _subsFailed = false;
    _subtitles = provider;
    if (mounted) setState(() {});
    List<SubtitleOption> extra = const [];
    try {
      extra = await CastleService.subtitles(
        item,
        episode: s.currentEpisode,
      ).timeout(const Duration(seconds: 15));
    } catch (_) {
      if (!mounted || key != _mediaKey()) return;
      if (provider.isEmpty) {
        setState(() {
          _subsLoading = false;
          _subsFailed = true;
        });
      }
      return;
    }
    if (!mounted || key != _mediaKey()) return;
    s.extraSubtitles = extra;
    final merged = <SubtitleOption>[...provider];
    for (final e in extra) {
      if (e.lang.isNotEmpty && merged.any((m) => m.lang == e.lang)) continue;
      if (merged.any((m) => m.url == e.url)) continue;
      merged.add(e);
    }
    setState(() {
      _subtitles = merged;
      _subsLoading = false;
      _subsFailed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final subtitles = _subtitles;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        children: [
          _title('Playback speed'),
          Wrap(
            spacing: 8,
            children: [
              for (final v in [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0])
                ChoiceChip(
                  label: Text('${v}x'),
                  selected: s.speed == v,
                  onSelected: (_) {
                    s.setSpeed(v);
                    setState(() {});
                  },
                ),
            ],
          ),
          if (s.capabilities.hasChapters) ...[
            _title('Chapters'),
            for (final c in s.chapters)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.bookmark_outline_rounded, size: 18),
                title: Text(
                  c.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  clock(c.at),
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
                onTap: () {
                  s.seekTo(c.at);
                  Navigator.pop(context);
                },
              ),
          ],
          if (s.capabilities.hasQualityList) ...[
            _title('Quality'),
            for (var i = 0; i < s.streams.length; i++)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  s.streamIndex == i
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 18,
                ),
                title: Text(
                  s.streams[i].label.isEmpty
                      ? 'Stream ${i + 1}'
                      : s.streams[i].label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () async {
                  await s.switchStream(i);
                  if (mounted) setState(() {});
                },
              ),
          ],
          if (s.audioTracks.isNotEmpty || (s.audioAvailability == AudioTrackAvailability.unsupported && !Platform.isAndroid)) ...[
            _title('Audio'),
            if (s.audioAvailability == AudioTrackAvailability.unsupported && s.audioTracks.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text(
                  'This player engine cannot list or switch audio tracks (a Windows/Linux player limit). Try another source if it has the audio you need.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
            if (s.audioTracks.length == 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'Only one audio track is available (${audioTrackLabel(s.audioTracks.first)}).',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
            for (final a in s.audioTracks)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  s.selectedAudioIndex >= 0 && s.audioTracks[s.selectedAudioIndex].id == a.id
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 18,
                ),
                title: Text(
                  audioTrackLabel(a),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: (a.channelCount != null || (a.codec ?? '').isNotEmpty)
                    ? Text(
                        [
                          if ((a.codec ?? '').isNotEmpty) a.codec!.toUpperCase(),
                          if (a.channelCount != null) '${a.channelCount} channels',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 11),
                      )
                    : null,
                onTap: () async {
                  await s.selectAudioTrack(a.id);
                  if (mounted) setState(() {});
                },
              ),
            if (s.audioError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  s.audioError!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 11.5),
                ),
              ),
          ],
          _title('Subtitles'),
          if (_subsLoading)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Looking for subtitles…',
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                ],
              ),
            )
          else if (_subsFailed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Could not load the subtitle list.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: _loadSubs,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
          else if (subtitles.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'No subtitles available for this title.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Off'),
                  selected: s.subtitleLang.isEmpty && !s.subtitleLoading,
                  onSelected: (_) {
                    s.clearSubtitle();
                    setState(() {});
                  },
                ),
                for (final sub in subtitles)
                  ChoiceChip(
                    label: Text(sub.lang),
                    selected: s.subtitleLang == sub.lang,
                    onSelected: s.subtitleLoading
                        ? null
                        : (_) async {
                            await s.loadSubtitle(sub);
                            if (mounted) setState(() {});
                          },
                  ),
              ],
            ),
          if (s.subtitleLoading)
            const Padding(
              padding: EdgeInsets.only(left: 2, bottom: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Loading subtitles…',
                    style: TextStyle(color: AppColors.muted, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          if (s.subtitleError != null)
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 6),
              child: Text(
                s.subtitleError!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 11.5),
              ),
            ),
          if (s.cues.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('Size', style: TextStyle(fontSize: 12)),
                Expanded(
                  child: Slider(
                    value: s.subtitleSize,
                    min: 10,
                    max: 26,
                    onChanged: (v) {
                      s.setSubtitleAppearance(size: v);
                      setState(() {});
                    },
                  ),
                ),
                const Text('Color', style: TextStyle(fontSize: 12)),
                const SizedBox(width: 6),
                for (final color in [
                  Colors.white,
                  Colors.yellow,
                  Colors.cyanAccent,
                ])
                  GestureDetector(
                    onTap: () {
                      s.setSubtitleAppearance(color: color);
                      setState(() {});
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: s.subtitleColor == color
                            ? Border.all(color: Colors.white, width: 2)
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
            Row(
              children: [
                const Text('Offset', style: TextStyle(fontSize: 12)),
                IconButton(
                  icon: const Icon(Icons.remove, size: 16),
                  onPressed: () {
                    s.setCaptionOffset(s.captionOffset - const Duration(milliseconds: 250));
                    setState(() {});
                  },
                ),
                Text(
                  '${s.captionOffset.inMilliseconds}ms',
                  style: const TextStyle(fontSize: 11),
                ),
                IconButton(
                  icon: const Icon(Icons.add, size: 16),
                  onPressed: () {
                    s.setCaptionOffset(s.captionOffset + const Duration(milliseconds: 250));
                    setState(() {});
                  },
                ),
                const Spacer(),
                Switch(
                  value: s.subtitleBackground,
                  onChanged: (v) {
                    s.setSubtitleAppearance(background: v);
                    setState(() {});
                  },
                ),
                const Text('BG', style: TextStyle(fontSize: 11)),
              ],
            ),
          ],
          _title('More'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                avatar: const Icon(Icons.aspect_ratio, size: 16),
                label: const Text('Fit / Fill'),
                onPressed: widget.onFit,
              ),
              if (s.capabilities.supportsPiP)
                ActionChip(
                  avatar: const Icon(
                    Icons.picture_in_picture_alt_outlined,
                    size: 16,
                  ),
                  label: const Text('Picture-in-picture'),
                  onPressed: widget.onPip,
                ),
              if (s.capabilities.supportsCast)
                ActionChip(
                  avatar: const Icon(Icons.cast, size: 16),
                  label: const Text('Cast'),
                  onPressed: widget.onCast,
                ),
              ActionChip(
                avatar: const Icon(Icons.bedtime_outlined, size: 16),
                label: const Text('Sleep 15m'),
                onPressed: () => widget.onSleep(15),
              ),
              ActionChip(
                avatar: const Icon(Icons.bedtime_outlined, size: 16),
                label: const Text('Sleep 30m'),
                onPressed: () => widget.onSleep(30),
              ),
              ActionChip(
                avatar: const Icon(Icons.close, size: 16),
                label: const Text('Cancel sleep'),
                onPressed: () => widget.onSleep(null),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
    ),
  );
}

enum _FitMode {
  normal,
  zoom,
  fit,
  portrait;

  BoxFit get box => switch (this) {
    _FitMode.normal => BoxFit.contain,
    _FitMode.zoom => BoxFit.cover,
    _FitMode.fit => BoxFit.fitWidth,
    _FitMode.portrait => BoxFit.cover,
  };

  IconData get icon => switch (this) {
    _FitMode.normal => Icons.aspect_ratio_rounded,
    _FitMode.zoom => Icons.zoom_out_map_rounded,
    _FitMode.fit => Icons.fit_screen_rounded,
    _FitMode.portrait => Icons.crop_portrait_rounded,
  };

  String get label => switch (this) {
    _FitMode.normal => 'Resize: Normal',
    _FitMode.zoom => 'Resize: Zoom',
    _FitMode.fit => 'Resize: Fit to screen',
    _FitMode.portrait => 'Resize: Shorts (9:16)',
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
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Row(
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Widget>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snap.hasError) {
                    return Center(
                      child: Text(
                        'Could not load. ${snap.error}',
                        textAlign: TextAlign.center,
                      ),
                    );
                  }
                  final children = snap.data ?? const <Widget>[];
                  return ListView(children: children);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
