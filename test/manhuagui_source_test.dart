import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/crypto/lz_string_helper.dart';
import 'package:minimal_manga_reader/core/network/web_proxy.dart';
import 'package:minimal_manga_reader/sources/manhuagui_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

class _AbortDirectFallbackEdgeAdapter implements HttpClientAdapter {
  _AbortDirectFallbackEdgeAdapter(
    this.fallbackHtml, {
    this.directErrorType = DioExceptionType.connectionError,
    this.failEuProxy = false,
  });

  final String fallbackHtml;
  final DioExceptionType directErrorType;
  final bool failEuProxy;
  final List<String> requestedUrls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    requestedUrls.add(url);
    if (url.startsWith(WebProxy.euProxyAbsoluteEndpoint)) {
      if (failEuProxy) {
        return ResponseBody.fromString('{"error":"timeout"}', 504);
      }
      return ResponseBody.fromBytes(
        utf8.encode(fallbackHtml),
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html; charset=utf-8'],
        },
      );
    }
    if (url.startsWith(WebProxy.cloudflareProxyEndpoint)) {
      return ResponseBody.fromBytes(
        utf8.encode(fallbackHtml),
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html; charset=utf-8'],
        },
      );
    }
    throw DioException(
      requestOptions: options,
      type: directErrorType,
      message: directErrorType == DioExceptionType.connectionTimeout
          ? 'Connection timed out'
          : 'Software caused connection abort (errno = 103)',
    );
  }

  @override
  void close({bool force = false}) {}
}

class _StubHtmlAdapter implements HttpClientAdapter {
  _StubHtmlAdapter(this.htmlByUrl);

  final Map<String, String> htmlByUrl;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    final html = htmlByUrl[url] ?? '';
    return ResponseBody.fromBytes(
      utf8.encode(html),
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('LzStringHelper & ManhuaguiSource', () {
    test('extractAndUnpackManhuaguiScript unpacks real Packer + LZString Base64 chapter script', () {
      // Real packed script captured from https://www.manhuagui.com/comic/7580/928165.html
      const realPackedHtml = r'''
<script type="text/javascript">window["\x65\x76\x61\x6c"](function(p,a,c,k,e,d){e=function(c){return(c<a?"":e(parseInt(c/a)))+((c=c%a)>35?String.fromCharCode(c+29):c.toString(36))};if(!''.replace(/^/,String)){while(c--)d[e(c)]=k[c]||e(c);k=[function(e){return d[e]}];e=function(){return'\\w+'};c=1;};while(c--)if(k[c])p=p.replace(new RegExp('\\b'+e(c)+'\\b','g'),k[c]);return p;}('S.x({"t":5,"s":"r","q":"5.2","p":o,"n":"4","l":["k.2.3","j.2.3","i.2.3","g.2.3","f.2.3","d.2.3","c.2.3","b.2.3","a.2.3","9.2.3","8.2.3","7.2.3","6.2.3","u.2.3","v.2.3","G.2.3","w.2.3","R.2.3","Q.2.3","P.2.3"],"O":N,"M":L,"K":"/J/y/H/4/","I":1,"F":"","E":0,"D":C,"B":{"e":A,"m":"z"}}).h();',55,55,'D7BWAcHNgdwUwEbmIGm8BMBOADIXejgHYBWADi2CywEYBmcqtOyyxsirDOrYz/TgNhBtCnACzBwAJzgBJAHYBLAC6dabBm2YAzeQBs4AZxABjWQEMAtnGAY0xSn2FH5AE2BJ5R4IAA5QM9GgUNjALrk3M0s3F0YxCkphKN55c0gAEVNFUxB5CQBFAHEAGXAAVREAeXkRRQALCQBPXIA3AGUATTQC6Ep8DDsO/EoOfR1rNEJKYgFJODrpV1k4AA9FabcdAHsjAGsAfSNPKIFq+QBHAFdTWSMK0xWpWWB9VMVjw3B9WnAUiuA0Mj1bzVMdPorNoFPoKnBXBRvowOFFuA0ALIACSAA='['\x73\x70\x6c\x69\x63']('\x7c'),0,{}))</script>
''';

      final unpacked =
          LzStringHelper.extractAndUnpackManhuaguiScript(realPackedHtml);
      expect(unpacked, isNotNull);
      expect(unpacked, contains('SMH.imgData('));
      expect(unpacked, contains('"bname":"一拳超人"'));

      final urls = ManhuaguiSource.parseImageUrlsFromUnpackedScript(unpacked!);
      expect(urls.length, 20);
      expect(
        urls.first,
        'https://i.hamreus.com/ps3/y/yiquanchaoren/%E7%AC%AC290%E8%AF%9D/0001.jpg.webp?e=1798117719&m=irQGLpU4Oi4thryLvSY2Ug',
      );
      expect(urls.last, contains('/0020.jpg.webp?e=1798117719'));
    });

    test('parseChaptersFromHtml reverses descending UL chunks into ascending order across groups', () {
      const sampleHtml = '''
<h4><span>单话</span></h4>
<div class="chapter-list cf mt10" id="chapter-list-1">
  <ul>
    <li><a href="/comic/7580/102.html" title="第02回"><span>第02回</span></a></li>
    <li><a href="/comic/7580/101.html" title="第01回"><span>第01回</span></a></li>
  </ul>
  <ul>
    <li><a href="/comic/7580/104.html" title="第04回"><span>第04回</span></a></li>
    <li><a href="/comic/7580/103.html" title="第03回"><span>第03回</span></a></li>
  </ul>
</div>
<h4><span>单行本</span></h4>
<div class="chapter-list cf mt10" id="chapter-list-2">
  <ul>
    <li><a href="/comic/7580/202.html" title="第02卷"><span>第02卷</span></a></li>
    <li><a href="/comic/7580/201.html" title="第01卷"><span>第01卷</span></a></li>
  </ul>
</div>
''';

      final chapters = ManhuaguiSource.parseChaptersFromHtml(
        html: sampleHtml,
        baseUrl: 'https://www.manhuagui.com',
      );

      expect(chapters.map((c) => c.title).toList(), [
        '第01回',
        '第02回',
        '第03回',
        '第04回',
        '[单行本] 第01卷',
        '[单行本] 第02卷',
      ]);
      expect(chapters.first.url, 'https://www.manhuagui.com/comic/7580/101.html');
    });

    test('imageHeaders include Referer matching configurable Base URL', () {
      final source = ManhuaguiSource(baseUrl: 'https://www.manhuagui.com');
      expect(source.imageHeaders['Referer'], 'https://www.manhuagui.com/');
      expect(source.imageHeaders['User-Agent'], isNotEmpty);

      source.baseUrl = 'https://tw.manhuagui.com/';
      expect(source.imageHeaders['Referer'], 'https://tw.manhuagui.com/');
    });

    test('SourceRegistry registers manhuagui with independent Base URL and badge', () {
      final registry = SourceRegistry();
      final src = registry.getById('manhuagui');
      expect(src, isNotNull);
      expect(src!.baseUrl, 'https://www.manhuagui.com');
      expect(registry.shortLabelFor('manhuagui'), '漫畫櫃');
    });

    test('searchManga parses Traditional Chinese tw.manhuagui.com search results including authors', () async {
      const twSearchHtml = '''
<div class="book-result">
  <ul>
    <li class="cf">
      <div class="book-cover">
        <a class="bcover" href="/comic/7580/" title="一拳超人">
          <img src="//cf.mhgui.com/cpic/m/7580.jpg" alt="一拳超人"/>
          <span class="tt">更新至第290話</span>
        </a>
      </div>
      <div class="book-detail">
        <dl>
          <dt><a href="/comic/7580/" title="一拳超人">一拳超人</a></dt>
          <dd class="status">
            <span><strong>狀態：</strong><span class="red">連載中</span></span>
            <span>最近于 [ <span class="red">2026-12-17 20:25</span> ]</span>
          </dd>
          <dd class="tags">
            <span><strong>類型：</strong><a href="/list/rexue/">熱血</a><em>,</em><a href="/list/gaoxiao/">搞笑</a></span>
          </dd>
          <dd class="tags">
            <span><strong>作者：</strong><a href="/author/277/" title="村田雄介">村田雄介</a><em>,</em><a href="/author/4793/" title="one">one</a></span>
          </dd>
          <dd class="intro"><strong>簡介：</strong>最強光頭英雄的故事。[詳情]</dd>
        </dl>
      </div>
    </li>
  </ul>
</div>
''';

      final dio = Dio();
      dio.httpClientAdapter = _StubHtmlAdapter({
        'https://tw.manhuagui.com/s/%E4%B8%80%E6%8B%B3%E8%B6%85%E4%BA%BA_p1.html':
            twSearchHtml,
      });
      final source = ManhuaguiSource(
        baseUrl: 'https://tw.manhuagui.com',
        dio: dio,
      );

      final results = await source.searchManga('一拳超人');
      expect(results, hasLength(1));
      final m = results.first;
      expect(m.title, '一拳超人');
      expect(m.author, '村田雄介 / one');
      expect(m.status, '連載中');
      expect(m.tags, ['熱血', '搞笑']);
      expect(m.description, '最強光頭英雄的故事。');
      expect(m.lastUpdatedAt, '2026-12-17');
    });

    test('getMangaDetail parses Traditional Chinese tw.manhuagui.com author and tags', () async {
      const twDetailHtml = '''
<div class="book-title"><h1>一拳超人</h1></div>
<p class="hcover"><img src="//cf.mhgui.com/cpic/b/7580.jpg"/><span class="text">更新至：第290話</span></p>
<ul class="detail-list cf">
  <li><span><strong>漫畫劇情：</strong><a href="/list/rexue/">熱血</a></span></li>
  <li><span><strong>漫畫作者：</strong><a href="/author/277/">村田雄介</a>、<a href="/author/4793/">ONE</a></span></li>
  <li class="status"><span><strong>漫畫狀態：</strong><span class="red">連載中</span>更新於：2026-12-17</span></li>
</ul>
<div id="intro-cut">最強光頭英雄的故事。</div>
''';

      final dio = Dio();
      dio.httpClientAdapter = _StubHtmlAdapter({
        'https://tw.manhuagui.com/comic/7580/': twDetailHtml,
      });
      final source = ManhuaguiSource(
        baseUrl: 'https://tw.manhuagui.com',
        dio: dio,
      );

      final detail = await source.getMangaDetail('https://tw.manhuagui.com/comic/7580/');
      expect(detail.author, '村田雄介 / ONE');
      expect(detail.tags, ['熱血']);
      expect(detail.status, '連載中');
      expect(detail.lastUpdatedAt, '2026-12-17');
    });

    test('WebProxy.buildCloudflareFallbackUrl builds Worker URL only for Cloudflare-proxied hosts', () {
      final mhUrl = WebProxy.buildCloudflareFallbackUrl(
        'https://i.hamreus.com/ps1/demo/001.jpg?e=1&m=2',
        headers: const {'Referer': 'https://www.manhuagui.com/'},
      );
      expect(mhUrl, isNotNull);
      expect(mhUrl, startsWith('${WebProxy.cloudflareProxyEndpoint}?'));
      expect(mhUrl, contains('i.hamreus.com'));
      expect(mhUrl, contains('ref='));

      expect(
        WebProxy.buildCloudflareFallbackUrl(mhUrl!),
        isNull,
      );
      expect(
        WebProxy.buildCloudflareFallbackUrl('https://api.mangadex.org/manga'),
        isNull,
      );
    });

    test('ManhuaguiSource automatically falls back to Frankfurt EU Edge Proxy on direct connection timeout and sticks', () async {
      WebProxy.clearCloudflarePreference();
      addTearDown(WebProxy.clearCloudflarePreference);
      const sampleListHtml = '''
<ul id="contList">
  <li>
    <a class="bcover" href="/comic/7580/" title="一拳超人">
      <img src="//cf.mhgui.com/cpic/b/7580.jpg" alt="一拳超人"/>
      <span class="tt">更新至第290話</span>
    </a>
    <span class="updateon">更新于：2026-12-18<em>9.0</em></span>
  </li>
</ul>
''';

      final adapter = _AbortDirectFallbackEdgeAdapter(
        sampleListHtml,
        directErrorType: DioExceptionType.connectionTimeout,
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final source = ManhuaguiSource(
        baseUrl: 'https://www.manhuagui.com',
        dio: dio,
        enableCloudflareFallback: true,
      );

      // First call: direct www + tw timeout -> automatically recovers via Frankfurt EU Edge Proxy.
      final first = await source.browseManga();
      expect(first, hasLength(1));
      expect(first.first.title, '一拳超人');
      expect(adapter.requestedUrls.length, 3);
      expect(adapter.requestedUrls[0], contains('www.manhuagui.com/list/view.html'));
      expect(adapter.requestedUrls[1], contains('tw.manhuagui.com/list/view.html'));
      expect(adapter.requestedUrls[2], startsWith(WebProxy.euProxyAbsoluteEndpoint));

      // Second call (page 2): sticks directly to Frankfurt EU Edge Proxy without re-hitting timed-out hosts.
      final second = await source.browseManga(page: 2);
      expect(second, hasLength(1));
      expect(adapter.requestedUrls.length, 4);
      expect(adapter.requestedUrls[3], startsWith(WebProxy.euProxyAbsoluteEndpoint));
    });

    test('ManhuaguiSource falls back to Cloudflare Worker secondary backup if EU Edge Proxy returns 504', () async {
      WebProxy.clearCloudflarePreference();
      addTearDown(WebProxy.clearCloudflarePreference);
      const sampleListHtml = '''
<ul id="contList">
  <li>
    <a class="bcover" href="/comic/7580/" title="一拳超人">
      <img src="//cf.mhgui.com/cpic/b/7580.jpg" alt="一拳超人"/>
      <span class="tt">更新至第290話</span>
    </a>
    <span class="updateon">更新于：2026-12-18<em>9.0</em></span>
  </li>
</ul>
''';

      final adapter = _AbortDirectFallbackEdgeAdapter(
        sampleListHtml,
        failEuProxy: true,
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final source = ManhuaguiSource(
        baseUrl: 'https://www.manhuagui.com',
        dio: dio,
        enableCloudflareFallback: true,
      );

      final first = await source.browseManga();
      expect(first, hasLength(1));
      expect(adapter.requestedUrls.length, 4);
      expect(adapter.requestedUrls[2], startsWith(WebProxy.euProxyAbsoluteEndpoint));
      expect(adapter.requestedUrls[3], startsWith(WebProxy.cloudflareProxyEndpoint));

      // Sticks to Cloudflare Worker on the next page because EU returned 504.
      final second = await source.browseManga(page: 2);
      expect(second, hasLength(1));
      expect(adapter.requestedUrls.length, 5);
      expect(adapter.requestedUrls[4], startsWith(WebProxy.cloudflareProxyEndpoint));
    });
  });
}
