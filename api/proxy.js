// Vercel Serverless CORS + Anti-Hotlink Proxy for Flutter Web (iOS Safari / PWA).
// Handles GET and POST requests, forwards Referer / User-Agent / Cookie headers
// safely, blocks SSRF to private/internal networks, and caches manga images on Vercel Edge.

const DEFAULT_UA =
  'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 ' +
  '(KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1';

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
  // Block raw private/link-local IPv4 ranges (SSRF guard).
  if (/^127\./.test(h)) return true;
  if (/^10\./.test(h)) return true;
  if (/^192\.168\./.test(h)) return true;
  if (/^169\.254\./.test(h)) return true;
  if (/^172\.(1[6-9]|2\d|3[0-1])\./.test(h)) return true;
  if (/^0\./.test(h)) return true;
  return false;
}

function readRawBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on('data', (chunk) => chunks.push(chunk));
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader(
    'Access-Control-Allow-Headers',
    'Content-Type, Accept, Accept-Language, X-Requested-With, Authorization'
  );

  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }

  if (req.method !== 'GET' && req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  const rawUrl = Array.isArray(req.query.url) ? req.query.url[0] : req.query.url;
  if (!rawUrl || typeof rawUrl !== 'string') {
    return res.status(400).json({ error: 'Missing required "url" query parameter' });
  }

  let target;
  try {
    target = new URL(rawUrl);
  } catch (_) {
    return res.status(400).json({ error: 'Invalid target URL' });
  }

  if (target.protocol !== 'http:' && target.protocol !== 'https:') {
    return res.status(400).json({ error: 'Only http/https protocols are allowed' });
  }

  if (isBlockedHost(target.hostname)) {
    return res.status(403).json({ error: 'Target host is not permitted' });
  }

  const pickParam = (name) => {
    const v = req.query[name];
    return Array.isArray(v) ? v[0] : v;
  };

  const upstreamHeaders = {
    'User-Agent': pickParam('ua') || DEFAULT_UA,
    'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.8',
  };

  const ref = pickParam('ref');
  if (ref) upstreamHeaders['Referer'] = ref;
  const cookie = pickParam('cookie');
  if (cookie) upstreamHeaders['Cookie'] = cookie;
  const xrw = pickParam('xrw');
  if (xrw) upstreamHeaders['X-Requested-With'] = xrw;
  const accept = pickParam('accept');
  if (accept) {
    upstreamHeaders['Accept'] = accept;
  } else {
    upstreamHeaders['Accept'] =
      'application/json, text/html, image/jpeg, image/png, image/webp, image/*, */*;q=0.8';
  }

  // Forward safe source-specific API headers (e.g. MangaCopy platform/version/webp/region).
  for (const key of ['platform', 'version', 'webp', 'region', 'source']) {
    const val = pickParam(`h_${key}`);
    if (val) upstreamHeaders[key] = val;
  }

  const fetchOpts = {
    method: req.method,
    headers: upstreamHeaders,
    redirect: 'follow',
  };

  if (req.method === 'POST') {
    if (req.headers['content-type']) {
      upstreamHeaders['Content-Type'] = req.headers['content-type'];
    }
    const rawBody = await readRawBody(req);
    if (rawBody.length > 0) {
      fetchOpts.body = rawBody;
    }
  }

  const controller = new AbortController();
  const timeoutMs = 9000;
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  fetchOpts.signal = controller.signal;

  try {
    const upstream = await fetch(target.toString(), fetchOpts);
    const contentType =
      upstream.headers.get('content-type') || 'application/octet-stream';
    const arrayBuf = await upstream.arrayBuffer();
    const buf = Buffer.from(arrayBuf);

    res.status(upstream.status);
    res.setHeader('Content-Type', contentType);

    if (upstream.ok && contentType.toLowerCase().startsWith('image/')) {
      res.setHeader(
        'Cache-Control',
        'public, max-age=86400, s-maxage=86400, stale-while-revalidate=604800'
      );
    } else {
      res.setHeader('Cache-Control', 'no-store');
    }

    return res.send(buf);
  } catch (err) {
    const isTimeout = err && err.name === 'AbortError';
    return res.status(isTimeout ? 504 : 502).json({
      error: isTimeout ? 'Upstream request timed out' : 'Upstream request failed',
      detail: String(err && err.message ? err.message : err),
    });
  } finally {
    clearTimeout(timer);
  }
}

module.exports = handler;
module.exports.config = {
  api: {
    bodyParser: false,
  },
};
