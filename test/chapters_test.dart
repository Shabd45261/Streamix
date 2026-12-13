import 'package:flutter_test/flutter_test.dart';

import 'package:streamix_app/utils/chapters.dart';

void main() {
  group('parseChapters', () {
    test('reads mm:ss and h:mm:ss lines', () {
      const description = '''
A demo video.

0:00 Intro
1:20 - Setup
1:20:05 Deep dive
''';
      final chapters = parseChapters(description);
      expect(chapters, hasLength(3));
      expect(chapters[0].at, Duration.zero);
      expect(chapters[0].title, 'Intro');
      expect(chapters[1].at, const Duration(minutes: 1, seconds: 20));
      expect(chapters[1].title, 'Setup');
      expect(chapters[2].at, const Duration(hours: 1, minutes: 20, seconds: 5));
    });

    test('ignores prose and de-duplicates timestamps', () {
      const description = '''
10:00 Chapter A
10:00 Chapter B
No timestamp here
''';
      final chapters = parseChapters(description);
      expect(chapters, hasLength(1));
      expect(chapters.single.title, 'Chapter A');
    });

    test('sorts by time', () {
      final chapters = parseChapters('5:00 Two\n0:30 One');
      expect(chapters.map((c) => c.title), ['One', 'Two']);
    });

    test('empty description yields no chapters', () {
      expect(parseChapters(''), isEmpty);
    });
  });

  group('chapterAt', () {
    final chapters = parseChapters('0:00 Intro\n1:00 Middle\n2:00 End');

    test('returns the last marker at or before the position', () {
      expect(chapterAt(chapters, const Duration(seconds: 30))?.title, 'Intro');
      expect(chapterAt(chapters, const Duration(seconds: 90))?.title, 'Middle');
      expect(chapterAt(chapters, const Duration(minutes: 5))?.title, 'End');
    });

    test('null before the first marker', () {
      expect(chapterAt(parseChapters('1:00 Later'), Duration.zero), isNull);
    });
  });

  test('clock formats hours only when needed', () {
    expect(clock(const Duration(seconds: 9)), '0:09');
    expect(clock(const Duration(minutes: 2, seconds: 5)), '2:05');
    expect(clock(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    expect(clock(const Duration(seconds: -4)), '0:00');
  });
}
