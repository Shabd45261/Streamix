class MediaItem {
  final String id;
  final String title;
  final String poster;
  final String backdrop;
  final String logo;
  final String type; // movie, series, youtube, short
  final String subtitle;
  final String description;
  final String streamUrl;
  final String channelName;
  final String channelAvatar;
  final String channelId;
  final String duration;
  final String rating;
  final String views;
  final String uploaded;
  final List<String> genres;
  final List<String> cast;
  final List<String> castPhotos;
  final String trailerId;
  final List<EpisodeItem> episodes;

  /// Which backend produced this item, e.g. `ext:<provider>` for a
  /// CloudStream extension. Empty means the profile's built-in scraper.
  final String source;

  const MediaItem({
    required this.id,
    required this.title,
    this.poster = '',
    this.backdrop = '',
    this.logo = '',
    this.type = 'movie',
    this.subtitle = '',
    this.description = '',
    this.streamUrl = '',
    this.channelName = '',
    this.channelAvatar = '',
    this.channelId = '',
    this.duration = '',
    this.rating = '',
    this.views = '',
    this.uploaded = '',
    this.genres = const [],
    this.cast = const [],
    this.castPhotos = const [],
    this.trailerId = '',
    this.episodes = const [],
    this.source = '',
  });

  bool get isVertical => type == 'short';
  bool get isMovieLike => type == 'movie' || type == 'series';

  MediaItem copyWith({
    String? id,
    String? title,
    String? poster,
    String? backdrop,
    String? logo,
    String? type,
    String? subtitle,
    String? description,
    String? streamUrl,
    String? channelName,
    String? channelAvatar,
    String? channelId,
    String? duration,
    String? rating,
    String? views,
    String? uploaded,
    List<String>? genres,
    List<String>? cast,
    List<String>? castPhotos,
    String? trailerId,
    List<EpisodeItem>? episodes,
    String? source,
  }) {
    return MediaItem(
      id: id ?? this.id,
      title: title ?? this.title,
      poster: poster ?? this.poster,
      backdrop: backdrop ?? this.backdrop,
      logo: logo ?? this.logo,
      type: type ?? this.type,
      subtitle: subtitle ?? this.subtitle,
      description: description ?? this.description,
      streamUrl: streamUrl ?? this.streamUrl,
      channelName: channelName ?? this.channelName,
      channelAvatar: channelAvatar ?? this.channelAvatar,
      channelId: channelId ?? this.channelId,
      duration: duration ?? this.duration,
      rating: rating ?? this.rating,
      views: views ?? this.views,
      uploaded: uploaded ?? this.uploaded,
      genres: genres ?? this.genres,
      cast: cast ?? this.cast,
      castPhotos: castPhotos ?? this.castPhotos,
      trailerId: trailerId ?? this.trailerId,
      episodes: episodes ?? this.episodes,
      source: source ?? this.source,
    );
  }
  String get typeLabel => switch (type) {
        'movie' => 'Movie',
        'series' => 'Series',
        'adult' => 'Adult',
        'youtube' => 'YouTube',
        'short' => 'Short',
        _ => type,
      };
}

class EpisodeItem {
  final String id;
  final String title;
  final int season;
  final int episode;
  final String thumbnail;
  final String description;

  /// Opaque payload a CloudStream provider expects in `loadLinks` (its
  /// `Episode.data`). Empty for the built-in scrapers.
  final String data;

  const EpisodeItem({
    required this.id,
    required this.title,
    this.season = 1,
    this.episode = 1,
    this.thumbnail = '',
    this.description = '',
    this.data = '',
  });
}

class ShortItem {
  final String id;
  final String title;
  final String thumbnail;
  final String streamUrl;
  final String channelName;
  final String channelAvatar;
  final String channelUrl;
  final String channelId;
  final String views;
  final String likes;
  final String comments;
  final String source; // youtube / adult
  const ShortItem({
    required this.id,
    required this.title,
    this.thumbnail = '',
    this.streamUrl = '',
    this.channelName = '',
    this.channelAvatar = '',
    this.channelUrl = '',
    this.channelId = '',
    this.views = '',
    this.likes = '',
    this.comments = '',
    this.source = 'youtube',
  });

  ShortItem copyWith({String? streamUrl, String? channelAvatar, String? channelUrl, String? channelId}) => ShortItem(
        id: id,
        title: title,
        thumbnail: thumbnail,
        streamUrl: streamUrl ?? this.streamUrl,
        channelName: channelName,
        channelAvatar: channelAvatar ?? this.channelAvatar,
        channelUrl: channelUrl ?? this.channelUrl,
        channelId: channelId ?? this.channelId,
        views: views,
        likes: likes,
        comments: comments,
        source: source,
      );
}

class StreamOption {
  final String url;
  final String label;
  final int quality;
  final Map<String, String> headers;

  /// Subtitle tracks the provider returned with this stream.
  final List<SubtitleOption> subtitles;
  const StreamOption({
    required this.url,
    required this.label,
    this.quality = 0,
    this.headers = const {},
    this.subtitles = const [],
  });
}

class SubtitleOption {
  final String url;
  final String lang;
  const SubtitleOption({required this.url, required this.lang});
}
