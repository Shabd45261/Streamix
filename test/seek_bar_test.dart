import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:streamix_app/player/player_controller.dart';
import 'package:streamix_app/player/seek_bar.dart';
import 'package:streamix_app/utils/chapters.dart';

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 600, child: child),
        ),
      ),
    );

void main() {
  testWidgets('tap seeks to the tapped fraction', (tester) async {
    Duration? committed;
    await tester.pumpWidget(_host(PlayerSeekBar(
      position: Duration.zero,
      duration: const Duration(minutes: 10),
      onChanged: (_) {},
      onChangeEnd: (d) => committed = d,
    )));

    final rect = tester.getRect(find.byType(PlayerSeekBar));
    await tester.tapAt(Offset(rect.center.dx, rect.center.dy));
    await tester.pump();

    expect(committed, isNotNull);
    expect(committed!.inSeconds, closeTo(300, 8));
  });

  testWidgets('keyboard nudges 5 seconds once focused', (tester) async {
    final commits = <Duration>[];
    await tester.pumpWidget(_host(PlayerSeekBar(
      position: const Duration(seconds: 10),
      duration: const Duration(minutes: 2),
      onChanged: (_) {},
      onChangeEnd: commits.add,
    )));

    final rect = tester.getRect(find.byType(PlayerSeekBar));
    await tester.tapAt(Offset(rect.center.dx, rect.center.dy));
    await tester.pump();
    commits.clear();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(commits.last, const Duration(seconds: 15));

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(commits.last, Duration.zero);
  });

  testWidgets('renders buffered spans and chapters without overflow', (tester) async {
    await tester.pumpWidget(_host(PlayerSeekBar(
      position: const Duration(minutes: 1),
      duration: const Duration(minutes: 4),
      buffered: [const PlayerBufferedRange(Duration.zero, Duration(minutes: 2))],
      chapters: parseChapters('0:00 Intro\n1:00 Middle\n2:00 End'),
      onChanged: (_) {},
      onChangeEnd: (_) {},
    )));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.bySemanticsLabel('Seek'), findsOneWidget);
  });

  testWidgets('does not seek when the duration is unknown', (tester) async {
    var called = false;
    await tester.pumpWidget(_host(PlayerSeekBar(
      position: Duration.zero,
      duration: Duration.zero,
      onChanged: (_) => called = true,
      onChangeEnd: (_) => called = true,
    )));
    final rect = tester.getRect(find.byType(PlayerSeekBar));
    await tester.tapAt(rect.center);
    await tester.pump();
    expect(called, isFalse);
  });
}
