import 'dart:ui' as ui;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../design/motion.dart';
import '../design/tokens.dart';
import '../design/ui_settings.dart';
import '../design/window_class.dart';
import '../desktop/desktop_window.dart';
import '../player_session.dart';
import '../profiles/profile_scope.dart';
import '../services/deep_links.dart';
import '../services/extension_manager.dart';
import '../services/fikfap.dart';
import '../services/system_privacy.dart';
import '../services/youtube.dart';
import '../services/update_service.dart';
import '../widgets/app_header.dart';
import '../widgets/desktop_input.dart';
import '../widgets/expressive_nav.dart';
import '../widgets/privacy_lock.dart';
import '../widgets/mini_player.dart';
import '../widgets/primitives/theme_reveal.dart';
import '../widgets/title_bar.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'player_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'shorts_screen.dart';

/// Global shell: one header, one dock, the pager.
///
/// Phase 3 behaviour:
///  * tabs come from [ProfileSpec.tabs] — no `profile == X` branches in the
///    tab list, and switching is instant ([IndexedStack] keeps each visited
///    screen's state alive);
///  * the header sits above the pager with the status-bar inset baked in and
///    disappears on the immersive Shorts tab;
///  * the dock hides after scrolling past dock height + inset + 32dp;
///  * a profile switch captures the outgoing frame and reveals the new one
///    with a circle growing from the avatar ([ThemeReveal]).
class RootShell extends StatefulWidget {
  const RootShell({super.key});
  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> with WidgetsBindingObserver {
  /// The whole body (header + pager + dock) so a profile switch can snapshot
  /// it; also gives the reveal its coordinate space.
  final _contentKey = GlobalKey();

  /// The avatar inside the header — the circle's origin.
  final _avatarKey = GlobalKey();

  int _page = 0;
  ProfileType? _lastProfile;
  final _visited = <NavDestination>{NavDestination.home};
  final _dock = DockHideTracker(threshold: dockHideThreshold(0));

  /// Pixels of the frame from before the current profile switch.
  ui.Image? _oldFrame;
  Offset _revealOrigin = Offset.zero;

  ProfileSpec get _spec => ProfileScope.of(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      UpdateService.checkAndPrompt(context);
      unawaited(_checkRepoLinks());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profile = context.watch<AppState>().profile;
    if (_lastProfile == profile) return;
    final first = _lastProfile == null;
    _lastProfile = profile;
    if (!first) _beginReveal();
    _page = 0;
    _visited
      ..clear()
      ..add(NavDestination.home);
    _dock.reset();
    SystemPrivacy.setSecure(profile == ProfileType.adult);
    // Warm the shorts feed so opening the shorts window is instant.
    if (profile == ProfileType.adult) {
      FikfapService.feed(amount: 30);
    } else if (profile == ProfileType.youtube) {
      YoutubeService.shortsFeed();
    }
  }

  bool _checkingLinks = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_checkRepoLinks());
  }

  /// Offers to add repositories passed to the app through a
  /// `cloudstreamrepo://` link (Android VIEW intent / Windows launch arg).
  Future<void> _checkRepoLinks() async {
    if (_checkingLinks) return;
    _checkingLinks = true;
    try {
      final links = await DeepLinks.takePending();
      for (final link in links) {
        if (!mounted) return;
        final url = ExtensionManager.instance.resolve(link);
        if (!url.startsWith('http')) continue;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Add CloudStream repository?'),
            content: Text('Streamix received a repository link:\n\n$url'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add repository')),
            ],
          ),
        );
        if (ok != true) continue;
        final manager = ExtensionManager.instance;
        final added = await manager.addRepo(url);
        if (!mounted) return;
        final text = added ? 'Repository added.' : (manager.error ?? 'Could not add repository.');
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(text)));
      }
    } finally {
      _checkingLinks = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemPrivacy.setSecure(false);
    final frame = _oldFrame;
    if (frame != null) {
      _oldFrame = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => frame.dispose());
    }
    super.dispose();
  }

  // ------------------------------------------------------------- reveal

  /// Snapshots the frame that is still on screen (this runs before the new
  /// tree paints) and remembers where the avatar is, so [ThemeReveal] can
  /// grow its circle from there. Calm mode and first-frame edge cases simply
  /// skip the reveal.
  void _beginReveal() {
    if (MotionScope.calmOf(context)) return;
    final snapshot = ThemeReveal.capture(
      _contentKey,
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    if (snapshot == null) return;
    final previous = _oldFrame;
    _oldFrame = snapshot;
    if (previous != null) {
      // The old pixels may still be referenced by the frame in flight; drop
      // them once this frame has painted.
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
    _revealOrigin = _avatarCenter() ?? _contentCenter() ?? Offset.zero;
  }

  Offset? _avatarCenter() {
    final avatar = _avatarKey.currentContext?.findRenderObject();
    final content = _contentKey.currentContext?.findRenderObject();
    if (avatar is! RenderBox ||
        content is! RenderBox ||
        !avatar.attached ||
        !content.attached)
      return null;
    final topLeft = avatar.localToGlobal(Offset.zero, ancestor: content);
    return topLeft + avatar.size.center(Offset.zero);
  }

  Offset? _contentCenter() {
    final content = _contentKey.currentContext?.findRenderObject();
    if (content is! RenderBox || !content.attached) return null;
    return content.size.center(Offset.zero);
  }

  void _endReveal() {
    final frame = _oldFrame;
    if (frame == null) return;
    _oldFrame = null;
    if (mounted) setState(() {});
    // Free the pixels one frame later, once no RawImage can reference them.
    WidgetsBinding.instance.addPostFrameCallback((_) => frame.dispose());
  }

  // ------------------------------------------------------------- navigation

  void _goToNav(int i) {
    final spec = _spec;
    final target = i.clamp(0, spec.tabs.length - 1).toInt();
    if (target == _page) return;
    setState(() {
      _page = target;
      _visited.add(spec.tabs[target]);
      _dock.reset();
    });
  }

  void _goToSearch() {
    final index = _spec.indexOf(NavDestination.search);
    if (index >= 0) {
      _goToNav(index);
      return;
    }
    // A profile without a Search tab still gets search instead of silently
    // landing on Home.
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchScreen()));
  }

  void _goToShorts() {
    final index = _spec.indexOf(NavDestination.shorts);
    if (index >= 0) {
      _goToNav(index);
      return;
    }
    // Profiles without a Shorts tab (Adult) still have shorts content, so
    // open the player directly instead of silently doing nothing.
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ShortsScreen(contextType: _spec.shortsContext ?? 'youtube'),
      ),
    );
  }

  void _stepNav(int delta) {
    final n = _spec.tabs.length;
    _goToNav(((_page + delta) % n + n) % n);
  }

  void _onHeaderAction(String id) {
    final spec = _spec;
    switch (id) {
      case 'search':
        final i = spec.indexOf(NavDestination.search);
        if (i >= 0) _goToNav(i);
      case 'history':
        final i = spec.indexOf(NavDestination.library);
        if (i >= 0) {
          // The header history button should land on History, not whatever
          // section the Library tab happened to be left on.
          setState(() => _visited.add(NavDestination.library));
          LibraryScreen.openHistory.value = true;
          _goToNav(i);
        }
      default:
        break;
    }
  }

  bool _miniVisible = false;

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (_dock.onScroll(notification.metrics.pixels) && mounted) setState(() {});
    return false;
  }

  Widget _pageFor(NavDestination destination, ProfileSpec spec) =>
      switch (destination) {
        NavDestination.home => HomeScreen(
          key: ValueKey('home-${spec.id.name}'),
          onOpenShorts: _goToShorts,
          liftProviderButton: _miniVisible,
        ),
        NavDestination.shorts => ShortsScreen(
          key: ValueKey('shorts-${spec.id.name}'),
          contextType: spec.shortsContext ?? 'youtube',
        ),
        NavDestination.search => SearchScreen(
          key: ValueKey('search-${spec.id.name}'),
        ),
        NavDestination.library => const LibraryScreen(),
        NavDestination.settings => const SettingsScreen(),
      };

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final ui = context.watch<UiSettings>();
    final profile = app.profile;
    final spec = ProfileScope.of(context);
    final calm = MotionScope.calmOf(context);
    final items = navItemsForSpec(spec);
    final index = _page.clamp(0, items.length - 1).toInt();
    final immersive = spec.tabs[index] == NavDestination.shorts;
    // Only Subscribe to the one bit the provider pill needs, so playback
    // ticks do not rebuild the whole shell.
    final miniVisible = context.select<PlayerSession, bool>((s) => s.minimized && s.item != null && _spec.tabs[index] != NavDestination.shorts);
    if (miniVisible != _miniVisible) {
      _miniVisible = miniVisible;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    final wide = WindowClass.ofWidth(MediaQuery.sizeOf(context).width).wide;
    final railExtended =
        WindowClass.ofWidth(MediaQuery.sizeOf(context).width) ==
        WindowClass.large;
    _dock.threshold = dockHideThreshold(
      MediaQuery.viewPaddingOf(context).bottom,
    );

    final pager = NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        child: IndexedStack(
          index: index,
          children: [
            // Unvisited tabs stay as placeholders so their initState (and
            // network work) only runs when first opened.
            for (final destination in spec.tabs)
              _visited.contains(destination)
                  ? _pageFor(destination, spec)
                  : const SizedBox.shrink(),
          ],
        ),
      ),
    );

    final header = ValueListenableBuilder<bool>(
      valueListenable: DesktopWindow.fullScreen,
      builder: (context, fullScreen, _) => AnimatedSize(
        duration: calm ? Duration.zero : MotionTokens.spatialDefault.duration,
        curve: MotionTokens.spatialDefault.curve,
        alignment: Alignment.topCenter,
        child: immersive || fullScreen
            ? const SizedBox.shrink()
            : AppHeader(avatarKey: _avatarKey, onAction: _onHeaderAction),
      ),
    );

    final miniPlayer = MiniPlayerBar(
      onExpand: () {
        context.read<PlayerSession>().expand();
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const PlayerScreen()),
        );
      },
    );

    final dock = AnimatedSize(
      duration: calm ? Duration.zero : MotionTokens.spatialDefault.duration,
      curve: MotionTokens.spatialDefault.curve,
      alignment: Alignment.topCenter,
      child: _dock.visible
          ? ExpressiveNavBar(
              items: items,
              index: index,
              onSelect: _goToNav,
              style: ui.dockStyle,
            )
          : const SizedBox.shrink(),
    );

    final railDestinations = [
      for (final item in items)
        NavigationRailDestination(
          icon: Icon(item.icon),
          selectedIcon: Icon(item.selectedIcon),
          label: Text(item.label),
        ),
    ];

    final content = wide
        ? Row(
            children: [
              NavigationRail(
                selectedIndex: index,
                onDestinationSelected: _goToNav,
                extended: railExtended,
                minExtendedWidth: Sizes.railExtended,
                labelType: railExtended
                    ? NavigationRailLabelType.none
                    : NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 18),
                  child: railExtended
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'S',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w900,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                            const SizedBox(width: Space.s),
                            const Text(
                              'Streamix',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          'S',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                ),
                destinations: railDestinations,
              ),
              const VerticalDivider(width: 1, thickness: 1),
              Expanded(
                child: Column(
                  children: [
                    header,
                    Expanded(child: pager),
                    miniPlayer,
                  ],
                ),
              ),
            ],
          )
        : Stack(
            children: [
              Positioned.fill(
                child: Column(
                  children: [
                    header,
                    Expanded(child: pager),
                  ],
                ),
              ),
              // Floating capsule over the content, with a fading scrim
              // instead of a solid strip.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Stack(
                  children: [
                    const Positioned.fill(child: BottomBarScrim()),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [miniPlayer, dock],
                    ),
                  ],
                ),
              ),
            ],
          );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (nav.canPop()) {
          nav.maybePop();
          return;
        }
        // On TV/Android back: go to Home first, then exit.
        if (_page != 0) {
          _goToNav(0);
          return;
        }
        SystemNavigator.pop();
      },
      child: Column(
        children: [
          const DesktopTitleBar(),
          Expanded(
            child: Stack(
              children: [
                DesktopInput(
                  onNextTab: () => _stepNav(1),
                  onPrevTab: () => _stepNav(-1),
                  onNextProfile: () => app.cycleProfile(1),
                  onPrevProfile: () => app.cycleProfile(-1),
                  onSearch: _goToSearch,
                  onHome: () => _goToNav(0),
                  onTabIndex: _goToNav,
                  onTwoFingerTap: () {
                    final player = context.read<PlayerSession>();
                    if (player.hasVideo) player.togglePlay();
                  },
                  onMediaPlay: () {
                    final player = context.read<PlayerSession>();
                    if (player.hasVideo) player.play();
                  },
                  onMediaPause: () {
                    final player = context.read<PlayerSession>();
                    if (player.hasVideo) player.pause();
                  },
                  onMediaPlayPause: () {
                    final player = context.read<PlayerSession>();
                    if (player.hasVideo) player.togglePlay();
                  },
                  child: Scaffold(
                    body: ThemeReveal(
                      snapshot: _oldFrame,
                      origin: _revealOrigin,
                      onCompleted: _endReveal,
                      child: RepaintBoundary(key: _contentKey, child: content),
                    ),
                  ),
                ),
                if (profile == ProfileType.adult && !app.adultUnlocked)
                  const Positioned.fill(child: PrivacyLock()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
