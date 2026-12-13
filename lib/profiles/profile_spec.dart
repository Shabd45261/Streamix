import 'package:flutter/material.dart';

import '../app_state.dart';

/// Destinations the shell can show. A profile's [ProfileSpec.tabs] decides
/// which ones exist and in what order (Shorts, for example, is YouTube-only).
enum NavDestination { home, shorts, search, library, settings }

/// How the hero card treats its artwork.
enum HeroStyle { posterBackdrop, videoThumbnail }

/// Card geometry per collection.
enum CardStyle { poster, video, short, continueWatching }

/// Which backend a profile's home feed and search query talk to. Screens
/// branch on this instead of on the profile id, so adding a profile means
/// adding a spec, not editing every screen.
enum ContentSource { catalog, youtube, adult }

/// How the Library arranges its sections.
enum LibraryLayout {
  /// Progress-first list with sort chips (Movies).
  progress,

  /// Horizontal history / playlist shelves (YouTube).
  shelves,

  /// Shelves whose artwork stays blurred until revealed (Adult).
  private,
}

/// The kind of shelf a collection renders as.
enum CollectionKind { hero, swimlane, ranked, spotlight, categories, bundles, updateDeck, recommended }

/// One home-screen shelf. [source] is a lane key the data layer resolves;
/// the spec never contains fetching logic.
@immutable
class CollectionSpec {
  final String id;
  final String title;
  final CollectionKind kind;
  final CardStyle cardStyle;
  final String source;
  final int limit;

  const CollectionSpec({
    required this.id,
    required this.title,
    this.kind = CollectionKind.swimlane,
    this.cardStyle = CardStyle.poster,
    this.source = '',
    this.limit = 20,
  });
}

/// One section in the Library.
@immutable
class LibrarySectionSpec {
  final String id;
  final String title;
  final IconData icon;

  /// Adult sections default to blurred artwork.
  final bool privateByDefault;

  const LibrarySectionSpec({
    required this.id,
    required this.title,
    required this.icon,
    this.privateByDefault = false,
  });
}

/// A button in a page header.
@immutable
class HeaderActionSpec {
  final String id;
  final IconData icon;
  final String tooltip;

  const HeaderActionSpec({required this.id, required this.icon, required this.tooltip});
}

/// What the Watch page offers under the player, per profile.
enum WatchAction { like, dislike, save, share, playlist, download, more }

/// Which profile-specific sections fill the space comments would take.
enum WatchInfoSection { episodes, cast, trailers, collection, facts, moreLikeThis, activity, chapters, moreFromEntity, shortsFromEntity, inPlaylists }

/// What the entity row under the title links to.
enum WatchEntityKind { channel, studio, collection }

/// Player behaviour a profile declares. The player itself reads these
/// instead of branching on the profile id.
@immutable
class PlayerSpec {
  final bool skipMarkers;
  final bool chapters;
  final bool shortsMode;
  final bool historyRespectsPause;
  final bool privacyDefaults;

  const PlayerSpec({
    this.skipMarkers = false,
    this.chapters = false,
    this.shortsMode = false,
    this.historyRespectsPause = false,
    this.privacyDefaults = false,
  });
}

/// The Watch page contract: actions, sections, filters and entity wording.
/// Screens read this instead of `if (profile == ...)`.
@immutable
class WatchSpec {
  final List<WatchAction> actions;
  final List<WatchInfoSection> infoSections;
  final List<String> relatedFilters;
  final bool episodesPanel;
  final WatchEntityKind entityKind;
  final String entityLabel;
  final bool autoplayDefault;
  final bool showFollow;
  final PlayerSpec player;

  const WatchSpec({
    required this.actions,
    required this.infoSections,
    required this.relatedFilters,
    this.episodesPanel = false,
    this.entityKind = WatchEntityKind.studio,
    this.entityLabel = 'Studio',
    this.autoplayDefault = true,
    this.showFollow = false,
    this.player = const PlayerSpec(),
  });
}

/// Feature flags a screen may ask about instead of branching on profile id.
@immutable
class ProfileCapabilities {
  final bool hasShorts;
  final bool hasWatchLater;
  final bool hasPlaylists;
  final bool hasContinueWatching;
  final bool hasEpisodes;
  final bool hasPauseHistory;

  /// True when this profile's home feed is personalised by the signed-in
  /// YouTube account, so screens may reload when auth state changes.
  final bool usesYoutubeAccount;

  const ProfileCapabilities({
    this.hasShorts = false,
    this.hasWatchLater = false,
    this.hasPlaylists = false,
    this.hasContinueWatching = false,
    this.hasEpisodes = false,
    this.hasPauseHistory = false,
    this.usesYoutubeAccount = false,
  });
}

/// Everything that differs between Movies, Adult and YouTube. The shell,
/// tokens and primitives are identical for all three; screens read this spec
/// instead of `if (profile == ...)`.
@immutable
class ProfileSpec {
  final ProfileType id;
  final String displayName;
  final String avatarLetter;

  /// Identity icon shown next to the wordmark in the shell header.
  final IconData icon;

  /// Drives the profile's tonal accent (dock selection, headers, chips).
  final Color accentSeed;

  /// Short-video backend for [NavDestination.shorts]; null when the profile
  /// has no Shorts tab at all.
  final String? shortsContext;

  final List<NavDestination> tabs;
  final String searchHint;

  /// Backend for the home feed and the search query.
  final ContentSource contentSource;

  /// Which home collections exist, in what order and with which card style.
  final List<CollectionSpec> homeCollections;
  final HeroStyle heroStyle;
  final CardStyle heroCardStyle;
  final List<LibrarySectionSpec> libraryTabs;
  final LibraryLayout libraryLayout;
  final List<HeaderActionSpec> headerActions;
  final ProfileCapabilities capabilities;
  final WatchSpec watch;

  const ProfileSpec({
    required this.id,
    required this.displayName,
    required this.avatarLetter,
    required this.icon,
    required this.accentSeed,
    this.shortsContext,
    required this.tabs,
    required this.searchHint,
    required this.contentSource,
    required this.homeCollections,
    required this.heroStyle,
    required this.heroCardStyle,
    required this.libraryTabs,
    required this.libraryLayout,
    required this.headerActions,
    required this.capabilities,
    required this.watch,
  });

  bool get showsShortsTab => tabs.contains(NavDestination.shorts);

  int indexOf(NavDestination destination) => tabs.indexOf(destination);
}
