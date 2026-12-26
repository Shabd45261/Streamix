import '../models.dart';
import 'castle.dart';
import 'pornhat.dart';
import 'provider_registry.dart';
import 'youtube.dart';

/// Resolves playable streams for [item] through whichever backend owns it:
/// CloudStream extensions first (by the `source` tag, `ext:<provider>`), then
/// the built-in scrapers for movies/series, adult, videos and YouTube.
///
/// This is the single lookup shared by every player entry point so extension
/// titles and series episodes (which need [EpisodeItem.data]) resolve the same
/// way from Home, Search, Library, History and the long-press sheet.
Future<List<StreamOption>> resolveStreams(MediaItem item, {EpisodeItem? episode}) async {
  final extension = ProviderRegistry.instance.providerFromSource(item.source);
  if (extension != null) {
    final data = episode?.data.isNotEmpty == true ? episode!.data : item.streamUrl;
    return ProviderRegistry.instance.loadLinks(extension, item.id, data);
  }
  if (item.source.startsWith('ext:')) {
    // Do not silently fall through to the built-in scrapers: an extension
    // title has no meaning there, and a vague "no source" hides the cause.
    throw StateError(
      'The extension "${item.source.substring(4)}" is not loaded. Enable or reinstall it in Settings > Extensions.',
    );
  }
  if (item.isMovieLike) return CastleService.streams(item, episode: episode);
  if (item.type == 'adult') {
    if (item.streamUrl.isNotEmpty) {
      return [
        StreamOption(
          url: item.streamUrl,
          label: 'Auto',
          headers: const {'Referer': 'https://fikfap.com/', 'Origin': 'https://fikfap.com'},
        ),
      ];
    }
    return PornHatService.streams(item.id);
  }
  if (item.streamUrl.isNotEmpty) return [StreamOption(url: item.streamUrl, label: 'Auto')];
  return YoutubeService.streamOptions(item.id);
}
