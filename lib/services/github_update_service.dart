import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';

/// Parsed semantic version (`major.minor.patch+build`) supporting comparisons
/// across `v1.2.0`, `1.2.0+3`, `1.2.0 (Build 3)`, etc.
class AppSemanticVersion implements Comparable<AppSemanticVersion> {
  const AppSemanticVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.buildNumber,
  });

  final int major;
  final int minor;
  final int patch;
  final int? buildNumber;

  static AppSemanticVersion? tryParse(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final match = RegExp(
      r'v?(\d+)\.(\d+)(?:\.(\d+))?(?:(?:\+|[\s(]*Build\s*)(\d+))?',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match == null) return null;

    final major = int.tryParse(match.group(1) ?? '');
    final minor = int.tryParse(match.group(2) ?? '');
    final patch = int.tryParse(match.group(3) ?? '0') ?? 0;
    final build =
        match.group(4) != null ? int.tryParse(match.group(4)!) : null;
    if (major == null || minor == null) return null;

    return AppSemanticVersion(
      major: major,
      minor: minor,
      patch: patch,
      buildNumber: build,
    );
  }

  String get normalizedTag =>
      buildNumber != null ? '$major.$minor.$patch+$buildNumber' : '$major.$minor.$patch';

  String get displayLabel => buildNumber != null
      ? 'v$major.$minor.$patch (Build $buildNumber)'
      : 'v$major.$minor.$patch';

  @override
  int compareTo(AppSemanticVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    // Only compare build numbers when BOTH versions specify one, so a tag
    // `v1.1.0` doesn't falsely appear older/newer than installed `1.1.0+2`.
    if (buildNumber != null && other.buildNumber != null) {
      return buildNumber!.compareTo(other.buildNumber!);
    }
    return 0;
  }

  bool isNewerThan(AppSemanticVersion other) => compareTo(other) > 0;
}

/// Result of checking GitHub for the latest app release / version.
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.hasUpdate,
    required this.releaseTitle,
    required this.releaseNotes,
    required this.releaseUrl,
    this.apkDownloadUrl,
    this.windowsExeDownloadUrl,
    this.windowsZipDownloadUrl,
    this.publishedDate,
    required this.checkedAt,
    this.fromRelease = true,
  });

  final String currentVersion;
  final String latestVersion;
  final bool hasUpdate;
  final String releaseTitle;
  final String releaseNotes;
  final String releaseUrl;
  final String? apkDownloadUrl;
  final String? windowsExeDownloadUrl;
  final String? windowsZipDownloadUrl;
  final String? publishedDate;
  final DateTime checkedAt;

  /// True when fetched from GitHub Releases; false when inferred from `pubspec.yaml` on `main`.
  final bool fromRelease;

  String get bestDownloadUrl =>
      (apkDownloadUrl != null && apkDownloadUrl!.isNotEmpty)
          ? apkDownloadUrl!
          : releaseUrl;

  String get bestWindowsDownloadUrl {
    if (windowsExeDownloadUrl != null && windowsExeDownloadUrl!.isNotEmpty) {
      return windowsExeDownloadUrl!;
    }
    if (windowsZipDownloadUrl != null && windowsZipDownloadUrl!.isNotEmpty) {
      return windowsZipDownloadUrl!;
    }
    return releaseUrl;
  }

  String bestDownloadUrlForPlatform(TargetPlatform platform) {
    if (platform == TargetPlatform.windows) {
      return bestWindowsDownloadUrl;
    }
    return bestDownloadUrl;
  }
}

class GitHubUpdateException implements Exception {
  const GitHubUpdateException(
    this.message, {
    this.requiresToken = false,
    this.statusCode,
  });

  final String message;
  final bool requiresToken;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Checks GitHub Releases (and falls back to `pubspec.yaml` + latest commit on `main`)
/// to determine whether a newer version of the app is available.
///
/// Works seamlessly for both Public Repos and Private Repos (when an optional
/// read-only GitHub Personal Access Token with `Contents: Read` is provided).
class GitHubUpdateService {
  GitHubUpdateService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 12),
                followRedirects: true,
                validateStatus: (status) => status != null && status < 600,
              ),
            );

  final Dio _dio;

  static AppSemanticVersion get installedVersion =>
      AppSemanticVersion.tryParse(
        '${AppConstants.appVersion}+${AppConstants.appBuildNumber}',
      )!;

  /// Normalizes inputs like `https://github.com/owner/repo.git` or `owner/repo` -> `owner/repo`.
  static String normalizeRepoSlug(String raw) {
    var cleaned = raw.trim();
    cleaned = cleaned.replaceFirst(
      RegExp(r'^https?://(?:www\.)?github\.com/', caseSensitive: false),
      '',
    );
    cleaned = cleaned.replaceFirst(RegExp(r'\.git$'), '');
    cleaned = cleaned.replaceAll(RegExp(r'^/+|/+$'), '');
    final parts = cleaned.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts[0]}/${parts[1]}';
    }
    return cleaned;
  }

  /// Parses `version: X.Y.Z+B` from a `pubspec.yaml` text string.
  static AppSemanticVersion? parsePubspecVersion(String pubspecYaml) {
    final m = RegExp(r'^version\s*:\s*([^\s#]+)', multiLine: true)
        .firstMatch(pubspecYaml);
    if (m == null) return null;
    return AppSemanticVersion.tryParse(m.group(1));
  }

  /// Parses a GitHub Release JSON object into [AppUpdateInfo].
  static AppUpdateInfo parseReleaseJson({
    required Map<String, dynamic> json,
    required String repoSlug,
    AppSemanticVersion? current,
  }) {
    final installed = current ??
        AppSemanticVersion.tryParse(
          '${AppConstants.appVersion}+${AppConstants.appBuildNumber}',
        )!;
    final tagName = json['tag_name']?.toString().trim() ?? '';
    final title = (json['name']?.toString().trim().isNotEmpty ?? false)
        ? json['name'].toString().trim()
        : tagName;
    final body = json['body']?.toString().trim() ?? '';
    final htmlUrl = json['html_url']?.toString().trim() ??
        'https://github.com/$repoSlug/releases';
    final publishedDate = ChapterClassifier.normalizeDate(
      json['published_at']?.toString() ?? json['created_at']?.toString(),
    );

    String? preferredApkUrl;
    String? preferredWindowsExeUrl;
    String? preferredWindowsZipUrl;
    final assets = json['assets'];
    if (assets is List) {
      for (final item in assets) {
        if (item is! Map) continue;
        final name = item['name']?.toString().toLowerCase() ?? '';
        final dl = item['browser_download_url']?.toString().trim() ?? '';
        if (dl.isEmpty) continue;
        if (name.endsWith('.apk')) {
          if (name.contains('arm64')) {
            preferredApkUrl = dl;
          } else {
            preferredApkUrl ??= dl;
          }
        } else if (name.endsWith('.exe')) {
          if (name.contains('setup') || name.contains('windows')) {
            preferredWindowsExeUrl = dl;
          } else {
            preferredWindowsExeUrl ??= dl;
          }
        } else if (name.endsWith('.zip') && name.contains('windows')) {
          preferredWindowsZipUrl ??= dl;
        }
      }
    }

    final remoteVer =
        AppSemanticVersion.tryParse(title) ?? AppSemanticVersion.tryParse(tagName);
    final hasUpdate = remoteVer != null && remoteVer.isNewerThan(installed);

    return AppUpdateInfo(
      currentVersion: installed.displayLabel,
      latestVersion: remoteVer?.displayLabel ??
          (tagName.isNotEmpty ? tagName : '未知版本'),
      hasUpdate: hasUpdate,
      releaseTitle: title.isNotEmpty ? title : 'GitHub 最新版本',
      releaseNotes: body.isNotEmpty
          ? body
          : '請前往 GitHub Release 頁面查看完整更新說明與下載安裝檔。',
      releaseUrl: htmlUrl,
      apkDownloadUrl: preferredApkUrl,
      windowsExeDownloadUrl: preferredWindowsExeUrl,
      windowsZipDownloadUrl: preferredWindowsZipUrl,
      publishedDate: publishedDate,
      checkedAt: DateTime.now(),
      fromRelease: true,
    );
  }

  Map<String, String> _headers(String token) {
    final trimmedToken = token.trim();
    return {
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': 'MinimalMangaReader/${AppConstants.appVersion}',
      if (trimmedToken.isNotEmpty) 'Authorization': 'Bearer $trimmedToken',
    };
  }

  Future<AppUpdateInfo> checkLatestVersion({
    required String repoSlug,
    String token = '',
    AppSemanticVersion? currentVersionOverride,
  }) async {
    final normalizedRepo = normalizeRepoSlug(repoSlug);
    if (!normalizedRepo.contains('/')) {
      throw const GitHubUpdateException(
        'GitHub Repo 格式無效，請輸入「使用者名稱/專案名稱」',
      );
    }

    final installed = currentVersionOverride ??
        AppSemanticVersion.tryParse(
          '${AppConstants.appVersion}+${AppConstants.appBuildNumber}',
        )!;
    final headers = _headers(token);

    // 1. Primary path: GitHub Releases API (`/releases/latest`)
    final releaseResp = await _dio.get<dynamic>(
      'https://api.github.com/repos/$normalizedRepo/releases/latest',
      options: Options(headers: headers),
    );
    final relStatus = releaseResp.statusCode ?? 0;

    if (relStatus == 200) {
      final map = _asMap(releaseResp.data);
      if (map != null) {
        return parseReleaseJson(
          json: map,
          repoSlug: normalizedRepo,
          current: installed,
        );
      }
    } else if (relStatus == 401 || relStatus == 403) {
      throw GitHubUpdateException(
        token.trim().isEmpty
            ? 'GitHub API 存取受限（HTTP $relStatus），請稍後重試或於設定頁填入唯讀 GitHub Token'
            : 'GitHub Token 無效或權限不足（HTTP $relStatus），請確認已開啟 Contents: Read 權限',
        requiresToken: token.trim().isEmpty,
        statusCode: relStatus,
      );
    }

    // 2. Fallback path: inspect `pubspec.yaml` on default branch + latest commit
    //    (covers repos that haven't published a formal GitHub Release yet).
    final pubspecResp = await _dio.get<dynamic>(
      'https://api.github.com/repos/$normalizedRepo/contents/pubspec.yaml',
      options: Options(headers: headers),
    );
    final pubStatus = pubspecResp.statusCode ?? 0;

    if (pubStatus == 404 || pubStatus == 401 || pubStatus == 403) {
      if (token.trim().isEmpty) {
        throw GitHubUpdateException(
          '此專案為 Private Repo，請先於設定頁填入唯讀 GitHub Token（Fine-grained PAT，僅需 Contents: Read），即可自動比對 GitHub 最新版本。',
          requiresToken: true,
          statusCode: pubStatus,
        );
      }
      throw GitHubUpdateException(
        '無法讀取 GitHub 倉庫 $normalizedRepo（HTTP $pubStatus），請檢查 Repo 名稱與 Token 權限。',
        statusCode: pubStatus,
      );
    }

    if (pubStatus != 200) {
      throw GitHubUpdateException(
        '連線 GitHub 檢查更新失敗（HTTP $pubStatus）',
        statusCode: pubStatus,
      );
    }

    final pubMap = _asMap(pubspecResp.data);
    final encodedContent =
        (pubMap?['content']?.toString() ?? '').replaceAll(RegExp(r'\s+'), '');
    final decodedYaml = encodedContent.isNotEmpty
        ? utf8.decode(base64Decode(encodedContent), allowMalformed: true)
        : '';
    final remoteVer = parsePubspecVersion(decodedYaml);

    String commitNotes = '請前往 GitHub Actions 分頁下載最新編譯完成的 APK。';
    String? commitDate;
    try {
      final commitResp = await _dio.get<dynamic>(
        'https://api.github.com/repos/$normalizedRepo/commits?per_page=3',
        options: Options(headers: headers),
      );
      if (commitResp.statusCode == 200 && commitResp.data is List) {
        final commits = commitResp.data as List;
        final lines = <String>[];
        for (final c in commits) {
          if (c is! Map) continue;
          final commitObj = c['commit'];
          if (commitObj is! Map) continue;
          final msg = (commitObj['message']?.toString() ?? '').split('\n').first.trim();
          final dateStr = commitObj['committer'] is Map
              ? commitObj['committer']['date']?.toString()
              : null;
          commitDate ??= ChapterClassifier.normalizeDate(dateStr);
          if (msg.isNotEmpty) lines.add('• $msg');
        }
        if (lines.isNotEmpty) {
          commitNotes = lines.join('\n');
        }
      }
    } catch (_) {
      // Optional commit summary enrichment.
    }

    final hasUpdate = remoteVer != null && remoteVer.isNewerThan(installed);

    return AppUpdateInfo(
      currentVersion: installed.displayLabel,
      latestVersion: remoteVer?.displayLabel ?? '未知版本',
      hasUpdate: hasUpdate,
      releaseTitle: remoteVer != null
          ? 'GitHub 主分支 ${remoteVer.displayLabel}'
          : 'GitHub 最新提交',
      releaseNotes: commitNotes,
      releaseUrl: 'https://github.com/$normalizedRepo/actions',
      publishedDate: commitDate,
      checkedAt: DateTime.now(),
      fromRelease: false,
    );
  }

  static Map<String, dynamic>? _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    return null;
  }
}
