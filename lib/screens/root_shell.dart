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

  bool get _hasShortsPage => _lastProfile != ProfileType.movies;

  int get _navIndex {
    if (!_hasShortsPage) return _page;
    if (_page == 0 || _page == 1) return 0;
    return _page - 1;
  }

  void _goToNav(int i) {
    final target = _hasShortsPage ? (i == 0 ? 0 : i + 1) : i;
    _pc.animateToPage(target, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  void _goToSettings() {
    final target = _hasShortsPage ? 4 : 3;
    _pc.animateToPage(target, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  void _goToShorts() {
    if (_hasShortsPage) _pc.animateToPage(1, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  void _goToSearch() {
    final target = _hasShortsPage ? 2 : 1;
    _pc.animateToPage(target, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  void _stepNav(int delta) {
    final next = (_navIndex + delta) % 4;
    _goToNav(next < 0 ? next + 4 : next);
  }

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
    const navDestinations = [
      NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
      NavigationDestination(icon: Icon(Icons.search_rounded), selectedIcon: Icon(Icons.search_rounded), label: 'Search'),
      NavigationDestination(icon: Icon(Icons.video_library_outlined), selectedIcon: Icon(Icons.video_library_rounded), label: 'Library'),
      NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'Settings'),
    ];
    const railDestinations = [
      NavigationRailDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: Text('Home')),
      NavigationRailDestination(icon: Icon(Icons.search_rounded), selectedIcon: Icon(Icons.search_rounded), label: Text('Search')),
      NavigationRailDestination(icon: Icon(Icons.video_library_outlined), selectedIcon: Icon(Icons.video_library_rounded), label: Text('Library')),
      NavigationRailDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: Text('Settings')),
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
                    selectedIndex: _navIndex,
                    onDestinationSelected: (i) {
                      _goToNav(i);
                    },
                    labelType: NavigationRailLabelType.all,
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
              : pager,
          bottomNavigationBar: wide
              ? null
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  miniPlayer,
                  NavigationBar(
                    selectedIndex: _navIndex,
                    onDestinationSelected: (i) {
                      _goToNav(i);
                    },
                    destinations: navDestinations,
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
