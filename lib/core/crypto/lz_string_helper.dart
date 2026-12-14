/// Zero-dependency pure-Dart implementation of:
/// 1. Pieroxy LZString `decompressFromBase64`
/// 2. Dean Edwards Packer `eval(function(p,a,c,k,e,d)...)` unpacker
///
/// Used by [ManhuaguiSource] (LZString `__VIEWSTATE` + `SMH.imgData`) and
/// [ManhuarenSource] (plain `.split('|')` `newImgs` payloads) without WebView.
class LzStringHelper {
  LzStringHelper._();

  static const String _base64Alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';

  static final Map<int, int> _base64ReverseMap = _buildBase64ReverseMap();

  static Map<int, int> _buildBase64ReverseMap() {
    final map = <int, int>{};
    for (var i = 0; i < _base64Alphabet.length; i++) {
      map[_base64Alphabet.codeUnitAt(i)] = i;
    }
    return map;
  }

  /// Decompresses an LZString Base64-encoded string.
  /// Returns an empty string if [input] is empty or invalid.
  static String decompressFromBase64(String input) {
    if (input.isEmpty) return '';
    return _decompress(
      input.length,
      32,
      (index) => _base64ReverseMap[input.codeUnitAt(index)] ?? 0,
    );
  }

  static String _decompress(
    int length,
    int resetValue,
    int Function(int index) getNextValue,
  ) {
    final dictionary = <String>['0', '1', '2'];
    var enlargeIn = 4;
    var dictSize = 4;
    var numBits = 3;
    final result = StringBuffer();

    var dataVal = getNextValue(0);
    var dataPosition = resetValue;
    var dataIndex = 1;

    int readBits(int maxPower) {
      var bits = 0;
      var power = 1;
      while (power != maxPower) {
        final resb = dataVal & dataPosition;
        dataPosition >>= 1;
        if (dataPosition == 0) {
          dataPosition = resetValue;
          dataVal = dataIndex < length ? getNextValue(dataIndex) : 0;
          dataIndex++;
        }
        if (resb > 0) bits |= power;
        power <<= 1;
      }
      return bits;
    }

    final firstControl = readBits(4);
    late String firstChar;
    if (firstControl == 0) {
      firstChar = String.fromCharCode(readBits(256));
    } else if (firstControl == 1) {
      firstChar = String.fromCharCode(readBits(65536));
    } else if (firstControl == 2) {
      return '';
    } else {
      return '';
    }

    dictionary.add(firstChar);
    var w = firstChar;
    result.write(w);

    while (true) {
      if (dataIndex > length) return '';

      var code = readBits(1 << numBits);
      if (code == 0) {
        dictionary.add(String.fromCharCode(readBits(256)));
        code = dictSize;
        dictSize++;
        enlargeIn--;
      } else if (code == 1) {
        dictionary.add(String.fromCharCode(readBits(65536)));
        code = dictSize;
        dictSize++;
        enlargeIn--;
      } else if (code == 2) {
        return result.toString();
      }

      if (enlargeIn == 0) {
        enlargeIn = 1 << numBits;
        numBits++;
      }

      late String entry;
      if (code < dictionary.length) {
        entry = dictionary[code];
      } else if (code == dictSize) {
        entry = w + w[0];
      } else {
        return '';
      }

      result.write(entry);
      dictionary.add(w + entry[0]);
      dictSize++;
      enlargeIn--;
      w = entry;

      if (enlargeIn == 0) {
        enlargeIn = 1 << numBits;
        numBits++;
      }
    }
  }

  /// Encodes integer [n] in base [radix] (up to 62) matching Dean Edwards Packer.
  static String encodeRadix(int n, int radix) {
    const base36 = '0123456789abcdefghijklmnopqrstuvwxyz';
    final prefix = n < radix ? '' : encodeRadix(n ~/ radix, radix);
    final rem = n % radix;
    final suffix =
        rem > 35 ? String.fromCharCode(rem + 29) : base36[rem];
    return prefix + suffix;
  }

  /// Unpacks a Dean Edwards Packer payload `p` using base `a`, count `c`, and dictionary `k`.
  static String unpackPacker({
    required String payload,
    required int radix,
    required int count,
    required List<String> keywords,
  }) {
    final lookup = <String, String>{};
    for (var i = 0; i < count; i++) {
      final token = encodeRadix(i, radix);
      lookup[token] =
          (i < keywords.length && keywords[i].isNotEmpty) ? keywords[i] : token;
    }

    return payload.replaceAllMapped(
      RegExp(r'\b\w+\b'),
      (match) => lookup[match.group(0)!] ?? match.group(0)!,
    );
  }

  /// Extracts and unpacks Manhuagui's packed script block:
  /// `window["\x65\x76\x61\x6c"](function(p,a,c,k,e,d){...}('...',a,c,'<lzB64>'['\x73\x70\x6c\x69\x63']('\x7c'),0,{}))`
  /// Also handles plain `.split('|')` dictionaries if encountered.
  static String? extractAndUnpackManhuaguiScript(String html) {
    // Pattern 1: Manhuagui LZString base64 dictionary via ['\x73\x70\x6c\x69\x63']('\x7c') or .splic('|')
    final lzPattern = RegExp(
      r"""\}\('(.*?)',(\d+),(\d+),'([^']+)'(?:\['\\x73\\x70\\x6c\\x69\\x63'\]|\.splic)\((?:'\\x7c'|'\|')\)""",
      dotAll: true,
    );
    final lzMatch = lzPattern.firstMatch(html);
    if (lzMatch != null) {
      final payload = lzMatch.group(1)!.replaceAll(r"\'", "'");
      final radix = int.parse(lzMatch.group(2)!);
      final count = int.parse(lzMatch.group(3)!);
      final lzBase64 = lzMatch.group(4)!;
      final dictStr = decompressFromBase64(lzBase64);
      if (dictStr.isNotEmpty) {
        return unpackPacker(
          payload: payload,
          radix: radix,
          count: count,
          keywords: dictStr.split('|'),
        );
      }
    }

    // Pattern 2: Standard plain .split('|') dictionary fallback
    final plainPattern = RegExp(
      r"""\}\('(.*?)',(\d+),(\d+),'([^']+)'\.split\('\|'\)""",
      dotAll: true,
    );
    final plainMatch = plainPattern.firstMatch(html);
    if (plainMatch != null) {
      final payload = plainMatch.group(1)!.replaceAll(r"\'", "'");
      final radix = int.parse(plainMatch.group(2)!);
      final count = int.parse(plainMatch.group(3)!);
      final keywords = plainMatch.group(4)!.split('|');
      return unpackPacker(
        payload: payload,
        radix: radix,
        count: count,
        keywords: keywords,
      );
    }

    return null;
  }

  /// Extracts and unpacks all standard Dean Edwards Packer blocks using a
  /// plain `.split('|')` dictionary from [html].
  ///
  /// Used by [ManhuarenSource] where chapter pages embed `var newImgs=[...]`
  /// inside `eval(function(p,a,c,k,e,d){...}('...',a,c,'...'.split('|'),0,{}))`.
  static List<String> extractAllPackedScripts(String html) {
    final plainPattern = RegExp(
      r"""\}\('(.*?)',(\d+),(\d+),'([^']+)'\.split\('\|'\)""",
      dotAll: true,
    );
    final unpackedList = <String>[];
    for (final match in plainPattern.allMatches(html)) {
      final payload = match.group(1)!.replaceAll(r"\'", "'");
      final radix = int.tryParse(match.group(2) ?? '');
      final count = int.tryParse(match.group(3) ?? '');
      if (radix == null || count == null || radix < 2 || count < 0) continue;
      final keywords = match.group(4)!.split('|');
      unpackedList.add(
        unpackPacker(
          payload: payload,
          radix: radix,
          count: count,
          keywords: keywords,
        ),
      );
    }
    return unpackedList;
  }
}
