import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../player_session.dart';
import '../services/fikfap.dart';
import '../services/system_privacy.dart';
import '../services/youtube.dart';
import '../services/update_service.dart';
import '../widgets/ad_overlay.dart';
import '../widgets/desktop_input.dart';
import '../widgets/expressive_nav.dart';
import '../widgets/privacy_lock.dart';
import '../widgets/mini_player.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'player_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'shorts_screen.dart';

class RootShell extends StatefulWidget {
  const RootShell({super.key});
  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  late final PageController _pc = PageController();
  int _page = 0;
  ProfileType? _lastProfile;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) UpdateService.checkAndPrompt(context);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profile = context.watch<AppState>().profile;
    if (_lastProfile != profile) {
      _lastProfile = profile;
      _page = 0;
      SystemPrivacy.setSecure(profile == ProfileType.adult);
      // Warm the shorts feed so opening the shorts window is instant.
      if (profile == ProfileType.adult) {
        FikfapService.feed(amount: 30);
      } else if (profile == ProfileType.youtube) {
        YoutubeService.shortsFeed();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_pc.hasClients) _pc.jumpToPage(0);
      });
    }
  }

  @override
  void dispose() {
    SystemPrivacy.setSecure(false);
    _pc.dispose();
    super.dispose();
  }

  // The nav order is the page order: Home, [Shorts], Search, Library, Settings.
  // The current profile (not a remembered one) decides whether Shorts exists.
  ProfileType get _profile => _lastProfile ?? ProfileType.movies;
  bool get _hasShortsPage => _profile != ProfileType.movies;
  int get _pageCount => _hasShortsPage ? 5 : 4;

  void _goToNav(int i) {
    final target = i.clamp(0, _pageCount - 1).toInt();
    _pc.animateToPage(target, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  void _goToSettings() => _goToNav(_pageCount - 1);
  void _goToShorts() {
    if (_hasShortsPage) _goToNav(1);
  }
  void _goToSearch() => _goToNav(_hasShortsPage ? 2 : 1);

  void _stepNav(int delta) {
    final n = _pageCount;
    _goToNav(((_page + delta) % n + n) % n);
  }

  List<ExpressiveNavItem> _navItems(bool hasShorts) => [
        const ExpressiveNavItem(icon: Icons.home_outlined, selectedIcon: Icons.home_rounded, label: 'Home'),
        if (hasShorts) const ExpressiveNavItem(icon: Icons.slow_motion_video_outlined, selectedIcon: Icons.slow_motion_video_rounded, label: 'Shorts'),
        const ExpressiveNavItem(icon: Icons.search_rounded, selectedIcon: Icons.search_rounded, label: 'Search'),
        const ExpressiveNavItem(icon: Icons.video_library_outlined, selectedIcon: Icons.video_library_rounded, label: 'Library'),
        const ExpressiveNavItem(icon: Icons.settings_outlined, selectedIcon: Icons.settings_rounded, label: 'Settings'),
      ];

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final profile = app.profile;
    final hasShorts = profile != ProfileType.movies;
    final wide = MediaQuery.of(context).size.width >= 900;
    final pages = <Widget>[
      HomeScreen(key: ValueKey('home-${profile.name}'), onOpenSettings: _goToSettings, onOpenSearch: _goToSearch, onOpenShorts: _goToShorts),
      if (hasShorts) ShortsScreen(key: ValueKey('shorts-${profile.name}'), contextType: profile == ProfileType.adult ? 'adult' : 'youtube'),
      SearchScreen(key: ValueKey('search-${profile.name}')),
      const LibraryScreen(),
      const SettingsScreen(),
    ];
    final pager = PageView(
      controller: _pc,
      onPageChanged: (i) => setState(() => _page = i),
      children: pages,
    );
    final miniPlayer = MiniPlayerBar(
      onExpand: () {
        context.read<PlayerSession>().expand();
        Navigator.push(context, MaterialPageRoute(builder: (_) => const PlayerScreen()));
      },
    );
    final navItems = _navItems(hasShorts);
    final safeIndex = _page.clamp(0, navItems.length - 1).toInt();
    final railDestinations = [
      for (final item in navItems)
        NavigationRailDestination(
          icon: Icon(item.icon),
          selectedIcon: Icon(item.selectedIcon),
          label: Text(item.label),
        ),
    ];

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
      child: Stack(children: [
        DesktopInput(
          onNextTab: () => _stepNav(1),
          onPrevTab: () => _stepNav(-1),
          onNextProfile: () => app.cycleProfile(1),
          onPrevProfile: () => app.cycleProfile(-1),
          onSearch: _goToSearch,
          onHome: () => _goToNav(0),
          onTwoFingerTap: () {
            final player = context.read<PlayerSession>();
            if (player.hasVideo) player.togglePlay();
          },
          child: Scaffold(
            body: wide
                ? Row(children: [
                    NavigationRail(
                      selectedIndex: safeIndex,
                      onDestinationSelected: _goToNav,
                      labelType: NavigationRailLabelType.all,
                      leading: Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 18),
                        child: Text('S', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Theme.of(context).colorScheme.primary)),
                      ),
                      destinations: railDestinations,
                    ),
                    const VerticalDivider(width: 1, thickness: 1),
                    Expanded(
                      child: Column(children: [
                        Expanded(child: pager),
                        miniPlayer,
                      ]),
                    ),
                  ])
                : Stack(children: [
                    Positioned.fill(child: pager),
                    // Floating capsule over the content, with a fading scrim
                    // instead of a solid strip.
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Stack(children: [
                        const Positioned.fill(child: BottomBarScrim()),
                        Column(mainAxisSize: MainAxisSize.min, children: [
                          miniPlayer,
                          ExpressiveNavBar(items: navItems, index: safeIndex, onSelect: _goToNav),
                        ]),
                      ]),
                    ),
                  ]),
          ),
        ),
        if (app.showAd && !(profile == ProfileType.adult && !app.adultUnlocked))
          AdOverlay(
            key: ValueKey('ad-${app.adSerial}'),
            reason: app.adReason,
            onClose: () {
              final wasVideo = app.adReason == 'video';
              app.closeAd();
              if (wasVideo) {
                final p = context.read<PlayerSession>();
                final c = p.controller;
                if (c != null && c.value.isInitialized && !c.value.isPlaying) {
                  c.play();
                }
              }
            },
          ),
        if (profile == ProfileType.adult && !app.adultUnlocked)
          const Positioned.fill(child: PrivacyLock()),
      ]),
    );
  }
}
