import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import 'collection_sheet.dart';
import 'library_button.dart';
import '../models.dart';
import '../player_session.dart';
import '../screens/channel_screen.dart';
import '../screens/detail_screen.dart';
import '../screens/player_screen.dart';
import '../watch/watch_page.dart';
import '../services/playback_resolver.dart';
import '../services/provider_registry.dart';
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

  Future<void> _openInBrowser() async {
    final link = _shareLink;
    if (link.isEmpty) {
      _snack('No web link for this item.');
      return;
    }
    final uri = Uri.tryParse(link);
    if (uri == null) {
      _snack('This link is invalid.');
      return;
    }
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) _snack('Could not open the link.');
  }

  Future<void> _copyTitle() async {
    await Clipboard.setData(ClipboardData(text: item.title));
    _snack('Title copied.');
  }

  Future<void> _play({EpisodeItem? episode}) async {
    final session = context.read<PlayerSession>();
    final nav = Navigator.of(widget.hostContext);

    if (item.isMovieLike && item.type == 'series' && episode == null) {
      Navigator.pop(context);
      nav.push(MaterialPageRoute(builder: (_) => DetailScreen(item: item)));
      return;
    }

    Navigator.pop(context);
    if (item.type == 'youtube') {
      // The Watch page owns stream resolution and errors for YouTube items.
      nav.push(MaterialPageRoute(builder: (_) => WatchPage(item: item)));
      return;
    }

    final playedEpisode = episode;
    final media = item;

    // One unified pipeline: resolve on demand while the player is already on
    // screen showing its loading frame, then connect with Retry on failure.
    // resolveStreams handles extension items before any built-in type routing.
    Future<List<StreamOption>> load() => resolveStreams(media, episode: playedEpisode);

    unawaited(session.start(media, episode: playedEpisode, loader: load));
    nav.push(MaterialPageRoute(
      builder: (_) => PlayerScreen(
        series: media.type == 'series' ? media : null,
        currentEpisode: playedEpisode,
      ),
    ));
  }

  Future<void> _playNextEpisode() async {
    final app = context.read<AppState>();
    final progress = app.progressFor(item.id);
    if (progress == null || !progress.hasNextEpisode) {
      Navigator.pop(context);
      Navigator.of(widget.hostContext).push(MaterialPageRoute(builder: (_) => DetailScreen(item: item)));
      return;
    }
    // Extension series need the provider's own episode payload (Episode.data),
    // which is not stored on the progress row; fetch the detail once to get it
    // (along with the real title and thumbnail of the next episode).
    EpisodeItem? resolved;
    final extension = ProviderRegistry.instance.providerFromSource(item.source);
    if (extension != null) {
      try {
        final detail = await ProviderRegistry.instance.load(extension, item.id);
        for (final e in detail?.episodes ?? const <EpisodeItem>[]) {
          if (e.season == progress.nextSeason && e.episode == progress.nextEpisode) {
            resolved = e;
            break;
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    final ep = resolved ??
        EpisodeItem(
          id: '${item.id}:${progress.nextSeason}:${progress.nextEpisode}',
          title: progress.nextEpisodeTitle,
          season: progress.nextSeason,
          episode: progress.nextEpisode,
        );
    await _play(episode: ep);
  }

  Future<void> _addToCollection(String label, String defaultName) async {
    await showAddToCollectionSheet(
      context,
      SavedEntry.fromMedia(item),
      title: label,
      newLabel: label.contains('playlist') ? 'New playlist…' : 'New collection…',
      defaultName: defaultName,
    );
  }

  Future<void> _toggleLiked() async {
    await toggleLikedEntry(context, SavedEntry.fromMedia(item));
    if (mounted) setState(() {});
  }

  Future<void> _toggleWatchlist() async {
    await toggleLibraryEntry(context, SavedEntry.fromMedia(item));
    if (mounted) setState(() {});
  }

  Future<void> _toggleWatched() async {
    final app = context.read<AppState>();
    final previous = app.progressFor(item.id);
    final watched = previous?.finished ?? false;
    if (watched) {
      await app.markUnwatched(item.id);
      if (mounted && previous != null) showUndoMessage(context, 'Marked as unwatched.', () => app.restoreProgress([previous]));
    } else {
      await app.markWatched(item);
      if (mounted) showUndoMessage(context, 'Marked as watched.', () {
        if (previous != null) {
          app.restoreProgress([previous]);
        } else {
          app.removeProgress(item.id, type: item.type);
        }
      });
    }
    if (mounted) setState(() {});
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
    final liked = app.isLiked(item.id, type: item.type);
    final saved = app.inWatchlist(item.id, type: item.type);
    final watched = app.progressFor(item.id)?.finished ?? false;
    final isYt = profile == ProfileType.youtube;
    final isAdult = profile == ProfileType.adult;
    final isMovies = profile == ProfileType.movies;
    final accent = isMovies ? AppColors.movies : isAdult ? AppColors.adult : AppColors.youtube;

    final actions = <Widget>[
      _action(Icons.play_arrow_rounded, 'Play', _play, accent),
      _action(saved ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined, saved ? 'In Library' : 'Add to Library', _toggleWatchlist),
      _action(liked ? Icons.favorite : Icons.favorite_border, liked ? 'Liked' : 'Like', _toggleLiked),
      _action(watched ? Icons.visibility_off_outlined : Icons.visibility_outlined, watched ? 'Mark as unwatched' : 'Mark as watched', _toggleWatched),
      if (app.progressFor(item.id) != null) ...[
        _action(Icons.restart_alt_rounded, 'Remove from Continue Watching', () async {
          final prev = app.progressFor(item.id);
          await app.removeProgress(item.id, type: item.type);
          if (mounted) Navigator.pop(context, true);
          if (prev != null && context.mounted) showUndoMessage(context, 'Removed from Continue Watching.', () => app.restoreProgress([prev]));
        }),
        if (!(app.progressFor(item.id)?.finished ?? false))
          _action(Icons.check_circle_outline_rounded, 'Mark as finished', () async {
            final prev = app.progressFor(item.id);
            await app.markWatched(item);
            if (mounted) {
              Navigator.pop(context, true);
              showUndoMessage(context, 'Marked as finished.', () {
                if (prev != null) { app.restoreProgress([prev]); } else { app.removeProgress(item.id, type: item.type); }
              });
            }
          }),
      ],
      _action(Icons.share_outlined, isYt ? 'Copy link' : 'Share link', _copyLink),
      _action(Icons.open_in_new_rounded, 'Open in browser', _openInBrowser),
      _action(Icons.copy_all_outlined, 'Copy title', _copyTitle),
      if (widget.source == 'history') _action(Icons.delete_outline, 'Remove from history', () async {
        final app = context.read<AppState>();
        final existing = app.history.where((h) => h.id == item.id).toList();
        await app.removeHistory(item.id);
        if (mounted) Navigator.pop(context, true);
        if (existing.isNotEmpty && context.mounted) {
          showUndoMessage(context, 'Removed from history.', () => app.restoreHistory(existing));
        }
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
              final a = context.read<AppState>();
              final was = a.isSubscribed(item.channelId);
              await a.setSubscribed(item.channelId, !was);
              if (mounted) {
                showUndoMessage(
                  context,
                  was ? 'Unsubscribed from channel.' : 'Subscribed to channel.',
                  () => a.setSubscribed(item.channelId, was),
                );
                setState(() {});
              }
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
