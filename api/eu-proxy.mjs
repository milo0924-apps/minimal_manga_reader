// Vercel Edge Proxy pinned to Frankfurt, Europe (fra1), relaying through
// Cloudflare Worker (`mmr-proxy.tobytoman24.workers.dev`) at Cloudflare's
// Frankfurt (`FRA`) PoP with fast 3.5s retry & Manhuagui mirror failover.
//
// Why this works reliably from HKBN / Hong Kong / Asia Wi-Fi:
// - Direct HKBN/Asia ISP -> Manhuagui / i.hamreus.com: dropped (HTTP 000).
// - Direct Cloudflare Worker from HK -> runs at HKG PoP -> dropped (HTTP 504).
// - Direct Vercel fra1 (AWS AS16509) -> Manhuagui drops AWS IPs (HTTP 504).
// - Vercel fra1 (Frankfurt) -> Cloudflare Worker FRA PoP -> Manhuagui/Hamreus:
//   Healthy sockets respond in 0.33-0.90s; occasional stalled sockets abort at
//   3.5s and immediately retry (plus www <-> tw mirror fallback), returning
//   HTTP 200 well within client timeouts!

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

function isManhuaguiOrHamreusHost(hostname) {
  const h = (hostname || '').toLowerCase();
  return (
    h === 'manhuagui.com' ||
    h.endsWith('.manhuagui.com') ||
    h === 'mhgui.com' ||
    h.endsWith('.mhgui.com') ||
    h === 'hamreus.com' ||
    h.endsWith('.hamreus.com')
  );
}

function buildMirrorSearchParams(originalParams, targetUrl) {
  const host = targetUrl.hostname.toLowerCase();
  let altHost = null;
  if (host === 'www.manhuagui.com') altHost = 'tw.manhuagui.com';
  else if (host === 'tw.manhuagui.com') altHost = 'www.manhuagui.com';
  if (!altHost) return null;

  const altTarget = new URL(targetUrl.toString());
  altTarget.hostname = altHost;

  const cloned = new URLSearchParams(originalParams.toString());
  cloned.set('url', altTarget.toString());
  const ref = cloned.get('ref');
  if (ref && ref.includes(host)) {
    cloned.set('ref', ref.replace(host, altHost));
  }
  return cloned;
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

async function fetchWithTimeout(url, options, timeoutMs) {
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
      relay: 'cloudflare-fra-v2',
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

  const isAlreadyWorker =
    target.hostname.toLowerCase() === 'mmr-proxy.tobytoman24.workers.dev';
  const isManhuaguiFamily = isManhuaguiOrHamreusHost(target.hostname);

  let upstream = null;
  let via = 'fra1-cf';
  let lastError = null;

  if (!isAlreadyWorker) {
    // Build fast-retry candidate list:
    // Healthy FRA -> Manhuagui/Hamreus responses arrive in 0.33-0.90s.
    // Abort stalled sockets quickly (3.5s) and retry on a fresh socket/mirror!
    const altParams = buildMirrorSearchParams(reqUrl.searchParams, target);
    const attempts = [
      { params: reqUrl.searchParams, timeoutMs: 3800, tag: 'fra1-cf-1' },
      ...(altParams
        ? [{ params: altParams, timeoutMs: 3800, tag: 'fra1-cf-mirror' }]
        : [{ params: reqUrl.searchParams, timeoutMs: 4000, tag: 'fra1-cf-2' }]),
      { params: reqUrl.searchParams, timeoutMs: 4500, tag: 'fra1-cf-3' },
    ];

    for (const attempt of attempts) {
      try {
        const workerUrl = new URL(CLOUDFLARE_WORKER_ORIGIN);
        workerUrl.search = `?${attempt.params.toString()}`;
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
          attempt.timeoutMs
        );
        if (relayResp.status < 500) {
          upstream = relayResp;
          via = attempt.tag;
          break;
        }
        lastError = new Error(`Cloudflare FRA relay returned HTTP ${relayResp.status}`);
      } catch (err) {
        lastError = err;
      }
    }
  }

  // Secondary direct fallback from fra1 ONLY for non-Manhuagui hosts
  // (Manhuagui/Hamreus drop AWS AS16509 IPs, so retrying direct wastes 9s).
  if (!upstream && !isManhuaguiFamily) {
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
        8000
      );
    } catch (err) {
      lastError = err;
    }
  }

  if (!upstream) {
    const isTimeout = lastError && lastError.name === 'AbortError';
    return jsonResponse(
      {
        error: isTimeout ? 'Upstream request timed out' : 'Upstream request failed',
        detail: String(lastError && lastError.message ? lastError.message : lastError),
      },
      isTimeout ? 504 : 502
    );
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
