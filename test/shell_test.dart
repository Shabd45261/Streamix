import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:streamix_app/app_state.dart';
import 'package:streamix_app/design/tokens.dart';
import 'package:streamix_app/profiles/profile_scope.dart';
import 'package:streamix_app/profiles/specs.dart';
import 'package:streamix_app/services/youtube_auth.dart';
import 'package:streamix_app/theme.dart';
import 'package:streamix_app/widgets/app_header.dart';
import 'package:streamix_app/widgets/expressive_nav.dart';
import 'package:streamix_app/widgets/primitives/theme_reveal.dart';
import 'package:streamix_app/widgets/youtube_account_action.dart';

// Phase 3 shell tests: the spec drives the dock, the dock's hide-on-scroll
// maths, the reveal clip geometry, the header's status-bar inset and the
// reveal's lifecycle. The full RootShell needs the whole app graph (player,
// ads, update service), so its pieces are tested here instead.

void main() {
  group('navItemsForSpec', () {
    test('tabs follow the spec order for every profile', () {
      expect(navItemsForSpec(ProfileSpecs.movies).map((i) => i.label), ['Home', 'Search', 'Library', 'Settings']);
      expect(navItemsForSpec(ProfileSpecs.youtube).map((i) => i.label), ['Home', 'Shorts', 'Search', 'Library', 'Settings']);
      expect(navItemsForSpec(ProfileSpecs.adult).map((i) => i.label), ['Home', 'Search', 'Library', 'Settings']);
    });

    test('only the profiles with a Shorts tab get the Shorts item', () {
      expect(ProfileSpecs.youtube.showsShortsTab, isTrue);
      expect(ProfileSpecs.adult.showsShortsTab, isFalse);
      expect(ProfileSpecs.movies.showsShortsTab, isFalse);
      final labels = navItemsForSpec(ProfileSpecs.youtube).map((i) => i.label);
      expect(labels, contains('Shorts'));
    });

    test('items carry both icon states', () {
      for (final spec in ProfileSpecs.all) {
        for (final item in navItemsForSpec(spec)) {
          expect(item.icon, isNotNull);
          expect(item.selectedIcon, isNotNull);
          expect(item.label, isNotEmpty);
        }
      }
    });
  });

  group('dock hide-on-scroll', () {
    test('threshold is dock height + inset + 32dp', () {
      expect(dockHideThreshold(0), Sizes.dockHeight + 32);
      expect(dockHideThreshold(34), Sizes.dockHeight + 34 + 32);
    });

    test('hides past the threshold on the way down, returns on the way up', () {
      final tracker = DockHideTracker(threshold: 108);
      expect(tracker.visible, isTrue);

      expect(tracker.onScroll(60), isFalse); // still under the threshold
      expect(tracker.visible, isTrue);
      expect(tracker.onScroll(140), isTrue); // crossed it going down
      expect(tracker.visible, isFalse);
      expect(tracker.onScroll(600), isFalse); // keeps its state while sinking
      expect(tracker.visible, isFalse);
      expect(tracker.onScroll(590), isTrue); // any upward movement restores it
      expect(tracker.visible, isTrue);
      expect(tracker.onScroll(595), isTrue); // downward again hides again
      expect(tracker.visible, isFalse);
    });

    test('reset forgets the scroll history', () {
      final tracker = DockHideTracker(threshold: 108);
      tracker.onScroll(500);
      tracker.onScroll(480); // up -> visible again
      tracker.reset();
      expect(tracker.visible, isTrue);
      // After a reset the tracker starts from offset 0, so a small bounce
      // cannot immediately hide the dock again.
      expect(tracker.onScroll(4), isFalse);
      expect(tracker.visible, isTrue);
    });
  });

  group('InverseCircleClipper', () {
    test('keeps the corners, cuts the disc', () {
      const clipper = InverseCircleClipper(center: Offset(50, 50), radius: 20);
      final path = clipper.getClip(const Size(100, 100));
      expect(path.contains(const Offset(50, 50)), isFalse); // middle of the hole
      expect(path.contains(const Offset(50, 45)), isFalse); // inside the hole
      expect(path.contains(const Offset(5, 5)), isTrue); // corner survives
      expect(path.contains(const Offset(95, 95)), isTrue);
    });

    test('maxRadius reaches the furthest corner', () {
      final r = InverseCircleClipper.maxRadius(const Size(100, 100), const Offset(50, 50));
      expect(r, closeTo(math.sqrt(50 * 50 + 50 * 50), 0.001));
      final corner = InverseCircleClipper.maxRadius(const Size(100, 100), const Offset(0, 0));
      expect(corner, closeTo(math.sqrt(100 * 100 + 100 * 100), 0.001));
    });

    test('reclips when the circle moves or grows', () {
      const a = InverseCircleClipper(center: Offset(10, 10), radius: 5);
      const b = InverseCircleClipper(center: Offset(10, 10), radius: 6);
      const c = InverseCircleClipper(center: Offset(11, 10), radius: 5);
      expect(a.shouldReclip(b), isTrue);
      expect(a.shouldReclip(c), isTrue);
      expect(a.shouldReclip(a), isFalse);
    });
  });

  group('AppHeader', () {
    Widget host({required ProfileSpec spec, required GlobalKey avatarKey}) {
      final appState = AppState()..profile = spec.id;
      final controller = ProfileController(appState);
      return MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: appState),
          ChangeNotifierProvider.value(value: YoutubeAuth.instance),
          ChangeNotifierProvider.value(value: controller),
        ],
        child: ProfileScope(
          controller: controller,
          child: MaterialApp(
            theme: buildTheme(),
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(size: Size(400, 800), padding: EdgeInsets.only(top: 24)),
                child: AppHeader(avatarKey: avatarKey, onAction: (_) {}),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('sits below the status bar: top = inset + 12dp', (tester) async {
      final avatarKey = GlobalKey();
      await tester.pumpWidget(host(spec: ProfileSpecs.movies, avatarKey: avatarKey));
      await tester.pumpAndSettle();

      final padding = tester.widget<Padding>(
        find.descendant(of: find.byType(AppHeader), matching: find.byType(Padding)).first,
      );
      expect(padding.padding, const EdgeInsets.fromLTRB(16, 36, 8, 8)); // 24 inset + Space.m
      expect(find.text('STREAMIX'), findsOneWidget);
      expect(find.text('Movies'), findsOneWidget);
      expect(avatarKey.currentContext, isNotNull); // reveal origin is mounted
    });

    testWidgets('renders the spec header actions', (tester) async {
      final avatarKey = GlobalKey();
      await tester.pumpWidget(host(spec: ProfileSpecs.movies, avatarKey: avatarKey));
      await tester.pumpAndSettle();
      // Movies declares search + history, no account button.
      expect(find.byTooltip('Search'), findsOneWidget);
      expect(find.byTooltip('History'), findsOneWidget);
      expect(find.byType(YoutubeAccountAction), findsNothing);
    });

    testWidgets('the YouTube spec shows the account action', (tester) async {
      final avatarKey = GlobalKey();
      await tester.pumpWidget(host(spec: ProfileSpecs.youtube, avatarKey: avatarKey));
      await tester.pumpAndSettle();
      expect(find.byType(YoutubeAccountAction), findsOneWidget);
      expect(find.byTooltip('Search'), findsOneWidget);
    });
  });

  group('ThemeReveal', () {
    Future<ui.Image> fakeImage() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = const Color(0xFFFF0000));
      return recorder.endRecording().toImage(8, 8);
    }

    testWidgets('grows the circle, then hands back to the live tree', (tester) async {
      final image = await fakeImage();
      var completed = false;
      await tester.pumpWidget(MaterialApp(
        home: ThemeReveal(
          snapshot: image,
          origin: const Offset(40, 40),
          onCompleted: () => completed = true,
          child: const ColoredBox(color: Color(0xFF000000), child: SizedBox(width: 80, height: 80)),
        ),
      ));
      await tester.pump();

      // Old frame is on screen, clipped to the outside of the circle.
      expect(find.byType(ClipPath), findsOneWidget);
      expect(find.byType(RawImage), findsOneWidget);
      expect(completed, isFalse);

      await tester.pump(const Duration(milliseconds: 200));
      expect(completed, isFalse);

      await tester.pump(const Duration(milliseconds: 300));
      expect(completed, isTrue);
      expect(find.byType(ClipPath), findsNothing);
      expect(find.byType(RawImage), findsNothing);

      image.dispose();
    });

    testWidgets('renders the live tree alone without a snapshot', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: ThemeReveal(
          child: ColoredBox(color: Color(0xFF00FF00), child: SizedBox(width: 80, height: 80)),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(ClipPath), findsNothing);
      expect(find.byType(RawImage), findsNothing);
    });
  });
}
