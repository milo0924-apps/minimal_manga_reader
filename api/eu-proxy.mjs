// Vercel Edge Proxy pinned to Frankfurt, Europe (fra1), with hedged
// multi-region racing across Cloudflare Frankfurt (`FRA`) AND Cloudflare US
// East (`IAD` via `/api/us-proxy.mjs`) plus zero-buffer streaming.
//
// Why hedged racing makes Manhuagui / i.hamreus.com dramatically faster:
// - Single Cloudflare FRA connections occasionally stall (~30% drop rate on
//   i.hamreus.com), previously causing 10-20s waits.
// - Hedged racing starts the primary request immediately (for images, US East
//   `iad1` right next to OVH Canada `i.hamreus.com`; for HTML, Frankfurt `FRA`
//   right next to Luxembourg `107.189.8.124`), and if headers don't arrive
//   within 1.8s, launches a 2nd region + mirror IN PARALLEL without cancelling
//   the 1st, returning whichever wins first!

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

function isLikelyImageTarget(targetUrl) {
  const h = targetUrl.hostname.toLowerCase();
  if (h === 'hamreus.com' || h.endsWith('.hamreus.com')) return true;
  if (h === 'cf.mhgui.com') return true;
  return /\.(jpe?g|png|webp|gif|bmp)(\.webp)?$/i.test(targetUrl.pathname);
}

function rewriteHostParams(originalParams, targetUrl, newHost) {
  const oldHost = targetUrl.hostname.toLowerCase();
  if (!newHost || newHost === oldHost) return originalParams;
  const altTarget = new URL(targetUrl.toString());
  altTarget.hostname = newHost;

  const cloned = new URLSearchParams(originalParams.toString());
  cloned.set('url', altTarget.toString());
  const ref = cloned.get('ref');
  if (ref && ref.includes(oldHost)) {
    cloned.set('ref', ref.replace(oldHost, newHost));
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

/**
 * Hedged request racer: launches candidate fetches on staggered delays
 * (e.g. 0ms, 1800ms, 3400ms) and resolves with the FIRST candidate that
 * returns an HTTP < 500 response, immediately aborting all slower losers.
 */
async function raceHedged(candidates, overallTimeoutMs = 11000) {
  return new Promise((resolve, reject) => {
    let settled = false;
    let remaining = candidates.length;
    let lastErr = new Error('All proxy candidates failed');
    const controllers = candidates.map(() => new AbortController());
    const timers = [];

    const cleanupExcept = (winnerIdx) => {
      for (const t of timers) clearTimeout(t);
      for (let i = 0; i < controllers.length; i++) {
        if (i !== winnerIdx) {
          try {
            controllers[i].abort();
          } catch (_) {}
        }
      }
    };

    timers.push(
      setTimeout(() => {
        if (settled) return;
        settled = true;
        cleanupExcept(-1);
        const err = new Error('The operation was aborted');
        err.name = 'AbortError';
        reject(err);
      }, overallTimeoutMs)
    );

    const launch = (idx) => {
      if (settled) return;
      const cand = candidates[idx];
      fetch(cand.url, { ...cand.init, signal: controllers[idx].signal })
        .then((resp) => {
          if (settled) {
            try {
              resp.body?.cancel();
            } catch (_) {}
            return;
          }
          if (resp.status < 500) {
            settled = true;
            cleanupExcept(idx);
            resolve({ response: resp, tag: cand.tag });
            return;
          }
          try {
            resp.body?.cancel();
          } catch (_) {}
          lastErr = new Error(`${cand.tag} returned HTTP ${resp.status}`);
          remaining--;
          if (remaining === 0 && !settled) {
            settled = true;
            cleanupExcept(-1);
            reject(lastErr);
          }
        })
        .catch((err) => {
          if (settled) return;
          lastErr = err;
          remaining--;
          if (remaining === 0 && !settled) {
            settled = true;
            cleanupExcept(-1);
            reject(lastErr);
          }
        });
    };

    for (let i = 0; i < candidates.length; i++) {
      const delay = candidates[i].delayMs || 0;
      if (delay <= 0) {
        launch(i);
      } else {
        timers.push(setTimeout(() => launch(i), delay));
      }
    }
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
      service: 'mmr-eu-edge-proxy',
      region: 'fra1',
      relay: 'hedged-fra-iad-v4',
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
  const isImage = isLikelyImageTarget(target);
  const hostLower = target.hostname.toLowerCase();

  const makeInit = () => {
    const h = new Headers({
      Accept:
        reqUrl.searchParams.get('accept') ||
        (isImage
          ? 'image/webp,image/jpeg,image/png,image/*,*/*;q=0.8'
          : 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'),
    });
    if (postContentType) h.set('Content-Type', postContentType);
    return {
      method: request.method,
      headers: h,
      body: postBody,
      redirect: 'follow',
    };
  };

  const cfFraUrl = (params) => {
    const u = new URL(CLOUDFLARE_WORKER_ORIGIN);
    u.search = `?${params.toString()}`;
    return u.toString();
  };

  const usIadUrl = (params) => {
    const u = new URL('/api/us-proxy.mjs', reqUrl.origin);
    u.search = `?${params.toString()}`;
    return u.toString();
  };

  let upstream = null;
  let via = 'fra1-cf';
  let lastError = null;

  if (!isAlreadyWorker) {
    const candidates = [];

    if (isImage) {
      const usMirrorParams =
        hostLower === 'i.hamreus.com'
          ? rewriteHostParams(reqUrl.searchParams, target, 'us.hamreus.com')
          : reqUrl.searchParams;
      const euMirrorParams =
        hostLower === 'i.hamreus.com' || hostLower === 'us.hamreus.com'
          ? rewriteHostParams(reqUrl.searchParams, target, 'eu.hamreus.com')
          : reqUrl.searchParams;

      // Images on i.hamreus.com live in OVH Canada (~15ms from US East iad1).
      // Start US East iad1 -> Cloudflare IAD immediately, hedge with Frankfurt
      // FRA + us.hamreus.com at 1.6s, and eu.hamreus.com at 3.2s!
      candidates.push({
        url: usIadUrl(reqUrl.searchParams),
        init: makeInit(),
        delayMs: 0,
        tag: 'iad1-cf-img',
      });
      candidates.push({
        url: cfFraUrl(usMirrorParams),
        init: makeInit(),
        delayMs: 1600,
        tag: 'fra1-cf-img-hedge',
      });
      candidates.push({
        url: usIadUrl(usMirrorParams),
        init: makeInit(),
        delayMs: 3200,
        tag: 'iad1-cf-img-us',
      });
      candidates.push({
        url: cfFraUrl(euMirrorParams),
        init: makeInit(),
        delayMs: 4800,
        tag: 'fra1-cf-img-eu',
      });
    } else {
      const mirrorHost =
        hostLower === 'www.manhuagui.com'
          ? 'tw.manhuagui.com'
          : hostLower === 'tw.manhuagui.com'
          ? 'www.manhuagui.com'
          : null;
      const mirrorParams = mirrorHost
        ? rewriteHostParams(reqUrl.searchParams, target, mirrorHost)
        : reqUrl.searchParams;

      // HTML: start Frankfurt FRA immediately (close to Luxembourg origin),
      // hedge with US East IAD + mirror at 1.5s, and Frankfurt mirror at 3.0s!
      candidates.push({
        url: cfFraUrl(reqUrl.searchParams),
        init: makeInit(),
        delayMs: 0,
        tag: 'fra1-cf-html',
      });
      candidates.push({
        url: usIadUrl(mirrorParams),
        init: makeInit(),
        delayMs: 1500,
        tag: 'iad1-cf-html-hedge',
      });
      candidates.push({
        url: cfFraUrl(mirrorParams),
        init: makeInit(),
        delayMs: 3000,
        tag: 'fra1-cf-html-mirror',
      });
    }

    try {
      const won = await raceHedged(candidates, 11500);
      upstream = won.response;
      via = won.tag;
    } catch (err) {
      lastError = err;
    }
  }

  // Secondary direct fallback from fra1 ONLY for non-Manhuagui hosts.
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
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 8000);
      upstream = await fetch(target.toString(), {
        method: request.method,
        headers: upstreamHeaders,
        body: postBody,
        redirect: 'follow',
        signal: controller.signal,
      });
      clearTimeout(timer);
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
  const contentLength = upstream.headers.get('content-length');

  const respHeaders = new Headers(corsHeaders(via));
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
}
