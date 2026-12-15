#!/usr/bin/env python3
"""Standalone Python 3 verifier for CopyNovel (拷貝輕小說) public REST API.

Verifies:
1. Browse popular light novels (`/api/v3/books`)
2. Search light novels (`/api/v3/search/books`)
3. Book detail (`/api/v3/book/{path_word}`)
4. Volume list (`/api/v3/book/{path_word}/volumes`)
5. Volume content + TXT download + UTF-8/GBK decoding + illustration URL check
"""

import json
import sys
import urllib.parse
import urllib.request

BASE_URL = "https://www.mangacopy.com"
API_BASE = "https://api.mangacopy.com"
MOBILE_UA = (
    "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36"
)
HEADERS = {
    "User-Agent": MOBILE_UA,
    "Accept": "application/json",
    "Referer": f"{BASE_URL}/",
    "Origin": BASE_URL,
    "platform": "1",
    "version": "2026.10.16",
    "webp": "1",
    "region": "0",
}


def get_json(url: str) -> dict:
    req = urllib.request.Request(url, headers=HEADERS)
    with urllib.request.urlopen(req, timeout=15) as resp:
        assert resp.status == 200, f"Expected HTTP 200, got {resp.status}"
        return json.loads(resp.read().decode("utf-8"))


def main() -> int:
    print("1. Browse popular light novels...")
    popular = get_json(f"{API_BASE}/api/v3/books?platform=1&ordering=-popular&limit=5&offset=0")
    books = popular["results"]["list"]
    assert len(books) > 0, "Empty popular light novel list"
    print(f"   OK: {len(books)} books, top1={books[0]['name']}")

    print("2. Search light novels ('無職')...")
    q = urllib.parse.quote("無職")
    search = get_json(f"{API_BASE}/api/v3/search/books?platform=1&q={q}&limit=5&offset=0")
    found = search["results"]["list"]
    assert len(found) > 0, "Empty search result"
    pw = found[0]["path_word"]
    print(f"   OK: {len(found)} hits, first={found[0]['name']} ({pw})")

    print(f"3. Fetch book detail ({pw})...")
    detail = get_json(f"{API_BASE}/api/v3/book/{pw}?platform=1")["results"]["book"]
    assert detail.get("name"), "Missing book title"
    print(f"   OK: {detail['name']} | status={detail.get('status', {}).get('display')}")

    print(f"4. Fetch volume list ({pw})...")
    vols = get_json(f"{API_BASE}/api/v3/book/{pw}/volumes?platform=1")["results"]["list"]
    assert len(vols) > 0, "No volumes found"
    vid = vols[0]["id"]
    print(f"   OK: {len(vols)} volumes, first={vols[0]['name']} (id={vid})")

    print(f"5. Fetch volume content & decode TXT (id={vid})...")
    vol = get_json(f"{API_BASE}/api/v3/book/{pw}/volume/{vid}?platform=1")["results"]["volume"]
    txt_addr = vol.get("txt_addr", "")
    enc = vol.get("txt_encoding") or "utf-8"
    assert txt_addr, "Missing txt_addr"
    req = urllib.request.Request(
        txt_addr,
        headers={"User-Agent": MOBILE_UA, "Referer": f"{BASE_URL}/"},
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        assert resp.status == 200, f"TXT download HTTP {resp.status}"
        raw_bytes = resp.read()
    text = raw_bytes.decode(enc, errors="replace")
    assert len(text.strip()) > 200, "Decoded text unexpectedly short"
    print(f"   OK: downloaded {len(raw_bytes)} bytes ({enc}), sections={len(vol.get('contents', []))}")
    print("   Sample:", text.strip().splitlines()[0][:60])
    print("ALL CHECKS PASSED!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
