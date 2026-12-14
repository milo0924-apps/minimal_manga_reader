import 'dart:convert';
import 'dart:typed_data';

/// Zero-dependency pure-Dart FIPS-197 AES-128-CBC + PKCS7 decryptor.
/// Used to decrypt MangaCopy web chapter lists (`/comicdetail/<pw>/chapters`)
/// and chapter page payloads (`contentKey`) without native/plugin friction.
class AesCbcHelper {
  AesCbcHelper._();

  static const List<int> _sBox = [
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
  ];

  static final List<int> _invSBox = _buildInvSBox();

  static const List<int> _rcon = [
    0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36,
  ];

  static List<int> _buildInvSBox() {
    final inv = List<int>.filled(256, 0);
    for (var i = 0; i < 256; i++) {
      inv[_sBox[i]] = i;
    }
    return inv;
  }

  /// Decrypts a MangaCopy AES payload where:
  /// - `payload.substring(0, 16)` is the 16-byte UTF-8 IV
  /// - `payload.substring(16)` is the hex-encoded AES-128-CBC ciphertext (PKCS7 padded)
  /// - `key` is the 16-byte UTF-8 key (`ccz` or `cct` from page HTML)
  static String decryptMangaCopyPayload(String payload, String key) {
    if (payload.length <= 16) {
      throw const FormatException('Encrypted payload is too short.');
    }
    final keyBytes = Uint8List.fromList(utf8.encode(key));
    if (keyBytes.length != 16) {
      throw FormatException(
        'Expected 16-byte AES-128 key, got ${keyBytes.length} bytes.',
      );
    }

    final ivBytes = Uint8List.fromList(utf8.encode(payload.substring(0, 16)));
    final cipherBytes = _hexToBytes(payload.substring(16));
    if (cipherBytes.isEmpty || cipherBytes.length % 16 != 0) {
      throw const FormatException('Ciphertext length must be a multiple of 16.');
    }

    final roundKeys = _expandKey128(keyBytes);
    final out = Uint8List(cipherBytes.length);
    var prevBlock = ivBytes;

    for (var offset = 0; offset < cipherBytes.length; offset += 16) {
      final block = cipherBytes.sublist(offset, offset + 16);
      final decrypted = _decryptBlock(block, roundKeys);
      for (var i = 0; i < 16; i++) {
        out[offset + i] = decrypted[i] ^ prevBlock[i];
      }
      prevBlock = block;
    }

    // Remove PKCS7 padding
    final padLen = out.last;
    var validPad = padLen >= 1 && padLen <= 16 && padLen <= out.length;
    if (validPad) {
      for (var i = out.length - padLen; i < out.length; i++) {
        if (out[i] != padLen) {
          validPad = false;
          break;
        }
      }
    }

    final unpadded = validPad ? out.sublist(0, out.length - padLen) : out;
    return utf8.decode(unpadded);
  }

  static Uint8List _hexToBytes(String hex) {
    final cleaned = hex.trim();
    if (cleaned.length.isOdd) {
      throw const FormatException('Invalid hex string length.');
    }
    final bytes = Uint8List(cleaned.length ~/ 2);
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = int.parse(cleaned.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return bytes;
  }

  static int _gmul(int a, int b) {
    var p = 0;
    var aa = a;
    var bb = b;
    for (var i = 0; i < 8; i++) {
      if ((bb & 1) != 0) p ^= aa;
      final hi = aa & 0x80;
      aa = (aa << 1) & 0xFF;
      if (hi != 0) aa ^= 0x1B;
      bb >>= 1;
    }
    return p;
  }

  static List<List<int>> _expandKey128(Uint8List key) {
    final w = List<List<int>>.generate(
      4,
      (i) => [key[i * 4], key[i * 4 + 1], key[i * 4 + 2], key[i * 4 + 3]],
      growable: true,
    );

    for (var i = 4; i < 44; i++) {
      var temp = List<int>.from(w[i - 1]);
      if (i % 4 == 0) {
        temp = [
          _sBox[temp[1]] ^ _rcon[i ~/ 4],
          _sBox[temp[2]],
          _sBox[temp[3]],
          _sBox[temp[0]],
        ];
      }
      w.add([
        w[i - 4][0] ^ temp[0],
        w[i - 4][1] ^ temp[1],
        w[i - 4][2] ^ temp[2],
        w[i - 4][3] ^ temp[3],
      ]);
    }

    return List<List<int>>.generate(
      11,
      (r) => [
        ...w[r * 4],
        ...w[r * 4 + 1],
        ...w[r * 4 + 2],
        ...w[r * 4 + 3],
      ],
    );
  }

  static List<int> _decryptBlock(Uint8List block, List<List<int>> roundKeys) {
    var s = List<int>.generate(16, (i) => block[i] ^ roundKeys[10][i]);

    for (var r = 9; r >= 0; r--) {
      // InvShiftRows (column-major state)
      final t1 = s[13];
      s[13] = s[9];
      s[9] = s[5];
      s[5] = s[1];
      s[1] = t1;

      final t2a = s[2];
      final t2b = s[6];
      s[2] = s[10];
      s[6] = s[14];
      s[10] = t2a;
      s[14] = t2b;

      final t3 = s[3];
      s[3] = s[7];
      s[7] = s[11];
      s[11] = s[15];
      s[15] = t3;

      // InvSubBytes + AddRoundKey
      final rk = roundKeys[r];
      for (var i = 0; i < 16; i++) {
        s[i] = _invSBox[s[i]] ^ rk[i];
      }

      if (r > 0) {
        // InvMixColumns
        final ns = List<int>.filled(16, 0);
        for (var c = 0; c < 4; c++) {
          final o = c * 4;
          final a0 = s[o];
          final a1 = s[o + 1];
          final a2 = s[o + 2];
          final a3 = s[o + 3];
          ns[o] = _gmul(a0, 14) ^ _gmul(a1, 11) ^ _gmul(a2, 13) ^ _gmul(a3, 9);
          ns[o + 1] =
              _gmul(a0, 9) ^ _gmul(a1, 14) ^ _gmul(a2, 11) ^ _gmul(a3, 13);
          ns[o + 2] =
              _gmul(a0, 13) ^ _gmul(a1, 9) ^ _gmul(a2, 14) ^ _gmul(a3, 11);
          ns[o + 3] =
              _gmul(a0, 11) ^ _gmul(a1, 13) ^ _gmul(a2, 9) ^ _gmul(a3, 14);
        }
        s = ns;
      }
    }

    return s;
  }
}
