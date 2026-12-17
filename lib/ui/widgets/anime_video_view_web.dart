import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';

import '../../core/video/anime_player_html_builder.dart';
import '../../models/anime_video_source.dart';

@JS('document.createElement')
external JSObject _createElement(JSString tagName);

@JS('window.addEventListener')
external void _addWindowListener(JSString type, JSFunction listener);

@JS('window.removeEventListener')
external void _removeWindowListener(JSString type, JSFunction listener);

extension type _HtmlIframe(JSObject _) implements JSObject {
  external set src(JSString value);
  external set srcdoc(JSString value);
  external set allow(JSString value);
  external set allowFullscreen(JSBoolean value);
  external set referrerPolicy(JSString value);
  external _CssStyle get style;
  external _ContentWindow? get contentWindow;
}

extension type _CssStyle(JSObject _) implements JSObject {
  external set width(JSString value);
  external set height(JSString value);
  external set border(JSString value);
  external set backgroundColor(JSString value);
  external set display(JSString value);
}

extension type _ContentWindow(JSObject _) implements JSObject {
  external void postMessage(JSString message, JSString targetOrigin);
}

extension type _MessageEvent(JSObject _) implements JSObject {
  external JSAny? get data;
}

/// Flutter Web inline anime video player backed by an isolated HTML `<iframe>`
/// (`srcdoc` with HLS.js / native Safari HLS for `.m3u8`/`.mp4`, or direct YouTube embed).
///
/// Plays videos directly inside [AnimePlayerScreen] without opening an external tab.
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
  static int _viewCounter = 0;

  late String _viewType;
  _HtmlIframe? _iframe;
  JSFunction? _messageListener;

  @override
  void initState() {
    super.initState();
    _registerIframe();
    _attachMessageListener();
  }

  @override
  void didUpdateWidget(covariant AnimeVideoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source.streamUrl != widget.source.streamUrl ||
        oldWidget.source.type != widget.source.type) {
      setState(_registerIframe);
    } else if (oldWidget.playbackRate != widget.playbackRate &&
        widget.source.supportsPlaybackSpeed) {
      _sendPlaybackRate(widget.playbackRate);
    }
  }

  @override
  void dispose() {
    if (_messageListener != null) {
      _removeWindowListener('message'.toJS, _messageListener!);
      _messageListener = null;
    }
    super.dispose();
  }

  void _attachMessageListener() {
    _messageListener = ((JSObject rawEvent) {
      try {
        final ev = _MessageEvent(rawEvent);
        final rawData = ev.data;
        if (rawData == null || !rawData.isA<JSString>()) return;
        final decoded =
            jsonDecode((rawData as JSString).toDart) as Map<String, dynamic>;
        final eventName = decoded['event']?.toString();
        if (eventName == 'ended') {
          widget.onEnded?.call();
        } else if (eventName == 'error') {
          widget.onPlaybackError?.call(decoded['detail']?.toString() ?? '');
        } else if (eventName == 'back' && mounted) {
          Navigator.of(context).maybePop();
        }
      } catch (_) {}
    }).toJS;
    _addWindowListener('message'.toJS, _messageListener!);
  }

  void _registerIframe() {
    _viewCounter++;
    _viewType = 'mmr-anime-player-$_viewCounter';
    final src = widget.source;
    final initialRate = widget.playbackRate;

    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int _) {
      final iframe = _HtmlIframe(_createElement('iframe'.toJS));
      iframe.style
        ..width = '100%'.toJS
        ..height = '100%'.toJS
        ..border = 'none'.toJS
        ..backgroundColor = '#000'.toJS
        ..display = 'block'.toJS;
      iframe.allow =
          'accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share; fullscreen'
              .toJS;
      iframe.allowFullscreen = true.toJS;

      switch (src.type) {
        case AnimeVideoType.hls:
        case AnimeVideoType.mp4:
          iframe.referrerPolicy = 'no-referrer'.toJS;
          iframe.srcdoc = AnimePlayerHtmlBuilder.buildHtml(
            src,
            initialPlaybackRate: initialRate,
          ).toJS;
          break;
        case AnimeVideoType.youtubeEmbed:
          iframe.referrerPolicy = 'strict-origin-when-cross-origin'.toJS;
          iframe.src = src.streamUrl.toJS;
          break;
        case AnimeVideoType.embedIframe:
          iframe.referrerPolicy = 'no-referrer'.toJS;
          iframe.src = src.streamUrl.toJS;
          break;
      }

      _iframe = iframe;
      return iframe;
    });
  }

  void _sendPlaybackRate(double rate) {
    try {
      final payload = jsonEncode({'action': 'setRate', 'rate': rate});
      _iframe?.contentWindow?.postMessage(payload.toJS, '*'.toJS);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: HtmlElementView(
        key: ValueKey(_viewType),
        viewType: _viewType,
      ),
    );
  }
}
