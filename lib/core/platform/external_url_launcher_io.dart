import 'package:flutter/services.dart';

/// Opens a URL in the host OS external browser (e.g. Android Chrome) so
/// GitHub Release `.apk` downloads work natively without extra pub plugins.
class ExternalUrlLauncher {
  ExternalUrlLauncher._();

  static const MethodChannel _channel =
      MethodChannel('minimal_manga_reader/external_url');

  static Future<bool> openUrl(String url) async {
    try {
      final opened = await _channel.invokeMethod<bool>(
        'openUrl',
        {'url': url},
      );
      return opened == true;
    } catch (_) {
      return false;
    }
  }
}
