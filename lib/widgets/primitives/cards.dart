import 'package:flutter/material.dart';

import '../../design/tokens.dart';
import '../../models.dart';
import '../common.dart';
import 'spring_tap.dart';

/// The card family: one design for every shelf in the app.
///
/// * [PosterCard]  — 2:3 movie/series artwork ([Radii.poster])
/// * [VideoCard]   — 16:9 YouTube-style thumbnail + channel row
/// * [ShortCard]   — 9:16 vertical short with baked-in caption
/// * [ContinueCard] — 16:9 thumbnail with a resume progress bar
///
/// All four wrap their child in [SpringTap] and share the [Hero] tag format
/// `media-<id>-<type>`, so detail transitions keep working when screens adopt
/// them. Note: `widgets/common.dart` still defines the legacy `VideoCard` and
/// `ShortCard` — a file that needs both must hide one on import.
class PosterCard extends StatelessWidget {
  final MediaItem item;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double width;
  final bool showTitle;
  final bool showRating;

  const PosterCard({
    super.key,
    required this.item,
    this.onTap,
    this.onLongPress,
    this.width = 160,
    this.showTitle = true,
    this.showRating = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return SpringTap(
      onTap: onTap,
      onLongPress: onLongPress,
      semanticsLabel: item.title,
      ringRadius: const BorderRadius.all(Radius.circular(Radii.poster)),
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Hero(
              tag: 'media-${item.id}-${item.type}',
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(Radii.poster)),
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetImage(item.poster.isNotEmpty ? item.poster : item.backdrop),
                      if (showRating && item.rating.isNotEmpty)
                        Positioned(left: Space.s, top: Space.s, child: RatingChip(rating: item.rating)),
                      if (item.duration.isNotEmpty)
                        Positioned(
                          right: Space.s,
                          bottom: Space.s,
                          child: _Badge(text: item.duration),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (showTitle) ...[
              const SizedBox(height: Space.s),
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.titleSmall?.copyWith(color: scheme.onSurface, height: 1.2),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 16:9 video card with the channel row under the thumbnail.
class VideoCard extends StatelessWidget {
  final MediaItem item;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onChannelTap;
  final double width;
  final double? progress;
  final bool showBadge;

  const VideoCard({
    super.key,
    required this.item,
    required this.onTap,
    this.onLongPress,
    this.onChannelTap,
    this.width = 270,
    this.progress,
    this.showBadge = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final meta = [item.channelName, item.views, item.uploaded].where((e) => e.isNotEmpty).join(' • ');
    return SpringTap(
      onTap: onTap,
      onLongPress: onLongPress,
      semanticsLabel: item.title,
      ringRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Hero(
              tag: 'media-${item.id}-${item.type}',
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetImage(item.poster.isNotEmpty ? item.poster : item.backdrop, fallback: Icons.play_circle_outline),
                      if (showBadge && (item.type == 'youtube' || item.type == 'short'))
                        const Positioned(left: Space.s, top: Space.s, child: _Badge(text: 'YT')),
                      if (item.duration.isNotEmpty)
                        Positioned(
                          right: Space.xs,
                          bottom: Space.xs,
                          child: _Badge(text: item.duration),
                        ),
                      if (progress != null && progress! > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 4,
                            backgroundColor: scheme.surface.withValues(alpha: .7),
                            color: scheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: Space.s),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _channel(
                  item,
                  ChannelAvatar(
                    channelId: item.channelId,
                    avatarUrl: item.channelAvatar,
                    name: item.channelName,
                    radius: 15,
                  ),
                ),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(color: scheme.onSurface, height: 1.2),
                      ),
                      const SizedBox(height: Space.xxs),
                      _channel(
                        item,
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _channel(MediaItem item, Widget child) {
    if (onChannelTap == null || (item.channelId.isEmpty && item.channelName.isEmpty)) return child;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onChannelTap, child: child);
  }
}

/// 9:16 short card with the caption and channel baked into the artwork.
class ShortCard extends StatelessWidget {
  final ShortItem item;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double width;
  final bool showViews;

  const ShortCard({
    super.key,
    required this.item,
    this.onTap,
    this.onLongPress,
    this.width = 130,
    this.showViews = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return SpringTap(
      onTap: onTap,
      onLongPress: onLongPress,
      semanticsLabel: item.title,
      ringRadius: const BorderRadius.all(Radius.circular(Radii.poster)),
      child: SizedBox(
        width: width,
        child: ClipRRect(
          borderRadius: const BorderRadius.all(Radius.circular(Radii.poster)),
          child: AspectRatio(
            aspectRatio: 9 / 16,
            child: Stack(
              fit: StackFit.expand,
              children: [
                NetImage(item.thumbnail, fallback: Icons.play_circle_outline),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [.45, 1],
                      colors: [Colors.transparent, scheme.surface.withValues(alpha: .88)],
                    ),
                  ),
                ),
                Positioned(
                  left: Space.m,
                  right: Space.m,
                  bottom: Space.m,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(color: scheme.onSurface, fontSize: 12, height: 1.2),
                      ),
                      const SizedBox(height: Space.xs),
                      Row(
                        children: [
                          ChannelAvatar(
                            channelId: item.channelId,
                            avatarUrl: item.channelAvatar,
                            name: item.channelName,
                            radius: 8,
                          ),
                          const SizedBox(width: Space.xs),
                          Expanded(
                            child: Text(
                              item.channelName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontSize: 10),
                            ),
                          ),
                        ],
                      ),
                      if (showViews && item.views.isNotEmpty) ...[
                        const SizedBox(height: Space.xxs),
                        Text(
                          item.views,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontSize: 10),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Continue-watching card: 16:9 artwork with a resume bar under it.
class ContinueCard extends StatelessWidget {
  final MediaItem item;
  final double progress;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double width;
  final String? meta;

  const ContinueCard({
    super.key,
    required this.item,
    required this.progress,
    this.onTap,
    this.onLongPress,
    this.width = 270,
    this.meta,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final percent = (progress * 100).clamp(0, 100).round();
    final line = meta ?? [item.subtitle, item.typeLabel].where((e) => e.isNotEmpty).join(' • ');
    return SpringTap(
      onTap: onTap,
      onLongPress: onLongPress,
      semanticsLabel: item.title,
      ringRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Hero(
              tag: 'media-${item.id}-${item.type}',
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetImage(item.poster.isNotEmpty ? item.poster : item.backdrop, fallback: Icons.play_circle_outline),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LinearProgressIndicator(
                          value: progress.clamp(0, 1).toDouble(),
                          minHeight: 4,
                          backgroundColor: scheme.surface.withValues(alpha: .7),
                          color: scheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: Space.s),
            Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.titleSmall?.copyWith(color: scheme.onSurface, height: 1.2),
            ),
            const SizedBox(height: Space.xxs),
            Row(
              children: [
                Icon(Icons.play_circle_outline, size: Sizes.iconSmall, color: scheme.primary),
                const SizedBox(width: Space.xs),
                Expanded(
                  child: Text(
                    line.isEmpty ? '$percent%' : '$percent% • $line',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ],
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
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.xxs),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: .8),
        borderRadius: const BorderRadius.all(Radius.circular(Radii.inner)),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w800,
              letterSpacing: .4,
            ),
      ),
    );
  }
}
