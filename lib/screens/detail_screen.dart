import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../models.dart';
import '../player_session.dart';
import '../services/castle.dart';
import '../services/provider_registry.dart';
import '../services/youtube.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/library_button.dart';
import '../widgets/media_actions.dart';
import '../widgets/stream_picker.dart';
import 'player_screen.dart';

class DetailScreen extends StatefulWidget {
  final MediaItem item;
  const DetailScreen({super.key, required this.item});
  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  late MediaItem item;
  bool loading = true;
  String? _loadError;
  bool _togglingLibrary = false;
  bool _playBusy = false;
  bool _trailerBusy = false;
  List<MediaItem> recommended = [];
  int? _season;

  @override
  void initState() {
    super.initState();
    item = widget.item;
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        loading = true;
        _loadError = null;
      });
    }
    final registry = ProviderRegistry.instance;
    final extension = registry.providerFromSource(item.source);
    if (item.source.startsWith('ext:') && extension == null) {
      if (!mounted) return;
      setState(() {
        loading = false;
        _loadError = 'The extension "${item.source.substring(4)}" is not loaded. Enable or reinstall it in Settings > Extensions.';
      });
      return;
    }
    if (extension != null) {
      try {
        final detailed = await registry.load(extension, item.id);
        if (!mounted) return;
        setState(() {
          if (detailed != null) {
            item = detailed;
            _loadError = null;
          } else {
            _loadError = registry.lastError ?? '${extension.apiName} could not load this title.';
          }
          recommended = [];
          final seasons = item.episodes.map((e) => e.season).toSet().toList()..sort();
          _season = seasons.isEmpty ? null : seasons.first;
          loading = false;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loadError = ProviderRegistry.describeError(e);
          loading = false;
        });
      }
      return;
    }
    try {
      final detailed = await CastleService.details(item);
      List<MediaItem> recs = const [];
      try {
        recs = await CastleService.catalog(item.type == 'series' ? 'series/trending-series' : 'movie/trending-movies');
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        if (detailed != null) item = detailed;
        recommended = recs.where((r) => r.id != item.id).take(20).toList();
        final seasons = item.episodes.map((e) => e.season).toSet().toList()..sort();
        _season = seasons.isEmpty ? null : seasons.first;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = ProviderRegistry.describeError(e);
        loading = false;
      });
    }
  }

  String get _runtime {
    final raw = item.duration;
    if (raw.isEmpty) return '';
    final n = int.tryParse(raw);
    if (n == null) return raw;
    final h = n ~/ 60;
    final m = n % 60;
    return h > 0 ? '${h}h ${m}m' : '${m}m';
  }

  Future<void> _play({EpisodeItem? episode}) async {
    final session = context.read<PlayerSession>();
    final app = context.read<AppState>();
    // Resume exactly where the title (or the last watched episode) stopped.
    final saved = app.progressFor(item.id);
    var target = episode;
    if (item.type == 'series' && target == null) {
      // Resume the last-watched episode when there is in-progress progress.
      if (saved != null && !saved.finished) {
        for (final e in item.episodes) {
          if (e.season == saved.season && e.episode == saved.episode) {
            target = e;
            break;
          }
        }
      }
      target ??= item.episodes.isNotEmpty ? item.episodes.first : null;
    }
    Duration? startAt;
    if (saved != null && !saved.finished) {
      if (target != null &&
          target.season == saved.season &&
          target.episode == saved.episode &&
          saved.positionMs > 5000) {
        startAt = Duration(milliseconds: saved.positionMs);
      } else if (item.type != 'series' && saved.positionMs > 5000) {
        startAt = Duration(milliseconds: saved.positionMs);
      }
    }
    if (_playBusy) return;
    _playBusy = true;
    final chosen = target;
    final extension = ProviderRegistry.instance.providerFromSource(item.source);
    final media = item;
    final series = item.type == 'series' ? item : null;
    try {
      await showModalBottomSheet(
        context: context,
        backgroundColor: AppColors.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
        builder: (sheetCtx) => StreamPickerSheet(
          title: chosen == null ? 'Select stream' : 'S${chosen.season}E${chosen.episode} Â· Select stream',
          loader: () => extension != null
              ? ProviderRegistry.instance.loadLinks(extension, media.id, chosen?.data ?? media.streamUrl)
              : CastleService.streams(media, episode: chosen),
          emptyReason: () {
            final last = ProviderRegistry.instance.lastError;
            if (extension != null && last != null && last.isNotEmpty) return last;
            return chosen != null || media.type != 'series'
                ? 'No streams found for this title right now.'
                : 'No streams found for this episode right now.';
          },
          onPick: (option, all) {
            final nav = Navigator.of(context);
            Navigator.pop(sheetCtx);
            // Push the player right away; it shows the loading frame while the
            // chosen stream connects and offers Retry if every source fails.
            unawaited(session.start(
              media,
              episode: chosen,
              startAt: startAt,
              loader: () async => [
                option,
                ...all.where((o) => o.url != option.url),
              ],
            ));
            nav.push(MaterialPageRoute(
              builder: (_) => PlayerScreen(series: series, currentEpisode: chosen),
            ));
          },
        ),
      );
    } finally {
      _playBusy = false;
    }
  }

  /// Adds or removes this title from the profile's Library (watchlist) with
  /// immediate feedback; the button shows a spinner while the write is saved.
  Future<void> _toggleLibrary() async {
    if (_togglingLibrary) return;
    setState(() => _togglingLibrary = true);
    try {
      await toggleLibraryEntry(context, SavedEntry.fromMedia(item));
    } finally {
      if (mounted) setState(() => _togglingLibrary = false);
    }
  }

  Future<void> _trailer() async {
    if (_trailerBusy) return;
    _trailerBusy = true;
    final nav = Navigator.of(context);
    final session = context.read<PlayerSession>();
    final media = MediaItem(
      id: 'trailer-${item.id}',
      title: '${item.title} â€” Trailer',
      type: 'youtube',
      subtitle: 'YouTube trailer',
    );
    // Open the player right away: it resolves the trailer while showing its
    // loading frame and offers Retry if YouTube has nothing right now.
    unawaited(session.start(
      media,
      recordHistory: false,
      loader: () async {
        var url = item.trailerId.isNotEmpty ? await YoutubeService.streamUrl(item.trailerId) : '';
        if (url.isEmpty) url = await YoutubeService.trailerStream(item.title, year: item.subtitle);
        return url.isEmpty ? const <StreamOption>[] : [StreamOption(url: url, label: 'Trailer')];
      },
    ));
    nav.push(MaterialPageRoute(builder: (_) => const PlayerScreen()));
    _trailerBusy = false;
  }

  @override
  Widget build(BuildContext context) {
    final seasons = item.episodes.map((e) => e.season).toSet().toList()..sort();
    final episodes = _season == null ? item.episodes : item.episodes.where((e) => e.season == _season).toList();
    return Scaffold(
      body: Builder(builder: (context) {
        final inLibrary = context.watch<AppState>().inWatchlist(item.id, type: item.type);
        final glassButton = OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: BorderSide(color: Colors.white.withValues(alpha: .45)),
          backgroundColor: Colors.black.withValues(alpha: .25),
        );
        return CustomScrollView(slivers: [
        SliverAppBar(
          expandedHeight: 380,
          pinned: true,
          backgroundColor: AppColors.bg,
          leadingWidth: 64,
          leading: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Center(
              child: IconButton(
                style: IconButton.styleFrom(backgroundColor: Colors.black.withValues(alpha: .45)),
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: IconButton(
                style: IconButton.styleFrom(backgroundColor: Colors.black.withValues(alpha: .45)),
                icon: const Icon(Icons.more_horiz_rounded),
                tooltip: 'More actions',
                onPressed: () => showMediaActions(context, item, source: 'home'),
              ),
            ),
          ],
          flexibleSpace: FlexibleSpaceBar(
            background: Stack(fit: StackFit.expand, children: [
              Hero(
                tag: 'media-${widget.item.id}-${widget.item.type}',
                child: NetImage(item.backdrop.isNotEmpty ? item.backdrop : item.poster, fallback: Icons.movie_outlined),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x55000000), Colors.transparent, AppColors.bg],
                    stops: [0, .45, 1],
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 12,
                child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
                    onPressed: () => _play(),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Play', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('detail-library-button'),
                    style: glassButton,
                    onPressed: _togglingLibrary ? null : _toggleLibrary,
                    icon: _togglingLibrary
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : Icon(inLibrary ? Icons.check_rounded : Icons.bookmark_add_outlined, size: 18),
                    label: Text(inLibrary ? 'In Library' : 'Add to Library'),
                  ),
                  OutlinedButton.icon(
                    style: glassButton,
                    onPressed: _trailer,
                    icon: const Icon(Icons.movie_filter_outlined, size: 18),
                    label: const Text('Trailer'),
                  ),
                ]),
              ),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, height: 1.1)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: [
                _chip(item.type == 'series' ? 'Series' : 'Movie'),
                if (item.subtitle.isNotEmpty) _chip(item.subtitle),
                if (item.rating.isNotEmpty) _chip('â˜… ${item.rating}'),
                if (_runtime.isNotEmpty) _chip(_runtime),
              ]),
              if (item.genres.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [for (final g in item.genres.take(6)) _chip(g, tonal: true)]),
              ],
              const SizedBox(height: 14),
              Text(
                loading ? 'Loading...' : (item.description.isEmpty ? 'No description available.' : item.description),
                style: const TextStyle(color: AppColors.muted, height: 1.5, fontSize: 13.5),
              ),
              if (_loadError != null) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('detail-load-error'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(14)),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.error_outline_rounded, size: 18, color: AppColors.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Could not load the full details', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        const SizedBox(height: 3),
                        Text(_loadError!, style: const TextStyle(color: AppColors.muted, fontSize: 12, height: 1.35)),
                        const SizedBox(height: 6),
                        OutlinedButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Retry'),
                        ),
                      ]),
                    ),
                  ]),
                ),
              ],
              if (item.cast.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text('Cast', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 96,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: item.cast.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (_, i) => Column(children: [
                      CircleAvatar(
                        radius: 30,
                        backgroundColor: AppColors.surface2,
                        backgroundImage: i < item.castPhotos.length && item.castPhotos[i].isNotEmpty ? NetworkImage(item.castPhotos[i]) : null,
                        child: i >= item.castPhotos.length || item.castPhotos[i].isEmpty
                            ? Text(item.cast[i].isNotEmpty ? item.cast[i][0].toUpperCase() : '?', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))
                            : null,
                      ),
                      const SizedBox(height: 5),
                      SizedBox(width: 86, child: Text(item.cast[i], maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: AppColors.muted))),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
        ),
        if (item.type == 'series') ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              child: Row(children: [
                const Text('Episodes', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                const Spacer(),
                if (seasons.length > 1)
                  DropdownButton<int>(
                    value: _season,
                    underline: const SizedBox.shrink(),
                    borderRadius: BorderRadius.circular(14),
                    items: [for (final s in seasons) DropdownMenuItem(value: s, child: Text('Season $s'))],
                    onChanged: (v) => setState(() => _season = v),
                  ),
              ]),
            ),
          ),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (_, i) => _EpisodeCard(episode: episodes[i], seriesId: item.id, onTap: () => _play(episode: episodes[i])),
              childCount: episodes.length,
            ),
          ),
        ],
        if (recommended.isNotEmpty) ...[
          SliverToBoxAdapter(child: SectionTitle(item.type == 'series' ? 'More like this' : 'Recommended movies')),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 220,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: recommended.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, i) {
                  final r = recommended[i];
                  return GestureDetector(
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(item: r))),
                    child: SizedBox(
                      width: 110,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: AspectRatio(aspectRatio: 2 / 3, child: NetImage(r.poster, fallback: Icons.movie_outlined)),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
        SliverToBoxAdapter(child: SizedBox(height: 40 + MediaQuery.viewPaddingOf(context).bottom)),
      ]);
      }),
    );
  }

  Widget _chip(String text, {bool tonal = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: tonal ? AppColors.surface : AppColors.surface2, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.muted)),
      );
}

class _EpisodeCard extends StatelessWidget {
  final EpisodeItem episode;
  final VoidCallback onTap;
  final String seriesId;
  const _EpisodeCard({required this.episode, required this.onTap, required this.seriesId});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final progress = app.progressFor(seriesId);
    final isCurrent = progress != null && progress.season == episode.season && progress.episode == episode.episode;
    final watched = isCurrent && progress!.finished;
    final inProgress = isCurrent && !progress!.finished && progress.positionMs > 0;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 128,
              height: 72,
              child: Stack(fit: StackFit.expand, children: [
                NetImage(episode.thumbnail, fallback: Icons.play_circle_outline),
                Container(color: Colors.black26, child: Icon(watched ? Icons.check_circle_rounded : Icons.play_circle_fill_rounded, size: 28, color: watched ? Colors.greenAccent : Colors.white)),
                if (inProgress)
                  const Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(minHeight: 3)),
              ]),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('S${episode.season} E${episode.episode} â€¢ ${episode.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, height: 1.2)),
              const SizedBox(height: 4),
              Text(watched ? 'Watched' : (episode.description.isEmpty ? 'Tap to play this episode' : episode.description), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: watched ? Colors.greenAccent.withValues(alpha: .8) : AppColors.muted, fontSize: 11.5, height: 1.3)), 
            ]),
          ),
        ]),
      ),
    );
  }
}
