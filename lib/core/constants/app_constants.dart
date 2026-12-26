class AppConstants {
  AppConstants._();

  static const String appName = '極簡漫畫';

  /// Current installed app version (kept in sync with `pubspec.yaml` and verified by unit tests).
  static const String appVersion = '1.5.32';
  static const int appBuildNumber = 43;
  static String get fullVersionLabel => 'v$appVersion (Build $appBuildNumber)';

  /// Default GitHub repository (`owner/repo`) used for version & release update checks.
  static const String defaultGitHubRepo = 'milo0924-apps/minimal_manga_reader';
  static const String webAppUrl = 'https://minimalmangareader.vercel.app';
  static const String windowsSetupExeAssetName =
      'minimal-manga-reader-windows-setup.exe';
  static const String windowsPortableZipAssetName =
      'minimal-manga-reader-windows-portable.zip';
  static const String androidArm64ApkAssetName =
      'minimal-manga-reader-arm64-v8a.apk';

  static String latestReleasesPageUrl([String repo = defaultGitHubRepo]) {
    final cleaned = repo.trim().isNotEmpty ? repo.trim() : defaultGitHubRepo;
    return 'https://github.com/$cleaned/releases/latest';
  }

  static String latestReleaseAssetUrl(
    String assetName, [
    String repo = defaultGitHubRepo,
  ]) {
    final cleaned = repo.trim().isNotEmpty ? repo.trim() : defaultGitHubRepo;
    return 'https://github.com/$cleaned/releases/latest/download/$assetName';
  }
  static const String contactDiscordHandle = '108_milo';
  static const String contactHelpMessage =
      '使用上有任何問題、建議，或遇到來源失效需要協助，歡迎隨時透過 Discord 聯絡我！';
  static const String disclaimerText =
      '• 本程式與網頁僅供個人學習、技術交流與非商業性質試用，請於試用後 24 小時內自行刪除，並請支持正版管道。\n'
      '• 本工具僅提供公開網頁內容之瀏覽輔助與介面整理，不儲存、不託管亦不擁有任何漫畫或輕小說之版權。\n'
      '• 若有任何內容涉及版權疑慮或侵權問題，請透過 Discord（108_milo）通知，確認後將盡速協助移除與下架。';

  /// Default base URLs per source (independently configurable in Settings).
  static const String defaultMangaCopyBaseUrl = 'https://www.mangacopy.com';
  static const String defaultMangaDexBaseUrl = 'https://api.mangadex.org';
  static const String defaultManhuaguiBaseUrl = 'https://www.manhuagui.com';
  static const String defaultManhuarenBaseUrl = 'https://www.manhuaren.com';
  static const String defaultLineWebtoonBaseUrl = 'https://www.webtoons.com';
  static const String defaultGuaziBaseUrl = 'https://www.guazimanhua.com';
  static const String defaultKlz9BaseUrl = 'https://jestful.net';
  static const String defaultBilinovelBaseUrl = 'https://www.bilinovel.com';
  static const String defaultEsjZoneBaseUrl = 'https://www.esjzone.cc';
  static const String defaultNovel8BaseUrl = 'https://www.8novel.com';
  static const String defaultLnovelBaseUrl = 'https://lnovel.tw';
  static const String defaultCopyNovelBaseUrl = 'https://www.mangacopy.com';
  static const String defaultNhentaiBaseUrl = 'https://nhentai.net';
  static const String defaultWnacgBaseUrl = 'https://www.wnacg.com';
  static const String defaultJmComicBaseUrl = 'https://18comic.ink';
  static const String defaultGirigiriBaseUrl = 'https://ani.girigirilove.com';
  static const String defaultDm530BaseUrl = 'https://dm530.org';
  static const String defaultAnime1AiBaseUrl = 'https://anime1.ai';
  static const String defaultSourceBaseUrl = defaultMangaCopyBaseUrl;

  /// Default starting URL for the visible interactive in-app web browser.
  static const String defaultWebBrowserUrl = 'https://www.baozimh.com';

  /// Default starting URL for Light Novel WebView browsing.
  static const String defaultNovelWebBrowserUrl = defaultBilinovelBaseUrl;

  /// Default starting URL for Anime WebView browsing.
  static const String defaultAnimeWebBrowserUrl =
      '$defaultGirigiriBaseUrl/home';

  /// Default starting URL for Dark Manga WebView browsing.
  static const String defaultDarkMangaWebBrowserUrl = defaultWnacgBaseUrl;

  static const Map<String, String> defaultSourceBaseUrls = {
    'manhuaren': defaultManhuarenBaseUrl,
    'manhuagui': defaultManhuaguiBaseUrl,
    'mangacopy': defaultMangaCopyBaseUrl,
    'mangadex': defaultMangaDexBaseUrl,
    'linewebtoon': defaultLineWebtoonBaseUrl,
    'guazi': defaultGuaziBaseUrl,
    'klz9': defaultKlz9BaseUrl,
    'mock': defaultMangaCopyBaseUrl,
    'bilinovel': defaultBilinovelBaseUrl,
    'esjzone': defaultEsjZoneBaseUrl,
    '8novel': defaultNovel8BaseUrl,
    'lnovel': defaultLnovelBaseUrl,
    'copynovel': defaultCopyNovelBaseUrl,
    'mock_novel': defaultCopyNovelBaseUrl,
    'nhentai': defaultNhentaiBaseUrl,
    'wnacg': defaultWnacgBaseUrl,
    'jmcomic': defaultJmComicBaseUrl,
    'girigiri': defaultGirigiriBaseUrl,
    'dm530': defaultDm530BaseUrl,
    'anime1ai': defaultAnime1AiBaseUrl,
  };

  /// Mobile browser User-Agent used for web-based sources and image loading.
  static const String mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36';

  /// Descriptive User-Agent recommended by the official MangaDex REST API.
  static const String mangaDexUserAgent =
      'MinimalMangaReader/0.1 (personal-use)';

  /// Default number of upcoming pages to pre-fetch in the Reader.
  static const int prefetchAheadCount = 10;

  /// Hive box names.
  static const String bookshelfBoxName = 'bookshelf_box';
  static const String settingsBoxName = 'settings_box';
  static const String searchHistoryBoxName = 'search_history_box';
  static const String downloadsBoxName = 'downloads_box';
  static const String webBookmarksBoxName = 'web_bookmarks_box';

  /// Helper to generate default headers with Referer matching the active base URL.
  static Map<String, String> buildDefaultHeaders(String baseUrl) {
    final normalized = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
    return {
      'User-Agent': mobileUserAgent,
      'Referer': normalized,
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8',
      'Accept-Language': 'zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7',
    };
  }
}
