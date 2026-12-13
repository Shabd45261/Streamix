import 'package:flutter/widgets.dart';

/// What the current playback engine can actually do.
///
/// The UI shows only what a capability allows: unsupported controls are
/// hidden or disabled with a tooltip, never rendered broken. The values are
/// filled by the engine adapter (video_player/ExoPlayer on Android,
/// video_player_media_kit/libmpv on Windows), so screens never branch on the
/// platform or the engine.
@immutable
class PlayerCapabilities {
  final bool hasQualityList;
  final bool hasAudioTracks;
  final bool hasSubtitleTracks;
  final bool hasChapters;
  final bool hasThumbnailSprites;
  final bool hasNextEpisode;
  final bool supportsPiP;
  final bool supportsCast;
  final bool supportsSpeed;
  final bool supportsVolume;
  final bool supportsAspect;

  const PlayerCapabilities({
    this.hasQualityList = false,
    this.hasAudioTracks = false,
    this.hasSubtitleTracks = false,
    this.hasChapters = false,
    this.hasThumbnailSprites = false,
    this.hasNextEpisode = false,
    this.supportsPiP = false,
    this.supportsCast = false,
    this.supportsSpeed = true,
    this.supportsVolume = true,
    this.supportsAspect = false,
  });
}

/// A buffered span of the timeline, in app types so the engine's own range
/// class never reaches the UI.
@immutable
class PlayerBufferedRange {
  final Duration start;
  final Duration end;
  const PlayerBufferedRange(this.start, this.end);

  @override
  bool operator ==(Object other) =>
      other is PlayerBufferedRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// The only playback surface UI code may talk to.
///
/// Engine types (`VideoPlayerController`, media_kit players) stay behind this
/// interface: a screen reads state, sends commands and asks for a video
/// surface widget, but never imports the engine. [PlayerSession] is the app's
/// implementation today; swapping the engine means changing it, not the UI.
abstract interface class PlayerController {
  PlayerCapabilities get capabilities;

  /// True once a video is decoded and ready to render.
  bool get hasVideo;
  bool get isPlaying;
  bool get isBuffering;
  Duration get position;
  Duration get duration;

  /// Buffered spans for the seek bar's secondary track.
  List<PlayerBufferedRange> get buffered;

  /// Engine volume, 0..1, and a mute flag kept separately so unmuting restores
  /// the previous level.
  double get volume;
  bool get muted;

  /// Width / height of the current video, 16:9 when unknown.
  double get aspectRatio;

  /// Decoded size of the current video, [Size.zero] when unknown.
  Size get videoSize;

  /// Ticks every time playback state (position, playing, buffer) changes.
  /// Listen to it instead of the engine's own value listenable.
  Listenable get playbackTicker;

  /// The video widget itself, so callers never see the engine type.
  Widget buildSurface(BuildContext context);

  void play();
  void pause();
  void togglePlay();
  Future<bool> seekBy(int seconds);
  void seekTo(Duration position);
  void setSpeed(double value);
  void setVolume(double value);
  void setMuted(bool value);
}
