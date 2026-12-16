import '../core/constants/app_constants.dart';
import 'musehk_source.dart';

/// Anime source adapter for Ani-One 中文官方動畫頻道 YouTube Playlists
/// (`https://www.youtube.com/@AniOneAnime/playlists`).
///
/// Shares the clean YouTube playlist + direct embed playback engine from [MuseHkSource]
/// so episodes play directly inside `AnimePlayerScreen` without jumping to YouTube.
class AniOneSource extends MuseHkSource {
  AniOneSource({
    super.baseUrl = AppConstants.defaultAniOneBaseUrl,
    super.dio,
  }) : super(
          sourceId: 'anione',
          displayName: 'Ani-One 中文官方動畫 (YouTube)',
          channelHandle: '@AniOneAnime',
          authorLabel: 'Ani-One 中文官方動畫',
        );
}
