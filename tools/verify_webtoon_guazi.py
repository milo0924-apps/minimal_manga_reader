#!/usr/bin/env python3
"""Live end-to-end verifier for LINE WEBTOON (zh-hant) and 瓜子漫畫 (Guazi Manga).

Uses Python 3 standard library only (zero external dependencies).
"""

import json
import re
import sys
import urllib.parse
import urllib.request

UA_PC = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
)
UA_MOB = (
    "Mozilla/5.0 (Linux; Android 14; SM-F9560) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"
)


def fetch(url: str, *, referer: str, ua: str = UA_PC, cookie: str = "") -> tuple[int, str, bytes]:
    headers = {
        "User-Agent": ua,
        "Referer": referer,
        "Accept-Language": "zh-TW,zh;q=0.9,en;q=0.8",
    }
    if cookie:
        headers["Cookie"] = cookie
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=20) as resp:
        return resp.status, resp.headers.get("Content-Type", ""), resp.read()


def verify_line_webtoon() -> None:
    print("=== [1/2] Verifying LINE WEBTOON (zh-hant) ===")
    base = "https://www.webtoons.com"
    cookie = "needGDPR=false; needCCPA=false; needCOPPA=false; locale=zh-hant"

    # 1. Trending ranking
    st, _, raw = fetch(f"{base}/zh-hant/ranking/trending", referer=f"{base}/zh-hant/", cookie=cookie)
    tids = list(dict.fromkeys(re.findall(r"title_no=(\d+)", raw.decode("utf-8", "replace"))))
    print(f"  Ranking trending -> HTTP {st}, titles={len(tids)}")
    assert st == 200 and len(tids) >= 10, "LINE WEBTOON ranking failed"

    # 2. Search
    q = urllib.parse.urlencode({"keyword": "全知", "page": 1})
    sst, _, sraw = fetch(f"{base}/zh-hant/search?{q}", referer=f"{base}/zh-hant/", cookie=cookie)
    stids = list(dict.fromkeys(re.findall(r"title_no=(\d+)", sraw.decode("utf-8", "replace"))))
    print(f"  Search '全知' -> HTTP {sst}, titles={len(stids)}, sample={stids[:3]}")
    assert sst == 200 and "2089" in stids, "LINE WEBTOON search missing 2089"

    # 3. Fast mobile episodes API
    est, _, eraw = fetch(
        "https://m.webtoons.com/api/v1/webtoon/2089/episodes?pageSize=500",
        referer="https://m.webtoons.com/",
        ua=UA_MOB,
    )
    ep_data = json.loads(eraw.decode("utf-8"))
    ep_list = ep_data.get("result", {}).get("episodeList", [])
    print(f"  Episodes API (title_no=2089) -> HTTP {est}, episodes={len(ep_list)}")
    assert est == 200 and len(ep_list) > 50, "LINE WEBTOON episodes API failed"

    # 4. Viewer page images + CDN HTTP 200
    viewer_link = ep_list[-1]["viewerLink"]
    viewer_url = viewer_link if viewer_link.startswith("http") else f"{base}{viewer_link}"
    vst, _, vraw = fetch(viewer_url, referer=f"{base}/zh-hant/", cookie=cookie)
    vhtml = vraw.decode("utf-8", "replace")
    imgs = re.findall(r'<img[^>]*class="[^"]*_images[^"]*"[^>]*data-url="([^"]+)"', vhtml, re.I)
    print(f"  Viewer ({viewer_url}) -> HTTP {vst}, images={len(imgs)}")
    assert vst == 200 and len(imgs) > 10, "LINE WEBTOON viewer extracted too few images"

    ist, itype, ibytes = fetch(imgs[0].replace("&amp;", "&"), referer=f"{base}/")
    print(f"  Page 1 CDN -> HTTP {ist}, {itype}, {len(ibytes)} bytes")
    assert ist == 200 and len(ibytes) > 1000, "LINE WEBTOON image CDN failed"


def verify_guazi() -> None:
    print("\n=== [2/2] Verifying 瓜子漫畫 (www.guazimanhua.com) ===")
    base = "https://www.guazimanhua.com"

    # 1. Category browse
    st, _, raw = fetch(f"{base}/category.php?sort=hits", referer=f"{base}/", ua=UA_MOB)
    html = raw.decode("utf-8", "replace")
    cids = list(dict.fromkeys(re.findall(r"comic\.php\?id=(\d+)", html)))
    print(f"  Browse category sort=hits -> HTTP {st}, comics={len(cids)}")
    assert st == 200 and len(cids) >= 20, "Guazi browse failed"

    # 2. Search
    q = urllib.parse.urlencode({"keyword": "恋爱"})
    sst, _, sraw = fetch(f"{base}/category.php?{q}", referer=f"{base}/", ua=UA_MOB)
    scids = list(dict.fromkeys(re.findall(r"comic\.php\?id=(\d+)", sraw.decode("utf-8", "replace"))))
    print(f"  Search '恋爱' -> HTTP {sst}, comics={len(scids)}")
    assert sst == 200 and len(scids) >= 10, "Guazi search failed"

    # 3. Detail + JSON-LD chapters
    cid = cids[0]
    dst, _, draw = fetch(f"{base}/comic.php?id={cid}", referer=f"{base}/", ua=UA_MOB)
    dhtml = draw.decode("utf-8", "replace")
    ch_ids = list(dict.fromkeys(re.findall(r"chapter\.php\?id=(\d+)", dhtml)))
    print(f"  Detail comic id={cid} -> HTTP {dst}, chapter links={len(ch_ids)}")
    assert dst == 200 and len(ch_ids) > 0, "Guazi detail missing chapters"

    # 4. Reader page stream images + CDN HTTP 200
    ch_url = f"{base}/chapter.php?id={ch_ids[0]}"
    cst, _, craw = fetch(ch_url, referer=f"{base}/comic.php?id={cid}", ua=UA_MOB)
    chtml = craw.decode("utf-8", "replace")
    sec_m = re.search(r'<section[^>]*class="[^"]*comic-page-stream[^"]*"[^>]*>([\s\S]*?)</section>', chtml, re.I)
    scope = sec_m.group(1) if sec_m else chtml
    imgs = [
        u for u in re.findall(r'<img[^>]+(?:data-src|src)="([^"]+)"', scope, re.I)
        if "/cover/" not in u
    ]
    print(f"  Chapter id={ch_ids[0]} -> HTTP {cst}, reading images={len(imgs)}")
    assert cst == 200 and len(imgs) > 0, "Guazi chapter missing reading images"

    img_url = imgs[0] if imgs[0].startswith("http") else f"{base}/{imgs[0].lstrip('/')}"
    ist, itype, ibytes = fetch(img_url, referer=ch_url, ua=UA_MOB)
    print(f"  Page 1 CDN ({img_url}) -> HTTP {ist}, {itype}, {len(ibytes)} bytes")
    assert ist == 200 and len(ibytes) > 1000, "Guazi image CDN failed"


if __name__ == "__main__":
    try:
        verify_line_webtoon()
        verify_guazi()
        print("\nALL LINE WEBTOON & GUAZI MANGA LIVE CHECKS PASSED!")
    except Exception as exc:
        print(f"\nFAILED: {exc}", file=sys.stderr)
        sys.exit(1)
