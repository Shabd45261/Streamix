import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';
import 'app_state.dart';
import 'design/motion.dart';
import 'design/ui_settings.dart';
import 'desktop/desktop_window.dart';
import 'player_session.dart';
import 'profiles/profile_scope.dart';
import 'services/provider_registry.dart';
import 'services/youtube_auth.dart';
import 'screens/root_shell.dart';
import 'theme.dart';
import 'widgets/ad_host.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Desktop window policy: hidden native title bar, minimum size and bounds
  // restored from the previous run. No-op on Android.
  await DesktopWindow.init();
  // video_player has no Windows implementation of its own; media_kit backs it
  // on desktop while Android keeps the official ExoPlayer plugin.
  if (Platform.isWindows) {
    try {
      VideoPlayerMediaKit.ensureInitialized(windows: true);
    } catch (e) {
      debugPrint('Windows video initialization failed: $e');
    }
  }
  final appState = AppState();
  appState.init();
  final uiSettings = UiSettings();
  uiSettings.init();
  final profiles = ProfileController(appState);
  YoutubeAuth.instance.load();
  // Diagnostics for the CloudStream extension runtime: on in debug builds,
  // or in any build started with --dart-define=EXTENSION_DEBUG=true.
  if (const bool.fromEnvironment('EXTENSION_DEBUG', defaultValue: kDebugMode)) {
    unawaited(ProviderRegistry.instance.debugBootstrap());
  }
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: appState),
        ChangeNotifierProvider(create: (_) => PlayerSession(appState)),
        ChangeNotifierProvider.value(value: YoutubeAuth.instance),
        ChangeNotifierProvider.value(value: uiSettings),
        ChangeNotifierProvider.value(value: profiles),
      ],
      child: const StreamixApp(),
    ),
  );
}

class StreamixApp extends StatelessWidget {
  const StreamixApp({super.key});
  @override
  Widget build(BuildContext context) {
    final ui = context.watch<UiSettings>();
    final accent = context.watch<ProfileController>().spec.accentSeed;
    return MaterialApp(
      title: 'Streamix',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const _DesktopScrollBehavior(),
      theme: buildTheme(fontScale: ui.fontScale, fontFamily: ui.fontFamily, variant: ui.themeVariant, accent: accent),
      // The accent cross-fade between profiles runs on the theme-switch token.
      themeAnimationDuration: MotionTokens.themeSwitch.duration,
      builder: (context, child) {
        final calm = ui.calm(MediaQuery.maybeOf(context)?.disableAnimations ?? false);
        return MotionScope(
          calm: calm,
          child: ProfileScope(
            controller: context.read<ProfileController>(),
            child: Stack(
              children: [
                child ?? const SizedBox.shrink(),
                // Above the Navigator, so a pre-roll opened from the player
                // covers the player instead of playing behind it.
                const AdHost(),
              ],
            ),
          ),
        );
      },
      home: const RootShell(),
    );
  }
}


/// Allows mouse/trackpad drags on PageViews and other scrollables so the
/// desktop build feels natural (Flutter disables mouse drags by default).
class _DesktopScrollBehavior extends MaterialScrollBehavior {
  const _DesktopScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.unknown,
      };
}
