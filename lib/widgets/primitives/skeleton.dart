import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../../design/tokens.dart';

/// Which card shape a skeleton mirrors. The proportions here match the real
/// cards in `cards.dart`, so a loading lane never reflows when data lands.
enum SkeletonKind { poster, video, short }

/// One shimmering block. Colours come from the theme (never hard-coded), the
/// radius from [Radii]. With no size it fills the space it is given.
class SkeletonBox extends StatelessWidget {
  final double? width;
  final double? height;
  final double radius;

  const SkeletonBox({super.key, this.width, this.height, this.radius = Radii.thumb});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final highlight = Color.lerp(scheme.surfaceContainerHighest, scheme.onSurface, .10) ?? scheme.surfaceContainerHighest;
    final box = width == null && height == null
        ? const SizedBox.expand()
        : SizedBox(width: width, height: height);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Shimmer.fromColors(
        baseColor: scheme.surfaceContainerHighest,
        highlightColor: highlight,
        child: ColoredBox(color: scheme.surfaceContainerHigh, child: box),
      ),
    );
  }
}

/// Poster skeleton: 2:3 artwork plus two title lines.
class SkeletonPoster extends StatelessWidget {
  final double width;
  final bool showTitle;

  const SkeletonPoster({super.key, this.width = 160, this.showTitle = true});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AspectRatio(aspectRatio: 2 / 3, child: SkeletonBox(radius: Radii.poster)),
          if (showTitle) ...[
            const SizedBox(height: Space.s),
            const SkeletonBox(height: 12, radius: Radii.inner),
            const SizedBox(height: Space.xs),
            const FractionallySizedBox(widthFactor: .6, child: SkeletonBox(height: 10, radius: Radii.inner)),
          ],
        ],
      ),
    );
  }
}

/// Video skeleton: 16:9 thumbnail, channel avatar and two meta lines.
class SkeletonVideo extends StatelessWidget {
  final double width;
  final bool showTitle;
  final bool showProgress;

  const SkeletonVideo({super.key, this.width = 240, this.showTitle = true, this.showProgress = false});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AspectRatio(aspectRatio: 16 / 9, child: SkeletonBox(radius: Radii.thumb)),
          if (showTitle) ...[
            const SizedBox(height: Space.s),
            Row(
              children: [
                const SkeletonBox(width: 30, height: 30, radius: Radii.pill),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SkeletonBox(height: 12, radius: Radii.inner),
                      const SizedBox(height: Space.xs),
                      const FractionallySizedBox(widthFactor: .6, child: SkeletonBox(height: 10, radius: Radii.inner)),
                    ],
                  ),
                ),
              ],
            ),
            if (showProgress) ...[
              const SizedBox(height: Space.s),
              const SkeletonBox(height: 6, radius: Radii.pill),
            ],
          ],
        ],
      ),
    );
  }
}

/// Short skeleton: 9:16 artwork with the caption block baked in.
class SkeletonShort extends StatelessWidget {
  final double width;

  const SkeletonShort({super.key, this.width = 130});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: const AspectRatio(aspectRatio: 9 / 16, child: SkeletonBox(radius: Radii.poster)),
    );
  }
}

/// A loading swimlane: section-title line plus one row of cards, exactly the
/// shape the real lane will take.
class SkeletonLane extends StatelessWidget {
  final SkeletonKind kind;
  final int cards;
  final double cardWidth;
  final bool showTitle;

  const SkeletonLane({
    super.key,
    this.kind = SkeletonKind.poster,
    this.cards = 4,
    this.cardWidth = 0,
    this.showTitle = true,
  });

  double get _width => cardWidth > 0
      ? cardWidth
      : switch (kind) {
          SkeletonKind.poster => 160,
          SkeletonKind.video => 240,
          SkeletonKind.short => 130,
        };

  double get _height => switch (kind) {
        SkeletonKind.poster => _width * 1.5 + 46,
        SkeletonKind.video => _width * 9 / 16 + 46,
        SkeletonKind.short => _width * 16 / 9,
      };

  Widget _card() => switch (kind) {
        SkeletonKind.poster => SkeletonPoster(width: _width),
        SkeletonKind.video => SkeletonVideo(width: _width),
        SkeletonKind.short => SkeletonShort(width: _width),
      };

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showTitle)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: Space.page),
            child: SkeletonBox(width: 150, height: 20, radius: Radii.inner),
          ),
        if (showTitle) const SizedBox(height: Space.m),
        SizedBox(
          height: _height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: Space.pagePadding,
            itemCount: cards,
            separatorBuilder: (_, _) => const SizedBox(width: Space.l),
            itemBuilder: (_, _) => _card(),
          ),
        ),
      ],
    );
  }
}

/// Loading hero: the full-bleed block the Home screen opens with.
class SkeletonHero extends StatelessWidget {
  final double height;

  const SkeletonHero({super.key, this.height = 230});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: Space.pagePadding,
      child: SizedBox(height: height, child: const SkeletonBox(radius: Radii.card)),
    );
  }
}

/// Loading grid for search results and library shelves.
class SkeletonGrid extends StatelessWidget {
  final int count;
  final int columns;
  final double childAspectRatio;

  const SkeletonGrid({super.key, this.count = 6, this.columns = 3, this.childAspectRatio = .5});

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: columns,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: Space.pagePadding,
      mainAxisSpacing: Space.l,
      crossAxisSpacing: Space.l,
      childAspectRatio: childAspectRatio,
      children: [for (var i = 0; i < count; i++) const SkeletonPoster(width: double.infinity)],
    );
  }
}
