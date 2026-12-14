#!/usr/bin/env python3
"""
Standalone zero-dependency Python 3 verification script for ManhuaguiSource.
Uses ONLY the Python standard library (no `pip install` or Flutter SDK needed).

Verifies:
  1. Search manga (`/s/{keyword}_p1.html`) or popular list (`/list/view.html`)
  2. Fetch comic detail (`/comic/{id}/`)
  3. Parse chapter list (both plain HTML and `#__VIEWSTATE` LZString decompression,
     reversing individual descending `<ul>` chunks to restore true ascending order)
  4. Unpack chapter Packer + LZString Base64 script -> `SMH.imgData(...)` image URLs
  5. Verify image download & hotlink protection on `i.hamreus.com`
     (HTTP 200 with UA + Referer vs HTTP 403 without headers)

Usage:
  python tools/verify_manhuagui.py
  python tools/verify_manhuagui.py --keyword "一拳超人"
  python tools/verify_manhuagui.py --base-url "https://tw.manhuagui.com" --keyword "鬼灭之刃"
"""

import argparse
import html as html_lib
import json
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

DEFAULT_BASE_URL = "https://www.manhuagui.com"
IMAGE_CDN_HOST = "https://i.hamreus.com"
DESKTOP_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"
)

# ---------------------------------------------------------------------------
# Pure-Python Pieroxy LZString.decompressFromBase64 + Dean Edwards Packer
# (mirrors lib/core/crypto/lz_string_helper.dart)
# ---------------------------------------------------------------------------
_B64_ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/="
_B64_REV = {ch: idx for idx, ch in enumerate(_B64_ALPHA)}


def lz_decompress_from_base64(input_str: str) -> str:
    if not input_str:
        return ""
    length = len(input_str)
    reset_value = 32
    dictionary = ["0", "1", "2"]
    enlarge_in = 4
    dict_size = 4
    num_bits = 3
    result = []

    data_val = _B64_REV.get(input_str[0], 0)
    data_position = reset_value
    data_index = 1

    def read_bits(max_power: int) -> int:
        nonlocal data_val, data_position, data_index
        bits = 0
        power = 1
        while power != max_power:
            resb = data_val & data_position
            data_position >>= 1
            if data_position == 0:
                data_position = reset_value
                data_val = _B64_REV.get(input_str[data_index], 0) if data_index < length else 0
                data_index += 1
            if resb > 0:
                bits |= power
            power <<= 1
        return bits

    first = read_bits(4)
    if first == 0:
        c = chr(read_bits(256))
    elif first == 1:
        c = chr(read_bits(65536))
    else:
        return ""

    dictionary.append(c)
    w = c
    result.append(w)

    while True:
        if data_index > length:
            return ""
        code = read_bits(1 << num_bits)
        if code == 0:
            dictionary.append(chr(read_bits(256)))
            code = dict_size
            dict_size += 1
            enlarge_in -= 1
        elif code == 1:
            dictionary.append(chr(read_bits(65536)))
            code = dict_size
            dict_size += 1
            enlarge_in -= 1
        elif code == 2:
            return "".join(result)

        if enlarge_in == 0:
            enlarge_in = 1 << num_bits
            num_bits += 1

        if code < len(dictionary):
            entry = dictionary[code]
        elif code == dict_size:
            entry = w + w[0]
        else:
            return ""

        result.append(entry)
        dictionary.append(w + entry[0])
        dict_size += 1
        enlarge_in -= 1
        w = entry

        if enlarge_in == 0:
            enlarge_in = 1 << num_bits
            num_bits += 1


def encode_radix(n: int, radix: int) -> str:
    chars = "0123456789abcdefghijklmnopqrstuvwxyz"
    prefix = "" if n < radix else encode_radix(n // radix, radix)
    rem = n % radix
    suffix = chr(rem + 29) if rem > 35 else chars[rem]
    return prefix + suffix


def unpack_packer(payload: str, radix: int, count: int, keywords: list[str]) -> str:
    lookup = {}
    for i in range(count):
        tok = encode_radix(i, radix)
        lookup[tok] = keywords[i] if (i < len(keywords) and keywords[i]) else tok
    return re.sub(r"\b\w+\b", lambda m: lookup.get(m.group(0), m.group(0)), payload)


def extract_and_unpack_script(page_html: str) -> str | None:
    m = re.search(
        r"\}\('(.*?)',(\d+),(\d+),'([^']+)'(?:\['\\x73\\x70\\x6c\\x69\\x63'\]|\.splic)\((?:'\\x7c'|'\|')\)",
        page_html,
        re.S,
    )
    if m:
        payload = m.group(1).replace(r"\'", "'")
        dict_str = lz_decompress_from_base64(m.group(4))
        if dict_str:
            return unpack_packer(payload, int(m.group(2)), int(m.group(3)), dict_str.split("|"))

    m2 = re.search(r"\}\('(.*?)',(\d+),(\d+),'([^']+)'\.split\('\|'\)", page_html, re.S)
    if m2:
        payload = m2.group(1).replace(r"\'", "'")
        return unpack_packer(payload, int(m2.group(2)), int(m2.group(3)), m2.group(4).split("|"))
    return None


class ManhuaguiClient:
    def __init__(self, base_url: str = DEFAULT_BASE_URL):
        self.base_url = base_url.rstrip("/")

    @property
    def image_headers(self) -> dict:
        return {
            "User-Agent": DESKTOP_UA,
            "Referer": f"{self.base_url}/",
        }

    def _get_html(self, url: str, referer: str | None = None) -> str:
        req = urllib.request.Request(
            url,
            headers={
                "User-Agent": DESKTOP_UA,
                "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                "Accept-Language": "zh-TW,zh;q=0.9,en;q=0.8",
                "Referer": referer or f"{self.base_url}/",
            },
        )
        with urllib.request.urlopen(req, timeout=15) as r:
            return r.read().decode("utf-8", errors="replace")

    @staticmethod
    def _norm_img(url: str) -> str:
        url = url.strip()
        return f"https:{url}" if url.startswith("//") else url

    def search_manga(self, keyword: str = "") -> list[dict]:
        q = keyword.strip()
        if not q:
            page = self._get_html(f"{self.base_url}/list/view.html")
            m = re.search(r'id=["\']contList["\'][^>]*>(.*?)</ul>', page, re.S)
            area = m.group(1) if m else page
            results = []
            for li in re.findall(r"<li[^>]*>(.*?)</li>", area, re.S):
                a = re.search(r'<a[^>]*class=["\']bcover["\'][^>]*href=["\']/comic/(\d+)/?["\'][^>]*title=["\']([^"\']+)["\']', li)
                if not a:
                    continue
                img = re.search(r'<img[^>]*(?:data-src|src)=["\']([^"\']+)["\']', li)
                tt = re.search(r'<span[^>]*class=["\']tt["\'][^>]*>([^<]+)</span>', li)
                results.append({
                    "id": a.group(1),
                    "title": html_lib.unescape(a.group(2).strip()),
                    "cover": self._norm_img(img.group(1)) if img else "",
                    "latest": html_lib.unescape(tt.group(1).strip()) if tt else "",
                })
            return results

        url = f"{self.base_url}/s/{urllib.parse.quote(q)}_p1.html"
        page = self._get_html(url)
        box = re.search(r'class=["\']book-result["\'][^>]*>\s*<ul[^>]*>(.*?)</ul>', page, re.S)
        if not box:
            return []
        results = []
        for li in re.findall(r'<li[^>]*class=["\']cf["\'][^>]*>(.*?)</li>', box.group(1), re.S):
            a = re.search(r'<a[^>]*class=["\']bcover["\'][^>]*href=["\']/comic/(\d+)/?["\'][^>]*title=["\']([^"\']+)["\']', li)
            if not a:
                continue
            img = re.search(r'<img[^>]*(?:data-src|src)=["\']([^"\']+)["\']', li)
            tt = re.search(r'<span[^>]*class=["\']tt["\'][^>]*>([^<]+)</span>', li)
            auth_sec = re.search(r"<strong>作者[：:]</strong>(.*?)</span>", li, re.S)
            authors = re.findall(r"<a[^>]*>([^<]+)</a>", auth_sec.group(1)) if auth_sec else []
            results.append({
                "id": a.group(1),
                "title": html_lib.unescape(a.group(2).strip()),
                "cover": self._norm_img(img.group(1)) if img else "",
                "author": " / ".join(html_lib.unescape(x.strip()) for x in authors),
                "latest": html_lib.unescape(tt.group(1).strip()) if tt else "",
            })
        return results

    def get_detail_and_chapters(self, comic_id: str) -> tuple[dict, list[dict]]:
        url = f"{self.base_url}/comic/{comic_id}/"
        page = self._get_html(url)
        title_m = re.search(r'<div[^>]*class=["\']book-title["\'][^>]*>\s*<h1[^>]*>([^<]+)</h1>', page)
        cover_m = re.search(r'<p[^>]*class=["\']hcover["\'][^>]*>.*?<img[^>]*(?:data-src|src)=["\']([^"\']+)["\']', page, re.S)
        auth_sec = re.search(r"<strong>漫画作者[：:]</strong>(.*?)</span>", page, re.S)
        authors = re.findall(r"<a[^>]*>([^<]+)</a>", auth_sec.group(1)) if auth_sec else []
        tag_sec = re.search(r"<strong>漫画剧情[：:]</strong>(.*?)</span>", page, re.S)
        tags = re.findall(r"<a[^>]*>([^<]+)</a>", tag_sec.group(1)) if tag_sec else []

        chapter_html = page
        vs = re.search(r'id=["\']__VIEWSTATE["\'][^>]*value=["\']([^"\']+)["\']', page)
        used_viewstate = False
        if vs:
            dec = lz_decompress_from_base64(vs.group(1))
            if dec:
                chapter_html = dec
                used_viewstate = True

        chapters = []
        seen = set()
        sections = re.findall(
            r'<h4[^>]*>\s*<span>([^<]+)</span>\s*</h4>.*?<div[^>]*class=["\']chapter-list[^"\']*["\'][^>]*>(.*?)</div>',
            chapter_html,
            re.S,
        )
        for s_idx, (group_name, sec_body) in enumerate(sections):
            group_name = html_lib.unescape(group_name.strip())
            prefix = "" if (s_idx == 0 or group_name in ("单话", "單話")) else f"[{group_name}] "
            for ul in re.findall(r"<ul[^>]*>(.*?)</ul>", sec_body, re.S):
                links = re.findall(
                    r'<a[^>]*href=["\'](/comic/\d+/(\d+)\.html)["\'][^>]*title=["\']([^"\']+)["\']',
                    ul,
                )
                for rel_path, cid, ctitle in reversed(links):
                    if cid in seen:
                        continue
                    seen.add(cid)
                    chapters.append({
                        "id": cid,
                        "title": f"{prefix}{html_lib.unescape(ctitle.strip())}",
                        "url": f"{self.base_url}{rel_path}",
                    })

        detail = {
            "id": comic_id,
            "title": html_lib.unescape(title_m.group(1).strip()) if title_m else comic_id,
            "cover": self._norm_img(cover_m.group(1)) if cover_m else "",
            "author": " / ".join(html_lib.unescape(x.strip()) for x in authors),
            "tags": [html_lib.unescape(t.strip()) for t in tags],
            "used_viewstate": used_viewstate,
        }
        return detail, chapters

    def get_page_images(self, comic_id: str, chapter_url: str) -> list[str]:
        page = self._get_html(chapter_url, referer=f"{self.base_url}/comic/{comic_id}/")
        unpacked = extract_and_unpack_script(page)
        if not unpacked:
            raise RuntimeError("Could not locate or unpack Manhuagui Packer/LZString script.")
        jm = re.search(r"SMH\.imgData\((\{.*?\})\)", unpacked, re.S)
        if not jm:
            raise RuntimeError("Unpacked script does not contain SMH.imgData({...}).")
        data = json.loads(jm.group(1))
        path = data.get("path", "")
        files = data.get("files") or []
        sl = data.get("sl") or {}
        qs = urllib.parse.urlencode({"e": sl["e"], "m": sl["m"]}) if ("e" in sl and "m" in sl) else ""

        urls = []
        for fn in files:
            enc_path = urllib.parse.quote(f"{path}{fn}", safe="/")
            if not enc_path.startswith("/"):
                enc_path = "/" + enc_path
            urls.append(f"{IMAGE_CDN_HOST}{enc_path}" + (f"?{qs}" if qs else ""))
        return urls

    def verify_image(self, image_url: str) -> dict:
        out = {}
        req = urllib.request.Request(image_url, headers=self.image_headers)
        with urllib.request.urlopen(req, timeout=15) as r:
            magic = r.read(16)
            valid = magic.startswith(b"RIFF") or magic.startswith(b"\xff\xd8") or magic.startswith(b"\x89PNG")
            out["with_headers"] = {
                "status": r.status,
                "content_type": r.headers.get("Content-Type"),
                "is_valid_image": valid,
            }
        try:
            with urllib.request.urlopen(urllib.request.Request(image_url), timeout=10) as r:
                out["without_headers_status"] = r.status
        except urllib.error.HTTPError as e:
            out["without_headers_status"] = e.code
        return out


def main():
    parser = argparse.ArgumentParser(description="Verify ManhuaguiSource live.")
    parser.add_argument("--base-url", default=DEFAULT_BASE_URL, help="Configurable Base URL (e.g. https://www.manhuagui.com or https://tw.manhuagui.com)")
    parser.add_argument("--keyword", default="一拳超人", help="Search keyword (empty = popular list)")
    args = parser.parse_args()

    client = ManhuaguiClient(base_url=args.base_url)
    print(f"Manhuagui Base URL : {client.base_url}")
    print("=" * 64)

    # 1. Search
    print(f"[1/5] Searching '{args.keyword or '(popular /list/view.html)'}' ...")
    items = client.search_manga(args.keyword)
    print(f"  -> Found {len(items)} results.")
    if not items:
        print("  [FAIL] No manga found.")
        sys.exit(1)
    target = items[0]
    comic_id = target["id"]
    print(f"  -> Selected : {target['title']} (id={comic_id}, latest={target.get('latest')})")
    print(f"     Cover    : {target.get('cover')}")

    # 2 & 3. Detail + Chapters
    print(f"\n[2/5 & 3/5] Fetching detail & chapters for /comic/{comic_id}/ ...")
    detail, chapters = client.get_detail_and_chapters(comic_id)
    print(f"  -> Title     : {detail['title']}")
    print(f"  -> Author    : {detail['author']}")
    print(f"  -> Tags      : {', '.join(detail['tags'])}")
    print(f"  -> VIEWSTATE : {detail['used_viewstate']}")
    print(f"  -> Chapters  : {len(chapters)} total (ascending across UL chunks)")
    if not chapters:
        print("  [FAIL] No chapters found.")
        sys.exit(1)
    print(f"     First     : {chapters[0]['title']} ({chapters[0]['url']})")
    print(f"     Latest    : {chapters[-1]['title']}")

    # 4. Unpack Chapter 1 Images
    ch0 = chapters[0]
    print(f"\n[4/5] Unpacking Packer + LZString for '{ch0['title']}' ...")
    urls = client.get_page_images(comic_id, ch0["url"])
    print(f"  -> Extracted {len(urls)} image URLs:")
    for idx, u in enumerate(urls[:3], start=1):
        print(f"     Page {idx}: {u}")
    if not urls:
        print("  [FAIL] No images extracted.")
        sys.exit(1)

    # 5. Hotlink & Image Download Verification
    print("\n[5/5] Verifying Page 1 image download & Hotlink Protection ...")
    res = client.verify_image(urls[0])
    print(f"  -> With UA + Referer : {res['with_headers']}")
    print(f"  -> Without Headers   : HTTP {res['without_headers_status']}")

    if res["with_headers"]["status"] == 200 and res["with_headers"]["is_valid_image"]:
        print("\n[PASS] Manhuagui end-to-end verification succeeded!")
    else:
        print("\n[FAIL] Image download verification failed.")
        sys.exit(1)


if __name__ == "__main__":
    main()
