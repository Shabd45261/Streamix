import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:streamix_app/app_state.dart';
import 'package:streamix_app/design/motion.dart';
import 'package:streamix_app/design/ui_settings.dart';
import 'package:streamix_app/profiles/profile_scope.dart';
import 'package:streamix_app/profiles/specs.dart';
import 'package:streamix_app/screens/home_screen.dart';
import 'package:streamix_app/screens/library_screen.dart';
import 'package:streamix_app/screens/search_screen.dart';
import 'package:streamix_app/screens/settings_screen.dart';
import 'package:streamix_app/services/youtube_auth.dart';
import 'package:streamix_app/theme.dart';
import 'package:streamix_app/widgets/common.dart' show EmptyState, SkeletonHome;

/// Minimal app graph: the screens under test only need the profile, the
/// account singleton and a theme.
Widget host(ProfileType type, Widget child) {
  final app = AppState()..profile = type;
  final controller = ProfileController(app);
  return MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: app),
      ChangeNotifierProvider.value(value: YoutubeAuth.instance),
      ChangeNotifierProvider.value(value: controller),
      ChangeNotifierProvider.value(value: UiSettings()),
    ],
    child: MotionScope(
      calm: false,
      child: ProfileScope(
        controller: controller,
        child: MaterialApp(theme: buildTheme(), home: Scaffold(body: child)),
      ),
    ),
  );
}

void main() {
  group('Library follows the spec', () {
    testWidgets('Movies: chips come from libraryTabs and stats are cells', (tester) async {
      await tester.pumpWidget(host(ProfileType.movies, const LibraryScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Movies'), findsOneWidget);
      for (final section in ProfileSpecs.movies.libraryTabs) {
        expect(find.text('${section.title} 0'), findsOneWidget, reason: 'chip for ${section.id}');
      }
      // Downloads is not a spec section, so it must not appear.
      expect(find.textContaining('Downloads'), findsNothing);
      // The stats render as cells instead of one wrapping subtitle line.
      for (final label in const ['in progress', 'finished', 'watchlist', 'liked']) {
        expect(find.text(label), findsOneWidget, reason: 'stat cell "$label"');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('YouTube: shelf layout with its own section titles', (tester) async {
      await tester.pumpWidget(host(ProfileType.youtube, const LibraryScreen()));
      await tester.pumpAndSettle();

      expect(find.text('History'), findsOneWidget);
      expect(find.text('Shorts history'), findsOneWidget);
      expect(find.text('Playlists'), findsOneWidget);
      expect(find.text('Continue 0'), findsNothing);
      expect(find.text('watched'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Adult: private layout with the blur and clear actions', (tester) async {
      await tester.pumpWidget(host(ProfileType.adult, const LibraryScreen()));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Show thumbnails'), findsOneWidget); // blurred by default
      expect(find.byTooltip('Clear all'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Shorts history'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('Search follows the spec', () {
    for (final spec in ProfileSpecs.all) {
      testWidgets('${spec.displayName}: the hint is the spec hint', (tester) async {
        await tester.pumpWidget(host(spec.id, const SearchScreen()));
        await tester.pumpAndSettle();

        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.decoration?.hintText, spec.searchHint);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Home follows the spec', () {
    testWidgets('builds the catalog profile without throwing', (tester) async {
      await tester.pumpWidget(host(ProfileType.movies, HomeScreen(onOpenShorts: () {})));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(seconds: 1));

      final skeleton = find.byType(SkeletonHome).evaluate().isNotEmpty;
      final empty = find.byType(EmptyState).evaluate().isNotEmpty;
      expect(skeleton || empty, isTrue, reason: 'home settles into a skeleton, an error or content');
      expect(tester.takeException(), isNull);
    });
  });

  group('Settings hub', () {
    testWidgets('shows quick toggles and every bento category', (tester) async {
      await tester.pumpWidget(host(ProfileType.movies, const SettingsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Calm mode'), findsOneWidget);
      expect(find.text('Haptics'), findsOneWidget);
      for (final title in const ['Appearance', 'Profiles', 'Playback', 'Storage', 'Extensions', 'About']) {
        expect(find.text(title), findsOneWidget, reason: 'bento tile $title');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tile morphs into its page', (tester) async {
      await tester.pumpWidget(host(ProfileType.movies, const SettingsScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Appearance'));
      await tester.pumpAndSettle();

      // The page carries the theme segmented group and the font chips.
      expect(find.text('Dark'), findsOneWidget);
      expect(find.text('Dusk'), findsOneWidget);
      expect(find.text('OLED'), findsOneWidget);
      expect(find.text('Nunito'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
