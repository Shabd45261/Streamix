import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/motion.dart';
import '../design/tokens.dart';
import '../utils/chapters.dart';
import 'player_controller.dart';

/// Material 3 Expressive seek bar.
///
/// Layers, bottom to top: buffered spans, chapter ticks, the played track with
/// its wave, and the thumb. On pointer devices a hover preview shows the time
/// and the chapter under the cursor; dragging scrubs with a live value while
/// the commit happens on release. It is focusable, so keyboard users can nudge
/// 5 s with the arrows and 30 s with Page Up/Down.
class PlayerSeekBar extends StatefulWidget {
  final Duration position;
  final Duration duration;
  final List<PlayerBufferedRange> buffered;
  final List<ChapterMark> chapters;
  final ValueChanged<Duration> onChanged;
  final ValueChanged<Duration> onChangeEnd;

  /// Compact drops the height for the inline Watch page bar.
  final bool compact;

  const PlayerSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onChanged,
    required this.onChangeEnd,
    this.buffered = const [],
    this.chapters = const [],
    this.compact = false,
  });

  @override
  State<PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends State<PlayerSeekBar> {
  static const _gutter = 12.0;

  Duration? _dragValue;
  double? _hoverX;
  double _pressX = 0;
  bool _focused = false;
  double _width = 0;
  final FocusNode _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  double get _height => widget.compact ? 32 : 44;

  Duration get _shown => _dragValue ?? widget.position;

  double get _trackWidth => math.max(1, _width - _gutter * 2);

  Duration _timeAt(double x) {
    final maxMs = widget.duration.inMilliseconds;
    if (maxMs <= 0) return Duration.zero;
    final fraction = ((x - _gutter) / _trackWidth).clamp(0.0, 1.0);
    return Duration(milliseconds: (fraction * maxMs).round());
  }

  void _preview(double localX) => setState(() => _hoverX = localX);

  void _endPreview() => setState(() => _hoverX = null);

  void _begin(double localX) {
    if (widget.duration <= Duration.zero) return;
    _focus.requestFocus();
    _pressX = localX;
    setState(() => _dragValue = _timeAt(localX));
  }

  void _update(double localX) {
    _pressX = localX;
    final value = _timeAt(localX);
    setState(() => _dragValue = value);
    widget.onChanged(value);
  }

  void _commit() {
    final value = _dragValue;
    setState(() => _dragValue = null);
    if (value != null) widget.onChangeEnd(value);
    setState(() => _hoverX = _pressX);
  }

  void _nudge(Duration delta) {
    final max = widget.duration;
    var next = widget.position + delta;
    if (next < Duration.zero) next = Duration.zero;
    if (max > Duration.zero && next > max) next = max;
    widget.onChanged(next);
    widget.onChangeEnd(next);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final calm = MotionScope.calmOf(context);
    final hint = chapterAt(widget.chapters, _hoverX == null ? _shown : _timeAt(_hoverX!));

    return LayoutBuilder(builder: (context, box) {
      _width = box.maxWidth;
      return FocusableActionDetector(
        focusNode: _focus,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowLeft): _NudgeIntent(-5),
          SingleActivator(LogicalKeyboardKey.arrowRight): _NudgeIntent(5),
          SingleActivator(LogicalKeyboardKey.pageUp): _NudgeIntent(30),
          SingleActivator(LogicalKeyboardKey.pageDown): _NudgeIntent(-30),
        },
        actions: {
          _NudgeIntent: CallbackAction<_NudgeIntent>(
            onInvoke: (intent) {
              _nudge(Duration(seconds: intent.seconds));
              return null;
            },
          ),
        },
        child: Semantics(
          slider: true,
          label: 'Seek',
          value: '${clock(_shown)} of ${clock(widget.duration)}',
          increasedValue: clock(_shown + const Duration(seconds: 5)),
          decreasedValue: clock(_shown - const Duration(seconds: 5)),
          onIncrease: () => _nudge(const Duration(seconds: 5)),
          onDecrease: () => _nudge(const Duration(seconds: -5)),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onHover: (e) => _preview(e.localPosition.dx),
            onExit: (_) => _endPreview(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _begin(d.localPosition.dx),
              onTapUp: (_) => _commit(),
              onTapCancel: () => setState(() => _dragValue = null),
              onHorizontalDragStart: (d) => _begin(d.localPosition.dx),
              onHorizontalDragUpdate: (d) => _update(d.localPosition.dx),
              onHorizontalDragEnd: (_) => _commit(),
              onHorizontalDragCancel: () => setState(() => _dragValue = null),
              child: SizedBox(
                height: _height,
                width: box.maxWidth,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _SeekTrackPainter(
                          position: _shown,
                          duration: widget.duration,
                          buffered: widget.buffered,
                          chapters: widget.chapters,
                          active: scheme.primary,
                          base: scheme.onSurface.withValues(alpha: .18),
                          bufferedColor: scheme.onSurface.withValues(alpha: .34),
                          tick: scheme.onSurface.withValues(alpha: .42),
                          hover: _hoverX,
                          gutter: _gutter,
                          wave: calm ? 0 : 1.5,
                          focused: _focused,
                          focusColor: scheme.primary,
                        ),
                      ),
                    ),
                    if (_hoverX != null && widget.duration > Duration.zero)
                      _HoverPreview(
                        time: _timeAt(_hoverX!),
                        chapter: hint?.title,
                        left: _hoverX!,
                        maxWidth: box.maxWidth,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _NudgeIntent extends Intent {
  final int seconds;
  const _NudgeIntent(this.seconds);
}

class _HoverPreview extends StatelessWidget {
  final Duration time;
  final String? chapter;
  final double left;
  final double maxWidth;

  const _HoverPreview({
    required this.time,
    required this.left,
    required this.maxWidth,
    this.chapter,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const width = 108.0;
    final x = left.clamp(width / 2, math.max(width / 2, maxWidth - width / 2));
    return Positioned(
      left: x - width / 2,
      bottom: 34,
      width: width,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: const BorderRadius.all(Radius.circular(Radii.inner * 2)),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: 6),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(clock(time), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: scheme.onSurface)),
              if (chapter != null && chapter!.isNotEmpty)
                Text(
                  chapter!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _SeekTrackPainter extends CustomPainter {
  final Duration position;
  final Duration duration;
  final List<PlayerBufferedRange> buffered;
  final List<ChapterMark> chapters;
  final Color active;
  final Color base;
  final Color bufferedColor;
  final Color tick;
  final Color focusColor;
  final double? hover;
  final double gutter;
  final double wave;
  final bool focused;

  _SeekTrackPainter({
    required this.position,
    required this.duration,
    required this.buffered,
    required this.chapters,
    required this.active,
    required this.base,
    required this.bufferedColor,
    required this.tick,
    required this.focusColor,
    required this.hover,
    required this.gutter,
    required this.wave,
    required this.focused,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width - gutter * 2;
    if (width <= 0) return;
    final centerY = size.height / 2;
    final maxMs = duration.inMilliseconds;

    // Base track.
    final basePaint = Paint()..color = base;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(gutter, centerY - 2, width, 4),
        const Radius.circular(Radii.pill),
      ),
      basePaint,
    );

    if (maxMs <= 0) return;
    double xFor(Duration d) => gutter + (d.inMilliseconds / maxMs).clamp(0.0, 1.0) * width;

    // Buffered spans sit under the played wave.
    final bufPaint = Paint()..color = bufferedColor;
    for (final range in buffered) {
      final start = xFor(range.start);
      final end = xFor(range.end);
      if (end <= start) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(start, centerY - 2, end, centerY + 2), const Radius.circular(Radii.pill)),
        bufPaint,
      );
    }

    // Chapter ticks.
    final tickPaint = Paint()..color = tick;
    for (final chapter in chapters) {
      final x = xFor(chapter.at);
      if (x <= gutter + 1 || x >= gutter + width - 1) continue;
      canvas.drawRect(Rect.fromCenter(center: Offset(x, centerY), width: 1.5, height: 10), tickPaint);
    }

    // Played portion with the expressive wave along its top edge.
    final playedX = xFor(position);
    if (playedX > gutter) {
      final path = Path()..moveTo(gutter, centerY + 2.5);
      const step = 3.0;
      for (var x = gutter; x <= playedX; x += step) {
        final y = centerY - 2.5 + math.sin((x - gutter) / 7) * wave;
        path.lineTo(x, y);
      }
      path.lineTo(playedX, centerY + 2.5);
      path.close();
      canvas.drawPath(path, Paint()..color = active);
    }

    // Hover guide.
    final hoverX = hover;
    if (hoverX != null && hoverX >= gutter && hoverX <= gutter + width) {
      canvas.drawRect(
        Rect.fromCenter(center: Offset(hoverX, centerY), width: 1, height: 14),
        Paint()..color = active.withValues(alpha: .45),
      );
    }

    // Focus ring.
    if (focused) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(gutter - 3, centerY - 8, width + 6, 16),
          const Radius.circular(Radii.pill),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = focusColor.withValues(alpha: .8),
      );
    }

    // Thumb.
    final thumbX = xFor(position);
    final hovering = hover != null;
    final r = hovering ? 7.5 : 6.0;
    canvas.drawCircle(Offset(thumbX, centerY), r + 2.5, Paint()..color = active.withValues(alpha: .22));
    canvas.drawCircle(Offset(thumbX, centerY), r, Paint()..color = active);
  }

  @override
  bool shouldRepaint(covariant _SeekTrackPainter old) =>
      old.position != position ||
      old.duration != duration ||
      old.buffered != buffered ||
      old.chapters != chapters ||
      old.hover != hover ||
      old.focused != focused ||
      old.active != active ||
      old.wave != wave;
}
