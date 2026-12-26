import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../player_session.dart';
import '../profiles/profile_scope.dart';
import '../services/playback_resolver.dart';
import '../design/tokens.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../watch/watch_page.dart';
import '../widgets/collection_sheet.dart';
import '../widgets/common.dart';
import '../widgets/library_button.dart';
import '../widgets/media_actions.dart';
import '../widgets/primitives/app_message.dart';
import '../widgets/primitives/app_sheet.dart';
import 'collection_screen.dart';
import 'detail_screen.dart';
import 'player_screen.dart';
import 'shorts_screen.dart';

enum _LibTab { continueWatching, watchlist, liked, history }

enum _LibFilter { all, movies, series }

enum _Sort { recent, az, movies, series }

enum _HistoryFilter { all, videos, shorts }

class LibraryScreen extends StatefulWidget {
  /// Section to open on first build (spec id such as `history` or `watchlist`).
  final String? initialTab;
  const LibraryScreen({super.key, this.initialTab});

  /// Set to true (for example by the header History button) to jump to the
  /// History section without rebuilding the shell. Consumed resetting it to
  /// false.
  static final ValueNotifier<bool> openHistory = ValueNotifier<bool>(false);

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  _LibTab _tab = _LibTab.continueWatching;
  _Sort _sort = _Sort.recent;
  bool _blurAdult = true;
  _LibFilter _libFilter = _LibFilter.all;
  bool _libSearching = false;
  String _libQuery = '';
  final _libSearch = TextEditingController();
  bool _selectMode = false;
  final Set<String> _selectedIds = <String>{};

  @override
  void initState() {
    super.initState();
    final initial = widget.initialTab;
    if (initial != null) {
      final t = _tabOf(initial);
      if (t != null) _tab = t;
    }
    LibraryScreen.openHistory.addListener(_onOpenHistory);
  }

  @override
  void dispose() {
    LibraryScreen.openHistory.removeListener(_onOpenHistory);
    _libSearch.dispose();
    super.dispose();
  }

  void _onOpenHistory() {
    if (!LibraryScreen.openHistory.value) return;
    LibraryScreen.openHistory.value = false;
    if (mounted) setState(() => _tab = _LibTab.history);
  }

  void _snack(String message) {
    showAppMessage(context, message);
  }

  void _toggleSelectMode([bool? value]) {
    setState(() {
      _selectMode = value ?? !_selectMode;
      if (!_selectMode) _selectedIds.clear();
    });
  }

  void _toggleSelected(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _deleteSelected(AppState app) async {
    final ids = _selectedIds.toSet();
    if (ids.isEmpty) return;
    switch (_tab) {
      case _LibTab.watchlist:
        for (final id in ids) {
          app.removeFromWatchlist(id);
        }
        break;
      case _LibTab.liked:
        for (final id in ids) {
          app.toggleLiked(id, type: 'movie');
        }
        break;
      case _LibTab.history:
        for (final id in ids) {
          await app.removeHistory(id);
        }
        break;
      case _LibTab.continueWatching:
        for (final id in ids) {
          await app.removeContinueWatching(id);
        }
        break;
    }
    _snack('Removed ${ids.length} item(s).');
    _toggleSelectMode(false);
  }

  Future<void> _openBulkSelectDialog(AppState app, List<({String id, String title})> items) async {
    final selected = _selectedIds.toSet();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
        return AlertDialog(
          title: const Text('Select items'),
          content: SizedBox(
            width: 420,
            height: 420,
            child: ListView.builder(
              itemCount: items.length,
              itemBuilder: (_, i) {
                final it = items[i];
                final on = selected.contains(it.id);
                return CheckboxListTile(
                  value: on,
                  title: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onChanged: (v) {
                    setLocal(() { if (v == true) selected.add(it.id); else selected.remove(it.id); });
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                setState(() { _selectedIds..clear()..addAll(selected); _selectMode = selected.isNotEmpty; });
                Navigator.pop(ctx);
              },
              child: const Text('Apply'),
            ),
          ],
        );
      }),
    );
  }

  /// The player opens immediately and shows its loading/error frame while the
  /// source list resolves, so playback never sits behind a blind spinner.
  Future<void> _playMedia(MediaItem item, {Duration? startAt, EpisodeItem? episode}) async {
    final session = context.read<PlayerSession>();
    final nav = Navigator.of(context);
    if (item.type == 'youtube') {
      // The Watch page owns YouTube playback (and reattaches to a running session).
      nav.push(MaterialPageRoute(builder: (_) => WatchPage(item: item)));
      return;
    }
    unawaited(session.start(
      item,
      episode: episode,
      startAt: startAt,
      recordHistory: startAt == null,
      loader: () => resolveStreams(item, episode: episode),
    ));
    nav.push(MaterialPageRoute(
      builder: (_) => PlayerScreen(
        series: item.type == 'series' ? item : null,
        currentEpisode: episode,
      ),
    ));
  }

  Future<void> _resume(WatchEntry e) async {
    final episode = e.season > 0
        ? EpisodeItem(
            id: '${e.id}:${e.season}:${e.episode}',
            title: e.episodeTitle,
            season: e.season,
            episode: e.episode,
            data: e.episodeData,
          )
        : null;
    await _playMedia(e.toMedia(), startAt: Duration(milliseconds: e.positionMs), episode: episode);
  }

  Future<void> _nextEpisode(WatchEntry e) async {
    if (!e.hasNextEpisode) return;
    final episode = EpisodeItem(
      id: '${e.id}:${e.nextSeason}:${e.nextEpisode}',
      title: e.nextEpisodeTitle,
      season: e.nextSeason,
      episode: e.nextEpisode,
    );
    await _playMedia(e.toMedia(), episode: episode);
  }

  void _openShortAt(HistoryEntry h, List<HistoryEntry> all) {
    final shorts = all.where((e) => e.isShort).map(_shortItem).toList();
    final index = shorts.indexWhere((s) => s.id == h.id);
    if (shorts.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ShortsScreen(
          contextType: ProfileScope.specOf(context).shortsContext ?? 'youtube',
          seedItems: shorts,
          initialIndex: index < 0 ? 0 : index,
        ),
      ),
    );
  }

  ShortItem _shortItem(HistoryEntry h) => ShortItem(
        id: h.id,
        title: h.title,
        thumbnail: h.poster,
        streamUrl: h.streamUrl,
        channelName: h.channelName,
        channelAvatar: h.channelAvatar,
        channelId: h.channelId,
        views: h.views,
        source: h.type == 'adult' ? 'adult' : 'youtube',
      );

  Future<void> _openHistory(HistoryEntry h, List<HistoryEntry> all) async {
    if (h.isShort) {
      _openShortAt(h, all);
      return;
    }
    final media = h.toMedia();
    if (media.isMovieLike) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(item: media)));
    } else {
      await _playMedia(media);
    }
  }

  Future<void> _addToPlaylist(String defaultName, {SavedEntry? entry}) async {
    if (entry != null) {
      await showAddToCollectionSheet(context, entry, title: 'Add to playlist', newLabel: 'New playlist…', defaultName: defaultName);
      return;
    }
    final controller = TextEditingController(text: defaultName);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('New playlist'),
        content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(hintText: 'Playlist name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogCtx, controller.text), child: const Text('Create')),
        ],
      ),
    );
    controller.dispose();
    final clean = (name ?? '').trim();
    if (clean.isEmpty || !mounted) return;
    await context.read<AppState>().createCollection(clean);
    if (mounted) _snack('Playlist "$clean" ready.');
  }

  String _shareLink(HistoryEntry h) {
    if (h.type == 'youtube' || h.type == 'short') return 'https://youtube.com/watch?v=${h.id}';
    if (h.type == 'adult') return h.id.startsWith('http') ? h.id : '';
    if (h.id.startsWith('tt')) return 'https://www.imdb.com/title/${h.id}';
    if (h.id.startsWith('tmdb:')) return 'https://www.themoviedb.org/movie/${h.id.substring(5)}';
    return '';
  }

  Future<void> _historyMenu(HistoryEntry h) async {
    final app = context.read<AppState>();
    await showAppSheet<void>(
      context,
      builder: (sheetCtx) => Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Remove from history'),
            onTap: () async {
              Navigator.pop(sheetCtx);
              await app.removeHistory(h.id);
              if (mounted) {
                showUndoMessage(context, 'Removed from history.', () => app.restoreHistory([h]));
              }
            },
          ),
          ListTile(
            leading: Icon(app.inWatchlist(h.id) ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined),
            title: Text(app.inWatchlist(h.id) ? 'Remove from Library' : 'Add to Library'),
            onTap: () {
              Navigator.pop(sheetCtx);
              toggleLibraryEntry(context, SavedEntry.fromHistory(h));
            },
          ),
          ListTile(
            leading: const Icon(Icons.playlist_add),
            title: const Text('Add to playlist'),
            onTap: () {
              Navigator.pop(sheetCtx);
              _addToPlaylist('My playlist', entry: SavedEntry.fromHistory(h));
            },
          ),
          ListTile(
            leading: const Icon(Icons.share_outlined),
            title: const Text('Share'),
            onTap: () {
              Navigator.pop(sheetCtx);
              final link = _shareLink(h);
              if (link.isEmpty) {
                _snack('No share link for this item.');
              } else {
                Clipboard.setData(ClipboardData(text: link));
                _snack('Link copied to clipboard.');
              }
            },
          ),
        ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final spec = ProfileScope.of(context);
    return SafeArea(
      bottom: false,
      child: switch (spec.libraryLayout) {
        LibraryLayout.progress => _moviesLibrary(app, spec),
        LibraryLayout.shelves || LibraryLayout.private => _shelfLibrary(app, spec),
      },
    );
  }

  // ------------------------------------------------------------ shared header

  /// Page title row. The shell header owns the avatar; this carries the
  /// title, the stat cells and the per-page actions.
  Widget _header(ProfileSpec spec, {required List<({String value, String label})> stats, List<Widget> actions = const []}) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 0),
        child: Row(children: [
          Expanded(child: Text(spec.displayName, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900))),
          ...actions,
        ]),
      ),
      _statsRow(stats),
    ]);
  }

  /// Divided stat cells in one horizontal row — the old subtitle wrapped onto
  /// two lines on narrow phones.
  Widget _statsRow(List<({String value, String label})> cells) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // Natural height: the row grows with the font scale instead of clipping,
    // and scrolls sideways if the cells do not fit.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(Space.page, Space.xs, Space.page, 0),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0)
              Container(
                width: 1,
                height: 24,
                margin: const EdgeInsets.symmetric(horizontal: Space.m),
                color: scheme.outlineVariant,
              ),
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cells[i].value, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w900, color: scheme.onSurface)),
              Text(cells[i].label, style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
            ]),
          ],
        ],
      ),
    );
  }

  /// Artwork stays blurred only where the spec marks the library private.
  bool get _blurOn => ProfileScope.specOf(context).libraryLayout == LibraryLayout.private && _blurAdult;

  // ------------------------------------------------------------ movies library

  Widget _moviesLibrary(AppState app, ProfileSpec spec) {
    // Defence in depth: never render another profile's data even if a stored
    // entry was mislabelled.
    final progress = app.progress.where((e) => profileForContent(e.type) == app.profile).toList();
    final continueList = progress.where((e) => !e.finished).toList();
    final finished = progress.where((e) => e.finished).toList();
    // Watchlist and liked are stored per profile map already; do not filter by
    // content type here so extension titles tagged "adult" still show up in
    // the profile where they were saved.
    final watchlist = app.watchlist;
    final liked = app.likedEntries;
    final history = app.history.where((h) => profileForHistory(h) == app.profile).toList();
    final counts = <_LibTab, int>{
      _LibTab.continueWatching: continueList.length,
      _LibTab.watchlist: watchlist.length + liked.length,
      _LibTab.liked: liked.length,
      _LibTab.history: history.length,
    };

    // The spec decides which sections exist and what they are called; ids it
    // does not know are ignored instead of being hard-coded here.
    final sections = <({LibrarySectionSpec section, _LibTab tab})>[];
    for (final s in spec.libraryTabs) {
      final tab = _tabOf(s.id);
      if (tab != null && !sections.any((e) => e.tab == tab)) sections.add((section: s, tab: tab));
    }
    final active = sections.any((e) => e.tab == _tab)
        ? _tab
        : (sections.isNotEmpty ? sections.first.tab : _LibTab.continueWatching);

    return RefreshIndicator(
      onRefresh: () async {
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (mounted) setState(() {});
      },
      child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 120),
      children: [
        _header(
          spec,
          stats: [
            (value: '${continueList.length}', label: 'in progress'),
            (value: '${finished.length}', label: 'finished'),
            (value: '${watchlist.length}', label: 'watchlist'),
            (value: '${liked.length}', label: 'liked'),
          ],
          actions: [
            IconButton(
              tooltip: _libSearching ? 'Close search' : 'Search library',
              icon: Icon(_libSearching ? Icons.close_rounded : Icons.search_rounded, size: 20),
              onPressed: () => setState(() {
                _libSearching = !_libSearching;
                if (!_libSearching) {
                  _libQuery = '';
                  _libSearch.clear();
                }
              }),
            ),
          ],
        ),
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
            for (final e in sections) ...[
              ChoiceChip(
                avatar: Icon(e.section.icon, size: 15),
                label: Text('${e.section.title} ${counts[e.tab] ?? 0}'),
                selected: active == e.tab,
                onSelected: (_) => setState(() => _tab = e.tab),
              ),
              const SizedBox(width: 8),
            ],
          ]),
        ),
        if (_libSearching)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: TextField(
              key: const ValueKey('library-search'),
              controller: _libSearch,
              decoration: const InputDecoration(
                hintText: 'Search your Library and history',
                prefixIcon: Icon(Icons.search_rounded, size: 18),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _libQuery = v.trim()),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 10, 0),
          // Wraps instead of overflowing when the font scale or a narrow
          // window leaves no room for all controls on one line.
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Space.s,
            runSpacing: Space.xs,
            children: [
              if (active == _LibTab.watchlist)
                PopupMenuButton<_LibFilter>(
                  tooltip: 'Filter',
                  initialValue: _libFilter,
                  onSelected: (v) => setState(() => _libFilter = v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: _LibFilter.all, child: Text('All types')),
                    PopupMenuItem(value: _LibFilter.movies, child: Text('Movies only')),
                    PopupMenuItem(value: _LibFilter.series, child: Text('Series only')),
                  ],
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.filter_list_rounded, size: 17),
                    const SizedBox(width: 5),
                    Text(_libFilterLabel(_libFilter), style: const TextStyle(fontSize: 12)),
                  ]),
                )
              else
                const SizedBox.shrink(),
              PopupMenuButton<_Sort>(
                tooltip: 'Sort',
                initialValue: _sort,
                onSelected: (v) => setState(() => _sort = v),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: _Sort.recent, child: Text('Recent')),
                  PopupMenuItem(value: _Sort.az, child: Text('A-Z')),
                  PopupMenuItem(value: _Sort.movies, child: Text('Movies only')),
                  PopupMenuItem(value: _Sort.series, child: Text('Series only')),
                ],
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.sort, size: 17),
                  const SizedBox(width: 5),
                  Text(_sortLabel(_sort), style: const TextStyle(fontSize: 12)),
                ]),
              ),
              Row(mainAxisSize: MainAxisSize.min, children: [
                FilterChip(
                  avatar: Icon(app.historyPaused ? Icons.pause_circle_outline : Icons.play_circle_outline, size: 15),
                  label: Text(app.historyPaused ? 'History paused' : 'Pause history', style: const TextStyle(fontSize: 10.5)),
                  selected: app.historyPaused,
                  onSelected: (v) => app.setHistoryPaused(v),
                ),
                PopupMenuButton<String>(
                  tooltip: 'More',
                  icon: const Icon(Icons.more_vert, size: 19),
                  onSelected: (value) => _sectionMenu(app, value, active),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'select', child: Text(_selectMode ? 'Cancel selection' : 'Select items')),
                    if (_selectMode)
                      PopupMenuItem(value: 'delete_selected', child: Text('Delete selected (${_selectedIds.length})')),
                    if (_selectMode)
                      const PopupMenuItem(value: 'move_watchlist', child: Text('Move selected to Watch Later')),
                    PopupMenuItem(
                      value: 'clear',
                      child: Text(switch (active) {
                        _LibTab.continueWatching => 'Clear Continue watching',
                        _LibTab.watchlist => 'Clear Library and Liked',
                        _LibTab.liked => 'Clear liked',
                        _LibTab.history => 'Clear history',
                      }),
                    ),
                    const PopupMenuItem(value: 'hidden', child: Text('Hidden titles & channels')),
                  ],
                ),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 8),
        ..._moviesTabContent(app, active, continueList, finished, watchlist, liked, history),
      ],
      ),
    );
  }

  Future<void> _sectionMenu(AppState app, String value, _LibTab active) async {
    if (value == 'hidden') {
      await _showHiddenSheet(app);
      return;
    }
    if (value == 'select') {
      final items = <({String id, String title})>[];
      switch (active) {
        case _LibTab.watchlist:
          for (final e in app.watchlist) { items.add((id: e.id, title: e.title)); }
        case _LibTab.liked:
          for (final e in app.likedEntries) { items.add((id: e.id, title: e.title)); }
        case _LibTab.history:
          for (final h in app.history.where((h) => profileForHistory(h) == app.profile)) { items.add((id: h.id, title: h.title)); }
        case _LibTab.continueWatching:
          for (final p in app.continueWatching) { items.add((id: p.id, title: p.title)); }
      }
      await _openBulkSelectDialog(app, items);
      return;
    }
    if (value == 'delete_selected') {
      await _deleteSelected(app);
      return;
    }
    if (value == 'move_watchlist') {
      final ids = _selectedIds.toSet();
      final byId = <String, SavedEntry>{};
      for (final e in app.watchlist) { byId[e.id] = e; }
      for (final e in app.likedEntries) { byId[e.id] = e; }
      for (final h in app.history) { byId[h.id] = SavedEntry.fromHistory(h); }
      for (final p in app.continueWatching) {
        byId[p.id] = SavedEntry(id: p.id, title: p.title, type: p.type, poster: p.poster, subtitle: p.subtitle, savedAt: DateTime.now().millisecondsSinceEpoch);
      }
      var moved = 0;
      for (final id in ids) {
        final e = byId[id];
        if (e != null) { app.addToWatchlist(e); moved++; }
      }
      _snack('Moved $moved item(s) to Watch Later.');
      _toggleSelectMode(false);
      return;
    }
    if (value != 'clear') return;
    switch (active) {
      case _LibTab.continueWatching:
        final snapshot = await app.clearProgressUndoable();
        if (mounted) showUndoMessage(context, 'Continue watching cleared.', () => app.restoreProgress(snapshot));
      case _LibTab.watchlist:
        final saved = await app.clearWatchlistUndoable();
        final liked = await app.clearLikedUndoable();
        if (mounted) {
          showUndoMessage(context, 'Library and liked cleared.', () {
            app.restoreWatchlist(saved);
            app.restoreLiked(liked);
          });
        }
      case _LibTab.liked:
        final snapshot = await app.clearLikedUndoable();
        if (mounted) showUndoMessage(context, 'Liked cleared.', () => app.restoreLiked(snapshot));
      case _LibTab.history:
        final snapshot = await app.clearHistoryUndoable();
        if (mounted) showUndoMessage(context, 'Watch history cleared.', () => app.restoreHistory(snapshot));
    }
  }

  Future<void> _showHiddenSheet(AppState app) async {
    await showAppSheet<void>(
      context,
      builder: (sheetCtx) => Builder(builder: (ctx) {
        final a = ctx.watch<AppState>();
        final items = a.hiddenItemIds;
        final channels = a.hiddenChannelIds;
        return AppSheet(
          children: [
            Text('Hidden titles & channels', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: Space.s),
            if (items.isEmpty && channels.isEmpty)
              Text('Nothing is hidden in ${a.profile.label}. Use "Not interested" on a title to hide it.', style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant, fontSize: 12.5))
            else ...[
              if (items.isNotEmpty) ...[
                Row(children: [
                  Expanded(child: Text('Hidden titles (${items.length})', style: const TextStyle(fontWeight: FontWeight.w700))),
                  TextButton(onPressed: () => a.unhideAllItems(), child: const Text('Restore all')),
                ]),
                for (final id in items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: const Icon(Icons.visibility_off_outlined, size: 19),
                    title: Text(id, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                    trailing: TextButton(onPressed: () => a.unhideItem(id), child: const Text('Restore')),
                  ),
              ],
              if (channels.isNotEmpty) ...[
                Row(children: [
                  Expanded(child: Text('Hidden channels (${channels.length})', style: const TextStyle(fontWeight: FontWeight.w700))),
                  TextButton(onPressed: () => a.unhideAllChannels(), child: const Text('Restore all')),
                ]),
                for (final id in channels)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: const Icon(Icons.person_off_outlined, size: 19),
                    title: Text(id, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                    trailing: TextButton(onPressed: () => a.unhideChannel(id), child: const Text('Restore')),
                  ),
              ],
            ],
          ],
        );
      }),
    );
  }

  List<Widget> _moviesTabContent(AppState app, _LibTab tab, List<WatchEntry> continueList, List<WatchEntry> finished, List<SavedEntry> watchlist, List<SavedEntry> liked, List<HistoryEntry> history) {
    switch (tab) {
      case _LibTab.continueWatching:
        var active = _sortProgress(continueList);
        var done = _sortProgress(finished);
        if (_libQuery.isNotEmpty) {
          bool match(WatchEntry e) => '${e.title} ${e.subtitle}'.toLowerCase().contains(_libQuery.toLowerCase());
          active = active.where(match).toList();
          done = done.where(match).toList();
        }
        if (active.isEmpty && done.isEmpty) {
          return [
            EmptyState(
              message: _libQuery.isNotEmpty
                  ? 'Nothing in progress matches "$_libQuery".'
                  : 'Nothing in progress.\nStart watching something and it will appear here.',
              icon: Icons.play_circle_outline,
            ),
          ];
        }
        return [
          if (active.isNotEmpty) ...[
            for (final e in active) _continueCard(app, e),
          ],
          if (done.isNotEmpty) ...[
            const SectionTitle('Finished'),
            for (final e in done) _continueCard(app, e),
          ],
        ];
      case _LibTab.watchlist:
        return _libraryTab(app, watchlist, liked);
      case _LibTab.liked:
        var list = _sortSaved(liked);
        if (_libQuery.isNotEmpty) list = list.where((e) => '${e.title} ${e.subtitle}'.toLowerCase().contains(_libQuery.toLowerCase())).toList();
        if (list.isEmpty) {
          return [
            EmptyState(
              message: _libQuery.isNotEmpty ? 'No liked titles match "$_libQuery".' : 'Nothing liked yet.\nTap the heart on a short or long-press a video.',
              icon: Icons.favorite_border,
            ),
          ];
        }
        return [for (final e in list) _savedCard(app, e, watchlist: false, alsoLiked: true)];
      case _LibTab.history:
        var list = _sortHistory(history);
        if (_libQuery.isNotEmpty) list = list.where((h) => '${h.title} ${h.channelName}'.toLowerCase().contains(_libQuery.toLowerCase())).toList();
        if (list.isEmpty) {
          return [
            EmptyState(
              message: _libQuery.isNotEmpty ? 'No history matches "$_libQuery".' : 'No watch history.\nVideos you open show up here.',
              icon: Icons.history,
            ),
          ];
        }
        return [for (final e in list) _historyRow(app, e, list.where((h) => h.isShort).toList())];
    }
  }

  /// The unified Library section: watch-later items and liked items in one
  /// list, tagged with what they are, filterable by type and searchable.
  List<Widget> _libraryTab(AppState app, List<SavedEntry> watchlist, List<SavedEntry> liked) {
    final likedIds = {for (final e in liked) e.id};
    final rows = <({SavedEntry entry, bool inLib, bool liked})>[];
    final seen = <String>{};
    for (final e in watchlist) {
      if (seen.add(e.id)) rows.add((entry: e, inLib: true, liked: likedIds.contains(e.id)));
    }
    for (final e in liked) {
      if (seen.add(e.id)) rows.add((entry: e, inLib: false, liked: true));
    }
    final query = _libQuery.toLowerCase();
    var list = rows.where((r) {
      final t = r.entry.type;
      switch (_libFilter) {
        case _LibFilter.movies:
          if (t != 'movie' && t != 'adult') return false;
        case _LibFilter.series:
          if (t != 'series') return false;
        case _LibFilter.all:
          break;
      }
      switch (_sort) {
        case _Sort.movies:
          if (t != 'movie' && t != 'adult') return false;
        case _Sort.series:
          if (t != 'series') return false;
        case _Sort.recent:
        case _Sort.az:
          break;
      }
      if (query.isNotEmpty && !'${r.entry.title} ${r.entry.subtitle}'.toLowerCase().contains(query)) return false;
      return true;
    }).toList();
    if (_sort == _Sort.az) {
      list.sort((a, b) => a.entry.title.toLowerCase().compareTo(b.entry.title.toLowerCase()));
    } else {
      list.sort((a, b) => b.entry.savedAt.compareTo(a.entry.savedAt));
    }
    if (list.isEmpty) {
      final filtered = _libFilter != _LibFilter.all || _sort == _Sort.movies || _sort == _Sort.series || query.isNotEmpty;
      return [
        EmptyState(
          message: filtered
              ? 'No saved titles match the current filter.'
              : 'Your Library is empty.\nTap Add to Library on any movie or series to keep it here.',
          icon: Icons.bookmark_border,
        ),
      ];
    }
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
          ChoiceChip(label: Text('All ${rows.length}'), selected: _libFilter == _LibFilter.all, onSelected: (_) => setState(() => _libFilter = _LibFilter.all)),
          ChoiceChip(label: const Text('Movies'), selected: _libFilter == _LibFilter.movies, onSelected: (_) => setState(() => _libFilter = _LibFilter.movies)),
          ChoiceChip(label: const Text('Series'), selected: _libFilter == _LibFilter.series, onSelected: (_) => setState(() => _libFilter = _LibFilter.series)),
        ]),
      ),
      for (final r in list) _savedCard(app, r.entry, watchlist: r.inLib, alsoLiked: r.liked),
    ];
  }

  // ------------------------------------------------------------ YouTube / Adult

  Widget _shelfLibrary(AppState app, ProfileSpec spec) {
    final isPrivate = spec.libraryLayout == LibraryLayout.private;
    final history = app.history.where((h) => profileForHistory(h) == app.profile).toList();
    final videos = history.where((h) => !h.isShort).toList();
    final shorts = history.where((h) => h.isShort).toList();
    final playlists = app.collectionNames;

    return RefreshIndicator(
      onRefresh: () async {
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (mounted) setState(() {});
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          _header(
            spec,
            stats: [
              (value: '${history.length}', label: 'watched'),
              (value: '${app.watchlist.length}', label: 'watch later'),
              (value: '${app.likedEntries.length}', label: 'liked'),
            ],
            actions: [
              if (isPrivate) ...[
                IconButton(
                  tooltip: _blurAdult ? 'Show thumbnails' : 'Blur thumbnails',
                  icon: Icon(_blurAdult ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20),
                  onPressed: () => setState(() => _blurAdult = !_blurAdult),
                ),
                IconButton(
                  tooltip: 'Clear all',
                  icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                  onPressed: () => _confirmClearAll(app),
                ),
              ],
            ],
          ),
          if (isPrivate)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.history, size: 26),
                title: const Text('History', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${videos.length} videos  •  ${shorts.length} shorts', style: const TextStyle(color: AppColors.muted, fontSize: 11.5)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openFullHistory(app, blur: _blurAdult),
              ),
            )
          else ...[
            _Shelf(
              title: 'History',
              action: 'View all',
              onAction: () => _openFullHistory(app, blur: false),
              height: 214,
              emptyMessage: 'Videos you watch will show up here',
              children: [for (final h in videos.take(20)) _historyVideoCard(app, h, videos)],
            ),
            _Shelf(
              title: 'Shorts history',
              action: 'View all',
              onAction: () => _openShortsHistory(app, blur: false),
              height: 236,
              emptyMessage: 'Shorts you watch will show up here',
              children: [for (final h in shorts.take(20)) _historyShortCard(app, h, shorts, blur: false)],
            ),
          ],
          _Shelf(
            title: 'Playlists',
            height: 172,
            emptyMessage: 'Watch later and liked videos live here',
            children: [
              _playlistTile(Icons.watch_later_outlined, 'Watch later', app.watchlist.length, () => _openSavedList('Watch later', (a) => a.watchlist, onRemove: app.removeFromWatchlist)),
              _playlistTile(Icons.favorite_border, 'Liked videos', app.likedEntries.length, () => _openSavedList('Liked videos', (a) => a.likedEntries, onRemove: (id) => app.toggleLiked(id, type: 'youtube'))),
              for (final name in playlists)
                _playlistTile(Icons.playlist_play, name, app.collectionEntries(name).length,
                    () => Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen(name: name, itemLabel: spec.shortsContext == null ? 'videos' : 'videos')))),
              _newPlaylistTile(app),
            ],
          ),
        ],
      ),
    );
  }

  void _openFullHistory(AppState app, {required bool blur}) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _FullHistoryScreen(blurAdult: blur)),
    );
  }

  void _openShortsHistory(AppState app, {required bool blur}) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _ShortsHistoryScreen(blurAdult: blur)),
    );
  }

  void _openSavedList(String title, List<SavedEntry> Function(AppState app) entries, {required Future<void> Function(String id) onRemove}) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _SavedListScreen(title: title, entries: entries, onRemove: onRemove)),
    );
  }

  Future<void> _confirmClearAll(AppState app) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear everything?'),
        content: Text('This removes all ${app.profile.label} history, progress, likes, watchlist and playlists. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear all')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await app.clearEverything(app.profile);
    _snack('${app.profile.label} library cleared.');
  }

  // ------------------------------------------------------------ cards

  Widget _thumb(String url, {required bool blur, required IconData fallback, double width = 132, double height = 76, double radius = 10}) {
    Widget image = SizedBox(width: width, height: height, child: NetImage(url, fallback: fallback));
    if (blur && url.isNotEmpty) {
      image = Stack(fit: StackFit.expand, children: [
        ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: image),
        const Center(child: Icon(Icons.lock_outline, size: 20, color: Colors.white70)),
      ]);
    }
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: image);
  }

  Widget _continueCard(AppState app, WatchEntry e) {
    final blur = _blurOn;
    final saved = SavedEntry(
      id: e.id,
      title: e.title,
      poster: e.poster,
      type: e.type,
      subtitle: e.subtitle,
      channelName: e.channelName,
      channelId: e.channelId,
      savedAt: e.updatedAt,
      source: e.source,
      streamUrl: e.streamUrl,
    );
    return Dismissible(
      key: ValueKey('continue-${e.id}'),
      background: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(color: AppColors.green.withValues(alpha: .85), borderRadius: BorderRadius.circular(16)),
        child: const Row(children: [Icon(Icons.bookmark_add_outlined), SizedBox(width: 8), Text('Add to Library', style: TextStyle(fontWeight: FontWeight.w700))]),
      ),
      secondaryBackground: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(color: AppColors.accent.withValues(alpha: .9), borderRadius: BorderRadius.circular(16)),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [Text('Remove', style: TextStyle(fontWeight: FontWeight.w700)), SizedBox(width: 8), Icon(Icons.delete_outline)]),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          await app.addToWatchlist(saved);
          _snack('Added to Library.');
          return false;
        }
        await app.removeProgress(e.id);
        return true;
      },
      child: PressableScale(
        onTap: () => _resume(e),
        onLongPress: () => showMediaActions(context, e.toMedia(), source: 'library'),
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            _thumb(e.poster, blur: blur, fallback: e.type == 'adult' ? Icons.local_fire_department : Icons.movie_outlined),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.2)),
                const SizedBox(height: 3),
                Text(
                  [e.typeLabel, if (e.seasonLabel.isNotEmpty) e.seasonLabel, if (e.episodeTitle.isNotEmpty) e.episodeTitle].where((x) => x.isNotEmpty).join('  •  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.5, color: AppColors.muted),
                ),
                const SizedBox(height: 7),
                ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: e.fraction, minHeight: 3, backgroundColor: AppColors.surface2, color: AppColors.accent)),
                const SizedBox(height: 4),
                Row(children: [
                  Text(e.remainingLabel, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
                  const Spacer(),
                  if (e.hasNextEpisode)
                    InkWell(
                      onTap: () => _nextEpisode(e),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Text('Next episode', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.accent)),
                        const Icon(Icons.skip_next_rounded, size: 15, color: AppColors.accent),
                      ]),
                    ),
                ]),
              ]),
            ),
            IconButton(
              tooltip: 'More',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.more_vert, size: 18, color: AppColors.muted),
              onPressed: () => _continueMenu(app, e),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _continueMenu(AppState app, WatchEntry e) async {
    await showAppSheet<void>(
      context,
      builder: (sheetCtx) => Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.delete_outline),
          title: const Text('Remove from Continue watching'),
          onTap: () async {
            Navigator.pop(sheetCtx);
            await app.removeProgress(e.id, type: e.type);
            if (mounted) showUndoMessage(context, 'Removed from Continue watching.', () => app.restoreProgress([e]));
          },
        ),
        ListTile(
          leading: const Icon(Icons.check_circle_outline),
          title: const Text('Mark as finished'),
          onTap: () async {
            Navigator.pop(sheetCtx);
            await app.markWatched(e.toMedia());
            if (mounted) showUndoMessage(context, 'Marked as finished.', () => app.restoreProgress([e]));
          },
        ),
        ListTile(
          leading: Icon(app.inWatchlist(e.id, type: e.type) ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined),
          title: Text(app.inWatchlist(e.id, type: e.type) ? 'Remove from Library' : 'Add to Library'),
          onTap: () {
            Navigator.pop(sheetCtx);
            toggleLibraryEntry(context, SavedEntry(id: e.id, title: e.title, poster: e.poster, type: e.type, subtitle: e.subtitle, channelName: e.channelName, channelId: e.channelId, savedAt: e.updatedAt, source: e.source, streamUrl: e.streamUrl));
          },
        ),
      ]),
    );
  }

  Widget _savedCard(AppState app, SavedEntry e, {required bool watchlist, bool alsoLiked = false}) {
    final blur = _blurOn;
    final inLib = app.inWatchlist(e.id, type: e.type);
    final liked = app.isLiked(e.id, type: e.type);
    final entry = SavedEntry.fromMedia(e.toMedia());
    Future<void> remove() async {
      if (inLib) {
        await app.removeFromWatchlist(e.id, type: e.type);
        if (mounted) showUndoMessage(context, 'Removed from Library.', () => app.addToWatchlist(entry));
      }
      if (liked && (!inLib || alsoLiked && !watchlist)) {
        // Only reached for liked-only rows; a row that is both stays in
        // Library when the swipe is meant to remove the saved entry.
      }
    }
    Future<void> removeLiked() async {
      await app.setLiked(e.id, false, type: e.type);
      if (mounted) showUndoMessage(context, 'Removed from Liked.', () => app.setLiked(e.id, true, entry: entry, type: e.type));
    }
    return Dismissible(
      key: ValueKey('saved-${watchlist ? 'w' : 'l'}-${e.id}'),
      background: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(color: AppColors.accent.withValues(alpha: .9), borderRadius: BorderRadius.circular(16)),
        child: const Icon(Icons.delete_outline),
      ),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        await (watchlist ? remove() : removeLiked());
        return false;
      },
      child: PressableScale(
        onTap: () {
          if (e.toMedia().isMovieLike) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(item: e.toMedia())));
          } else {
            _playMedia(e.toMedia());
          }
        },
        onLongPress: () => showMediaActions(context, e.toMedia(), source: 'library'),
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            _thumb(e.poster, blur: blur, fallback: watchlist ? Icons.bookmark_outline : Icons.favorite_border),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.2)),
                const SizedBox(height: 3),
                Text([e.subtitle, e.typeLabel].where((x) => x.isNotEmpty).join('  •  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
                if (inLib || liked) ...[
                  const SizedBox(height: 5),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    if (inLib)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: AppColors.accent.withValues(alpha: .16), borderRadius: BorderRadius.circular(99)),
                        child: const Text('In Library', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: AppColors.accent)),
                      ),
                    if (liked)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(99)),
                        child: const Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.favorite, size: 10, color: AppColors.accent),
                          SizedBox(width: 3),
                          Text('Liked', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700)),
                        ]),
                      ),
                  ]),
                ],
              ]),
            ),
            IconButton(
              tooltip: 'More',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.more_vert, size: 18, color: AppColors.muted),
              onPressed: () => _savedMenu(app, e, inLib, liked),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _savedMenu(AppState app, SavedEntry e, bool inLib, bool liked) async {
    await showAppSheet<void>(
      context,
      builder: (sheetCtx) => Column(mainAxisSize: MainAxisSize.min, children: [
        if (inLib)
          ListTile(
            leading: const Icon(Icons.bookmark_remove_outlined),
            title: const Text('Remove from Library'),
            onTap: () async {
              Navigator.pop(sheetCtx);
              await app.removeFromWatchlist(e.id, type: e.type);
              if (mounted) showUndoMessage(context, 'Removed from Library.', () => app.addToWatchlist(e));
            },
          ),
        if (liked)
          ListTile(
            leading: const Icon(Icons.favorite_border),
            title: const Text('Unlike'),
            onTap: () async {
              Navigator.pop(sheetCtx);
              await app.setLiked(e.id, false, type: e.type);
              if (mounted) showUndoMessage(context, 'Removed from Liked.', () => app.setLiked(e.id, true, entry: e, type: e.type));
            },
          ),
        if (!inLib)
          ListTile(
            leading: const Icon(Icons.bookmark_add_outlined),
            title: const Text('Add to Library'),
            onTap: () {
              Navigator.pop(sheetCtx);
              toggleLibraryEntry(context, e);
            },
          ),
        if (!liked)
          ListTile(
            leading: const Icon(Icons.favorite_border),
            title: const Text('Like'),
            onTap: () async {
              Navigator.pop(sheetCtx);
              await toggleLikedEntry(context, e);
            },
          ),
        ListTile(
          leading: const Icon(Icons.playlist_add),
          title: const Text('Add to collection…'),
          onTap: () {
            Navigator.pop(sheetCtx);
            showAddToCollectionSheet(context, e);
          },
        ),
      ]),
    );
  }

  Widget _historyRow(AppState app, HistoryEntry h, List<HistoryEntry> all) {
    final blur = _blurOn;
    return Dismissible(
      key: ValueKey('history-${h.id}'),
      background: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(color: AppColors.accent.withValues(alpha: .9), borderRadius: BorderRadius.circular(16)),
        child: const Icon(Icons.delete_outline),
      ),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        await app.removeHistory(h.id);
        if (mounted) showUndoMessage(context, 'Removed from history.', () => app.restoreHistory([h]));
        return false;
      },
      child: PressableScale(
        onTap: () => _openHistory(h, all),
        onLongPress: () => showMediaActions(context, h.toMedia(), source: 'history'),
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            _thumb(h.poster, blur: blur, fallback: Icons.history),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(h.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.2)),
                const SizedBox(height: 3),
                Text('${h.type}  •  ${_ago(h.watchedAt)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
              ]),
            ),
            IconButton(icon: const Icon(Icons.more_vert, size: 18, color: AppColors.muted), onPressed: () => _historyMenu(h)),
          ]),
        ),
      ),
    );
  }

  Widget _historyVideoCard(AppState app, HistoryEntry h, List<HistoryEntry> all) {
    final blur = _blurOn;
    final progress = app.progressFor(h.id);
    return SizedBox(
      width: 210,
      child: PressableScale(
        onTap: () => _openHistory(h, all),
        onLongPress: () => showMediaActions(context, h.toMedia(), source: 'history'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(children: [
            _thumb(h.poster, blur: blur, fallback: Icons.smart_display, width: 210, height: 118, radius: 12),
            if (h.duration.isNotEmpty)
              Positioned(right: 6, bottom: 6, child: _pill(h.duration)),
            if (progress != null)
              Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(value: progress.fraction, minHeight: 3, backgroundColor: Colors.black45, color: AppColors.accent)),
            Positioned(top: 0, right: 0, child: IconButton(icon: const Icon(Icons.more_vert, size: 18), onPressed: () => _historyMenu(h))),
          ]),
          const SizedBox(height: 6),
          Text(h.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.2)),
          const SizedBox(height: 2),
          Text(h.channelName.isNotEmpty ? h.channelName : h.type, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
        ]),
      ),
    );
  }

  Widget _historyShortCard(AppState app, HistoryEntry h, List<HistoryEntry> all, {required bool blur}) {
    final progress = app.progressFor(h.id);
    return SizedBox(
      width: 118,
      child: PressableScale(
        onTap: () => _openShortAt(h, all),
        onLongPress: () => showMediaActions(context, h.toMedia(), source: 'history'),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(fit: StackFit.expand, children: [
            _thumb(h.poster, blur: blur && _blurOn, fallback: Icons.play_circle_outline, width: 118, height: 208, radius: 0),
            const DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87], stops: [.45, 1])),
            ),
            Positioned(left: 7, right: 7, bottom: 8, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(h.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, height: 1.2)),
              if (h.views.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(formatViews(h.views), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 8.5, color: Colors.white70)),
              ],
            ])),
            if (progress != null) Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(value: progress.fraction, minHeight: 2.5, backgroundColor: Colors.white12, color: AppColors.accent)),
            Positioned(top: 2, right: 2, child: IconButton(iconSize: 16, visualDensity: VisualDensity.compact, icon: const Icon(Icons.more_vert), onPressed: () => _historyMenu(h))),
          ]),
        ),
      ),
    );
  }

  Widget _pill(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .8), borderRadius: BorderRadius.circular(4)),
        child: Text(text, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700)),
      );

  Widget _playlistTile(IconData icon, String title, int count, VoidCallback onTap) {
    return SizedBox(
      width: 152,
      child: GestureDetector(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            height: 84,
            decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 30, color: AppColors.muted),
          ),
          const SizedBox(height: 5),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          Text('$count videos', style: const TextStyle(fontSize: 10, color: AppColors.muted)),
        ]),
      ),
    );
  }

  Widget _newPlaylistTile(AppState app) {
    return SizedBox(
      width: 152,
      child: GestureDetector(
        onTap: () => _addToPlaylist('New playlist'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            height: 84,
            decoration: BoxDecoration(border: Border.all(color: AppColors.surface2), borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.add, size: 30, color: AppColors.muted),
          ),
          const SizedBox(height: 5),
          const Text('New playlist', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------ sorting

  List<WatchEntry> _sortProgress(List<WatchEntry> input) {
    final list = [...input];
    switch (_sort) {
      case _Sort.recent:
        list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        break;
      case _Sort.az:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
      case _Sort.movies:
        return list.where((e) => e.type == 'movie').toList();
      case _Sort.series:
        return list.where((e) => e.type == 'series').toList();
    }
    return list;
  }

  List<SavedEntry> _sortSaved(List<SavedEntry> input) {
    final list = [...input];
    switch (_sort) {
      case _Sort.recent:
        list.sort((a, b) => b.savedAt.compareTo(a.savedAt));
        break;
      case _Sort.az:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
      case _Sort.movies:
        return list.where((e) => e.type == 'movie').toList();
      case _Sort.series:
        return list.where((e) => e.type == 'series').toList();
    }
    return list;
  }

  List<HistoryEntry> _sortHistory(List<HistoryEntry> input) {
    final list = [...input];
    switch (_sort) {
      case _Sort.recent:
        list.sort((a, b) => b.watchedAt.compareTo(a.watchedAt));
        break;
      case _Sort.az:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
      case _Sort.movies:
        return list.where((e) => e.type == 'movie').toList();
      case _Sort.series:
        return list.where((e) => e.type == 'series').toList();
    }
    return list;
  }

  /// The spec's section ids, mapped onto the tab the content switch handles.
  /// Ids outside this screen's vocabulary are ignored.
  _LibTab? _tabOf(String id) => switch (id) {
        'continue' => _LibTab.continueWatching,
        'watchlist' => _LibTab.watchlist,
        'liked' => _LibTab.liked,
        'history' => _LibTab.history,
        _ => null,
      };

  String _sortLabel(_Sort s) => switch (s) {
        _Sort.recent => 'Recent',
        _Sort.az => 'A-Z',
        _Sort.movies => 'Movies',
        _Sort.series => 'Series',
      };

  String _libFilterLabel(_LibFilter f) => switch (f) {
        _LibFilter.all => 'All types',
        _LibFilter.movies => 'Movies',
        _LibFilter.series => 'Series',
      };

  String _ago(int millis) {
    if (millis <= 0) return '';
    final diff = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(millis));
    if (diff.inDays > 0) return '${diff.inDays}d ago';
    if (diff.inHours > 0) return '${diff.inHours}h ago';
    if (diff.inMinutes > 0) return '${diff.inMinutes}m ago';
    return 'just now';
  }
}

// ---------------------------------------------------------------- shelves

class _Shelf extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final double height;
  final String emptyMessage;
  final List<Widget> children;
  const _Shelf({
    required this.title,
    required this.height,
    required this.children,
    required this.emptyMessage,
    this.action,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 6),
        child: Row(children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
          if (action != null)
            TextButton(
              onPressed: onAction,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(action!, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                const Icon(Icons.chevron_right, size: 17, color: AppColors.muted),
              ]),
            ),
        ]),
      ),
      if (children.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Text(emptyMessage, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
        )
      else
        SizedBox(
          height: height,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: children.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) => children[i],
          ),
        ),
    ]);
  }
}

// ---------------------------------------------------------------- full history

class _FullHistoryScreen extends StatefulWidget {
  final bool blurAdult;
  const _FullHistoryScreen({required this.blurAdult});

  @override
  State<_FullHistoryScreen> createState() => _FullHistoryScreenState();
}

class _FullHistoryScreenState extends State<_FullHistoryScreen> {
  _HistoryFilter _filter = _HistoryFilter.all;
  final _search = TextEditingController();
  bool _searching = false;
  String _query = '';
  bool _blur = true;

  /// Artwork is only ever blurred where the spec marks the library private.
  bool get _blurOn => ProfileScope.specOf(context).libraryLayout == LibraryLayout.private && _blur;

  @override
  void initState() {
    super.initState();
    _blur = widget.blurAdult;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _menuAction(String value) async {
    final app = context.read<AppState>();
    if (value == 'clear') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Clear all history?'),
          content: const Text('This removes history and watch progress for this profile.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear')),
          ],
        ),
      );
      if (ok == true) await app.clearHistory();
    } else if (value == 'pause') {
      await app.setHistoryPaused(!app.historyPaused);
    } else if (value == 'manage') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Manage history'),
          content: Text(app.historyPaused ? 'History is paused. New videos will not be recorded.' : 'History is recording.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Close')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(app.historyPaused ? 'Resume history' : 'Pause history')),
          ],
        ),
      );
      if (ok == true) await app.setHistoryPaused(!app.historyPaused);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final spec = ProfileScope.of(context);
    final items = app.history.where((h) {
      if (profileForHistory(h) != app.profile) return false;
      if (_filter == _HistoryFilter.videos && h.isShort) return false;
      if (_filter == _HistoryFilter.shorts && !h.isShort) return false;
      if (_query.isNotEmpty && !'${h.title} ${h.channelName}'.toLowerCase().contains(_query.toLowerCase())) return false;
      return true;
    }).toList()
      ..sort((a, b) => b.watchedAt.compareTo(a.watchedAt));

    final groups = <String, List<HistoryEntry>>{};
    for (final h in items) {
      groups.putIfAbsent(_dateLabel(h.watchedAt), () => []).add(h);
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.pop(context)),
        title: _searching
            ? TextField(
                controller: _search,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Search history', border: InputBorder.none, filled: false),
                onChanged: (v) => setState(() => _query = v),
              )
            : const Text('History'),
        actions: [
          IconButton(
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) {
                _query = '';
                _search.clear();
              }
            }),
          ),
          if (spec.libraryLayout == LibraryLayout.private)
            IconButton(
              icon: Icon(_blur ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              onPressed: () => setState(() => _blur = !_blur),
            ),
          PopupMenuButton<String>(
            onSelected: _menuAction,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'clear', child: Text('Clear all history')),
              PopupMenuItem(value: 'pause', child: Text('Pause / resume history')),
              PopupMenuItem(value: 'manage', child: Text('Manage history')),
            ],
          ),
        ],
      ),
      body: Column(children: [
        SizedBox(
          height: 42,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
            for (final f in _HistoryFilter.values) ...[
              ChoiceChip(
                label: Text(switch (f) { _HistoryFilter.all => 'All', _HistoryFilter.videos => 'Videos', _HistoryFilter.shorts => 'Shorts' }),
                selected: _filter == f,
                onSelected: (_) => setState(() => _filter = f),
              ),
              const SizedBox(width: 8),
            ],
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              await Future<void>.delayed(const Duration(milliseconds: 350));
              if (mounted) setState(() {});
            },
            child: items.isEmpty
                ? ListView(children: const [SizedBox(height: 80), EmptyState(message: 'No history here yet.\nVideos you watch will show up here.', icon: Icons.history)])
                : CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      for (final group in groups.entries) ...[
                        SliverPersistentHeader(pinned: true, delegate: _DateHeaderDelegate(group.key)),
                        SliverList(delegate: SliverChildListDelegate(_groupWidgets(app, group.value))),
                      ],
                      const SliverToBoxAdapter(child: SizedBox(height: 30)),
                    ],
                  ),
          ),
        ),
      ]),
    );
  }

  List<Widget> _groupWidgets(AppState app, List<HistoryEntry> group) {
    final videos = group.where((e) => !e.isShort).toList();
    final shorts = group.where((e) => e.isShort).toList();
    return [
      for (final h in videos)
        Dismissible(
          key: ValueKey('fh-${h.id}'),
          direction: DismissDirection.endToStart,
          background: Container(
            color: AppColors.accent.withValues(alpha: .9),
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            child: const Icon(Icons.delete_outline),
          ),
          confirmDismiss: (_) async {
            await app.removeHistory(h.id);
            if (mounted) showUndoMessage(context, 'Removed from history.', () => app.restoreHistory([h]));
            return false;
          },
          child: _HistoryVideoRow(entry: h, blur: _blurOn, onTap: () => _open(app, h), onMenu: () => _itemMenu(app, h), onLongPress: () => showMediaActions(context, h.toMedia(), source: 'history')),
        ),
      if (shorts.isNotEmpty)
        SizedBox(
          height: 218,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            scrollDirection: Axis.horizontal,
            itemCount: shorts.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => SizedBox(width: 108, child: _HistoryShortTile(entry: shorts[i], blur: _blurOn, onTap: () => _open(app, shorts[i]), onMenu: () => _itemMenu(app, shorts[i]), onLongPress: () => showMediaActions(context, shorts[i].toMedia(), source: 'history'))),
          ),
        ),
    ];
  }

  void _open(AppState app, HistoryEntry h) {
    if (h.isShort) {
      final all = app.history.where((e) => e.isShort).toList();
      final shorts = all.map((e) => ShortItem(id: e.id, title: e.title, thumbnail: e.poster, streamUrl: e.streamUrl, channelName: e.channelName, channelAvatar: e.channelAvatar, channelId: e.channelId, views: e.views, source: e.type == 'adult' ? 'adult' : 'youtube')).toList();
      final index = shorts.indexWhere((s) => s.id == h.id);
      Navigator.push(context, MaterialPageRoute(builder: (_) => ShortsScreen(contextType: ProfileScope.specOf(context).shortsContext ?? 'youtube', seedItems: shorts, initialIndex: index < 0 ? 0 : index)));
    } else {
      final media = h.toMedia();
      if (media.isMovieLike || media.source.startsWith('ext:') || media.type == 'youtube') {
        Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(item: media)));
      } else {
        // Open the player immediately; it resolves the stream while showing
        // its loading frame and offers Retry if nothing plays.
        final session = context.read<PlayerSession>();
        unawaited(session.start(media, recordHistory: false, loader: () => resolveStreams(media)));
        Navigator.push(context, MaterialPageRoute(builder: (_) => const PlayerScreen()));
      }
    }
  }

  Future<void> _itemMenu(AppState app, HistoryEntry h) async {
    await showAppSheet<void>(
      context,
      builder: (sheetCtx) => Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Remove from history'), onTap: () { Navigator.pop(sheetCtx); app.removeHistory(h.id); }),
        ListTile(leading: const Icon(Icons.bookmark_add_outlined), title: const Text('Add to Library'), onTap: () { Navigator.pop(sheetCtx); app.addToWatchlist(SavedEntry.fromHistory(h)); }),
        ListTile(leading: const Icon(Icons.playlist_add), title: const Text('Add to playlist'), onTap: () { Navigator.pop(sheetCtx); _newPlaylist(); }),
        ListTile(leading: const Icon(Icons.share_outlined), title: const Text('Share'), onTap: () { Navigator.pop(sheetCtx); _share(h); }),
      ]),
    );
  }

  Future<void> _newPlaylist() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New playlist'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Create')),
        ],
      ),
    );
    controller.dispose();
    if ((name ?? '').trim().isNotEmpty && mounted) await context.read<AppState>().createCollection(name!.trim());
  }

  void _share(HistoryEntry h) {
    String link = '';
    if (h.type == 'youtube' || h.type == 'short') link = 'https://youtube.com/watch?v=${h.id}';
    if (h.type == 'adult' && h.id.startsWith('http')) link = h.id;
    if (h.id.startsWith('tt')) link = 'https://www.imdb.com/title/${h.id}';
    if (link.isEmpty) return;
    Clipboard.setData(ClipboardData(text: link));
    showAppMessage(context, 'Link copied to clipboard.');
  }

  String _dateLabel(int millis) {
    if (millis <= 0) return 'Unknown date';
    final d = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(d.year, d.month, d.day);
    if (that == today) return 'Today';
    if (that == today.subtract(const Duration(days: 1))) return 'Yesterday';
    return '${d.day.toString().padLeft(2, '0')} ${_month(d.month)} ${d.year}';
  }

  String _month(int m) => const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][m - 1];
}

class _DateHeader extends StatelessWidget {
  final String label;
  const _DateHeader({required this.label});
  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.bg,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.muted)),
    );
  }
}

class _DateHeaderDelegate extends SliverPersistentHeaderDelegate {
  final String label;
  _DateHeaderDelegate(this.label);
  @override
  double get minExtent => 40;
  @override
  double get maxExtent => 40;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      color: AppColors.bg,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      alignment: Alignment.centerLeft,
      child: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.muted)),
    );
  }

  @override
  bool shouldRebuild(covariant _DateHeaderDelegate oldDelegate) => oldDelegate.label != label;
}

class _HistoryVideoRow extends StatelessWidget {
  final HistoryEntry entry;
  final bool blur;
  final VoidCallback onTap;
  final VoidCallback onMenu;
  final VoidCallback? onLongPress;
  const _HistoryVideoRow({required this.entry, required this.blur, required this.onTap, required this.onMenu, this.onLongPress});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final progress = app.progressFor(entry.id);
    Widget thumb = SizedBox(width: 136, height: 76, child: NetImage(entry.poster, fallback: Icons.smart_display));
    if (blur && entry.poster.isNotEmpty) {
      thumb = Stack(fit: StackFit.expand, children: [
        ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12), child: thumb),
        const Center(child: Icon(Icons.lock_outline, color: Colors.white70)),
      ]);
    }
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(children: [
              thumb,
              if (entry.duration.isNotEmpty) Positioned(right: 4, bottom: 4, child: Container(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(3)), child: Text(entry.duration, style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.w700)))),
              if (progress != null) Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(value: progress.fraction, minHeight: 2.5, backgroundColor: Colors.black45, color: AppColors.accent)),
            ]),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.25)),
              const SizedBox(height: 3),
              Text(entry.channelName.isNotEmpty ? entry.channelName : entry.type, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
            ]),
          ),
          IconButton(icon: const Icon(Icons.more_vert, size: 18), onPressed: onMenu),
        ]),
      ),
    );
  }
}

class _HistoryShortTile extends StatelessWidget {
  final HistoryEntry entry;
  final bool blur;
  final VoidCallback onTap;
  final VoidCallback onMenu;
  final VoidCallback? onLongPress;
  const _HistoryShortTile({required this.entry, required this.blur, required this.onTap, required this.onMenu, this.onLongPress});
  @override
  Widget build(BuildContext context) {
    Widget image = SizedBox(width: 108, height: 192, child: NetImage(entry.poster, fallback: Icons.play_circle_outline));
    if (blur && entry.poster.isNotEmpty) {
      image = Stack(fit: StackFit.expand, children: [
        ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12), child: image),
        const Center(child: Icon(Icons.lock_outline, color: Colors.white70)),
      ]);
    }
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(fit: StackFit.expand, children: [
          image,
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87], stops: [.5, 1]))),
          Positioned(left: 6, right: 22, bottom: 6, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, height: 1.2)),
            if (entry.views.isNotEmpty) Text(formatViews(entry.views), style: const TextStyle(fontSize: 8, color: Colors.white70)),
          ])),
          Positioned(right: 0, bottom: 0, child: IconButton(iconSize: 15, visualDensity: VisualDensity.compact, icon: const Icon(Icons.more_vert), onPressed: onMenu)),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- shorts history

class _ShortsHistoryScreen extends StatelessWidget {
  final bool blurAdult;
  const _ShortsHistoryScreen({required this.blurAdult});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final spec = ProfileScope.of(context);
    final blurred = spec.libraryLayout == LibraryLayout.private && blurAdult;
    final shorts = app.history.where((h) => h.isShort && profileForHistory(h) == app.profile).toList()..sort((a, b) => b.watchedAt.compareTo(a.watchedAt));
    final groups = <String, List<HistoryEntry>>{};
    for (final h in shorts) {
      final d = DateTime.fromMillisecondsSinceEpoch(h.watchedAt);
      final key = '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
      groups.putIfAbsent(key, () => []).add(h);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Shorts history')),
      body: shorts.isEmpty
          ? const EmptyState(message: 'Shorts you watch will show up here', icon: Icons.play_circle_outline)
          : ListView(
              padding: const EdgeInsets.only(bottom: 30),
              children: [
                for (final group in groups.entries) ...[
                  _DateHeader(label: group.key),
                  GridView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 9 / 14, mainAxisSpacing: 8, crossAxisSpacing: 8),
                    itemCount: group.value.length,
                    itemBuilder: (_, i) {
                      final h = group.value[i];
                      Widget image = NetImage(h.poster, fallback: Icons.play_circle_outline);
                      if (blurred && h.poster.isNotEmpty) {
                        image = Stack(fit: StackFit.expand, children: [
                          ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: image),
                          const Center(child: Icon(Icons.lock_outline, color: Colors.white70)),
                        ]);
                      }
                      return GestureDetector(
                        onTap: () {
                          final shortsItems = shorts.map((e) => ShortItem(id: e.id, title: e.title, thumbnail: e.poster, streamUrl: e.streamUrl, channelName: e.channelName, channelAvatar: e.channelAvatar, channelId: e.channelId, views: e.views, source: e.type == 'adult' ? 'adult' : 'youtube')).toList();
                          final index = shortsItems.indexWhere((s) => s.id == h.id);
                          Navigator.push(context, MaterialPageRoute(builder: (_) => ShortsScreen(contextType: spec.shortsContext ?? 'youtube', seedItems: shortsItems, initialIndex: index < 0 ? 0 : index)));
                        },
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Stack(fit: StackFit.expand, children: [
                            image,
                            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87], stops: [.55, 1]))),
                            Positioned(left: 6, right: 6, bottom: 6, child: Text(h.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600))),
                            Positioned(top: 2, right: 2, child: GestureDetector(
                              onTap: () => app.removeHistory(h.id),
                              child: Container(
                                margin: const EdgeInsets.all(4),
                                decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                padding: const EdgeInsets.all(3),
                                child: const Icon(Icons.close, size: 14),
                              ),
                            )),
                          ]),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------- saved list

class _SavedListScreen extends StatelessWidget {
  final String title;
  final List<SavedEntry> Function(AppState app) entries;
  final Future<void> Function(String id) onRemove;
  const _SavedListScreen({required this.title, required this.entries, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    // Watches AppState so removing a row updates this list immediately instead
    // of leaving a stale snapshot on screen.
    final app = context.watch<AppState>();
    final list = entries(app);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: list.isEmpty
          ? const EmptyState(message: 'Nothing saved here yet', icon: Icons.playlist_play)
          : ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final e = list[i];
                return ListTile(
                  key: ValueKey('saved-list-${e.id}'),
                  leading: ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(width: 86, height: 48, child: NetImage(e.poster, fallback: Icons.play_circle_outline))),
                  title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(e.typeLabel, style: const TextStyle(color: AppColors.muted, fontSize: 11)),
                  trailing: IconButton(
                    tooltip: 'Remove',
                    icon: const Icon(Icons.delete_outline, size: 19),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      await onRemove(e.id);
                      messenger
                        ..hideCurrentSnackBar()
                        ..showSnackBar(SnackBar(content: Text('Removed "${e.title}".'), duration: const Duration(seconds: 2)));
                    },
                  ),
                  onTap: () => _playSavedEntry(context, e),
                );
              },
            ),
    );
  }
}

void _playSavedEntry(BuildContext context, SavedEntry e) {
  final m = e.toMedia();
  if (m.isMovieLike || m.source.startsWith('ext:')) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(item: m)));
    return;
  }
  if (m.type == 'youtube') {
    Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPage(item: m)));
    return;
  }
  final session = context.read<PlayerSession>();
  unawaited(session.start(m, loader: () => resolveStreams(m)));
  Navigator.push(context, MaterialPageRoute(builder: (_) => const PlayerScreen()));
}



// ---------------------------------------------------------------- extensions

extension _HistoryEntryX on HistoryEntry {
  MediaItem toMedia() => MediaItem(
        id: type == 'series' && id.contains(':') ? id.split(':').first : id,
        title: title,
        poster: poster,
        backdrop: poster,
        type: type,
        subtitle: subtitle,
        channelName: channelName,
        channelId: channelId,
        channelAvatar: channelAvatar,
        streamUrl: streamUrl,
        duration: duration,
        views: views,
        source: source,
      );
}

extension _SavedEntryX on SavedEntry {
  String get typeLabel => switch (type) {
        'movie' => 'Movie',
        'series' => 'Series',
        'youtube' => 'YouTube',
        'short' => 'Short',
        'adult' => 'Adult',
        'channel' => 'Channel',
        _ => type,
      };
}

extension _WatchEntryX on WatchEntry {
  String get typeLabel => switch (type) {
        'movie' => 'Movie',
        'series' => 'Series',
        'youtube' => 'YouTube',
        'short' => 'Short',
        'adult' => 'Adult',
        _ => type,
      };
}
