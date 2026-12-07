/// Lightweight query expansion so searches keep working when the user
/// doesn't type the exact title ("Men Of Culture" vs "Men Of Culture Ultra").
class Fuzzy {
  static const _stop = {
    'the', 'of', 'a', 'an', 'and', 'in', 'on', 'for', 'to', 'with', 'at', 'by',
    'movie', 'film', 'series', 'video', 'videos', 'shorts', 'short', 'official',
    'trailer', 'full', 'hd', 'ultra', 'part', 'ep', 'episode',
  };

  /// Query variants ordered from most to least specific.
  static List<String> variants(String query) {
    final q = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (q.isEmpty) return const [];
    final out = <String>[];
    void add(String value) {
      final v = value.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (v.isNotEmpty && !out.contains(v) && v.toLowerCase() != 'null') out.add(v);
    }

    add(q);
    final tokens = q.split(' ').where((t) => t.isNotEmpty).toList();
    if (tokens.length > 1) {
      add(tokens.sublist(0, tokens.length - 1).join(' '));
    }
    final significant = tokens.where((t) => !_stop.contains(t.toLowerCase())).toList();
    if (significant.length > 1) add(significant.join(' '));
    if (significant.isNotEmpty) add(significant.first);
    if (tokens.isNotEmpty) add(tokens.first);
    return out;
  }
}
