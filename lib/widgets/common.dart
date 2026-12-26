import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shimmer/shimmer.dart';
import '../models.dart';
import '../profiles/profile_spec.dart';
import '../services/dominant_color.dart';
import '../services/youtube.dart';
import '../theme.dart';

class NetImage extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final IconData fallback;
  final Map<String, String>? headers;
  const NetImage(this.url, {super.key, this.fit = BoxFit.cover, this.width, this.height, this.fallback = Icons.movie_outlined, this.headers});
  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return _fb();
    final h = headers ??
        (url.contains('fikfap') || url.contains('bcdn') || url.contains('b-cdn') || url.contains('redgifs')
            ? {'Referer': 'https://fikfap.com/', 'Origin': 'https://fikfap.com', 'User-Agent': 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 Chrome/124.0.0.0 Mobile Safari/537.36'}
            : null);
    return CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      width: width,
      height: height,
      httpHeaders: h,
      fadeInDuration: const Duration(milliseconds: 180),
      placeholder: (_, __) => ShimmerBox(width: width, height: height),
      errorWidget: (_, __, ___) => _fb(),
    );
  }

  Widget _fb() => Container(
        width: width,
        height: height,
        color: AppColors.surface2,
        alignment: Alignment.center,
        child: Icon(fallback, color: AppColors.muted, size: 28),
      );
}

class ShimmerBox extends StatelessWidget {
  final double? width;
  final double? height;
  final double radius;
  const ShimmerBox({super.key, this.width, this.height, this.radius = 12});
  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Shimmer.fromColors(
        baseColor: AppColors.surface2,
        highlightColor: const Color(0xFF2B2B35),
        child: Container(width: width ?? double.infinity, height: height ?? double.infinity, color: AppColors.surface2),
      ),
    );
  }
}

class Avatar extends StatelessWidget {
  final String url;
  final String name;
  final double radius;
  const Avatar({super.key, required this.url, required this.name, this.radius = 16});
  @override
  Widget build(BuildContext context) {
    final initial = name.replaceFirst('@', '').trim();
    final letter = initial.isNotEmpty ? initial[0].toUpperCase() : '?';
    final headers = (url.contains('fikfap') || url.contains('bcdn') || url.contains('b-cdn') || url.contains('redgifs'))
        ? const {
            'Referer': 'https://fikfap.com/',
            'Origin': 'https://fikfap.com',
            'User-Agent': 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 Chrome/124.0.0.0 Mobile Safari/537.36',
          }
        : null;
    // foregroundImage draws over the child, so the letter is only visible
    // as a fallback when there is no image or it fails to load.
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.surface2,
      foregroundImage: url.isNotEmpty ? CachedNetworkImageProvider(url, headers: headers) : null,
      onForegroundImageError: url.isNotEmpty ? (_, __) {} : null,
      child: Text(
        letter,
        style: TextStyle(fontSize: radius * .8, fontWeight: FontWeight.w700, color: AppColors.text),
      ),
    );
  }
}

/// Channel avatar that resolves the channel logo lazily and caches it.
/// Used where the list item only carries a channel id (home rows, shorts).
class ChannelAvatar extends StatefulWidget {
  final String channelId;
  final String avatarUrl;
  final String name;
  final double radius;
  final bool lookup;
  const ChannelAvatar({super.key, required this.channelId, required this.name, this.avatarUrl = '', this.radius = 14, this.lookup = false});

  @override
  State<ChannelAvatar> createState() => _ChannelAvatarState();
}

class _ChannelAvatarState extends State<ChannelAvatar> {
  String _url = '';

  @override
  void initState() {
    super.initState();
    _url = widget.avatarUrl;
    _load();
  }

  @override
  void didUpdateWidget(covariant ChannelAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarUrl != widget.avatarUrl && widget.avatarUrl.isNotEmpty) _url = widget.avatarUrl;
    if (oldWidget.channelId != widget.channelId) _load();
  }

  Future<void> _load() async {
    if (!widget.lookup || _url.isNotEmpty || widget.channelId.isEmpty) return;
    final url = await YoutubeService.channelAvatar(widget.channelId);
    if (mounted && url.isNotEmpty) setState(() => _url = url);
  }

  @override
  Widget build(BuildContext context) => Avatar(url: _url, name: widget.name, radius: widget.radius);
}

class SectionTitle extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const SectionTitle(this.title, {super.key, this.action, this.onAction});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 10, 10),
      child: Row(
        children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
          if (action != null)
            TextButton(
              onPressed: onAction,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(action!, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                const Icon(Icons.chevron_right, size: 18, color: AppColors.muted),
              ]),
            ),
        ],
      ),
    );
  }
}

class RatingChip extends StatelessWidget {
  final String rating;
  const RatingChip({super.key, required this.rating});
  @override
  Widget build(BuildContext context) {
    if (rating.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.star_rounded, size: 12, color: Color(0xFFFFC857)),
        const SizedBox(width: 3),
        Text(rating, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// YouTube-style video card. Movie/series cards use 2:3 posters,
/// YouTube items use 16:9 thumbnails.
class VideoCard extends StatelessWidget {
  final MediaItem item;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final VoidCallback? onChannelTap;
  final double width;
  final double? progress;
  const VideoCard({super.key, required this.item, required this.onTap, this.onLongPress, this.onSecondaryTap, this.onChannelTap, this.width = 270, this.progress});
  @override
  Widget build(BuildContext context) {
    final poster = item.isMovieLike;
    final isYt = item.type == 'youtube' || item.type == 'short';
    return PressableScale(
      onTap: onTap,
      onLongPress: onLongPress,
      onSecondaryTap: onSecondaryTap ?? onLongPress,
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Hero(
              tag: 'media-${item.id}-${item.type}',
              child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AspectRatio(
                aspectRatio: poster ? 2 / 3 : 16 / 9,
                child: Stack(fit: StackFit.expand, children: [
                  NetImage(item.poster.isNotEmpty ? item.poster : item.backdrop, fit: BoxFit.cover),
                  if (isYt)
                    const Positioned(
                      left: 8,
                      top: 8,
                      child: _Badge(text: 'YT'),
                    ),
                  if (item.duration.isNotEmpty && !poster)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: _Badge(text: item.duration),
                    ),
                  if (progress != null && progress! > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(value: progress, minHeight: 3, backgroundColor: Colors.black45, color: AppColors.accent),
                    ),
                ]),
              ),
            )),
            const SizedBox(height: 8),
            if (isYt)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _channelTap(ChannelAvatar(channelId: item.channelId, avatarUrl: item.channelAvatar, name: item.channelName, radius: 15)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, height: 1.25)),
                    const SizedBox(height: 2),
                    _channelTap(Text(
                      [item.channelName, item.views, item.uploaded].where((e) => e.isNotEmpty).join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.muted, fontSize: 11),
                    )),
                  ]),
                ),
              ])
            else
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, height: 1.25)),
                const SizedBox(height: 4),
                Row(children: [
                  if (item.rating.isNotEmpty) RatingChip(rating: item.rating),
                  if (item.rating.isNotEmpty) const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      [item.subtitle, item.type == 'series' ? 'Series' : 'Movie'].where((e) => e.isNotEmpty).join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.muted, fontSize: 11),
                    ),
                  ),
                ]),
              ]),
          ],
        ),
      ),
    );
  }

  Widget _channelTap(Widget child) {
    if (onChannelTap == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onChannelTap,
      child: child,
    );
  }
}

/// Scales a card slightly while pressed and adds a haptic buzz for long-press.
class PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  const PressableScale({super.key, required this.child, this.onTap, this.onLongPress, this.onSecondaryTap});

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;
  bool _focused = false;

  void _setPressed(bool value) {
    if (_pressed == value || !mounted) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null || widget.onSecondaryTap != null;
    return FocusableActionDetector(
      enabled: enabled,
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
          widget.onTap?.call();
          return null;
        }),
      },
      onShowFocusHighlight: (value) {
        if (mounted && _focused != value) setState(() => _focused = value);
      },
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _setPressed(true),
          onTapCancel: () => _setPressed(false),
          onTapUp: (_) => _setPressed(false),
          onTap: widget.onTap,
          onSecondaryTap: widget.onSecondaryTap ?? widget.onLongPress,
          onLongPress: widget.onLongPress == null
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  widget.onLongPress!();
                },
          onLongPressEnd: widget.onLongPress == null ? null : (_) => _setPressed(false),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            foregroundDecoration: _focused
                ? BoxDecoration(
                    border: Border.all(color: AppColors.accent, width: 2),
                    borderRadius: BorderRadius.circular(14),
                  )
                : null,
            child: AnimatedScale(
              scale: _pressed ? 1.03 : 1,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge({required this.text});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .72), borderRadius: BorderRadius.circular(5)),
      child: Text(text, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: .4)),
    );
  }
}

/// Vertical 9:16 shorts card.
class ShortCard extends StatelessWidget {
  final ShortItem item;
  final VoidCallback onTap;
  final double width;
  final bool showViews;
  const ShortCard({super.key, required this.item, required this.onTap, this.width = 130, this.showViews = false});
  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(fit: StackFit.expand, children: [
            AspectRatio(aspectRatio: 9 / 16, child: NetImage(item.thumbnail, fallback: Icons.play_circle_outline)),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87], stops: [.5, 1]),
              ),
            ),
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, height: 1.2)),
                const SizedBox(height: 5),
                Row(children: [
                  ChannelAvatar(channelId: item.channelId, avatarUrl: item.channelAvatar, name: item.channelName, radius: 8, lookup: item.source == 'youtube'),
                  const SizedBox(width: 5),
                  Expanded(child: Text(item.channelName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppColors.muted))),
                ]),
                if (showViews && item.views.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(item.views, style: const TextStyle(fontSize: 9.5, color: AppColors.muted)),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Material 3 multi-browse carousel hero.
class HeroCarousel extends StatefulWidget {
  final List<MediaItem> items;
  final void Function(MediaItem) onTap;
  final void Function(MediaItem)? onPlay;
  final double height;

  /// Chooses the hero treatment: [HeroStyle.posterBackdrop] fills the cell
  /// with cinematic artwork, [HeroStyle.videoThumbnail] centres a 16:9
  /// thumbnail on the surface like a giant video card.
  final HeroStyle style;

  const HeroCarousel({super.key, required this.items, required this.onTap, this.onPlay, this.height = 330, this.style = HeroStyle.posterBackdrop});

  @override
  State<HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends State<HeroCarousel> {
  final _controller = CarouselController();
  final _focusNode = FocusNode();
  int _index = 0;
  bool _focused = false;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _move(int delta) {
    if (widget.items.isEmpty) return;
    final next = (_index + delta).clamp(0, widget.items.length - 1);
    if (next == _index) return;
    setState(() => _index = next);
    _controller.animateToItem(next, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight) {
      _move(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _move(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) {
      if (widget.items.isNotEmpty) widget.onTap(widget.items[_index.clamp(0, widget.items.length - 1)]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    return Focus(
      focusNode: _focusNode,
      onKeyEvent: _onKey,
      onFocusChange: (v) => setState(() => _focused = v),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          border: Border.all(color: _focused ? AppColors.accent : Colors.transparent, width: 2),
          borderRadius: BorderRadius.circular(24),
        ),
        child: SizedBox(
          height: widget.height,
          child: CarouselView.weighted(
            controller: _controller,
            flexWeights: const [7, 2],
            onIndexChanged: (i) {
              if (i != _index) setState(() => _index = i);
            },
            onTap: (i) {
              setState(() => _index = i);
              widget.onTap(widget.items[i]);
            },
            children: [
              for (final item in widget.items)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: _HeroCard(
                    item: item,
                    style: widget.style,
                    onTap: () => widget.onTap(item),
                    onPlay: () => (widget.onPlay ?? widget.onTap)(item),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroCard extends StatefulWidget {
  final MediaItem item;
  final HeroStyle style;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  const _HeroCard({required this.item, required this.style, required this.onTap, required this.onPlay});

  @override
  State<_HeroCard> createState() => _HeroCardState();
}

class _HeroCardState extends State<_HeroCard> {
  Color? _tint;

  String get _artwork => widget.style == HeroStyle.videoThumbnail
      ? (widget.item.poster.isNotEmpty ? widget.item.poster : widget.item.backdrop)
      : (widget.item.backdrop.isNotEmpty ? widget.item.backdrop : widget.item.poster);

  @override
  void initState() {
    super.initState();
    _resolveTint();
  }

  @override
  void didUpdateWidget(covariant _HeroCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.poster != widget.item.poster || oldWidget.item.backdrop != widget.item.backdrop) {
      _tint = null;
      _resolveTint();
    }
  }

  Future<void> _resolveTint() async {
    final tint = await DominantColor.of(_artwork);
    if (mounted && tint != null) setState(() => _tint = tint);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isYt = item.type == 'youtube' || item.type == 'short';
    final tint = _tint;
    // The artwork's dominant colour tints the actions; plain white/black is
    // the fallback while (or if) extraction fails.
    final playBackground = tint ?? Colors.white;
    final playForeground = tint == null
        ? Colors.black
        : (ThemeData.estimateBrightnessForColor(tint) == Brightness.dark ? Colors.white : Colors.black);
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Stack(fit: StackFit.expand, children: [
        NetImage(_artwork, fit: BoxFit.cover),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Color(0x33000000), Color(0xF2000000)],
              stops: [.3, .6, 1],
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 14,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, height: 1.1)),
            const SizedBox(height: 5),
            Text(
              isYt
                  ? [item.channelName, item.views, item.uploaded].where((e) => e.isNotEmpty).join(' • ')
                  : [item.subtitle, item.type == 'series' ? 'Series' : 'Movie'].where((e) => e.isNotEmpty).join(' • '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.muted, fontSize: 11.5),
            ),
            const SizedBox(height: 10),
            Row(children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: playBackground, foregroundColor: playForeground, visualDensity: VisualDensity.compact),
                onPressed: widget.onPlay,
                icon: Icon(isYt ? Icons.smart_display_outlined : Icons.play_arrow_rounded, size: 18),
                label: Text(isYt ? 'Watch' : 'Play', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              // YouTube items open the Watch page either way, so a second
              // "Details" button would just do the same thing twice.
              if (!isYt) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: Colors.white,
                    side: BorderSide(color: (tint ?? Colors.white).withValues(alpha: .4)),
                  ),
                  onPressed: widget.onTap,
                  icon: const Icon(Icons.info_outline, size: 15),
                  label: const Text('Details'),
                ),
              ],
            ]),
          ]),
        ),
      ]),
    );
    // Both hero styles keep the same full-bleed card; the style only decides
    // which artwork is preferred, so every profile's hero row reads alike.
    return GestureDetector(onTap: widget.onTap, child: card);
  }
}

class LoadingRow extends StatelessWidget {
  const LoadingRow({super.key});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(children: const [
        Expanded(child: ShimmerBox(height: 150)),
        SizedBox(width: 12),
        Expanded(child: ShimmerBox(height: 150)),
      ]),
    );
  }
}

class SkeletonHome extends StatelessWidget {
  const SkeletonHome({super.key});
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: ShimmerBox(height: 230, radius: 22)),
      const SizedBox(height: 18),
      for (var r = 0; r < 2; r++) ...[
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Align(alignment: Alignment.centerLeft, child: ShimmerBox(width: 150, height: 20)),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 190,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: 3,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, __) => const SizedBox(width: 120, child: ShimmerBox(height: 190, radius: 14)),
          ),
        ),
        const SizedBox(height: 16),
      ],
    ]);
  }
}

class EmptyState extends StatelessWidget {
  final String message;
  final IconData icon;
  final VoidCallback? onRetry;
  const EmptyState({super.key, required this.message, this.icon = Icons.wifi_off_rounded, this.onRetry});
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 52, color: AppColors.muted),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
          if (onRetry != null) ...[
            const SizedBox(height: 14),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ]),
      );
}
