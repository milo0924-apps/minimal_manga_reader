import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/constants/app_constants.dart';
import '../../core/platform/external_url_launcher.dart';
import '../../core/platform/screen_orientation_helper.dart';
import '../../core/video/anime_player_html_builder.dart';
import '../../models/anime_video_source.dart';

/// Native mobile (Android / iOS) inline video viewport powered by [WebViewWidget].
///
/// Plays direct `.m3u8` / `.mp4` streams via a clean zero-clutter HTML5/HLS player
/// and YouTube episodes via YouTube's embed endpoint (locking navigation so taps
/// never escape to the host website). Tapping the built-in HTML5/YouTube fullscreen
/// button automatically enters Landscape fullscreen with an on-screen 橫／直屏 toggle.
class AnimeVideoView extends StatefulWidget {
  const AnimeVideoView({
    super.key,
    required this.source,
    this.playbackRate = 1.0,
    this.onEnded,
    this.onPlaybackError,
  });

  final AnimeVideoSource source;
  final double playbackRate;
  final VoidCallback? onEnded;
  final ValueChanged<String>? onPlaybackError;

  @override
  State<AnimeVideoView> createState() => _AnimeVideoViewState();
}

class _AnimeVideoViewState extends State<AnimeVideoView> {
  WebViewController? _controller;
  bool _isLoading = true;
  bool _customFullscreenOpen = false;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  @override
  void didUpdateWidget(covariant AnimeVideoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source.streamUrl != widget.source.streamUrl ||
        oldWidget.source.type != widget.source.type) {
      _loadSource();
    } else if (oldWidget.playbackRate != widget.playbackRate &&
        widget.source.supportsPlaybackSpeed) {
      _applyPlaybackRate(widget.playbackRate);
    }
  }

  void _initController() {
    if (WebViewPlatform.instance == null) {
      // Widget test / headless environment without a native WebView platform.
      _isLoading = false;
      return;
    }

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setUserAgent(AppConstants.mobileUserAgent)
      ..addJavaScriptChannel(
        'AnimePlayerChannel',
        onMessageReceived: (message) {
          try {
            final data = jsonDecode(message.message) as Map<String, dynamic>;
            final event = data['event']?.toString();
            if (event == 'playing' && mounted && _isLoading) {
              setState(() => _isLoading = false);
            } else if (event == 'ended') {
              widget.onEnded?.call();
            } else if (event == 'error') {
              widget.onPlaybackError?.call(data['detail']?.toString() ?? '');
            }
          } catch (_) {}
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!mounted) return;
            setState(() => _isLoading = false);
            if (widget.source.supportsPlaybackSpeed) {
              _applyPlaybackRate(widget.playbackRate);
            }
          },
          onNavigationRequest: (request) {
            // Keep YouTube embed locked inside the video player so tapping the
            // watermark/title never jumps to YouTube's full web page.
            if (widget.source.type == AnimeVideoType.youtubeEmbed) {
              final url = request.url.toLowerCase();
              final isAllowed = url.contains('/embed/') ||
                  url.startsWith('about:') ||
                  url.contains('googlevideo.com') ||
                  url.contains('youtube.com/iframe_api') ||
                  url.contains('youtube-nocookie.com');
              return isAllowed
                  ? NavigationDecision.navigate
                  : NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      );

    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      platform.setMediaPlaybackRequiresUserGesture(false);
      // Hook native HTML5/YouTube fullscreen button so it defaults to Landscape
      // on phones and offers a quick on-screen 橫／直屏 switch button.
      platform.setCustomWidgetCallbacks(
        onShowCustomWidget: (Widget customView, void Function() onHidden) {
          if (!mounted) {
            onHidden();
            return;
          }
          _customFullscreenOpen = true;
          Navigator.of(context)
              .push<void>(
            MaterialPageRoute<void>(
              builder: (_) => _NativeFullscreenVideoRoute(
                customView: customView,
                onExit: onHidden,
              ),
            ),
          )
              .whenComplete(() {
            _customFullscreenOpen = false;
          });
        },
        onHideCustomWidget: () {
          if (_customFullscreenOpen && mounted && Navigator.of(context).canPop()) {
            _customFullscreenOpen = false;
            Navigator.of(context).pop();
          }
        },
      );
    }

    _controller = controller;
    _loadSource();
  }

  void _loadSource() {
    final controller = _controller;
    if (controller == null) return;
    if (mounted) {
      setState(() => _isLoading = true);
    }

    final src = widget.source;
    switch (src.type) {
      case AnimeVideoType.hls:
      case AnimeVideoType.mp4:
        final html = AnimePlayerHtmlBuilder.buildHtml(
          src,
          initialPlaybackRate: widget.playbackRate,
        );
        controller.loadHtmlString(html, baseUrl: 'https://localhost/');
        break;
      case AnimeVideoType.youtubeEmbed:
      case AnimeVideoType.embedIframe:
        controller.loadRequest(
          Uri.parse(src.streamUrl),
          headers: src.headers,
        );
        break;
    }
  }

  void _applyPlaybackRate(double rate) {
    final controller = _controller;
    if (controller == null) return;
    controller.runJavaScript(
      'window.__setPlaybackRate && window.__setPlaybackRate(${rate.toStringAsFixed(2)});',
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      final isDesktopOs =
          Platform.isWindows || Platform.isMacOS || Platform.isLinux;
      return Container(
        key: const ValueKey('anime_video_view_placeholder'),
        color: Colors.black,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.play_circle_outline_rounded,
              color: Colors.white70,
              size: 48,
            ),
            const SizedBox(height: 8),
            Text(
              widget.source.type == AnimeVideoType.youtubeEmbed
                  ? 'YouTube 內嵌播放器就緒'
                  : '影片串流播放器就緒',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            if (isDesktopOs && widget.source.streamUrl.isNotEmpty) ...[
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: () =>
                    ExternalUrlLauncher.openUrl(widget.source.streamUrl),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('使用系統瀏覽器播放此集'),
              ),
            ],
          ],
        ),
      );
    }

    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          WebViewWidget(controller: controller),
          if (_isLoading)
            const IgnorePointer(
              child: Center(
                child: CircularProgressIndicator(color: Colors.white70),
              ),
            ),
        ],
      ),
    );
  }
}

/// Fullscreen route presented when the user taps the built-in fullscreen button
/// inside Android WebView's HTML5/YouTube player. Defaults to Landscape (橫屏)
/// and provides a 1-tap 橫／直屏 toggle right on screen.
class _NativeFullscreenVideoRoute extends StatefulWidget {
  const _NativeFullscreenVideoRoute({
    required this.customView,
    required this.onExit,
  });

  final Widget customView;
  final VoidCallback onExit;

  @override
  State<_NativeFullscreenVideoRoute> createState() =>
      _NativeFullscreenVideoRouteState();
}

class _NativeFullscreenVideoRouteState
    extends State<_NativeFullscreenVideoRoute> {
  bool _isLandscape = true;

  @override
  void initState() {
    super.initState();
    _applyOrientation(landscape: true);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    ScreenOrientationHelper.reset();
    widget.onExit();
    super.dispose();
  }

  Future<void> _applyOrientation({required bool landscape}) async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (landscape) {
      await ScreenOrientationHelper.setLandscape();
    } else {
      await ScreenOrientationHelper.setPortrait();
    }
  }

  Future<void> _toggleOrientation() async {
    final next = !_isLandscape;
    setState(() => _isLandscape = next);
    await _applyOrientation(landscape: next);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          widget.customView,
          Positioned(
            top: 10,
            left: 12,
            child: SafeArea(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Material(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => Navigator.of(context).maybePop(),
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.fullscreen_exit_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                            SizedBox(width: 4),
                            Text(
                              '退出全螢幕',
                              style:
                                  TextStyle(color: Colors.white, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: _toggleOrientation,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.screen_rotation_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _isLandscape ? '切換直屏' : '切換橫屏',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

