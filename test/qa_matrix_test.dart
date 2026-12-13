import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:streamix_app/app_state.dart';
import 'package:streamix_app/design/motion.dart';
import 'package:streamix_app/design/ui_settings.dart';
import 'package:streamix_app/profiles/profile_scope.dart';
import 'package:streamix_app/profiles/specs.dart';
import 'package:streamix_app/screens/home_screen.dart';
import 'package:streamix_app/screens/channel_screen.dart';
import 'package:streamix_app/screens/library_screen.dart';
import 'package:streamix_app/screens/search_screen.dart';
import 'package:streamix_app/screens/settings_screen.dart';
import 'package:streamix_app/services/youtube_auth.dart';
import 'package:streamix_app/theme.dart';
import 'package:streamix_app/utils/format.dart';
import 'package:streamix_app/widgets/app_header.dart';

/// QA matrix: every screen that renders profile content is pumped for all
/// three profiles at a small-phone and a tablet size, with the largest font
/// scale, calm mode on and the OLED surface variant. Any RenderFlex overflow
/// or exception fails the test.

const _phone = Size(320, 568);
const _tablet = Size(1024, 768);

Widget host({
  required ProfileType profile,
  required Widget child,
  required Size size,
  double textScale = 1.35,
  bool calm = true,
  ThemeVariant variant = ThemeVariant.oled,
  GlobalKey? avatarKey,
}) {
  final app = AppState()..profile = profile;
  final controller = ProfileController(app);
  return MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: app),
      ChangeNotifierProvider.value(value: YoutubeAuth.instance),
      ChangeNotifierProvider.value(value: controller),
      ChangeNotifierProvider.value(value: UiSettings()),
    ],
    child: MotionScope(
      calm: calm,
      child: ProfileScope(
        controller: controller,
        child: MaterialApp(
          theme: buildTheme(fontScale: textScale, variant: variant),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  final screens = <String, Widget Function()>{
    'Home': () => HomeScreen(onOpenShorts: () {}),
    'Search': () => const SearchScreen(),
    'Library': () => const LibraryScreen(),
    'Settings': () => const SettingsScreen(),
  };

  for (final spec in ProfileSpecs.all) {
    for (final entry in screens.entries) {
      for (final (name, size) in [('phone', _phone), ('tablet', _tablet)]) {
        testWidgets('${spec.displayName} ${entry.key} renders at $name, scale 1.35, calm, OLED', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(host(profile: spec.id, child: entry.value(), size: size));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump(const Duration(seconds: 1));

          expect(tester.takeException(), isNull, reason: '${spec.displayName} ${entry.key} at $name');
        });
      }
    }

    testWidgets('${spec.displayName} header renders at scale 1.35', (tester) async {
      final avatarKey = GlobalKey();
      await tester.pumpWidget(host(
        profile: spec.id,
        size: _phone,
        avatarKey: avatarKey,
        child: AppHeader(avatarKey: avatarKey, onAction: (_) {}),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.text('STREAMIX'), findsOneWidget);
    });

    testWidgets('${spec.displayName} Channel renders at phone, scale 1.35', (tester) async {
      tester.view.physicalSize = _phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(host(
        profile: spec.id,
        size: _phone,
        child: ChannelScreen(
          channelId: 'channel-123',
          channelName: 'A very long channel name that must ellipsize instead of overflowing',
          source: spec.shortsContext ?? 'youtube',
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 30));
      expect(tester.takeException(), isNull, reason: '${spec.displayName} Channel');
    });
  }

  group('known bugs', () {
    test('the "views views" duplicate is gone', () {
      // YouTube's count already carries the unit; FikFap's does not.
      expect(formatViews('1.2M views'), '1.2M views');
      expect(formatViews('1.2M'), '1.2M views');
      expect(formatViews(' 842 '), '842 views');
      expect(formatViews(''), '');
      expect(formatViews('12K VIEWS'), '12K VIEWS');
    });

    testWidgets('Settings is a bento hub, not a flat card stack', (tester) async {
      await tester.pumpWidget(host(profile: ProfileType.movies, child: const SettingsScreen(), size: _phone, textScale: 1));
      await tester.pumpAndSettle();
      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('Storage'), findsOneWidget);
      expect(find.text('About'), findsOneWidget);
    });

    testWidgets('Library has exactly one avatar', (tester) async {
      await tester.pumpWidget(host(profile: ProfileType.movies, child: const LibraryScreen(), size: _phone, textScale: 1));
      await tester.pumpAndSettle();
      // The shell header owns the only avatar; Library must not add another.
      expect(find.byType(CircleAvatar), findsNothing);
    });
  });
}
