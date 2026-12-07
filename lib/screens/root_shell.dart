import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../player_session.dart';
import '../services/system_privacy.dart';
import '../widgets/ad_overlay.dart';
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
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profile = context.watch<AppState>().profile;
    if (_lastProfile != profile) {
      _lastProfile = profile;
      _page = 0;
      SystemPrivacy.setSecure(profile == ProfileType.adult);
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

  void _goToSearch() {
    final target = _hasShortsPage ? 2 : 1;
    _pc.animateToPage(target, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final profile = app.profile;
    final hasShorts = profile != ProfileType.movies;
    final pages = <Widget>[
      HomeScreen(key: ValueKey('home-${profile.name}'), onOpenSettings: _goToSettings, onOpenSearch: _goToSearch),
      if (hasShorts) ShortsScreen(key: ValueKey('shorts-${profile.name}'), contextType: profile == ProfileType.adult ? 'adult' : 'youtube'),
      SearchScreen(key: ValueKey('search-${profile.name}')),
      const LibraryScreen(),
      const SettingsScreen(),
    ];
    return Stack(children: [
      Scaffold(
        body: PageView(
          controller: _pc,
          onPageChanged: (i) => setState(() => _page = i),
          children: pages,
        ),
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
          MiniPlayerBar(
            onExpand: () {
              context.read<PlayerSession>().expand();
              Navigator.push(context, MaterialPageRoute(builder: (_) => const PlayerScreen()));
            },
          ),
          NavigationBar(
            selectedIndex: _navIndex,
            onDestinationSelected: (i) {
              _goToNav(i);
              context.read<AppState>().maybeIntervalAd();
            },
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
              NavigationDestination(icon: Icon(Icons.search_rounded), selectedIcon: Icon(Icons.search_rounded), label: 'Search'),
              NavigationDestination(icon: Icon(Icons.video_library_outlined), selectedIcon: Icon(Icons.video_library_rounded), label: 'Library'),
              NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'Settings'),
            ],
          ),
        ]),
      ),
      if (app.showAd && !(profile == ProfileType.adult && !app.adultUnlocked)) AdOverlay(reason: app.adReason, onClose: app.closeAd),
      if (profile == ProfileType.adult && !app.adultUnlocked)
        const Positioned.fill(child: PrivacyLock()),
    ]);
  }
}
