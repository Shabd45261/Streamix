import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../player_session.dart';
import '../services/playback_resolver.dart';

/// The one place that turns a [MediaItem] into playback.
///
/// Every screen used to repeat "resolve streams, pick headers, open the
/// session" with small differences; the Watch page and the rest of the app
/// call this instead. Streams resolve through [resolveStreams]: CloudStream
/// extensions by `source` tag first, then the built-in scrapers. Returns
/// false when nothing playable could be attached.
Future<bool> openWatch(
  BuildContext context,
  MediaItem item, {
  EpisodeItem? episode,
  Duration? startAt,
}) async {
  final session = context.read<PlayerSession>();
  await session.start(
    item,
    episode: episode,
    startAt: startAt,
    loader: () => resolveStreams(item, episode: episode),
  );
  return session.hasVideo;
}
