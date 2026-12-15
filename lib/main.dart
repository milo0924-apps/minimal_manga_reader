import 'package:flutter/material.dart';

import 'app.dart';
import 'services/download_service.dart';
import 'services/local_storage_service.dart';
import 'sources/source_registry.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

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

  runApp(
    MangaReaderApp(
      storage: storage,
      downloadService: downloadService,
      sourceRegistry: sourceRegistry,
    ),
  );
}
