#!/usr/bin/env python3
"""
Standalone zero-dependency Python 3 verification script for MangaDexSource.
Uses ONLY the Python standard library (no `pip install` or Flutter SDK needed).

Verifies:
  1. Search manga (`GET /manga` prioritizing `zh-hk` & `zh` translations)
  2. Fetch comic detail (`GET /manga/{id}` with localized zh-hk/zh title, author, status, tags, cover)
  3. Fetch Chinese chapter feed (`GET /manga/{id}/feed`, deduplicated preferring `zh-hk` > `zh`, sorted ascending)
  4. Fetch Chapter 1 page images (`GET /at-home/server/{chapterId}`)
  5. Download & verify Cover image and Page 1 image (HTTP 200 + valid image magic bytes)

Usage:
  python tools/verify_mangadex.py
  python tools/verify_mangadex.py --keyword "One Punch-Man"
  python tools/verify_mangadex.py --keyword "Chainsaw Man" --data-saver
"""

import argparse
import json
import sys
import urllib.parse
import urllib.request

DEFAULT_BASE_URL = "https://api.mangadex.org"
UPLOADS_HOST = "https://uploads.mangadex.org"
USER_AGENT = "MinimalMangaReader/0.1 (personal-use)"
CHINESE_LANGS = ("zh-hk", "zh")


class MangaDexClient:
    def __init__(self, base_url: str = DEFAULT_BASE_URL, data_saver: bool = False):
        self.base_url = base_url.rstrip("/")
        self.data_saver = data_saver

    @property
    def headers(self) -> dict:
        return {"User-Agent": USER_AGENT, "Accept": "application/json"}

    def _get_json(self, path: str, params=None) -> dict:
        url = f"{self.base_url}{path}"
        if params:
            url = f"{url}?{urllib.parse.urlencode(params, doseq=True)}"
        req = urllib.request.Request(url, headers=self.headers)
        with urllib.request.urlopen(req, timeout=15) as r:
            return json.loads(r.read().decode("utf-8"))

    @staticmethod
    def pick_localized_title(attrs: dict) -> str:
        title_map = {k.lower(): v.strip() for k, v in (attrs.get("title") or {}).items() if v}
        alt_list = [
            {k.lower(): v.strip() for k, v in item.items() if v}
            for item in (attrs.get("altTitles") or [])
            if isinstance(item, dict)
        ]
        for lang in ("zh-hk", "zh"):
            if title_map.get(lang):
                return title_map[lang]
            for alt in alt_list:
                if alt.get(lang):
                    return alt[lang]
        for lang in ("en", "ja-ro", "ja"):
            if title_map.get(lang):
                return title_map[lang]
        return next(iter(title_map.values()), "未命名漫畫")

    @staticmethod
    def build_cover_url(manga_id: str, relationships: list) -> str:
        for rel in relationships or []:
            if rel.get("type") == "cover_art":
                fn = (rel.get("attributes") or {}).get("fileName")
                if fn:
                    return f"{UPLOADS_HOST}/covers/{manga_id}/{fn}.512.jpg"
        return ""

    @staticmethod
    def extract_authors(relationships: list) -> list[str]:
        names = []
        for rel in relationships or []:
            if rel.get("type") in ("author", "artist"):
                name = ((rel.get("attributes") or {}).get("name") or "").strip()
                if name and name not in names:
                    names.append(name)
        return names

    def search_manga(self, keyword: str = "", limit: int = 5) -> list[dict]:
        def _query(chinese_only: bool) -> list[dict]:
            params = [
                ("limit", str(limit)),
                ("offset", "0"),
                ("includes[]", "cover_art"),
                ("includes[]", "author"),
                ("includes[]", "artist"),
                ("contentRating[]", "safe"),
                ("contentRating[]", "suggestive"),
            ]
            if chinese_only:
                for lang in CHINESE_LANGS:
                    params.append(("availableTranslatedLanguage[]", lang))
            if keyword.strip():
                params.append(("title", keyword.strip()))
                params.append(("order[relevance]", "desc"))
            else:
                params.append(("order[followedCount]", "desc"))
            return self._get_json("/manga", params).get("data", [])

        items = _query(chinese_only=True)
        if not items and keyword.strip():
            items = _query(chinese_only=False)
        return items

    def get_manga_detail(self, manga_id: str) -> dict:
        return self._get_json(
            f"/manga/{manga_id}",
            [("includes[]", "cover_art"), ("includes[]", "author"), ("includes[]", "artist")],
        )["data"]

    @staticmethod
    def _lang_priority(lang: str) -> int:
        return {"zh-hk": 0, "zh": 1, "en": 2}.get(lang.lower(), 3)

    def get_chapter_list(self, manga_id: str) -> list[dict]:
        def _fetch(langs) -> list[dict]:
            params = [
                ("order[volume]", "asc"),
                ("order[chapter]", "asc"),
                ("limit", "500"),
                ("offset", "0"),
                ("includeEmptyPages", "0"),
                ("includeExternalUrl", "0"),
            ]
            for lang in langs:
                params.append(("translatedLanguage[]", lang))
            return self._get_json(f"/manga/{manga_id}/feed", params).get("data", [])

        raw = _fetch(CHINESE_LANGS)
        if not raw:
            raw = _fetch(())

        by_key = {}
        for item in raw:
            attrs = item.get("attributes") or {}
            if (attrs.get("pages") or 0) <= 0 or attrs.get("externalUrl"):
                continue
            ch_num = (attrs.get("chapter") or "").strip()
            lang = (attrs.get("translatedLanguage") or "").lower()
            key = f"ch:{ch_num}" if ch_num else f"id:{item['id']}"
            existing = by_key.get(key)
            if existing is None:
                by_key[key] = item
            else:
                ex_lang = ((existing.get("attributes") or {}).get("translatedLanguage") or "").lower()
                if self._lang_priority(lang) < self._lang_priority(ex_lang):
                    by_key[key] = item

        selected = list(by_key.values())

        def _sort_key(it):
            a = it.get("attributes") or {}
            try:
                return (0, float(a.get("chapter")), a.get("publishAt") or "")
            except (TypeError, ValueError):
                return (1, 0.0, a.get("publishAt") or "")

        selected.sort(key=_sort_key)
        return selected

    def get_page_images(self, chapter_id: str) -> list[str]:
        ah = self._get_json(f"/at-home/server/{chapter_id}")
        base = ah["baseUrl"]
        ch = ah["chapter"]
        ch_hash = ch["hash"]
        folder = "data-saver" if self.data_saver else "data"
        files = ch.get("dataSaver" if self.data_saver else "data") or ch.get("data") or []
        return [f"{base}/{folder}/{ch_hash}/{fn}" for fn in files]

    @staticmethod
    def verify_image(url: str) -> dict:
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=15) as r:
            magic = r.read(16)
            valid = (
                magic.startswith(b"\x89PNG")
                or magic.startswith(b"\xff\xd8")
                or magic.startswith(b"RIFF")
                or magic.startswith(b"GIF8")
            )
            return {
                "status": r.status,
                "content_type": r.headers.get("Content-Type"),
                "content_length": r.headers.get("Content-Length"),
                "is_valid_image": valid,
            }


def main():
    parser = argparse.ArgumentParser(description="Verify MangaDexSource official REST API live.")
    parser.add_argument("--base-url", default=DEFAULT_BASE_URL, help="Configurable MangaDex API Base URL")
    parser.add_argument("--keyword", default="One Punch-Man", help="Search keyword (empty = popular Chinese manga)")
    parser.add_argument("--data-saver", action="store_true", help="Use data-saver compressed images")
    args = parser.parse_args()

    client = MangaDexClient(base_url=args.base_url, data_saver=args.data_saver)
    print(f"MangaDex API Base URL : {client.base_url}")
    print("=" * 64)

    # 1. Search
    print(f"[1/5] Searching '{args.keyword or '(popular zh-hk/zh)'}' ...")
    items = client.search_manga(args.keyword, limit=5)
    print(f"  -> Found {len(items)} results.")
    if not items:
        print("  [FAIL] No manga found.")
        sys.exit(1)

    target = items[0]
    manga_id = target["id"]
    title = client.pick_localized_title(target["attributes"])
    cover_url = client.build_cover_url(manga_id, target.get("relationships", []))
    print(f"  -> Selected : {title} (id={manga_id})")
    print(f"     Cover    : {cover_url}")

    # 2. Detail
    print(f"\n[2/5] Fetching detail for {manga_id} ...")
    detail = client.get_manga_detail(manga_id)
    attrs = detail["attributes"]
    authors = ", ".join(client.extract_authors(detail.get("relationships", [])))
    tags = [
        (t["attributes"]["name"].get("zh-hk") or t["attributes"]["name"].get("zh") or t["attributes"]["name"].get("en") or "")
        for t in (attrs.get("tags") or [])[:5]
    ]
    print(f"  -> Title  : {client.pick_localized_title(attrs)}")
    print(f"  -> Author : {authors or '未知作者'}")
    print(f"  -> Status : {attrs.get('status')}")
    print(f"  -> Tags   : {', '.join(t for t in tags if t)}")

    # 3. Chapters (zh-hk > zh deduplicated & sorted)
    print("\n[3/5] Fetching Chinese chapters (zh-hk > zh) ...")
    chapters = client.get_chapter_list(manga_id)
    print(f"  -> Deduplicated readable chapters: {len(chapters)}")
    if not chapters:
        print("  [FAIL] No readable chapters returned.")
        sys.exit(1)

    ch0 = chapters[0]
    ch0_a = ch0["attributes"]
    ch_last_a = chapters[-1]["attributes"]
    print(f"  -> First  : 第 {ch0_a.get('chapter')} 話 [{ch0_a.get('translatedLanguage')}] ({ch0_a.get('pages')}p, id={ch0['id']})")
    print(f"  -> Latest : 第 {ch_last_a.get('chapter')} 話 [{ch_last_a.get('translatedLanguage')}]")

    # 4. At-Home Page Images
    print(f"\n[4/5] Fetching page images via /at-home/server/{ch0['id']} ...")
    urls = client.get_page_images(ch0["id"])
    print(f"  -> Extracted {len(urls)} page URLs:")
    for idx, u in enumerate(urls[:3], start=1):
        print(f"     Page {idx}: {u}")
    if not urls:
        print("  [FAIL] No page URLs returned.")
        sys.exit(1)

    # 5. Image Download Verification
    print("\n[5/5] Verifying Cover & Page 1 HTTP 200 image downloads ...")
    page1_res = client.verify_image(urls[0])
    print(f"  -> Page 1 : {page1_res}")
    if cover_url:
        cover_res = client.verify_image(cover_url)
        print(f"  -> Cover  : {cover_res}")

    if page1_res["status"] == 200 and page1_res["is_valid_image"]:
        print("\n[PASS] MangaDex end-to-end verification succeeded!")
    else:
        print("\n[FAIL] Page 1 image verification failed.")
        sys.exit(1)


if __name__ == "__main__":
    main()
