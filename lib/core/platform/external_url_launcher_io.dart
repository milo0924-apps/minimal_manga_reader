import 'dart:io';

import 'package:flutter/services.dart';

/// Opens a URL in the host OS external browser (Android Chrome via native
/// MethodChannel, Windows default browser via `rundll32`, macOS `open`, or
/// Linux `xdg-open`) without requiring extra native plugins.
class ExternalUrlLauncher {
  ExternalUrlLauncher._();

  static const MethodChannel _channel =
      MethodChannel('minimal_manga_reader/external_url');

  static Future<bool> openUrl(String url) async {
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        !uri.hasAuthority) {
      return false;
    }

    if (Platform.isWindows) {
      try {
        await Process.start(
          'rundll32',
          ['url.dll,FileProtocolHandler', uri.toString()],
          runInShell: false,
        );
        return true;
      } catch (_) {
        return false;
      }
    }

    if (Platform.isMacOS) {
      try {
        final res = await Process.run('open', [uri.toString()]);
        return res.exitCode == 0;
      } catch (_) {
        return false;
      }
    }

    if (Platform.isLinux) {
      try {
        final res = await Process.run('xdg-open', [uri.toString()]);
        return res.exitCode == 0;
      } catch (_) {
        return false;
      }
    }

    try {
      final opened = await _channel.invokeMethod<bool>(
        'openUrl',
        {'url': uri.toString()},
      );
      return opened == true;
    } catch (_) {
      return false;
    }
  }
}
