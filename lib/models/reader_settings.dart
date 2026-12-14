import '../core/constants/app_constants.dart';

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

class ReaderSettings {
  const ReaderSettings({
    this.readingMode = ReadingMode.webtoon,
    this.rightToLeft = true,
    this.doublePageSpread = false,
    this.brightness = 1.0,
    this.showBrightnessBar = true,
    this.showPageBar = true,
    this.webtoonAspectMode = WebtoonAspectMode.fullWidth,
    this.webtoonWidthFraction = 0.78,
    this.bookshelfViewMode = MangaViewMode.mediumGrid,
    this.searchViewMode = MangaViewMode.detailedList,
    this.bookshelfSortOrder = BookshelfSortOrder.recentlyRead,
    this.chapterGridColumns = 1,
    this.sourceBaseUrls = AppConstants.defaultSourceBaseUrls,
    this.activeSourceId = 'mangacopy',
    this.themePreference = AppThemePreference.dark,
  });

  final ReadingMode readingMode;
  final bool rightToLeft;

  /// Double-page spread mode for Manga (horizontal) mode — ideal on Z Fold 6 inner screen.
  final bool doublePageSpread;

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
  final BookshelfSortOrder bookshelfSortOrder;

  /// Number of chapters per row in MangaDetailScreen (1 = detailed list, 2..5 = multi-column grid).
  final int chapterGridColumns;

  /// Independent configurable Base URL per sourceId (e.g. mangacopy, mangadex, manhuagui, manhuaren, mock).
  final Map<String, String> sourceBaseUrls;

  /// Currently selected MangaSource id for Search / browsing.
  final String activeSourceId;

  final AppThemePreference themePreference;

  /// Returns the configured Base URL for [sourceId], falling back to defaults.
  String baseUrlFor(String sourceId) {
    final saved = sourceBaseUrls[sourceId]?.trim();
    if (saved != null && saved.isNotEmpty) return saved;
    return AppConstants.defaultSourceBaseUrls[sourceId] ??
        AppConstants.defaultSourceBaseUrl;
  }

  /// Convenience getter for the active source's Base URL.
  String get sourceBaseUrl => baseUrlFor(activeSourceId);

  ReaderSettings copyWith({
    ReadingMode? readingMode,
    bool? rightToLeft,
    bool? doublePageSpread,
    double? brightness,
    bool? showBrightnessBar,
    bool? showPageBar,
    WebtoonAspectMode? webtoonAspectMode,
    double? webtoonWidthFraction,
    MangaViewMode? bookshelfViewMode,
    MangaViewMode? searchViewMode,
    BookshelfSortOrder? bookshelfSortOrder,
    int? chapterGridColumns,
    Map<String, String>? sourceBaseUrls,
    String? activeSourceId,
    AppThemePreference? themePreference,
  }) {
    return ReaderSettings(
      readingMode: readingMode ?? this.readingMode,
      rightToLeft: rightToLeft ?? this.rightToLeft,
      doublePageSpread: doublePageSpread ?? this.doublePageSpread,
      brightness: brightness ?? this.brightness,
      showBrightnessBar: showBrightnessBar ?? this.showBrightnessBar,
      showPageBar: showPageBar ?? this.showPageBar,
      webtoonAspectMode: webtoonAspectMode ?? this.webtoonAspectMode,
      webtoonWidthFraction: webtoonWidthFraction ?? this.webtoonWidthFraction,
      bookshelfViewMode: bookshelfViewMode ?? this.bookshelfViewMode,
      searchViewMode: searchViewMode ?? this.searchViewMode,
      bookshelfSortOrder: bookshelfSortOrder ?? this.bookshelfSortOrder,
      chapterGridColumns: chapterGridColumns ?? this.chapterGridColumns,
      sourceBaseUrls: sourceBaseUrls ?? this.sourceBaseUrls,
      activeSourceId: activeSourceId ?? this.activeSourceId,
      themePreference: themePreference ?? this.themePreference,
    );
  }

  ReaderSettings withBaseUrlFor(String sourceId, String url) {
    final next = Map<String, String>.from(sourceBaseUrls);
    next[sourceId] = url.trim();
    return copyWith(sourceBaseUrls: next);
  }

  Map<String, dynamic> toJson() => {
        'readingMode': readingMode.name,
        'rightToLeft': rightToLeft,
        'doublePageSpread': doublePageSpread,
        'brightness': brightness,
        'showBrightnessBar': showBrightnessBar,
        'showPageBar': showPageBar,
        'webtoonAspectMode': webtoonAspectMode.name,
        'webtoonWidthFraction': webtoonWidthFraction,
        'bookshelfViewMode': bookshelfViewMode.name,
        'searchViewMode': searchViewMode.name,
        'bookshelfSortOrder': bookshelfSortOrder.name,
        'chapterGridColumns': chapterGridColumns,
        'sourceBaseUrls': sourceBaseUrls,
        'activeSourceId': activeSourceId,
        'themePreference': themePreference.name,
      };

  factory ReaderSettings.fromJson(Map<String, dynamic> json) {
    final activeId = json['activeSourceId'] as String? ?? 'mangacopy';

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

    return ReaderSettings(
      readingMode: ReadingMode.values.firstWhere(
        (m) => m.name == json['readingMode'],
        orElse: () => ReadingMode.webtoon,
      ),
      rightToLeft: json['rightToLeft'] as bool? ?? true,
      doublePageSpread: json['doublePageSpread'] as bool? ?? false,
      brightness: ((json['brightness'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.25, 1.0),
      showBrightnessBar: json['showBrightnessBar'] as bool? ?? true,
      showPageBar: json['showPageBar'] as bool? ?? true,
      webtoonAspectMode: WebtoonAspectMode.values.firstWhere(
        (m) => m.name == json['webtoonAspectMode'],
        orElse: () => WebtoonAspectMode.fullWidth,
      ),
      webtoonWidthFraction:
          ((json['webtoonWidthFraction'] as num?)?.toDouble() ?? 0.78)
              .clamp(0.45, 1.0),
      bookshelfViewMode: MangaViewMode.values.firstWhere(
        (m) => m.name == json['bookshelfViewMode'],
        orElse: () => MangaViewMode.mediumGrid,
      ),
      searchViewMode: MangaViewMode.values.firstWhere(
        (m) => m.name == json['searchViewMode'],
        orElse: () => MangaViewMode.detailedList,
      ),
      bookshelfSortOrder: BookshelfSortOrder.values.firstWhere(
        (s) => s.name == json['bookshelfSortOrder'],
        orElse: () => BookshelfSortOrder.recentlyRead,
      ),
      chapterGridColumns:
          ((json['chapterGridColumns'] as num?)?.toInt() ?? 1).clamp(1, 5),
      sourceBaseUrls: mergedUrls,
      activeSourceId: activeId,
      themePreference: AppThemePreference.values.firstWhere(
        (t) => t.name == json['themePreference'],
        orElse: () => AppThemePreference.dark,
      ),
    );
  }
}
