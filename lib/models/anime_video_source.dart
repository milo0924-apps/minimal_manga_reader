/// Type of resolved playable anime video stream.
enum AnimeVideoType {
  /// Direct HLS (`.m3u8`) adaptive video stream.
  hls,

  /// Direct MP4/WebM video file stream.
  mp4,

  /// Clean official YouTube embed (`https://www.youtube.com/embed/<id>`).
  youtubeEmbed,

  /// Fallback clean standalone player iframe URL (never the full host website).
  embedIframe,
}

/// Resolved direct-playable video source for an anime episode.
class AnimeVideoSource {
  const AnimeVideoSource({
    required this.streamUrl,
    required this.type,
    required this.pageUrl,
    this.videoId,
    this.noReferrer = true,
    this.headers = const {},
  });

  /// Direct playable stream URL (`.m3u8`, `.mp4`, or standalone embed URL).
  final String streamUrl;

  /// Stream transport type for selecting the appropriate inline player.
  final AnimeVideoType type;

  /// Original episode web page URL (used only as manual fallback if playback fails).
  final String pageUrl;

  /// Optional platform video identifier (e.g. YouTube 11-character videoId).
  final String? videoId;

  /// Whether the player should strip Referer (`<meta name="referrer" content="never">`).
  final bool noReferrer;

  /// Optional HTTP headers needed when loading the stream/embed.
  final Map<String, String> headers;

  bool get supportsPlaybackSpeed =>
      type == AnimeVideoType.hls || type == AnimeVideoType.mp4;
}
