import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/app.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/ui/screens/settings_screen.dart';

void main() {
  testWidgets('App boots cleanly with Bookshelf, History, Search, and Settings tabs',
      (WidgetTester tester) async {
    final storage = MemoryLocalStorageService();
    await storage.init();
    await storage.saveSettings(const ReaderSettings(activeSourceId: 'mock'));
    final registry = SourceRegistry(initialSourceId: 'mock');

    await tester.pumpWidget(
      MangaReaderApp(
        storage: storage,
        sourceRegistry: registry,
        seedDemoOnLaunch: false,
        checkUpdatesOnLaunch: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('我的書架'), findsOneWidget);
    expect(find.text('書架'), findsOneWidget);
    expect(find.text('歷史'), findsOneWidget);
    expect(find.text('搜尋'), findsOneWidget);
    expect(find.text('設定'), findsOneWidget);

    // Switch to History tab
    await tester.tap(find.text('歷史'));
    await tester.pumpAndSettle();
    expect(find.text('閱讀歷史'), findsOneWidget);

    // Switch to Settings tab and verify Base URL + Offline Cache UI
    await tester.tap(find.text('設定'));
    await tester.pumpAndSettle();
    expect(find.text('資料來源與網域設定'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('離線章節快取空間'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('離線章節快取空間'), findsOneWidget);
  });
}
