/// One chapter marker parsed from a description.
class ChapterMark {
  final Duration at;
  final String title;
  const ChapterMark(this.at, this.title);
}

/// Timestamp lines like `1:20 Intro` or `0:00:05 - Cold open`.
final RegExp _chapterPattern = RegExp(
  r'^\s*(\d{1,2}:\d{2}(?::\d{2})?)\s*[-–—•]?\s*(.+)$',
  multiLine: true,
);

/// Extracts chapter markers from a video description. Duplicate timestamps
/// keep the first title; markers are sorted by time.
List<ChapterMark> parseChapters(String description) {
  final out = <ChapterMark>[];
  final seen = <int>{};
  for (final match in _chapterPattern.allMatches(description)) {
    final title = match.group(2)!.trim();
    if (title.isEmpty) continue;
    final parts = match.group(1)!.split(':').map(int.parse).toList();
    final at = parts.length == 3
        ? Duration(hours: parts[0], minutes: parts[1], seconds: parts[2])
        : Duration(minutes: parts[0], seconds: parts[1]);
    if (!seen.add(at.inSeconds)) continue;
    out.add(ChapterMark(at, title));
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

/// The chapter containing [position], or null before the first marker.
ChapterMark? chapterAt(List<ChapterMark> chapters, Duration position) {
  ChapterMark? current;
  for (final c in chapters) {
    if (c.at <= position) {
      current = c;
    } else {
      break;
    }
  }
  return current;
}

/// `m:ss` or `h:mm:ss`.
String clock(Duration d) {
  if (d < Duration.zero) d = Duration.zero;
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}
