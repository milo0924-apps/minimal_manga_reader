import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/crypto/lz_string_helper.dart';
import 'package:minimal_manga_reader/models/source_browse.dart';
import 'package:minimal_manga_reader/sources/manhuaren_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

void main() {
  group('ManhuarenSource', () {
    test(
      'extractAllPackedScripts + parseImageUrlsFromUnpackedScript unpacks real chapter newImgs',
      () {
        // Real packed script captured from https://www.manhuaren.com/m1828027/ (radix 46)
        const realPackedHtml = r'''
<script type="text/javascript">eval(function(p,a,c,k,e,d){e=function(c){return(c<a?"":e(parseInt(c/a)))+((c=c%a)>35?String.fromCharCode(c+29):c.toString(36))};if(!''.replace(/^/,String)){while(c--)d[e(c)]=k[c]||e(c);k=[function(e){return d[e]}];e=function(){return'\\w+'};c=1;};while(c--)if(k[c])p=p.replace(new RegExp('\\b'+e(c)+'\\b','g'),k[c]);return p;}('p r=[\'4://7.6.9/8/3/0/q.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/s.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/w.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/v.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/u.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/k.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/j.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/i.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/l.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/n.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/o.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/m.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/x.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/G.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/F.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/E.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/J.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/I.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/H.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/A.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/z.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/y.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/D.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/C.2?5=0&a=h&g=1&f=c&b=e&t=d\',\'4://7.6.9/8/3/0/B.2?5=0&a=h&g=1&f=c&b=e&t=d\'];',46,46,'1828027||jpg|39169|https|cid|cdndm5|manhua1041zjcdn50|40|com|key|hkey|707970C804232C29D66C0D5BD0115C2F59831862A87FF19F237DAE166A6820B517234F5BC2D87ACB|1797264000|8bb7faff6ae652726466a184240f53fab0d4febc|uk|type|767395e8085b90b53e8cf72b53798320|8_2337|7_7246|6_2382|9_2331|12_3669|10_6433|11_2548|var|1_7189|newImgs|2_8487||5_9912|4_5476|3_6981|13_7356|22_2698|21_2751|20_3108|25_6099|24_3032|23_9700|16_8280|15_7624|14_2062|19_3762|18_7399|17_6819'.split('|'),0,{}))
</script>
''';

        final scripts = LzStringHelper.extractAllPackedScripts(realPackedHtml);
        expect(scripts.length, 1);
        expect(scripts.first, contains('var newImgs='));

        final urls =
            ManhuarenSource.parseImageUrlsFromUnpackedScript(scripts.first);
        expect(urls.length, 25);
        expect(
          urls.first,
          'https://manhua1041zjcdn50.cdndm5.com/40/39169/1828027/1_7189.jpg'
          '?cid=1828027&key=767395e8085b90b53e8cf72b53798320&type=1'
          '&uk=707970C804232C29D66C0D5BD0115C2F59831862A87FF19F237DAE166A6820B517234F5BC2D87ACB'
          '&hkey=8bb7faff6ae652726466a184240f53fab0d4febc&t=1797264000',
        );
        expect(
          urls.last,
          contains('/40/39169/1828027/25_6099.jpg?cid=1828027&key='),
        );
      },
    );

    test(
      'parseChaptersFromHtml reverses descending tabs into ascending order and preserves hidden items',
      () {
        const sampleHtml = '''
<div class="detail-selector item-3">
  <a class="detail-selector-item active" href="javascript:void(0);" onclick="titleSelect(this, 'detail-list-select', 'detail-list-select-1');">连载</a>
  <a class="detail-selector-item" href="javascript:void(0);" onclick="titleSelect(this, 'detail-list-select', 'detail-list-select-2');">卷</a>
  <a class="detail-selector-item" href="javascript:void(0);" onclick="titleSelect(this, 'detail-list-select', 'detail-list-select-3');">番外</a>
</div>
<ul class="detail-list-1 detail-list-select" id="detail-list-select-1">
  <li><a href="/m2002/" title="舒莉" class="chapteritem">第2话</a></li>
  <li style="display:none;"><a href="/m2001/" title="" class="chapteritem">第1话</a></li>
</ul>
<ul class="detail-list-1 detail-list-select" id="detail-list-select-2" style="display:none;">
  <li><a href="/m3001/" title="" class="chapteritem">第1卷</a></li>
</ul>
<ul class="detail-list-1 detail-list-select" id="detail-list-select-3" style="display:none;">
  <li><a href="/m4002/" title="" class="chapteritem">重制版290</a></li>
  <li><a href="/m4001/" title="" class="chapteritem">重制版289</a></li>
</ul>
''';

        final chapters = ManhuarenSource.parseChaptersFromHtml(
          html: sampleHtml,
          baseUrl: 'https://www.manhuaren.com',
        );

        expect(chapters.map((c) => c.title).toList(), [
          '第1话',
          '第2话 舒莉',
          '[卷] 第1卷',
          '[番外] 重制版289',
          '[番外] 重制版290',
        ]);
        expect(chapters.first.url, 'https://www.manhuaren.com/m2001/');
        expect(chapters.last.url, 'https://www.manhuaren.com/m4002/');
      },
    );

    test('parseBrowseJson & parseSearchJson parse real payload structures', () {
      const browsePayload = '''
{
  "UpdateComicItems": [
    {
      "ID": 39169,
      "Title": "青之芦苇",
      "UrlKey": "manhua-qingzhiluwei",
      "ShowLastPartName": "第410话 最终话",
      "ShowPicUrlB": "https://mhfm7hk.cdndm5.com/40/39169/cover.jpg",
      "Author": ["小林有吾 "],
      "Content": "足球少年故事",
      "Status": 1
    }
  ]
}
''';
      final browsed = ManhuarenSource.parseBrowseJson(
        browsePayload,
        baseUrl: 'https://www.manhuaren.com',
      );
      expect(browsed.length, 1);
      expect(browsed.first.id, 'manhua-qingzhiluwei');
      expect(browsed.first.sourceId, 'manhuaren');
      expect(browsed.first.status, '已完結');
      expect(browsed.first.author, '小林有吾');
      expect(browsed.first.latestChapterTitle, '第410话 最终话');

      const searchPayload = '''
[
  {
    "Id": 10684,
    "Author": ["村田雄介", "ONE"],
    "Url": "/manhua-yiquanchaoren/",
    "Pic": "https://mhfm9hk.cdndm5.com/11/10684/wide.jpg",
    "BigPic": "https://mhfm9hk.cdndm5.com/11/10684/portrait.jpg",
    "Title": "一拳超人",
    "LastPartShowName": "重制版290",
    "Content": "英雄故事",
    "TagList": ["热血", "搞笑"],
    "Status": "连载中"
  }
]
''';
      final searched = ManhuarenSource.parseSearchJson(
        searchPayload,
        baseUrl: 'https://www.manhuaren.com',
      );
      expect(searched.length, 1);
      expect(searched.first.id, 'manhua-yiquanchaoren');
      expect(
        searched.first.coverUrl,
        'https://mhfm9hk.cdndm5.com/11/10684/portrait.jpg',
      );
      expect(searched.first.author, '村田雄介 / ONE');
      expect(searched.first.tags, ['热血', '搞笑']);
      expect(searched.first.status, '連載中');
    });

    test('buildBrowseParams & extractSlug handle filters and query strings', () {
      final tagParams = ManhuarenSource.buildBrowseParams(
        filter: const SourceBrowseFilter(sortKey: '2', genreKey: 'tag:31'),
        page: 3,
      );
      expect(tagParams['action'], 'getclasscomics');
      expect(tagParams['sort'], '2');
      expect(tagParams['tagid'], '31');
      expect(tagParams['status'], '0');
      expect(tagParams['pageindex'], 3);

      final statusParams = ManhuarenSource.buildBrowseParams(
        filter: const SourceBrowseFilter(sortKey: '18', genreKey: 'status:2'),
      );
      expect(statusParams['tagid'], '0');
      expect(statusParams['status'], '2');
      expect(statusParams['sort'], '18');

      expect(
        ManhuarenSource.extractSlug(
          'https://www.manhuaren.com/manhua-yiquanchaoren/?from=%2fmanhua-list%2f',
        ),
        'manhua-yiquanchaoren',
      );
      expect(
        ManhuarenSource.extractSlug('/manhua-haizeiwang-onepiece/'),
        'manhua-haizeiwang-onepiece',
      );
    });

    test('imageHeaders and SourceRegistry register manhuaren independently', () {
      final source = ManhuarenSource();
      expect(source.imageHeaders['Referer'], 'https://www.manhuaren.com/');
      expect(source.imageHeaders['User-Agent'], isNotEmpty);

      source.baseUrl = 'https://m.manhuaren.com/';
      expect(source.imageHeaders['Referer'], 'https://m.manhuaren.com/');

      final registry = SourceRegistry();
      final registered = registry.getById('manhuaren');
      expect(registered, isNotNull);
      expect(registered!.baseUrl, 'https://www.manhuaren.com');
      expect(registry.shortLabelFor('manhuaren'), '漫畫人');
    });
  });
}
