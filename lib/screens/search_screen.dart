import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../models.dart';
import '../player_session.dart';
import '../profiles/profile_scope.dart';
import '../services/castle.dart';
import '../services/fikfap.dart';
import '../services/pornhat.dart';
import '../services/provider_registry.dart';
import '../services/redgifs.dart';
import '../services/youtube.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/media_actions.dart';
import 'channel_screen.dart';
import 'detail_screen.dart';
import 'player_screen.dart';
import 'shorts_screen.dart';
import '../watch/watch_page.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  bool _loading = false;
  bool _searched = false;
  List<MediaItem> _media = [];
  List<ShortItem> _shorts = [];
  List<MediaItem> _channels = [];
  String _query = '';
  String? _failure;
  String? _notice;
  ExtensionProvider? _extension;
  bool _hasMore = false;
  bool _loadingMore = false;
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int _searchSerial = 0;

  Future<void> _search(String q) async {
    final query = q.trim();
    if (query.isEmpty) return;
    FocusScope.of(context).unfocus();
    context.read<AppState>().addRecentSearch(query);
    final serial = ++_searchSerial;
    setState(() {
      _loading = true;
      _searched = true;
      _query = query;
      _failure = null;
      _notice = null;
      _hasMore = false;
      _loadingMore = false;
      _page = 0;
    });
    final spec = ProfileScope.specOf(context);
    List<MediaItem> media = [];
    List<ShortItem> shorts = [];
    List<MediaItem> channels = [];
    String? failure;
    String? notice;
    ExtensionProvider? extension;
    var hasMore = false;
    try {
      final registry = ProviderRegistry.instance;
      try {
        await registry.ensureLoaded();
        extension = registry.activeProvider(spec.id);
      } catch (_) {
        extension = null;
      }
      var extensionOk = false;
      if (extension != null) {
        final page = await registry.searchPage(extension, query);
        media = page.items;
        hasMore = page.hasNext;
        extensionOk = media.isNotEmpty;
        if (!extensionOk) {
          final detail = registry.lastError;
          final builtIn = ProviderRegistry.defaultName(spec.id);
          notice = detail != null && detail.isNotEmpty
              ? '${extension.apiName} could not search: $detail Showing $builtIn results.'
              : 'Nothing found on ${extension.apiName}. Showing $builtIn results.';
        }
      }
      // Empty extension results keep the profile's own search working.
      if (!extensionOk) {
        hasMore = false;
        switch (spec.contentSource) {
          case ContentSource.catalog:
            media = await CastleService.search(query);
          case ContentSource.youtube:
            media = await YoutubeService.search(query, withChannelAvatars: true);
            channels = YoutubeService.channelsFromVideos(media, query);
          case ContentSource.adult:
            final porn = await PornHatService.search(query);
            final fik = await FikfapService.search(query);
            media = porn;
            shorts = fik;
            if (shorts.isEmpty) shorts = await RedgifsService.search(query);
            // Build channel-like results from adult shorts authors matching query.
            final ql = query.toLowerCase();
            final seenC = <String>{};
            for (final s in shorts) {
              final name = s.channelName.trim();
              final id = s.channelId.trim().isEmpty ? name : s.channelId.trim();
              if (id.isEmpty || !seenC.add(id)) continue;
              if (name.toLowerCase().contains(ql) || ql.contains(name.toLowerCase().replaceFirst('@', ''))) {
                channels.add(MediaItem(id: id, title: name, poster: s.channelAvatar, backdrop: s.channelAvatar, type: 'channel', subtitle: 'Adult creator', channelName: name, channelId: id, channelAvatar: s.channelAvatar));
              }
            }
            // If no name match, still show top unique creators from results.
            if (channels.isEmpty) {
              final seenC2 = <String>{};
              for (final s in shorts) {
                final name = s.channelName.trim();
                final id = s.channelId.trim().isEmpty ? name : s.channelId.trim();
                if (id.isEmpty || !seenC2.add(id)) continue;
                channels.add(MediaItem(id: id, title: name, poster: s.channelAvatar, backdrop: s.channelAvatar, type: 'channel', subtitle: 'Adult creator', channelName: name, channelId: id, channelAvatar: s.channelAvatar));
                if (channels.length >= 6) break;
              }
            }
        }
      }
    } catch (e) {
      failure = ProviderRegistry.describeError(e);
      debugPrint('[search] "$query" failed: $e');
    }
    // A newer search superseded this one: drop the stale response.
    if (!mounted || serial != _searchSerial) return;
    final seenM = <String>{};
    final seenS = <String>{};
    setState(() {
      if (failure == null) {
        _channels = channels;
        _media = media.where((m) => seenM.add(m.id)).toList();
        _shorts = shorts.where((s) => seenS.add(s.id)).toList();
        _failure = null;
        _notice = notice;
        _extension = extension;
        _hasMore = hasMore;
        _page = 1;
      } else {
        _channels = [];
        _media = [];
        _shorts = [];
        _failure = failure;
        _notice = null;
        _hasMore = false;
        _extension = null;
      }
      _loading = false;
    });
  }

  /// Asks the active extension provider for the next page of results.
  Future<void> _loadMore() async {
    final ext = _extension;
    if (ext == null || _loadingMore || !_hasMore) return;
    final serial = _searchSerial;
    setState(() => _loadingMore = true);
    final page = await ProviderRegistry.instance.searchPage(ext, _query, page: _page + 1);
    if (!mounted || serial != _searchSerial) return;
    final seen = {for (final m in _media) m.id};
    final fresh = page.items.where((m) => seen.add(m.id)).toList();
    setState(() {
      _loadingMore = false;
      _page += 1;
      _hasMore = page.hasNext && fresh.isNotEmpty;
      _media = [..._media, ...fresh];
      if (fresh.isEmpty) {
        _notice = ProviderRegistry.instance.lastError ?? 'No more results from ${ext.apiName}.';
      }
    });
  }

  void _open(MediaItem m) {
    // Extension results always go through the detail page: it loads the
    // provider's own detail/episode payload regardless of the item's type tag,
    // and it must be checked before the built-in adult route.
    if (m.isMovieLike || m.source.startsWith('ext:')) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(item: m)));
    } else if (m.type == 'adult') {
      _playAdult(m);
    } else {
      _playYoutube(m);
    }
  }

  Future<void> _playYoutube(MediaItem m) async {
    // The Watch page owns stream resolution and playback for YouTube items.
    Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPage(item: m)));
  }

  Future<void> _playAdult(MediaItem m) async {
    final nav = Navigator.of(context);
    unawaited(context.read<PlayerSession>().start(
          m,
          loader: () => PornHatService.streams(m.id),
        ));
    nav.push(MaterialPageRoute(builder: (_) => const PlayerScreen()));
  }

  void _openChannel(MediaItem m) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChannelScreen(channelId: m.channelId, channelName: m.channelName, channelAvatar: m.channelAvatar, source: 'youtube'),
      ),
    );
  }

  void _openChannelItem(MediaItem c) {
    final spec = ProfileScope.specOf(context);
    final isAdult = spec.contentSource == ContentSource.adult;
    final channelShorts = _shorts.where((s) => (c.channelId.isNotEmpty && s.channelId == c.channelId) || s.channelName == c.title).toList();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChannelScreen(
          channelId: c.channelId,
          channelName: c.channelName.isNotEmpty ? c.channelName : c.title,
          channelAvatar: c.channelAvatar,
          source: isAdult ? 'adult' : 'youtube',
          adultItems: isAdult ? channelShorts : const [],
          initialShorts: channelShorts,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final spec = ProfileScope.of(context);
    final recent = app.recentSearches;
    final wide = MediaQuery.of(context).size.width >= 700;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
      children: [
        const Text('Search', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
        const SizedBox(height: 12),
        TextField(
          controller: _controller,
          textInputAction: TextInputAction.search,
          onSubmitted: _search,
          decoration: InputDecoration(
            hintText: spec.searchHint,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
              if (_searched)
                IconButton(
                  tooltip: 'Recent searches',
                  icon: const Icon(Icons.history),
                  onPressed: () => setState(() {
                    _searched = false;
                    _loading = false;
                    _searchSerial++;
                    _controller.clear();
                  }),
                ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14),
                  child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                )
              else
                IconButton(
                  tooltip: 'Search',
                  icon: const Icon(Icons.arrow_forward_rounded),
                  onPressed: () => _search(_controller.text),
                ),
            ]),
          ),
        ),
        if (!_searched) ...[
          if (recent.isNotEmpty) ...[
            const SizedBox(height: 22),
            Row(children: [
              const Expanded(child: Text('Recent searches', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
              TextButton.icon(
                onPressed: () => app.clearRecentSearches(),
                icon: const Icon(Icons.close, size: 14),
                label: const Text('Clear', style: TextStyle(fontSize: 11.5)),
              ),
            ]),
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in recent)
                ActionChip(
                  avatar: const Icon(Icons.history, size: 15),
                  label: Text(r),
                  onPressed: () {
                    _controller.text = r;
                    _search(r);
                  },
                ),
            ]),
          ],
          const SizedBox(height: 30),
          const EmptyState(message: 'Search across all of Streamix.\nResults follow the active profile.', icon: Icons.travel_explore_rounded),
        ] else if (_loading)
          const SkeletonHome()
        else ...[
          if (_failure != null)
            EmptyState(
              message: 'Search failed: $_failure',
              icon: Icons.cloud_off_rounded,
              onRetry: () => _search(_query),
            )
          else ...[
            if (_notice != null && (_media.isNotEmpty || _shorts.isNotEmpty || _channels.isNotEmpty))
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(Icons.info_outline_rounded, size: 15, color: AppColors.muted),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _notice!,
                        style: const TextStyle(color: AppColors.muted, fontSize: 12, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              if (_channels.isNotEmpty) ...[
                const SizedBox(height: 16),
                const SectionTitle('Channels'),
                for (final c in _channels.take(8))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Avatar(url: c.channelAvatar, name: c.channelName.isNotEmpty ? c.channelName : c.title, radius: 22),
                    title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(c.subtitle.isNotEmpty ? c.subtitle : (spec.contentSource == ContentSource.youtube ? 'YouTube channel' : 'Creator'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                    trailing: const Icon(Icons.chevron_right, color: AppColors.muted),
                    onTap: () => _openChannelItem(c),
                  ),
              ],
              if (_media.isNotEmpty) ...[
                const SizedBox(height: 16),
                if (spec.contentSource != ContentSource.youtube)
                  for (final m in _media)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _CompactResult(item: m, onTap: () => _open(m), onLongPress: () => showMediaActions(context, m, source: 'search')),
                    )
                else if (wide)
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisExtent: 300,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                    ),
                    itemCount: _media.length,
                    itemBuilder: (_, i) {
                      final m = _media[i];
                      return VideoCard(
                        item: m,
                        width: double.infinity,
                        onTap: () => _open(m),
                        onChannelTap: m.channelId.isNotEmpty ? () => _openChannel(m) : null,
                        onLongPress: () => showMediaActions(context, m, source: 'search'),
                      );
                    },
                  )
                else
                  for (final m in _media)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: VideoCard(
                        item: m,
                        width: double.infinity,
                        onTap: () => _open(m),
                        onChannelTap: m.channelId.isNotEmpty ? () => _openChannel(m) : null,
                        onLongPress: () => showMediaActions(context, m, source: 'search'),
                      ),
                    ),
              ],
              if (_shorts.isNotEmpty) ...[
                const SizedBox(height: 16),
                const SectionTitle('Shorts'),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: wide ? 6 : 3, childAspectRatio: 9 / 14, mainAxisSpacing: 8, crossAxisSpacing: 8),
                  itemCount: _shorts.length,
                  itemBuilder: (_, i) => ShortCard(
                    item: _shorts[i],
                    width: 200,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ShortsScreen(
                          contextType: spec.shortsContext ?? 'youtube',
                          seedItems: _shorts,
                          initialIndex: i,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            if (_hasMore || _loadingMore)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 6),
                  child: OutlinedButton.icon(
                    onPressed: _loadingMore ? null : _loadMore,
                    icon: _loadingMore
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.expand_more_rounded, size: 18),
                    label: Text(_loadingMore ? 'Loading more…' : 'Load more'),
                  ),
                ),
              ),
            if (_media.isEmpty && _shorts.isEmpty && _channels.isEmpty)
              EmptyState(
                message: _notice ?? 'No results found.',
                icon: _notice != null ? Icons.info_outline_rounded : Icons.search_off_rounded,
                onRetry: _notice != null ? null : () => _search(_query),
              ),
          ],
        ],
      ],
        ),
      ),
    );
  }
}

/// Compact YouTube-height result row for movie / adult searches.
class _CompactResult extends StatelessWidget {
  final MediaItem item;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const _CompactResult({required this.item, required this.onTap, this.onLongPress});
  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(width: 150, height: 84, child: NetImage(item.poster, fallback: Icons.movie_outlined)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, height: 1.25)),
              const SizedBox(height: 4),
              Text(
                [item.subtitle, item.type == 'series' ? 'Series' : item.type == 'adult' ? 'Adult' : 'Movie'].where((e) => e.isNotEmpty).join(' - '),
                style: const TextStyle(color: AppColors.muted, fontSize: 11),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
