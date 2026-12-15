import 'dart:convert';
import 'dart:typed_data';

/// Pure-Dart JMComic (18comic) image strip descrambling math (matches
/// `jquery.photo-0.4.js` `get_num(aid, filename)`).
class JmComicDescrambler {
  JmComicDescrambler._();

  static const int defaultScrambleId = 220980;
  static const int _v1Threshold = 268850;
  static const int _v2Threshold = 421925;

  static final RegExp _photoUrlRe = RegExp(
    r'/media/photos/(\d+)/([^/?#]+)',
    caseSensitive: false,
  );

  /// Returns the number of horizontal slices to descramble for a JMComic
  /// page URL, or `0` if the image is not a scrambled JMComic page.
  static int sliceCountFromUrl(
    String imageUrl, {
    int scrambleId = defaultScrambleId,
  }) {
    final lower = imageUrl.toLowerCase();
    if (lower.contains('.gif')) return 0;
    final m = _photoUrlRe.firstMatch(imageUrl);
    if (m == null) return 0;
    final photoId = int.tryParse(m.group(1) ?? '');
    final fileName = m.group(2) ?? '';
    if (photoId == null || fileName.isEmpty) return 0;
    final dot = fileName.lastIndexOf('.');
    final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    return sliceCount(photoId, stem, scrambleId: scrambleId);
  }

  /// Exact port of JMComic `get_num(aid, pageStem)`:
  /// - `photoId < 220980` -> `0` (not scrambled)
  /// - `220980 <= photoId < 268850` -> `10`
  /// - `268850 <= photoId <= 421925` -> `((md5(id + stem).lastCodeUnit % 10) * 2) + 2`
  /// - `photoId >= 421926` -> `((md5(id + stem).lastCodeUnit % 8) * 2) + 2`
  static int sliceCount(
    int photoId,
    String pageStem, {
    int scrambleId = defaultScrambleId,
  }) {
    if (photoId < scrambleId) return 0;
    if (photoId < _v1Threshold) return 10;

    final hash = md5Hex('$photoId$pageStem');
    final lastCode = hash.codeUnitAt(hash.length - 1);
    final mod = photoId <= _v2Threshold ? 10 : 8;
    return (lastCode % mod) * 2 + 2;
  }

  /// Pure-Dart RFC 1321 MD5 hex digest (zero external dependencies).
  static String md5Hex(String input) {
    final bytes = utf8.encode(input);
    final bitLen = bytes.length * 8;

    final paddedLen = ((bytes.length + 8) ~/ 64 + 1) * 64;
    final padded = Uint8List(paddedLen);
    padded.setAll(0, bytes);
    padded[bytes.length] = 0x80;

    final bd = ByteData.sublistView(padded);
    bd.setUint32(paddedLen - 8, bitLen & 0xFFFFFFFF, Endian.little);
    bd.setUint32(paddedLen - 4, (bitLen ~/ 0x100000000) & 0xFFFFFFFF, Endian.little);

    var a0 = 0x67452301;
    var b0 = 0xefcdab89;
    var c0 = 0x98badcfe;
    var d0 = 0x10325476;

    const s = <int>[
      7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
      5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
      4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
      6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
    ];

    const k = <int>[
      0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee,
      0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
      0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
      0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
      0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa,
      0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
      0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed,
      0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
      0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
      0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
      0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05,
      0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
      0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039,
      0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
      0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
      0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
    ];

    int rotl32(int x, int c) {
      final v = x & 0xFFFFFFFF;
      return ((v << c) | (v >>> (32 - c))) & 0xFFFFFFFF;
    }

    final m = Uint32List(16);
    for (var offset = 0; offset < paddedLen; offset += 64) {
      for (var j = 0; j < 16; j++) {
        m[j] = bd.getUint32(offset + j * 4, Endian.little);
      }

      var a = a0;
      var b = b0;
      var c = c0;
      var d = d0;

      for (var i = 0; i < 64; i++) {
        int f;
        int g;
        if (i < 16) {
          f = (b & c) | ((~b & 0xFFFFFFFF) & d);
          g = i;
        } else if (i < 32) {
          f = (d & b) | ((~d & 0xFFFFFFFF) & c);
          g = (5 * i + 1) % 16;
        } else if (i < 48) {
          f = b ^ c ^ d;
          g = (3 * i + 5) % 16;
        } else {
          f = c ^ (b | (~d & 0xFFFFFFFF));
          g = (7 * i) % 16;
        }

        final temp = d;
        d = c;
        c = b;
        final sum = (a + f + k[i] + m[g]) & 0xFFFFFFFF;
        b = (b + rotl32(sum, s[i])) & 0xFFFFFFFF;
        a = temp;
      }

      a0 = (a0 + a) & 0xFFFFFFFF;
      b0 = (b0 + b) & 0xFFFFFFFF;
      c0 = (c0 + c) & 0xFFFFFFFF;
      d0 = (d0 + d) & 0xFFFFFFFF;
    }

    final out = Uint8List(16);
    final obd = ByteData.sublistView(out);
    obd.setUint32(0, a0, Endian.little);
    obd.setUint32(4, b0, Endian.little);
    obd.setUint32(8, c0, Endian.little);
    obd.setUint32(12, d0, Endian.little);

    final sb = StringBuffer();
    for (final byte in out) {
      sb.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }
}
