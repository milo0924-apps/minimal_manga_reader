// Vercel Edge Proxy pinned to Frankfurt, Europe (fra1).
//
// Why this exists:
// Manhuagui (`www.manhuagui.com` / `tw.manhuagui.com`) uses GeoDNS that routes
// Hong Kong / Asia clients (including HKBN home Wi-Fi, Cloudflare HKG, and
// Vercel hkg1) to Asia origin IPs that frequently drop/blackhole traffic,
// whereas European DNS resolves to the healthy `107.189.8.124` origin (~70ms).
//
// Running this Edge Function in `fra1` (free on Vercel Hobby) serves BOTH:
// - Flutter Web / iOS Safari PWA via same-origin `/api/eu-proxy?url=...`
// - Android APK & Windows EXE automatic fallback when direct connections fail.

export const config = {
  runtime: 'edge',
  regions: ['fra1'],
};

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

function corsHeaders() {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers':
      'Content-Type, Accept, Accept-Language, X-Requested-With, Authorization',
    'X-Proxy-Region': 'fra1',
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
    return jsonResponse({ ok: true, service: 'mmr-eu-edge-proxy', region: 'fra1' });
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

  const pick = (name) => reqUrl.searchParams.get(name);
  const upstreamHeaders = new Headers({
    'User-Agent': pick('ua') || DEFAULT_UA,
    'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.8',
    Accept:
      pick('accept') ||
      'text/html,application/xhtml+xml,application/xml;q=0.9,image/jpeg,image/png,image/webp,image/*,*/*;q=0.8',
  });

  const ref = pick('ref');
  if (ref) upstreamHeaders.set('Referer', ref);
  const cookie = pick('cookie');
  if (cookie) upstreamHeaders.set('Cookie', cookie);
  const xrw = pick('xrw');
  if (xrw) upstreamHeaders.set('X-Requested-With', xrw);

  for (const key of ['platform', 'version', 'webp', 'region', 'source']) {
    const val = pick(`h_${key}`);
    if (val) upstreamHeaders.set(key, val);
  }

  const fetchOpts = {
    method: request.method,
    headers: upstreamHeaders,
    redirect: 'follow',
  };

  if (request.method === 'POST') {
    const ct = request.headers.get('content-type');
    if (ct) upstreamHeaders.set('Content-Type', ct);
    const rawBody = await request.arrayBuffer();
    if (rawBody.byteLength > 0) {
      fetchOpts.body = rawBody;
    }
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 11000);
  fetchOpts.signal = controller.signal;

  try {
    const upstream = await fetch(target.toString(), fetchOpts);
    const contentType =
      upstream.headers.get('content-type') || 'application/octet-stream';
    const body = await upstream.arrayBuffer();

    const respHeaders = new Headers(corsHeaders());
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
  } catch (err) {
    const isTimeout = err && err.name === 'AbortError';
    return jsonResponse(
      {
        error: isTimeout ? 'Upstream request timed out' : 'Upstream request failed',
        detail: String(err && err.message ? err.message : err),
      },
      isTimeout ? 504 : 502
    );
  } finally {
    clearTimeout(timer);
  }
}
