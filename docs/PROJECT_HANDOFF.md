# Minimal Manga Reader — 專案交接與開發脈絡文件（PROJECT HANDOFF）

> **給另一部電腦上的 Antigravity Agent**：請先完整閱讀本文件再進行修改。這份文件濃縮了本專案的所有架構決策、資料源協定、已知避雷點、Samsung Galaxy Z Fold 6 專屬優化與本機／雲端 APK 編譯方式。

---

## 1. 專案定位與目標裝置
- **用途**：個人專屬跨平台極簡漫畫閱讀器（Flutter / Dart 3），主要編譯為 Android APK 安裝於個人手機使用。
- **主力目標裝置**：**Samsung Galaxy Z Fold 6**（摺疊外螢幕單手閱讀 ＋ 展開大螢幕 4:3 條漫與日漫雙頁跨頁閱讀）。
- **核心設計原則**：
  - **Source Adapter Pattern**：所有 UI、書架、下載與歷史紀錄皆透過 `MangaSource` 抽象介面與 `SourceRegistry` 運作，不與特定網站耦合。
  - **零 code-gen 依賴**：Hive 全部採用 JSON 字串儲存（無 `build_runner` / `.g.dart` 煩惱）；AES-128-CBC、LZString Base64、Dean Edwards Packer 與 1,313 字繁簡轉換表皆採**純 Dart 零外部依賴實作**。
  - **安全與合規原則**：絕不實作任何反機器人驗證／Proof-of-Work／CAPTCHA 繞過或背景隱形 WebView 自動等待驗證；設有前端驗證閘道的網站改以「可見互動式內建瀏覽器（`WebBrowserScreen`）」由使用者自行瀏覽，再手動點擊「提取本頁圖片閱讀」轉入原生閱讀器。

---

## 2. 已完成的完整功能清單

### A. 多來源架構與資料來源（`lib/sources/`）
- `SourceRegistry`（[source_registry.dart](../lib/sources/source_registry.dart)）同時管理漫畫來源與輕小說來源（透過 `MangaSource.isNovelSource` 與 `AppContentMode` 自動切換），每個來源各自獨立保存 `Base URL` 於 `ReaderSettings.sourceBaseUrls`（切換來源互不覆蓋），書架、詳情、閱讀器與下拉檢查更新皆自動依作品的 `sourceId` 路由：
  1. **拷貝漫畫（`mangacopy`，預設來源）** — [mangacopy_source.dart](../lib/sources/mangacopy_source.dart)
     - 網域自動映射：`www.mangacopy.com` → `api.mangacopy.com`（`Referer` 維持 `https://www.mangacopy.com/`）。
     - 雙重提取：H5 REST API（`platform=1`, `version=2026.10.16`，含 `ordered[words[i]] = contents[i]` 頁序還原）＋ 桌面網頁版動態 AES-128-CBC 解密（動態讀取 `ccz`/`cct` 與 `#dnt`，[aes_cbc_helper.dart](../lib/core/crypto/aes_cbc_helper.dart)）。
     - **重要避雷**：切勿使用 `platform=3`，會觸發伺服器 `code: 210` 針對 IP 限制 1 小時；書架批次檢查更新已內建 450ms 間隔節流。
     - 支援原生排序（人氣最高、最新更新）與 12 種主題分類瀏覽。
  2. **MangaDex（`mangadex`，官方公開 REST API）** — [mangadex_source.dart](../lib/sources/mangadex_source.dart)
     - 端點：`https://api.mangadex.org`（無驗證閘道）。
     - **重要避雷**：MangaDex v5 語言代碼僅接受 `zh-hk`（繁中）與 `zh`（簡中），傳入 `zh-hans` 會回傳 HTTP 400。
     - 跨 `title` 與 `altTitles` 優先挑選繁中標題；章節列表去重時同話優先保留 `zh-hk` 並依話數數值排序；圖片透過 `/at-home/server/{chapterId}` 載入。
     - 支援原生排序（人氣最高、最新更新、最高評分、最新上架）與官方 Tag UUID 分類篩選。
  3. **漫畫櫃（`manhuagui`）** — [manhuagui_source.dart](../lib/sources/manhuagui_source.dart)
     - 預設 `https://www.manhuagui.com`（可改 `https://tw.manhuagui.com`）。
     - 純 Dart LZString Base64 ＋ Dean Edwards Packer 解包（[lz_string_helper.dart](../lib/core/crypto/lz_string_helper.dart)），同時支援 `#__VIEWSTATE` 壓縮章節與 `SMH.imgData(...)` 圖片還原。
     - **重要避雷**：章節列表中每個 `<ul>` 內部為倒序（60→1、144→61），須逐一反轉每個 `<ul>` 還原正序；`i.hamreus.com` 圖片必須帶 `Referer: <baseUrl>/` 否則 HTTP 403；路徑中的中文目錄須分段 Percent-Encoding。
     - 支援原生 `/list/{genre}/{sort}_p{page}.html` 排序與分類瀏覽。
  4. **漫畫人（`manhuaren`）** — [manhuaren_source.dart](../lib/sources/manhuaren_source.dart)
     - 預設 `https://www.manhuaren.com`（免 WebView、免 CAPTCHA 繞過）。
     - 目錄瀏覽使用 `POST /dm5.ashx`（`action=getclasscomics`），支援原生排序（人氣最高 `10`、最新更新 `2`、最新上架 `18`）與分類／狀態篩選（`tagid`／`status`）；搜尋優先使用 `POST /pagerdata.ashx`（`t=7`）JSON 分頁並內建 HTML `/search` 備援（封面優先取直式 `BigPic`）。
     - 章節頁透過 [lz_string_helper.dart](../lib/core/crypto/lz_string_helper.dart) 的 `extractAllPackedScripts()` 解包 Dean Edwards Packer `eval(...)` 取得 `var newImgs=[...]`；所有 `*.cdndm5.com` 封面與漫畫圖皆帶 `Referer: <baseUrl>/`。
     - **重要避雷**：詳情頁包含多個倒序章節分頁（`detail-list-select-1` 連載、`-2` 卷／單行本、`-3` 番外，且舊章節以 `display:none` 隱藏於 DOM），需解析全部 `<ul>` 並逐一反轉還原正序；部分受版權限制作品（如《葬送的芙莉蓮》）站方會導向「第三方搜索引擎－搜漫」，已於程式內偵測並顯示友善切換來源提示。
  5. **測試來源（`mock`）** — [mock_manga_source.dart](../lib/sources/mock_manga_source.dart)，供離線介面測試與單元測試使用。
  6. **拷貝輕小說（`copynovel`，輕小說預設來源）** — [copynovel_source.dart](../lib/sources/copynovel_source.dart)
     - 透過公開 H5 REST API（`/api/v3/books`、`/api/v3/search/books`、`/api/v3/book/{pw}`、`/volumes`、`/volume/{id}`）提供輕小說搜尋、分類瀏覽、卷次目錄、UTF-8／GBK 自動解碼正文（使用 `fast_gbk`）與卷內插圖載入。
     - **關於輕小說文庫（Wenku8）**：`www.wenku8.net`／`www.wenku8.cc` 設有 Cloudflare `Just a moment...` 驗證閘道（HTTP 403），`app.wenku8.com` 存在 SSL 憑證網域不符，依合規原則不做任何繞過或關閉憑證驗證；改於「輕小說模式」搜尋頁與內建瀏覽器預設書籤提供一鍵開啟 `https://www.wenku8.net`，由使用者於可見瀏覽器自行瀏覽後，點擊右下角「提取本頁文字閱讀」轉入原生 `NovelReaderScreen`。
  7. **測試輕小說（`mock_novel`）** — [mock_novel_source.dart](../lib/sources/mock_novel_source.dart)，供輕小說模式離線驗證與單元測試使用。

### B. 搜尋、書架、歷史、下載與閱讀器功能
- **繁簡共用搜尋**：[chinese_converter.dart](../lib/core/text/chinese_converter.dart)（1,313 組繁簡對應）搭配 [search_provider.dart](../lib/providers/search_provider.dart) 平行查詢（`Future.wait`＋15 秒逾時保護），輸入繁體可直接搜到簡體書名並自動去重，支援無限捲動分頁。
- **書架與搜尋檢視／排序**：支援小圖示／中圖示／詳細資料（Z Fold 6 寬度 ≥ 600dp 自動增加欄數）；書架支援最近閱讀、最新更新、加入書架時間、書名排序與來源／有更新篩選列。
- **章節列表多欄設定**：[manga_detail_screen.dart](../lib/ui/screens/manga_detail_screen.dart) 支援切換 1 欄詳細列表或每行顯示 2／3／4／5 個章節，並支援批次勾選下載與單話下載。
- **離線章節下載快取**：[download_service.dart](../lib/services/download_service.dart) ＋ [download_provider.dart](../lib/providers/download_provider.dart)，圖片帶防盜鏈標頭存於 App 文件目錄，閱讀器離線優先讀取。
- **Z Fold 6 專屬閱讀器體驗（[reader_screen.dart](../lib/ui/screens/reader_screen.dart)）**：
  - 條漫畫面比例：滿版 / **4:3 比例** / 9:16 比例 / 自訂寬度滑桿（45%～100%）。
  - 條漫自動捲動（慢／中／快三段速度，輕觸螢幕自動暫停）；條漫模式改為僅單點畫面中央（寬高各 30%～70%）才喚出控制列，避免捲動或握持邊緣誤觸。
  - 日漫雙頁跨頁模式（支援 RTL 右至左順序，適合 Z Fold 6 展開大螢幕）。
  - 底部沉浸式工具列將**光暗度置於頁數條上方**，且兩條拉桿皆可透過光暗度列上的獨立按鈕各自切換顯示／隱藏（設定持久化於 `ReaderSettings.showBrightnessBar`／`showPageBar`），並保留夜間軟體亮度遮罩、圖片快取與預載入下 3 頁。
- **獨立閱讀歷史**：[history_screen.dart](../lib/ui/screens/history_screen.dart) 獨立紀錄所有已讀漫畫（含未收藏），清除歷史不影響書架收藏。
- **輕小說模式與專屬閱讀器（[novel_reader_screen.dart](../lib/ui/screens/novel_reader_screen.dart)）**：
  - 書架頁 AppBar 內建一鍵切換按鈕（「輕小說」／「切回漫畫」），切換後**書架、閱讀歷史、搜尋來源與網頁模式**同步切換為輕小說專用模式（漫畫與輕小說收藏及歷史透過 `Manga.isNovel` 完全隔離，相容既有 Hive 舊資料）。
  - 專屬輕小說閱讀器支援字體大小（14–28）、行距（1.4–2.2）、四種閱讀底色主題（深色／護眼米黃／淺色／護眼綠）、Z Fold 6 居中排版（最大寬度 720dp）、本卷分節目錄＋全書卷次目錄抽屜、插圖渲染與軟體亮度遮罩。
- **可見互動式內建瀏覽器（WebView 閱讀模式）**：[web_browser_screen.dart](../lib/ui/screens/web_browser_screen.dart) ＋ [web_image_extractor.dart](../lib/core/web/web_image_extractor.dart)，支援網址列、上下頁、重整、手動切換懸浮廣告 CSS 過濾、Hive 網頁書籤（預設含包子漫畫與輕小說文庫 Wenku8），以及右下角「提取本頁圖片閱讀」／「提取本頁文字閱讀」一鍵轉入原生閱讀器。
- **書架與設定 JSON 一鍵備份／還原**：位於 [settings_screen.dart](../lib/ui/screens/settings_screen.dart) 底部（透過剪貼簿匯出／匯入）。

---

## 3. 已修正的關鍵問題（切勿退化）
1. **不可變空清單導致搜尋轉圈卡死**：`HiveLocalStorageService.loadSearchHistory()` 與 `loadWebBookmarks()` 必須回傳可變清單（`<String>[]` / `<WebBookmark>[]`），不可回傳 `const []`，且 `SearchProvider` / `WebBookmarkProvider` 初始化時一律 `List.from(...)` 並將歷史寫入包在 `try / finally` 內。
2. **Android Release Lint 與 JDK 17 相容性**：`android/build.gradle.kts` 與 `android/app/build.gradle.kts` 已關閉 `lintVital`（避免 `webview_flutter_android` 在 JDK 17 下因 `List.removeLast()` 報錯；GitHub Actions 則直接使用 JDK 21）。
3. **Android Manifest 與 SDK**：`android/app/src/main/AndroidManifest.xml` 已包含 `INTERNET` 權限、`android:usesCleartextTraffic="true"` 與 `android:label="極簡漫畫"`；`minSdk = maxOf(flutter.minSdkVersion, 21)`。
4. **漫畫櫃分頁限流與拷貝封面載入穩定性**：
   - `ManhuaguiSource._getHtml()` 已加入 350ms 最低請求間隔、503／逾時自動退避重試，以及 `www.manhuagui.com` ↔ `tw.manhuagui.com` 鏡像自動備援；`SearchProvider` 搜尋逾時放寬至 25 秒，分頁失敗列亦會顯示簡要錯誤原因。
   - `MangaCoverImage` 已加入自動 `Dio` 位元組備援重試（使用 `Connection: close` 避免 `s*.mangafunb.fun` 長連線中斷與 `Content-Type: binary/octet-stream` 問題，失敗時自動嘗試無 Referer 備援與記憶體 LRU 快取，並支援點擊死圖手動重試）。

---

## 4. 測試與 APK 編譯方式

### 驗證測試
```bash
flutter test
```
另有免 Flutter SDK 的四支 Python 3 獨立連線驗證腳本：
- `python tools/verify_mangacopy.py --keyword "葬送的芙莉蓮"`
- `python tools/verify_mangadex.py --keyword "One Punch-Man"`
- `python tools/verify_manhuagui.py --keyword "一拳超人"`
- `python tools/verify_manhuaren.py --keyword "一拳超人"`
- `python tools/verify_copynovel.py`

### 編譯 Android APK
- **雲端自動編譯（最省事）**：推送到 `main` 分支即自動觸發 [.github/workflows/build-android-apk.yml](../.github/workflows/build-android-apk.yml)，約 3～4 分鐘可從 Actions Artifacts 下載 `minimal-manga-reader-arm64-v8a.apk`（Z Fold 6 推薦）與通用版 APK。
- **本機編譯**：執行 `scripts/build_android_apk.ps1 -SplitPerAbi`（或參考 `docs/ANDROID_BUILD_CHECKLIST.md`）。

---

## 5. 換電腦繼續開發的標準流程
1. 在另一部電腦用 GitHub Desktop（或 `git clone`）拉下本 Private Repo。
2. 在 Antigravity 左側 **Projects** 開啟本資料夾，點擊 **New Conversation**。
3. 輸入 `@docs/PROJECT_HANDOFF.md 請先閱讀交接文件，接下來我想更新...` 即可無縫續接！
4. 每次完成新功能並 push 前，請一併更新本交接文件。
