import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'firebase_options.dart';
import 'services/background_update_service.dart';
import 'services/desktop_cloud_sync_service.dart';
import 'services/download_service.dart';
import 'services/local_storage_service.dart';
import 'sources/source_registry.dart';

/// Headless Dart entrypoint invoked by Android WorkManager (`BookshelfUpdateWorker`)
/// to periodically check favorited bookshelf items even when the app is closed.
@pragma('vm:entry-point')
Future<void> backgroundBookshelfUpdateEntrypoint() async {
  await BackgroundUpdateService.runHeadlessBackgroundCheck();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final firebaseOptions = DefaultFirebaseOptions.currentPlatformOrNull;
  if (firebaseOptions != null) {
    try {
      await Firebase.initializeApp(options: firebaseOptions);
    } catch (_) {
      // Never block app startup if Firebase initialization fails offline.
    }
  }

  final storage = HiveLocalStorageService();
  await storage.init();

  final downloadService = FileDownloadService();
  await downloadService.init();

  final savedSettings = storage.loadSettings();
  final sourceRegistry = SourceRegistry(
    initialBaseUrls: savedSettings.sourceBaseUrls,
    initialSourceId: savedSettings.activeSourceId,
    initialNovelSourceId: savedSettings.activeNovelSourceId,
    initialDarkMangaSourceId: savedSettings.activeDarkMangaSourceId,
    initialContentMode: savedSettings.contentMode,
  );

  final cloudSyncService = createPlatformCloudSyncService(storage: storage);

  runApp(
    MangaReaderApp(
      storage: storage,
      downloadService: downloadService,
      sourceRegistry: sourceRegistry,
      cloudSyncService: cloudSyncService,
    ),
  );
}
