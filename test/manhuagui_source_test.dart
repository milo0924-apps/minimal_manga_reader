import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/crypto/lz_string_helper.dart';
import 'package:minimal_manga_reader/sources/manhuagui_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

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
  });
}
