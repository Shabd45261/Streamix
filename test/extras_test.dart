import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:streamix_app/design/motion.dart';
import 'package:streamix_app/design/ui_settings.dart';
import 'package:streamix_app/theme.dart';
import 'package:streamix_app/widgets/expressive_nav.dart';
import 'package:streamix_app/widgets/primitives/app_message.dart';
import 'package:streamix_app/widgets/primitives/app_sheet.dart';

Widget host(Widget child) => MotionScope(
      calm: true,
      child: MaterialApp(theme: buildTheme(), home: Scaffold(body: child)),
    );

const _items = [
  ExpressiveNavItem(icon: Icons.home_outlined, selectedIcon: Icons.home_rounded, label: 'Home'),
  ExpressiveNavItem(icon: Icons.search_rounded, selectedIcon: Icons.search_rounded, label: 'Search'),
];

void main() {
  group('Dock styles', () {
    Future<void> pumpStyle(WidgetTester tester, DockStyle style) async {
      await tester.pumpWidget(host(ExpressiveNavBar(items: _items, index: 0, onSelect: (_) {}, style: style)));
      await tester.pumpAndSettle();
    }

    testWidgets('pill shows only the selected label', (tester) async {
      await pumpStyle(tester, DockStyle.pill);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Search'), findsNothing);
    });

    testWidgets('labeled shows every label', (tester) async {
      await pumpStyle(tester, DockStyle.labeled);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Search'), findsOneWidget);
    });

    testWidgets('icons only shows no label', (tester) async {
      await pumpStyle(tester, DockStyle.iconsOnly);
      expect(find.text('Home'), findsNothing);
      expect(find.text('Search'), findsNothing);
    });

    testWidgets('classic bar stacks every icon over its label', (tester) async {
      await pumpStyle(tester, DockStyle.classic);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Search'), findsOneWidget);
      // Stacked layout: each label sits in a Column under its icon.
      expect(find.byType(Column), findsWidgets);
    });
  });

  group('Extras', () {
    testWidgets('showAppSheet opens the shared sheet', (tester) async {
      await tester.pumpWidget(host(Builder(
        builder: (context) => TextButton(
          onPressed: () => showAppSheet<void>(context, builder: (_) => const AppSheet(children: [Text('sheet body')])),
          child: const Text('open sheet'),
        ),
      )));
      await tester.tap(find.text('open sheet'));
      await tester.pumpAndSettle();
      expect(find.text('sheet body'), findsOneWidget);
    });

    testWidgets('showAppMessage shows the message with its tone icon', (tester) async {
      await tester.pumpWidget(host(Builder(
        builder: (context) => TextButton(
          onPressed: () => showAppMessage(context, 'saved', tone: AppMessageTone.success),
          child: const Text('notify'),
        ),
      )));
      await tester.tap(find.text('notify'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('saved'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
    });
  });
}
