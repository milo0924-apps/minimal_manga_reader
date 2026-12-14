#!/usr/bin/env python3
"""
Standalone zero-dependency Python 3 verification script for MangaCopySource.
Requires ONLY the Python standard library (no `pip install` or Flutter SDK needed).

Verifies:
  1. Search manga (`GET /api/v3/search/comic`)
  2. Fetch comic detail (`GET /api/v3/comic2/{path_word}` + Desktop HTML fallback)
  3. Fetch chapter list (`GET /api/v3/comic/{path_word}/group/{group}/chapters` + Web AES fallback)
  4. Fetch Chapter 1 page images (Desktop Web AES-128-CBC `contentKey` + H5 `chapter2` + `words` reordering)
  5. Verify image hotlink protection (HTTP 200 with Mobile UA + Referer vs HTTP 403 without headers)

Usage:
  python tools/verify_mangacopy.py
  python tools/verify_mangacopy.py --keyword "葬送的芙莉蓮"
  python tools/verify_mangacopy.py --base-url "https://www.mangacopy.com" --keyword "海賊王"
"""

import argparse
import json
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

# ---------------------------------------------------------------------------
# Pure-Python FIPS-197 AES-128-CBC + PKCS7 Decryptor (mirrors AesCbcHelper)
# ---------------------------------------------------------------------------
_SBOX = (
    0x63,0x7C,0x77,0x7B,0xF2,0x6B,0x6F,0xC5,0x30,0x01,0x67,0x2B,0xFE,0xD7,0xAB,0x76,
    0xCA,0x82,0xC9,0x7D,0xFA,0x59,0x47,0xF0,0xAD,0xD4,0xA2,0xAF,0x9C,0xA4,0x72,0xC0,
    0xB7,0xFD,0x93,0x26,0x36,0x3F,0xF7,0xCC,0x34,0xA5,0xE5,0xF1,0x71,0xD8,0x31,0x15,
    0x04,0xC7,0x23,0xC3,0x18,0x96,0x05,0x9A,0x07,0x12,0x80,0xE2,0xEB,0x27,0xB2,0x75,
    0x09,0x83,0x2C,0x1A,0x1B,0x6E,0x5A,0xA0,0x52,0x3B,0xD6,0xB3,0x29,0xE3,0x2F,0x84,
    0x53,0xD1,0x00,0xED,0x20,0xFC,0xB1,0x5B,0x6A,0xCB,0xBE,0x39,0x4A,0x4C,0x58,0xCF,
    0xD0,0xEF,0xAA,0xFB,0x43,0x4D,0x33,0x85,0x45,0xF9,0x02,0x7F,0x50,0x3C,0x9F,0xA8,
    0x51,0xA3,0x40,0x8F,0x92,0x9D,0x38,0xF5,0xBC,0xB6,0xDA,0x21,0x10,0xFF,0xF3,0xD2,
    0xCD,0x0C,0x13,0xEC,0x5F,0x97,0x44,0x17,0xC4,0xA7,0x7E,0x3D,0x64,0x5D,0x19,0x73,
    0x60,0x81,0x4F,0xDC,0x22,0x2A,0x90,0x88,0x46,0xEE,0xB8,0x14,0xDE,0x5E,0x0B,0xDB,
    0xE0,0x32,0x3A,0x0A,0x49,0x06,0x24,0x5C,0xC2,0xD3,0xAC,0x62,0x91,0x95,0xE4,0x79,
    0xE7,0xC8,0x37,0x6D,0x8D,0xD5,0x4E,0xA9,0x6C,0x56,0xF4,0xEA,0x65,0x7A,0xAE,0x08,
    0xBA,0x78,0x25,0x2E,0x1C,0xA6,0xB4,0xC6,0xE8,0xDD,0x74,0x1F,0x4B,0xBD,0x8B,0x8A,
    0x70,0x3E,0xB5,0x66,0x48,0x03,0xF6,0x0E,0x61,0x35,0x57,0xB9,0x86,0xC1,0x1D,0x9E,
    0xE1,0xF8,0x98,0x11,0x69,0xD9,0x8E,0x94,0x9B,0x1E,0x87,0xE9,0xCE,0x55,0x28,0xDF,
    0x8C,0xA1,0x89,0x0D,0xBF,0xE6,0x42,0x68,0x41,0x99,0x2D,0x0F,0xB0,0x54,0xBB,0x16,
)
_INV_SBOX = [0] * 256
for _idx, _val in enumerate(_SBOX):
    _INV_SBOX[_val] = _idx
_RCON = (0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1B, 0x36)


def _gmul(a: int, b: int) -> int:
    p = 0
    for _ in range(8):
        if b & 1:
            p ^= a
        hi = a & 0x80
        a = (a << 1) & 0xFF
        if hi:
            a ^= 0x1B
        b >>= 1
    return p


def _expand_key_128(key: bytes):
    w = [list(key[i : i + 4]) for i in range(0, 16, 4)]
    for i in range(4, 44):
        temp = list(w[i - 1])
        if i % 4 == 0:
            temp = [_SBOX[temp[1]] ^ _RCON[i // 4], _SBOX[temp[2]], _SBOX[temp[3]], _SBOX[temp[0]]]
        w.append([w[i - 4][j] ^ temp[j] for j in range(4)])
    return [sum(w[r * 4 : (r + 1) * 4], []) for r in range(11)]


def _decrypt_block(block: bytes, round_keys) -> bytes:
    s = [block[i] ^ round_keys[10][i] for i in range(16)]
    for r in range(9, -1, -1):
        s[1], s[5], s[9], s[13] = s[13], s[1], s[5], s[9]
        s[2], s[6], s[10], s[14] = s[10], s[14], s[2], s[6]
        s[3], s[7], s[11], s[15] = s[7], s[11], s[15], s[3]
        rk = round_keys[r]
        s = [_INV_SBOX[s[i]] ^ rk[i] for i in range(16)]
        if r > 0:
            ns = [0] * 16
            for c in range(4):
                o = c * 4
                a0, a1, a2, a3 = s[o], s[o + 1], s[o + 2], s[o + 3]
                ns[o] = _gmul(a0, 14) ^ _gmul(a1, 11) ^ _gmul(a2, 13) ^ _gmul(a3, 9)
                ns[o + 1] = _gmul(a0, 9) ^ _gmul(a1, 14) ^ _gmul(a2, 11) ^ _gmul(a3, 13)
                ns[o + 2] = _gmul(a0, 13) ^ _gmul(a1, 9) ^ _gmul(a2, 14) ^ _gmul(a3, 11)
                ns[o + 3] = _gmul(a0, 11) ^ _gmul(a1, 13) ^ _gmul(a2, 9) ^ _gmul(a3, 14)
            s = ns
    return bytes(s)


def decrypt_mangacopy_payload(payload: str, key_str: str) -> str:
    iv = payload[:16].encode("utf-8")
    ct = bytes.fromhex(payload[16:])
    round_keys = _expand_key_128(key_str.encode("utf-8"))
    out = bytearray()
    prev = iv
    for i in range(0, len(ct), 16):
        blk = ct[i : i + 16]
        dec = _decrypt_block(blk, round_keys)
        out.extend(dec[j] ^ prev[j] for j in range(16))
        prev = blk
    pad = out[-1]
    if 1 <= pad <= 16 and all(b == pad for b in out[-pad:]):
        out = out[:-pad]
    return out.decode("utf-8")


# ---------------------------------------------------------------------------
# MangaCopySource Python Verifier (mirrors lib/sources/mangacopy_source.dart)
# ---------------------------------------------------------------------------
MOBILE_UA = (
    "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36"
)
DESKTOP_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"
)


class MangaCopyClient:
    def __init__(self, base_url: str = "https://www.mangacopy.com"):
        self.base_url = base_url.rstrip("/")
        parsed = urllib.parse.urlparse(self.base_url)
        if parsed.netloc.startswith("www."):
            api_host = "api." + parsed.netloc[4:]
            self.api_base_url = parsed._replace(netloc=api_host).geturl()
        else:
            self.api_base_url = self.base_url

    @property
    def image_headers(self) -> dict:
        return {
            "User-Agent": MOBILE_UA,
            "Referer": f"{self.base_url}/",
        }

    @property
    def h5_headers(self) -> dict:
        return {
            "User-Agent": MOBILE_UA,
            "Accept": "application/json",
            "Referer": f"{self.base_url}/",
            "Origin": self.base_url,
            "platform": "1",
            "version": "2026.10.16",
            "webp": "1",
            "region": "0",
        }

    def _get_json(self, url: str, params=None, headers=None) -> dict:
        if params:
            url = f"{url}?{urllib.parse.urlencode(params)}"
        req = urllib.request.Request(url, headers=headers or self.h5_headers)
        with urllib.request.urlopen(req, timeout=15) as r:
            return json.loads(r.read().decode("utf-8"))

    def _get_html(self, url: str, referer=None) -> str:
        req = urllib.request.Request(
            url,
            headers={
                "User-Agent": DESKTOP_UA,
                "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                "Referer": referer or f"{self.base_url}/",
            },
        )
        with urllib.request.urlopen(req, timeout=15) as r:
            return r.read().decode("utf-8", errors="replace")

    @staticmethod
    def _extract_js_var(html: str, names) -> str | None:
        for name in names:
            m = re.search(rf"var\s+{name}\s*=\s*['\"]([^'\"]+)['\"]", html)
            if m and m.group(1):
                return m.group(1)
        return None

    @staticmethod
    def reorder_chapter_images(contents: list, words: list) -> list:
        if not contents:
            return []
        if words and len(words) == len(contents):
            ordered = [None] * len(contents)
            for i, target in enumerate(words):
                url = contents[i].get("url", "") if isinstance(contents[i], dict) else ""
                if 0 <= target < len(ordered) and url:
                    ordered[target] = url
            compacted = [u for u in ordered if u]
            if compacted:
                return compacted
        return [c.get("url", "") for c in contents if isinstance(c, dict) and c.get("url")]

    def search_manga(self, keyword: str, limit: int = 5) -> list:
        params = {"platform": "1", "q": keyword, "limit": str(limit), "offset": "0"}
        try:
            data = self._get_json(f"{self.api_base_url}/api/v3/search/comic", params)
        except Exception:
            data = self._get_json(f"{self.base_url}/api/v3/search/comic", params)
        if data.get("code") != 200:
            raise RuntimeError(f"Search API error {data.get('code')}: {data.get('message')}")
        return data.get("results", {}).get("list", [])

    def get_manga_detail(self, path_word: str) -> dict:
        data = self._get_json(f"{self.api_base_url}/api/v3/comic2/{path_word}", {"platform": "1"})
        if data.get("code") != 200:
            raise RuntimeError(f"Detail API error {data.get('code')}: {data.get('message')}")
        return data["results"]

    def get_chapter_list(self, path_word: str, group_key: str = "default") -> tuple[list, str]:
        # Strategy 1: H5 API
        try:
            data = self._get_json(
                f"{self.api_base_url}/api/v3/comic/{path_word}/group/{group_key}/chapters",
                {"limit": "100", "offset": "0", "platform": "1"},
            )
            if data.get("code") == 200 and data.get("results", {}).get("list"):
                return data["results"]["list"], "H5 REST API"
        except Exception:
            pass

        # Strategy 2: Desktop Web AES-128-CBC
        detail_url = f"{self.base_url}/comic/{path_word}"
        html = self._get_html(detail_url)
        key = self._extract_js_var(html, ["ccz", "dio", "ccy"])
        if not key:
            raise RuntimeError("Could not extract AES key (ccz) from detail HTML.")
        dnt_m = re.search(r'id=["\']dnt["\'][^>]*value=["\']([^"\']+)["\']', html)
        dnt = dnt_m.group(1) if dnt_m else "1"
        raw = self._get_json(
            f"{self.base_url}/comicdetail/{path_word}/chapters",
            headers={
                "User-Agent": DESKTOP_UA,
                "Accept": "application/json",
                "Referer": detail_url,
                "dnts": dnt,
            },
        )
        decrypted = json.loads(decrypt_mangacopy_payload(raw["results"], key))
        groups = decrypted.get("groups", {})
        grp = groups.get(group_key) or (next(iter(groups.values())) if groups else {})
        chapters = [
            {"uuid": c.get("id") or c.get("uuid"), "name": c.get("name", "")}
            for c in grp.get("chapters", [])
        ]
        return chapters, "Web AES-128-CBC"

    def get_page_images(self, path_word: str, chapter_uuid: str) -> tuple[list, str]:
        # Strategy 1: Desktop Web HTML AES-128-CBC (returns ALL pages)
        try:
            ch_url = f"{self.base_url}/comic/{path_word}/chapter/{chapter_uuid}"
            html = self._get_html(ch_url, referer=f"{self.base_url}/comic/{path_word}")
            key = self._extract_js_var(html, ["cct", "ccz", "dio", "ccy"])
            ck = self._extract_js_var(html, ["contentKey"])
            if not ck:
                m = re.search(r'class=["\']imageData["\'][^>]*contentKey=["\']([^"\']+)["\']', html)
                ck = m.group(1) if m else None
            if key and ck and len(ck) > 16:
                pages = json.loads(decrypt_mangacopy_payload(ck, key))
                urls = [p["url"] for p in pages if isinstance(p, dict) and p.get("url")]
                if urls:
                    return urls, "Web AES-128-CBC (full)"
        except Exception:
            pass

        # Strategy 2: H5 API chapter2 + words reordering
        data = self._get_json(
            f"{self.api_base_url}/api/v3/comic/{path_word}/chapter2/{chapter_uuid}",
            {"platform": "1"},
        )
        if data.get("code") != 200:
            raise RuntimeError(f"Chapter2 API error {data.get('code')}: {data.get('message')}")
        ch = data["results"]["chapter"]
        urls = self.reorder_chapter_images(ch.get("contents") or [], ch.get("words") or [])
        note = " (preview)" if data["results"].get("show_app") else ""
        return urls, f"H5 chapter2 + words reorder{note}"

    def verify_image_url(self, image_url: str) -> dict:
        result = {}
        # With UA + Referer (should succeed with HTTP 200)
        req_ok = urllib.request.Request(image_url, headers=self.image_headers)
        with urllib.request.urlopen(req_ok, timeout=15) as r:
            magic = r.read(16)
            result["with_headers"] = {
                "status": r.status,
                "content_type": r.headers.get("Content-Type"),
                "content_length": r.headers.get("Content-Length"),
                "is_valid_image": magic.startswith(b"RIFF") or magic.startswith(b"\xff\xd8") or magic.startswith(b"\x89PNG"),
            }
        # Without headers (demonstrates hotlink protection)
        try:
            with urllib.request.urlopen(urllib.request.Request(image_url), timeout=10) as r:
                result["without_headers_status"] = r.status
        except urllib.error.HTTPError as e:
            result["without_headers_status"] = e.code
        return result


def main():
    parser = argparse.ArgumentParser(description="Verify MangaCopySource endpoints live.")
    parser.add_argument("--base-url", default="https://www.mangacopy.com", help="Configurable Base URL")
    parser.add_argument("--keyword", default="葬送的芙莉蓮", help="Search keyword")
    args = parser.parse_args()

    client = MangaCopyClient(base_url=args.base_url)
    print(f"Base URL    : {client.base_url}")
    print(f"API Base URL: {client.api_base_url}")
    print("=" * 64)

    # 1. Search
    print(f"[1/5] Searching '{args.keyword}' ...")
    results = client.search_manga(args.keyword, limit=5)
    print(f"  -> Found {len(results)} results.")
    if not results:
        print("  No results found.")
        sys.exit(1)
    target = results[0]
    pw = target["path_word"]
    print(f"  -> Selected: {target['name']} (path_word={pw})")
    print(f"     Cover  : {target.get('cover')}")
    time.sleep(0.5)

    # 2. Detail
    print(f"\n[2/5] Fetching detail for '{pw}' ...")
    group_key = "default"
    try:
        detail = client.get_manga_detail(pw)
        comic = detail["comic"]
        authors = ", ".join(a.get("name", "") for a in comic.get("author", []))
        tags = ", ".join(t.get("name", "") for t in comic.get("theme", []))
        groups = detail.get("groups") or {}
        if groups and "default" not in groups:
            group_key = next(iter(groups.keys()))
        print(f"  -> Title  : {comic.get('name')}")
        print(f"  -> Author : {authors}")
        print(f"  -> Status : {(comic.get('status') or {}).get('display')}")
        print(f"  -> Tags   : {tags}")
        print(f"  -> Groups : {list(groups.keys())}")
    except RuntimeError as e:
        print(f"  [!] Detail API notice: {e}")
        print("  -> Testing Web AES chapter endpoint fallback next...")
    time.sleep(0.5)

    # 3. Chapters
    print(f"\n[3/5] Fetching chapter list for '{pw}' (group={group_key}) ...")
    chapters, ch_method = client.get_chapter_list(pw, group_key=group_key)
    print(f"  -> Method : {ch_method}")
    print(f"  -> Count  : {len(chapters)} chapters fetched")
    if not chapters:
        print("  [!] 0 chapters returned. If your IP recently hit code 210 cooldown, wait ~1 hour or retry from mobile network.")
        # Still verify cover image hotlink behavior so user sees image verification works!
        if target.get("cover"):
            print("\n[Cover Image Hotlink Verification]")
            cov_check = client.verify_image_url(target["cover"])
            print(f"  -> With UA+Referer   : {cov_check['with_headers']}")
            print(f"  -> Without headers   : HTTP {cov_check['without_headers_status']}")
        sys.exit(2)

    ch0 = chapters[0]
    print(f"  -> First  : {ch0.get('name')} (uuid={ch0.get('uuid')})")
    print(f"  -> Latest : {chapters[-1].get('name')}")
    time.sleep(0.5)

    # 4. Page Images
    print(f"\n[4/5] Fetching page images for '{ch0.get('name')}' ...")
    urls, page_method = client.get_page_images(pw, ch0["uuid"])
    print(f"  -> Method : {page_method}")
    print(f"  -> Pages  : {len(urls)} image URLs extracted")
    for idx, url in enumerate(urls[:3], start=1):
        print(f"     Page {idx}: {url}")
    time.sleep(0.5)

    # 5. Hotlink & Image Download Verification
    print("\n[5/5] Verifying Page 1 image download & Hotlink Protection ...")
    check = client.verify_image_url(urls[0])
    print(f"  -> With Mobile UA + Referer : {check['with_headers']}")
    print(f"  -> Without Headers          : HTTP {check['without_headers_status']}")

    if check["with_headers"]["status"] == 200 and check["with_headers"]["is_valid_image"]:
        print("\n[PASS] End-to-end verification succeeded!")
    else:
        print("\n[FAIL] Image download verification failed.")
        sys.exit(1)


if __name__ == "__main__":
    main()
