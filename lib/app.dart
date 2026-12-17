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
import 'ui/widgets/global_back_input_scope.dart';

class MangaReaderApp extends StatefulWidget {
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
  State<MangaReaderApp> createState() => _MangaReaderAppState();
}

class _MangaReaderAppState extends State<MangaReaderApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final ValueNotifier<bool> _homeHasTabHistory = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _homeHasTabHistory.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveDownloadService =
        widget.downloadService ?? MemoryDownloadService();
    final effectiveCloudSyncService =
        widget.cloudSyncService ?? const NoOpCloudSyncService();

    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => SettingsProvider(
            storage: widget.storage,
            sourceRegistry: widget.sourceRegistry,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) {
            final provider = BookshelfProvider(
              storage: widget.storage,
              sourceRegistry: widget.sourceRegistry,
            );
            if (widget.seedDemoOnLaunch) {
              provider.seedDemoBookshelfIfEmpty();
            }
            return provider;
          },
        ),
        ChangeNotifierProvider(
          create: (_) => SearchProvider(
            storage: widget.storage,
            sourceRegistry: widget.sourceRegistry,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => DownloadProvider(
            downloadService: effectiveDownloadService,
            sourceRegistry: widget.sourceRegistry,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => WebBookmarkProvider(storage: widget.storage),
        ),
        ChangeNotifierProvider(
          create: (_) => UpdateProvider(service: widget.updateService),
        ),
        ChangeNotifierProvider(
          lazy: false,
          create: (ctx) => SyncProvider(
            syncService: effectiveCloudSyncService,
            storage: widget.storage,
            bookshelfProvider: ctx.read<BookshelfProvider>(),
            settingsProvider: ctx.read<SettingsProvider>(),
          ),
        ),
      ],
      child: Consumer<SettingsProvider>(
        builder: (context, settings, _) {
          return GlobalBackInputScope(
            navigatorKey: _navigatorKey,
            canHandleRootBack: () => _homeHasTabHistory.value,
            child: MaterialApp(
              navigatorKey: _navigatorKey,
              title: AppConstants.appName,
              debugShowCheckedModeBanner: false,
              scrollBehavior: const _AppScrollBehavior(),
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: settings.themeMode,
              home: HomeScreen(
                checkUpdatesOnLaunch: widget.checkUpdatesOnLaunch,
                hasTabHistoryNotifier: _homeHasTabHistory,
              ),
            ),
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
