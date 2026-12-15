import 'package:dio/dio.dart';

import '../constants/app_constants.dart';
import 'web_proxy.dart';

/// Shared HTTP client wrapper configured with mobile User-Agent and dynamic Referer.
/// Designed to be injected into real [MangaSource] adapters (e.g., Step 2).
class AppHttpClient {
  AppHttpClient({required String baseUrl}) : _baseUrl = _normalizeBaseUrl(baseUrl) {
    _dio = WebProxy.createDio(
      BaseOptions(
        baseUrl: _baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 15),
        headers: AppConstants.buildDefaultHeaders(_baseUrl),
        followRedirects: true,
        validateStatus: (status) => status != null && status < 500,
      ),
    );
  }

  late final Dio _dio;
  String _baseUrl;

  Dio get dio => _dio;

  String get baseUrl => _baseUrl;

  void updateBaseUrl(String newBaseUrl) {
    _baseUrl = _normalizeBaseUrl(newBaseUrl);
    _dio.options.baseUrl = _baseUrl;
    _dio.options.headers.addAll(AppConstants.buildDefaultHeaders(_baseUrl));
  }

  Map<String, String> get imageHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Referer': '$_baseUrl/',
      };

  static String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }
}
