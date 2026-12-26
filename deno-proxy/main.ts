// Minimal Manga Reader — Deno Deploy Streaming Proxy (Google Cloud AS15169)
//
// Deploy in 60 seconds (Free plan: 1,000,000 requests/month, no credit card):
// 1. Open https://dash.deno.com and sign in with GitHub
// 2. Click "New Playground" (or link this repo with entrypoint `deno-proxy/main.ts`)
// 3. Paste this file and click "Save & Deploy"
// 4. Copy your `https://<project>.deno.dev` URL!

const DEFAULT_UA =
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
  "(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36";

function isBlockedHost(hostname: string): boolean {
  const h = (hostname || "").toLowerCase().trim();
  if (!h) return true;
  if (
    h === "localhost" ||
    h === "0.0.0.0" ||
    h === "::1" ||
    h === "[::1]" ||
    h.endsWith(".local") ||
    h.endsWith(".internal") ||
    h.endsWith(".localhost")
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

function corsHeaders(region: string): Record<string, string> {
  return {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers":
      "Content-Type, Accept, Accept-Language, X-Requested-With, Authorization",
    "X-Deno-Region": region,
  };
}

function jsonResponse(
  obj: Record<string, unknown>,
  region: string,
  status = 200,
): Response {
  return new Response(JSON.stringify(obj), {
    status,
    headers: {
      ...corsHeaders(region),
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

Deno.serve(async (request: Request): Promise<Response> => {
  const region = Deno.env.get("DENO_REGION") || "unknown";

  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders(region) });
  }

  const reqUrl = new URL(request.url);
  if (
    (reqUrl.pathname === "/" || reqUrl.pathname === "/health") &&
    !reqUrl.searchParams.has("url")
  ) {
    return jsonResponse(
      { ok: true, service: "mmr-deno-proxy", region },
      region,
    );
  }

  if (request.method !== "GET" && request.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, region, 405);
  }

  const rawUrl = reqUrl.searchParams.get("url");
  if (!rawUrl) {
    return jsonResponse(
      { error: 'Missing required "url" query parameter' },
      region,
      400,
    );
  }

  let target: URL;
  try {
    target = new URL(rawUrl);
  } catch {
    return jsonResponse({ error: "Invalid target URL" }, region, 400);
  }

  if (target.protocol !== "http:" && target.protocol !== "https:") {
    return jsonResponse(
      { error: "Only http/https protocols are allowed" },
      region,
      400,
    );
  }

  if (isBlockedHost(target.hostname)) {
    return jsonResponse({ error: "Target host is not permitted" }, region, 403);
  }

  const pick = (name: string) => reqUrl.searchParams.get(name);
  const upstreamHeaders = new Headers({
    "User-Agent": pick("ua") || DEFAULT_UA,
    "Accept-Language": "zh-TW,zh;q=0.9,en;q=0.8",
    Accept:
      pick("accept") ||
      "image/webp,image/jpeg,image/png,text/html,application/xhtml+xml,image/*,*/*;q=0.8",
  });

  if (pick("ref")) upstreamHeaders.set("Referer", pick("ref")!);
  if (pick("cookie")) upstreamHeaders.set("Cookie", pick("cookie")!);
  if (pick("xrw")) upstreamHeaders.set("X-Requested-With", pick("xrw")!);

  for (const key of ["platform", "version", "webp", "region", "source"]) {
    const val = pick(`h_${key}`);
    if (val) upstreamHeaders.set(key, val);
  }

  const fetchOpts: RequestInit = {
    method: request.method,
    headers: upstreamHeaders,
    redirect: "follow",
  };

  if (request.method === "POST") {
    const ct = request.headers.get("content-type");
    if (ct) upstreamHeaders.set("Content-Type", ct);
    const rawBody = await request.arrayBuffer();
    if (rawBody.byteLength > 0) {
      fetchOpts.body = rawBody;
    }
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 12000);
  fetchOpts.signal = controller.signal;

  try {
    const upstream = await fetch(target.toString(), fetchOpts);
    clearTimeout(timer);

    const contentType =
      upstream.headers.get("content-type") || "application/octet-stream";
    const contentLength = upstream.headers.get("content-length");

    const respHeaders = new Headers(corsHeaders(region));
    respHeaders.set("Content-Type", contentType);
    if (contentLength) {
      respHeaders.set("Content-Length", contentLength);
    }
    if (upstream.ok && contentType.toLowerCase().startsWith("image/")) {
      respHeaders.set(
        "Cache-Control",
        "public, max-age=86400, s-maxage=86400, stale-while-revalidate=604800",
      );
    } else {
      respHeaders.set("Cache-Control", "no-store");
    }

    // Zero-buffer streaming directly to client
    return new Response(upstream.body, {
      status: upstream.status,
      headers: respHeaders,
    });
  } catch (err) {
    clearTimeout(timer);
    const isTimeout = err instanceof Error && err.name === "AbortError";
    return jsonResponse(
      {
        error: isTimeout
          ? "Upstream request timed out"
          : "Upstream request failed",
        detail: String(err instanceof Error ? err.message : err),
      },
      region,
      isTimeout ? 504 : 502,
    );
  }
});
