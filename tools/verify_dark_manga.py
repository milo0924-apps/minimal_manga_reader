#!/usr/bin/env python3
"""Live end-to-end verifier for Dark Manga sources (nhentai API v2 + wnacg HTML).

Uses Python 3 standard library only (zero external dependencies).
"""

import json
import re
import sys
import urllib.parse
import urllib.request

UA = (
    "Mozilla/5.0 (Linux; Android 14; SM-F9560) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"
)


def fetch(url: str, *, referer: str, accept: str = "*/*") -> tuple[int, str, bytes]:
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": UA,
            "Referer": referer,
            "Accept": accept,
            "Accept-Language": "zh-TW,zh;q=0.9,en;q=0.8",
        },
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        raw = resp.read()
        ctype = resp.headers.get("Content-Type", "")
        return resp.status, ctype, raw


def verify_nhentai() -> bool:
    print("=== [1/2] Verifying nhentai.net (API v2) ===")
    base = "https://nhentai.net"

    # 1. Browse Chinese popular
    q = urllib.parse.urlencode({"query": "language:chinese", "page": 1, "sort": "popular"})
    status, _, raw = fetch(f"{base}/api/v2/search?{q}", referer=f"{base}/", accept="application/json")
    data = json.loads(raw.decode("utf-8"))
    results = data.get("result", [])
    print(f"  Browse language:chinese -> HTTP {status}, count={len(results)}")
    assert status == 200 and len(results) > 0, "nhentai browse returned empty"

    # 2. Artist & Group search
    for scope, sample_q in [("artist", 'artist:"misa wasabi"'), ("group", 'group:"dagashiya"')]:
        qs = urllib.parse.urlencode({"query": sample_q, "page": 1, "sort": "date"})
        st, _, r = fetch(f"{base}/api/v2/search?{qs}", referer=f"{base}/", accept="application/json")
        res = json.loads(r.decode("utf-8")).get("result", [])
        print(f"  Search {scope} ({sample_q}) -> HTTP {st}, count={len(res)}")
        assert st == 200 and len(res) > 0, f"nhentai {scope} search failed"

    # 3. Detail + pages + CDN image HTTP 200 check
    gid = results[0]["id"]
    st, _, raw_detail = fetch(f"{base}/api/v2/galleries/{gid}", referer=f"{base}/", accept="application/json")
    detail = json.loads(raw_detail.decode("utf-8"))
    pages = detail.get("pages", [])
    cover_path = (detail.get("cover") or {}).get("path", "")
    print(f"  Detail #{gid} -> HTTP {st}, pages={len(pages)}, cover={cover_path}")
    assert st == 200 and len(pages) > 0 and cover_path, "nhentai detail missing cover/pages"

    cover_url = f"https://t3.nhentai.net/{cover_path.lstrip('/')}"
    cst, ctype, cbytes = fetch(cover_url, referer=f"{base}/")
    print(f"  Cover CDN ({cover_url}) -> HTTP {cst}, {ctype}, {len(cbytes)} bytes")
    assert cst == 200 and len(cbytes) > 500, "nhentai cover failed"

    p1_url = f"https://i3.nhentai.net/{pages[0]['path'].lstrip('/')}"
    pst, ptype, pbytes = fetch(p1_url, referer=f"{base}/")
    print(f"  Page 1 CDN ({p1_url}) -> HTTP {pst}, {ptype}, {len(pbytes)} bytes")
    assert pst == 200 and len(pbytes) > 1000, "nhentai page 1 failed"
    return True


def normalize_wnacg_img(raw: str, base: str) -> str:
    cleaned = raw.strip().replace("\\/", "/")
    if cleaned.startswith(("http://", "https://")):
        return cleaned
    if cleaned.startswith("//"):
        return re.sub(r"^/+", "https://", cleaned)
    return f"{base}/{cleaned.lstrip('/')}"


def verify_wnacg() -> bool:
    print("\n=== [2/2] Verifying www.wnacg.com (紳士漫畫) ===")
    base = "https://www.wnacg.com"

    # 1. Browse albums
    st, _, raw = fetch(f"{base}/albums.html", referer=f"{base}/")
    html = raw.decode("utf-8", errors="replace")
    aids = re.findall(r"photos-index-aid-(\d+)\.html", html)
    unique_aids = list(dict.fromkeys(aids))
    print(f"  Browse /albums.html -> HTTP {st}, albums={len(unique_aids)}")
    assert st == 200 and len(unique_aids) > 0, "wnacg browse returned empty"

    # 2. Search
    q = urllib.parse.urlencode({"q": "漢化", "f": "_all", "s": "create_time_DESC", "syn": "yes", "p": 1})
    sst, _, sraw = fetch(f"{base}/search/?{q}", referer=f"{base}/")
    shtml = sraw.decode("utf-8", errors="replace")
    saids = list(dict.fromkeys(re.findall(r"photos-index-aid-(\d+)\.html", shtml)))
    print(f"  Search '漢化' -> HTTP {sst}, albums={len(saids)}")
    assert sst == 200 and len(saids) > 0, "wnacg search returned empty"

    # 3. Detail + cover normalization (supports both desktop uwthumb and mobile id="Cover")
    aid = unique_aids[0]
    dst, _, draw = fetch(f"{base}/photos-index-aid-{aid}.html", referer=f"{base}/")
    dhtml = draw.decode("utf-8", errors="replace")
    thumb_m = (
        re.search(r'class="[^"]*uwthumb[^"]*"[\s\S]*?<img[^>]+src="([^"]+)"', dhtml, re.I)
        or re.search(r'id="Cover"[\s\S]*?<img[^>]+src="([^"]+)"', dhtml, re.I)
    )
    assert dst == 200 and thumb_m, "wnacg detail missing cover"
    cover_url = normalize_wnacg_img(thumb_m.group(1), base)
    cst, ctype, cbytes = fetch(cover_url, referer=f"{base}/")
    print(f"  Detail aid={aid} cover ({cover_url}) -> HTTP {cst}, {ctype}, {len(cbytes)} bytes")
    assert cst == 200 and len(cbytes) > 500, "wnacg cover failed"

    # 4. Gallery JS image extraction + HTTP 200 check (handles both single-volume & multi-chapter series!)
    ch_match = re.search(r'<li[^>]*data-chid="(\d+)"', dhtml, re.I)
    gallery_aid = ch_match.group(1) if ch_match else aid
    gst, _, graw = fetch(f"{base}/photos-gallery-aid-{gallery_aid}.html", referer=f"{base}/")
    gtext = (
        graw.decode("utf-8", errors="replace")
        .replace('\\"', '"')
        .replace("\\'", "'")
        .replace("\\/", "/")
    )
    img_urls = re.findall(r'url\s*:\s*(?:fast_img_host\s*\+\s*)?["\']([^"\']+\.(?:jpg|jpeg|png|webp|gif)[^"\']*)["\']', gtext, re.I)
    img_urls = [normalize_wnacg_img(u, base) for u in img_urls if "shoucang" not in u and "loading" not in u]
    print(f"  Gallery aid={gallery_aid} (from {aid}, series={bool(ch_match)}) -> HTTP {gst}, extracted pages={len(img_urls)}")
    assert gst == 200 and len(img_urls) > 0, "wnacg gallery extraction returned 0 pages"

    pst, ptype, pbytes = fetch(img_urls[0], referer=f"{base}/")
    print(f"  Page 1 CDN ({img_urls[0]}) -> HTTP {pst}, {ptype}, {len(pbytes)} bytes")
    assert pst == 200 and len(pbytes) > 1000, "wnacg page 1 failed"

    # 5. Multi-chapter series verification (e.g. aid=413505 with 15 episodes)
    series_aid = "413505"
    _, _, s1raw = fetch(f"{base}/?ctl=photos&act=chapters&sid={series_aid}&page=1&order=asc", referer=f"{base}/photos-index-aid-{series_aid}.html")
    s1 = json.loads(s1raw.decode("utf-8"))
    _, _, s2raw = fetch(f"{base}/?ctl=photos&act=chapters&sid={series_aid}&page=2&order=asc", referer=f"{base}/photos-index-aid-{series_aid}.html")
    s2 = json.loads(s2raw.decode("utf-8"))
    all_chs = s1.get("list", []) + s2.get("list", [])
    print(f"  Multi-chapter series aid={series_aid} -> total={s1.get('total')}, loaded={len(all_chs)}")
    assert s1.get("code") == 0 and len(all_chs) >= 15, "wnacg multi-chapter load failed"

    ch1_id = all_chs[0]["id"]
    _, _, cg_raw = fetch(f"{base}/photos-gallery-aid-{ch1_id}.html", referer=f"{base}/")
    cg_text = cg_raw.decode("utf-8", errors="replace").replace('\\"', '"').replace("\\'", "'").replace("\\/", "/")
    cg_imgs = [normalize_wnacg_img(u, base) for u in re.findall(r'url\s*:\s*(?:fast_img_host\s*\+\s*)?["\']([^"\']+\.(?:jpg|jpeg|png|webp|gif)[^"\']*)["\']', cg_text, re.I) if "shoucang" not in u and "loading" not in u]
    print(f"  Series Ch.1 (chid={ch1_id}) -> extracted pages={len(cg_imgs)}")
    assert len(cg_imgs) > 10, "wnacg series chapter 1 missing images"
    return True


if __name__ == "__main__":
    try:
        verify_nhentai()
        verify_wnacg()
        print("\nALL DARK MANGA LIVE CHECKS PASSED!")
    except Exception as exc:
        print(f"\nFAILED: {exc}", file=sys.stderr)
        sys.exit(1)
