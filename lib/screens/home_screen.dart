import 'dart:async';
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
import '../services/playback_resolver.dart';
import '../services/pornhat.dart';
import '../services/provider_registry.dart';
import '../services/redgifs.dart';
import '../services/youtube.dart';
import '../services/youtube_account.dart';
import '../services/youtube_auth.dart';
import '../design/color.dart';
import '../design/tokens.dart';
import '../profiles/profile_scope.dart';
import '../widgets/common.dart' show EmptyState, HeroCarousel, SectionTitle, SkeletonHome;
import '../widgets/media_actions.dart';
import '../widgets/primitives/app_message.dart';
import '../widgets/primitives/app_sheet.dart';
import '../widgets/primitives/cards.dart';
import '../widgets/stream_picker.dart';
import 'channel_screen.dart';
import 'detail_screen.dart';
import 'player_screen.dart';
import 'shorts_screen.dart';
import '../watch/watch_page.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onOpenShorts;

  /// True while the shell's mini player is docked, so the floating provider
  /// pill is lifted above it instead of stacking underneath.
  final bool liftProviderButton;
  const HomeScreen({super.key, required this.onOpenShorts, this.liftProviderButton = false});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scroll = ScrollController();
  bool loading = true;
  List<MediaItem> hero = [];
  List<_RowData> rows = [];
  List<ShortItem> shorts = [];
  String? error;
  String? _notice;
  int _loadGeneration = 0;
  bool _warnedAboutExpired = false;
  bool _lastSignedIn = false;
  late final YoutubeAuth _auth;

  @override
  void initState() {
    super.initState();
    _auth = context.read<YoutubeAuth>();
    _lastSignedIn = YoutubeAccount.available;
    _auth.addListener(_onAuthChanged);
    _load();
  }

  /// The account button lives in the shell header now, so the feed reloads
  /// itself when sign-in state changes — but only for the profile whose
  /// feed actually uses the account (see ProfileCapabilities).
  void _onAuthChanged() {
    if (!mounted || !ProfileScope.specOf(context).capabilities.usesYoutubeAccount) return;
    final signedIn = YoutubeAccount.available;
    if (_lastSignedIn && !signedIn) {
      // Signing out must not leave the previous account's rows on screen.
      setState(() {
        hero = [];
        rows = [];
        shorts = [];
        loading = true;
      });
    }
    if (signedIn) _warnedAboutExpired = false;
    if (signedIn && _auth.sessionExpired && !_warnedAboutExpired) {
      _warnedAboutExpired = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showAppMessage(
          context,
          'YouTube session expired. Sign in again to see your account feed.',
          tone: AppMessageTone.error,
        );
      });
    }
    _lastSignedIn = signedIn;
    _load();
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    setState(() {
      loading = true;
      error = null;
      _notice = null;
    });
    final app = context.read<AppState>();
    final spec = ProfileScope.specOf(context);
    try {
      // An active CloudStream provider replaces the profile's built-in feed;
      // an empty answer (offline, provider broken) falls through to it.
      final registry = ProviderRegistry.instance;
      await registry.ensureLoaded();
      final extension = registry.activeProvider(spec.id);
      var usedExtension = false;
      if (extension != null) {
        final home = await registry.getHome(extension, 1);
        if (home.isEmpty) {
          final detail = registry.lastError;
          final builtIn = ProviderRegistry.defaultName(spec.id);
          final notice = detail != null && detail.isNotEmpty
              ? '${extension.apiName} could not load its home feed: $detail Showing $builtIn instead.'
              : 'Nothing came back from ${extension.apiName}. Showing $builtIn instead.';
          if (mounted && generation == _loadGeneration) setState(() => _notice = notice);
        }
        if (home.isNotEmpty) {
          usedExtension = true;
          final seen = <String>{};
          rows = [];
          for (final row in home) {
            final filtered = row.items.where((m) => seen.add(m.id) && !app.isHiddenItem(m.id)).toList();
            if (filtered.isNotEmpty) rows.add(_RowData(row.name, filtered));
          }
          hero = home.first.items.take(8).toList();
          shorts = [];
        }
      }
      if (!usedExtension) {
        switch (spec.contentSource) {
        case ContentSource.catalog:
          final entries = CastleService.rows.entries.toList();
          final lists = await Future.wait(entries.map((e) => CastleService.catalog(e.key)));
          hero = lists.isNotEmpty ? lists.first.take(6).toList() : [];
          final seen = hero.map((e) => e.id).toSet();
          rows = [];
          for (var i = 0; i < entries.length; i++) {
            final filtered = lists[i].where((m) => !seen.contains(m.id) && !app.isHiddenItem(m.id) && !app.isHiddenChannel(m.channelId)).toList();
            seen.addAll(filtered.map((m) => m.id));
            if (filtered.isNotEmpty) rows.add(_RowData(entries[i].value, filtered, entries[i].key));
          }
          shorts = [];
        case ContentSource.youtube:
          await _loadYoutube(app, generation);
        case ContentSource.adult:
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
            if (filtered.isNotEmpty) rows.add(_RowData(entries[i].value, filtered, entries[i].key));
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
      }
    } catch (e) {
      error = e.toString();
    }
    if (mounted && generation == _loadGeneration) setState(() => loading = false);
  }

  /// Loads YouTube progressively: cached hero, lanes and shorts paint first,
  /// then each part is refreshed in place as soon as its query returns.
  Future<void> _loadYoutube(AppState app, int generation) async {
    // Show the last successful feed immediately, then refresh it.
    final cached = await _readYoutubeCache();
    if (cached != null && mounted && generation == _loadGeneration) {
      setState(() {
        hero = cached.hero;
        rows = cached.rows;
        if (cached.shorts.isNotEmpty) shorts = cached.shorts;
        loading = false;
      });
    }
    // Shorts load in parallel with the feed (they used to be the very last
    // await, which is why the row appeared long after the rest).
    final shortsFuture = YoutubeService.shortsFeed()
        .timeout(const Duration(seconds: 20))
        .then<List<ShortItem>>((value) => value)
        .catchError((_) => <ShortItem>[]);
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
      // An empty answer on a signed-in request is either a failed fetch or an
      // expired session. Verify before dropping what is already on screen; an
      // expired result notifies this screen, which reloads with the fallback.
      if (trending.isEmpty && subscriptions.isEmpty && !_auth.sessionExpired) {
        await _auth.checkSession();
      }
    }
    // Signed in: the account feed is the only feed; the default one is only a
    // fallback when the session is missing or expired, or when there is no
    // cached feed to hold the page.
    final hasCachedFeed = cached != null && (cached.hero.isNotEmpty || cached.rows.isNotEmpty);
    if (trending.isEmpty && (!signedIn || _auth.sessionExpired || !hasCachedFeed)) {
      try {
        trending = await YoutubeService.trending();
      } catch (_) {}
    }
    if (!mounted || generation != _loadGeneration) return;
    final seen = <String>{};
    final heroItems = trending.take(8).toList();
    seen.addAll(heroItems.map((e) => e.id));
    // Keep the cached lanes, hero and shorts on screen while the fresh data
    // replaces them, so the page never blanks and reloads. An empty answer
    // never wipes a feed that is already painted.
    setState(() {
      if (heroItems.isNotEmpty) {
        hero = heroItems;
      } else if (hero.isEmpty && rows.isNotEmpty) {
        hero = rows.first.items.take(8).toList();
      }
      loading = false;
    });

    if (subscriptions.isNotEmpty) {
      setState(() => rows = _replaceRow(rows, 'Subscriptions', subscriptions));
    }

    // Load in small batches to avoid freezing low-end/TV devices.
    final categories = <MapEntry<String, String>>[
      const MapEntry('Music', 'music videos'),
      const MapEntry('Gaming', 'gaming'),
      const MapEntry('Comedy', 'comedy'),
      const MapEntry('News', 'news today'),
    ];
    for (var i = 0; signedIn ? false : i < categories.length; i += 2) {
      if (!mounted || generation != _loadGeneration) return;
      final batch = categories.skip(i).take(2).toList();
      final results = await Future.wait(batch.map((entry) async {
        try {
          final list = await YoutubeService.search(entry.value, withChannelAvatars: false).timeout(const Duration(seconds: 20));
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
        setState(() {
          var merged = rows;
          for (final row in next) {
            merged = _replaceRow(merged, row.title, row.items);
          }
          rows = merged;
        });
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }

    if (signedIn && trending.isNotEmpty) {
      if (!mounted || generation != _loadGeneration) return;
      final rest = trending.where((m) => !seen.contains(m.id)).toList();
      final chunks = _chunk(rest, 12, ['Recommended', 'More for you', 'Because you watched']);
      setState(() {
        var merged = rows;
        for (final row in chunks) {
          merged = _replaceRow(merged, row.title, row.items);
        }
        rows = merged;
      });
    }

    // Persist after the first successful parts so a failure later in the load
    // (shorts, ranking) cannot throw the refreshed feed away.
    if (hero.isNotEmpty || rows.isNotEmpty) {
      unawaited(_saveYoutubeCache(hero, rows, shorts));
    }

    final shortsList = await shortsFuture;
    if (!mounted || generation != _loadGeneration) return;
    if (shortsList.isNotEmpty) setState(() => shorts = shortsList.take(10).toList());

    final ranked = await _rankRows('youtube', rows);
    if (mounted && generation == _loadGeneration) {
      setState(() => rows = ranked);
      _saveYoutubeCache(hero, ranked, shorts);
    }
  }

  /// Replaces a lane by title in place, or prepends it when it is new, so a
  /// refresh updates lanes instead of duplicating them.
  List<_RowData> _replaceRow(List<_RowData> input, String title, List<MediaItem> items) {
    final out = [...input];
    final i = out.indexWhere((r) => r.title == title);
    if (i >= 0) {
      out[i] = _RowData(title, items, out[i].source);
    } else {
      out.insert(0, _RowData(title, items));
    }
    return out;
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

  Future<_YoutubeCache?> _readYoutubeCache() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString('yt_home_cache');
      if (raw == null || raw.isEmpty) return null;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final savedAt = DateTime.tryParse(data['savedAt'] as String? ?? '');
      // Very old feeds are dropped: rows and hero art point at content that
      // has likely rolled over. Anything else stays until a refresh succeeds.
      if (savedAt != null && DateTime.now().difference(savedAt).inDays > 30) return null;
      final hero = (data['hero'] as List? ?? const []).map((e) => _mediaFromJson(e as Map<String, dynamic>)).toList();
      final rows = (data['rows'] as List? ?? const []).map((e) {
        final m = e as Map<String, dynamic>;
        return _RowData(m['title'] as String? ?? '', (m['items'] as List? ?? const []).map((x) => _mediaFromJson(x as Map<String, dynamic>)).toList());
      }).toList();
      final shorts = (data['shorts'] as List? ?? const []).map((e) => _shortFromJson(e as Map<String, dynamic>)).toList();
      if (hero.isEmpty && rows.isEmpty && shorts.isEmpty) return null;
      return _YoutubeCache(hero, rows, shorts, savedAt);
    } catch (_) {
      return null;
    }
  }

  /// Shorts metadata for the cache. The stream URL is deliberately dropped:
  /// googlevideo links expire, and the player re-resolves them when opened.
  Map<String, dynamic> _shortJson(ShortItem s) => {
        'id': s.id,
        'title': s.title,
        'thumbnail': s.thumbnail,
        'channel': s.channelName,
        'channelAvatar': s.channelAvatar,
        'channelId': s.channelId,
        'views': s.views,
        'likes': s.likes,
        'comments': s.comments,
      };

  ShortItem _shortFromJson(Map<String, dynamic> j) => ShortItem(
        id: j['id'] as String? ?? '',
        title: j['title'] as String? ?? '',
        thumbnail: j['thumbnail'] as String? ?? '',
        channelName: j['channel'] as String? ?? '',
        channelAvatar: j['channelAvatar'] as String? ?? '',
        channelId: j['channelId'] as String? ?? '',
        views: j['views'] as String? ?? '',
        likes: j['likes'] as String? ?? '',
        comments: j['comments'] as String? ?? '',
      );

  Future<void> _saveYoutubeCache(List<MediaItem> heroItems, List<_RowData> rowItems, List<ShortItem> shortsItems) async {
    if (heroItems.isEmpty && rowItems.isEmpty && shortsItems.isEmpty) return;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString('yt_home_cache', jsonEncode({
        'savedAt': DateTime.now().toIso8601String(),
        'hero': heroItems.map(_mediaJson).toList(),
        'rows': [for (final r in rowItems.take(8)) {'title': r.title, 'items': r.items.take(20).map(_mediaJson).toList()}],
        'shorts': shortsItems.take(10).map(_shortJson).toList(),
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
    final spec = ProfileScope.of(context);
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _load,
          child: SafeArea(
            bottom: false,
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.only(top: 4, bottom: 120),
              children: [
                if (loading) const SkeletonHome()
                else if (error != null)
                  EmptyState(message: 'Could not load content.\n$error', onRetry: _load)
                else ...[
                  if (_notice != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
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
                  if (hero.isNotEmpty) HeroCarousel(items: hero, style: spec.heroStyle, onTap: _openMedia, onPlay: _openMedia),
                  ..._lanes(spec),
                  if (hero.isEmpty && rows.isEmpty)
                    EmptyState(message: _notice ?? 'Nothing loaded yet.', icon: Icons.inbox_outlined, onRetry: _load),
                ],
              ],
            ),
          ),
        ),
        // Active content provider, above the floating dock.
        Positioned(
          right: 16,
          // Lift the pill above the mini player when one is docked, so the
          // two never stack on top of each other.
          bottom: 96 + (widget.liftProviderButton ? 76 : 0) + MediaQuery.viewPaddingOf(context).bottom,
          child: _providerButton(spec),
        ),
      ],
    );
  }

  /// Pill showing the active provider; tapping lists the built-in scraper
  /// plus every loaded extension provider for this profile.
  Widget _providerButton(ProfileSpec spec) {
    final registry = ProviderRegistry.instance;
    return AnimatedBuilder(
      animation: registry,
      builder: (context, _) {
        final isExtension = registry.activeProvider(spec.id) != null;
        final scheme = Theme.of(context).colorScheme;
        return Material(
          color: scheme.secondaryContainer,
          elevation: 3,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => _pickProvider(spec),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(isExtension ? Icons.extension_rounded : Icons.play_circle_outline_rounded, size: 18, color: scheme.onSecondaryContainer),
                const SizedBox(width: 6),
                Text(registry.activeName(spec.id), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: scheme.onSecondaryContainer)),
              ]),
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickProvider(ProfileSpec spec) async {
    final registry = ProviderRegistry.instance;
    await registry.ensureLoaded();
    if (!mounted) return;
    final options = registry.optionsFor(spec.id);
    final active = registry.activeProvider(spec.id)?.apiName ?? '';
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Text('Content provider', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Extensions load from Settings → Extensions. Without one the profile keeps its built-in source.',
                style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant, fontSize: 11.5, height: 1.4)),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final option in options)
                  ListTile(
                    leading: Icon(option.isExtension ? Icons.extension_rounded : Icons.movie_outlined),
                    title: Text(option.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: option.subtitle.isEmpty ? null : Text(option.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                    trailing: option.id == active ? const Icon(Icons.check_circle_rounded) : null,
                    onTap: () => Navigator.pop(ctx, option.isExtension ? option.id : ''),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (selected == null) return;
    await registry.setActive(spec.id, selected.isEmpty ? null : selected);
    if (mounted) _load();
  }

  // ------------------------------------------------------------ spec lanes

  /// The lanes the spec declares for this profile, plus every row the spec
  /// does not know about (nothing is dropped), each with the spec's card
  /// style. The shorts lane appears where the spec says so.
  List<Widget> _lanes(ProfileSpec spec) {
    final w = <Widget>[..._progressLane(spec)];
    var rowCount = 0;
    var shortsShown = false;
    for (final row in rows) {
      w.add(SectionTitle(row.title, action: 'See all', onAction: () => _openRow(row)));
      w.add(_lane(row.items, style: _styleFor(spec, row)));
      rowCount++;
      if (rowCount % 2 == 0 && _showsShorts(spec)) {
        w.add(SectionTitle('Shorts', action: 'Open', onAction: _openShorts));
        w.add(_shortsRow(spec));
        shortsShown = true;
      }
    }
    // With two lanes the loop already showed shorts once; never twice.
    if (!shortsShown && rows.length < 3 && _showsShorts(spec)) {
      w.add(SectionTitle('Shorts', action: 'Open', onAction: _openShorts));
      w.add(_shortsRow(spec));
    }
    return w;
  }

  /// Continue Watching: the collection whose source is `progress`.
  List<Widget> _progressLane(ProfileSpec spec) {
    CollectionSpec? declared;
    for (final c in spec.homeCollections) {
      if (c.source == 'progress') {
        declared = c;
        break;
      }
    }
    if (declared == null) return const [];
    final entries = context.read<AppState>().progress.where((e) => !e.finished).take(declared.limit).toList();
    if (entries.isEmpty) return const [];
    return [
      SectionTitle(declared.title),
      SizedBox(
        height: 216,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          scrollDirection: Axis.horizontal,
          itemCount: entries.length,
          separatorBuilder: (_, _) => const SizedBox(width: Space.m),
          itemBuilder: (_, i) {
            final e = entries[i];
            final media = e.toMedia();
            return ContinueCard(
              item: media,
              progress: e.fraction,
              width: 250,
              onTap: () => _openProgress(e),
              onLongPress: () async {
                final changed = await showMediaActions(context, media, source: 'home');
                if (changed && mounted) _load();
              },
            );
          },
        ),
      ),
    ];
  }

  /// The card style the spec gives a row; rows the spec does not declare
  /// follow their content, so catalog rows keep posters and feeds get video
  /// cards without any `profile ==` branch.
  CardStyle _styleFor(ProfileSpec spec, _RowData row) {
    for (final c in spec.homeCollections) {
      if (c.source.isNotEmpty && c.source == row.source) return c.cardStyle;
      if (c.title == row.title) return c.cardStyle;
    }
    return row.items.isNotEmpty && row.items.first.isMovieLike ? CardStyle.poster : CardStyle.video;
  }

  /// Shorts only exist on profiles whose spec declares a shorts collection
  /// (Adult and YouTube do, Movies does not).
  bool _showsShorts(ProfileSpec spec) => shorts.isNotEmpty && _shortsCollection(spec) != null;

  CollectionSpec? _shortsCollection(ProfileSpec spec) {
    for (final c in spec.homeCollections) {
      if (c.cardStyle == CardStyle.short) return c;
    }
    return null;
  }

  /// One horizontal lane of the profile's card style.
  Widget _lane(List<MediaItem> items, {required CardStyle style}) {
    final poster = style == CardStyle.poster;
    return SizedBox(
      height: poster ? 250 : 212,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.m),
        itemBuilder: (_, i) {
          final item = items[i];
          if (poster) {
            return PosterCard(
              item: item,
              width: 130,
              onTap: () => _openMedia(item),
              onLongPress: () async {
                final changed = await showMediaActions(context, item, source: 'home');
                if (changed && mounted) _load();
              },
            );
          }
          return VideoCard(
            item: item,
            width: 250,
            onTap: () => _openMedia(item),
            onChannelTap: item.channelId.isNotEmpty ? () => _openChannel(item) : null,
            onLongPress: () async {
              final changed = await showMediaActions(context, item, source: 'home');
              if (changed && mounted) _load();
            },
          );
        },
      ),
    );
  }

  Widget _shortsRow(ProfileSpec spec) {
    final items = shorts.take(_shortsCollection(spec)?.limit ?? 10).toList();
    return SizedBox(
      height: 244,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.m),
        itemBuilder: (_, i) => ShortCard(item: items[i], width: 130, onTap: () => _openShortAt(spec, i), showViews: true),
      ),
    );
  }

  /// Tapping a short opens the tapped item. Profiles with a Shorts tab go to
  /// that tab; profiles without one (Adult) push the player directly with the
  /// lane seeded, so the item that was tapped is the one that plays.
  void _openShortAt(ProfileSpec spec, int index) {
    if (spec.showsShortsTab) {
      _openShorts();
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ShortsScreen(
          contextType: spec.shortsContext ?? 'youtube',
          seedItems: shorts,
          initialIndex: index,
        ),
      ),
    );
  }

  void _openRow(_RowData row) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => _RowListScreen(title: row.title, items: row.items)));
  }

  void _openShorts() => widget.onOpenShorts();

  /// Resumes a Continue Watching entry where it stopped.
  Future<void> _openProgress(WatchEntry e) async {
    final item = e.toMedia();
    final startAt = Duration(milliseconds: e.positionMs);
    if (!item.isMovieLike) {
      await _openMedia(item, startAt: startAt);
      return;
    }
    final episode = e.season > 0
        ? EpisodeItem(
            id: '${e.id}:${e.season}:${e.episode}',
            title: e.episodeTitle,
            season: e.season,
            episode: e.episode,
            data: e.episodeData,
          )
        : null;
    final nav = Navigator.of(context);
    final session = context.read<PlayerSession>();
    // The player opens immediately and shows its loading/error frame while
    // sources resolve, instead of a blind modal spinner.
    unawaited(session.start(
      item,
      episode: episode,
      startAt: startAt,
      recordHistory: false,
      loader: () => resolveStreams(item, episode: episode),
    ));
    nav.push(MaterialPageRoute(
      builder: (_) => PlayerScreen(
        series: item.type == 'series' ? item : null,
        currentEpisode: episode,
      ),
    ));
  }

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

  Future<void> _openAdultVideo(MediaItem m, {Duration? startAt}) async {
    StreamOption? picked;
    var all = const <StreamOption>[];
    await showAppSheet(
      context,
      builder: (ctx) => StreamPickerSheet(
        title: 'Select stream',
        loader: () => PornHatService.streams(m.id),
        onPick: (s, list) {
          picked = s;
          all = list;
          Navigator.pop(ctx);
        },
      ),
    );
    if (picked == null || !context.mounted) return;
    final choice = picked!;
    final options = all;
    final nav = Navigator.of(context);
    unawaited(context.read<PlayerSession>().start(
          m,
          startAt: startAt,
          loader: () async => [choice, ...options.where((o) => o.url != choice.url)],
        ));
    nav.push(MaterialPageRoute(builder: (_) => const PlayerScreen()));
  }

  Future<void> _openMedia(MediaItem m, {Duration? startAt}) async {
    if (m.isMovieLike || m.source.startsWith('ext:')) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(item: m)));
      return;
    }
    if (m.type == 'adult') {
      await _openAdultVideo(m, startAt: startAt);
      return;
    }
    // YouTube items open the Watch page (player + information + related);
    // the other profiles keep their existing detail/player routes until the
    // Watch page grows their sections.
    if (ProfileScope.specOf(context).contentSource == ContentSource.youtube) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPage(item: m)));
      return;
    }
    final nav = Navigator.of(context);
    final session = context.read<PlayerSession>();
    Future<List<StreamOption>> load() async {
      var options = <StreamOption>[];
      var url = m.streamUrl;
      if (url.isEmpty && m.id.isNotEmpty) {
        options = await YoutubeService.streamOptions(m.id);
        if (options.isNotEmpty) url = options.first.url;
      }
      if (url.isEmpty) return const [];
      final headers = url.contains('fikfap') || m.type == 'adult'
          ? {'Referer': 'https://fikfap.com/', 'Origin': 'https://fikfap.com'}
          : <String, String>{};
      return [
        StreamOption(url: url, label: 'Auto', headers: headers),
        ...options.where((o) => o.url != url),
      ];
    }

    unawaited(session.start(m, startAt: startAt, loader: load));
    nav.push(MaterialPageRoute(builder: (_) => const PlayerScreen()));
  }
}

class _RowData {
  final String title;
  final List<MediaItem> items;

  /// The data-layer key this row was fetched with (a catalog path, an
  /// account shelf, …) so the spec can match it to a [CollectionSpec].
  final String source;
  _RowData(this.title, this.items, [this.source = '']);
}

/// A previously saved YouTube home feed plus the moment it was written.
class _YoutubeCache {
  final List<MediaItem> hero;
  final List<_RowData> rows;
  final List<ShortItem> shorts;
  final DateTime? savedAt;
  const _YoutubeCache(this.hero, this.rows, this.shorts, this.savedAt);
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
