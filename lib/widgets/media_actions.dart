import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../player_session.dart';
import '../screens/channel_screen.dart';
import '../screens/detail_screen.dart';
import '../screens/player_screen.dart';
import '../watch/watch_page.dart';
import '../services/castle.dart';
import '../services/pornhat.dart';
import '../services/provider_registry.dart';
import '../services/youtube.dart';
import '../theme.dart';
import 'common.dart';
import 'primitives/app_message.dart';
import 'primitives/app_sheet.dart';

/// Opens the long-press action sheet. Returns true when something changed
/// (so the caller can refresh its list).
Future<bool> showMediaActions(BuildContext context, MediaItem item, {required String source}) async {
  final changed = await showAppSheet<bool>(
    context,
    builder: (_) => MediaActionsSheet(item: item, source: source, hostContext: context),
  );
  return changed ?? false;
}

class MediaActionsSheet extends StatefulWidget {
  final MediaItem item;
  final String source; // home / search / library
  final BuildContext hostContext;
  const MediaActionsSheet({super.key, required this.item, required this.source, required this.hostContext});

  @override
  State<MediaActionsSheet> createState() => _MediaActionsSheetState();
}

class _MediaActionsSheetState extends State<MediaActionsSheet> {
  bool _details = false;

  MediaItem get item => widget.item;

  void _snack(String message) {
    showAppMessage(widget.hostContext, message);
  }

  String get _shareLink {
    if (item.type == 'youtube' || item.type == 'short') return 'https://youtube.com/watch?v=${item.id}';
    if (item.type == 'adult') return item.id.startsWith('http') ? item.id : '';
    if (item.id.startsWith('tt')) return 'https://www.imdb.com/title/${item.id}';
    if (item.id.startsWith('tmdb:')) return 'https://www.themoviedb.org/movie/${item.id.substring(5)}';
    return '';
  }

  Future<void> _copyLink() async {
    final link = _shareLink;
    if (link.isEmpty) {
      _snack('No share link for this item.');
      return;
    }
    await Clipboard.setData(ClipboardData(text: link));
    _snack('Link copied to clipboard.');
  }

  Future<void> _play({EpisodeItem? episode}) async {
    final session = context.read<PlayerSession>();
    final nav = Navigator.of(widget.hostContext);
    final host = widget.hostContext;

    if (item.isMovieLike && item.type == 'series' && episode == null) {
      Navigator.pop(context);
      nav.push(MaterialPageRoute(builder: (_) => DetailScreen(item: item)));
      return;
    }

    Navigator.pop(context);
    showDialog(context: host, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));

    var url = '';
    var headers = <String, String>{};
    var qualities = <StreamOption>[];
    EpisodeItem? playedEpisode = episode;

    try {
      if (item.type == 'youtube' || item.type == 'short') {
        if (item.streamUrl.isNotEmpty) {
          url = item.streamUrl;
        } else {
          qualities = await YoutubeService.streamOptions(item.id);
          if (qualities.isNotEmpty) url = qualities.first.url;
        }
      } else if (item.type == 'adult') {
        if (item.streamUrl.isNotEmpty) {
          url = item.streamUrl;
          headers = {'Referer': 'https://fikfap.com/', 'Origin': 'https://fikfap.com'};
        } else {
        final streams = await PornHatService.streams(item.id);
        if (streams.isNotEmpty) {
          url = streams.first.url;
          headers = streams.first.headers;
          qualities = streams;
        }
        }
      } else {
        final extension = ProviderRegistry.instance.providerFromSource(item.source);
        final streams = extension != null
            ? await ProviderRegistry.instance.loadLinks(extension, item.id, episode?.data ?? item.streamUrl)
            : await CastleService.streams(item, episode: episode);
        if (streams.isNotEmpty) {
          url = streams.first.url;
          headers = streams.first.headers;
          qualities = streams;
        }
      }
    } catch (_) {}

    if (host.mounted) Navigator.of(host, rootNavigator: true).pop();
    if (url.isEmpty) {
      _snack('No playable stream found right now.');
      return;
    }
    await session.open(item, url, headers: headers, qualities: qualities, episode: playedEpisode);
    if (host.mounted) {
      nav.push(MaterialPageRoute(
        builder: (_) => item.type == 'youtube'
            ? WatchPage(item: item)
            : PlayerScreen(series: item.type == 'series' ? item : null, currentEpisode: playedEpisode),
      ));
    }
  }

  Future<void> _playNextEpisode() async {
    final app = context.read<AppState>();
    final progress = app.progressFor(item.id);
    if (progress == null || !progress.hasNextEpisode) {
      Navigator.pop(context);
      Navigator.of(widget.hostContext).push(MaterialPageRoute(builder: (_) => DetailScreen(item: item)));
      return;
    }
    final ep = EpisodeItem(
      id: '${item.id}:${progress.nextSeason}:${progress.nextEpisode}',
      title: progress.nextEpisodeTitle,
      season: progress.nextSeason,
      episode: progress.nextEpisode,
    );
    await _play(episode: ep);
  }

  Future<void> _addToCollection(String label, String defaultName) async {
    final controller = TextEditingController(text: defaultName);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(label),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Name'),
          onSubmitted: (v) => Navigator.pop(dialogCtx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogCtx, controller.text), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    final clean = (name ?? '').trim();
    if (clean.isEmpty || !mounted) return;
    await context.read<AppState>().addToCollection(clean, SavedEntry.fromMedia(item));
    _snack('Added to "$clean".');
  }

  Future<void> _toggleLiked() async {
    final app = context.read<AppState>();
    final wasLiked = app.isLiked(item.id);
    await app.toggleLiked(item.id, entry: SavedEntry.fromMedia(item));
    _snack(wasLiked ? 'Removed from Liked.' : 'Added to Liked.');
    setState(() {});
  }

  Future<void> _toggleWatchlist() async {
    final app = context.read<AppState>();
    final wasSaved = app.inWatchlist(item.id);
    await app.toggleWatchlist(SavedEntry.fromMedia(item));
    _snack(wasSaved ? 'Removed from Watchlist.' : 'Added to Watchlist.');
    setState(() {});
  }

  Future<void> _toggleWatched() async {
    final app = context.read<AppState>();
    final watched = app.progressFor(item.id)?.finished ?? false;
    if (watched) {
      await app.markUnwatched(item.id);
      _snack('Marked as unwatched.');
    } else {
      await app.markWatched(item);
      _snack('Marked as watched.');
    }
    setState(() {});
  }

  void _openChannel() {
    final profile = context.read<AppState>().profile;
    Navigator.pop(context);
    Navigator.of(widget.hostContext).push(MaterialPageRoute(
      builder: (_) => ChannelScreen(
        channelId: item.channelId,
        channelName: item.channelName,
        channelAvatar: item.channelAvatar,
        source: profile == ProfileType.adult ? 'adult' : 'youtube',
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final profile = app.profile;
    final liked = app.isLiked(item.id);
    final saved = app.inWatchlist(item.id);
    final watched = app.progressFor(item.id)?.finished ?? false;
    final isYt = profile == ProfileType.youtube;
    final isAdult = profile == ProfileType.adult;
    final isMovies = profile == ProfileType.movies;
    final accent = isMovies ? AppColors.movies : isAdult ? AppColors.adult : AppColors.youtube;

    final actions = <Widget>[
      _action(Icons.play_arrow_rounded, 'Play', _play, accent),
      _action(saved ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined, isYt ? (saved ? 'Remove from Watch later' : 'Save to Watch later') : (saved ? 'Remove from Watchlist' : 'Add to Watchlist'), _toggleWatchlist),
      _action(liked ? Icons.favorite : Icons.favorite_border, liked ? 'Unlike' : 'Like', _toggleLiked),
      _action(watched ? Icons.visibility_off_outlined : Icons.visibility_outlined, watched ? 'Mark as unwatched' : 'Mark as watched', _toggleWatched),
      _action(Icons.share_outlined, isYt ? 'Copy link' : 'Share link', _copyLink),
      if (widget.source == 'library') _action(Icons.delete_outline, 'Remove from history', () async {
        await context.read<AppState>().removeHistory(item.id);
            if (mounted) Navigator.pop(context, true);
      }),
      if (widget.source == 'home') ...[
        _action(Icons.thumb_down_alt_outlined, 'Not interested', () async {
          await context.read<AppState>().hideItem(item.id);
                if (mounted) Navigator.pop(context, true);
        }),
        if (item.channelId.isNotEmpty)
          _action(Icons.person_off_outlined, "Don't recommend channel", () async {
            final a = context.read<AppState>();
            await a.hideChannel(item.channelId);
            await a.hideItem(item.id);
                    if (mounted) Navigator.pop(context, true);
          }),
      ],
      if (isMovies) ...[
        _action(Icons.collections_bookmark_outlined, 'Add to collection', () => _addToCollection('Add to collection', 'My collection')),
        if (item.type == 'series' && (app.progressFor(item.id)?.hasNextEpisode ?? false))
          _action(Icons.skip_next_rounded, 'Go to next episode', _playNextEpisode),
      ],
      if (isYt) ...[
        _action(Icons.queue_music_outlined, 'Add to playlist', () => _addToCollection('Add to playlist', 'My playlist')),
        if (item.channelId.isNotEmpty) _action(Icons.person_outline, 'Open channel', _openChannel),
        if (item.channelId.isNotEmpty)
          _action(
            app.isSubscribed(item.channelId) ? Icons.notifications_active_outlined : Icons.notifications_none,
            app.isSubscribed(item.channelId) ? 'Unsubscribe' : 'Subscribe to channel',
            () async {
              await context.read<AppState>().toggleSubscription(item.channelId);
                        setState(() {});
            },
          ),
      ],
      if (isAdult)
        _action(Icons.lock_outline, 'Lock profile now', () {
          context.read<AppState>().lockAdult();
          Navigator.pop(context, true);
        }),
      _action(Icons.info_outline, 'Details', () => setState(() => _details = !_details)),
    ];

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 96,
                  height: 128,
                  child: NetImage(
                    item.poster.isNotEmpty ? item.poster : item.backdrop,
                    fallback: item.type == 'adult' ? Icons.local_fire_department : item.type == 'youtube' ? Icons.smart_display : Icons.movie_outlined,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.2)),
                  const SizedBox(height: 6),
                  Text(
                    [item.subtitle, item.typeLabel, item.duration].where((e) => e.isNotEmpty).join('  •  '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.muted, fontSize: 11.5),
                  ),
                  if (item.rating.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    RatingChip(rating: item.rating),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    switch (profile) {
                      ProfileType.movies => 'Movies profile',
                      ProfileType.adult => 'Private Adult profile',
                      ProfileType.youtube => 'YouTube profile',
                    },
                    style: TextStyle(color: accent, fontSize: 10.5, fontWeight: FontWeight.w700),
                  ),
                ]),
              ),
            ]),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
            if (_details) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(14)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Details', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                  const SizedBox(height: 6),
                  Text(
                    item.description.isNotEmpty ? item.description : 'No synopsis available for this title yet.',
                    style: const TextStyle(color: AppColors.muted, fontSize: 12, height: 1.4),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    [
                      if (item.rating.isNotEmpty) 'Rating ${item.rating}',
                      if (item.subtitle.isNotEmpty) item.subtitle,
                      if (item.genres.isNotEmpty) item.genres.take(3).join(', '),
                    ].join('  •  '),
                    style: const TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                ]),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback onTap, [Color? color]) {
    return ActionChip(
      avatar: Icon(icon, size: 17, color: color ?? AppColors.text),
      label: Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
      onPressed: onTap,
    );
  }
}
