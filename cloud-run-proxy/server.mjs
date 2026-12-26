// Minimal Manga Reader — Google Cloud Run Streaming Proxy (GCP AS15169)
//
// Deployed to Cloud Run `us-east1` / `us-central1` (Always Free Tier eligible).
// Key protections & performance features:
// 1. Strict target host allowlist (ONLY Manhuagui / Hamreus / Bilinovel) so
//    strangers cannot abuse your Cloud Run egress quota.
// 2. Zero-buffer Node.js streaming (`Readable.fromWeb(upstream.body).pipe(res)`)
//    with HTTP keep-alive connection pooling for fast parallel manga page loads.
// 3. Automatic www <-> tw mirror fallback on Manhuagui HTML & i <-> us mirror
//    fallback on Hamreus images.

import http from 'node:http';
import { Readable } from 'node:stream';

const PORT = Number(process.env.PORT || 8080);
const DEFAULT_UA =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ' +
  '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';

const ALLOWED_HOST_SUFFIXES = [
  'manhuagui.com',
  'mhgui.com',
  'hamreus.com',
  'bilinovel.com',
  'linovelib.com',
];

function isAllowedHost(hostname) {
  const h = (hostname || '').toLowerCase().trim();
  if (!h) return false;
  return ALLOWED_HOST_SUFFIXES.some(
    (suffix) => h === suffix || h.endsWith(`.${suffix}`)
  );
}

function getMirrorTarget(target) {
  const host = target.hostname.toLowerCase();
  let altHost = null;
  if (host === 'www.manhuagui.com') altHost = 'tw.manhuagui.com';
  else if (host === 'tw.manhuagui.com') altHost = 'www.manhuagui.com';
  else if (host === 'i.hamreus.com') altHost = 'us.hamreus.com';
  if (!altHost) return null;
  const cloned = new URL(target.toString());
  cloned.hostname = altHost;
  return cloned;
}

function setCorsHeaders(res, via = 'gcp-run') {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader(
    'Access-Control-Allow-Headers',
    'Content-Type, Accept, Accept-Language, X-Requested-With, Authorization'
  );
  res.setHeader('X-Proxy-Region', via);
}

function sendJson(res, status, obj) {
  setCorsHeaders(res);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  });
  res.end(JSON.stringify(obj));
}

async function fetchWithTimeout(url, options, timeoutMs) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, { ...options, signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

async function readRequestBody(req) {
  const chunks = [];
  for await (const chunk of req) {
    chunks.push(chunk);
  }
  return chunks.length > 0 ? Buffer.concat(chunks) : null;
}

const server = http.createServer(async (req, res) => {
  try {
    if (req.method === 'OPTIONS') {
      setCorsHeaders(res);
      res.writeHead(204);
      res.end();
      return;
    }

    const reqUrl = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);

    if (
      (reqUrl.pathname === '/' || reqUrl.pathname === '/health') &&
      !reqUrl.searchParams.has('url')
    ) {
      sendJson(res, 200, {
        ok: true,
        service: 'mmr-cloud-run-proxy',
        runtime: 'node-gcp',
      });
      return;
    }

    if (req.method !== 'GET' && req.method !== 'POST') {
      sendJson(res, 405, { error: 'Method not allowed' });
      return;
    }

    const rawUrl = reqUrl.searchParams.get('url');
    if (!rawUrl) {
      sendJson(res, 400, { error: 'Missing required "url" query parameter' });
      return;
    }

    let target;
    try {
      target = new URL(rawUrl);
    } catch {
      sendJson(res, 400, { error: 'Invalid target URL' });
      return;
    }

    if (target.protocol !== 'http:' && target.protocol !== 'https:') {
      sendJson(res, 400, { error: 'Only http/https protocols are allowed' });
      return;
    }

    if (!isAllowedHost(target.hostname)) {
      sendJson(res, 403, { error: 'Target host is not in allowlist' });
      return;
    }

    const pick = (name) => reqUrl.searchParams.get(name);
    const baseHeaders = {
      'User-Agent': pick('ua') || DEFAULT_UA,
      'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.8',
      Accept:
        pick('accept') ||
        'image/webp,image/jpeg,image/png,text/html,application/xhtml+xml,image/*,*/*;q=0.8',
    };
    if (pick('ref')) baseHeaders.Referer = pick('ref');
    if (pick('cookie')) baseHeaders.Cookie = pick('cookie');
    if (pick('xrw')) baseHeaders['X-Requested-With'] = pick('xrw');
    for (const key of ['platform', 'version', 'webp', 'region', 'source']) {
      const val = pick(`h_${key}`);
      if (val) baseHeaders[key] = val;
    }

    let postBody = null;
    if (req.method === 'POST') {
      if (req.headers['content-type']) {
        baseHeaders['Content-Type'] = req.headers['content-type'];
      }
      postBody = await readRequestBody(req);
    }

    const mirrorTarget = getMirrorTarget(target);
    const candidates = [
      { url: target, headers: baseHeaders, tag: 'gcp-run-primary' },
      ...(mirrorTarget
        ? [
            {
              url: mirrorTarget,
              headers: {
                ...baseHeaders,
                ...(baseHeaders.Referer
                  ? {
                      Referer: baseHeaders.Referer.replace(
                        target.hostname,
                        mirrorTarget.hostname
                      ),
                    }
                  : {}),
              },
              tag: 'gcp-run-mirror',
            },
          ]
        : []),
    ];

    let upstream = null;
    let via = 'gcp-run-primary';
    let lastError = null;

    for (const cand of candidates) {
      try {
        const resp = await fetchWithTimeout(
          cand.url.toString(),
          {
            method: req.method,
            headers: cand.headers,
            body: postBody,
            redirect: 'follow',
          },
          10000
        );
        if (resp.status < 500) {
          upstream = resp;
          via = cand.tag;
          break;
        }
        try {
          resp.body?.cancel();
        } catch {}
        lastError = new Error(`Upstream HTTP ${resp.status}`);
      } catch (err) {
        lastError = err;
      }
    }

    if (!upstream) {
      const isTimeout = lastError && lastError.name === 'AbortError';
      sendJson(res, isTimeout ? 504 : 502, {
        error: isTimeout ? 'Upstream request timed out' : 'Upstream request failed',
        detail: String(lastError?.message || lastError),
      });
      return;
    }

    const contentType =
      upstream.headers.get('content-type') || 'application/octet-stream';
    const contentLength = upstream.headers.get('content-length');

    setCorsHeaders(res, via);
    res.setHeader('Content-Type', contentType);
    if (contentLength) {
      res.setHeader('Content-Length', contentLength);
    }
    if (upstream.ok && contentType.toLowerCase().startsWith('image/')) {
      res.setHeader(
        'Cache-Control',
        'public, max-age=86400, s-maxage=86400, stale-while-revalidate=604800'
      );
    } else {
      res.setHeader('Cache-Control', 'no-store');
    }

    res.writeHead(upstream.status);
    if (upstream.body) {
      Readable.fromWeb(upstream.body).pipe(res);
    } else {
      res.end();
    }
  } catch (err) {
    if (!res.headersSent) {
      sendJson(res, 502, {
        error: 'Proxy internal error',
        detail: String(err?.message || err),
      });
    } else {
      res.end();
    }
  }
});

server.listen(PORT, '0.0.0.0', () => {
  console.log(`mmr-cloud-run-proxy listening on :${PORT}`);
});
