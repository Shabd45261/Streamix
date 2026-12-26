import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import '../app_state.dart';
import '../models.dart';
import '../services/feed_engine.dart';
import '../services/fikfap.dart';
import '../services/redgifs.dart';
import '../services/shorts_bank.dart';
import '../services/youtube.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'channel_screen.dart';

class ShortsScreen extends StatefulWidget {
  final String contextType; // youtube / adult
  final List<ShortItem> seedItems;
  final int initialIndex;
  const ShortsScreen({super.key, required this.contextType, this.seedItems = const [], this.initialIndex = 0});

  @override
  State<ShortsScreen> createState() => _ShortsScreenState();
}

class _ShortsScreenState extends State<ShortsScreen> {
  late final PageController _pc;
  final Map<int, VideoPlayerController> _controllers = {};
  final Set<int> _initializing = {};
  List<ShortItem> items = [];
  List<ShortItem> _normalFeed = [];
  bool loading = true;
  int current = 0;
  bool searching = false;
  bool _searchLoading = false;
  final _search = TextEditingController();
  List<MediaItem> _searchChannels = [];
  List<ShortItem> _searchVideos = [];
  Set<String> liked = {};
  Set<String> disliked = {};
  String? _animKey;
  bool _animLike = true;
  bool _captionOpen = false;
  final Set<int> _failed = {};
  DateTime _pageStart = DateTime.now();
  final Map<String, String> _avatarCache = {};

  String get ctx => widget.contextType;
  AppState? _app;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app ??= context.read<AppState>();
  }

  @override
  void initState() {
    super.initState();
    _pc = PageController(initialPage: widget.initialIndex);
    HardwareKeyboard.instance.addHandler(_handleKey);
    ShortsBank.init();
    _load();
  }

  bool _handleKey(KeyEvent event) {
    if (searching || !mounted) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final key = event.logicalKey;
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      if (key == LogicalKeyboardKey.arrowDown) {
        _nextPage();
        return true;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        _prevPage();
        return true;
      }
    }
    if (event is! KeyDownEvent) return false;
    if (key == LogicalKeyboardKey.space) {
      _togglePlay();
      return true;
    }
    if (key == LogicalKeyboardKey.keyL) {
      _like();
      return true;
    }
    if (key == LogicalKeyboardKey.keyD) {
      _dislike();
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    _recordWatch(current);
    _disposeControllers();
    _pc.dispose();
    _search.dispose();
    super.dispose();
  }

  void _disposeControllers() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _controllers.clear();
    _initializing.clear();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    List<ShortItem> list;
    if (ctx == 'adult') {
      list = await FikfapService.feed(amount: 30);
      if (list.isEmpty) list = await RedgifsService.feed();
    } else {
      list = await YoutubeService.shortsFeed();
    }
    list = [...list]..shuffle(Random());
    if (widget.seedItems.isNotEmpty) {
      final ids = widget.seedItems.map((e) => e.id).toSet();
      list = [...widget.seedItems, ...list.where((e) => !ids.contains(e.id))];
    }
    await FeedEngine.instance.ensureLoaded();
    // A channel/search seed must keep its exact order so initialIndex points
    // at the tapped item; only the general feed is personalised.
    if (widget.seedItems.isEmpty) list = FeedEngine.instance.rankShorts(ctx, list);
    if (!mounted) return;
    _disposeControllers();
    setState(() {
      _normalFeed = list;
      items = list;
      loading = false;
      _failed.clear();
      current = widget.seedItems.isNotEmpty ? widget.initialIndex.clamp(0, list.length - 1) : 0;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pc.hasClients && current > 0) _pc.jumpToPage(current);
      _pageStart = DateTime.now();
      _ensure(current);
      _ensure(current + 1);
      _ensure(current + 2);
      _ensure(current + 3);
      _prefetch(current);
    });
  }

  /// Resolves upcoming YouTube stream URLs in the background so the next
  /// pages start instantly.
  void _prefetch(int index) {
    if (ctx != 'youtube') return;
    for (var k = index; k < index + 3 && k < items.length; k++) {
      final item = items[k];
      if (item.streamUrl.isEmpty) {
        YoutubeService.streamUrl(item.id).then((url) {
          if (!mounted || url.isEmpty) return;
          final idx = items.indexWhere((s) => s.id == item.id);
          if (idx >= 0 && items[idx].streamUrl.isEmpty) {
            items[idx] = items[idx].copyWith(streamUrl: url);
          }
        });
      }
    }
  }

  void _recordWatch(int index) {
    if (index < 0 || index >= items.length) return;
    final item = items[index];
    final c = _controllers[index];
    var fraction = 0.0;
    if (c != null && c.value.isInitialized && c.value.duration.inMilliseconds > 0) {
      fraction = c.value.position.inMilliseconds / c.value.duration.inMilliseconds;
    }
    final elapsed = DateTime.now().difference(_pageStart).inSeconds / 30.0;
    if (elapsed > fraction) fraction = elapsed;
    final clamped = fraction.clamp(0.0, 1.0);
    FeedEngine.instance.recordWatch(ctx, id: item.id, title: item.title, channel: item.channelName, fraction: clamped);
    if (clamped >= .25) {
      final profile = ctx == 'adult' ? ProfileType.adult : ProfileType.youtube;
      _app?.addHistory(
        HistoryEntry(
          id: item.id,
          title: item.title,
          poster: item.thumbnail,
          type: ctx == 'adult' ? 'adult' : 'short',
          watchedAt: DateTime.now().millisecondsSinceEpoch,
          subtitle: item.channelName,
          channelName: item.channelName,
          channelId: item.channelId,
          streamUrl: item.streamUrl,
          channelAvatar: item.channelAvatar,
          views: item.views,
          isShort: true,
          source: item.source,
        ),
        forProfile: profile,
      );
    }
  }

  Future<void> _searchShorts(String q) async {
    final query = q.trim();
    if (query.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      searching = true;
      _searchLoading = true;
      _searchChannels = [];
      _searchVideos = [];
    });
    var list = ctx == 'adult' ? await FikfapService.search(query) : await YoutubeService.searchShorts(query);
    if (ctx == 'adult' && list.isEmpty) list = await RedgifsService.search(query);
    // Build channel matches from results.
    final ql = query.toLowerCase();
    final seenC = <String>{};
    final channels = <MediaItem>[];
    for (final s in list) {
      final name = s.channelName.trim();
      final id = s.channelId.trim().isEmpty ? name : s.channelId.trim();
      if (id.isEmpty || !seenC.add(id)) continue;
      channels.add(MediaItem(id: id, title: name, poster: s.channelAvatar, backdrop: s.channelAvatar, type: 'channel', subtitle: ctx == 'adult' ? 'Creator' : 'Channel', channelName: name, channelId: id, channelAvatar: s.channelAvatar));
    }
    channels.sort((a, b) {
      final am = a.title.toLowerCase().contains(ql) ? 0 : 1;
      final bm = b.title.toLowerCase().contains(ql) ? 0 : 1;
      return am.compareTo(bm);
    });
    if (!mounted) return;
    setState(() {
      _searchVideos = list;
      _searchChannels = channels.take(12).toList();
      _searchLoading = false;
    });
    _prefetch(0);
  }

  /// Plays a short from the search panel: the rest of the query results come
  /// first (from the tapped one onward, then the ones before it), and the
  /// normal feed follows after the query ends.
  void _playSearchResult(int index) {
    if (index < 0 || index >= _searchVideos.length) return;
    final queryIds = _searchVideos.map((e) => e.id).toSet();
    final ordered = <ShortItem>[
      ..._searchVideos.sublist(index),
      ..._searchVideos.sublist(0, index),
      ..._normalFeed.where((s) => !queryIds.contains(s.id)),
    ];
    FeedEngine.instance.recordOpen(ctx, id: _searchVideos[index].id, title: _searchVideos[index].title, channel: _searchVideos[index].channelName);
    _disposeControllers();
    setState(() {
      items = ordered;
      current = 0;
      searching = false;
      _searchChannels = [];
      _searchVideos = [];
      _failed.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pc.hasClients) _pc.jumpToPage(0);
      _pageStart = DateTime.now();
      _ensure(0);
      _ensure(1);
      _prefetch(0);
    });
  }

  Future<void> _ensure(int index) async {
    if (index < 0 || index >= items.length) return;
    if (_controllers.containsKey(index) || _initializing.contains(index)) return;
    _initializing.add(index);
    final item = items[index];
    var url = item.streamUrl;
    if (url.isEmpty && ctx == 'youtube') url = await YoutubeService.streamUrl(item.id);
    if (url.isEmpty) {
      _initializing.remove(index);
      if (mounted) setState(() => _failed.add(index));
      return;
    }
    final headers = <String, String>{
      'User-Agent': 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
      if (ctx == 'adult') 'Referer': 'https://fikfap.com/',
      if (ctx == 'adult') 'Origin': 'https://fikfap.com',
    };
    final local = ShortsBank.fileFor(item.id);
    final c = local != null
        ? VideoPlayerController.file(File(local), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true))
        : VideoPlayerController.networkUrl(
            Uri.parse(url),
            httpHeaders: headers,
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
          );
    try {
      await c.initialize();
      await c.setLooping(true);
      if (!mounted || current != index) {
        // keep it ready but paused
        await c.pause();
      } else {
        await c.play();
      }
      _controllers[index] = c;
      _initializing.remove(index);
      _prune(index);
      if (mounted) setState(() {});
      _ensure(index + 1);
      if (index > 0) _ensure(index - 1);
    } catch (_) {
      _initializing.remove(index);
      if (mounted) setState(() => _failed.add(index));
    }
  }

  void _prune(int keep) {
    // Sliding cache window: one behind, three ahead for smoother scrolling.
    final remove = _controllers.keys.where((k) => k < keep - 1 || k > keep + 3).toList();
    for (final k in remove) {
      _controllers[k]?.dispose();
      _controllers.remove(k);
    }
  }

  void _onPage(int i) {
    _recordWatch(current);
    if (current != i && current >= 0 && current < items.length) ShortsBank.forget(items[current].id);
    _pageStart = DateTime.now();
    _controllers[current]?.pause();
    setState(() {
      current = i;
      _captionOpen = false;
    });
    _controllers[i]?.play();
    _ensure(i);
    _ensure(i + 1);
    if (i > 0) _ensure(i - 1);
    _prefetch(i);
    _bankAhead(i);
    _loadAvatar(i);
  }

  /// Banks the next unseen shorts on disk (Su-Tube's ShortsBank idea), so
  /// they start instantly even after the app was closed and reopened.
  void _bankAhead(int index) {
    for (var k = index + 1; k < index + 3 && k < items.length; k++) {
      final item = items[k];
      if (ShortsBank.has(item.id)) continue;
      final headers = ctx == 'adult'
          ? const {'Referer': 'https://fikfap.com/', 'Origin': 'https://fikfap.com'}
          : const {'User-Agent': 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36'};
      if (item.streamUrl.isNotEmpty) {
        ShortsBank.ensure(item, item.streamUrl, headers: headers);
        continue;
      }
      if (ctx != 'youtube') continue;
      YoutubeService.streamUrl(item.id).then((url) {
        if (url.isNotEmpty) ShortsBank.ensure(item, url, headers: headers);
      });
    }
  }

  /// Channel avatars for the YouTube feed are resolved lazily, one channel
  /// at a time, so opening shorts doesn't fire dozens of requests.
  void _loadAvatar(int index) {
    if (ctx != 'youtube' || index < 0 || index >= items.length) return;
    final item = items[index];
    if (item.channelAvatar.isNotEmpty || item.channelId.isEmpty) return;
    final cached = _avatarCache[item.channelId];
    if (cached != null) {
      if (cached.isNotEmpty) setState(() => items[index] = item.copyWith(channelAvatar: cached));
      return;
    }
    YoutubeService.channelAvatar(item.channelId).then((url) {
      _avatarCache[item.channelId] = url;
      if (!mounted || url.isEmpty || index >= items.length || items[index].id != item.id) return;
      setState(() => items[index] = items[index].copyWith(channelAvatar: url));
    });
  }

  void _like() {
    final item = items[current];
    final adding = !liked.contains(item.id);
    setState(() {
      _animKey = item.id;
      _animLike = true;
      if (!adding) {
        liked.remove(item.id);
      } else {
        liked.add(item.id);
        disliked.remove(item.id);
      }
    });
    if (adding) FeedEngine.instance.recordLike(ctx, id: item.id, title: item.title, channel: item.channelName);
    context.read<AppState>().toggleLiked(
      item.id,
      entry: SavedEntry(
        id: item.id,
        title: item.title,
        poster: item.thumbnail,
        type: 'short',
        channelName: item.channelName,
        channelId: item.channelId,
        savedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  void _dislike() {
    final item = items[current];
    final adding = !disliked.contains(item.id);
    setState(() {
      _animKey = item.id;
      _animLike = false;
      if (!adding) {
        disliked.remove(item.id);
      } else {
        disliked.add(item.id);
        liked.remove(item.id);
      }
    });
    if (adding) FeedEngine.instance.recordDislike(ctx, id: item.id, title: item.title, channel: item.channelName);
  }

  void _openChannel(ShortItem item) {
    final channelItems = items.where((e) => (item.channelId.isNotEmpty && e.channelId == item.channelId) || e.channelName == item.channelName).toList();
    Navigator.push(context, MaterialPageRoute(builder: (_) => ChannelScreen(
      channelId: item.channelId,
      channelName: item.channelName,
      channelAvatar: item.channelAvatar,
      source: ctx,
      adultItems: channelItems,
      initialShorts: channelItems,
    )));
  }

  String _shortUrl(ShortItem item) {
    final id = item.id;
    if (id.isNotEmpty) return 'https://www.youtube.com/watch?v=$id';
    return item.streamUrl;
  }

  Future<void> _shareCurrent(ShortItem item) async {
    final url = _shortUrl(item);
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Link copied'), duration: Duration(seconds: 2)));
  }

  void _saveCurrent(ShortItem item) {
    final app = context.read<AppState>();
    final entry = SavedEntry(
      id: item.id.isEmpty ? item.title : item.id,
      title: item.title,
      type: 'short',
      poster: item.thumbnail,
      subtitle: item.channelName,
      savedAt: DateTime.now().millisecondsSinceEpoch,
    );
    app.addToWatchlist(entry);
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Saved to Watch Later'), duration: Duration(seconds: 2)));
  }

  Future<void> _openComments(ShortItem item) async {
    // In-app comments are not available; open/copy source link as a useful fallback.
    await _shareCurrent(item);
  }

  Future<void> _moreCurrent(ShortItem item) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.copy_rounded), title: const Text('Copy link'), onTap: () async { Navigator.pop(ctx); await _shareCurrent(item); }),
          ListTile(leading: const Icon(Icons.bookmark_add_outlined), title: const Text('Save to Watch Later'), onTap: () { Navigator.pop(ctx); _saveCurrent(item); }),
          ListTile(leading: const Icon(Icons.person_outline_rounded), title: const Text('Open channel'), onTap: () { Navigator.pop(ctx); _openChannel(item); }),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAdult = ctx == 'adult';
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        if (loading)
          const Center(
            child: AspectRatio(
              aspectRatio: 9 / 16,
              child: Stack(fit: StackFit.expand, children: [
                ShimmerBox(radius: 0),
                Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
              ]),
            ),
          )
        else if (items.isEmpty)
          EmptyState(
            message: isAdult ? 'No adult shorts loaded.\nCheck your connection and retry.' : 'No YouTube shorts loaded.',
            onRetry: _load,
          )
        else
          PageView.builder(
            controller: _pc,
            scrollDirection: Axis.vertical,
            allowImplicitScrolling: true,
            itemCount: items.length,
            onPageChanged: _onPage,
            itemBuilder: (_, i) => _page(i),
          ),
        // Top bar: context badge + search
        Positioned(
          top: MediaQuery.of(context).padding.top + 8,
          left: 12,
          right: 12,
          child: Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .5), borderRadius: BorderRadius.circular(999)),
              child: Row(children: [
                Icon(isAdult ? Icons.local_fire_department : Icons.smart_display, size: 15, color: isAdult ? AppColors.adult : AppColors.youtube),
                const SizedBox(width: 5),
                Text(isAdult ? 'Adult Shorts' : 'YouTube Shorts', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
              ]),
            ),
            const Spacer(),
            _circleButton(Icons.search_rounded, () => setState(() => searching = true)),
            const SizedBox(width: 8),
            _circleButton(Icons.refresh_rounded, _load),
          ]),
        ),
        if (searching)
          Positioned(
            top: MediaQuery.of(context).padding.top + 60,
            left: 12,
            right: 12,
            child: Material(
              color: AppColors.surface2,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .62),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _search,
                          autofocus: true,
                          textInputAction: TextInputAction.search,
                          onSubmitted: _searchShorts,
                          decoration: InputDecoration(
                            hintText: 'Search ${isAdult ? "adult" : "YouTube"} shorts...',
                            border: InputBorder.none,
                            filled: false,
                          ),
                        ),
                      ),
                      IconButton(icon: const Icon(Icons.search), onPressed: () => _searchShorts(_search.text)),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                          searching = false;
                          _searchChannels = [];
                          _searchVideos = [];
                        }),
                      ),
                    ]),
                    if (_searchLoading) const LinearProgressIndicator(minHeight: 2),
                    if (_searchChannels.isNotEmpty) ...[
                      const Padding(padding: EdgeInsets.fromLTRB(4, 8, 4, 6), child: Text('Channels', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                      SizedBox(
                        height: 86,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _searchChannels.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 14),
                          itemBuilder: (_, i) {
                            final c = _searchChannels[i];
                            return GestureDetector(
                              onTap: () {
                                final channelShorts = [..._searchVideos, ..._normalFeed].where((s) => (c.channelId.isNotEmpty && s.channelId == c.channelId) || s.channelName == c.title).toList();
                                Navigator.push(context, MaterialPageRoute(builder: (_) => ChannelScreen(channelId: c.channelId, channelName: c.channelName.isNotEmpty ? c.channelName : c.title, channelAvatar: c.channelAvatar, source: ctx, adultItems: ctx == 'adult' ? channelShorts : const [], initialShorts: channelShorts)));
                              },
                              child: SizedBox(
                                width: 78,
                                child: Column(children: [
                                  Avatar(url: c.channelAvatar, name: c.channelName.isNotEmpty ? c.channelName : c.title, radius: 27),
                                  const SizedBox(height: 5),
                                  Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600)),
                                ]),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                    if (_searchVideos.isNotEmpty) ...[
                      Padding(padding: const EdgeInsets.fromLTRB(4, 10, 4, 6), child: Text('Shorts (${_searchVideos.length})', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                      Flexible(
                        child: GridView.builder(
                          shrinkWrap: true,
                          padding: EdgeInsets.zero,
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, childAspectRatio: 9 / 14, mainAxisSpacing: 6, crossAxisSpacing: 6),
                          itemCount: _searchVideos.length,
                          itemBuilder: (_, i) {
                            final s = _searchVideos[i];
                            return GestureDetector(
                              onTap: () => _playSearchResult(i),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Stack(fit: StackFit.expand, children: [
                                  NetImage(s.thumbnail, fallback: Icons.play_circle_outline),
                                  const Positioned(right: 5, bottom: 5, child: Icon(Icons.play_circle_fill_rounded, size: 20)),
                                ]),
                              ),
                            );
                          },
                        ),
                      ),
                    ] else if (!_searchLoading && _searchChannels.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No shorts found for this search. Try a shorter query.', style: TextStyle(color: AppColors.muted, fontSize: 12)),
                      ),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  void _togglePlay() {
    final c = _controllers[current];
    if (c == null) return;
    c.value.isPlaying ? c.pause() : c.play();
    setState(() {});
  }

  void _prevPage() {
    if (current > 0) _pc.previousPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOutCubic);
  }

  void _nextPage() {
    if (current < items.length - 1) _pc.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOutCubic);
  }

  Widget _circleButton(IconData icon, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .5), shape: BoxShape.circle),
          child: Icon(icon, size: 20),
        ),
      );

  Widget _page(int i) {
    final item = items[i];
    final c = _controllers[i];
    final ready = c != null && c.value.isInitialized;
    final likeCount = item.likes.isNotEmpty ? item.likes : _fakeCount(item.id, 3000);
    final commentCount = item.comments.isNotEmpty ? item.comments : _fakeCount('${item.id}c', 400);
    return GestureDetector(
      onDoubleTap: _like,
      child: ColoredBox(
        color: Colors.black,
        child: Center(
          child: AspectRatio(
            aspectRatio: 9 / 16,
            child: Stack(fit: StackFit.expand, children: [
        if (ready)
          GestureDetector(
            onTap: () {
              c.value.isPlaying ? c.pause() : c.play();
              setState(() {});
            },
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: c.value.size.width > 0 ? c.value.size.width : 1080,
                height: c.value.size.height > 0 ? c.value.size.height : 1920,
                child: VideoPlayer(c),
              ),
            ),
          )
        else if (_failed.contains(i))
          Stack(fit: StackFit.expand, children: [
            if (item.thumbnail.isNotEmpty) NetImage(item.thumbnail, fallback: Icons.play_circle_outline) else const ColoredBox(color: AppColors.surface),
            Container(color: Colors.black45),
            Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.error_outline, color: Colors.white70),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () {
                    setState(() => _failed.remove(i));
                    _ensure(i);
                  },
                  child: const Text('Retry'),
                ),
              ]),
            ),
          ])
        else
          // Buffering: keep the artwork visible under the ring instead of a
          // black hole, so the page never flashes empty.
          Stack(fit: StackFit.expand, children: [
            if (item.thumbnail.isNotEmpty)
              Opacity(opacity: .35, child: NetImage(item.thumbnail, fallback: Icons.play_circle_outline))
            else
              const ColoredBox(color: AppColors.surface),
            const Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
          ]),
        // Like animation
        if (_animKey == item.id)
          TweenAnimationBuilder<double>(
            key: UniqueKey(),
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 650),
            onEnd: () => setState(() => _animKey = null),
            builder: (_, v, __) {
              final scale = v < .3 ? v / .3 : (v < .7 ? 1.0 + (.7 - v) * .8 : 1.0 - (v - .7) * 2.2);
              return Center(
                child: Opacity(
                  opacity: (1 - v).clamp(0, 1),
                  child: Transform.scale(
                    scale: scale.clamp(0, 2),
                    child: Icon(
                      _animLike ? Icons.favorite : Icons.thumb_down,
                      size: 110,
                      color: _animLike ? AppColors.adult : AppColors.accent,
                      shadows: const [Shadow(color: Colors.black54, blurRadius: 18)],
                    ),
                  ),
                ),
              );
            },
          ),
        // Bottom gradient with info
        const Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.center, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xCC000000)], stops: [.55, 1]),
              ),
            ),
          ),
        ),
        Positioned(
          left: 14,
          right: 70,
          bottom: 18 + MediaQuery.viewPaddingOf(context).bottom,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            GestureDetector(
              onTap: () => _openChannel(item),
              child: Row(children: [
                Avatar(url: item.channelAvatar, name: item.channelName, radius: 17),
                const SizedBox(width: 9),
                Expanded(child: Text(item.channelName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5))),
                const Icon(Icons.chevron_right, size: 18, color: AppColors.muted),
              ]),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () => setState(() => _captionOpen = !_captionOpen),
              child: Text(item.title, maxLines: _captionOpen ? 8 : 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.3)),
            ),
            const SizedBox(height: 6),
            Row(children: [
              const Icon(Icons.music_note, size: 13, color: AppColors.muted),
              const SizedBox(width: 5),
              Expanded(child: Text(item.channelName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 11.5))),
            ]),
          ]),
        ),
        Positioned(
          right: 12,
          bottom: 26 + MediaQuery.viewPaddingOf(context).bottom,
          child: Column(children: [
            _actionButton(
              icon: liked.contains(item.id) ? Icons.favorite : Icons.favorite_border,
              color: liked.contains(item.id) ? AppColors.adult : Colors.white,
              label: likeCount,
              onTap: _like,
            ),
            const SizedBox(height: 18),
            _actionButton(
              icon: disliked.contains(item.id) ? Icons.thumb_down : Icons.thumb_down_outlined,
              color: disliked.contains(item.id) ? AppColors.accent : Colors.white,
              label: 'Dislike',
              onTap: _dislike,
            ),
            const SizedBox(height: 18),
            _actionButton(
              icon: Icons.chat_bubble_outline_rounded,
              color: Colors.white,
              label: commentCount,
              onTap: () => _openComments(item),
            ),
            const SizedBox(height: 18),
            _actionButton(
              icon: Icons.share_outlined,
              color: Colors.white,
              label: 'Share',
              onTap: () => _shareCurrent(item),
            ),
            const SizedBox(height: 18),
            _actionButton(
              icon: context.watch<AppState>().inWatchlist(item.id.isEmpty ? item.title : item.id)
                  ? Icons.bookmark
                  : Icons.bookmark_border_rounded,
              color: Colors.white,
              label: 'Save',
              onTap: () => _saveCurrent(item),
            ),
            const SizedBox(height: 18),
            _actionButton(
              icon: Icons.more_horiz_rounded,
              color: Colors.white,
              label: 'More',
              onTap: () => _moreCurrent(item),
            ),
          ]),
        ),
        if (ready)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: c,
              builder: (_, v, __) => v.duration > Duration.zero
                  ? LinearProgressIndicator(
                      value: (v.position.inMilliseconds / v.duration.inMilliseconds).clamp(0.0, 1.0),
                      minHeight: 2.5,
                      backgroundColor: Colors.white12,
                      color: Colors.white70,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
      ]),
          ),
        ),
      ),
    );
  }

  String _fakeCount(String id, int base) {
    final n = base + (id.hashCode.abs() % 90000);
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return '$n';
  }

  Widget _actionButton({required IconData icon, required Color color, required String label, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Column(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .4), shape: BoxShape.circle),
          child: Icon(icon, color: color, size: 23),
        ),
        const SizedBox(height: 3),
        Text(label, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}
