// Vercel Edge Proxy pinned to Frankfurt, Europe (fra1), relaying through
// Cloudflare Worker (`mmr-proxy.tobytoman24.workers.dev`) at Cloudflare's
// Frankfurt (`FRA`) PoP.
//
// Why this two-hop Frankfurt relay works when everything else times out:
// - Direct HKBN/Asia ISP -> Manhuagui / i.hamreus.com: dropped (HTTP 000).
// - Direct Cloudflare Worker from HK -> runs at HKG PoP -> dropped (HTTP 504).
// - Direct Vercel fra1 (AWS AS16509) -> Manhuagui drops AWS IPs (HTTP 504).
// - Vercel fra1 (Frankfurt) -> Cloudflare Worker FRA PoP (AS13335 Europe) ->
//   Manhuagui (`107.189.8.124`) & `i.hamreus.com` (`149.56.31.227`):
//   HTTP 200 OK in ~0.35-0.65s!

export const config = {
  runtime: 'edge',
  regions: ['fra1'],
};

const CLOUDFLARE_WORKER_ORIGIN = 'https://mmr-proxy.tobytoman24.workers.dev';
const DEFAULT_UA =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ' +
  '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';

function isBlockedHost(hostname) {
  const h = (hostname || '').toLowerCase().trim();
  if (!h) return true;
  if (
    h === 'localhost' ||
    h === '0.0.0.0' ||
    h === '::1' ||
    h === '[::1]' ||
    h.endsWith('.local') ||
    h.endsWith('.internal') ||
    h.endsWith('.localhost')
  ) {
    return true;
  }
  if (/^127\./.test(h)) return true;
  if (/^10\./.test(h)) return true;
  if (/^192\.168\./.test(h)) return true;
  if (/^169\.254\./.test(h)) return true;
  if (/^172\.(1[6-9]|2\d|3[0-1])\./.test(h)) return true;
  if (/^0\./.test(h)) return true;
  return false;
}

function corsHeaders(via = 'fra1-cf') {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers':
      'Content-Type, Accept, Accept-Language, X-Requested-With, Authorization',
    'X-Proxy-Region': via,
  };
}

function jsonResponse(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: {
      ...corsHeaders(),
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  });
}

async function fetchWithTimeout(url, options, timeoutMs = 11000) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, { ...options, signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

export default async function handler(request) {
  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: corsHeaders() });
  }

  const reqUrl = new URL(request.url);
  if (request.method !== 'GET' && request.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed' }, 405);
  }

  const rawUrl = reqUrl.searchParams.get('url');
  if (!rawUrl) {
    return jsonResponse({
      ok: true,
      service: 'mmr-eu-edge-proxy',
      region: 'fra1',
      relay: 'cloudflare-fra',
    });
  }

  let target;
  try {
    target = new URL(rawUrl);
  } catch (_) {
    return jsonResponse({ error: 'Invalid target URL' }, 400);
  }

  if (target.protocol !== 'http:' && target.protocol !== 'https:') {
    return jsonResponse({ error: 'Only http/https protocols are allowed' }, 400);
  }

  if (isBlockedHost(target.hostname)) {
    return jsonResponse({ error: 'Target host is not permitted' }, 403);
  }

  let postBody = null;
  let postContentType = null;
  if (request.method === 'POST') {
    postContentType = request.headers.get('content-type');
    const rawBody = await request.arrayBuffer();
    if (rawBody.byteLength > 0) {
      postBody = rawBody;
    }
  }

  // Primary path: relay through Cloudflare Worker from Frankfurt (fra1 -> FRA PoP).
  // Avoid double-wrapping if the caller already targeted the Worker origin.
  const isAlreadyWorker =
    target.hostname.toLowerCase() === 'mmr-proxy.tobytoman24.workers.dev';

  let upstream = null;
  let via = 'fra1-cf';
  let lastError = null;

  if (!isAlreadyWorker) {
    try {
      const workerUrl = new URL(CLOUDFLARE_WORKER_ORIGIN);
      workerUrl.search = reqUrl.search;
      const relayHeaders = new Headers({
        Accept:
          reqUrl.searchParams.get('accept') ||
          'text/html,application/xhtml+xml,application/xml;q=0.9,image/jpeg,image/png,image/webp,image/*,*/*;q=0.8',
      });
      if (postContentType) relayHeaders.set('Content-Type', postContentType);
      const relayResp = await fetchWithTimeout(
        workerUrl.toString(),
        {
          method: request.method,
          headers: relayHeaders,
          body: postBody,
          redirect: 'follow',
        },
        11000
      );
      if (relayResp.status < 500) {
        upstream = relayResp;
      } else {
        lastError = new Error(`Cloudflare FRA relay returned HTTP ${relayResp.status}`);
      }
    } catch (err) {
      lastError = err;
    }
  }

  // Secondary direct fallback from fra1 if the Worker relay failed or returned 5xx.
  if (!upstream) {
    via = 'fra1-direct';
    const pick = (name) => reqUrl.searchParams.get(name);
    const upstreamHeaders = new Headers({
      'User-Agent': pick('ua') || DEFAULT_UA,
      'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.8',
      Accept:
        pick('accept') ||
        'text/html,application/xhtml+xml,application/xml;q=0.9,image/jpeg,image/png,image/webp,image/*,*/*;q=0.8',
    });
    if (pick('ref')) upstreamHeaders.set('Referer', pick('ref'));
    if (pick('cookie')) upstreamHeaders.set('Cookie', pick('cookie'));
    if (pick('xrw')) upstreamHeaders.set('X-Requested-With', pick('xrw'));
    if (postContentType) upstreamHeaders.set('Content-Type', postContentType);
    for (const key of ['platform', 'version', 'webp', 'region', 'source']) {
      const val = pick(`h_${key}`);
      if (val) upstreamHeaders.set(key, val);
    }

    try {
      upstream = await fetchWithTimeout(
        target.toString(),
        {
          method: request.method,
          headers: upstreamHeaders,
          body: postBody,
          redirect: 'follow',
        },
        9000
      );
    } catch (err) {
      const e = err || lastError;
      const isTimeout = e && e.name === 'AbortError';
      return jsonResponse(
        {
          error: isTimeout ? 'Upstream request timed out' : 'Upstream request failed',
          detail: String(e && e.message ? e.message : e),
        },
        isTimeout ? 504 : 502
      );
    }
  }

  const contentType =
    upstream.headers.get('content-type') || 'application/octet-stream';
  const body = await upstream.arrayBuffer();

  const respHeaders = new Headers(corsHeaders(via));
  respHeaders.set('Content-Type', contentType);
  if (upstream.ok && contentType.toLowerCase().startsWith('image/')) {
    respHeaders.set(
      'Cache-Control',
      'public, max-age=86400, s-maxage=86400, stale-while-revalidate=604800'
    );
  } else {
    respHeaders.set('Cache-Control', 'no-store');
  }

  return new Response(body, {
    status: upstream.status,
    headers: respHeaders,
  });
}
