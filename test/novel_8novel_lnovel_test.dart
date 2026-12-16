import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/constants/app_constants.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/models/source_browse.dart';
import 'package:minimal_manga_reader/sources/lnovel_source.dart';
import 'package:minimal_manga_reader/sources/novel8_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

void main() {
  group('SourceRegistry new light novel sources', () {
    test('registers 8novel and lnovel under AppContentMode.novel', () {
      final registry = SourceRegistry();

      final n8 = registry.getById('8novel');
      final ln = registry.getById('lnovel');

      expect(n8, isA<Novel8Source>());
      expect(n8?.isNovelSource, isTrue);
      expect(n8?.contentMode, AppContentMode.novel);
      expect(n8?.baseUrl, AppConstants.defaultNovel8BaseUrl);

      expect(ln, isA<LnovelSource>());
      expect(ln?.isNovelSource, isTrue);
      expect(ln?.contentMode, AppContentMode.novel);
      expect(ln?.baseUrl, AppConstants.defaultLnovelBaseUrl);

      expect(registry.shortLabelFor('8novel'), '無限輕小說');
      expect(registry.shortLabelFor('lnovel'), '輕小說百科');
      expect(
        registry.novelSources.map((s) => s.id),
        containsAll(['8novel', 'lnovel']),
      );
    });
  });

  group('Novel8Source HTML & JS parsers', () {
    test('buildBrowseUrl builds rank, update, and genre list URLs', () {
      expect(
        Novel8Source.buildBrowseUrl(
          baseUrl: 'https://www.8novel.com/',
          filter: const SourceBrowseFilter(sortKey: 'rank'),
          page: 1,
        ),
        'https://www.8novel.com/booklists/rank/1.html',
      );
      expect(
        Novel8Source.buildBrowseUrl(
          baseUrl: 'https://www.8novel.com',
          filter: const SourceBrowseFilter(sortKey: 'update'),
          page: 2,
        ),
        'https://www.8novel.com/booklists/update/2.html',
      );
      expect(
        Novel8Source.buildBrowseUrl(
          baseUrl: 'https://www.8novel.com',
          filter: const SourceBrowseFilter(sortKey: 'rank', genreKey: '1'),
          page: 3,
        ),
        'https://www.8novel.com/booklists/list/1_all_all/3.html',
      );
    });

    test('parseCardListHtml skips search modal links and parses rank & grid cards', () {
      const rankHtml = '''
<html><body>
<li class="search_top_sm_li">
  <a href="/novelbooks/99999">熱搜幹擾項</a>
</li>
</div><!-- Search Modal -->
<div class="col-12 col-sm-12 col-md-6 col-lg-4 p-2">
  <div class="shadow-sm bg-white border_gray d-flex flex-row">
    <a href="/novelbooks/3365"><img class="cover120" src="/pics/0/3365-muuc.jpg"></a>
    <a href="/novelbooks/3365" title="簡介">
      <div class="p-1 d-flex flex-column">
        <div>
          <li class="nowraphide">無職轉生～到了異世界就拿出真本事～</li>
          <li class="cat-smbtn">日輕小說</li>
        </div>
        <div>
          <li><small class="badge more-right-eps">543篇</small><small class='badge more-right-end'>完結</small></li>
          <li class="text-gray pl-3 small">2024-09-12</li>
        </div>
        <div class="mb-1 text-wrap text-gray rank_detail">人生重來型轉生奇幻小說</div>
      </div>
    </a>
  </div>
  <span class="rank_num">1</span>
</div>
</body></html>
''';
      final list = Novel8Source.parseCardListHtml(
        html: rankHtml,
        baseUrl: 'https://www.8novel.com',
      );
      expect(list, hasLength(1));
      expect(list.first.id, '3365');
      expect(list.first.title, '無職轉生～到了異世界就拿出真本事～');
      expect(list.first.coverUrl, 'https://www.8novel.com/pics/0/3365-muuc.jpg');
      expect(list.first.status, '已完結');
      expect(list.first.latestChapterTitle, '543篇');
      expect(list.first.lastUpdatedAt, '2024-09-12');
      expect(list.first.isNovel, isTrue);

      const gridHtml = '''
<!-- Search Modal -->
<div class="col-4 col-sm-4 col-md-4 col-lg-2 p-1">
  <div class="mb-1">
    <div class="picsize">
      <a href='/novelbooks/3238' title='精靈幻想記'>
        <img class="img-fluid" src="/pics/0/3238-ksgq.jpg" />
        <bak></bak><i class="isnew"></i><eps>395篇 </eps>
      </a>
    </div>
    <div class="row">
      <div class="col-12 text-center pt-1">
        <a class="text-blue" href='/novelbooks/3238' title='精靈幻想記'><h6>精靈幻想記 </h6></a>
      </div>
    </div>
  </div>
</div>
''';
      final searchList = Novel8Source.parseCardListHtml(
        html: gridHtml,
        baseUrl: 'https://www.8novel.com',
      );
      expect(searchList, hasLength(1));
      expect(searchList.first.id, '3238');
      expect(searchList.first.title, '精靈幻想記');
      expect(searchList.first.status, '連載中');
      expect(searchList.first.latestChapterTitle, '395篇');
    });

    test('parseChapterListHtml parses folders and chapter links', () {
      const detailHtml = '''
<div class="row m-0 folder" pid="100">
  <div class="m-0 p-2 w-100 vol-title"><i></i><h3 class="px-2">第一卷 虛偽的王國 / <span>2</span></h3></div>
  <div class="subtitles w-100">
    <ul p="1" class="row p-2">
      <li><a class="episode_li d-block" href='/read/3238/?232434'>序章</a></li>
      <li><a class="episode_li d-block" href='/read/3238/?232435'>第一章 前世</a></li>
    </ul>
  </div>
</div>
''';
      final chapters = Novel8Source.parseChapterListHtml(
        html: detailHtml,
        baseUrl: 'https://www.8novel.com',
      );
      expect(chapters, hasLength(2));
      expect(chapters[0].id, '232434');
      expect(chapters[0].title, '第一卷 虛偽的王國 · 序章');
      expect(chapters[0].url, 'https://www.8novel.com/read/3238/?232434');
      expect(chapters[1].id, '232435');
    });

    test('resolveReadAjaxPath decodes real obfuscated 8novel loader script', () {
      const tokenTail =
          '755139148756269697855933877737867794745819578116736979482236341298846585314545587291189842262867947126924166584674924111';
      final readPageHtml = '''
<script>function afterload(){}</script>
<script>
var vfl_gs45_=100;var g45_nt388=7;var cml3ih0=1;var i_ddm62874=3;var k09____ddm=2;var v197_lfl_=5;
var i150wuy78_="232771,232772,$tokenTail".split(',');
var rc43psml="前置,超越者法則".split(',');
var lz_75l='232772';
\$.get(unescape((typeof(td)!='undefined'?td:'')+'%2f%'+g45_nt388+'4%78%74%2f1%'+k09____ddm+'f3238%2f'+lz_75l+i150wuy78_[i150wuy78_.length-cml3ih0].substr(lz_75l * i_ddm62874 % vfl_gs45_, v197_lfl_)+'%2e%68%'+g45_nt388+'4%6d%6c'),function(data){});
</script>
''';
      final resolved = Novel8Source.resolveReadAjaxPath(
        readPageHtml: readPageHtml,
        chapterId: '232772',
        baseUrl: 'https://www.8novel.com',
      );
      expect(resolved, 'https://www.8novel.com/txt/1/3238/23277297855.html');
      expect(
        Novel8Source.extractChapterTitleFromReadPage(readPageHtml, '232772'),
        '超越者法則',
      );
    });

    test('parseChapterPayloadHtml handles both text and img9 illustration payloads', () {
      const textPayload =
          '　　第一段內容&nbsp;測試<br><br>　　第二段內容<!--ad-->';
      final textRes = Novel8Source.parseChapterPayloadHtml(
        payloadHtml: textPayload,
        chapterTitle: '序章',
        imageHeaders: const {},
      );
      expect(textRes.sections, hasLength(1));
      expect(textRes.sections.first.text, '第一段內容 測試\n\n第二段內容');

      const picPayload =
          '<div class="content-pics"><ul><li><img src="/pics/content/3238/a.jpg" border=0></li><li><img src="/pics/content/3238/b.jpg" border=0></li></ul></div>';
      final picRes = Novel8Source.parseChapterPayloadHtml(
        payloadHtml: picPayload,
        chapterTitle: '插圖',
        imageHeaders: const {},
      );
      expect(picRes.sections, hasLength(2));
      expect(picRes.sections[0].isImage, isTrue);
      expect(
        picRes.sections[0].imageUrl,
        'https://img9.8novel.com/pics/content/3238/a.jpg',
      );
      expect(
        picRes.sections[1].imageUrl,
        'https://img9.8novel.com/pics/content/3238/b.jpg',
      );
    });
  });

  group('LnovelSource HTML parsers', () {
    test('buildBrowseUrl constructs ongoing, readings, genre, and page params', () {
      expect(
        LnovelSource.buildBrowseUrl(
          baseUrl: 'https://lnovel.tw/',
          filter: const SourceBrowseFilter(sortKey: 'ongoing'),
          page: 1,
        ),
        'https://lnovel.tw/books?q%5Bstatus_eq%5D=ongoing',
      );
      expect(
        LnovelSource.buildBrowseUrl(
          baseUrl: 'https://lnovel.tw',
          filter: const SourceBrowseFilter(
            sortKey: 'ongoing_readings',
            genreKey: '3',
          ),
          page: 2,
        ),
        'https://lnovel.tw/books?q%5Bstatus_eq%5D=ongoing&q%5Bsorts%5D=readings_count+desc&q%5Bgenres_id_eq%5D=3&page=2',
      );
    });

    test('parseBookListHtml parses book cards and guards page mismatch', () {
      const listHtml = '''
<div class="row gx-2 gy-3 mb-3 text-center">
  <a class="col-6 col-md-4" href="/books-3638">
    <span class="d-block"><img alt="" src="/uploads/https/xs.idmzj.com/img/yzyc.webp" loading="lazy" /></span>一週一次買同學的那些事～兩個人的時間，藉口的五千元～
  </a>
  <a href="/books-3638">inline text link without cover</a>
</div>
<ul class="pagination"><li class="page-item active"><a class="page-link" href="/books">1</a></li></ul>
''';
      final list = LnovelSource.parseBookListHtml(
        html: listHtml,
        baseUrl: 'https://lnovel.tw',
        requestedPage: 1,
      );
      expect(list, hasLength(1));
      expect(list.first.id, '3638');
      expect(list.first.title, '一週一次買同學的那些事～兩個人的時間，藉口的五千元～');
      expect(
        list.first.coverUrl,
        'https://lnovel.tw/uploads/https/xs.idmzj.com/img/yzyc.webp',
      );

      final wrapped = LnovelSource.parseBookListHtml(
        html: listHtml,
        baseUrl: 'https://lnovel.tw',
        requestedPage: 2,
      );
      expect(wrapped, isEmpty);
    });

    test('parseChapterListHtml parses accordion volumes and chapters', () {
      const detailHtml = '''
<div class="accordion mb-3" id="volumes">
  <div class="accordion-item">
    <h3 class="accordion-header"><a class="accordion-button" href="/chapters-138730">第一卷</a></h3>
    <div class="accordion-collapse collapse" id="volumes-0">
      <div class="list-group list-group-flush">
        <a class="list-group-item" href="/chapters-138730">第一話 仙台的價格剛好五千元</a>
        <a class="list-group-item" href="/chapters-138746">插畫</a>
      </div>
    </div>
  </div>
</div>
''';
      final chapters = LnovelSource.parseChapterListHtml(
        html: detailHtml,
        baseUrl: 'https://lnovel.tw',
      );
      expect(chapters, hasLength(2));
      expect(chapters[0].id, '138730');
      expect(chapters[0].title, '第一卷 · 第一話 仙台的價格剛好五千元');
      expect(chapters[1].id, '138746');
      expect(chapters[1].url, 'https://lnovel.tw/chapters-138746');
    });

    test('parseChapterContentHtml extracts text paragraphs and illustration images', () {
      const chapterHtml = '''
<main class="col-lg-8">
  <article class="card mb-4">
    <div class="h5 card-header">第一卷</div>
    <div class="card-body">
      <h1 class="h3 mb-3">插畫 &amp; 正文</h1>
      <div id="chaptersShowContent">
        <p>第一行段落&nbsp;文字</p>
        <p>第二行段落文字</p>
      </div>
      <a class="d-block my-3" href="/uploads/test1.webp">
        <img class="w-100" src="/uploads/test1.webp" loading="lazy" />
      </a>
    </div>
  </article>
</main>
''';
      final content = LnovelSource.parseChapterContentHtml(
        html: chapterHtml,
        baseUrl: 'https://lnovel.tw',
        imageHeaders: const {},
      );
      expect(content.title, '第一卷 · 插畫 & 正文');
      expect(content.sections, hasLength(2));
      expect(content.sections[0].text, '第一行段落 文字\n\n第二行段落文字');
      expect(content.sections[1].isImage, isTrue);
      expect(content.sections[1].imageUrl, 'https://lnovel.tw/uploads/test1.webp');
    });
  });
}
