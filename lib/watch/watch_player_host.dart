import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../design/tokens.dart';
import '../models.dart';
import '../player/seek_bar.dart';
import '../player_session.dart';
import '../services/system_channel.dart';
import '../widgets/common.dart';

/// The video surface inside the Watch page.
///
/// It renders the active [PlayerSession] directly (so the same playback
/// continues when the page opens or closes) and exposes the small control set
/// the page owns: play/pause, the Expressive seek bar with buffered spans and
/// chapter ticks, picture-in-picture on devices that allow it, and "expand"
/// into the full player. The full player route stays the place for quality,
/// audio, subtitles and gestures.
class WatchPlayerHost extends StatefulWidget {
  final MediaItem item;
  final bool loading;
  final bool failed;
  final VoidCallback onRetry;
  final VoidCallback onExpand;

  const WatchPlayerHost({
    super.key,
    required this.item,
    required this.loading,
    required this.failed,
    required this.onRetry,
    required this.onExpand,
  });

  @override
  State<WatchPlayerHost> createState() => _WatchPlayerHostState();
}

class _WatchPlayerHostState extends State<WatchPlayerHost> {
  /// Live value while the user drags the inline bar; playhead otherwise.
  Duration? _scrubTarget;
  bool _showRemaining = false;

  PlayerSession get _session => context.read<PlayerSession>();

  Future<void> _pip() async {
    final ok = await SystemChannel.enterPip(aspectRatio: _session.aspectRatio);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Picture-in-picture is not available on this device.'),
        ),
      );
    }
  }

  void _commitSeek(Duration value) {
    setState(() => _scrubTarget = null);
    _session.seekWithFailover(value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final session = context.watch<PlayerSession>();
    final ready = session.hasVideo;
    final artwork = widget.item.backdrop.isNotEmpty
        ? widget.item.backdrop
        : widget.item.poster;
    final wide = MediaQuery.sizeOf(context).width >= 520;

    return Hero(
      tag: 'media-${widget.item.id}-${widget.item.type}',
      // Fly the lightweight artwork, never the live video surface.
      flightShuttleBuilder:
          (flightContext, animation, direction, fromContext, toContext) =>
              ClipRRect(
                borderRadius: const BorderRadius.all(
                  Radius.circular(Radii.poster),
                ),
                child: NetImage(
                  artwork,
                  fit: BoxFit.cover,
                  fallback: Icons.play_circle_outline,
                ),
              ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(Radii.poster)),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: ColoredBox(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (ready)
                  Center(
                    child: Semantics(
                      container: true,
                      label: 'Video',
                      value: session.isPlaying ? 'Playing' : 'Paused',
                      child: AspectRatio(
                        aspectRatio: session.aspectRatio,
                        child: session.buildSurface(context),
                      ),
                    ),
                  )
                else ...[
                  if (artwork.isNotEmpty)
                    Opacity(
                      opacity: .45,
                      child: NetImage(
                        artwork,
                        fit: BoxFit.cover,
                        fallback: Icons.play_circle_outline,
                      ),
                    ),
                  Center(
                    child: widget.loading
                        ? const CircularProgressIndicator()
                        : widget.failed
                        ? Padding(
                            padding: const EdgeInsets.all(Space.l),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  color: Colors.white70,
                                  size: 32,
                                ),
                                const SizedBox(height: Space.xs),
                                Flexible(
                                  child: Text(
                                    'This video could not be loaded.\nCheck your connection or try another source.',
                                    textAlign: TextAlign.center,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.bodySmall?.copyWith(
                                      color: Colors.white70,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: Space.s),
                                Wrap(
                                  spacing: Space.s,
                                  runSpacing: Space.xs,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      onPressed: widget.onRetry,
                                      child: const Text('Retry'),
                                    ),
                                    if (session.streams.length > 1)
                                      FilledButton.tonal(
                                        style: FilledButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        onPressed: () => session.switchStream(
                                          (session.streamIndex + 1) %
                                              session.streams.length,
                                        ),
                                        child: const Text('Try another source'),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          )
                        : FilledButton.icon(
                            onPressed: widget.onRetry,
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Play'),
                          ),
                  ),
                ],
                // Tap anywhere on the picture to play/pause. Buttons sit
                // above this layer, so their own taps win.
                if (ready)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: session.togglePlay,
                      child: Semantics(
                        button: true,
                        label: 'Play or pause video',
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                if (ready)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: EdgeInsets.fromLTRB(
                        Space.s,
                        Space.l,
                        Space.s,
                        Space.s,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            Colors.black.withValues(alpha: .78),
                            Colors.transparent,
                          ],
                        ),
                      ),
                      child: AnimatedBuilder(
                        animation: session.playbackTicker,
                        builder: (context, _) {
                          final duration = session.duration;
                          final position = _scrubTarget ?? session.position;
                          return Row(
                            children: [
                              _circle(
                                scheme,
                                session.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                session.togglePlay,
                                session.isPlaying ? 'Pause' : 'Play',
                              ),
                              const SizedBox(width: Space.s),
                              Expanded(
                                child: duration <= Duration.zero
                                    ? const SizedBox.shrink()
                                    : PlayerSeekBar(
                                        compact: true,
                                        position: position,
                                        duration: duration,
                                        buffered: session.buffered,
                                        chapters: session.chapters,
                                        onChanged: (d) =>
                                            setState(() => _scrubTarget = d),
                                        onChangeEnd: _commitSeek,
                                      ),
                              ),
                              if (wide) ...[
                                const SizedBox(width: Space.s),
                                GestureDetector(
                                  onTap: () => setState(
                                    () => _showRemaining = !_showRemaining,
                                  ),
                                  child: Text(
                                    _showRemaining
                                        ? '-${_fmt(duration - position)}'
                                        : _fmt(position),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.white70,
                                    ),
                                  ),
                                ),
                              ],
                              if (session.capabilities.supportsPiP) ...[
                                const SizedBox(width: Space.xs),
                                _circle(
                                  scheme,
                                  Icons.picture_in_picture_alt_rounded,
                                  _pip,
                                  'Picture in picture',
                                ),
                              ],
                              const SizedBox(width: Space.xs),
                              _circle(
                                scheme,
                                Icons.open_in_full_rounded,
                                widget.onExpand,
                                'Open full player',
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _fmt(Duration d) {
    if (d < Duration.zero) d = Duration.zero;
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  Widget _circle(
    ColorScheme scheme,
    IconData icon,
    VoidCallback onTap, [
    String? label,
  ]) {
    return Material(
      color: Colors.black54,
      shape: const CircleBorder(),
      child: IconButton(
        iconSize: Sizes.iconSmall,
        visualDensity: VisualDensity.compact,
        tooltip: label,
        onPressed: onTap,
        icon: Icon(icon, color: Colors.white),
      ),
    );
  }
}
