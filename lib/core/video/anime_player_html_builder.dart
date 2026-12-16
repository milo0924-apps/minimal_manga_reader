import 'dart:convert';

import '../../models/anime_video_source.dart';

/// Generates a minimal, zero-clutter dark cinema HTML5 video player document
/// for direct HLS (`.m3u8`) and MP4 anime streams.
///
/// Works seamlessly across:
/// - Android WebView (HLS.js MSE + native Android HLS fallback, autoplay enabled)
/// - Desktop Chrome / Edge / Firefox (HLS.js MSE)
/// - iOS / iPadOS Safari PWA (native AVPlayer HLS)
class AnimePlayerHtmlBuilder {
  AnimePlayerHtmlBuilder._();

  static String buildHtml(
    AnimeVideoSource source, {
    double initialPlaybackRate = 1.0,
  }) {
    final encodedUrl = jsonEncode(source.streamUrl);
    final encodedType = jsonEncode(
      source.type == AnimeVideoType.mp4 ? 'mp4' : 'hls',
    );
    final rateStr = initialPlaybackRate.clamp(0.5, 3.0).toStringAsFixed(2);
    final referrerMeta = source.noReferrer
        ? '<meta name="referrer" content="never">'
        : '';

    return '''<!DOCTYPE html>
<html lang="zh-Hant">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
  $referrerMeta
  <style>
    html, body {
      margin: 0;
      padding: 0;
      width: 100%;
      height: 100%;
      background: #000;
      overflow: hidden;
      font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
    }
    #wrap {
      position: relative;
      width: 100%;
      height: 100%;
      display: flex;
      align-items: center;
      justify-content: center;
      background: #000;
    }
    video {
      width: 100%;
      height: 100%;
      max-width: 100%;
      max-height: 100%;
      background: #000;
      outline: none;
    }
    #status {
      position: absolute;
      top: 14px;
      left: 50%;
      transform: translateX(-50%);
      color: #f2f2f2;
      font-size: 13px;
      background: rgba(0, 0, 0, 0.72);
      padding: 6px 14px;
      border-radius: 999px;
      pointer-events: none;
      transition: opacity 0.25s ease;
      white-space: nowrap;
      max-width: 90%;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    #status.hidden {
      opacity: 0;
    }
  </style>
</head>
<body>
  <div id="wrap">
    <video id="player" controls autoplay playsinline webkit-playsinline preload="auto"></video>
    <div id="status">載入影片串流中…</div>
  </div>
  <script>
    (function() {
      var streamUrl = $encodedUrl;
      var streamType = $encodedType;
      var targetRate = $rateStr;
      var video = document.getElementById('player');
      var statusEl = document.getElementById('status');

      function setStatus(msg, hide) {
        if (!statusEl) return;
        statusEl.textContent = msg || '';
        if (hide) {
          statusEl.classList.add('hidden');
        } else {
          statusEl.classList.remove('hidden');
        }
      }

      function notifyHost(eventName, detail) {
        var payload = JSON.stringify({ event: eventName, detail: detail || '' });
        try {
          if (window.AnimePlayerChannel && window.AnimePlayerChannel.postMessage) {
            window.AnimePlayerChannel.postMessage(payload);
          }
        } catch (e) {}
        try {
          if (window.parent && window.parent !== window) {
            window.parent.postMessage(payload, '*');
          }
        } catch (e) {}
      }

      function applyRate(rate) {
        var n = Number(rate);
        if (!isFinite(n) || n < 0.5 || n > 3.0) return;
        targetRate = n;
        try { video.playbackRate = n; } catch (e) {}
      }

      window.__setPlaybackRate = applyRate;
      window.addEventListener('message', function(ev) {
        try {
          var data = typeof ev.data === 'string' ? JSON.parse(ev.data) : ev.data;
          if (data && data.action === 'setRate') {
            applyRate(data.rate);
          }
        } catch (e) {}
      });

      video.addEventListener('playing', function() {
        applyRate(targetRate);
        setStatus('', true);
        notifyHost('playing');
      });
      video.addEventListener('canplay', function() {
        applyRate(targetRate);
        setStatus('', true);
      });
      video.addEventListener('waiting', function() {
        setStatus('緩衝中…', false);
      });
      video.addEventListener('ended', function() {
        notifyHost('ended');
      });
      document.addEventListener('fullscreenchange', function() {
        var inFs = !!(document.fullscreenElement || document.webkitFullscreenElement);
        if (inFs && screen.orientation && typeof screen.orientation.lock === 'function') {
          screen.orientation.lock('landscape').catch(function() {});
        } else if (!inFs && screen.orientation && typeof screen.orientation.unlock === 'function') {
          try { screen.orientation.unlock(); } catch (e) {}
        }
      });
      video.addEventListener('error', function() {
        setStatus('影片載入失敗，請點擊重載或切換集數', false);
        notifyHost('error', 'video_error');
      });

      function tryPlay() {
        applyRate(targetRate);
        var p = video.play();
        if (p && typeof p.catch === 'function') {
          p.catch(function() {
            setStatus('請點擊播放鍵開始觀看', false);
          });
        }
      }

      function startNative() {
        video.src = streamUrl;
        video.load();
        tryPlay();
      }

      if (streamType === 'mp4') {
        startNative();
        return;
      }

      var canNativeHls =
        video.canPlayType('application/vnd.apple.mpegurl') ||
        video.canPlayType('application/x-mpegURL');

      var script = document.createElement('script');
      script.src = 'https://cdn.jsdelivr.net/npm/hls.js@1.5.17/dist/hls.min.js';
      script.onload = function() {
        if (window.Hls && window.Hls.isSupported()) {
          var hls = new window.Hls({
            enableWorker: true,
            lowLatencyMode: false,
            maxBufferLength: 30
          });
          hls.loadSource(streamUrl);
          hls.attachMedia(video);
          hls.on(window.Hls.Events.MANIFEST_PARSED, function() {
            tryPlay();
          });
          hls.on(window.Hls.Events.ERROR, function(event, data) {
            if (data && data.fatal) {
              if (canNativeHls) {
                try { hls.destroy(); } catch (e) {}
                startNative();
              } else {
                setStatus('串流連線中斷，請點擊重載', false);
                notifyHost('error', data.details || 'hls_fatal');
              }
            }
          });
        } else if (canNativeHls) {
          startNative();
        } else {
          setStatus('此瀏覽器不支援 HLS 串流播放', false);
          notifyHost('error', 'hls_unsupported');
        }
      };
      script.onerror = function() {
        if (canNativeHls) {
          startNative();
        } else {
          setStatus('播放器模組載入失敗，請檢查網路連線', false);
          notifyHost('error', 'hls_script_error');
        }
      };
      document.head.appendChild(script);
    })();
  </script>
</body>
</html>''';
  }
}
