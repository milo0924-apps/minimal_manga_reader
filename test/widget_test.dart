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

    // Switch to Settings tab and verify priority-ordered layout (Sync/Guide/Reading top -> Updates/Contact -> Cache/Sources bottom)
    await tester.tap(find.text('設定'));
    await tester.pumpAndSettle();
    expect(find.text('跨裝置雲端同步（Google 帳號）'), findsOneWidget);
    expect(find.text('使用說明與教學'), findsOneWidget);

    final settingsScrollable = find
        .descendant(
          of: find.byType(SettingsScreen),
          matching: find.byType(Scrollable),
        )
        .first;

    await tester.scrollUntilVisible(
      find.text('版本資訊與 GitHub 更新'),
      250,
      scrollable: settingsScrollable,
    );
    expect(find.text('版本資訊與 GitHub 更新'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('意見回饋與聯絡作者'),
      250,
      scrollable: settingsScrollable,
    );
    expect(find.text('意見回饋與聯絡作者'), findsOneWidget);
    expect(find.text('Discord：108_milo'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('免責與版權聲明'),
      250,
      scrollable: settingsScrollable,
    );
    expect(find.text('免責與版權聲明'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('離線章節快取空間'),
      250,
      scrollable: settingsScrollable,
    );
    expect(find.text('離線章節快取空間'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('資料來源與網域設定'),
      250,
      scrollable: settingsScrollable,
    );
    expect(find.text('資料來源與網域設定'), findsOneWidget);
  });
}
