import '../core/constants/app_constants.dart';

enum AppContentMode {
  /// 漫畫模式
  manga,

  /// 輕小說模式
  novel,

  /// 動畫區模式
  anime,

  /// 暗黑漫模式（同人誌／成人漫畫）
  darkManga,
}

enum NovelReaderTheme {
  /// 深色 AMOLED（夜間閱讀）
  dark,

  /// 護眼米黃（羊皮紙）
  sepia,

  /// 淺色紙張
  light,

  /// 柔綠護眼
  sage,
}

enum ReadingMode {
  /// 條漫模式：垂直無縫捲動
  webtoon,

  /// 日漫模式：左右翻頁，支援雙指縮放
  manga,
}

enum AppThemePreference {
  system,
  light,
  dark,
}

enum MangaViewMode {
  /// 小圖示（緊湊多欄）
  compactGrid,

  /// 中圖示（標準網格）
  mediumGrid,

  /// 大圖示（寬版大封面）
  largeGrid,

  /// 詳細資料（橫向卡片：作者、狀態、進度、標籤）
  detailedList,
}

enum BookshelfSortOrder {
  /// 最近閱讀優先
  recentlyRead,

  /// 最新更新（有 NEW 更新優先）
  latestUpdate,

  /// 加入書架時間（最新加入優先）
  addedAt,

  /// 書名排序
  titleAsc,
}

enum WebtoonAspectMode {
  /// 滿版寬度（100%）
  fullWidth,

  /// 4:3 畫面比例（專為摺疊大螢幕如 Z Fold 6 優化）
  ratio4x3,

  /// 9:16 條漫比例（接近一般直立手機比例）
  ratio9x16,

  /// 自訂寬度比例（45% ~ 100%）
  custom,
}

/// Thumbnail grid size options for single-chapter Dark Manga preview.
enum DarkThumbnailSize {
  /// 小圖示（較多欄）
  small,

  /// 中圖示（預設）
  medium,

  /// 大圖示（較少欄，細節較大）
  large,
}

/// Reading layout for Light Novels: horizontal page-by-page turning (default)
/// vs vertical continuous scrolling (條頁拉動).
enum NovelReadingMode {
  /// 翻頁模式（擷頁／橫向分頁，預設）
  paged,

  /// 條頁拉動模式（直向捲動）
  scroll,
}

class ReaderSettings {
  const ReaderSettings({
    this.contentMode = AppContentMode.manga,
    this.readingMode = ReadingMode.webtoon,
    this.autoSwitchReadingMode = false,
    this.rightToLeft = true,
    this.doublePageSpread = false,
    this.enableDoubleTapZoom = true,
    this.doubleTapZoomScale = 2.0,
    this.prefetchAheadCount = AppConstants.prefetchAheadCount,
    this.prefetchNextChapter = true,
    this.brightness = 1.0,
    this.showBrightnessBar = true,
    this.showPageBar = true,
    this.webtoonAspectMode = WebtoonAspectMode.fullWidth,
    this.webtoonWidthFraction = 0.55,
    this.bookshelfViewMode = MangaViewMode.mediumGrid,
    this.searchViewMode = MangaViewMode.detailedList,
    this.historyViewMode = MangaViewMode.detailedList,
    this.bookshelfSortOrder = BookshelfSortOrder.recentlyRead,
    this.chapterGridColumns = 1,
    this.acceptedDarkMangaWarning = false,
    this.hideDarkManga = false,
    this.hasSeenWebOnboarding = false,
    this.darkMangaShowThumbnails = true,
    this.darkThumbnailSize = DarkThumbnailSize.medium,
    this.webHomeUrls = const {},
    this.sourceBaseUrls = AppConstants.defaultSourceBaseUrls,
    this.activeSourceId = 'manhuaren',
    this.activeNovelSourceId = 'bilinovel',
    this.activeAnimeSourceId = 'girigiri',
    this.activeDarkMangaSourceId = 'nhentai',
    this.sourceOrderByMode = const {},
    this.showMockSources = false,
    this.novelFontSize = 18.0,
    this.novelLineHeight = 1.75,
    this.novelReaderTheme = NovelReaderTheme.dark,
    this.novelReadingMode = NovelReadingMode.paged,
    this.novelShowVolumeTotalPages = false,
    this.preferTraditionalChinese = true,
    this.themePreference = AppThemePreference.dark,
    this.githubRepo = AppConstants.defaultGitHubRepo,
    this.githubToken = '',
    this.autoCheckUpdateOnStartup = true,
    this.autoRefreshBookshelfOnStartup = true,
    this.backgroundUpdateCheckEnabled = false,
    this.backgroundUpdateIntervalHours = 6,
    this.backgroundUpdateWifiOnly = false,
    this.backgroundUpdateModes = defaultBackgroundUpdateModes,
    this.ignoredUpdateVersion = '',
  });

  static const List<int> supportedBackgroundUpdateIntervals = [1, 3, 6, 12, 24];
  static const List<AppContentMode> defaultBackgroundUpdateModes = [
    AppContentMode.manga,
    AppContentMode.novel,
    AppContentMode.anime,
  ];

  /// Current global content mode: Manga vs Light Novel.
  final AppContentMode contentMode;

  final ReadingMode readingMode;

  /// Automatically chooses Webtoon (條漫) vs Manga (日漫) based on comic type/source/tags.
  final bool autoSwitchReadingMode;

  final bool rightToLeft;

  /// Double-page spread mode for Manga (horizontal) mode — ideal on Z Fold 6 inner screen.
  final bool doublePageSpread;

  /// Whether double-tapping the manga/webtoon viewport toggles quick zoom.
  final bool enableDoubleTapZoom;

  /// Target zoom scale when double-tap zoom is triggered (1.25x .. 4.0x).
  final double doubleTapZoomScale;

  /// Number of upcoming manga pages to pre-fetch in background (0 = off, up to 20).
  final int prefetchAheadCount;

  /// Whether to pre-fetch the next chapter's page list & initial images near chapter end.
  final bool prefetchNextChapter;

  /// Software brightness multiplier inside Reader UI (0.25 = dimmest, 1.0 = full).
  final double brightness;

  /// Whether the brightness slider bar is expanded in the Reader bottom HUD.
  final bool showBrightnessBar;

  /// Whether the page progress slider bar is shown in the Reader bottom HUD.
  final bool showPageBar;

  /// Aspect / width mode for Webtoon reading (fullWidth, 4:3, 9:16, or custom fraction).
  final WebtoonAspectMode webtoonAspectMode;

  /// Custom width fraction (0.45..1.0) used when [webtoonAspectMode] is [WebtoonAspectMode.custom].
  final double webtoonWidthFraction;

  final MangaViewMode bookshelfViewMode;
  final MangaViewMode searchViewMode;
  final MangaViewMode historyViewMode;
  final BookshelfSortOrder bookshelfSortOrder;

  /// Number of chapters per row in MangaDetailScreen (1 = detailed list, 2..5 = multi-column grid).
  final int chapterGridColumns;

  /// Whether the user has accepted the 18+ adult content warning before entering Dark Manga mode.
  final bool acceptedDarkMangaWarning;

  /// When true, hides the Dark Manga mode entry button on the Bookshelf to prevent accidental taps or shoulder-surfing.
  final bool hideDarkManga;

  /// Whether the first-time Web/PWA onboarding prompt has already been shown.
  final bool hasSeenWebOnboarding;

  /// When viewing a single-chapter Dark Manga detail page, display a page thumbnail grid instead of a single chapter button.
  final bool darkMangaShowThumbnails;

  /// Thumbnail size preset (small / medium / large) for single-chapter Dark Manga preview.
  final DarkThumbnailSize darkThumbnailSize;

  /// User-customized homepage URLs for Web Browser mode keyed by [AppContentMode.name].
  final Map<String, String> webHomeUrls;

  /// Independent configurable Base URL per sourceId (e.g. mangacopy, mangadex, manhuagui, manhuaren, copynovel, mock).
  final Map<String, String> sourceBaseUrls;

  /// Currently selected MangaSource id for Manga Search / browsing.
  final String activeSourceId;

  /// Currently selected Novel source id for Light Novel Search / browsing.
  final String activeNovelSourceId;

  /// Currently selected Anime source id for Anime Search / browsing.
  final String activeAnimeSourceId;

  /// Currently selected Dark Manga source id for Dark Manga Search / browsing.
  final String activeDarkMangaSourceId;

  /// User-customized source display order per content mode (`manga`, `novel`, `darkManga`).
  final Map<String, List<String>> sourceOrderByMode;

  /// Whether offline test/mock sources are shown in Search & Settings (hidden by default).
  final bool showMockSources;

  /// Font size (sp) inside NovelReaderScreen (14.0..28.0).
  final double novelFontSize;

  /// Line height multiplier inside NovelReaderScreen (1.4..2.2).
  final double novelLineHeight;

  /// Reading background/text color theme inside NovelReaderScreen.
  final NovelReaderTheme novelReaderTheme;

  /// Horizontal paged turning (`paged`, default) vs vertical scroll (`scroll`) inside NovelReaderScreen.
  final NovelReadingMode novelReadingMode;

  /// When true, NovelReaderScreen displays cumulative page numbers across the
  /// entire loaded volume instead of only the current section.
  final bool novelShowVolumeTotalPages;

  /// When true (default), all titles, chapter names, and novel prose are displayed
  /// in Traditional Chinese; toggling switches to Simplified Chinese.
  final bool preferTraditionalChinese;

  final AppThemePreference themePreference;

  /// GitHub repository (`owner/repo`) used for latest version & APK update checks.
  final String githubRepo;

  /// Optional GitHub Personal Access Token (Contents: Read) for Private Repos.
  final String githubToken;

  /// Whether to automatically check GitHub for updates when the app launches.
  final bool autoCheckUpdateOnStartup;

  /// Whether to automatically check favorited bookshelf items for new chapters on app launch.
  final bool autoRefreshBookshelfOnStartup;

  /// Whether periodic background bookshelf update checks & system notifications are enabled.
  final bool backgroundUpdateCheckEnabled;

  /// Interval in hours between automatic background bookshelf checks (1, 3, 6, 12, 24).
  final int backgroundUpdateIntervalHours;

  /// When true on Android, WorkManager waits for an unmetered (Wi-Fi) network.
  final bool backgroundUpdateWifiOnly;

  /// Content modes included in periodic background bookshelf update checks.
  /// Defaults to Manga + Light Novel + Anime (Dark Manga excluded by default for privacy).
  final List<AppContentMode> backgroundUpdateModes;

  /// Effective monitored modes respecting [hideDarkManga].
  List<AppContentMode> get effectiveBackgroundUpdateModes {
    final filtered = backgroundUpdateModes
        .where((m) => !(hideDarkManga && m == AppContentMode.darkManga))
        .toList(growable: false);
    if (filtered.isNotEmpty) return filtered;
    return const [AppContentMode.manga];
  }

  /// Version string dismissed via "略過此版本" in the startup update dialog.
  final String ignoredUpdateVersion;

  bool get isNovelMode => contentMode == AppContentMode.novel;
  bool get isAnimeMode => contentMode == AppContentMode.anime;
  bool get isDarkMangaMode => contentMode == AppContentMode.darkManga;

  /// Returns the active source id corresponding to the current [contentMode].
  String get currentModeSourceId {
    switch (contentMode) {
      case AppContentMode.manga:
        return activeSourceId;
      case AppContentMode.novel:
        return activeNovelSourceId;
      case AppContentMode.anime:
        return activeAnimeSourceId;
      case AppContentMode.darkManga:
        return activeDarkMangaSourceId;
    }
  }

  List<String> sourceOrderFor(AppContentMode mode) =>
      sourceOrderByMode[mode.name] ?? const [];

  /// Returns the configured Base URL for [sourceId], falling back to defaults.
  String baseUrlFor(String sourceId) {
    final saved = sourceBaseUrls[sourceId]?.trim();
    if (saved != null && saved.isNotEmpty) return saved;
    return AppConstants.defaultSourceBaseUrls[sourceId] ??
        AppConstants.defaultSourceBaseUrl;
  }

  /// Convenience getter for the active source's Base URL.
  String get sourceBaseUrl => baseUrlFor(currentModeSourceId);

  /// Default Web Browser homepage URL for [mode] when no custom URL is saved.
  static String defaultWebHomeUrlFor(AppContentMode mode) {
    switch (mode) {
      case AppContentMode.novel:
        return AppConstants.defaultNovelWebBrowserUrl;
      case AppContentMode.anime:
        return AppConstants.defaultAnimeWebBrowserUrl;
      case AppContentMode.darkManga:
        return AppConstants.defaultDarkMangaWebBrowserUrl;
      case AppContentMode.manga:
        return AppConstants.defaultWebBrowserUrl;
    }
  }

  /// Returns the effective Web Browser homepage URL for [mode].
  String webHomeUrlFor(AppContentMode mode) {
    final saved = webHomeUrls[mode.name]?.trim();
    if (saved != null && saved.isNotEmpty) return saved;
    return defaultWebHomeUrlFor(mode);
  }

  ReaderSettings copyWith({
    AppContentMode? contentMode,
    ReadingMode? readingMode,
    bool? autoSwitchReadingMode,
    bool? rightToLeft,
    bool? doublePageSpread,
    bool? enableDoubleTapZoom,
    double? doubleTapZoomScale,
    int? prefetchAheadCount,
    bool? prefetchNextChapter,
    double? brightness,
    bool? showBrightnessBar,
    bool? showPageBar,
    WebtoonAspectMode? webtoonAspectMode,
    double? webtoonWidthFraction,
    MangaViewMode? bookshelfViewMode,
    MangaViewMode? searchViewMode,
    MangaViewMode? historyViewMode,
    BookshelfSortOrder? bookshelfSortOrder,
    int? chapterGridColumns,
    bool? acceptedDarkMangaWarning,
    bool? hideDarkManga,
    bool? hasSeenWebOnboarding,
    bool? darkMangaShowThumbnails,
    DarkThumbnailSize? darkThumbnailSize,
    Map<String, String>? webHomeUrls,
    Map<String, String>? sourceBaseUrls,
    String? activeSourceId,
    String? activeNovelSourceId,
    String? activeAnimeSourceId,
    String? activeDarkMangaSourceId,
    Map<String, List<String>>? sourceOrderByMode,
    bool? showMockSources,
    double? novelFontSize,
    double? novelLineHeight,
    NovelReaderTheme? novelReaderTheme,
    NovelReadingMode? novelReadingMode,
    bool? novelShowVolumeTotalPages,
    bool? preferTraditionalChinese,
    AppThemePreference? themePreference,
    String? githubRepo,
    String? githubToken,
    bool? autoCheckUpdateOnStartup,
    bool? autoRefreshBookshelfOnStartup,
    bool? backgroundUpdateCheckEnabled,
    int? backgroundUpdateIntervalHours,
    bool? backgroundUpdateWifiOnly,
    List<AppContentMode>? backgroundUpdateModes,
    String? ignoredUpdateVersion,
  }) {
    return ReaderSettings(
      contentMode: contentMode ?? this.contentMode,
      readingMode: readingMode ?? this.readingMode,
      autoSwitchReadingMode:
          autoSwitchReadingMode ?? this.autoSwitchReadingMode,
      rightToLeft: rightToLeft ?? this.rightToLeft,
      doublePageSpread: doublePageSpread ?? this.doublePageSpread,
      enableDoubleTapZoom: enableDoubleTapZoom ?? this.enableDoubleTapZoom,
      doubleTapZoomScale: doubleTapZoomScale ?? this.doubleTapZoomScale,
      prefetchAheadCount: prefetchAheadCount ?? this.prefetchAheadCount,
      prefetchNextChapter: prefetchNextChapter ?? this.prefetchNextChapter,
      brightness: brightness ?? this.brightness,
      showBrightnessBar: showBrightnessBar ?? this.showBrightnessBar,
      showPageBar: showPageBar ?? this.showPageBar,
      webtoonAspectMode: webtoonAspectMode ?? this.webtoonAspectMode,
      webtoonWidthFraction: webtoonWidthFraction ?? this.webtoonWidthFraction,
      bookshelfViewMode: bookshelfViewMode ?? this.bookshelfViewMode,
      searchViewMode: searchViewMode ?? this.searchViewMode,
      historyViewMode: historyViewMode ?? this.historyViewMode,
      bookshelfSortOrder: bookshelfSortOrder ?? this.bookshelfSortOrder,
      chapterGridColumns: chapterGridColumns ?? this.chapterGridColumns,
      acceptedDarkMangaWarning:
          acceptedDarkMangaWarning ?? this.acceptedDarkMangaWarning,
      hideDarkManga: hideDarkManga ?? this.hideDarkManga,
      hasSeenWebOnboarding:
          hasSeenWebOnboarding ?? this.hasSeenWebOnboarding,
      darkMangaShowThumbnails:
          darkMangaShowThumbnails ?? this.darkMangaShowThumbnails,
      darkThumbnailSize: darkThumbnailSize ?? this.darkThumbnailSize,
      webHomeUrls: webHomeUrls ?? this.webHomeUrls,
      sourceBaseUrls: sourceBaseUrls ?? this.sourceBaseUrls,
      activeSourceId: activeSourceId ?? this.activeSourceId,
      activeNovelSourceId: activeNovelSourceId ?? this.activeNovelSourceId,
      activeAnimeSourceId: activeAnimeSourceId ?? this.activeAnimeSourceId,
      activeDarkMangaSourceId:
          activeDarkMangaSourceId ?? this.activeDarkMangaSourceId,
      sourceOrderByMode: sourceOrderByMode ?? this.sourceOrderByMode,
      showMockSources: showMockSources ?? this.showMockSources,
      novelFontSize: novelFontSize ?? this.novelFontSize,
      novelLineHeight: novelLineHeight ?? this.novelLineHeight,
      novelReaderTheme: novelReaderTheme ?? this.novelReaderTheme,
      novelReadingMode: novelReadingMode ?? this.novelReadingMode,
      novelShowVolumeTotalPages:
          novelShowVolumeTotalPages ?? this.novelShowVolumeTotalPages,
      preferTraditionalChinese:
          preferTraditionalChinese ?? this.preferTraditionalChinese,
      themePreference: themePreference ?? this.themePreference,
      githubRepo: githubRepo ?? this.githubRepo,
      githubToken: githubToken ?? this.githubToken,
      autoCheckUpdateOnStartup:
          autoCheckUpdateOnStartup ?? this.autoCheckUpdateOnStartup,
      autoRefreshBookshelfOnStartup:
          autoRefreshBookshelfOnStartup ?? this.autoRefreshBookshelfOnStartup,
      backgroundUpdateCheckEnabled:
          backgroundUpdateCheckEnabled ?? this.backgroundUpdateCheckEnabled,
      backgroundUpdateIntervalHours:
          backgroundUpdateIntervalHours ?? this.backgroundUpdateIntervalHours,
      backgroundUpdateWifiOnly:
          backgroundUpdateWifiOnly ?? this.backgroundUpdateWifiOnly,
      backgroundUpdateModes:
          backgroundUpdateModes ?? this.backgroundUpdateModes,
      ignoredUpdateVersion: ignoredUpdateVersion ?? this.ignoredUpdateVersion,
    );
  }

  ReaderSettings withBaseUrlFor(String sourceId, String url) {
    final next = Map<String, String>.from(sourceBaseUrls);
    next[sourceId] = url.trim();
    return copyWith(sourceBaseUrls: next);
  }

  Map<String, dynamic> toJson() => {
        'contentMode': contentMode.name,
        'readingMode': readingMode.name,
        'autoSwitchReadingMode': autoSwitchReadingMode,
        'rightToLeft': rightToLeft,
        'doublePageSpread': doublePageSpread,
        'enableDoubleTapZoom': enableDoubleTapZoom,
        'doubleTapZoomScale': doubleTapZoomScale,
        'prefetchAheadCount': prefetchAheadCount,
        'prefetchNextChapter': prefetchNextChapter,
        'brightness': brightness,
        'showBrightnessBar': showBrightnessBar,
        'showPageBar': showPageBar,
        'webtoonAspectMode': webtoonAspectMode.name,
        'webtoonWidthFraction': webtoonWidthFraction,
        'bookshelfViewMode': bookshelfViewMode.name,
        'searchViewMode': searchViewMode.name,
        'historyViewMode': historyViewMode.name,
        'bookshelfSortOrder': bookshelfSortOrder.name,
        'chapterGridColumns': chapterGridColumns,
        'acceptedDarkMangaWarning': acceptedDarkMangaWarning,
        'hideDarkManga': hideDarkManga,
        'hasSeenWebOnboarding': hasSeenWebOnboarding,
        'darkMangaShowThumbnails': darkMangaShowThumbnails,
        'darkThumbnailSize': darkThumbnailSize.name,
        'webHomeUrls': webHomeUrls,
        'sourceBaseUrls': sourceBaseUrls,
        'activeSourceId': activeSourceId,
        'activeNovelSourceId': activeNovelSourceId,
        'activeAnimeSourceId': activeAnimeSourceId,
        'activeDarkMangaSourceId': activeDarkMangaSourceId,
        'sourceOrderByMode': sourceOrderByMode,
        'showMockSources': showMockSources,
        'novelFontSize': novelFontSize,
        'novelLineHeight': novelLineHeight,
        'novelReaderTheme': novelReaderTheme.name,
        'novelReadingMode': novelReadingMode.name,
        'novelShowVolumeTotalPages': novelShowVolumeTotalPages,
        'preferTraditionalChinese': preferTraditionalChinese,
        'themePreference': themePreference.name,
        'githubRepo': githubRepo,
        'githubRepoSchemaVersion': 2,
        'githubToken': githubToken,
        'autoCheckUpdateOnStartup': autoCheckUpdateOnStartup,
        'autoRefreshBookshelfOnStartup': autoRefreshBookshelfOnStartup,
        'backgroundUpdateCheckEnabled': backgroundUpdateCheckEnabled,
        'backgroundUpdateIntervalHours': backgroundUpdateIntervalHours,
        'backgroundUpdateWifiOnly': backgroundUpdateWifiOnly,
        'backgroundUpdateModes':
            backgroundUpdateModes.map((m) => m.name).toList(growable: false),
        'ignoredUpdateVersion': ignoredUpdateVersion,
      };

  /// Export-safe JSON that omits sensitive credentials (e.g. [githubToken]).
  Map<String, dynamic> toBackupJson() {
    final map = toJson();
    map.remove('githubToken');
    return map;
  }

  /// Cloud-sync JSON that omits sensitive credentials AND per-device
  /// reading experience, display layout, and appearance theme settings
  /// so each device keeps settings suited to its own screen.
  Map<String, dynamic> toCloudSyncJson() {
    return {
      'sourceBaseUrls': sourceBaseUrls,
      'sourceOrderByMode': sourceOrderByMode,
      'acceptedDarkMangaWarning': acceptedDarkMangaWarning,
      'bookshelfSortOrder': bookshelfSortOrder.name,
      'contentMode': contentMode.name,
      'activeSourceId': activeSourceId,
      'activeNovelSourceId': activeNovelSourceId,
      'activeAnimeSourceId': activeAnimeSourceId,
      'activeDarkMangaSourceId': activeDarkMangaSourceId,
      'showMockSources': showMockSources,
      'githubRepo': githubRepo,
      'githubRepoSchemaVersion': 2,
      'autoCheckUpdateOnStartup': autoCheckUpdateOnStartup,
      'autoRefreshBookshelfOnStartup': autoRefreshBookshelfOnStartup,
    };
  }

  /// Applies only non-display account/source settings from [remote] while
  /// preserving this device's reading experience, display layout, and theme.
  ReaderSettings mergeAccountPreferencesFrom(ReaderSettings remote) {
    return copyWith(
      sourceBaseUrls: remote.sourceBaseUrls,
      sourceOrderByMode: remote.sourceOrderByMode,
      acceptedDarkMangaWarning:
          acceptedDarkMangaWarning || remote.acceptedDarkMangaWarning,
      bookshelfSortOrder: remote.bookshelfSortOrder,
      contentMode: remote.contentMode,
      activeSourceId: remote.activeSourceId,
      activeNovelSourceId: remote.activeNovelSourceId,
      activeAnimeSourceId: remote.activeAnimeSourceId,
      activeDarkMangaSourceId: remote.activeDarkMangaSourceId,
      showMockSources: remote.showMockSources,
      preferTraditionalChinese: remote.preferTraditionalChinese,
      githubRepo: remote.githubRepo,
      autoCheckUpdateOnStartup: remote.autoCheckUpdateOnStartup,
      autoRefreshBookshelfOnStartup: remote.autoRefreshBookshelfOnStartup,
    );
  }

  factory ReaderSettings.fromJson(Map<String, dynamic> json) {
    final activeId = json['activeSourceId'] as String? ?? 'manhuaren';
    final activeNovelId =
        json['activeNovelSourceId'] as String? ?? 'bilinovel';
    final rawAnimeId = json['activeAnimeSourceId'] as String? ?? 'girigiri';
    final activeAnimeId = (rawAnimeId == 'anigamer' ||
            rawAnimeId == 'mikan' ||
            rawAnimeId == 'musehk' ||
            rawAnimeId == 'anione')
        ? 'girigiri'
        : rawAnimeId;
    final activeDarkMangaId =
        json['activeDarkMangaSourceId'] as String? ?? 'nhentai';

    final parsedOrder = <String, List<String>>{};
    final rawOrder = json['sourceOrderByMode'];
    if (rawOrder is Map) {
      rawOrder.forEach((k, v) {
        if (v is List) {
          parsedOrder[k.toString()] =
              v.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
        }
      });
    }

    final mergedUrls = Map<String, String>.from(
      AppConstants.defaultSourceBaseUrls,
    );
    final rawMap = json['sourceBaseUrls'];
    if (rawMap is Map) {
      rawMap.forEach((k, v) {
        final key = k.toString();
        final val = v?.toString().trim() ?? '';
        if (key.isNotEmpty && val.isNotEmpty) {
          mergedUrls[key] = val;
        }
      });
    } else {
      final legacyUrl = (json['sourceBaseUrl'] as String?)?.trim() ?? '';
      if (legacyUrl.isNotEmpty) {
        mergedUrls[activeId] = legacyUrl;
      }
    }

    final parsedWebHomeUrls = <String, String>{};
    final rawWebHomes = json['webHomeUrls'];
    if (rawWebHomes is Map) {
      rawWebHomes.forEach((k, v) {
        final key = k.toString().trim();
        final val = v?.toString().trim() ?? '';
        if (key.isNotEmpty && val.isNotEmpty) {
          parsedWebHomeUrls[key] = val;
        }
      });
    }

    return ReaderSettings(
      contentMode: AppContentMode.values.firstWhere(
        (m) => m.name == json['contentMode'],
        orElse: () => AppContentMode.manga,
      ),
      readingMode: ReadingMode.values.firstWhere(
        (m) => m.name == json['readingMode'],
        orElse: () => ReadingMode.webtoon,
      ),
      autoSwitchReadingMode: json['autoSwitchReadingMode'] as bool? ?? false,
      rightToLeft: json['rightToLeft'] as bool? ?? true,
      doublePageSpread: json['doublePageSpread'] as bool? ?? false,
      enableDoubleTapZoom: json['enableDoubleTapZoom'] as bool? ?? true,
      doubleTapZoomScale:
          ((json['doubleTapZoomScale'] as num?)?.toDouble() ?? 2.0)
              .clamp(1.25, 4.0),
      prefetchAheadCount:
          ((json['prefetchAheadCount'] as num?)?.toInt() ??
                  AppConstants.prefetchAheadCount)
              .clamp(0, 30),
      prefetchNextChapter: json['prefetchNextChapter'] as bool? ?? true,
      brightness: ((json['brightness'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.25, 1.0),
      showBrightnessBar: json['showBrightnessBar'] as bool? ?? true,
      showPageBar: json['showPageBar'] as bool? ?? true,
      webtoonAspectMode: WebtoonAspectMode.values.firstWhere(
        (m) => m.name == json['webtoonAspectMode'],
        orElse: () => WebtoonAspectMode.fullWidth,
      ),
      webtoonWidthFraction:
          ((json['webtoonWidthFraction'] as num?)?.toDouble() ?? 0.55)
              .clamp(0.25, 1.0),
      bookshelfViewMode: MangaViewMode.values.firstWhere(
        (m) => m.name == json['bookshelfViewMode'],
        orElse: () => MangaViewMode.mediumGrid,
      ),
      searchViewMode: MangaViewMode.values.firstWhere(
        (m) => m.name == json['searchViewMode'],
        orElse: () => MangaViewMode.detailedList,
      ),
      historyViewMode: MangaViewMode.values.firstWhere(
        (m) => m.name == json['historyViewMode'],
        orElse: () => MangaViewMode.detailedList,
      ),
      bookshelfSortOrder: BookshelfSortOrder.values.firstWhere(
        (s) => s.name == json['bookshelfSortOrder'],
        orElse: () => BookshelfSortOrder.recentlyRead,
      ),
      chapterGridColumns:
          ((json['chapterGridColumns'] as num?)?.toInt() ?? 1).clamp(1, 5),
      acceptedDarkMangaWarning:
          json['acceptedDarkMangaWarning'] as bool? ?? false,
      hideDarkManga: json['hideDarkManga'] as bool? ?? false,
      hasSeenWebOnboarding: json['hasSeenWebOnboarding'] as bool? ?? false,
      darkMangaShowThumbnails:
          json['darkMangaShowThumbnails'] as bool? ?? true,
      darkThumbnailSize: DarkThumbnailSize.values.firstWhere(
        (s) => s.name == json['darkThumbnailSize'],
        orElse: () => DarkThumbnailSize.medium,
      ),
      webHomeUrls: parsedWebHomeUrls,
      sourceBaseUrls: mergedUrls,
      activeSourceId: activeId,
      activeNovelSourceId: activeNovelId,
      activeAnimeSourceId: activeAnimeId,
      activeDarkMangaSourceId: activeDarkMangaId,
      sourceOrderByMode: parsedOrder,
      showMockSources: json['showMockSources'] as bool? ?? false,
      novelFontSize: ((json['novelFontSize'] as num?)?.toDouble() ?? 18.0)
          .clamp(14.0, 28.0),
      novelLineHeight: ((json['novelLineHeight'] as num?)?.toDouble() ?? 1.75)
          .clamp(1.4, 2.2),
      novelReaderTheme: NovelReaderTheme.values.firstWhere(
        (t) => t.name == json['novelReaderTheme'],
        orElse: () => NovelReaderTheme.dark,
      ),
      novelReadingMode: NovelReadingMode.values.firstWhere(
        (m) => m.name == json['novelReadingMode'],
        orElse: () => NovelReadingMode.paged,
      ),
      novelShowVolumeTotalPages:
          json['novelShowVolumeTotalPages'] as bool? ?? false,
      preferTraditionalChinese:
          json['preferTraditionalChinese'] as bool? ?? true,
      themePreference: AppThemePreference.values.firstWhere(
        (t) => t.name == json['themePreference'],
        orElse: () => AppThemePreference.dark,
      ),
      githubRepo: () {
        final schemaVer = (json['githubRepoSchemaVersion'] as num?)?.toInt() ?? 1;
        final raw = (json['githubRepo'] as String?)?.trim() ?? '';
        // One-time migration from v1 schema to updated default repo slug without
        // hardcoding legacy usernames; preserves any subsequent user edits (schema >= 2).
        if (schemaVer < 2 || raw.isEmpty) {
          return AppConstants.defaultGitHubRepo;
        }
        return raw;
      }(),
      githubToken: json['githubToken'] as String? ?? '',
      autoCheckUpdateOnStartup:
          json['autoCheckUpdateOnStartup'] as bool? ?? true,
      autoRefreshBookshelfOnStartup:
          json['autoRefreshBookshelfOnStartup'] as bool? ?? true,
      backgroundUpdateCheckEnabled:
          json['backgroundUpdateCheckEnabled'] as bool? ?? false,
      backgroundUpdateIntervalHours:
          ((json['backgroundUpdateIntervalHours'] as num?)?.toInt() ?? 6)
              .clamp(1, 24),
      backgroundUpdateWifiOnly:
          json['backgroundUpdateWifiOnly'] as bool? ?? false,
      backgroundUpdateModes: () {
        final rawModes = json['backgroundUpdateModes'];
        if (rawModes is List) {
          final parsed = <AppContentMode>[];
          for (final item in rawModes) {
            final name = item.toString();
            for (final mode in AppContentMode.values) {
              if (mode.name == name && !parsed.contains(mode)) {
                parsed.add(mode);
                break;
              }
            }
          }
          if (parsed.isNotEmpty) return parsed;
        }
        return defaultBackgroundUpdateModes;
      }(),
      ignoredUpdateVersion: json['ignoredUpdateVersion'] as String? ?? '',
    );
  }
}
