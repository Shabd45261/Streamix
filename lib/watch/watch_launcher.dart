import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../player_session.dart';
import '../profiles/profile_scope.dart';
import '../services/castle.dart';
import '../services/pornhat.dart';
import '../services/youtube.dart';

/// The one place that turns a [MediaItem] into playback.
///
/// Every screen used to repeat "resolve streams, pick headers, open the
/// session" with small differences; the Watch page and the rest of the app
/// call this instead, and the profile's [ContentSource] decides where the
/// streams come from. Returns false when nothing playable was found.
Future<bool> openWatch(
  BuildContext context,
  MediaItem item, {
  EpisodeItem? episode,
  Duration? startAt,
}) async {
  final session = context.read<PlayerSession>();
  final source = ProfileScope.specOf(context).contentSource;
  switch (source) {
    case ContentSource.catalog:
      final streams = await CastleService.streams(item, episode: episode);
      if (streams.isEmpty) return false;
      await session.open(item, streams.first.url, headers: streams.first.headers, qualities: streams, episode: episode, startAt: startAt);
    case ContentSource.youtube:
      final options = await YoutubeService.streamOptions(item.id);
      final url = options.isNotEmpty ? options.first.url : item.streamUrl;
      if (url.isEmpty) return false;
      await session.open(item, url, qualities: options, startAt: startAt);
    case ContentSource.adult:
      if (item.streamUrl.isNotEmpty) {
        await session.open(item, item.streamUrl, headers: const {'Referer': 'https://fikfap.com/', 'Origin': 'https://fikfap.com'}, startAt: startAt);
      } else {
        final streams = await PornHatService.streams(item.id);
        if (streams.isEmpty) return false;
        await session.open(item, streams.first.url, headers: streams.first.headers, qualities: streams, startAt: startAt);
      }
  }
  return true;
}
