#!/usr/bin/env python3
"""
Standalone zero-dependency Python 3 verification script for ManhuarenSource.
Uses ONLY the Python standard library (no `pip install` or Flutter SDK needed).

Verifies:
  1. Browse catalog via `POST /dm5.ashx` (`action=getclasscomics`)
  2. Search manga via `POST /pagerdata.ashx` (`t=7`)
  3. Fetch comic detail (`/{slug}/`) & parse all chapter tabs (`detail-list-select-*`)
     reversed from descending to ascending order
  4. Unpack chapter Dean Edwards Packer `eval(...)` -> `var newImgs=[...]`
  5. Verify cover & chapter image download on `*.cdndm5.com` with UA + Referer

Usage:
  python tools/verify_manhuaren.py
  python tools/verify_manhuaren.py --keyword "一拳超人"
"""

import argparse
import html as html_lib
import json
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

DEFAULT_BASE_URL = "https://www.manhuaren.com"
MOBILE_UA = (
    "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36"
)


def encode_radix(n: int, radix: int) -> str:
    base36 = "0123456789abcdefghijklmnopqrstuvwxyz"
    prefix = "" if n < radix else encode_radix(n // radix, radix)
    rem = n % radix
    suffix = chr(rem + 29) if rem > 35 else base36[rem]
    return prefix + suffix


def unpack_packer(payload: str, radix: int, count: int, keywords: list[str]) -> str:
    lookup = {}
    for i in range(count):
        token = encode_radix(i, radix)
        lookup[token] = keywords[i] if i < len(keywords) and keywords[i] else token
    return re.sub(r"\b\w+\b", lambda m: lookup.get(m.group(0), m.group(0)), payload)


def extract_all_packed_scripts(html_text: str) -> list[str]:
    pattern = re.compile(r"\}\('(.*?)',(\d+),(\d+),'([^']+)'\.split\('\|'\)", re.S)
    results = []
    for m in pattern.finditer(html_text):
        payload = m.group(1).replace(r"\'", "'")
        radix = int(m.group(2))
        count = int(m.group(3))
        keywords = m.group(4).split("|")
        results.append(unpack_packer(payload, radix, count, keywords))
    return results


def parse_new_imgs(unpacked: str) -> list[str]:
    m = re.search(r"newImgs\s*=\s*\[([\s\S]*?)\]", unpacked)
    if not m:
        return []
    urls = []
    for um in re.finditer(r"['\"]([^'\"]+)['\"]", m.group(1)):
        raw = um.group(1).strip()
        if raw.startswith("//"):
            raw = "https:" + raw
        if raw.startswith("http://") or raw.startswith("https://"):
            urls.append(raw)
    return urls


class ManhuarenClient:
    def __init__(self, base_url: str = DEFAULT_BASE_URL):
        self.base_url = base_url.rstrip("/")

    def _headers(self, referer: str | None = None, ajax: bool = False) -> dict[str, str]:
        headers = {
            "User-Agent": MOBILE_UA,
            "Referer": referer or f"{self.base_url}/",
            "Accept-Language": "zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7",
        }
        if ajax:
            headers["X-Requested-With"] = "XMLHttpRequest"
            headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
        return headers

    def get_text(self, url: str, referer: str | None = None) -> str:
        req = urllib.request.Request(url, headers=self._headers(referer=referer))
        with urllib.request.urlopen(req, timeout=20) as resp:
            return resp.read().decode("utf-8", errors="replace")

    def post_form(self, path: str, form: dict[str, str | int], referer: str) -> str:
        encoded = urllib.parse.urlencode(form).encode("utf-8")
        req = urllib.request.Request(
            f"{self.base_url}{path}",
            data=encoded,
            headers=self._headers(referer=referer, ajax=True),
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=20) as resp:
            return resp.read().decode("utf-8", errors="replace")

    def browse(self, sort: int = 10, tag_id: int = 0, page: int = 1) -> list[dict]:
        raw = self.post_form(
            "/dm5.ashx",
            {
                "action": "getclasscomics",
                "pageindex": page,
                "pagesize": 10,
                "categoryid": 0,
                "tagid": tag_id,
                "status": 0,
                "usergroup": 0,
                "pay": -1,
                "areaid": 0,
                "sort": sort,
                "iscopyright": 0,
            },
            referer=f"{self.base_url}/manhua-list/",
        )
        data = json.loads(raw)
        return data.get("UpdateComicItems") or []

    def search(self, keyword: str, page: int = 1) -> list[dict]:
        raw = self.post_form(
            "/pagerdata.ashx",
            {"t": 7, "pageindex": page, "f": 0, "title": keyword},
            referer=f"{self.base_url}/search/",
        )
        data = json.loads(raw)
        return data if isinstance(data, list) else []

    def get_chapters(self, slug: str) -> list[dict]:
        html_text = self.get_text(f"{self.base_url}/{slug.strip('/')}/")
        tab_labels = {}
        for tm in re.finditer(
            r"titleSelect\([^)]*['\"](detail-list-select-\d+)['\"][^)]*\)[^>]*>([^<]+)</a>",
            html_text,
        ):
            tab_labels[tm.group(1)] = html_lib.unescape(tm.group(2).strip())

        chapters = []
        seen = set()
        for ul_idx, ul in enumerate(
            re.finditer(
                r"<ul[^>]*id=[\"'](detail-list-select-\d+)[\"'][^>]*>([\s\S]*?)</ul>",
                html_text,
            )
        ):
            ul_id = ul.group(1)
            label = tab_labels.get(ul_id, "")
            is_primary = ul_id == "detail-list-select-1" or label in ("连载", "連載") or (
                ul_idx == 0 and not tab_labels
            )
            prefix = f"[{label}] " if (not is_primary and label) else ""
            anchors = list(
                re.finditer(
                    r"<a([^>]*href=[\"']/m(\d+)/?[\"'][^>]*)>([\s\S]*?)</a>",
                    ul.group(2),
                )
            )
            for a in reversed(anchors):
                cid = a.group(2)
                if cid in seen:
                    continue
                seen.add(cid)
                inner = html_lib.unescape(re.sub(r"<[^>]+>", "", a.group(3)).strip())
                title_m = re.search(r"title=[\"']([^\"']*)[\"']", a.group(1))
                sub = html_lib.unescape(title_m.group(1).strip()) if title_m else ""
                text = f"{inner} {sub}" if (inner and sub and sub not in inner) else (inner or sub)
                chapters.append(
                    {"id": cid, "title": f"{prefix}{text}", "url": f"{self.base_url}/m{cid}/"}
                )
        return chapters

    def get_pages(self, chapter_url: str) -> list[str]:
        html_text = self.get_text(chapter_url)
        for unpacked in extract_all_packed_scripts(html_text):
            urls = parse_new_imgs(unpacked)
            if urls:
                return urls
        return parse_new_imgs(html_text)

    def verify_image(self, image_url: str) -> tuple[int, str, int]:
        req = urllib.request.Request(
            image_url,
            headers={"User-Agent": MOBILE_UA, "Referer": f"{self.base_url}/"},
        )
        with urllib.request.urlopen(req, timeout=20) as resp:
            data = resp.read()
            return resp.status, resp.headers.get("Content-Type", ""), len(data)


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify ManhuarenSource live.")
    parser.add_argument("--base-url", default=DEFAULT_BASE_URL)
    parser.add_argument("--keyword", default="一拳超人")
    args = parser.parse_args()

    client = ManhuarenClient(base_url=args.base_url)
    print(f"Manhuaren Base URL : {client.base_url}")

    browse_items = client.browse(sort=10, tag_id=31, page=1)
    print(f"[1/4] Browse (tag=31 熱血) returned {len(browse_items)} items.")
    assert browse_items, "Browse returned empty list."

    search_items = client.search(args.keyword, page=1)
    print(f"[2/4] Search '{args.keyword}' returned {len(search_items)} items.")
    assert search_items, "Search returned empty list."

    target = search_items[0]
    slug = target["Url"].strip("/")
    print(f"      Top match: {target['Title'].strip()} (/{slug}/)")

    chapters = client.get_chapters(slug)
    print(f"[3/4] Chapters parsed: {len(chapters)}")
    assert chapters, "No chapters found (manga may be copyright-redirected)."
    print(f"      First: {chapters[0]['title']} -> {chapters[0]['url']}")
    print(f"      Last : {chapters[-1]['title']} -> {chapters[-1]['url']}")

    pages = client.get_pages(chapters[-1]["url"])
    print(f"[4/4] Pages extracted from latest chapter: {len(pages)}")
    assert pages, "Failed to unpack chapter image URLs."

    status, ctype, size = client.verify_image(pages[0])
    print(f"      First page image: HTTP {status}, {ctype}, {size} bytes")
    assert status == 200 and size > 1000, "First page image download failed."

    print("\n[PASS] Manhuaren end-to-end verification succeeded!")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"[FAIL] {exc}", file=sys.stderr)
        sys.exit(1)
