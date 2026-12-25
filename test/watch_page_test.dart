import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:streamix_app/app_state.dart';
import 'package:streamix_app/design/motion.dart';
import 'package:streamix_app/design/ui_settings.dart';
import 'package:streamix_app/models.dart';
import 'package:streamix_app/player_session.dart';
import 'package:streamix_app/profiles/profile_scope.dart';
import 'package:streamix_app/profiles/specs.dart';
import 'package:streamix_app/theme.dart';
import 'package:streamix_app/watch/watch_page.dart';

const _youtube = MediaItem(
  id: 'dQw4w9WgXcQ',
  title: 'A very long YouTube video title that must clamp to two lines',
  type: 'youtube',
  channelName: 'Streamix Channel',
  channelId: 'chan-1',
  description: 'An overview of the video that is long enough to need a show-more button when it is collapsed.',
  views: '1.2M views',
  uploaded: '2 days ago',
  duration: '3:45',
  genres: ['Music', 'Pop'],
  cast: ['Alice', 'Bob'],
  castPhotos: ['', ''],
);

const _movie = MediaItem(
  id: 'tt1234567',
  title: 'A Movie',
  type: 'movie',
  subtitle: 'Action',
  rating: 'PG-13',
  duration: '2h 4m',
  description: 'A movie overview.',
  genres: ['Action'],
  trailerId: 'trailer123',
);

const _series = MediaItem(
  id: 'tt7654321',
  title: 'A Series',
  type: 'series',
  subtitle: 'Drama',
  episodes: [
    EpisodeItem(id: 'e1', title: 'Pilot', season: 1, episode: 1, description: 'The first one.'),
    EpisodeItem(id: 'e2', title: 'Second', season: 1, episode: 2),
    EpisodeItem(id: 'e3', title: 'Next season', season: 2, episode: 1),
  ],
);

Widget host(
  MediaItem item,
  Size size, {
  AppState? appState,
  UiSettings? uiSettings,
  bool calm = true,
  double textScale = 1,
}) {
  final app = appState ?? (AppState()..profile = item.type == 'youtube' ? ProfileType.youtube : item.type == 'adult' ? ProfileType.adult : ProfileType.movies);
  final controller = ProfileController(app);
  final session = PlayerSession(app);
  final ui = uiSettings ?? UiSettings();
  return MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: app),
      ChangeNotifierProvider.value(value: session),
      ChangeNotifierProvider.value(value: controller),
      ChangeNotifierProvider.value(value: ui),
    ],
    child: MotionScope(
      calm: calm,
      child: ProfileScope(
        controller: controller,
        child: MaterialApp(
          theme: buildTheme(fontScale: textScale),
          home: MediaQuery(
            data: MediaQueryData(size: size),
            child: WatchPage(item: item),
          ),
        ),
      ),
    ),
  );
}

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  // Let every network timeout (streams, related) expire: the test HttpClient
  // answers 400 instantly but the service retries with 15–20s timeouts, and
  // pending timers fail a widget test.
  await tester.pump(const Duration(seconds: 90));
}

/// Pumps the page on a real surface of [size] (the default 800×600 test view
/// would otherwise make the 16:9 player swallow the whole viewport).
Future<void> pumpWatch(
  WidgetTester tester,
  MediaItem item,
  Size size, {
  AppState? appState,
  UiSettings? uiSettings,
  bool calm = true,
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(host(item, size, appState: appState, uiSettings: uiSettings, calm: calm, textScale: textScale));
  await settle(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  group('WatchPage', () {
    for (final spec in ProfileSpecs.all) {
      testWidgets('${spec.displayName}: renders title, actions and sections', (tester) async {
        final item = switch (spec.id) {
          ProfileType.youtube => _youtube,
          ProfileType.movies => _series,
          ProfileType.adult => _movie,
        };
        await pumpWatch(tester, item, const Size(420, 900));

        expect(find.text(item.title), findsWidgets);
        expect(find.text('Like'), findsOneWidget);
        expect(find.text('Add to Library'), findsOneWidget);
        expect(find.text('Share'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: spec.displayName);
      });
    }

    testWidgets('episodes panel lists seasons and switches them', (tester) async {
      await pumpWatch(tester, _series, const Size(420, 1600));

      expect(find.text('Episodes'), findsOneWidget);
      expect(find.textContaining('Pilot'), findsOneWidget);
      expect(find.text('Season 2'), findsOneWidget); // season chip
      await tester.tap(find.text('Season 2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Next season'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('details card expands', (tester) async {
      await pumpWatch(tester, _youtube, const Size(420, 1400));

      expect(find.text('Show more'), findsOneWidget);
      await tester.tap(find.text('Show more'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Show less'), findsOneWidget);
    });

    testWidgets('two columns only at LARGE width', (tester) async {
      await pumpWatch(tester, _youtube, const Size(1400, 900));
      expect(find.byKey(const ValueKey('watch-two-column')), findsOneWidget);

      await pumpWatch(tester, _youtube, const Size(700, 900));
      expect(find.byKey(const ValueKey('watch-two-column')), findsNothing);
    });

    testWidgets('the episodes panel moves to the secondary column at LARGE', (tester) async {
      await pumpWatch(tester, _series, const Size(1400, 900));
      expect(find.text('Episodes'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Episodes')).dx, greaterThan(800));

      await pumpWatch(tester, _series, const Size(700, 900));
      expect(find.text('Episodes'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Episodes')).dx, lessThan(800));
    });

    testWidgets('related filters come from the spec', (tester) async {
      await pumpWatch(tester, _youtube, const Size(1400, 900));
      for (final label in ProfileSpecs.youtube.watch.relatedFilters) {
        expect(find.text(label), findsOneWidget, reason: 'filter $label');
      }
    });

    testWidgets('trailers lane appears when the item has a trailer', (tester) async {
      await pumpWatch(tester, _movie, const Size(420, 2000));
      expect(find.text('Trailers & extras'), findsOneWidget);
      expect(find.text('Official trailer'), findsOneWidget);
    });

    testWidgets('activity card shows progress, saved and liked state', (tester) async {
      final app = AppState()..profile = ProfileType.movies;
      await app.markWatched(_movie);
      await app.toggleLiked(_movie.id);
      await pumpWatch(tester, _movie, const Size(420, 2600), appState: app);
      expect(find.text('Your activity'), findsOneWidget);
      expect(find.textContaining('% watched'), findsOneWidget);
      expect(find.text('Liked'), findsWidgets);
    });

    testWidgets('chapters are parsed from the description', (tester) async {
      const item = MediaItem(
        id: 'chap',
        title: 'Chapters video',
        type: 'youtube',
        channelName: 'Channel',
        description: '0:00 Intro\n1:30 Setup\n3:45 Demo\n5:00 End',
      );
      await pumpWatch(tester, item, const Size(420, 1800));
      expect(find.text('Chapters'), findsOneWidget);
      expect(find.text('Intro'), findsOneWidget);
      expect(find.text('Demo'), findsOneWidget);
      await tester.tap(find.text('Setup'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('QA matrix: 3 profiles × 4 window classes × theatre × calm × 1.35', (tester) async {
      const classes = [('compact', 400.0), ('medium', 700.0), ('expanded', 900.0), ('large', 1400.0)];
      for (final spec in ProfileSpecs.all) {
        final item = switch (spec.id) {
          ProfileType.youtube => _youtube,
          ProfileType.movies => _series,
          ProfileType.adult => _movie,
        };
        for (final (label, width) in classes) {
          for (final theatre in [false, true]) {
            for (final calm in [false, true]) {
              final ui = UiSettings();
              await ui.setTheatre(theatre);
              await pumpWatch(tester, item, Size(width, 900), uiSettings: ui, calm: calm, textScale: 1.35);
              expect(
                tester.takeException(),
                isNull,
                reason: '${spec.displayName} $label theatre=$theatre calm=$calm',
              );
            }
          }
        }
      }
    });
  });
}
