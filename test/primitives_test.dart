import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streamix_app/design/motion.dart';
import 'package:streamix_app/models.dart';
import 'package:streamix_app/theme.dart';
import 'package:streamix_app/widgets/primitives/primitives.dart';

// Widget tests for the shared primitives — the Flutter equivalent of the
// reference app's @Preview suite. Each test pumps one primitive in the real
// theme and checks its contract.

Widget _wrap(Widget child) => MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: Center(child: child)),
    );

Widget _calm(Widget child, {required bool calm}) => _wrap(MotionScope(calm: calm, child: child));

const _item = MediaItem(
  id: 'm1',
  title: 'Test Movie',
  type: 'movie',
  rating: '8.1',
  subtitle: '2026',
);

const _video = MediaItem(
  id: 'v1',
  title: 'A Video Title That Is Long Enough To Wrap Onto Two Lines',
  type: 'youtube',
  channelName: 'Channel',
  views: '1.2M views',
  uploaded: '2 days ago',
  duration: '12:34',
);

const _short = ShortItem(id: 's1', title: 'A Short', channelName: 'Channel');

void main() {
  group('SpringTap', () {
    testWidgets('fires onTap', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_wrap(
        SpringTap(
          onTap: () => taps++,
          child: const SizedBox(width: 120, height: 60, child: Text('tap me')),
        ),
      ));
      await tester.tap(find.text('tap me'));
      expect(taps, 1);
    });

    testWidgets('scales to the pressed value and springs back', (tester) async {
      await tester.pumpWidget(_calm(
        SpringTap(
          onTap: () {},
          child: const SizedBox(width: 120, height: 60, child: Text('press me')),
        ),
        calm: false,
      ));
      final press = await tester.startGesture(tester.getCenter(find.text('press me')));
      await tester.pump(const Duration(milliseconds: 30)); // register the press
      await tester.pump(const Duration(milliseconds: 60)); // first spring frame
      final down = tester.widget<Transform>(find.descendant(of: find.byType(SpringTap), matching: find.byType(Transform)));
      expect(down.transform.storage[0], lessThan(0.999), reason: 'child should shrink while pressed');

      await press.up();
      await tester.pump(const Duration(milliseconds: 100)); // rebuild + start the release
      await tester.pump(const Duration(milliseconds: 300)); // advance the spring
      final up = tester.widget<Transform>(find.descendant(of: find.byType(SpringTap), matching: find.byType(Transform)));
      expect(up.transform.storage[0], closeTo(1, 0.05), reason: 'child should spring back to 1');
    });

    testWidgets('without a handler it is not interactive', (tester) async {
      await tester.pumpWidget(_wrap(const SpringTap(child: SizedBox(width: 80, height: 40))));
      expect(
        find.descendant(of: find.byType(SpringTap), matching: find.byType(FocusableActionDetector)),
        findsNothing,
      );
    });
  });

  group('Reveal', () {
    test('stagger delay caps at the 8th item', () {
      expect(Reveal.delayFor(0), Duration.zero);
      expect(Reveal.delayFor(3), MotionTokens.revealStep * 3);
      expect(Reveal.delayFor(8), Reveal.delayFor(40), reason: 'delay must stop growing');
      expect(MotionTokens.revealRise, 28);
    });

    testWidgets('item rises and fades in', (tester) async {
      await tester.pumpWidget(_calm(
        Reveal(index: 0, child: const SizedBox(width: 60, height: 60)),
        calm: false,
      ));
      await tester.pump(const Duration(milliseconds: 60));
      final mid = tester.widget<Opacity>(find.descendant(of: find.byType(Reveal), matching: find.byType(Opacity)));
      expect(mid.opacity, greaterThan(0));
      expect(mid.opacity, lessThan(1));

      await tester.pump(const Duration(milliseconds: 500));
      expect(find.descendant(of: find.byType(Reveal), matching: find.byType(Opacity)), findsNothing);
    });

    testWidgets('a late index waits out its stagger', (tester) async {
      await tester.pumpWidget(_calm(
        Reveal(index: 40, child: const SizedBox(width: 60, height: 60)),
        calm: false,
      ));
      await tester.pump(const Duration(milliseconds: 60));
      final early = tester.widget<Opacity>(find.descendant(of: find.byType(Reveal), matching: find.byType(Opacity)));
      expect(early.opacity, 0, reason: 'a late index is still inside its stagger window');
    });

    testWidgets('calm mode shows the child immediately', (tester) async {
      await tester.pumpWidget(_calm(
        Reveal(index: 5, child: const SizedBox(width: 60, height: 60)),
        calm: true,
      ));
      expect(find.descendant(of: find.byType(Reveal), matching: find.byType(Opacity)), findsNothing);
    });
  });

  group('SegmentedGroup', () {
    testWidgets('reports selection and morphs the selected row', (tester) async {
      var value = 'a';
      await tester.pumpWidget(_wrap(StatefulBuilder(
        builder: (context, setState) => SegmentedGroup<String>(
          items: const [
            SegmentedItem(value: 'a', label: 'Alpha'),
            SegmentedItem(value: 'b', label: 'Beta'),
            SegmentedItem(value: 'c', label: 'Gamma'),
          ],
          value: value,
          onChanged: (v) => setState(() => value = v),
        ),
      )));
      await tester.pumpAndSettle();

      BoxDecoration deco(String v) => tester
          .widget<AnimatedContainer>(find.byKey(ValueKey('segmented-$v')))
          .decoration! as BoxDecoration;

      final scheme = Theme.of(tester.element(find.byType(SegmentedGroup<String>))).colorScheme;
      expect(deco('a').color, scheme.primaryContainer, reason: 'first row starts selected');
      expect(deco('b').color, isNot(scheme.primaryContainer));

      // The selected first row is rounded on both ends.
      final radiusA = deco('a').borderRadius as BorderRadius;
      expect(radiusA.topLeft.x, 20);
      expect(radiusA.bottomLeft.x, 20, reason: 'selected row is rounded on both ends');
      // The unselected middle row keeps its 4dp inner corners.
      final radiusB = deco('b').borderRadius as BorderRadius;
      expect(radiusB.topLeft.x, 4);
      expect(radiusB.bottomLeft.x, 4);

      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();

      expect(deco('b').color, scheme.primaryContainer);
      final selectedB = deco('b').borderRadius as BorderRadius;
      expect(selectedB.topLeft.x, 20);
      expect(selectedB.bottomLeft.x, 20, reason: 'selected row morphs to the group radius');
      final deselectedA = deco('a').borderRadius as BorderRadius;
      expect(deselectedA.bottomLeft.x, 4, reason: 'row a loses its bottom rounding when deselected');
    });

    testWidgets('every row is tappable and labelled', (tester) async {
      final taps = <String>[];
      await tester.pumpWidget(_wrap(SegmentedGroup<String>(
        items: const [
          SegmentedItem(value: 'a', label: 'Alpha', icon: Icons.looks_one),
          SegmentedItem(value: 'b', label: 'Beta', icon: Icons.looks_two),
        ],
        value: 'a',
        onChanged: taps.add,
      )));
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.byIcon(Icons.looks_one), findsOneWidget);
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();
      expect(taps, ['b']);
    });
  });

  group('ToggleChip', () {
    testWidgets('fires onTap and shows the selected colour', (tester) async {
      var tapped = false;
      final scheme = buildTheme().colorScheme;
      await tester.pumpWidget(_wrap(ToggleChip(
        label: 'Filter',
        selected: true,
        onTap: () => tapped = true,
      )));
      await tester.pumpAndSettle();

      bool hasColor(Color c) => tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .any((a) => (a.decoration as BoxDecoration?)?.color == c);

      expect(hasColor(scheme.primaryContainer), isTrue);
      await tester.tap(find.text('Filter'));
      expect(tapped, isTrue);

      await tester.pumpWidget(_wrap(const ToggleChip(label: 'Filter', selected: false)));
      await tester.pumpAndSettle();
      expect(hasColor(scheme.primaryContainer), isFalse);
    });
  });

  group('TonalIcon', () {
    testWidgets('renders the plate and fires onTap', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_wrap(TonalIcon(icon: Icons.settings_rounded, onTap: () => taps++)));
      expect(find.byIcon(Icons.settings_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.settings_rounded));
      expect(taps, 1);
    });

    testWidgets('without onTap there is no button semantics', (tester) async {
      await tester.pumpWidget(_wrap(const TonalIcon(icon: Icons.star_rounded)));
      expect(
        find.descendant(of: find.byType(TonalIcon), matching: find.byType(FocusableActionDetector)),
        findsNothing,
      );
    });
  });

  group('Skeletons', () {
    testWidgets('mirror the real card layouts', (tester) async {
      await tester.pumpWidget(_wrap(const SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SkeletonHero(),
            SkeletonLane(kind: SkeletonKind.poster, cards: 3),
            SkeletonLane(kind: SkeletonKind.video, cards: 3),
            SkeletonLane(kind: SkeletonKind.short, cards: 3),
            SkeletonGrid(count: 3, columns: 3),
          ],
        ),
      )));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SkeletonHero), findsOneWidget);
      expect(find.byType(SkeletonLane), findsNWidgets(3));
      expect(find.byType(SkeletonGrid), findsOneWidget);
      expect(find.byType(SkeletonBox), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox()); // stop the shimmer tickers
    });
  });

  group('Cards', () {
    testWidgets('PosterCard shows the title, taps and heroes', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_wrap(PosterCard(item: _item, onTap: () => taps++)));
      await tester.pumpAndSettle();
      expect(find.text('Test Movie'), findsOneWidget);
      expect(find.byType(Hero), findsOneWidget);
      await tester.tap(find.text('Test Movie'));
      expect(taps, 1);
    });

    testWidgets('VideoCard shows title, channel row and duration', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_wrap(VideoCard(item: _video, onTap: () => taps++)));
      await tester.pumpAndSettle();
      expect(find.text(_video.title), findsOneWidget);
      expect(find.textContaining('Channel'), findsOneWidget);
      expect(find.text('12:34'), findsOneWidget);
      await tester.tap(find.byType(VideoCard));
      expect(taps, 1);
    });

    testWidgets('ShortCard shows caption and optional views', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_wrap(ShortCard(item: _short, onTap: () => taps++, showViews: true)));
      await tester.pumpAndSettle();
      expect(find.text('A Short'), findsOneWidget);
      expect(find.text('Channel'), findsOneWidget);
      await tester.tap(find.byType(ShortCard));
      expect(taps, 1);
    });

    testWidgets('ContinueCard reports the resume percentage', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_wrap(ContinueCard(item: _item, progress: .42, onTap: () => taps++)));
      await tester.pumpAndSettle();
      expect(find.textContaining('42%'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(ContinueCard));
      expect(taps, 1);
    });
  });
}
