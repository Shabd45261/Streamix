import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../models.dart';
import '../player_session.dart';
import '../services/youtube.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'player_screen.dart';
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

class _ChannelScreenState extends State<ChannelScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  bool loading = true;
  String name = '';
  String avatar = '';
  String banner = '';
  String description = '';
  String subscribers = '';
  List<MediaItem> videos = [];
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

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _playVideo(MediaItem v) async {
    showDialog(context: context, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));
    final options = await YoutubeService.streamOptions(v.id);
    if (mounted) Navigator.pop(context);
    if (options.isEmpty || !mounted) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not resolve this video stream.')));
      return;
    }
    await context.read<PlayerSession>().open(v, options.first.url, qualities: options);
    if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => const PlayerScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final isAdult = widget.source == 'adult';
    final shorts = _shorts;
    final longs = isAdult ? <MediaItem>[] : videos.where((v) => v.type != 'short').toList();
    return Scaffold(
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
                  controller: _tabs,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerColor: Colors.transparent,
                  indicatorColor: AppColors.accent,
                  tabs: const [
                    Tab(text: 'Home'),
                    Tab(text: 'Shorts'),
                    Tab(text: 'Videos'),
                  ],
                ),
              ]),
            ),
          ),
        ],
        body: loading
            ? const SkeletonHome()
            : TabBarView(controller: _tabs, children: [
                _homeGrid(isAdult),
                shorts.isEmpty
                    ? const EmptyState(message: 'No shorts on this channel yet', icon: Icons.play_circle_outline)
                    : GridView.builder(
                        padding: const EdgeInsets.all(12),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: (MediaQuery.of(context).size.width / 150).floor().clamp(3, 8), childAspectRatio: 9 / 14, mainAxisSpacing: 8, crossAxisSpacing: 8),
                        itemCount: shorts.length,
                        itemBuilder: (_, i) => ShortCard(item: shorts[i], onTap: () => _openShort(i), width: 200),
                      ),
                longs.isEmpty
                    ? const EmptyState(message: 'No long videos loaded', icon: Icons.video_library_outlined)
                    : ListView.builder(
                        itemCount: longs.length,
                        itemBuilder: (_, i) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: VideoCard(item: longs[i], width: double.infinity, onTap: () => _playVideo(longs[i])))),
                        ),
                      ),
              ]),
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
        itemBuilder: (_, i) => GestureDetector(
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
        return GestureDetector(
          onTap: () => _playVideo(v),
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
}
