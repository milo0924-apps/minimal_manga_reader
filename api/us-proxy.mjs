// Vercel Edge Proxy pinned to US East (iad1 — Ashburn, Virginia), relaying
// through Cloudflare Worker (`mmr-proxy.tobytoman24.workers.dev`) at
// Cloudflare's US East (`IAD`) PoP — only ~15ms from `i.hamreus.com` /
// `us.hamreus.com` (OVH Canada `149.56.31.227`), and using a completely
// separate Cloudflare egress pool from Frankfurt (`FRA`).

export const config = {
  runtime: 'edge',
  regions: ['iad1'],
};

const CLOUDFLARE_WORKER_ORIGIN = 'https://mmr-proxy.tobytoman24.workers.dev';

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

function corsHeaders(via = 'iad1-cf') {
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
      service: 'mmr-us-edge-proxy',
      region: 'iad1',
      relay: 'cloudflare-iad',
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

  const workerUrl = new URL(CLOUDFLARE_WORKER_ORIGIN);
  workerUrl.search = reqUrl.search;

  const relayHeaders = new Headers({
    Accept:
      reqUrl.searchParams.get('accept') ||
      'image/webp,image/jpeg,image/png,text/html,image/*,*/*;q=0.8',
  });

  const fetchOpts = {
    method: request.method,
    headers: relayHeaders,
    redirect: 'follow',
  };

  if (request.method === 'POST') {
    const ct = request.headers.get('content-type');
    if (ct) relayHeaders.set('Content-Type', ct);
    const rawBody = await request.arrayBuffer();
    if (rawBody.byteLength > 0) {
      fetchOpts.body = rawBody;
    }
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 9000);
  fetchOpts.signal = controller.signal;

  try {
    const upstream = await fetch(workerUrl.toString(), fetchOpts);
    clearTimeout(timer);

    const contentType =
      upstream.headers.get('content-type') || 'application/octet-stream';
    const contentLength = upstream.headers.get('content-length');
    const respHeaders = new Headers(corsHeaders('iad1-cf'));
    respHeaders.set('Content-Type', contentType);
    if (contentLength) {
      respHeaders.set('Content-Length', contentLength);
    }
    if (upstream.ok && contentType.toLowerCase().startsWith('image/')) {
      respHeaders.set(
        'Cache-Control',
        'public, max-age=86400, s-maxage=86400, stale-while-revalidate=604800'
      );
    } else {
      respHeaders.set('Cache-Control', 'no-store');
    }

    return new Response(upstream.body, {
      status: upstream.status,
      headers: respHeaders,
    });
  } catch (err) {
    clearTimeout(timer);
    const isTimeout = err && err.name === 'AbortError';
    return jsonResponse(
      {
        error: isTimeout ? 'Upstream request timed out' : 'Upstream request failed',
        detail: String(err && err.message ? err.message : err),
      },
      isTimeout ? 504 : 502
    );
  }
}
