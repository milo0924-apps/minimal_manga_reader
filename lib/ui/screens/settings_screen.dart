import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/reader_settings.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/download_provider.dart';
import '../../providers/settings_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _baseUrlController;
  String? _syncedSourceId;

  @override
  void initState() {
    super.initState();
    final provider = context.read<SettingsProvider>();
    _syncedSourceId = provider.activeSource.id;
    _baseUrlController = TextEditingController(
      text: provider.settings.sourceBaseUrl,
    );
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    super.dispose();
  }

  Future<void> _saveBaseUrl() async {
    final value = _baseUrlController.text.trim();
    final uri = Uri.tryParse(value);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('請輸入有效的 http:// 或 https:// 網域網址')),
      );
      return;
    }
    await context.read<SettingsProvider>().updateSourceBaseUrl(value);
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('資料來源網域（Base URL）已更新')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsProvider = context.watch<SettingsProvider>();
    final downloadProvider = context.watch<DownloadProvider>();
    final settings = settingsProvider.settings;

    // Keep text field synced whenever activeSource changes (e.g. switched from SearchScreen).
    if (_syncedSourceId != settingsProvider.activeSource.id) {
      _syncedSourceId = settingsProvider.activeSource.id;
      _baseUrlController.text = settings.sourceBaseUrl;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const _SectionHeader(title: '閱讀模式切換（漫畫 / 輕小說）'),
          const SizedBox(height: 8),
          SegmentedButton<AppContentMode>(
            segments: const [
              ButtonSegment(
                value: AppContentMode.manga,
                icon: Icon(Icons.menu_book_rounded),
                label: Text('漫畫模式'),
              ),
              ButtonSegment(
                value: AppContentMode.novel,
                icon: Icon(Icons.auto_stories_rounded),
                label: Text('輕小說模式'),
              ),
            ],
            selected: {settings.contentMode},
            onSelectionChanged: (sel) async {
              await settingsProvider.setContentMode(sel.first);
              if (!mounted) return;
              _baseUrlController.text = settingsProvider.settings.sourceBaseUrl;
            },
          ),
          const Divider(height: 28),
          const _SectionHeader(title: '資料來源與網域設定'),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: settingsProvider.activeSource.id,
            decoration: const InputDecoration(
              labelText: '目前啟用的來源模組',
            ),
            items: settingsProvider.sourcesForCurrentMode
                .map(
                  (source) => DropdownMenuItem<String>(
                    value: source.id,
                    child: Text(source.name),
                  ),
                )
                .toList(),
            onChanged: (selectedId) async {
              if (selectedId == null) return;
              await settingsProvider.setActiveSource(selectedId);
              if (!mounted) return;
              _baseUrlController.text =
                  settingsProvider.settings.sourceBaseUrl;
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _baseUrlController,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: '目前來源的網域（Base URL）',
              hintText: settingsProvider.defaultBaseUrlForActiveSource,
              helperText:
                  '每個來源獨立保存自己的網域，切換來源時不會互相覆蓋',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton.icon(
                onPressed: _saveBaseUrl,
                icon: const Icon(Icons.save_outlined, size: 18),
                label: const Text('儲存網域'),
              ),
              const SizedBox(width: 10),
              TextButton(
                onPressed: () async {
                  await settingsProvider.resetActiveSourceBaseUrl();
                  if (!mounted) return;
                  _baseUrlController.text =
                      settingsProvider.settings.sourceBaseUrl;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已重設目前來源為預設網域')),
                  );
                },
                child: const Text('重設預設值'),
              ),
            ],
          ),
          const Divider(height: 32),
          const _SectionHeader(title: '預設閱讀體驗'),
          const SizedBox(height: 10),
          SegmentedButton<ReadingMode>(
            segments: const [
              ButtonSegment(
                value: ReadingMode.webtoon,
                icon: Icon(Icons.view_day_outlined),
                label: Text('條漫模式'),
              ),
              ButtonSegment(
                value: ReadingMode.manga,
                icon: Icon(Icons.menu_book_outlined),
                label: Text('日漫模式'),
              ),
            ],
            selected: {settings.readingMode},
            onSelectionChanged: (selection) {
              settingsProvider.setReadingMode(selection.first);
            },
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('日漫模式由右向左翻頁 (RTL)'),
            subtitle: const Text('關閉時改為由左向右翻頁'),
            value: settings.rightToLeft,
            onChanged: settingsProvider.setRightToLeft,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('日漫模式雙頁跨頁顯示（摺疊機推薦）'),
            subtitle: const Text('展開大螢幕時同時顯示左右兩頁，宛如翻閱實體單行本'),
            value: settings.doublePageSpread,
            onChanged: settingsProvider.setDoublePageSpread,
          ),
          const SizedBox(height: 8),
          const Text(
            '條漫畫面比例（大螢幕／Z Fold 6 優化）',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          SegmentedButton<WebtoonAspectMode>(
            segments: const [
              ButtonSegment(
                value: WebtoonAspectMode.fullWidth,
                label: Text('滿版'),
              ),
              ButtonSegment(
                value: WebtoonAspectMode.ratio4x3,
                label: Text('4:3'),
              ),
              ButtonSegment(
                value: WebtoonAspectMode.ratio9x16,
                label: Text('9:16'),
              ),
              ButtonSegment(
                value: WebtoonAspectMode.custom,
                label: Text('自訂'),
              ),
            ],
            selected: {settings.webtoonAspectMode},
            onSelectionChanged: (sel) =>
                settingsProvider.setWebtoonAspectMode(sel.first),
          ),
          if (settings.webtoonAspectMode == WebtoonAspectMode.custom)
            Row(
              children: [
                const Text('寬度比例', style: TextStyle(fontSize: 12)),
                Expanded(
                  child: Slider(
                    value: settings.webtoonWidthFraction,
                    min: 0.45,
                    max: 1.0,
                    divisions: 11,
                    onChanged: settingsProvider.setWebtoonWidthFraction,
                  ),
                ),
                Text(
                  '${(settings.webtoonWidthFraction * 100).round()}%',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          const Divider(height: 32),
          const _SectionHeader(title: '輕小說閱讀體驗'),
          const SizedBox(height: 8),
          Row(
            children: [
              const Text('預設字體大小', style: TextStyle(fontSize: 13)),
              Expanded(
                child: Slider(
                  value: settings.novelFontSize,
                  min: 14.0,
                  max: 28.0,
                  divisions: 14,
                  onChanged: settingsProvider.setNovelFontSize,
                ),
              ),
              Text(
                '${settings.novelFontSize.round()}',
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
          Row(
            children: [
              const Text('預設行距倍數', style: TextStyle(fontSize: 13)),
              Expanded(
                child: Slider(
                  value: settings.novelLineHeight,
                  min: 1.4,
                  max: 2.2,
                  divisions: 8,
                  onChanged: settingsProvider.setNovelLineHeight,
                ),
              ),
              Text(
                settings.novelLineHeight.toStringAsFixed(1),
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SegmentedButton<NovelReaderTheme>(
            segments: const [
              ButtonSegment(value: NovelReaderTheme.dark, label: Text('深色')),
              ButtonSegment(value: NovelReaderTheme.sepia, label: Text('米黃')),
              ButtonSegment(value: NovelReaderTheme.light, label: Text('淺色')),
              ButtonSegment(value: NovelReaderTheme.sage, label: Text('護眼綠')),
            ],
            selected: {settings.novelReaderTheme},
            onSelectionChanged: (sel) =>
                settingsProvider.setNovelReaderTheme(sel.first),
          ),
          const Divider(height: 32),
          const _SectionHeader(title: '外觀主題'),
          const SizedBox(height: 10),
          SegmentedButton<AppThemePreference>(
            segments: const [
              ButtonSegment(
                value: AppThemePreference.system,
                label: Text('跟隨系統'),
              ),
              ButtonSegment(
                value: AppThemePreference.light,
                label: Text('淺色'),
              ),
              ButtonSegment(
                value: AppThemePreference.dark,
                label: Text('深色'),
              ),
            ],
            selected: {settings.themePreference},
            onSelectionChanged: (selection) {
              settingsProvider.setThemePreference(selection.first);
            },
          ),
          const Divider(height: 32),
          const _SectionHeader(title: '離線下載與圖片快取'),
          const SizedBox(height: 6),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('離線章節快取空間'),
            subtitle: Text(
              downloadProvider.queuedCount > 0
                  ? '已下載 ${downloadProvider.totalDownloadedChapters} 話 · ${downloadProvider.formattedTotalSize}（下載中：${downloadProvider.queuedCount}）'
                  : '已下載 ${downloadProvider.totalDownloadedChapters} 話 · 佔用 ${downloadProvider.formattedTotalSize}',
            ),
            trailing: OutlinedButton(
              onPressed: downloadProvider.totalDownloadedChapters == 0
                  ? null
                  : () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('清除所有離線下載'),
                          content: Text(
                            '確定要刪除全部 ${downloadProvider.totalDownloadedChapters} 話離線圖片（${downloadProvider.formattedTotalSize}）嗎？',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: const Text('確定清除'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed == true) {
                        await downloadProvider.clearAllDownloads();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已清除所有離線章節快取')),
                        );
                      }
                    },
              child: const Text('清除空間'),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('清除記憶體圖片快取'),
            subtitle: const Text('釋放閱讀器暫存記憶體'),
            trailing: OutlinedButton(
              onPressed: () {
                PaintingBinding.instance.imageCache.clear();
                PaintingBinding.instance.imageCache.clearLiveImages();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已清除記憶體圖片快取')),
                );
              },
              child: const Text('清除'),
            ),
          ),
          const Divider(height: 32),
          const _SectionHeader(title: '書架與設定備份還原'),
          const SizedBox(height: 6),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('匯出備份（複製 JSON）'),
            subtitle: const Text('備份書架收藏、閱讀進度、歷史與網域設定至剪貼簿'),
            trailing: OutlinedButton(
              onPressed: () async {
                final json = context
                    .read<BookshelfProvider>()
                    .exportBackupJson(settings: settings);
                await Clipboard.setData(ClipboardData(text: json));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已將完整備份 JSON 複製到剪貼簿')),
                );
              },
              child: const Text('匯出'),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('匯入還原（貼上 JSON）'),
            subtitle: const Text('從先前的備份 JSON 還原書架與設定'),
            trailing: OutlinedButton(
              onPressed: () => _showImportBackupDialog(context),
              child: const Text('匯入'),
            ),
          ),
        ],
      ),
    );
  }
  Future<void> _showImportBackupDialog(BuildContext context) async {
    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('匯入書架與設定備份'),
        content: TextField(
          controller: controller,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: '請在此貼上先前匯出的備份 JSON 內容...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('開始還原'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (raw == null || raw.isEmpty || !context.mounted) return;
    try {
      final bookshelf = context.read<BookshelfProvider>();
      final settingsProvider = context.read<SettingsProvider>();
      final result = await bookshelf.importBackupJson(raw);
      if (result.settings != null) {
        await settingsProvider.restoreSettings(result.settings!);
      }
      if (!context.mounted) return;
      _baseUrlController.text = settingsProvider.settings.sourceBaseUrl;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('還原成功！共匯入 ${result.importedEntries} 筆書架與閱讀紀錄'),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('備份 JSON 格式無效：$e')),
      );
    }
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}
