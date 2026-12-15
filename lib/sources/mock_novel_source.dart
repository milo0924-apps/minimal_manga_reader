import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/novel_content.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Offline mock Light Novel source for UI preview and deterministic unit tests.
class MockNovelSource extends MangaSource {
  MockNovelSource({String baseUrl = AppConstants.defaultCopyNovelBaseUrl})
      : _baseUrl = _normalizeBaseUrl(baseUrl);

  String _baseUrl;

  @override
  String get id => 'mock_novel';

  @override
  String get name => '測試輕小說 (Mock)';

  @override
  bool get isNovelSource => true;

  @override
  bool get isMockSource => true;

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) => _baseUrl = _normalizeBaseUrl(value);

  @override
  Map<String, String> get imageHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Referer': '$_baseUrl/',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'popular', label: '人氣推薦'),
          SourceFilterOption(key: 'latest', label: '最新更新'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: '奇幻', label: '奇幻'),
          SourceFilterOption(key: '校園', label: '校園'),
        ],
      );

  List<Manga> get _catalog {
    final today = ChapterClassifier.normalizeDate(DateTime.now().toIso8601String());
    return [
        Manga(
          id: 'novel_demo_1',
          sourceId: id,
          title: '星海圖書館的最後一頁',
          url: '$_baseUrl/book/novel_demo_1',
          coverUrl: 'https://picsum.photos/seed/novel_star/400/560',
          author: '林月白',
          description: '在漂浮於星雲之間的古舊圖書館裡，見習司書發現一本會隨著讀者呼吸改寫結局的輕小說。',
          status: '連載中',
          tags: const ['奇幻', '治癒', '冒險'],
          latestChapterTitle: '第02卷',
          lastUpdatedAt: today,
          isNovel: true,
        ),
        Manga(
          id: 'novel_demo_2',
          sourceId: id,
          title: '放學後的雨天咖啡館',
          url: '$_baseUrl/book/novel_demo_2',
          coverUrl: 'https://picsum.photos/seed/novel_cafe/400/560',
          author: '秋山千夏',
          description: '只要下雨天推開商店街盡頭的木門，就能點到一杯讓人想起重要約定的手沖咖啡。',
          status: '已完結',
          tags: const ['校園', '青春', '日常'],
          latestChapterTitle: '第01卷',
          lastUpdatedAt: '2025-11-20',
          isNovel: true,
        ),
      ];
  }

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    if (page > 1) return const [];
    var items = _catalog;
    if (filter.genreKey.isNotEmpty) {
      items = items.where((m) => m.tags.contains(filter.genreKey)).toList();
    }
    return items;
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    if (page > 1) return const [];
    final q = keyword.trim().toLowerCase();
    if (q.isEmpty) return _catalog;
    return _catalog
        .where(
          (m) =>
              m.title.toLowerCase().contains(q) ||
              m.author.toLowerCase().contains(q) ||
              m.tags.any((t) => t.toLowerCase().contains(q)),
        )
        .toList();
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    return _catalog.firstWhere(
      (m) => url.contains(m.id),
      orElse: () => _catalog.first,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final target = await getMangaDetail(url);
    return [
      Chapter(
        id: '${target.id}_vol_1',
        title: '第01卷 序幕',
        url: '${target.url}/volume/1',
        index: 0,
        publishedAt: '共 2 節',
      ),
      Chapter(
        id: '${target.id}_vol_2',
        title: '第02卷 星光彼端',
        url: '${target.url}/volume/2',
        index: 1,
        publishedAt: '共 2 節',
      ),
    ];
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async => const [];

  @override
  Future<NovelChapterContent> getNovelContent(String chapterUrl) async {
    return NovelChapterContent(
      title: chapterUrl.endsWith('/2') ? '第02卷 星光彼端' : '第01卷 序幕',
      imageHeaders: imageHeaders,
      sections: const [
        NovelSection(
          title: '序章　靜謐的書頁',
          text: '傍晚的雨滴輕輕敲打著玻璃窗，桌上的檯燈散發出柔和的暖黃光線。\n\n'
              '「這就是輕小說專屬閱讀模式嗎？」她輕輕翻開書頁，行距與字體大小都恰到好處。\n\n'
              '在展開的摺疊大螢幕上，文字排版居中呈現，長時間閱讀也不易感到疲勞。',
        ),
        NovelSection(
          title: '第一章　啟程的鐘聲',
          text: '隨著遠處鐘樓敲響七下，圖書館深處的星圖儀緩緩轉動起來。\n\n'
              '點擊螢幕中央可隨時喚出工具列，自由切換深色、護眼米黃、柔綠或淺色紙張主題，並調整字體大小與行距。',
        ),
      ],
    );
  }

  static String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return AppConstants.defaultCopyNovelBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
