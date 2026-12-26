import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../design/color.dart';
import '../design/motion.dart';
import '../design/tokens.dart';
import '../design/ui_settings.dart';
import '../design/window_class.dart';
import '../models.dart';
import '../player_session.dart';
import '../profiles/profile_scope.dart';
import '../screens/channel_screen.dart';
import '../screens/collection_screen.dart';
import '../screens/player_screen.dart';
import '../screens/shorts_screen.dart';
import '../services/castle.dart';
import '../services/pornhat.dart';
import '../services/youtube.dart';
import '../services/youtube_account.dart';
import '../utils/chapters.dart';
import '../widgets/collection_sheet.dart';
import '../widgets/common.dart';
import '../widgets/library_button.dart';
import '../widgets/media_actions.dart';
import '../widgets/primitives/app_message.dart';
import '../widgets/primitives/app_sheet.dart';
import '../widgets/primitives/reveal.dart';
import '../widgets/primitives/skeleton.dart';
import '../widgets/primitives/toggle_chip.dart';
import 'watch_launcher.dart';
import 'watch_player_host.dart';

/// One page for everything playable: movie, series episode or YouTube video.
///
/// It replaces the separate detail and player routes. The layout is the
/// YouTube-style composition: player and its information on the left, a
/// secondary column (filters, up next, related) on the right at LARGE
/// widths, stacked below otherwise. There is no comments UI; the profile's
/// [WatchSpec] decides which sections fill that space instead.
class WatchPage extends StatefulWidget {
  final MediaItem item;
  final EpisodeItem? episode;

  /// Opened from "Details": scrolls the details card into view.
  final bool openDetails;

  /// Where playback should start (Continue watching from Library).
  final Duration? startAt;

  const WatchPage({super.key, required this.item, this.episode, this.openDetails = false, this.startAt});

  @override
  State<WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends State<WatchPage> {
  late EpisodeItem? _episode = widget.episode;
  late MediaItem _item = widget.item;
  Duration? _startAt;
  bool _loading = true;
  bool _failed = false;
  bool _detailsOpen = false;
  int _filter = 0;
  bool _autoplay = true;
  bool _theatre = false;
  bool _prefsLoaded = false;
  int? _season;
  List<MediaItem> _related = const [];
  bool _relatedLoading = true;
  final List<MediaItem> _queue = [];
  bool _autoplayCancelled = false;
  bool _advanced = false;
  String? _playNextId;
  final ValueNotifier<Duration?> _remaining = ValueNotifier(null);
  Listenable? _watched;

  @override
  void initState() {
    super.initState();
    _startAt = widget.startAt;
    _open();
    _loadRelated();
    _loadDetails();
  }

  @override
  void dispose() {
    _watched?.removeListener(_onPlaybackTick);
    _remaining.dispose();
    super.dispose();
  }

  /// Tracks the active playback ticker so the Up next card can count down and
  /// autoplay without rebuilding the whole page on every frame.
  void _syncController() {
    final ticker = context.read<PlayerSession>().playbackTicker;
    if (identical(ticker, _watched)) return;
    _watched?.removeListener(_onPlaybackTick);
    _watched = ticker;
    _watched?.addListener(_onPlaybackTick);
  }

  void _onPlaybackTick() {
    final session = context.read<PlayerSession>();
    if (!session.hasVideo) return;
    final left = session.duration - session.position;
    _remaining.value = left.isNegative ? Duration.zero : left;
    if (left > const Duration(seconds: 1) || _advanced || !_autoplay || _autoplayCancelled) return;
    final next = _nextCandidate;
    if (next == null) return;
    _advanced = true;
    _openRelated(next);
  }

  MediaItem? get _nextCandidate {
    if (_queue.isNotEmpty) return _queue.first;
    if (_playNextId != null) {
      for (final m in _related) {
        if (m.id == _playNextId) return m;
      }
    }
    final list = _visibleRelated;
    return list.isEmpty ? null : list.first;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    final ui = context.read<UiSettings>();
    _autoplay = ui.autoplay;
    _theatre = ui.theatre;
  }

  @override
  void didUpdateWidget(covariant WatchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _episode = widget.episode;
      _item = widget.item;
      _startAt = widget.startAt;
      _season = null;
      _detailsOpen = widget.openDetails;
      _autoplayCancelled = false;
      _advanced = false;
      _playNextId = null;
      _remaining.value = null;
      _open();
      _loadRelated();
      _loadDetails();
    }
  }

  /// Catalog cards are shallow; the detail endpoint fills in description,
  /// cast, genres, episodes and the trailer id. Without it the profile
  /// sections would have nothing to show.
  Future<void> _loadDetails() async {
    if (ProfileScope.specOf(context).contentSource != ContentSource.catalog) return;
    try {
      final detailed = await CastleService.details(_item);
      if (detailed != null && mounted && detailed.id == _item.id) setState(() => _item = detailed);
    } catch (_) {}
  }

  Future<void> _open() async {
    final session = context.read<PlayerSession>();
    // Already playing this item and episode (returning from the full player):
    // do not restart it, just reattach the host. A different episode must go
    // through the launcher again.
    final current = session.currentEpisode;
    final sameEpisode = _episode == null || current == null || current.id == _episode!.id || current.season == _episode!.season && current.episode == _episode!.episode;
    if (session.item?.id == widget.item.id && sameEpisode && (session.hasVideo || session.loading)) {
      setState(() {
        _loading = false;
        _failed = false;
        if (_episode == null && current != null) _episode = current;
      });
      return;
    }
    final startAt = _startAt;
    _startAt = null;
    setState(() {
      _loading = true;
      _failed = false;
    });
    // _open() also runs from initState/didUpdateWidget; yielding one microtask
    // lets the first build finish before the session notifies its listeners.
    await null;
    if (!mounted) return;
    var ok = false;
    try {
      ok = await openWatch(context, widget.item, episode: _episode, startAt: startAt);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = !ok;
      if (_episode == null && session.currentEpisode != null) _episode = session.currentEpisode;
    });
  }

  Future<void> _loadRelated() async {
    setState(() => _relatedLoading = true);
    final source = ProfileScope.specOf(context).contentSource;
    List<MediaItem> list = const [];
    try {
      switch (source) {
        case ContentSource.catalog:
          list = await CastleService.catalog(widget.item.type == 'series' ? 'series/trending-series' : 'movie/trending-movies');
        case ContentSource.youtube:
          try {
            list = await YoutubeService.related(widget.item.id).timeout(const Duration(seconds: 20));
          } catch (_) {}
          // The library's related call can come back empty when YouTube
          // changes its next payload; the watch page itself still carries
          // the suggestions, so read them from the page as a fallback.
          if (list.isEmpty) {
            try {
              list = await YoutubeAccount.related(widget.item.id).timeout(const Duration(seconds: 20));
            } catch (_) {}
          }
        case ContentSource.adult:
          list = await PornHatService.list('/');
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _related = list.where((m) => m.id != widget.item.id).take(24).toList();
      _relatedLoading = false;
    });
  }

  void _expand() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const PlayerScreen()));
  }

  /// One canonical saved record: keeps backend, stream URL, duration, views
  /// and channel avatar so the title can be replayed from Library later.
  SavedEntry _savedEntry(MediaItem m) => SavedEntry.fromMedia(m);

  String _shareLink(MediaItem m) {
    if (m.type == 'youtube' || m.type == 'short') return 'https://youtube.com/watch?v=${m.id}';
    if (m.type == 'adult') return m.id.startsWith('http') ? m.id : '';
    if (m.id.startsWith('tt')) return 'https://www.imdb.com/title/${m.id}';
    if (m.id.startsWith('tmdb:')) return 'https://www.themoviedb.org/movie/${m.id.substring(5)}';
    return '';
  }

  void _share() {
    final link = _shareLink(_item);
    if (link.isEmpty) {
      showAppMessage(context, 'No share link for this item.');
      return;
    }
    Clipboard.setData(ClipboardData(text: link));
    showAppMessage(context, 'Link copied to clipboard.');
  }

  Future<void> _addToPlaylist() async {
    await showAddToCollectionSheet(
      context,
      _savedEntry(_item),
      title: 'Add to playlist',
      newLabel: 'New playlist…',
      defaultName: 'My playlist',
    );
  }

  /// Shows the profile's followed channels with Unfollow / Open actions, and
  /// offers it as the destination after following.
  Future<void> _showSubscriptions() async {
    await showAppSheet<void>(
      context,
      builder: (sheetCtx) => Builder(builder: (ctx) {
        final app = ctx.watch<AppState>();
        final channels = app.subscribedChannels;
        return AppSheet(
          children: [
            Text('Following (${channels.length})', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: Space.s),
            if (channels.isEmpty)
              Text('Not following any channels yet.', style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant, fontSize: 12.5))
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final id in channels)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.person_outline_rounded),
                        title: Text(id == _item.channelId && _item.channelName.isNotEmpty ? _item.channelName : id, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('Channel', style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
                        trailing: TextButton(
                          onPressed: () async {
                            await app.setSubscribed(id, false);
                            if (ctx.mounted) showAppMessage(ctx, 'Unfollowed.', action: SnackBarAction(label: 'Undo', onPressed: () => app.setSubscribed(id, true)));
                          },
                          child: const Text('Unfollow'),
                        ),
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          Navigator.push(context, MaterialPageRoute(builder: (_) => ChannelScreen(channelId: id, channelName: id == _item.channelId ? _item.channelName : '', source: ProfileScope.specOf(context).shortsContext ?? 'youtube')));
                        },
                      ),
                  ],
                ),
              ),
          ],
        );
      }),
    );
  }

  Future<void> _toggleFollow() async {
    final app = context.read<AppState>();
    final id = _item.channelId;
    if (id.isEmpty) return;
    final was = app.isSubscribed(id);
    await app.setSubscribed(id, !was);
    if (!mounted) return;
    if (was) {
      showUndoMessage(context, 'Unfollowed ${_item.channelName.isNotEmpty ? _item.channelName : 'channel'}.', () => app.setSubscribed(id, true));
    } else {
      showAppMessage(
        context,
        'Following ${_item.channelName.isNotEmpty ? _item.channelName : 'channel'}.',
        tone: AppMessageTone.success,
        action: SnackBarAction(label: 'View', onPressed: () { if (mounted) _showSubscriptions(); }),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final spec = ProfileScope.of(context);
    final wc = WindowClass.of(context);
    final twoColumn = wc == WindowClass.large && !_theatre;
    final gutter = wc.isCompact ? Space.page : Space.xxl;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    _syncController();
    final app = context.read<AppState>();
    final episodesInRight = twoColumn && spec.watch.episodesPanel && _item.episodes.isNotEmpty;

    final left = <Widget>[
      if (_failed) _offlineBanner(),
      WatchPlayerHost(item: _item, loading: _loading, failed: _failed, onRetry: _open, onExpand: _expand),
      const SizedBox(height: Space.m),
      Text(_item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900, height: 1.15)),
      const SizedBox(height: Space.s),
      _entityRow(spec),
      const SizedBox(height: Space.m),
      _actionRow(spec),
      const SizedBox(height: Space.m),
      _detailsCard(),
      ..._sections(spec, includeEpisodes: !episodesInRight),
    ];

    final right = <Widget>[
      _filterChips(spec),
      const SizedBox(height: Space.m),
      _upNextCard(),
      if (_queue.isNotEmpty) ...[
        const SizedBox(height: Space.m),
        _queueCard(),
      ],
      if (episodesInRight) ...[
        const SizedBox(height: Space.m),
        ..._episodesSection(app, _item),
      ],
      const SizedBox(height: Space.m),
      ..._relatedList(),
      if (_related.isEmpty && !_relatedLoading) ...[
        const SizedBox(height: Space.m),
        _sideFacts(spec),
      ],
    ];

    return PopScope(
      // Leaving the page never kills playback: the player shrinks into the
      // shell's mini-player instead.
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        final session = context.read<PlayerSession>();
        if (session.hasVideo && !session.minimized) session.minimize();
      },
      child: Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.maybePop(context)),
        title: Text(_item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        actions: [
          if (wc.wide)
            IconButton(
              tooltip: _theatre ? 'Exit theatre mode' : 'Theatre mode',
              icon: Icon(_theatre ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded),
              onPressed: () {
                setState(() => _theatre = !_theatre);
                context.read<UiSettings>().setTheatre(_theatre);
              },
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1760),
          child: ListView(
            padding: EdgeInsets.fromLTRB(gutter, Space.s, gutter, Space.xxxl + bottomInset),
            children: twoColumn
                ? [
                    Row(key: const ValueKey('watch-two-column'), crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: left)),
                      const SizedBox(width: Space.xxl),
                      SizedBox(width: 402, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: right)),
                    ]),
                  ]
                : [
                    ...left,
                    const SizedBox(height: Space.xxl),
                    ...right,
                  ],
          ),
        ),
      ),
      ),
    );
  }

  // ---------------------------------------------------------------- left column

  Widget _entityRow(ProfileSpec spec) {
    final app = context.watch<AppState>();
    final item = _item;
    final name = item.channelName.isNotEmpty ? item.channelName : (item.subtitle.isNotEmpty ? item.subtitle : spec.displayName);
    final subtype = [
      spec.watch.entityLabel,
      if (item.type == 'series') 'Series',
      if (item.rating.isNotEmpty) item.rating,
    ].join('  •  ');
    final entityItems = item.channelId.isEmpty
        ? const <ShortItem>[]
        : _related
            .where((m) => m.channelId == item.channelId)
            .map((m) => ShortItem(
                  id: m.id,
                  title: m.title,
                  thumbnail: m.poster,
                  channelName: m.channelName,
                  channelAvatar: m.channelAvatar,
                  channelId: m.channelId,
                  source: spec.shortsContext ?? 'youtube',
                ))
            .toList();
    return Row(children: [
      Avatar(url: item.channelAvatar, name: name, radius: 20),
      const SizedBox(width: Space.m),
      Expanded(
        child: InkWell(
          borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
          onTap: item.channelId.isEmpty
              ? null
              : () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChannelScreen(
                        channelId: item.channelId,
                        channelName: name,
                        channelAvatar: item.channelAvatar,
                        source: spec.shortsContext ?? 'youtube',
                        initialShorts: entityItems,
                      ),
                    ),
                  ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
            Text(subtype, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 11.5)),
          ]),
        ),
      ),
      if (spec.watch.showFollow && item.channelId.isNotEmpty)
        FilledButton.tonal(
          style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
          onPressed: app.isSubscribed(item.channelId) ? _showSubscriptions : _toggleFollow,
          child: Text(app.isSubscribed(item.channelId) ? 'Following' : 'Follow'),
        ),
    ]);
  }

  Widget _actionRow(ProfileSpec spec) {
    final app = context.watch<AppState>();
    final item = _item;
    final liked = app.isLiked(item.id, type: item.type);
    final saved = app.inWatchlist(item.id, type: item.type);
    final buttons = <Widget>[];
    for (final action in spec.watch.actions) {
      switch (action) {
        case WatchAction.like:
          buttons.add(_action(
            icon: liked ? Icons.favorite : Icons.favorite_border,
            label: liked ? 'Liked' : 'Like',
            selected: liked,
            onTap: () async {
              await toggleLikedEntry(context, _savedEntry(item));
              if (mounted) setState(() {});
            },
          ));
        case WatchAction.dislike:
          // Placeholder action: no dislike backend exists, so nothing is shown.
          break;
        case WatchAction.save:
          buttons.add(_action(
            icon: saved ? Icons.bookmark : Icons.bookmark_add_outlined,
            label: saved ? 'In Library' : 'Add to Library',
            selected: saved,
            onTap: () => toggleLibraryEntry(context, _savedEntry(item)),
          ));
        case WatchAction.share:
          buttons.add(_action(icon: Icons.share_outlined, label: 'Share', onTap: _share));
        case WatchAction.playlist:
          buttons.add(_action(icon: Icons.playlist_add, label: 'Playlist', onTap: _addToPlaylist));
        case WatchAction.download:
          // Downloads are not supported in this build; do not show a dead chip.
          break;
        case WatchAction.more:
          buttons.add(_action(icon: Icons.more_horiz, label: 'More', onTap: () => showMediaActions(context, item, source: 'watch')));
      }
    }
    return Wrap(spacing: Space.s, runSpacing: Space.s, children: buttons);
  }

  Widget _action({required IconData icon, required String label, required VoidCallback? onTap, bool selected = false, String? tooltip}) {
    final style = ButtonStyle(
      visualDensity: VisualDensity.compact,
      padding: WidgetStatePropertyAll(const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs)),
    );
    final button = selected
        ? FilledButton.tonalIcon(style: style, onPressed: onTap, icon: Icon(icon, size: Sizes.iconSmall), label: Text(label))
        : OutlinedButton.icon(style: style, onPressed: onTap, icon: Icon(icon, size: Sizes.iconSmall), label: Text(label));
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }

  Widget _detailsCard() {
    final item = _item;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final chips = [
      if (item.views.isNotEmpty) item.views,
      if (item.uploaded.isNotEmpty) item.uploaded,
      if (item.duration.isNotEmpty) item.duration,
      if (item.rating.isNotEmpty) item.rating,
      if (item.genres.isNotEmpty) item.genres.take(2).join('  ·  '),
    ];
    if (item.description.isEmpty && chips.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Space.l),
      decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: const BorderRadius.all(Radius.circular(Radii.group))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (chips.isNotEmpty) ...[
          Text(chips.join('    •    '), style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: Space.s),
        ],
        if (item.description.isNotEmpty)
          AnimatedSwitcher(
            duration: MotionScope.calmOf(context) ? Duration.zero : MotionTokens.effectsDefault.duration,
            switchInCurve: MotionTokens.effectsDefault.curve,
            switchOutCurve: MotionTokens.effectsDefault.curve,
            child: Text(
              item.description,
              key: ValueKey(_detailsOpen),
              maxLines: _detailsOpen ? null : 3,
              overflow: _detailsOpen ? TextOverflow.visible : TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(height: 1.45),
            ),
          ),
        if (item.description.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => setState(() => _detailsOpen = !_detailsOpen),
              icon: Icon(_detailsOpen ? Icons.expand_less : Icons.expand_more, size: Sizes.iconSmall),
              label: Text(_detailsOpen ? 'Show less' : 'Show more'),
            ),
          ),
      ]),
    );
  }

  /// The profile-specific sections that fill the space comments would take.
  /// Sections with no data are hidden, never rendered blank.
  List<Widget> _sections(ProfileSpec spec, {bool includeEpisodes = true}) {
    final app = context.watch<AppState>();
    final item = _item;
    final out = <Widget>[];

    if (includeEpisodes && spec.watch.infoSections.contains(WatchInfoSection.episodes) && item.episodes.isNotEmpty) {
      out.addAll(_episodesSection(app, item));
    }

    if (spec.watch.infoSections.contains(WatchInfoSection.trailers) && item.trailerId.isNotEmpty) {
      out.add(const SectionTitle('Trailers & extras'));
      out.add(_trailerLane(item.trailerId));
    }

    if (spec.watch.infoSections.contains(WatchInfoSection.chapters)) {
      final chapters = _chapters();
      if (chapters.length >= 3) {
        final scheme = Theme.of(context).colorScheme;
        out.add(const SectionTitle('Chapters'));
        out.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: Material(
            color: scheme.surfaceContainer,
            borderRadius: const BorderRadius.all(Radius.circular(Radii.group)),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (var i = 0; i < chapters.length; i++)
                InkWell(
                  onTap: () {
                    final session = context.read<PlayerSession>();
                    if (session.hasVideo) session.seekTo(chapters[i].$1);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
                    child: Row(children: [
                      Text(_clock(chapters[i].$1), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: scheme.primary)),
                      const SizedBox(width: Space.m),
                      Expanded(child: Text(chapters[i].$2, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                    ]),
                  ),
                ),
            ]),
          ),
        ));
      }
    }

    if (spec.watch.infoSections.contains(WatchInfoSection.shortsFromEntity) && spec.capabilities.hasShorts) {
      final shortItems = _related.where(_looksLikeShort).take(10).toList();
      if (shortItems.isNotEmpty) {
        out.add(const SectionTitle('Shorts'));
        out.add(SizedBox(
          height: 244,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            scrollDirection: Axis.horizontal,
            itemCount: shortItems.length,
            separatorBuilder: (_, _) => const SizedBox(width: Space.m),
            itemBuilder: (_, i) => ShortCard(
              item: ShortItem(
                id: shortItems[i].id,
                title: shortItems[i].title,
                thumbnail: shortItems[i].poster,
                channelName: shortItems[i].channelName,
                channelAvatar: shortItems[i].channelAvatar,
                channelId: shortItems[i].channelId,
                views: shortItems[i].views,
                source: spec.shortsContext ?? 'youtube',
              ),
              width: 130,
              onTap: () => _openShortFrom(shortItems, i),
            ),
          ),
        ));
      }
    }

    if (spec.watch.infoSections.contains(WatchInfoSection.cast) && item.cast.isNotEmpty) {
      out.add(const SectionTitle('Cast'));
      out.add(SizedBox(
        height: 110,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          scrollDirection: Axis.horizontal,
          itemCount: item.cast.length,
          separatorBuilder: (_, _) => const SizedBox(width: Space.m),
          itemBuilder: (_, i) => SizedBox(
            width: 76,
            child: Column(children: [
              Avatar(url: i < item.castPhotos.length ? item.castPhotos[i] : '', name: item.cast[i], radius: 28),
              const SizedBox(height: Space.xs),
              Text(item.cast[i], maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5)),
            ]),
          ),
        ),
      ));
    }

    if (spec.watch.infoSections.contains(WatchInfoSection.facts)) {
      final facts = <(String, String)>[
        ('Type', item.type == 'series' ? 'Series' : item.type == 'youtube' ? 'Video' : item.type == 'adult' ? 'Adult' : 'Movie'),
        if (item.rating.isNotEmpty) ('Rating', item.rating),
        if (item.duration.isNotEmpty) ('Duration', item.duration),
        if (item.views.isNotEmpty) ('Views', item.views),
        if (item.uploaded.isNotEmpty) ('Published', item.uploaded),
        if (item.genres.isNotEmpty) ('Genres', item.genres.join(', ')),
        if (item.channelName.isNotEmpty) (spec.watch.entityLabel, item.channelName),
      ];
      if (facts.isNotEmpty) {
        out.add(const SectionTitle('Facts'));
        out.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: Column(children: [
            for (final f in facts)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                child: Row(children: [
                  Expanded(child: Text(f.$1, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12))),
                  Text(f.$2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ]),
              ),
          ]),
        ));
      }
    }

    if (spec.watch.infoSections.contains(WatchInfoSection.moreLikeThis) && _related.isNotEmpty) {
      out.add(const SectionTitle('More like this'));
      out.add(_miniLane(_related.take(10).toList()));
    }

    if (spec.watch.infoSections.contains(WatchInfoSection.moreFromEntity) && item.channelId.isNotEmpty) {
      final fromEntity = _related.where((m) => m.channelId == item.channelId).take(10).toList();
      if (fromEntity.isNotEmpty) {
        final name = item.channelName.isNotEmpty ? item.channelName : spec.watch.entityLabel;
        out.add(SectionTitle('More from $name'));
        out.add(_miniLane(fromEntity));
      }
    }

    if (spec.watch.infoSections.contains(WatchInfoSection.inPlaylists)) {
      final inLists = app.collectionsContaining(item.id);
      if (inLists.isNotEmpty) {
        out.add(const SectionTitle('In playlists'));
        out.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: Wrap(spacing: Space.s, runSpacing: Space.s, children: [
            for (final name in inLists)
              ToggleChip(
                label: name,
                selected: true,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen(name: name))),
              ),
          ]),
        ));
      }
    }

    if (spec.watch.infoSections.contains(WatchInfoSection.activity)) {
      final progress = app.progressFor(item.id);
      if (progress != null) {
        out.add(const SectionTitle('Your activity'));
        out.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: Container(
            padding: const EdgeInsets.all(Space.l),
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainer, borderRadius: const BorderRadius.all(Radius.circular(Radii.group))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              LinearProgressIndicator(value: progress.fraction, minHeight: 4),
              const SizedBox(height: Space.s),
              Text('${(progress.fraction * 100).round()}% watched   •   last watched ${_ago(progress.updatedAt)}', style: const TextStyle(fontSize: 12)),
              if (app.inWatchlist(item.id, type: item.type) || app.isLiked(item.id, type: item.type)) ...[
                const SizedBox(height: Space.s),
                Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                  if (app.inWatchlist(item.id, type: item.type)) ToggleChip(label: 'In Library', selected: true, onTap: () => toggleLibraryEntry(context, _savedEntry(item))),
                  if (app.isLiked(item.id, type: item.type)) ToggleChip(label: 'Liked', selected: true, onTap: () => toggleLikedEntry(context, _savedEntry(item))),
                ]),
              ],
              const SizedBox(height: Space.s),
              Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: () => app.markUnwatched(item.id),
                  icon: const Icon(Icons.restart_alt, size: Sizes.iconSmall),
                  label: const Text('Start over'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: () {
                    final previous = app.progressFor(item.id);
                    app.markWatched(item);
                    showUndoMessage(context, 'Marked as watched.', () {
                      if (previous != null) {
                        app.restoreProgress([previous]);
                      } else {
                        app.removeProgress(item.id, type: item.type);
                      }
                    });
                  },
                  icon: const Icon(Icons.check, size: Sizes.iconSmall),
                  label: const Text('Mark as watched'),
                ),
              ]),
            ]),
          ),
        ));
      }
    }
    return out;
  }

  List<Widget> _episodesSection(AppState app, MediaItem item) {
    final seasons = item.episodes.map((e) => e.season).toSet().toList()..sort();
    final activeSeason = _season ?? seasons.first;
    final episodes = item.episodes.where((e) => e.season == activeSeason).toList();
    return [
      SectionTitle('Episodes', action: seasons.length > 1 ? 'Season $activeSeason' : null),
      if (seasons.length > 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.s),
          child: Wrap(spacing: Space.s, runSpacing: Space.s, children: [
            for (final s in seasons)
              ToggleChip(label: 'Season $s', selected: s == activeSeason, onTap: () => setState(() => _season = s)),
          ]),
        ),
      for (final ep in episodes)
        _episodeTile(app, item, ep),
    ];
  }

  Widget _episodeTile(AppState app, MediaItem item, EpisodeItem ep) {
    final scheme = Theme.of(context).colorScheme;
    final progress = app.progressFor('${item.id}:${ep.season}:${ep.episode}');
    final active = _episode?.id == ep.id;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.s),
      child: Material(
        color: active ? scheme.primaryContainer : scheme.surfaceContainer,
        borderRadius: const BorderRadius.all(Radius.circular(Radii.group)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            setState(() => _episode = ep);
            _open();
          },
          child: Padding(
            padding: const EdgeInsets.all(Space.s),
            child: Row(children: [
              ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
                child: SizedBox(width: 120, height: 68, child: NetImage(ep.thumbnail, fallback: Icons.play_circle_outline)),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('S${ep.season} E${ep.episode}  •  ${ep.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  const SizedBox(height: Space.xxs),
                  Text(ep.description.isEmpty ? 'Tap to play this episode' : ep.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11.5)),
                  if (progress != null) ...[
                    const SizedBox(height: Space.xs),
                    LinearProgressIndicator(value: progress.fraction, minHeight: 2.5),
                  ],
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- right column
  List<String> get _filters => ProfileScope.specOf(context).watch.relatedFilters;

  String get _activeFilter {
    final filters = _filters;
    if (filters.isEmpty) return 'All';
    return filters[_filter.clamp(0, filters.length - 1)];
  }

  List<MediaItem> get _visibleRelated {
    final label = _activeFilter.toLowerCase();
    final app = context.read<AppState>();
    if (label.contains('unwatched')) return _related.where((m) => app.progressFor(m.id) == null).toList();
    if (label.contains('channel') || label.contains('studio') || label.contains('entity')) {
      final id = _item.channelId;
      if (id.isEmpty) return _related;
      return _related.where((m) => m.channelId == id).toList();
    }
    return _related;
  }

  Widget _filterChips(ProfileSpec spec) {
    if (spec.watch.relatedFilters.isEmpty) return const SizedBox.shrink();
    // A single-child scroll view builds every chip (there are only a handful)
    // while still scrolling horizontally in the 402dp column.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < spec.watch.relatedFilters.length; i++) ...[
            if (i > 0) const SizedBox(width: Space.s),
            ToggleChip(
              label: spec.watch.relatedFilters[i],
              selected: i == _filter,
              onTap: () => setState(() => _filter = i),
            ),
          ],
        ],
      ),
    );
  }

  /// Persistent offline / source-unavailable banner above the player.
  Widget _offlineBanner() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: Space.m),
      padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
      decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: const BorderRadius.all(Radius.circular(Radii.group))),
      child: Row(children: [
        Icon(Icons.wifi_off_rounded, size: Sizes.iconSmall, color: scheme.onErrorContainer),
        const SizedBox(width: Space.s),
        Expanded(
          child: Text(
            'You may be offline. Check your connection and retry.',
            style: TextStyle(fontSize: 12, color: scheme.onErrorContainer),
          ),
        ),
        TextButton(onPressed: _open, child: const Text('Retry')),
      ]),
    );
  }

  /// Items the user queued from the related menu, playable in order.
  Widget _queueCard() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(Space.m),
      decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: const BorderRadius.all(Radius.circular(Radii.group))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Queue', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: scheme.onSurface)),
          const Spacer(),
          Text('${_queue.length}', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
        ]),
        for (var i = 0; i < _queue.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: Space.s),
            child: Row(children: [
              ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(Radii.inner)),
                child: SizedBox(width: 72, height: 40, child: NetImage(_queue[i].poster, fallback: Icons.play_circle_outline)),
              ),
              const SizedBox(width: Space.s),
              Expanded(
                child: GestureDetector(
                  onTap: () => _openRelated(_queue[i]),
                  child: Text(_queue[i].title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                onPressed: () => setState(() => _queue.removeAt(i)),
                icon: const Icon(Icons.close_rounded),
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _upNextCard() {    final next = _nextCandidate;
    if (next == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(Space.m),
      decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: const BorderRadius.all(Radius.circular(Radii.group))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Up next', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: scheme.onSurface)),
          const Spacer(),
          Text('Autoplay', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
          Switch(
            value: _autoplay,
            onChanged: (v) {
              setState(() {
                _autoplay = v;
                _autoplayCancelled = !v;
              });
              context.read<UiSettings>().setAutoplay(v);
            },
          ),
        ]),
        InkWell(
          onTap: () => _openRelated(next),
          child: Row(children: [
            ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
              child: SizedBox(width: 120, height: 68, child: NetImage(next.poster, fallback: Icons.play_circle_outline)),
            ),
            const SizedBox(width: Space.m),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(next.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.2)),
                const SizedBox(height: Space.xxs),
                Text(next.channelName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant)),
              ]),
            ),
          ]),
        ),
        // Countdown ring in the last 30 seconds, with cancel / play now.
        ValueListenableBuilder<Duration?>(
          valueListenable: _remaining,
          builder: (context, left, _) {
            if (left == null || left > const Duration(seconds: 30) || _autoplayCancelled) return const SizedBox.shrink();
            final value = (left.inMilliseconds / 30000).clamp(0.0, 1.0);
            return Padding(
              padding: const EdgeInsets.only(top: Space.s),
              child: Row(children: [
                SizedBox(width: 22, height: 22, child: CircularProgressIndicator(value: value, strokeWidth: 2.5)),
                const SizedBox(width: Space.s),
                Text('${left.inSeconds}s', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                const Spacer(),
                TextButton(onPressed: () => setState(() => _autoplayCancelled = true), child: const Text('Cancel')),
                const SizedBox(width: Space.xs),
                FilledButton(onPressed: () => _openRelated(next), child: const Text('Play now')),
              ]),
            );
          },
        ),
      ]),
    );
  }

  List<Widget> _relatedList() {
    if (_relatedLoading) {
      return [for (var i = 0; i < 4; i++) const Padding(padding: EdgeInsets.only(bottom: Space.m), child: SkeletonVideo())];
    }
    final list = _visibleRelated;
    if (list.isEmpty) return [const EmptyState(message: 'No related videos.', icon: Icons.video_library_outlined)];
    return [
      SectionTitle('Related'),
      for (var i = 0; i < list.length; i++) Reveal(index: i, child: _relatedRow(list[i])),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.m),
        child: Center(child: Text('End of related videos', style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant))),
      ),
    ];
  }

  Widget _relatedRow(MediaItem m) => _RelatedRow(
        item: m,
        onTap: () => _openRelated(m),
        onMenu: (position) => _showRelatedMenu(m, position),
      );

  Future<void> _showRelatedMenu(MediaItem m, Offset globalPosition) async {
    final app = context.read<AppState>();
    final overlay = Overlay.of(context).context.findRenderObject();
    if (overlay is! RenderBox) return;
    final position = RelativeRect.fromRect(Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1), Offset.zero & overlay.size);
    final saved = app.inWatchlist(m.id, type: m.type);
    final selected = await showMenu<String>(
      context: context,
      position: position,
      items: [
        const PopupMenuItem(value: 'next', child: Text('Play next')),
        const PopupMenuItem(value: 'queue', child: Text('Add to queue')),
        PopupMenuItem(value: 'save', child: Text(saved ? 'Remove from Library' : 'Add to Library')),
        const PopupMenuItem(value: 'share', child: Text('Share')),
        const PopupMenuItem(value: 'hide', child: Text('Not interested')),
      ],
    );
    if (!mounted || selected == null) return;
    switch (selected) {
      case 'next':
        setState(() => _playNextId = m.id);
        showAppMessage(context, 'Will play next.');
      case 'queue':
        if (!_queue.any((q) => q.id == m.id)) setState(() => _queue.add(m));
        showAppMessage(context, 'Added to queue.');
      case 'save':
        await toggleLibraryEntry(context, _savedEntry(m));
      case 'share':
        final link = _shareLink(m);
        if (link.isEmpty) {
          showAppMessage(context, 'No share link for this item.');
        } else {
          Clipboard.setData(ClipboardData(text: link));
          showAppMessage(context, 'Link copied to clipboard.');
        }
      case 'hide':
        await app.hideItem(m.id);
        if (mounted) setState(() => _related = _related.where((x) => x.id != m.id).toList());
    }
  }

  void _openRelated(MediaItem m) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPage(item: m)));
  }

  /// Fills the secondary column when the related source returns nothing, so
  /// the space beside the video is never blank.
  Widget _sideFacts(ProfileSpec spec) {
    final item = _item;
    final scheme = Theme.of(context).colorScheme;
    final facts = <(String, String)>[
      ('Type', item.type == 'series' ? 'Series' : item.type == 'youtube' ? 'Video' : item.type == 'adult' ? 'Adult' : 'Movie'),
      if (item.rating.isNotEmpty) ('Rating', item.rating),
      if (item.duration.isNotEmpty) ('Duration', item.duration),
      if (item.views.isNotEmpty) ('Views', item.views),
      if (item.uploaded.isNotEmpty) ('Published', item.uploaded),
      if (item.genres.isNotEmpty) ('Genres', item.genres.join(', ')),
      if (item.channelName.isNotEmpty) (spec.watch.entityLabel, item.channelName),
    ];
    if (facts.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionTitle('About'),
      Container(
        padding: const EdgeInsets.all(Space.l),
        decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: const BorderRadius.all(Radius.circular(Radii.group))),
        child: Column(children: [
          for (final f in facts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Row(children: [
                Expanded(child: Text(f.$1, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12))),
                Flexible(child: Text(f.$2, textAlign: TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
              ]),
            ),
        ]),
      ),
    ]);
  }

  // ---------------------------------------------------------------- lanes

  /// Plays a trailer through the YouTube resolver. The trailer item is
  /// marked `trailer-*`, which the session already treats as ad-free and
  /// history-free.
  Future<void> _playTrailer(String videoId) async {
    final session = context.read<PlayerSession>();
    await session.start(
      MediaItem(
        id: 'trailer-$videoId',
        title: '${_item.title} — Trailer',
        type: 'youtube',
        poster: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        channelName: _item.channelName,
        channelId: _item.channelId,
      ),
      recordHistory: false,
      loader: () async {
        final url = await YoutubeService.streamUrl(videoId);
        return url.isEmpty ? const <StreamOption>[] : [StreamOption(url: url, label: 'Trailer')];
      },
    );
    if (!mounted) return;
    if (!session.hasVideo) {
      showAppMessage(context, 'Trailer not available right now.', tone: AppMessageTone.error);
    }
  }

  Widget _trailerLane(String videoId) {
    return SizedBox(
      height: 150,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        scrollDirection: Axis.horizontal,
        children: [
          InkWell(
            onTap: () => _playTrailer(videoId),
            borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
            child: SizedBox(
              width: 220,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ClipRRect(
                  borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(fit: StackFit.expand, children: [
                      NetImage('https://i.ytimg.com/vi/$videoId/hqdefault.jpg', fallback: Icons.movie_outlined),
                      const Center(child: Icon(Icons.play_circle_fill_rounded, size: 40)),
                    ]),
                  ),
                ),
                const SizedBox(height: Space.xs),
                const Text('Official trailer', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniLane(List<MediaItem> list) {
    return SizedBox(
      height: 150,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        scrollDirection: Axis.horizontal,
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.m),
        itemBuilder: (_, i) => _miniCard(list[i]),
      ),
    );
  }

  Widget _miniCard(MediaItem m) {
    return InkWell(
      onTap: () => _openRelated(m),
      borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
      child: SizedBox(
        width: 180,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
            child: AspectRatio(aspectRatio: 16 / 9, child: NetImage(m.poster, fallback: Icons.play_circle_outline)),
          ),
          const SizedBox(height: Space.xs),
          Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, height: 1.2)),
        ]),
      ),
    );
  }

  String _ago(int millis) {
    if (millis <= 0) return 'recently';
    final diff = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(millis));
    if (diff.inDays > 0) return '${diff.inDays}d ago';
    if (diff.inHours > 0) return '${diff.inHours}h ago';
    if (diff.inMinutes > 0) return '${diff.inMinutes}m ago';
    return 'just now';
  }

  // ---------------------------------------------------------------- chapters & shorts

  /// Chapter markers parsed from the description ("0:00 Intro"). YouTube
  /// puts them there, so no extra request is needed; fewer than three is not
  /// a chapter list and is ignored.
  List<(Duration, String)> _chapters() => [
        for (final c in parseChapters(_item.description)) (c.at, c.title),
      ];

  String _clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
  }

  /// Related items under ~65 seconds are treated as shorts.
  bool _looksLikeShort(MediaItem m) {
    if (m.type == 'short') return true;
    final parts = m.duration.split(':');
    if (parts.length < 2) return false;
    final seconds = int.tryParse(parts.last) ?? 0;
    final minutes = int.tryParse(parts[parts.length - 2]) ?? 0;
    final total = minutes * 60 + seconds;
    return total > 0 && total <= 65;
  }

  void _openShortFrom(List<MediaItem> source, int index) {
    final seeds = source
        .map((m) => ShortItem(
              id: m.id,
              title: m.title,
              thumbnail: m.poster,
              channelName: m.channelName,
              channelAvatar: m.channelAvatar,
              channelId: m.channelId,
              views: m.views,
              source: ProfileScope.specOf(context).shortsContext ?? 'youtube',
            ))
        .toList();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ShortsScreen(
          contextType: ProfileScope.specOf(context).shortsContext ?? 'youtube',
          seedItems: seeds,
          initialIndex: index,
        ),
      ),
    );
  }
}

/// One related item in the secondary column. Hover reveals its menu button;
/// right-click (desktop) or long-press (touch) opens the same menu; resume
/// progress is drawn on the thumbnail.
class _RelatedRow extends StatefulWidget {
  final MediaItem item;
  final VoidCallback onTap;
  final ValueChanged<Offset> onMenu;

  const _RelatedRow({required this.item, required this.onTap, required this.onMenu});

  @override
  State<_RelatedRow> createState() => _RelatedRowState();
}

class _RelatedRowState extends State<_RelatedRow> {
  bool _hover = false;
  final _menuKey = GlobalKey();

  void _openMenu() {
    final box = _menuKey.currentContext?.findRenderObject() as RenderBox?;
    final position = box == null ? Offset.zero : box.localToGlobal(Offset(box.size.width, box.size.height / 2));
    widget.onMenu(position);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.item;
    final app = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final progress = app.progressFor(m.id);
    final meta = [m.channelName, m.views, m.uploaded].where((e) => e.isNotEmpty).join('  •  ');
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onSecondaryTapDown: (details) => widget.onMenu(details.globalPosition),
        child: Padding(
          padding: const EdgeInsets.only(bottom: Space.m),
          child: InkWell(
            borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
            onTap: widget.onTap,
            onLongPress: _openMenu,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(Radii.thumb)),
                child: SizedBox(
                  width: 168,
                  height: 94,
                  child: Stack(fit: StackFit.expand, children: [
                    NetImage(m.poster, fallback: Icons.play_circle_outline),
                    if (m.duration.isNotEmpty)
                      Positioned(
                        right: Space.xs,
                        bottom: Space.xs,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(Radii.inner)),
                          child: Text(m.duration, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    if (progress != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LinearProgressIndicator(value: progress.fraction, minHeight: 3),
                      ),
                  ]),
                ),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.2)),
                  const SizedBox(height: Space.xxs),
                  Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant)),
                ]),
              ),
              if (app.inWatchlist(m.id, type: m.type))
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Icon(Icons.bookmark_rounded, size: 15, color: AppColors.muted),
                ),
              IconButton(
                key: _menuKey,
                visualDensity: VisualDensity.compact,
                iconSize: Sizes.iconSmall,
                tooltip: 'More',
                onPressed: _openMenu,
                icon: Icon(Icons.more_vert, color: _hover ? null : AppColors.muted),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
