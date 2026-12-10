import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_state.dart';
import '../models.dart';
import '../player_session.dart';
import '../services/castle.dart';
import '../services/feed_engine.dart';
import '../services/fikfap.dart';
import '../services/pornhat.dart';
import '../services/redgifs.dart';
import '../services/youtube.dart';
import '../services/youtube_account.dart';
import '../services/youtube_auth.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/media_actions.dart';
import '../widgets/profile_switcher.dart';
import '../widgets/stream_picker.dart';
import 'channel_screen.dart';
import 'detail_screen.dart';
import 'player_screen.dart';
import 'youtube_signin_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenShorts;
  const HomeScreen({super.key, required this.onOpenSettings, required this.onOpenSearch, required this.onOpenShorts});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scroll = ScrollController();
  bool loading = true;
  bool collapsed = false;
  List<MediaItem> hero = [];
  List<_RowData> rows = [];
  List<ShortItem> shorts = [];
  String? error;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final c = _scroll.offset > 40;
      if (c != collapsed) setState(() => collapsed = c);
    });
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    setState(() {
      loading = true;
      error = null;
    });
    final app = context.read<AppState>();
    final profile = app.profile;
    try {
      if (profile == ProfileType.movies) {
        final entries = CastleService.rows.entries.toList();
        final lists = await Future.wait(entries.map((e) => CastleService.catalog(e.key)));
        hero = lists.isNotEmpty ? lists.first.take(6).toList() : [];
        final seen = hero.map((e) => e.id).toSet();
        rows = [];
        for (var i = 0; i < entries.length; i++) {
          final filtered = lists[i].where((m) => !seen.contains(m.id) && !app.isHiddenItem(m.id) && !app.isHiddenChannel(m.channelId)).toList();
          seen.addAll(filtered.map((m) => m.id));
          if (filtered.isNotEmpty) rows.add(_RowData(entries[i].value, filtered));
        }
        shorts = [];
      } else if (profile == ProfileType.youtube) {
        await _loadYoutube(app, generation);
      } else {
        // Shorts feed (FikFap, with RedGifs fallback).
        var feed = await FikfapService.feed(amount: 50);
        if (feed.isEmpty) feed = await RedgifsService.feed();
        shorts = feed;
        final shortsMedia = feed
            .map((s) => MediaItem(
                  id: s.id,
                  title: s.title,
                  poster: s.thumbnail,
                  backdrop: s.thumbnail,
                  type: 'short',
                  subtitle: s.channelName,
                  channelName: s.channelName,
                  channelAvatar: s.channelAvatar,
                  channelId: s.channelId,
                  streamUrl: s.streamUrl,
                  duration: s.views,
                ))
            .toList();
        // Normal videos: PornHat (same primary source as the old Kotlin app).
        final entries = PornHatService.rows.entries.take(6).toList();
        final lists = await Future.wait(entries.map((e) => PornHatService.list(e.key)));
        rows = [];
        final seenNormal = <String>{};
        for (var i = 0; i < entries.length; i++) {
          final filtered = lists[i].where((m) => seenNormal.add(m.id) && !app.isHiddenItem(m.id) && !app.isHiddenChannel(m.channelId)).toList();
          if (filtered.isNotEmpty) rows.add(_RowData(entries[i].value, filtered));
        }
        if (rows.isEmpty) rows = _chunk(shortsMedia, 10, ['New', 'Trending', 'Popular', 'More', 'For You']);
        rows = await _rankRows('adult', rows);
        // Hero: mix from across rows so it doesn't duplicate a single row.
        final heroSeen = <String>{};
        final heroMixed = <MediaItem>[];
        for (final row in rows) {
          for (final m in row.items) {
            if (heroSeen.add(m.id)) {
              heroMixed.add(m);
              break;
            }
          }
        }
        for (final row in rows) {
          for (final m in row.items) {
            if (heroSeen.add(m.id)) heroMixed.add(m);
            if (heroMixed.length >= 10) break;
          }
          if (heroMixed.length >= 10) break;
        }
        hero = heroMixed.isNotEmpty ? heroMixed.take(8).toList() : (rows.isNotEmpty ? rows.first.items.take(8).toList() : shortsMedia.take(8).toList());
      }
    } catch (e) {
      error = e.toString();
    }
    if (mounted && generation == _loadGeneration) setState(() => loading = false);
  }

  /// Loads YouTube progressively: the hero appears after the first search,
  /// then each shelf is appended as soon as its query returns.
  Future<void> _loadYoutube(AppState app, int generation) async {
    // Show the last successful feed immediately, then refresh it.
    final cached = await _readYoutubeCache();
    if (cached != null && mounted && generation == _loadGeneration) {
      setState(() {
        hero = cached.$1;
        rows = cached.$2;
        loading = false;
      });
    }
    final signedIn = YoutubeAccount.available;
    var trending = <MediaItem>[];
    var subscriptions = <MediaItem>[];
    if (signedIn) {
      try {
        final results = await Future.wait([
          YoutubeAccount.home().timeout(const Duration(seconds: 20)),
          YoutubeAccount.subscriptions().timeout(const Duration(seconds: 20)),
        ]);
        trending = results[0];
        subscriptions = results[1];
      } catch (_) {}
    }
    if (trending.isEmpty) trending = await YoutubeService.trending();
    if (!mounted || generation != _loadGeneration) return;
    final seen = <String>{};
    final heroItems = trending.take(8).toList();
    seen.addAll(heroItems.map((e) => e.id));
    setState(() {
      hero = heroItems;
      rows = [];
      shorts = [];
      loading = false;
    });

    if (subscriptions.isNotEmpty) {
      setState(() => rows = [_RowData('Subscriptions', subscriptions)]);
    }

    // Load in small batches to avoid freezing low-end/TV devices.
    final categories = <MapEntry<String, String>>[
      const MapEntry('Music', 'music videos'),
      const MapEntry('Gaming', 'gaming'),
      const MapEntry('Tech', 'technology'),
      const MapEntry('Comedy', 'comedy'),
      const MapEntry('News', 'news today'),
      const MapEntry('Sports', 'sports highlights'),
    ];
    for (var i = 0; signedIn ? false : i < categories.length; i += 2) {
      if (!mounted || generation != _loadGeneration) return;
      final batch = categories.skip(i).take(2).toList();
      final results = await Future.wait(batch.map((entry) async {
        try {
          final list = await YoutubeService.search(entry.value).timeout(const Duration(seconds: 20));
          return MapEntry(entry.key, list);
        } catch (_) {
          return MapEntry(entry.key, const <MediaItem>[]);
        }
      }));
      if (!mounted || generation != _loadGeneration) return;
      final next = <_RowData>[];
      for (final r in results) {
        final filtered = r.value
            .where((m) => !seen.contains(m.id) && !app.isHiddenItem(m.id) && !app.isHiddenChannel(m.channelId))
            .toList();
        if (filtered.isEmpty) continue;
        seen.addAll(filtered.map((m) => m.id));
        next.add(_RowData(r.key, filtered));
      }
      if (next.isNotEmpty) {
        setState(() => rows = [...rows, ...next]);
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }

    if (signedIn && trending.isNotEmpty) {
      if (!mounted || generation != _loadGeneration) return;
      final rest = trending.where((m) => !seen.contains(m.id)).toList();
      setState(() => rows = [...rows, ..._chunk(rest, 12, ['Recommended', 'More for you', 'Because you watched'])]);
    }

    try {
      final shortsList = await YoutubeService.shortsFeed().timeout(const Duration(seconds: 20));
      if (!mounted || generation != _loadGeneration) return;
      if (shortsList.isNotEmpty) setState(() => shorts = shortsList.take(10).toList());
    } catch (_) {}

    if (!mounted || generation != _loadGeneration) return;
    final ranked = await _rankRows('youtube', rows);
    if (mounted && generation == _loadGeneration) {
      setState(() => rows = ranked);
      _saveYoutubeCache(hero, ranked);
    }
  }

  Map<String, dynamic> _mediaJson(MediaItem m) => {
        'id': m.id, 'title': m.title, 'poster': m.poster, 'type': m.type,
        'subtitle': m.subtitle, 'channel': m.channelName, 'channelId': m.channelId,
        'views': m.views, 'uploaded': m.uploaded, 'duration': m.duration,
      };

  MediaItem _mediaFromJson(Map<String, dynamic> j) => MediaItem(
        id: j['id'] as String? ?? '',
        title: j['title'] as String? ?? '',
        poster: j['poster'] as String? ?? '',
        type: j['type'] as String? ?? 'youtube',
        subtitle: j['subtitle'] as String? ?? '',
        channelName: j['channel'] as String? ?? '',
        channelId: j['channelId'] as String? ?? '',
        views: j['views'] as String? ?? '',
        uploaded: j['uploaded'] as String? ?? '',
        duration: j['duration'] as String? ?? '',
      );

  Future<(List<MediaItem>, List<_RowData>)?> _readYoutubeCache() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString('yt_home_cache');
      if (raw == null || raw.isEmpty) return null;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final hero = (data['hero'] as List? ?? const []).map((e) => _mediaFromJson(e as Map<String, dynamic>)).toList();
      final rows = (data['rows'] as List? ?? const []).map((e) {
        final m = e as Map<String, dynamic>;
        return _RowData(m['title'] as String? ?? '', (m['items'] as List? ?? const []).map((x) => _mediaFromJson(x as Map<String, dynamic>)).toList());
      }).toList();
      if (hero.isEmpty && rows.isEmpty) return null;
      return (hero, rows);
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveYoutubeCache(List<MediaItem> heroItems, List<_RowData> rowItems) async {
    if (heroItems.isEmpty && rowItems.isEmpty) return;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString('yt_home_cache', jsonEncode({
        'hero': heroItems.map(_mediaJson).toList(),
        'rows': [for (final r in rowItems.take(8)) {'title': r.title, 'items': r.items.take(20).map(_mediaJson).toList()}],
      }));
    } catch (_) {}
  }

  /// Personalises rows with the on-device learning feed.
  Future<List<_RowData>> _rankRows(String profileKey, List<_RowData> input) async {
    await FeedEngine.instance.ensureLoaded();
    final ranked = input
        .map((r) => _RowData(r.title, FeedEngine.instance.rankMedia(profileKey, r.items)))
        .toList();
    if (FeedEngine.instance.hasHistory(profileKey)) {
      final seen = <String>{};
      final all = ranked.expand((r) => r.items).where((m) => seen.add(m.id)).toList();
      final forYou = FeedEngine.instance.rankMedia(profileKey, all).take(18).toList();
      if (forYou.isNotEmpty) ranked.insert(0, _RowData('For You', forYou));
    }
    return ranked;
  }

  List<_RowData> _chunk(List<MediaItem> all, int size, List<String> names) {
    final out = <_RowData>[];
    for (var i = 0; i < all.length && out.length < names.length; i += size) {
      final part = all.skip(i).take(size).toList();
      if (part.isNotEmpty) out.add(_RowData(names[out.length], part));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<AppState>().profile;
    return RefreshIndicator(
      onRefresh: _load,
      child: SafeArea(
        bottom: false,
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.only(bottom: 120),
          children: [
            _header(profile),
            if (loading) const SkeletonHome()
            else if (error != null)
              EmptyState(message: 'Could not load content.\n$error', onRetry: _load)
            else ...[
              if (hero.isNotEmpty) HeroCarousel(items: hero, onTap: _openMedia, onPlay: _openMedia),
              if (profile == ProfileType.movies) ..._moviesLayout(profile) else ..._feedLayout(profile),
              if (hero.isEmpty && rows.isEmpty) EmptyState(message: 'Nothing loaded. Pull to refresh.', onRetry: _load),
            ],
          ],
        ),
      ),
    );
  }

  Widget _youtubeAccountButton() {
    final auth = context.watch<YoutubeAuth>();
    return IconButton(
      tooltip: auth.signedIn ? 'YouTube account' : 'Sign in to YouTube',
      icon: Icon(auth.signedIn ? Icons.account_circle_rounded : Icons.account_circle_outlined),
      onPressed: () async {
        if (!auth.signedIn) {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const YoutubeSignInScreen()));
        } else {
          await showModalBottomSheet<void>(
            context: context,
            builder: (sheetContext) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.account_circle_rounded, size: 56),
                  const SizedBox(height: 8),
                  const Text('Signed in to YouTube', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  const Text('Recommendations, subscriptions and history use your account.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  const SizedBox(height: 16),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      Navigator.of(sheetContext).pop();
                      await auth.signOut();
                    },
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Sign out'),
                  ),
                ]),
              ),
            ),
          );
        }
        if (mounted) _load();
      },
    );
  }

  Widget _header(ProfileType profile) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(children: [
        const ProfileSwitcher(),
        const SizedBox(width: 10),
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            child: collapsed
                ? const SizedBox.shrink()
                : const Text('STREAMIX', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 2)),
          ),
          Row(children: [
            Icon(
              switch (profile) {
                ProfileType.movies => Icons.movie_creation_outlined,
                ProfileType.adult => Icons.local_fire_department_outlined,
                ProfileType.youtube => Icons.smart_display_outlined,
              },
              size: 12,
              color: AppColors.muted,
            ),
            const SizedBox(width: 4),
            Text(profile.label, style: const TextStyle(fontSize: 10.5, color: AppColors.muted, letterSpacing: .4)),
          ]),
        ]),
        const Spacer(),
        if (profile == ProfileType.youtube) _youtubeAccountButton(),
        IconButton(tooltip: 'Shorts', icon: const Icon(Icons.slideshow_rounded), onPressed: widget.onOpenShorts),
        IconButton(icon: const Icon(Icons.search_rounded), onPressed: widget.onOpenSearch),
      ]),
    );
  }

  List<Widget> _moviesLayout(ProfileType profile) {
    final w = <Widget>[];
    for (final row in rows) {
      w.add(SectionTitle(row.title, action: 'See all', onAction: () => _openRow(row)));
      w.add(_videoRow(row.items, posterCards: true));
    }
    return w;
  }

  List<Widget> _feedLayout(ProfileType profile) {
    final w = <Widget>[];
    var rowCount = 0;
    for (final row in rows) {
      w.add(SectionTitle(row.title, action: 'See all', onAction: () => _openRow(row)));
      w.add(_videoRow(row.items));
      rowCount++;
      if (rowCount % 2 == 0 && shorts.isNotEmpty) {
        w.add(SectionTitle('Shorts', action: 'Open', onAction: _openShorts));
        w.add(_shortsRow());
      }
    }
    if (shorts.isNotEmpty && rows.length < 3) {
      w.add(SectionTitle('Shorts', action: 'Open', onAction: _openShorts));
      w.add(_shortsRow());
    }
    return w;
  }

  Widget _videoRow(List<MediaItem> items, {bool posterCards = false}) {
    return SizedBox(
      height: posterCards ? 260 : 200,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) => VideoCard(
          item: items[i],
          width: posterCards ? 130 : 250,
          onTap: () => _openMedia(items[i]),
          onChannelTap: items[i].channelId.isNotEmpty ? () => _openChannel(items[i]) : null,
          onLongPress: () async {
            final changed = await showMediaActions(context, items[i], source: 'home');
            if (changed && mounted) _load();
          },
        ),
      ),
    );
  }

  Widget _shortsRow() {
    return SizedBox(
      height: 220,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: shorts.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) => ShortCard(item: shorts[i], onTap: _openShorts, showViews: true),
      ),
    );
  }

  void _openRow(_RowData row) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => _RowListScreen(title: row.title, items: row.items)));
  }

  void _openShorts() => widget.onOpenShorts();

  void _openChannel(MediaItem m) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChannelScreen(
          channelId: m.channelId,
          channelName: m.channelName,
          channelAvatar: m.channelAvatar,
          source: 'youtube',
        ),
      ),
    );
  }

  Future<void> _openAdultVideo(MediaItem m) async {
    showDialog(context: context, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));
    final streams = await PornHatService.streams(m.id);
    if (context.mounted) Navigator.pop(context);
    if (streams.isEmpty) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No playable stream found for this video.')));
      return;
    }
    if (!context.mounted) return;
    StreamOption? picked;
    await showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StreamPickerSheet(
        title: 'Select stream',
        direct: streams,
        onPick: (s, all) {
          picked = s;
          Navigator.pop(ctx);
        },
      ),
    );
    if (picked == null || !context.mounted) return;
    final choice = picked!;
    await context.read<PlayerSession>().open(m, choice.url, headers: choice.headers, qualities: streams);
    if (context.mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => const PlayerScreen()));
  }

  Future<void> _openMedia(MediaItem m) async {
    if (m.isMovieLike) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(item: m)));
      return;
    }
    if (m.type == 'adult') {
      await _openAdultVideo(m);
      return;
    }
    showDialog(context: context, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));
    List<StreamOption> options = [];
    var url = m.streamUrl;
    if (url.isEmpty && m.id.isNotEmpty) {
      options = await YoutubeService.streamOptions(m.id);
      if (options.isNotEmpty) url = options.first.url;
    }
    if (context.mounted) Navigator.pop(context);
    if (url.isEmpty) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No playable stream found.')));
      return;
    }
    if (!context.mounted) return;
    final headers = url.contains('fikfap') || m.type == 'adult'
        ? {'Referer': 'https://fikfap.com/', 'Origin': 'https://fikfap.com'}
        : <String, String>{};
    await context.read<PlayerSession>().open(m, url, headers: headers, qualities: options);
    if (context.mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => const PlayerScreen()));
  }
}

class _RowData {
  final String title;
  final List<MediaItem> items;
  _RowData(this.title, this.items);
}

class _RowListScreen extends StatelessWidget {
  final String title;
  final List<MediaItem> items;
  const _RowListScreen({required this.title, required this.items});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          childAspectRatio: 2 / 3.65,
          mainAxisSpacing: 14,
          crossAxisSpacing: 10,
        ),
        itemCount: items.length,
        itemBuilder: (_, i) => VideoCard(
          item: items[i],
          width: double.infinity,
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(item: items[i]))),
        ),
      ),
    );
  }
}
