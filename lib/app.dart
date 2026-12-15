import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/app_theme.dart';
import 'providers/bookshelf_provider.dart';
import 'providers/download_provider.dart';
import 'providers/search_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/sync_provider.dart';
import 'providers/update_provider.dart';
import 'providers/web_bookmark_provider.dart';
import 'services/cloud_sync_service.dart';
import 'services/download_service.dart';
import 'services/github_update_service.dart';
import 'services/local_storage_service.dart';
import 'sources/source_registry.dart';
import 'ui/screens/home_screen.dart';

class MangaReaderApp extends StatelessWidget {
  const MangaReaderApp({
    super.key,
    required this.storage,
    required this.sourceRegistry,
    this.downloadService,
    this.updateService,
    this.cloudSyncService,
    this.seedDemoOnLaunch = true,
    this.checkUpdatesOnLaunch = true,
  });

  final LocalStorageService storage;
  final SourceRegistry sourceRegistry;
  final DownloadService? downloadService;
  final GitHubUpdateService? updateService;
  final CloudSyncService? cloudSyncService;
  final bool seedDemoOnLaunch;
  final bool checkUpdatesOnLaunch;

  @override
  Widget build(BuildContext context) {
    final effectiveDownloadService = downloadService ?? MemoryDownloadService();
    final effectiveCloudSyncService =
        cloudSyncService ?? const NoOpCloudSyncService();

    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => SettingsProvider(
            storage: storage,
            sourceRegistry: sourceRegistry,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) {
            final provider = BookshelfProvider(
              storage: storage,
              sourceRegistry: sourceRegistry,
            );
            if (seedDemoOnLaunch) {
              provider.seedDemoBookshelfIfEmpty();
            }
            return provider;
          },
        ),
        ChangeNotifierProvider(
          create: (_) => SearchProvider(
            storage: storage,
            sourceRegistry: sourceRegistry,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => DownloadProvider(
            downloadService: effectiveDownloadService,
            sourceRegistry: sourceRegistry,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => WebBookmarkProvider(storage: storage),
        ),
        ChangeNotifierProvider(
          create: (_) => UpdateProvider(service: updateService),
        ),
        ChangeNotifierProvider(
          lazy: false,
          create: (ctx) => SyncProvider(
            syncService: effectiveCloudSyncService,
            storage: storage,
            bookshelfProvider: ctx.read<BookshelfProvider>(),
            settingsProvider: ctx.read<SettingsProvider>(),
          ),
        ),
      ],
      child: Consumer<SettingsProvider>(
        builder: (context, settings, _) {
          return MaterialApp(
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            scrollBehavior: const _AppScrollBehavior(),
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: settings.themeMode,
            home: HomeScreen(checkUpdatesOnLaunch: checkUpdatesOnLaunch),
          );
        },
      ),
    );
  }
}

/// Enables smooth mouse-drag & trackpad scrolling across horizontal chip/source
/// bars on Web & Desktop in addition to touch gestures.
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      };
}
