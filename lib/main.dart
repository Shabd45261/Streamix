import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';
import 'app_state.dart';
import 'player_session.dart';
import 'services/youtube_auth.dart';
import 'screens/root_shell.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
  YoutubeAuth.instance.load();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: appState),
        ChangeNotifierProvider(create: (_) => PlayerSession(appState)),
        ChangeNotifierProvider.value(value: YoutubeAuth.instance),
      ],
      child: const StreamixApp(),
    ),
  );
}

class StreamixApp extends StatelessWidget {
  const StreamixApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Streamix',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const _DesktopScrollBehavior(),
      theme: buildTheme(),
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
