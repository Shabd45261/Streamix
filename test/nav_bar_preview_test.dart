import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streamix_app/theme.dart';
import 'package:streamix_app/widgets/expressive_nav.dart';

// Flutter's equivalent of @Preview: small widget previews pumped in dark
// theme, including one over busy content to check the scrim.

const _five = [
  ExpressiveNavItem(icon: Icons.home_outlined, selectedIcon: Icons.home_rounded, label: 'Home'),
  ExpressiveNavItem(icon: Icons.slow_motion_video_outlined, selectedIcon: Icons.slow_motion_video_rounded, label: 'Shorts'),
  ExpressiveNavItem(icon: Icons.search_rounded, selectedIcon: Icons.search_rounded, label: 'Search'),
  ExpressiveNavItem(icon: Icons.video_library_outlined, selectedIcon: Icons.video_library_rounded, label: 'Library'),
  ExpressiveNavItem(icon: Icons.settings_outlined, selectedIcon: Icons.settings_rounded, label: 'Settings'),
];

const _four = [
  ExpressiveNavItem(icon: Icons.home_outlined, selectedIcon: Icons.home_rounded, label: 'Home'),
  ExpressiveNavItem(icon: Icons.search_rounded, selectedIcon: Icons.search_rounded, label: 'Search'),
  ExpressiveNavItem(icon: Icons.video_library_outlined, selectedIcon: Icons.video_library_rounded, label: 'Library'),
  ExpressiveNavItem(icon: Icons.settings_outlined, selectedIcon: Icons.settings_rounded, label: 'Settings'),
];

Widget _preview(List<ExpressiveNavItem> items, int index, {bool busy = false}) {
  return MaterialApp(
    theme: buildTheme(),
    home: Scaffold(
      body: Stack(
        children: [
          if (busy)
            Positioned.fill(
              child: ListView.builder(
                itemCount: 40,
                itemBuilder: (_, i) => Container(
                  height: 64,
                  margin: const EdgeInsets.all(8),
                  color: Color.lerp(Colors.red, Colors.blue, (i % 10) / 10),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Stack(
              children: [
                const Positioned.fill(child: BottomBarScrim()),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  ExpressiveNavBar(items: items, index: index, onSelect: (_) {}),
                ]),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

void main() {
  testWidgets('preview: Home selected (5 items)', (tester) async {
    await tester.pumpWidget(_preview(_five, 0));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsOneWidget);
  });

  testWidgets('preview: Shorts selected (5 items)', (tester) async {
    await tester.pumpWidget(_preview(_five, 1));
    await tester.pumpAndSettle();
    expect(find.text('Shorts'), findsOneWidget);
    expect(find.byIcon(Icons.slow_motion_video_rounded), findsOneWidget);
  });

  testWidgets('preview: Search selected (4 items)', (tester) async {
    await tester.pumpWidget(_preview(_four, 1));
    await tester.pumpAndSettle();
    expect(find.text('Search'), findsOneWidget);
  });

  testWidgets('preview: over busy content (scrim)', (tester) async {
    await tester.pumpWidget(_preview(_five, 2, busy: true));
    await tester.pumpAndSettle();
    expect(find.byType(ExpressiveNavBar), findsOneWidget);
  });
}
