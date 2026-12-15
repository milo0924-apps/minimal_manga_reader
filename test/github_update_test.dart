import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/app.dart';
import 'package:minimal_manga_reader/core/constants/app_constants.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/services/github_update_service.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

class _FakeUpdateService extends GitHubUpdateService {
  _FakeUpdateService(this.mockInfo);

  final AppUpdateInfo mockInfo;

  @override
  Future<AppUpdateInfo> checkLatestVersion({
    required String repoSlug,
    String token = '',
    AppSemanticVersion? currentVersionOverride,
  }) async {
    return mockInfo;
  }
}

void main() {
  group('App version sync & semantic comparison', () {
    test('AppConstants version matches pubspec.yaml exactly', () {
      final pubspecText = File('pubspec.yaml').readAsStringSync();
      final parsed = GitHubUpdateService.parsePubspecVersion(pubspecText);
      expect(parsed, isNotNull);
      expect(
        '${parsed!.major}.${parsed.minor}.${parsed.patch}',
        AppConstants.appVersion,
      );
      expect(parsed.buildNumber, AppConstants.appBuildNumber);
    });

    test('compares semantic versions and build numbers accurately', () {
      final v110b2 = AppSemanticVersion.tryParse('1.1.0+2')!;
      final v120Tag = AppSemanticVersion.tryParse('v1.2.0')!;
      final v110Tag = AppSemanticVersion.tryParse('v1.1.0')!;
      final v110b3 = AppSemanticVersion.tryParse('v1.1.0 (Build 3)')!;
      final v109 = AppSemanticVersion.tryParse('1.0.9')!;

      expect(v120Tag.isNewerThan(v110b2), isTrue);
      expect(v110b3.isNewerThan(v110b2), isTrue);
      expect(v110Tag.isNewerThan(v110b2), isFalse);
      expect(v109.isNewerThan(v110b2), isFalse);
    });

    test('normalizes GitHub repo slugs and parses Release JSON picking arm64 APK', () {
      expect(
        GitHubUpdateService.normalizeRepoSlug(
          'https://github.com/milo0924-apps/minimal_manga_reader.git',
        ),
        'milo0924-apps/minimal_manga_reader',
      );

      final info = GitHubUpdateService.parseReleaseJson(
        repoSlug: 'milo0924-apps/minimal_manga_reader',
        current: AppSemanticVersion.tryParse('1.1.0+2'),
        json: {
          'tag_name': 'v1.2.0',
          'name': 'v1.2.0 (Build 3)',
          'body': '- 新增 GitHub 自動更新檢查\n- 修正封面載入',
          'published_at': '2026-12-16T08:00:00Z',
          'html_url': 'https://github.com/milo0924-apps/minimal_manga_reader/releases/tag/v1.2.0',
          'assets': [
            {
              'name': 'minimal-manga-reader-universal.apk',
              'browser_download_url': 'https://example.com/universal.apk',
            },
            {
              'name': 'minimal-manga-reader-arm64-v8a.apk',
              'browser_download_url': 'https://example.com/arm64.apk',
            },
          ],
        },
      );

      expect(info.hasUpdate, isTrue);
      expect(info.latestVersion, 'v1.2.0 (Build 3)');
      expect(info.publishedDate, '2026-12-16');
      expect(info.apkDownloadUrl, 'https://example.com/arm64.apk');
      expect(info.bestDownloadUrl, 'https://example.com/arm64.apk');
    });

    test('ReaderSettings.toBackupJson excludes sensitive githubToken', () {
      const settings = ReaderSettings(
        githubRepo: 'milo0924-apps/minimal_manga_reader',
        githubToken: 'github_pat_secret_value',
      );
      final backup = settings.toBackupJson();
      expect(backup.containsKey('githubToken'), isFalse);
      expect(backup['githubRepo'], 'milo0924-apps/minimal_manga_reader');
    });

    test('migrates legacy v1 saved githubRepo to current default slug automatically', () {
      final legacy = ReaderSettings.fromJson({
        'githubRepo': 'old-owner/minimal_manga_reader',
      });
      expect(legacy.githubRepo, AppConstants.defaultGitHubRepo);

      final v2Custom = ReaderSettings.fromJson({
        'githubRepo': 'custom-user/custom-repo',
        'githubRepoSchemaVersion': 2,
      });
      expect(v2Custom.githubRepo, 'custom-user/custom-repo');
    });
  });

  group('Startup update reminder dialog', () {
    testWidgets('shows update alert on launch when newer GitHub release exists',
        (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      await storage.saveSettings(
        const ReaderSettings(
          activeSourceId: 'mock',
          autoCheckUpdateOnStartup: true,
        ),
      );
      final registry = SourceRegistry(initialSourceId: 'mock');

      final fakeService = _FakeUpdateService(
        AppUpdateInfo(
          currentVersion: AppConstants.fullVersionLabel,
          latestVersion: 'v1.2.0 (Build 3)',
          hasUpdate: true,
          releaseTitle: 'v1.2.0 重大更新',
          releaseNotes: '• 支援自動更新提醒\n• 強化輕小說閱讀體驗',
          releaseUrl: 'https://github.com/milo0924-apps/minimal_manga_reader/releases/tag/v1.2.0',
          apkDownloadUrl: 'https://example.com/arm64.apk',
          publishedDate: '2026-12-16',
          checkedAt: DateTime(2026, 12, 16),
        ),
      );

      await tester.pumpWidget(
        MangaReaderApp(
          storage: storage,
          sourceRegistry: registry,
          updateService: fakeService,
          seedDemoOnLaunch: false,
          checkUpdatesOnLaunch: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('發現新版本'), findsOneWidget);
      expect(find.text('最新版本：v1.2.0 (Build 3)'), findsOneWidget);
      expect(find.text('前往下載'), findsOneWidget);

      // Tapping 略過此版本 persists ignoredUpdateVersion and closes dialog
      await tester.tap(find.text('略過此版本'));
      await tester.pumpAndSettle();
      expect(find.text('發現新版本'), findsNothing);
      expect(storage.loadSettings().ignoredUpdateVersion, 'v1.2.0 (Build 3)');
    });
  });
}
