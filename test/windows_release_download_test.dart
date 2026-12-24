import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/constants/app_constants.dart';
import 'package:minimal_manga_reader/core/platform/web_platform_info.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/github_update_service.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/ui/widgets/app_download_card.dart';
import 'package:minimal_manga_reader/ui/widgets/web_onboarding_dialog.dart';
import 'package:provider/provider.dart';

void main() {
  group('Windows Desktop EXE Release Parsing & Download Links', () {
    test('GitHubUpdateService parses Windows EXE, Portable ZIP & Android APK assets',
        () {
      final info = GitHubUpdateService.parseReleaseJson(
        repoSlug: 'milo0924-apps/minimal_manga_reader',
        current: const AppSemanticVersion(
          major: 1,
          minor: 5,
          patch: 28,
          buildNumber: 39,
        ),
        json: {
          'tag_name': 'v1.5.29',
          'name': 'v1.5.29 (Build 40)',
          'body': 'Added Windows desktop installer .exe',
          'html_url':
              'https://github.com/milo0924-apps/minimal_manga_reader/releases/tag/v1.5.29',
          'published_at': '2026-12-24T12:00:00Z',
          'assets': [
            {
              'name': 'minimal-manga-reader-universal.apk',
              'browser_download_url':
                  'https://github.com/milo0924-apps/minimal_manga_reader/releases/download/v1.5.29/minimal-manga-reader-universal.apk',
            },
            {
              'name': 'minimal-manga-reader-arm64-v8a.apk',
              'browser_download_url':
                  'https://github.com/milo0924-apps/minimal_manga_reader/releases/download/v1.5.29/minimal-manga-reader-arm64-v8a.apk',
            },
            {
              'name': 'minimal-manga-reader-windows-portable.zip',
              'browser_download_url':
                  'https://github.com/milo0924-apps/minimal_manga_reader/releases/download/v1.5.29/minimal-manga-reader-windows-portable.zip',
            },
            {
              'name': 'minimal-manga-reader-windows-setup.exe',
              'browser_download_url':
                  'https://github.com/milo0924-apps/minimal_manga_reader/releases/download/v1.5.29/minimal-manga-reader-windows-setup.exe',
            },
          ],
        },
      );

      expect(info.hasUpdate, isTrue);
      expect(
        info.apkDownloadUrl,
        endsWith('minimal-manga-reader-arm64-v8a.apk'),
      );
      expect(
        info.windowsExeDownloadUrl,
        endsWith('minimal-manga-reader-windows-setup.exe'),
      );
      expect(
        info.windowsZipDownloadUrl,
        endsWith('minimal-manga-reader-windows-portable.zip'),
      );
      expect(
        info.bestDownloadUrlForPlatform(TargetPlatform.windows),
        equals(info.windowsExeDownloadUrl),
      );
      expect(
        info.bestDownloadUrlForPlatform(TargetPlatform.android),
        equals(info.apkDownloadUrl),
      );
    });

    test('WebPlatformInfo.isWindowsUserAgent detects Windows browsers accurately',
        () {
      expect(
        WebPlatformInfo.isWindowsUserAgent(
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/130.0.0.0 Safari/537.36',
        ),
        isTrue,
      );
      expect(
        WebPlatformInfo.isWindowsUserAgent(
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15',
        ),
        isFalse,
      );
      expect(
        AppConstants.latestReleaseAssetUrl(
          AppConstants.windowsSetupExeAssetName,
        ),
        equals(
          'https://github.com/milo0924-apps/minimal_manga_reader/releases/latest/download/minimal-manga-reader-windows-setup.exe',
        ),
      );
    });

    testWidgets(
        'AppDownloadCard renders Windows EXE, Portable ZIP, Android APK, and copy link buttons',
        (tester) async {
      final storage = MemoryLocalStorageService();
      final registry = SourceRegistry();
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsProvider>.value(
          value: settings,
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AppDownloadCard(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('app_download_card')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('download_windows_exe_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('download_windows_zip_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('download_android_apk_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('copy_windows_exe_link_btn')),
        findsOneWidget,
      );
    });

    testWidgets(
        'Desktop Web onboarding dialog highlights Windows EXE download button',
        (tester) async {
      final storage = MemoryLocalStorageService();
      final registry = SourceRegistry();
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsProvider>.value(
          value: settings,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const ValueKey('open_desktop_onboarding'),
                    onPressed: () => showWebOnboardingDialog(
                      context,
                      overridePlatform: WebClientPlatform.desktop,
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('open_desktop_onboarding')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('web_onboarding_windows_exe_btn')),
        findsOneWidget,
      );
      expect(find.textContaining('漫畫櫃'), findsOneWidget);
    });
  });
}
