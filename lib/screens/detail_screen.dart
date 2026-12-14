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
  List<MediaItem> recommended = [];
  int? _season;

  @override
  void initState() {
    super.initState();
    item = widget.item;
    _load();
  }

  Future<void> _load() async {
    final extension = ProviderRegistry.instance.providerFromSource(item.source);
    if (extension != null) {
      final detailed = await ProviderRegistry.instance.load(extension, item.id);
      if (!mounted) return;
      setState(() {
        if (detailed != null) item = detailed;
        recommended = [];
        final seasons = item.episodes.map((e) => e.season).toSet().toList()..sort();
        _season = seasons.isEmpty ? null : seasons.first;
        loading = false;
      });
      return;
    }
    final detailed = await CastleService.details(item);
    final recs = await CastleService.catalog(item.type == 'series' ? 'series/trending-series' : 'movie/trending-movies');
    if (!mounted) return;
    setState(() {
      if (detailed != null) item = detailed;
      recommended = recs.where((r) => r.id != item.id).take(20).toList();
      final seasons = item.episodes.map((e) => e.season).toSet().toList()..sort();
      _season = seasons.isEmpty ? null : seasons.first;
      loading = false;
    });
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
      target = item.episodes.isNotEmpty ? item.episodes.first : null;
    }
    Duration? startAt;
    if (saved != null && !saved.finished) {
      if (item.type == 'series') {
        if (target == null) {
          for (final e in item.episodes) {
            if (e.season == saved.season && e.episode == saved.episode) {
              target = e;
              break;
            }
          }
        }
        if (target != null &&
            target.season == saved.season &&
            target.episode == saved.episode &&
            saved.positionMs > 5000) {
          startAt = Duration(milliseconds: saved.positionMs);
        }
      } else if (saved.positionMs > 5000) {
        startAt = Duration(milliseconds: saved.positionMs);
      }
    }
    final chosen = target;
    final extension = ProviderRegistry.instance.providerFromSource(item.source);
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetCtx) => StreamPickerSheet(
        title: chosen == null ? 'Select stream' : 'S${chosen.season}E${chosen.episode} ? Select stream',
        loader: () => extension != null
            ? ProviderRegistry.instance.loadLinks(extension, item.id, chosen?.data ?? item.streamUrl)
            : CastleService.streams(item, episode: chosen),
        onPick: (option, all) async {
          Navigator.pop(sheetCtx);
          await session.open(item, option.url, headers: option.headers, qualities: all, episode: chosen, startAt: startAt);
          if (mounted) {
            Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => PlayerScreen(
                series: item.type == 'series' ? item : null,
                currentEpisode: chosen,
              ),
            ));
          }
        },
      ),
    );
  }

  Future<void> _trailer() async {
    showDialog(context: context, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));
    var url = item.trailerId.isNotEmpty ? await YoutubeService.streamUrl(item.trailerId) : '';
    if (url.isEmpty) url = await YoutubeService.trailerStream(item.title, year: item.subtitle);
    if (mounted) Navigator.pop(context);
    if (url.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Trailer not found right now.')));
      }
      return;
    }
    if (!mounted) return;
    await context.read<PlayerSession>().open(
      MediaItem(id: 'trailer-${item.id}', title: '${item.title} — Trailer', type: 'youtube', subtitle: 'YouTube trailer'),
      url,
    );
    if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => const PlayerScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final seasons = item.episodes.map((e) => e.season).toSet().toList()..sort();
    final episodes = _season == null ? item.episodes : item.episodes.where((e) => e.season == _season).toList();
    return Scaffold(
      body: CustomScrollView(slivers: [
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
                child: Row(children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
                    onPressed: () => _play(),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Play', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: BorderSide(color: Colors.white.withValues(alpha: .45)), backgroundColor: Colors.black.withValues(alpha: .25)),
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
                if (item.rating.isNotEmpty) _chip('★ ${item.rating}'),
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
              (_, i) => _EpisodeCard(episode: episodes[i], onTap: () => _play(episode: episodes[i])),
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
      ]),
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
  const _EpisodeCard({required this.episode, required this.onTap});
  @override
  Widget build(BuildContext context) {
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
                Container(color: Colors.black26, child: const Icon(Icons.play_circle_fill_rounded, size: 28)),
              ]),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('S${episode.season} E${episode.episode} • ${episode.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, height: 1.2)),
              const SizedBox(height: 4),
              Text(episode.description.isEmpty ? 'Tap to play this episode' : episode.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 11.5, height: 1.3)),
            ]),
          ),
        ]),
      ),
    );
  }
}
