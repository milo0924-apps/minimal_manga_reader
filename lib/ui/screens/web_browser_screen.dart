import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/constants/app_constants.dart';
import '../../core/platform/external_url_launcher.dart';
import '../../core/web/web_image_extractor.dart';
import '../../models/chapter.dart';
import '../../models/manga.dart';
import '../../models/reader_settings.dart';
import '../../providers/settings_provider.dart';
import '../../providers/web_bookmark_provider.dart';
import '../widgets/desktop_content_frame.dart';
import 'novel_reader_screen.dart';
import 'reader_screen.dart';

/// Visible interactive in-app WebView browser for sites that require normal
/// user interaction in a browser (e.g. https://www.baozimh.com, https://www.bilinovel.com, or any custom site).
///
/// Features:
/// - Editable address bar, Back / Forward / Reload navigation controls
/// - Optional user-toggled cosmetic CSS filter to hide floating ad banners
/// - Hive-backed web bookmarks shortcut sheet
/// - User-triggered FloatingActionButton ("提取本頁圖片閱讀" or "提取本頁文字閱讀")
///   that reads already-rendered images/text from the active page and opens them
///   in [ReaderScreen] or [NovelReaderScreen].
class WebBrowserScreen extends StatefulWidget {
  const WebBrowserScreen({
    super.key,
    this.initialUrl = AppConstants.defaultWebBrowserUrl,
    this.isNovelMode = false,
    this.isAnimeMode = false,
    this.contentMode,
  });

  final String initialUrl;
  final bool isNovelMode;
  final bool isAnimeMode;
  final AppContentMode? contentMode;

  @override
  State<WebBrowserScreen> createState() => _WebBrowserScreenState();
}

class _WebBrowserScreenState extends State<WebBrowserScreen> {
  late final WebViewController _controller;
  late final TextEditingController _urlController;

  String _currentUrl = '';
  String _pageTitle = '';
  int _loadingProgress = 0;
  bool _canGoBack = false;
  bool _canGoForward = false;
  bool _adFilterEnabled = false;
  bool _isExtracting = false;
  late bool _extractAsNovel;

  bool get _useFallbackBrowser => kIsWeb || WebViewPlatform.instance == null;

  AppContentMode get _resolvedContentMode =>
      widget.contentMode ??
      (widget.isAnimeMode
          ? AppContentMode.anime
          : (widget.isNovelMode ? AppContentMode.novel : AppContentMode.manga));

  bool get _isAnimeMode =>
      widget.isAnimeMode || _resolvedContentMode == AppContentMode.anime;

  Future<void> _openWebHomeSettingsDialog() async {
    final settingsProvider = context.read<SettingsProvider>();
    final mode = _resolvedContentMode;
    final currentHome = settingsProvider.settings.webHomeUrlFor(mode);
    final defaultHome = ReaderSettings.defaultWebHomeUrlFor(mode);
    final controller = TextEditingController(text: currentHome);

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('網頁模式主頁設定'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '設定每次打開「網頁模式」時預設載入的網站，不再固定為包子漫畫主頁：',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('web_home_url_input'),
                controller: controller,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: '主頁網址',
                  hintText: defaultHome,
                ),
              ),
              if (!_useFallbackBrowser && _currentUrl.isNotEmpty) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () {
                    controller.text = _currentUrl;
                  },
                  icon: const Icon(Icons.my_location_rounded, size: 16),
                  label: const Text('填入目前開啟的網頁'),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('reset'),
            child: const Text('重設預設'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('web_home_url_save_btn'),
            onPressed: () => Navigator.of(ctx).pop('save'),
            child: const Text('儲存主頁'),
          ),
        ],
      ),
    );

    final typedUrl = controller.text.trim();
    controller.dispose();
    if (!mounted || action == null) return;

    if (action == 'reset') {
      await settingsProvider.resetWebHomeUrlFor(mode);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已重設網頁主頁為預設值：$defaultHome')),
      );
      return;
    }

    if (action == 'save' && typedUrl.isNotEmpty) {
      final normalized = _normalizeInputUrl(typedUrl);
      final uri = Uri.tryParse(normalized);
      if (uri == null || !uri.hasAuthority) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('請輸入有效的網址')),
        );
        return;
      }
      await settingsProvider.setWebHomeUrlFor(mode, normalized);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已將網頁主頁設為：$normalized')),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _extractAsNovel = widget.isNovelMode;
    _currentUrl = _normalizeInputUrl(widget.initialUrl);
    _urlController = TextEditingController(text: _currentUrl);

    if (_useFallbackBrowser) return;

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted) return;
            setState(() => _loadingProgress = progress);
          },
          onPageStarted: (url) {
            if (!mounted) return;
            setState(() {
              _currentUrl = url;
              _urlController.text = url;
            });
          },
          onPageFinished: (url) async {
            await _syncNavigationState(url);
            if (_adFilterEnabled) {
              await _controller.runJavaScript(
                WebImageExtractor.applyAdFilterCssJs,
              );
            }
          },
          onUrlChange: (change) {
            final url = change.url;
            if (url != null && mounted) {
              setState(() {
                _currentUrl = url;
                _urlController.text = url;
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(_currentUrl));
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  static String _normalizeInputUrl(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return AppConstants.defaultWebBrowserUrl;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    return 'https://$trimmed';
  }

  Future<void> _syncNavigationState(String url) async {
    final canBack = await _controller.canGoBack();
    final canFwd = await _controller.canGoForward();
    final title = await _controller.getTitle();
    if (!mounted) return;
    setState(() {
      _currentUrl = url;
      _urlController.text = url;
      _pageTitle = title?.trim() ?? '';
      _canGoBack = canBack;
      _canGoForward = canFwd;
    });
  }

  Future<void> _navigateTo(String rawUrl) async {
    final normalized = _normalizeInputUrl(rawUrl);
    final uri = Uri.tryParse(normalized);
    if (uri == null || !uri.hasAuthority) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('請輸入有效的網址')),
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _currentUrl = normalized;
      _urlController.text = normalized;
    });
    await _controller.loadRequest(uri);
  }

  Future<void> _toggleAdFilter() async {
    final next = !_adFilterEnabled;
    setState(() => _adFilterEnabled = next);
    try {
      await _controller.runJavaScript(
        next
            ? WebImageExtractor.applyAdFilterCssJs
            : WebImageExtractor.removeAdFilterCssJs,
      );
    } catch (_) {}
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(next ? '已開啟懸浮廣告橫幅過濾 (CSS)' : '已關閉懸浮廣告橫幅過濾'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _extractAndOpenReader() async {
    if (_isExtracting) return;
    setState(() => _isExtracting = true);

    try {
      if (_extractAsNovel) {
        final rawResult = await _controller.runJavaScriptReturningResult(
          WebImageExtractor.extractNovelTextJs,
        );
        final extracted =
            WebImageExtractor.parseNovelExtractionResult(rawResult);

        if (!mounted) return;
        if (extracted.content.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('目前畫面未偵測到小說正文，請先進入章節閱讀頁並確認文字已載入'),
            ),
          );
          return;
        }

        final pageUrl =
            extracted.pageUrl.isNotEmpty ? extracted.pageUrl : _currentUrl;
        final pageTitle =
            extracted.title.isNotEmpty ? extracted.title : '網頁輕小說章節';

        final virtualNovel = Manga(
          id: pageUrl,
          sourceId: 'web_browser',
          title: pageTitle,
          url: pageUrl,
          coverUrl: '',
          isNovel: true,
        );
        final virtualChapter = Chapter(
          id: pageUrl,
          title: pageTitle,
          url: pageUrl,
          index: 0,
        );

        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => NovelReaderScreen(
              manga: virtualNovel,
              chapters: [virtualChapter],
              initialChapterIndex: 0,
              preloadedContent: extracted.content,
              saveProgress: false,
            ),
          ),
        );
        return;
      }

      final rawResult = await _controller.runJavaScriptReturningResult(
        WebImageExtractor.extractImagesJs,
      );
      final extracted = WebImageExtractor.parseExtractionResult(rawResult);

      if (!mounted) return;
      if (extracted.pages.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('目前畫面未偵測到漫畫圖片，請先進入章節閱讀頁並確認圖片已載入'),
          ),
        );
        return;
      }

      final pageUrl =
          extracted.pageUrl.isNotEmpty ? extracted.pageUrl : _currentUrl;
      final pageTitle =
          extracted.title.isNotEmpty ? extracted.title : '網頁提取章節';

      final virtualManga = Manga(
        id: pageUrl,
        sourceId: 'web_browser',
        title: pageTitle,
        url: pageUrl,
        coverUrl: extracted.pages.first.imageUrl,
      );
      final virtualChapter = Chapter(
        id: pageUrl,
        title: '網頁模式（共 ${extracted.pages.length} 頁）',
        url: pageUrl,
        index: 0,
      );

      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ReaderScreen(
            manga: virtualManga,
            chapters: [virtualChapter],
            initialChapterIndex: 0,
            preloadedPages: extracted.pages,
            saveProgress: false,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('提取內容失敗：$e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isExtracting = false);
      }
    }
  }

  void _openBookmarksSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) {
        return Consumer<WebBookmarkProvider>(
          builder: (context, provider, _) {
            final items = provider.bookmarks;
            return SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Row(
                      children: [
                        const Text(
                          '網頁書籤',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () async {
                            await provider.toggleBookmark(
                              title: _pageTitle.isNotEmpty
                                  ? _pageTitle
                                  : _currentUrl,
                              url: _currentUrl,
                            );
                          },
                          icon: Icon(
                            provider.isBookmarked(_currentUrl)
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                            size: 18,
                          ),
                          label: Text(
                            provider.isBookmarked(_currentUrl)
                                ? '移除目前頁面'
                                : '收藏目前頁面',
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('尚無網頁書籤'),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: items.length,
                        itemBuilder: (context, idx) {
                          final bm = items[idx];
                          return ListTile(
                            leading: const Icon(Icons.public_rounded),
                            title: Text(
                              bm.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              bm.url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: '設為網頁主頁',
                                  icon: const Icon(Icons.home_outlined, size: 20),
                                  onPressed: () async {
                                    await context
                                        .read<SettingsProvider>()
                                        .setWebHomeUrlFor(
                                          _resolvedContentMode,
                                          bm.url,
                                        );
                                    if (!context.mounted) return;
                                    Navigator.of(sheetCtx).pop();
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('已將「${bm.title}」設為網頁主頁'),
                                      ),
                                    );
                                  },
                                ),
                                IconButton(
                                  tooltip: '刪除書籤',
                                  icon: const Icon(Icons.delete_outline_rounded),
                                  onPressed: () =>
                                      provider.removeBookmarkById(bm.id),
                                ),
                              ],
                            ),
                            onTap: () {
                              Navigator.of(sheetCtx).pop();
                              _navigateTo(bm.url);
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bookmarkProvider = context.watch<WebBookmarkProvider>();
    final isBookmarked = bookmarkProvider.isBookmarked(_currentUrl);
    final colorScheme = Theme.of(context).colorScheme;

    if (_useFallbackBrowser) {
      final bookmarks = bookmarkProvider.bookmarks;
      final savedHome = context
          .watch<SettingsProvider>()
          .settings
          .webHomeUrlFor(_resolvedContentMode);
      final bannerTitle = kIsWeb
          ? '網頁版（iOS Safari / PWA）'
          : '桌面版外部瀏覽器模式（Windows）';
      return Scaffold(
        appBar: AppBar(
          title: const Text('網頁書籤與外部網站'),
          actions: [
            IconButton(
              key: const ValueKey('web_browser_home_settings_btn'),
              tooltip: '設定預設主頁',
              icon: const Icon(Icons.home_outlined),
              onPressed: _openWebHomeSettingsDialog,
            ),
          ],
        ),
        body: DesktopContentFrame(
          maxWidth: 860,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            bannerTitle,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _openWebHomeSettingsDialog,
                          icon: const Icon(Icons.edit_outlined, size: 16),
                          label: const Text('設定主頁'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '目前預設主頁：$savedHome',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '所有內建漫畫、輕小說與暗黑漫來源皆可直接於「搜尋」分頁流暢閱讀。'
                      '如需瀏覽外部網站，可在下方輸入網址並以瀏覽器新分頁開啟。',
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _urlController,
                            keyboardType: TextInputType.url,
                            decoration: const InputDecoration(
                              hintText: '輸入網址...',
                              isDense: true,
                            ),
                            onSubmitted: (v) => ExternalUrlLauncher.openUrl(
                              _normalizeInputUrl(v),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: () => ExternalUrlLauncher.openUrl(
                            _normalizeInputUrl(_urlController.text),
                          ),
                          icon: const Icon(Icons.open_in_new_rounded, size: 16),
                          label: const Text('開啟'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                '常用網頁書籤',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              for (final bm in bookmarks)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.public_rounded),
                  title: Text(
                    bm.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    bm.url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '設為預設主頁',
                        icon: const Icon(Icons.home_outlined, size: 20),
                        onPressed: () async {
                          await context
                              .read<SettingsProvider>()
                              .setWebHomeUrlFor(_resolvedContentMode, bm.url);
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('已將「${bm.title}」設為預設主頁')),
                          );
                        },
                      ),
                      const Icon(Icons.open_in_new_rounded, size: 18),
                    ],
                  ),
                  onTap: () => ExternalUrlLauncher.openUrl(bm.url),
                ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 4,
        title: SizedBox(
          height: 40,
          child: TextField(
            controller: _urlController,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
              hintText: '輸入漫畫網站網址...',
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            onSubmitted: _navigateTo,
          ),
        ),
        actions: [
          IconButton(
            tooltip: isBookmarked ? '移除書籤' : '加入書籤',
            icon: Icon(
              isBookmarked ? Icons.star_rounded : Icons.star_border_rounded,
              color: isBookmarked ? Colors.amber : null,
            ),
            onPressed: () async {
              final added = await bookmarkProvider.toggleBookmark(
                title: _pageTitle.isNotEmpty ? _pageTitle : _currentUrl,
                url: _currentUrl,
              );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(added ? '已加入網頁書籤' : '已從網頁書籤移除'),
                  duration: const Duration(seconds: 1),
                ),
              );
            },
          ),
          IconButton(
            tooltip: '書籤列表',
            icon: const Icon(Icons.bookmarks_outlined),
            onPressed: _openBookmarksSheet,
          ),
          IconButton(
            key: const ValueKey('web_browser_home_settings_btn'),
            tooltip: '設定網頁主頁',
            icon: const Icon(Icons.tune_rounded),
            onPressed: _openWebHomeSettingsDialog,
          ),
        ],
        bottom: _loadingProgress > 0 && _loadingProgress < 100
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(
                  value: _loadingProgress / 100.0,
                  minHeight: 3,
                ),
              )
            : null,
      ),
      body: WebViewWidget(controller: _controller),
      floatingActionButton: _isAnimeMode
          ? null
          : FloatingActionButton.extended(
              onPressed: _isExtracting ? null : _extractAndOpenReader,
              icon: _isExtracting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      _extractAsNovel
                          ? Icons.article_outlined
                          : Icons.auto_stories_rounded,
                    ),
              label: Text(
                _isExtracting
                    ? '提取中...'
                    : (_extractAsNovel ? '提取本頁文字閱讀' : '提取本頁圖片閱讀'),
              ),
            ),
      bottomNavigationBar: SafeArea(
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainer,
            border: Border(
              top: BorderSide(color: colorScheme.outlineVariant),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                tooltip: '上一頁',
                onPressed: _canGoBack ? () => _controller.goBack() : null,
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
              ),
              IconButton(
                tooltip: '下一頁',
                onPressed: _canGoForward ? () => _controller.goForward() : null,
                icon: const Icon(Icons.arrow_forward_ios_rounded, size: 18),
              ),
              IconButton(
                tooltip: '回到自訂主頁',
                onPressed: () {
                  final home = context
                      .read<SettingsProvider>()
                      .settings
                      .webHomeUrlFor(_resolvedContentMode);
                  _navigateTo(home);
                },
                icon: const Icon(Icons.home_outlined, size: 20),
              ),
              IconButton(
                tooltip: '重新整理',
                onPressed: () => _controller.reload(),
                icon: const Icon(Icons.refresh_rounded),
              ),
              if (_isAnimeMode)
                IconButton(
                  tooltip: '於外部瀏覽器 / App 開啟',
                  onPressed: () => ExternalUrlLauncher.openUrl(_currentUrl),
                  icon: Icon(
                    Icons.open_in_new_rounded,
                    color: colorScheme.primary,
                  ),
                )
              else
                IconButton(
                  tooltip: _extractAsNovel ? '目前：文字提取（點此切換圖片提取）' : '目前：圖片提取（點此切換文字提取）',
                onPressed: () {
                  setState(() => _extractAsNovel = !_extractAsNovel);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        _extractAsNovel
                            ? '已切換為輕小說文字提取模式'
                            : '已切換為漫畫圖片提取模式',
                      ),
                      duration: const Duration(seconds: 1),
                    ),
                  );
                },
                icon: Icon(
                  _extractAsNovel
                      ? Icons.text_fields_rounded
                      : Icons.photo_library_outlined,
                  color: colorScheme.primary,
                ),
              ),
              IconButton(
                tooltip: _adFilterEnabled ? '已開啟廣告橫幅過濾' : '開啟懸浮廣告橫幅過濾',
                onPressed: _toggleAdFilter,
                icon: Icon(
                  _adFilterEnabled
                      ? Icons.layers_clear_rounded
                      : Icons.layers_clear_outlined,
                  color: _adFilterEnabled ? colorScheme.primary : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
