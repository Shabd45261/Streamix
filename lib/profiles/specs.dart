import 'package:flutter/material.dart';

import '../app_state.dart';
import '../design/color.dart';
import 'profile_spec.dart';

/// The three profile definitions. Only spec fields differ between them; the
/// shell, tokens, dock behaviour and primitives are shared.
abstract final class ProfileSpecs {
  static const movies = ProfileSpec(
    id: ProfileType.movies,
    displayName: 'Movies',
    avatarLetter: 'M',
    icon: Icons.movie_creation_outlined,
    accentSeed: AppColors.movies,
    tabs: [NavDestination.home, NavDestination.search, NavDestination.library, NavDestination.settings],
    searchHint: 'Search Movies…',
    contentSource: ContentSource.catalog,
    heroStyle: HeroStyle.posterBackdrop,
    heroCardStyle: CardStyle.poster,
    homeCollections: [
      CollectionSpec(id: 'continue', title: 'Continue Watching', cardStyle: CardStyle.continueWatching, source: 'progress', limit: 12),
      CollectionSpec(id: 'trending-movies', title: 'Trending Movies', source: 'movie/trending-movies'),
      CollectionSpec(id: 'trending-series', title: 'Trending Series', source: 'series/trending-series'),
      CollectionSpec(id: 'popular-movies', title: 'Popular Movies', source: 'movie/popular-movies'),
      CollectionSpec(id: 'popular-series', title: 'Popular Series', source: 'series/popular-series'),
    ],
    libraryTabs: [
      LibrarySectionSpec(id: 'continue', title: 'Continue', icon: Icons.play_circle_outline),
      LibrarySectionSpec(id: 'watchlist', title: 'Watchlist', icon: Icons.bookmark_border_rounded),
      LibrarySectionSpec(id: 'liked', title: 'Liked', icon: Icons.favorite_border_rounded),
      LibrarySectionSpec(id: 'history', title: 'History', icon: Icons.history_rounded),
    ],
    libraryLayout: LibraryLayout.progress,
    headerActions: [
      HeaderActionSpec(id: 'search', icon: Icons.search_rounded, tooltip: 'Search'),
      HeaderActionSpec(id: 'history', icon: Icons.history_rounded, tooltip: 'History'),
    ],
    capabilities: ProfileCapabilities(
      hasWatchLater: true,
      hasContinueWatching: true,
      hasEpisodes: true,
      hasPauseHistory: true,
    ),
    watch: WatchSpec(
      actions: [WatchAction.like, WatchAction.save, WatchAction.share, WatchAction.more],
      infoSections: [WatchInfoSection.episodes, WatchInfoSection.cast, WatchInfoSection.trailers, WatchInfoSection.collection, WatchInfoSection.facts, WatchInfoSection.moreLikeThis, WatchInfoSection.activity],
      relatedFilters: ['All', 'Related', 'For you', 'Unwatched'],
      episodesPanel: true,
      entityKind: WatchEntityKind.studio,
      entityLabel: 'Studio',
      player: PlayerSpec(skipMarkers: true, chapters: true, historyRespectsPause: true),
    ),
  );

  static const youtube = ProfileSpec(
    id: ProfileType.youtube,
    displayName: 'YouTube',
    avatarLetter: 'Y',
    icon: Icons.smart_display_outlined,
    accentSeed: AppColors.youtube,
    shortsContext: 'youtube',
    tabs: [NavDestination.home, NavDestination.shorts, NavDestination.search, NavDestination.library, NavDestination.settings],
    searchHint: 'Search YouTube…',
    contentSource: ContentSource.youtube,
    heroStyle: HeroStyle.videoThumbnail,
    heroCardStyle: CardStyle.video,
    homeCollections: [
      CollectionSpec(id: 'subscriptions', title: 'Subscriptions', cardStyle: CardStyle.video, source: 'account/subscriptions'),
      CollectionSpec(id: 'for-you', title: 'For You', cardStyle: CardStyle.video, source: 'account/home'),
      CollectionSpec(id: 'shorts', title: 'Shorts', cardStyle: CardStyle.short, source: 'shorts/feed', limit: 10),
      CollectionSpec(id: 'recommended', title: 'Recommended', cardStyle: CardStyle.video, source: 'youtube/trending'),
    ],
    libraryTabs: [
      LibrarySectionSpec(id: 'history', title: 'History', icon: Icons.history_rounded),
      LibrarySectionSpec(id: 'shorts-history', title: 'Shorts history', icon: Icons.slow_motion_video_rounded),
      LibrarySectionSpec(id: 'playlists', title: 'Playlists', icon: Icons.queue_music_rounded),
      LibrarySectionSpec(id: 'watch-later', title: 'Watch later', icon: Icons.watch_later_outlined),
      LibrarySectionSpec(id: 'liked', title: 'Liked videos', icon: Icons.thumb_up_outlined),
    ],
    libraryLayout: LibraryLayout.shelves,
    headerActions: [
      HeaderActionSpec(id: 'account', icon: Icons.account_circle_outlined, tooltip: 'YouTube account'),
      HeaderActionSpec(id: 'search', icon: Icons.search_rounded, tooltip: 'Search'),
    ],
    capabilities: ProfileCapabilities(
      hasShorts: true,
      hasWatchLater: true,
      hasPlaylists: true,
      hasContinueWatching: true,
      hasPauseHistory: true,
      usesYoutubeAccount: true,
    ),
    watch: WatchSpec(
      actions: [WatchAction.like, WatchAction.dislike, WatchAction.save, WatchAction.share, WatchAction.playlist, WatchAction.more],
      infoSections: [WatchInfoSection.chapters, WatchInfoSection.moreFromEntity, WatchInfoSection.shortsFromEntity, WatchInfoSection.inPlaylists, WatchInfoSection.facts, WatchInfoSection.activity],
      relatedFilters: ['All', 'From channel', 'Related', 'For you'],
      entityKind: WatchEntityKind.channel,
      entityLabel: 'Channel',
      showFollow: true,
      player: PlayerSpec(skipMarkers: true, chapters: true, shortsMode: true, historyRespectsPause: true),
    ),
  );

  static const adult = ProfileSpec(
    id: ProfileType.adult,
    displayName: 'Adult',
    avatarLetter: 'A',
    icon: Icons.local_fire_department_outlined,
    accentSeed: AppColors.adult,
    shortsContext: 'adult',
    // Shorts content exists for this profile but, per the design spec, it is
    // reached from Home/Library rather than a dedicated tab.
    tabs: [NavDestination.home, NavDestination.search, NavDestination.library, NavDestination.settings],
    searchHint: 'Search…',
    contentSource: ContentSource.adult,
    heroStyle: HeroStyle.posterBackdrop,
    heroCardStyle: CardStyle.poster,
    homeCollections: [
      CollectionSpec(id: 'continue', title: 'Continue Watching', cardStyle: CardStyle.continueWatching, source: 'progress', limit: 12),
      CollectionSpec(id: 'videos', title: 'Videos', source: 'adult/videos'),
      CollectionSpec(id: 'shorts', title: 'Shorts', cardStyle: CardStyle.short, source: 'adult/shorts', limit: 12),
    ],
    libraryTabs: [
      LibrarySectionSpec(id: 'continue', title: 'Continue', icon: Icons.play_circle_outline, privateByDefault: true),
      LibrarySectionSpec(id: 'watchlist', title: 'Watchlist', icon: Icons.bookmark_border_rounded, privateByDefault: true),
      LibrarySectionSpec(id: 'liked', title: 'Liked', icon: Icons.favorite_border_rounded, privateByDefault: true),
      LibrarySectionSpec(id: 'history', title: 'History', icon: Icons.history_rounded, privateByDefault: true),
    ],
    libraryLayout: LibraryLayout.private,
    headerActions: [
      HeaderActionSpec(id: 'search', icon: Icons.search_rounded, tooltip: 'Search'),
    ],
    capabilities: ProfileCapabilities(
      hasShorts: true,
      hasWatchLater: true,
      hasContinueWatching: true,
      hasPauseHistory: true,
    ),
    watch: WatchSpec(
      actions: [WatchAction.like, WatchAction.save, WatchAction.share, WatchAction.more],
      infoSections: [WatchInfoSection.facts, WatchInfoSection.moreLikeThis, WatchInfoSection.moreFromEntity, WatchInfoSection.activity],
      relatedFilters: ['All', 'Related', 'For you'],
      entityKind: WatchEntityKind.studio,
      entityLabel: 'Studio',
      player: PlayerSpec(historyRespectsPause: true, privacyDefaults: true),
    ),
  );

  static const all = [movies, youtube, adult];

  static ProfileSpec forType(ProfileType type) => switch (type) {
        ProfileType.movies => movies,
        ProfileType.youtube => youtube,
        ProfileType.adult => adult,
      };
}
