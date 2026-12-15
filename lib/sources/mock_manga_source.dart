import '../core/constants/app_constants.dart';
import '../core/text/chinese_converter.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Step 1 Mock implementation of [MangaSource] using public placeholder images.
/// Lets you test bookshelf persistence, pull-to-refresh update detection, search,
/// chapter sorting, webtoon scrolling, manga page turning, pinch-zoom, and caching.
class MockMangaSource extends MangaSource {
  MockMangaSource({String baseUrl = AppConstants.defaultSourceBaseUrl})
      : _baseUrl = baseUrl;

  String _baseUrl;

  /// Incremented on simulated refresh checks to demonstrate new-chapter detection.
  int _refreshPulse = 0;

  @override
  String get id => 'mock';

  @override
  String get name => '測試資料來源 (Mock Data)';

  @override
  bool get isMockSource => true;

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) {
    _baseUrl = value.trim();
  }

  @override
  Map<String, String> get imageHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Referer': _baseUrl.endsWith('/') ? _baseUrl : '$_baseUrl/',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'popular', label: '人氣最高'),
          SourceFilterOption(key: 'updated', label: '最新更新'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: '科幻', label: '科幻'),
          SourceFilterOption(key: '奇幻', label: '奇幻'),
          SourceFilterOption(key: '熱血', label: '熱血'),
          SourceFilterOption(key: '推理', label: '推理'),
        ],
      );

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (page > 1) return const [];
    var list = List<Manga>.from(_catalog);
    if (filter.genreKey.isNotEmpty) {
      list = list.where((m) => m.tags.contains(filter.genreKey)).toList();
    }
    if (filter.sortKey == 'updated') {
      list = list.reversed.toList();
    }
    return list;
  }

  static final List<Manga> _catalog = [
    const Manga(
      id: 'mock_01',
      sourceId: 'mock',
      title: '星際漫遊紀事',
      url: 'mock://manga/mock_01',
      coverUrl: 'https://picsum.photos/seed/star_voyage/420/600',
      author: '林海',
      status: '連載中',
      tags: ['科幻', '冒險', '條漫測試'],
      latestChapterTitle: '第 6 話 邊境星港',
      lastUpdatedAt: '2026-12-15',
      description:
          '在遙遠的開拓紀元，一位修理老舊航行記錄儀的技師，意外解鎖了一段消失百年的星圖座標。'
          '本作品為 Step 1 介面測試用資料，適合用來驗證條漫模式與日漫模式翻頁體驗。',
    ),
    const Manga(
      id: 'mock_02',
      sourceId: 'mock',
      title: '雨夜古書店',
      url: 'mock://manga/mock_02',
      coverUrl: 'https://picsum.photos/seed/rainy_bookshop/420/600',
      author: '白川遙',
      status: '連載中',
      tags: ['奇幻', '日常', '治癒'],
      latestChapterTitle: '第 5 話 遺失的書籤',
      lastUpdatedAt: '2026-12-10',
      description:
          '只在下著細雨的深夜營業的巷弄古書店，每本泛黃的舊書裡都藏著某人曾經想忘卻的記憶。',
    ),
    const Manga(
      id: 'mock_03',
      sourceId: 'mock',
      title: '零號劍客傳',
      url: 'mock://manga/mock_03',
      coverUrl: 'https://picsum.photos/seed/zero_swordsman/420/600',
      author: '黑鐵司',
      status: '已完結',
      tags: ['熱血', '動作', '古風'],
      latestChapterTitle: '第 8 話 終局之刃',
      description:
          '無名浪人手持一把缺口長刀，在群雄割據的亂世中尋找師門覆滅的真相。',
    ),
    const Manga(
      id: 'mock_04',
      sourceId: 'mock',
      title: '咖啡館與偵探貓',
      url: 'mock://manga/mock_04',
      coverUrl: 'https://picsum.photos/seed/detective_cat/420/600',
      author: '青木奈',
      status: '連載中',
      tags: ['推理', '輕鬆', '萌寵'],
      latestChapterTitle: '第 4 話 失蹤的咖啡豆',
      description:
          '街角老咖啡館裡的三花貓總能用令人意想不到的方式，替煩惱的客人解開日常謎團。',
    ),
    const Manga(
      id: 'mock_05',
      sourceId: 'mock',
      title: '霧都鍊金師',
      url: 'mock://manga/mock_05',
      coverUrl: 'https://picsum.photos/seed/mist_alchemist/420/600',
      author: '高杉悠',
      status: '連載中',
      tags: ['蒸氣龐克', '懸疑', '奇幻'],
      latestChapterTitle: '第 7 話 齒輪鐘樓',
      description:
          '被終年白霧籠罩的工業之城，一名見習鍊金師捲入了關於「永動核心」的秘密調查。',
    ),
  ];

  static const Map<String, int> _baseChapterCounts = {
    'mock_01': 6,
    'mock_02': 5,
    'mock_03': 8,
    'mock_04': 4,
    'mock_05': 7,
  };

  /// Used by mock bookshelf refresh to simulate a newly released chapter.
  void simulateNewReleaseTick() {
    _refreshPulse++;
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    await Future<void>.delayed(const Duration(milliseconds: 280));
    if (page > 1) return const [];
    final q = keyword.trim().toLowerCase();
    if (q.isEmpty) {
      return List<Manga>.from(_catalog);
    }
    final qSimp = ChineseConverter.toSimplified(q);
    return _catalog.where((m) {
      final tSimp = ChineseConverter.toSimplified(m.title.toLowerCase());
      final aSimp = ChineseConverter.toSimplified(m.author.toLowerCase());
      return m.title.toLowerCase().contains(q) ||
          tSimp.contains(qSimp) ||
          m.author.toLowerCase().contains(q) ||
          aSimp.contains(qSimp) ||
          m.tags.any((t) =>
              t.toLowerCase().contains(q) ||
              ChineseConverter.toSimplified(t.toLowerCase()).contains(qSimp));
    }).toList();
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final id = _extractMangaId(url);
    return _catalog.firstWhere(
      (m) => m.id == id || m.url == url,
      orElse: () => _catalog.first,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    await Future<void>.delayed(const Duration(milliseconds: 220));
    final id = _extractMangaId(url);
    final baseCount = _baseChapterCounts[id] ?? 5;
    // Simulate mock_01 getting an extra chapter after the user pulls to refresh.
    final extra = (id == 'mock_01' && _refreshPulse > 0) ? 1 : 0;
    final total = baseCount + extra;

    return List<Chapter>.generate(total, (i) {
      final num = i + 1;
      return Chapter(
        id: '${id}_ch_$num',
        title: '第 $num 話${num == total && extra > 0 ? '（最新更新）' : ''}',
        url: 'mock://chapter/$id/$num',
        index: i,
        publishedAt: '2026-12-${(14 - (total - num)).clamp(1, 28).toString().padLeft(2, '0')}',
      );
    });
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final segments = Uri.tryParse(chapterUrl)?.pathSegments ?? const [];
    final mangaId = segments.isNotEmpty ? segments.first : 'mock_01';
    final chapterNum = segments.length > 1 ? segments[1] : '1';

    const pageCount = 10;
    const palette = [
      '18181b/e4e4e7',
      '1e293b/f1f5f9',
      '1f2937/f3f4f6',
      '27272a/fafafa',
      '172554/dbeafe',
    ];

    return List<MangaPage>.generate(pageCount, (index) {
      final pageNo = index + 1;
      final colors = palette[index % palette.length];
      final label = Uri.encodeComponent(
        '$mangaId\nChapter $chapterNum\nPage $pageNo / $pageCount',
      );
      return MangaPage(
        index: index,
        // Use explicit .png so Flutter decodes natively (placehold.co defaults to SVG otherwise).
        imageUrl: 'https://placehold.co/900x1400/$colors.png?text=$label',
        headers: imageHeaders,
      );
    });
  }

  String _extractMangaId(String url) {
    final uri = Uri.tryParse(url);
    if (uri != null && uri.pathSegments.isNotEmpty) {
      return uri.pathSegments.last;
    }
    return url;
  }
}
