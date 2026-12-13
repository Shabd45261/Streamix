/// Shared display formatters.
library;

/// Formats a view count for display. The services disagree about the unit:
/// YouTube returns "1.2M views" while FikFap returns "1.2M", so the suffix is
/// only added when it is missing.
String formatViews(String views) {
  final v = views.trim();
  if (v.isEmpty) return '';
  return v.toLowerCase().endsWith('views') ? v : '$v views';
}
