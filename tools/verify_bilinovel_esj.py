#!/usr/bin/env python3
"""Standalone Python 3 verifier for Bilinovel (嗶哩輕小說) and ESJ Zone (繁中輕小說)."""

import re
import sys
import urllib.parse
import urllib.request

MOBILE_UA = (
    "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36"
)
DESKTOP_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"
)


def get_text(url: str, headers: dict) -> str:
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=15) as resp:
        assert resp.status == 200, f"HTTP {resp.status} for {url}"
        return resp.read().decode("utf-8", errors="ignore")


def verify_bilinovel() -> None:
    print("=== Verifying Bilinovel (https://www.bilinovel.com) ===")
    hdrs = {"User-Agent": MOBILE_UA, "Referer": "https://www.bilinovel.com/", "Accept-Language": "zh-TW,zh;q=0.9"}
    top_html = get_text("https://www.bilinovel.com/top/allvisit/1.html", hdrs)
    ids = re.findall(r'href="/novel/(\d+)\.html"', top_html)
    assert len(ids) >= 10, "Bilinovel top list unexpectedly short"
    print(f"  [1/4] Top list OK: {len(set(ids))} novels found")

    detail_html = get_text("https://www.bilinovel.com/novel/1.html", hdrs)
    assert 'og:novel:book_name' in detail_html, "Missing og:novel:book_name"
    print("  [2/4] Detail metadata OK")

    cat_html = get_text("https://www.bilinovel.com/novel/1/catalog", hdrs)
    chs = re.findall(r'href="(/novel/1/\d+\.html)"', cat_html)
    assert len(chs) >= 10, "Too few chapters in catalog"
    print(f"  [3/4] Catalog OK: {len(chs)} chapters")

    ch_html = get_text("https://www.bilinovel.com/novel/1/2.html", hdrs)
    ps = re.findall(r"<p[^>]*>(.*?)</p>", ch_html, re.S)
    assert len(ps) >= 5, "Too few paragraphs in chapter"
    print(f"  [4/4] Chapter text OK: {len(ps)} paragraphs, has url_next={('url_next' in ch_html)}")


def verify_esjzone() -> None:
    print("\n=== Verifying ESJ Zone (https://www.esjzone.cc) ===")
    hdrs = {"User-Agent": DESKTOP_UA, "Referer": "https://www.esjzone.cc/", "Accept-Language": "zh-TW,zh;q=0.9"}
    list_html = get_text("https://www.esjzone.cc/list-12/", hdrs)
    ids = list(dict.fromkeys(re.findall(r'href="/detail/(\d+)\.html"', list_html)))
    assert len(ids) >= 10, "ESJ list unexpectedly short"
    print(f"  [1/4] Popular list OK: {len(ids)} novels found")

    q = urllib.parse.quote("魔法")
    search_html = get_text(f"https://www.esjzone.cc/tags/{q}/", hdrs)
    s_ids = set(re.findall(r'href="/detail/(\d+)\.html"', search_html))
    assert len(s_ids) >= 5, "ESJ tag search returned too few results"
    print(f"  [2/4] Tag search '魔法' OK: {len(s_ids)} results")

    detail_html = get_text(f"https://www.esjzone.cc/detail/{ids[0]}.html", hdrs)
    ch_links = re.findall(r'href="(https://www\.esjzone\.cc/forum/\d+/\d+\.html)"', detail_html)
    assert len(ch_links) >= 1, "No forum chapter links found"
    print(f"  [3/4] Detail & chapter list OK: {len(ch_links)} chapters")

    ch_html = get_text(ch_links[0], hdrs)
    assert "forum-content" in ch_html, "Missing forum-content container"
    print("  [4/4] Chapter content OK")


if __name__ == "__main__":
    verify_bilinovel()
    verify_esjzone()
    print("\nALL LIGHT NOVEL CHECKS PASSED!")
    sys.exit(0)
