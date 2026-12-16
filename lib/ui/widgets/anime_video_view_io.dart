import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/constants/app_constants.dart';
import '../../core/video/anime_player_html_builder.dart';
import '../../models/anime_video_source.dart';

/// Native mobile (Android / iOS) inline video viewport powered by [WebViewWidget].
///
/// Plays direct `.m3u8` / `.mp4` streams via a clean zero-clutter HTML5/HLS player
/// and YouTube episodes via YouTube's embed endpoint (locking navigation so taps
/// never escape to the host website).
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
      return Container(
        key: const ValueKey('anime_video_view_placeholder'),
        color: Colors.black,
        alignment: Alignment.center,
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
