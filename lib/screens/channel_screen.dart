import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../design/tokens.dart';
import '../models.dart';
import '../profiles/profile_scope.dart';
import '../services/youtube.dart';
import '../services/youtube_account.dart';
import '../theme.dart';
import '../watch/watch_page.dart';
import '../widgets/common.dart';
import '../widgets/media_actions.dart';
import '../widgets/primitives/toggle_chip.dart';
import 'shorts_screen.dart';

class ChannelScreen extends StatefulWidget {
  final String channelId;
  final String channelName;
  final String channelAvatar;
  final String source; // youtube / adult
  final List<ShortItem> adultItems;
  final List<ShortItem> initialShorts;
  const ChannelScreen({
    super.key,
    required this.channelId,
    required this.channelName,
    this.channelAvatar = '',
    this.source = 'youtube',
    this.adultItems = const [],
    this.initialShorts = const [],
  });

  @override
  State<ChannelScreen> createState() => _ChannelScreenState();
}

class _ChannelScreenState extends State<ChannelScreen> {
  bool loading = true;
  String name = '';
  String avatar = '';
  String banner = '';
  String description = '';
  String subscribers = '';
  List<MediaItem> videos = [];
  List<MediaItem> channelShorts = [];
  List<MediaItem> channelPlaylists = [];
  bool _subscribed = false;

  Color get _avatarColor {
    final seed = (avatar.isNotEmpty ? avatar : name).hashCode;
    return HSLColor.fromAHSL(1, (seed.abs() % 360).toDouble(), .55, .42).toColor();
  }

  @override
  void initState() {
    super.initState();
    name = widget.channelName;
    avatar = widget.channelAvatar;
    _subscribed = context.read<AppState>().isSubscribed(widget.channelId);
    _load();
  }

  void _retry() {
    setState(() => loading = true);
    _load();
  }

  Future<void> _load() async {
    if (widget.source == 'youtube' && widget.channelId.isNotEmpty) {
      final data = await YoutubeService.channel(widget.channelId);
      if (data != null && mounted) {
        name = (data['name'] ?? name).toString();
        avatar = (data['avatarUrl'] ?? avatar).toString();
        banner = (data['bannerUrl'] ?? '').toString();
        description = (data['description'] ?? '').toString();
        final subs = data['subscriberCount'];
        subscribers = subs == null ? '' : '$subs subscribers';
        final related = (data['relatedStreams'] as List? ?? []).whereType<Map>();
        videos = related.map((it) {
          final url = (it['url'] ?? '').toString();
          final id = YoutubeService.videoIdFromUrl(url);
          final duration = it['duration'] is int ? it['duration'] as int : int.tryParse(it['duration']?.toString() ?? '') ?? 0;
          return MediaItem(
            id: id,
            title: (it['title'] ?? '').toString(),
            poster: (it['thumbnail'] ?? '').toString(),
            backdrop: (it['thumbnail'] ?? '').toString(),
            type: duration > 0 && duration <= 65 ? 'short' : 'youtube',
            subtitle: (it['uploaderName'] ?? name).toString(),
            channelName: name,
            channelAvatar: avatar,
            channelId: widget.channelId,
            duration: duration > 0 ? '${duration ~/ 60}:${(duration % 60).toString().padLeft(2, '0')}' : '',
          );
        }).where((v) => v.id.isNotEmpty).toList();
      }
      // The channel's Videos tab does not list Shorts or playlists, so read
      // those tabs directly (the same pages the YouTube UI uses).
      try {
        final tabs = await Future.wait([
          YoutubeAccount.channelTab(widget.channelId, 'shorts'),
          YoutubeAccount.channelTab(widget.channelId, 'playlists'),
        ]).timeout(const Duration(seconds: 30));
        channelShorts = tabs[0];
        channelPlaylists = tabs[1];
      } catch (_) {}
    }
    if (mounted) setState(() => loading = false);
  }

  List<ShortItem> get _shorts {
    final out = <ShortItem>[];
    final seen = <String>{};
    void add(ShortItem s) {
      if (seen.add(s.id)) out.add(s);
    }

    for (final s in widget.initialShorts) {
      add(s);
    }
    for (final s in widget.adultItems) {
      add(s);
    }
    for (final v in videos) {
      if (v.type != 'short') continue;
      add(ShortItem(
        id: v.id,
        title: v.title,
        thumbnail: v.poster,
        channelName: v.channelName,
        channelAvatar: v.channelAvatar,
        channelUrl: v.channelId,
        channelId: v.channelId,
        source: 'youtube',
      ));
    }
    for (final v in channelShorts) {
      add(ShortItem(
        id: v.id,
        title: v.title,
        thumbnail: v.poster,
        channelName: name,
        channelAvatar: avatar,
        channelUrl: widget.channelId,
        channelId: widget.channelId,
        source: 'youtube',
      ));
    }
    return out;
  }

  void _openShort(int index) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ShortsScreen(
          contextType: widget.source == 'adult' ? 'adult' : 'youtube',
          seedItems: _shorts,
          initialIndex: index,
        ),
      ),
    );
  }

  Future<void> _playVideo(MediaItem v) async {
    Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPage(item: v)));
  }

  @override
  Widget build(BuildContext context) {
    final spec = ProfileScope.of(context);
    final app = context.watch<AppState>();
    final isAdult = widget.source == 'adult';
    final shorts = _shorts;
    final tabs = <String>[
      'Home',
      'Videos',
      if (spec.capabilities.hasShorts) 'Shorts',
      if (spec.capabilities.hasPlaylists) 'Playlists',
      'About',
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
      body: NestedScrollView(
        headerSliverBuilder: (_, __) => [
          SliverAppBar(
            pinned: true,
            expandedHeight: 170,
            backgroundColor: AppColors.bg,
            leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.pop(context)),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(fit: StackFit.expand, children: [
                if (banner.isNotEmpty)
                  NetImage(banner, fallback: Icons.wallpaper_outlined)
                else if (avatar.isNotEmpty)
                  Stack(fit: StackFit.expand, children: [
                    NetImage(avatar, fit: BoxFit.cover, fallback: Icons.person),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [_avatarColor.withValues(alpha: .55), Colors.black.withValues(alpha: .55)],
                        ),
                      ),
                    ),
                  ])
                else
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [_avatarColor.withValues(alpha: .85), _avatarColor.withValues(alpha: .25), AppColors.bg],
                      ),
                    ),
                  ),
                const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, AppColors.bg]))),
              ]),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Avatar(url: avatar, name: name, radius: 32),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900), maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(
                        subscribers.isEmpty ? (isAdult ? 'Adult creator' : 'YouTube channel') : subscribers,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.muted, fontSize: 12),
                      ),
                    ]),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: _subscribed
                        ? FilledButton.tonalIcon(
                            key: const ValueKey('subbed'),
                            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14)),
                            onPressed: () {
                              setState(() => _subscribed = false);
                              context.read<AppState>().toggleSubscription(widget.channelId);
                            },
                            icon: const Icon(Icons.check, size: 15),
                            label: const Text('Subscribed', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                          )
                        : FilledButton(
                            key: const ValueKey('sub'),
                            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 16)),
                            onPressed: () {
                              setState(() => _subscribed = true);
                              context.read<AppState>().toggleSubscription(widget.channelId);
                            },
                            child: const Text('Subscribe', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                          ),
                  ),
                ]),
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(description, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 12, height: 1.35)),
                ],
                const SizedBox(height: 16),
                TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerColor: Colors.transparent,
                  indicatorColor: AppColors.accent,
                  tabs: [for (final label in tabs) Tab(text: label)],
                ),
              ]),
            ),
          ),
        ],
        body: loading
            ? const SingleChildScrollView(child: SkeletonHome())
            : TabBarView(children: [
                _homeGrid(isAdult),
                _videosTab(),
                if (spec.capabilities.hasShorts) _shortsTab(shorts),
                if (spec.capabilities.hasPlaylists) _playlistsTab(app),
                _aboutTab(),
              ]),
      ),
      ),
    );
  }

  Widget _homeGrid(bool isAdult) {
    if (isAdult) {
      final shorts = _shorts;
      if (shorts.isEmpty) return const EmptyState(message: 'No shorts on this channel yet', icon: Icons.play_circle_outline);
      return GridView.builder(
        padding: const EdgeInsets.all(12),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: (MediaQuery.of(context).size.width / 150).floor().clamp(3, 8), childAspectRatio: 9 / 14, mainAxisSpacing: 8, crossAxisSpacing: 8),
        itemCount: shorts.length,
        itemBuilder: (_, i) => PressableScale(
          onTap: () => _openShort(i),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(fit: StackFit.expand, children: [
              NetImage(shorts[i].thumbnail, fallback: Icons.play_circle_outline),
              const Positioned(right: 4, bottom: 4, child: Icon(Icons.play_circle_fill_rounded, size: 20)),
            ]),
          ),
        ),
      );
    }
    if (videos.isEmpty) {
      return EmptyState(message: 'No videos loaded from this channel', icon: Icons.video_library_outlined, onRetry: _retry);
    }
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 320, childAspectRatio: 16 / 11, mainAxisSpacing: 10, crossAxisSpacing: 10),
      itemCount: videos.length,
      itemBuilder: (_, i) {
        final v = videos[i];
        return PressableScale(
          onTap: () => v.type == 'short' ? _openShort(_shorts.indexWhere((s) => s.id == v.id)) : _playVideo(v),
          onLongPress: () => showMediaActions(context, v, source: 'channel'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(fit: StackFit.expand, children: [
                  NetImage(v.poster, fallback: Icons.movie_outlined),
                  if (v.duration.isNotEmpty) Positioned(right: 4, bottom: 4, child: Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(4)), child: Text(v.duration, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700)))),
                ]),
              ),
            ),
            const SizedBox(height: 5),
            Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, height: 1.2)),
          ]),
        );
      },
    );
  }

  // ---------------------------------------------------------------- tabs

  int _sort = 0; // 0 = feed order, 1 = A-Z

  Widget _videosTab() {
    final longs = videos.where((v) => v.type != 'short').toList();
    if (longs.isEmpty) return EmptyState(message: 'No long videos loaded', icon: Icons.video_library_outlined, onRetry: _retry);
    final sorted = [...longs];
    if (_sort == 1) sorted.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Row(children: [
          ToggleChip(label: 'Default', selected: _sort == 0, onTap: () => setState(() => _sort = 0)),
          const SizedBox(width: Space.s),
          ToggleChip(label: 'A-Z', selected: _sort == 1, onTap: () => setState(() => _sort = 1)),
        ]),
      ),
      Expanded(
        child: GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 280, childAspectRatio: 16 / 13, mainAxisSpacing: 10, crossAxisSpacing: 10),
          itemCount: sorted.length,
          itemBuilder: (_, i) => VideoCard(
            item: sorted[i],
            width: double.infinity,
            onTap: () => _playVideo(sorted[i]),
            onLongPress: () => showMediaActions(context, sorted[i], source: 'channel'),
          ),
        ),
      ),
    ]);
  }

  Widget _shortsTab(List<ShortItem> shorts) {
    if (shorts.isEmpty) return const EmptyState(message: 'No shorts on this channel yet', icon: Icons.play_circle_outline);
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 150, childAspectRatio: 9 / 14, mainAxisSpacing: 8, crossAxisSpacing: 8),
      itemCount: shorts.length,
      itemBuilder: (_, i) => ShortCard(item: shorts[i], onTap: () => _openShort(i), width: 200),
    );
  }

  Widget _playlistsTab(AppState app) {
    final names = app.collectionNames;
    final fromChannel = channelPlaylists;
    if (names.isEmpty && fromChannel.isEmpty) {
      return const EmptyState(message: 'No playlists yet.\nSave a video and it will appear here.', icon: Icons.queue_music_rounded);
    }
    return ListView(padding: const EdgeInsets.all(12), children: [
      if (fromChannel.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text('From $name', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        ),
        for (final p in fromChannel)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(width: 64, height: 36, child: NetImage(p.poster, fallback: Icons.queue_music_rounded)),
            ),
            title: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(p.subtitle.isEmpty ? 'Playlist' : p.subtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => _ChannelPlaylistScreen(
                  playlistId: p.id,
                  title: p.title,
                  channelName: name,
                  channelAvatar: avatar,
                  channelId: widget.channelId,
                ),
              ),
            ),
          ),
        if (names.isNotEmpty) const Divider(height: 24),
      ],
      if (names.isNotEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text('Saved by you', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        ),
      for (final name in names)
        ListTile(
          leading: const Icon(Icons.playlist_play),
          title: Text(name),
          subtitle: Text('${app.collectionEntries(name).length} videos'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _openPlaylist(app, name),
        ),
    ]);
  }

  void _openPlaylist(AppState app, String name) {
    final entries = app.collectionEntries(name);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            ),
            if (entries.isEmpty)
              const Padding(padding: EdgeInsets.all(16), child: Text('This playlist is empty.'))
            else
              for (final e in entries)
                ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(width: 64, height: 36, child: NetImage(e.poster, fallback: Icons.play_circle_outline)),
                  ),
                  title: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPage(item: e.toMedia())));
                  },
                ),
          ],
        ),
      ),
    );
  }

  Widget _aboutTab() {
    final facts = <(String, String)>[
      ('Subscribers', subscribers.isEmpty ? 'Not available' : subscribers),
      if (widget.channelId.isNotEmpty) ('Channel id', widget.channelId),
      ('Source', widget.source == 'adult' ? 'Adult creator feed' : 'YouTube'),
      ('Videos loaded', '${videos.length}'),
      ('Shorts', '${_shorts.length}'),
      ('Playlists', '${channelPlaylists.length}'),
    ];
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (description.isNotEmpty)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16)),
          child: Text(description, style: const TextStyle(fontSize: 13, height: 1.45)),
        ),
      const SizedBox(height: 16),
      for (final f in facts)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(child: Text(f.$1, style: const TextStyle(color: AppColors.muted, fontSize: 12.5))),
            Text(f.$2, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          ]),
        ),
    ]);
  }
}

/// A YouTube playlist opened from a channel page: reads the playlist page
/// and lists its videos in order.
class _ChannelPlaylistScreen extends StatefulWidget {
  final String playlistId;
  final String title;
  final String channelName;
  final String channelAvatar;
  final String channelId;
  const _ChannelPlaylistScreen({
    required this.playlistId,
    required this.title,
    required this.channelName,
    required this.channelAvatar,
    required this.channelId,
  });

  @override
  State<_ChannelPlaylistScreen> createState() => _ChannelPlaylistScreenState();
}

class _ChannelPlaylistScreenState extends State<_ChannelPlaylistScreen> {
  late Future<List<MediaItem>> _future;

  @override
  void initState() {
    super.initState();
    _future = YoutubeAccount.playlistVideos(widget.playlistId);
  }

  void _retry() {
    setState(() => _future = YoutubeAccount.playlistVideos(widget.playlistId));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: FutureBuilder<List<MediaItem>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const SingleChildScrollView(child: SkeletonHome());
          }
          final items = snap.data ?? const <MediaItem>[];
          if (items.isEmpty) {
            return EmptyState(message: 'Could not load this playlist', icon: Icons.queue_music_rounded, onRetry: _retry);
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final v = items[i];
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(width: 96, height: 54, child: NetImage(v.poster, fallback: Icons.play_circle_outline)),
                ),
                title: Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text(
                  [if (v.channelName.isNotEmpty) v.channelName, if (v.views.isNotEmpty) v.views].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: v.duration.isNotEmpty ? Text(v.duration, style: const TextStyle(fontSize: 11)) : null,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => WatchPage(
                      item: MediaItem(
                        id: v.id,
                        title: v.title,
                        poster: v.poster,
                        backdrop: v.poster,
                        type: 'youtube',
                        subtitle: v.channelName,
                        channelName: v.channelName.isNotEmpty ? v.channelName : widget.channelName,
                        channelAvatar: widget.channelAvatar,
                        channelId: v.channelId.isNotEmpty ? v.channelId : widget.channelId,
                        duration: v.duration,
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
