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
  1. **拷貝漫畫（`mangacopy`；漫畫區預設順序為 `漫畫人 → 漫畫櫃 → 拷貝`）** — [mangacopy_source.dart](../lib/sources/mangacopy_source.dart)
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
  5. **測試來源（`mock`）** — [mock_manga_source.dart](../lib/sources/mock_manga_source.dart)，預設於搜尋與設定隱藏（`ReaderSettings.showMockSources = false`），僅於設定頁底部進階選單手動開啟或離線單元測試使用。
  6. **嗶哩輕小說（`bilinovel`，輕小說預設來源）** — [bilinovel_source.dart](../lib/sources/bilinovel_source.dart)
     - 預設 `https://www.bilinovel.com`（可切換 `https://www.linovelib.com`），支援人氣總榜、月點擊榜、最近更新、最新上架、推薦排行與全站書庫無限捲動分頁；支援分卷目錄（`/novel/{id}/catalog`）、純文字正文＋自動串接章節多分頁（`url_next` `_2.html`...）與卷內插圖。（站方 `/search` 設有圖片驗證碼，依合規原則不繞過，於搜尋時在熱門／最新榜內做本地繁簡比對，並建議關鍵字搜書改用 ESJ Zone 或拷貝輕小說。）
  7. **ESJ Zone（`esjzone`，繁體中文輕小說推薦來源）** — [esjzone_source.dart](../lib/sources/esjzone_source.dart)
     - 預設 `https://www.esjzone.cc`（可切換 `https://www.esjzone.one`），免驗證碼支援熱門點擊／最新更新／最多收藏／日輕翻譯／原創小說瀏覽、10 種繁中標籤分類與關鍵字搜尋（`/tags/{keyword}/{page}.html`），完整解析繁中章節與插圖。
  8. **無限輕小說（`8novel`）** — [novel8_source.dart](../lib/sources/novel8_source.dart) 與 **輕小說百科（`lnovel`）** — [lnovel_source.dart](../lib/sources/lnovel_source.dart)（`v1.5.6` 新增繁中輕小說來源）。
  9. **拷貝輕小說（`copynovel`）** — [copynovel_source.dart](../lib/sources/copynovel_source.dart)
     - 透過公開 H5 REST API（`/api/v3/books`、`/api/v3/search/books`、`/api/v3/book/{pw}`、`/volumes`、`/volume/{id}`）提供輕小說搜尋、分類瀏覽、卷次目錄、UTF-8／GBK 自動解碼正文（使用 `fast_gbk`）與卷內插圖載入。
  10. **測試輕小說（`mock_novel`）** — [mock_novel_source.dart](../lib/sources/mock_novel_source.dart)，預設隱藏，供輕小說模式離線驗證與單元測試使用。
  11. **nhentai（`nhentai`，暗黑漫預設來源）** — [nhentai_source.dart](../lib/sources/nhentai_source.dart)
      - 透過公開 JSON API v2（`/api/v2/galleries`、`/api/v2/search`、`/api/v2/galleries/{id}`）運作（注意舊版 `/api/galleries/*` 會回傳 403，必須使用 `/api/v2/`），封面圖床 `https://t3.nhentai.net/`、內頁原圖 `https://i3.nhentai.net/`。
      - 分類列將**「畫師（`artist`）」、「社團（`group`）」與「無修正（`uncensored`）」置頂**（索引 0～2），搜尋時自動轉換為 `artist:`／`group:`／`tag:uncensored`（輸入中文「無修正／无修正」亦自動對應英文 `tag:uncensored`），並支援直接輸入 5～8 位番號查找與 `[社團 (畫師)]` 標題解析；詳情頁（[manga_detail_screen.dart](../lib/ui/screens/manga_detail_screen.dart)）的畫師／社團名稱與標籤皆改為一鍵搜尋按鈕，點擊即以獨立搜尋頁直接查找同畫師／同社團作品（返回時保留原搜尋進度）。
  12. **紳士漫畫（`wnacg`，暗黑漫來源）** — [wnacg_source.dart](../lib/sources/wnacg_source.dart)
      - 預設 `https://www.wnacg.com`，同時相容行動版與桌面版 HTML 結構，自動正規化四斜線封面網址與轉義圖片陣列，並支援多話合集分頁。分類列將**「全部」置頂、其次「無修正」**（移除畫師／社團分類標籤，詳情頁仍保留一鍵畫師／社團搜尋）。
  13. **KLZ9 生肉（`klz9`，全日文生肉漫畫來源）** — [klz9_source.dart](../lib/sources/klz9_source.dart)
      - 預設使用免驗證官方鏡像 `https://jestful.net`（設定頁可切換 `https://klz9.com`／`https://weloma.art`），支援人氣／最新更新排序、15 種日漫分類、自動解開 Base64 高畫質封面網址、正序章節列表與內頁生肉圖。
  14. **禁漫天堂（`jmcomic`，暗黑漫來源）** — [jmcomic_source.dart](../lib/sources/jmcomic_source.dart) ＋ [jmcomic_descrambler.dart](../lib/core/crypto/jmcomic_descrambler.dart) ＋ [manga_page_image.dart](../lib/ui/widgets/manga_page_image.dart)
      - 預設使用免驗證官方分流 `https://18comic.ink`（設定頁可改 `https://18comic.vip` 等），支援直查 JM 番號、多話連載與單本詳情、登入限定作品提示，以及純 Dart RFC 1321 MD5 ＋ GPU `Canvas.drawImageRect` 即時解混淆還原切割圖片（Android 與 Flutter Web 皆 60 FPS 流暢無需 CPU 重編碼）。
  15. **動畫區直播來源（`v1.5.7` 升級，僅保留可直接內建播放影片之來源，已移除無法直播的動畫瘋／蜜柑計劃）**：
      - **GiriGiri 愛動漫（`girigiri`，動畫區預設來源）** — [girigiri_source.dart](../lib/sources/girigiri_source.dart)：對應 `https://ani.girigirilove.com`，串接官方公開 JSON API（`https://m3u8.girigirilove.com/api.php`），排序列提供**最新更新／人氣最高／評分最高／本季新番**（選取「本季新番」時自動於下方展開**全部新番＋週一新番 ～ 週日新番**條件式分類，透過 `App2/weekList` 載入，一般排序維持 15 種題材分類），並自動優先選擇**繁體中文字幕線路（`cht`）**直接取得免 Referer、支援 CORS 的 `.m3u8` 串流零跳轉播放。
      - **風車動漫（`dm530`）** — [dm530_source.dart](../lib/sources/dm530_source.dart)：解析 `/watch/{id}.html` 內的 `.m3u8` / `.mp4` 串流網址（無 Referer、支援 CORS）。
      - **Muse木棉花-HK（`musehk`）** — [musehk_source.dart](../lib/sources/musehk_source.dart)：擷取 `@MuseHK` 播放清單與集數 `videoId`，直接轉為純淨 YouTube 內嵌播放器（鎖定導覽不跳回 YouTube 網頁）。
      - **Ani-One 中文官方動畫（`anione`）** — [anione_source.dart](../lib/sources/anione_source.dart)：擷取 `https://www.youtube.com/@AniOneAnime/playlists` 播放清單與集數 `videoId`，共用純淨 YouTube 內嵌直播播放器。
      - **Anime1.ai 動畫（`anime1ai`）** — [anime1_ai_source.dart](../lib/sources/anime1_ai_source.dart)：對應 `https://anime1.ai`，透過公開 REST API（`/api/v1/series`、`/api/v1/update-calendar`、`/api/v1/series/{id}/episodes/{epId}/playback`）提供最新更新／人氣排行、今日更新、地區／狀態與 15 種題材分類篩選、繁簡搜尋，並直接解析免 Referer `.mp4` / `.m3u8` 串流零跳轉內建播放。

### B. 搜尋、書架、歷史、下載與閱讀器功能
- **繁簡共用搜尋**：[chinese_converter.dart](../lib/core/text/chinese_converter.dart)（1,313 組繁簡對應）搭配 [search_provider.dart](../lib/providers/search_provider.dart) 平行查詢（`Future.wait`＋15 秒逾時保護），輸入繁體可直接搜到簡體書名並自動去重，支援無限捲動分頁。
- **書架、歷史與搜尋檢視／排序**：三頁皆支援**小圖示／中圖示／大圖示／詳細資料**四種檢視（Z Fold 6 寬度 ≥ 600dp 自動增加欄數）；書架支援最近閱讀、最新更新、加入書架時間、書名排序與來源／有更新篩選列；搜尋頁採客製化 `PillChip`（徹底修正 Flutter Web 中文分類截斷問題）、向下滑動自動向上收合分類列，並於電腦／網頁版提供左右 `<` `>` 捲動箭頭按鈕與滑鼠拖曳捲動。
- **暗黑漫 18 禁初次確認與單話縮圖預覽**：首次點進「暗黑漫」會彈出 18 禁成人內容提醒（`ReaderSettings.acceptedDarkMangaWarning` 確認一次後即不再重複跳出）；設定頁已隱藏縮圖開關、單話暗黑漫詳情頁預設一律直接顯示頁面縮圖網格，並支援**小圖示／中圖示／大圖示**尺寸切換（`ReaderSettings.darkThumbnailSize`），點任一縮圖直跳該頁閱讀（詳情頁亦保留暫時切回話數按鈕）。
- **全模式雙指縮放**：條漫模式（`InteractiveViewer` ＋雙擊放大＋右下角還原比例按鈕）與日漫單頁／雙頁模式皆完整支援雙指放大縮小。
- **設定頁依重要性由上至下重排 ＋ 使用說明與教學頁（[user_guide_screen.dart](../lib/ui/screens/user_guide_screen.dart)）**：常用功能置頂（Google 雲端同步 → 使用說明與教學 → 閱讀體驗與顯示設定 → 外觀與輕小說排版 → 版本更新 → 意見回饋與免責聲明），低頻維護項目（空間清理、手動 JSON 備份、GitHub 進階設定、資料來源與網域設定）集中收合置底；內建圖文步驟教學 iOS Safari「加入主畫面」當成獨立 App 與網頁模式提取圖片用法。
- **章節列表多欄設定與「話／卷／番外」分類**：[manga_detail_screen.dart](../lib/ui/screens/manga_detail_screen.dart) ＋ [chapter_classifier.dart](../lib/core/chapters/chapter_classifier.dart) 自動將各來源章節（含拷貝漫畫多組 `default`/`tankobon`、漫畫櫃、漫畫人、輕小說等）分為「話／卷／番外／全部」獨立頁籤，預設優先顯示「話」以清晰辨識最新連載進度；同時支援 1 欄詳細列表或每行顯示 2～5 個章節與批次下載。
- **最後更新日期與 `NEW／新` 章節提示**：所有來源（含漫畫人、漫畫櫃、瓜子漫畫、拷貝漫畫等）皆擷取正規化最後更新日期（`Manga.lastUpdatedAt`／`ReadingProgress.latestChapterDate`），於書架、搜尋、詳情頁顯示；書架下拉更新（`checkForUpdates`）與詳情頁同步（`syncDetailMetadata`）皆**以網站真實章節／詳情更新日期為準**（不再將點擊檢查更新當天日期覆蓋到書架封面，且重整書架或點進詳情頁都會自動修復先前被寫歪的封面日期，並於雲端同步覆寫舊錯誤值）；書架上的 `新`／`NEW` 提示標籤已放大並加陰影以提升辨識度；下拉檢查更新會記錄具體新章節 ID（`ReadingProgress.newChapterIds`），並內建日期新鮮度防呆（`ReadingProgress.hasStaleUpdateDate`／`sanitizeStaleNewFlags()`）：若作品已知最後更新日期超過 30 天（如已完結舊作因補入歷史單行本導致話數變動），將自動清除殘留的 `NEW`／`新` 提示，避免多年舊作誤標「新」。
- **書架定期背景更新與系統彈出通知（`v1.5.34` 新增）**：
  - 延續 `v1.5.33` 平行依來源檢查書架更新與啟動自動重整，新增 [background_update_service.dart](../lib/services/background_update_service.dart)（條件匯入 `_io.dart` / `_web.dart` / `_stub.dart`）、[bookshelf_update_notification_formatter.dart](../lib/core/notifications/bookshelf_update_notification_formatter.dart) 與 [background_update_settings_card.dart](../lib/ui/widgets/background_update_settings_card.dart)。
  - **Android 原生背景排程（`v1.5.36` 穩定度大升級）**：使用 `androidx.work:work-runtime-ktx`（[BackgroundUpdateHelper.kt](../android/app/src/main/kotlin/com/example/minimal_manga_reader/BackgroundUpdateHelper.kt) ＋ [BookshelfUpdateWorker.kt](../android/app/src/main/kotlin/com/example/minimal_manga_reader/BookshelfUpdateWorker.kt) ＋ `MainActivity.kt` ＋ [proguard-rules.pro](../android/app/proguard-rules.pro) 保留 `RoomDatabase`／`WorkDatabase_Impl` 與 `BookshelfUpdateWorker` 建構子防止 AGP 9.x R8 Full Mode 裁切），並採**雙路徑防衝突架構**（App 仍在記憶體時直接透過 Live Main Engine 執行避免雙 Isolate 搶 Hive 檔、完全滑掉關閉後才啟動 Headless FlutterEngine）；定期排程於一般開啟 App 時使用 `ExistingPeriodicWorkPolicy.KEEP` 不重設倒數（僅初次設定或改頻率時 `UPDATE` 並設 15 分鐘初始延遲避免剛開設定就被略過）；通知頻道升級至 **`bookshelf_updates_v2`（`IMPORTANCE_HIGH` ＋ 震動／橫幅彈出）**，設定頁並內建即時排程狀態／電池權限／上次執行結果紀錄與「**10 秒背景實測**」一鍵驗證按鈕。
  - **Windows `.exe` 與網頁版**：於 [home_screen.dart](../lib/ui/screens/home_screen.dart) 內建前景／最小化定時排程器，偵測到更新時在 Windows 透過隱藏式 PowerShell WinRT Toast 彈出原生桌面通知、在網頁版透過 Browser Notification API 彈出通知並同步顯示可點「查看書架」的浮動提示；書架頁頂部亦新增一鍵通知鈴鐺按鈕（預設排除暗黑漫以保護隱私，並提供「立即檢查並通知」與「測試通知」按鈕）。
- **離線章節下載快取**：[download_service.dart](../lib/services/download_service.dart) ＋ [download_provider.dart](../lib/providers/download_provider.dart)，圖片帶防盜鏈標頭存於 App 文件目錄，閱讀器離線優先讀取。
- **Z Fold 6 專屬與自動閱讀模式體驗（[reader_screen.dart](../lib/ui/screens/reader_screen.dart) ＋ [reading_mode_detector.dart](../lib/core/reader/reading_mode_detector.dart)）**：
  - **依漫畫類型自動切換條漫／日漫（實驗性，預設關閉以手動切換為主）**：[reading_mode_detector.dart](../lib/core/reader/reading_mode_detector.dart) 已移除易誤判的簡介字詞並加入實際內頁圖片長寬比偵測（`detectFromPageSizes`）；因部分裁切式條漫仍可能失準，`ReaderSettings.autoSwitchReadingMode` 預設為 `false` 並於設定頁加註「仍未完善」提醒。
  - 條漫畫面比例：滿版（超寬螢幕 `width >= 1100dp` 自動限寬 920dp 居中閱讀，手機／Z Fold 6 維持 100%）/ **4:3 比例** / 9:16 比例 / 自訂寬度滑桿（45%～100%）。
  - 條漫自動捲動（慢／中／快三段速度，輕觸螢幕自動暫停）；條漫模式改為僅單點畫面中央（寬高各 30%～70%）才喚出控制列，避免捲動或握持邊緣誤觸。
  - 日漫雙頁跨頁模式（支援 RTL 右至左順序，適合 Z Fold 6 展開大螢幕）。
  - 底部沉浸式工具列將**光暗度置於頁數條上方**，且兩條拉桿皆可透過光暗度列上的獨立按鈕各自切換顯示／隱藏（設定持久化於 `ReaderSettings.showBrightnessBar`／`showPageBar`）；**拖曳頁數拉條時不即時捲動／重建整份頁面**（採 `ValueNotifier` 零卡頓架構），而是於拉條上方浮動顯示該頁的**縮圖預覽卡片（[reader_page_preview_card.dart](../lib/ui/widgets/reader_page_preview_card.dart)，90ms 防抖載入，輕小說翻頁模式亦顯示頁數與文字節錄預覽卡），放開手指／滑鼠後才正式跳至目標頁**；**滑動／翻頁跨話體驗優化**：於最後一頁繼續滑動翻頁、按鍵盤方向鍵／空白鍵或滾輪即可直接進入下一話第 1 頁（條漫底部繼續上拉亦可換話，滑動時浮動提示狀態），從第 1 頁翻回上一頁時改為**自動落於上一話的最後一頁（尾頁）**；拉到**最後一話的最後一頁**時會自動彈出「已到達最後一話的最後一頁」浮動提示（附「返回詳情」按鈕）；**雙指捏合縮放全程獨立運作**（[no_wheel_zoom_interactive_viewer.dart](../lib/ui/widgets/no_wheel_zoom_interactive_viewer.dart) 即使關閉「雙擊畫面快速放大」亦能從 `1.0x` 流暢雙指縮放，同時維持滑鼠滾輪上下捲動絕不誤縮放）；並內建**智慧優先級預先載入引擎（[reader_page_prefetcher.dart](../lib/core/reader/reader_page_prefetcher.dart)）**：預設預載後面 **10 頁**（設定頁可切換 `關閉／3／6／10／15／20 頁`，並發上限 3 以免搶佔當前頁網速，翻頁或拖曳跳頁時即時重排優先順序），讀到本章倒數 5 頁時自動於背景預載**下一話目錄與前 3 頁圖片**（`ReaderSettings.prefetchNextChapter`），實現翻頁與換話零等待。
- **全域鍵盤／滑鼠「上一頁」返回支援（[global_back_input_scope.dart](../lib/ui/widgets/global_back_input_scope.dart)）**：`GlobalBackInputScope` 包覆於 `MaterialApp` 外層，優先攔截系統與瀏覽器 `didPopRoute()` 並完整保留 Flutter Web 原生 `SingleEntryBrowserHistory`（絕不手動呼叫 `window.history.pushState` 以免觸發 `pushRoute('/')` 誤跳回首頁），同時對跨來源重複事件（例如瀏覽器同時觸發 `keydown` 與 `popstate`）做 250ms 去重，確保滑鼠側邊「上一頁」（`XButton1`）、瀏覽器返回、鍵盤 `BrowserBack`／`GoBack`、`Alt + ←`／`⌘ + ←`、`Esc` 與非輸入框 `Backspace` 每次僅精準退回**上一頁**；[home_screen.dart](../lib/ui/screens/home_screen.dart) 亦內建分頁歷史堆疊（`PopScope`），於主頁切換分頁後按返回亦可逐層退回前一個分頁。
- **獨立閱讀歷史**：[history_screen.dart](../lib/ui/screens/history_screen.dart) 獨立紀錄所有已讀漫畫（含未收藏），清除歷史不影響書架收藏。
- **四模式獨立切換（漫畫 ／ 輕小說 ／ 動畫區 ／ 暗黑漫）與專屬閱讀／播放器**：
  - 書架頁頂部提供四鍵一鍵切換列（`漫畫`／`輕小說`／`動畫區`／`暗黑漫`），切換後**書架、閱讀歷史、搜尋來源與網頁模式**同步切換且資料完全隔離；**每次啟動 App 一律預設進入「漫畫書架」**（且雲端同步還原設定亦不會自動跳轉至暗黑漫），避免在他人面前誤開暗黑漫頁面。
  - **專屬內建動畫播放器（[anime_player_screen.dart](../lib/ui/screens/anime_player_screen.dart) ＋ [anime_video_view.dart](../lib/ui/widgets/anime_video_view.dart) ＋ [screen_orientation_helper.dart](../lib/core/platform/screen_orientation_helper.dart) ＋ [anime_player_html_builder.dart](../lib/core/video/anime_player_html_builder.dart)）**：點擊動畫任一集數即直接於 App 內（Android WebView 自動播放 ＋ Web `HtmlElementView` 內嵌）播放 `.m3u8`/`.mp4` 串流（HLS.js ＋ Safari 原生 HLS 備援）或純淨 YouTube Embed，不再跳轉原網站頁面；**全螢幕按鈕（含原生 HTML5／YouTube 內建全螢幕鍵）預設切為橫屏**，並於一般畫面與全螢幕畫面上皆提供一鍵**橫／直屏切換按鈕**；針對 **Galaxy Z Fold 6 展開大螢幕**，透過 `MainActivity.kt` 原生 `ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE`/`PORTRAIT` MethodChannel 與 `AndroidManifest.xml` `PROPERTY_COMPAT_ALLOW_ORIENTATION_OVERRIDE=false` 確保即使關閉自動旋轉也能立即強制旋轉，同時支援倍速（`0.75x～2x`）、上一集／下一集、自動連播與即時選集網格。
  - 搜尋頁頂部來源列支援**長按左右拖曳排序**，亦提供右側「調整來源順序」按鈕開啟直向拖曳抽屜，各模式排序獨立保存於 `ReaderSettings.sourceOrderByMode`；測試資料來源（`mock`／`mock_novel`）預設隱藏。
  - **專屬輕小說閱讀器（[novel_reader_screen.dart](../lib/ui/screens/novel_reader_screen.dart) ＋ [novel_paginator.dart](../lib/core/novel/novel_paginator.dart)）**：預設採**翻頁模式（擷頁／橫向分頁 `NovelReadingMode.paged`）**，可於底部工具列一鍵切換為**條頁拉動（`NovelReadingMode.scroll`）**；已隱藏章節拉條與上下卷按鈕，並將附「章節」字眼的目錄按鈕移至底部操作列方便拇指點選；頂部工具列精簡為 **頁數（可手動切換單節頁數／整卷總頁數 `ReaderSettings.novelShowVolumeTotalPages`）／光暗／底色／字型** 四顆按需展開小圖示（未點擊時不佔版面），並保留一鍵簡繁體轉換（全站預設繁體優先 `ReaderSettings.preferTraditionalChinese = true`）、多行長書名＋卷次徽章與 Z Fold 6 居中排版。
- **設定頁排版最佳化（[settings_screen.dart](../lib/ui/screens/settings_screen.dart)）**：
  - **「跨裝置雲端同步（Google 帳號）」置於最上方**（`v1.4.0` 新增，`v1.5.30` 完整支援 Windows `.exe`）：Android 與 Web 使用 Firebase Auth ＋ Cloud Firestore（`asia-east1`，每帳號獨立隔離 `users/{uid}/sync/snapshot`）；Windows 桌面版透過 [desktop_cloud_sync_service_io.dart](../lib/services/desktop_cloud_sync_service_io.dart) ＋ [firestore_rest_codec.dart](../lib/services/firestore_rest_codec.dart) ＋ Vercel 授權橋接頁 [desktop-auth.html](../web/desktop-auth.html)（本機 `127.0.0.1` 隨機連接埠一次性 `state` 驗證＋官方 Firebase Secure Token / Firestore REST API）共用完全相同的 Google 帳號與雲端文件，實現 Z Fold 6 Android、Windows 電腦版與 iPad／iPhone Safari 網頁版四端無縫雙向同步。
  - **「版本資訊與 GitHub 更新」緊接其下**方便隨時檢查更新（目前 `v1.5.37 (Build 48)`，倉庫與 Token 進階設定收合於其下），並內建聯絡方式（`Discord：108_milo`）、**跨平台下載卡片（[app_download_card.dart](../lib/ui/widgets/app_download_card.dart)，含 Windows 專用安裝檔 `.exe`、免安裝 `.zip` 與 Android `.apk` 一鍵下載／複製分享連結）**與免責／版權聲明卡片。
  - **「資料來源與網域設定」移至最底部並預設收合最小化**（`ExpansionTile`），內含 Base URL 設定與「顯示測試資料來源（Mock）」開發開關（預設關閉）。
- **可見互動式內建瀏覽器（WebView 閱讀模式）＋ 自訂主頁設定**：[web_browser_screen.dart](../lib/ui/screens/web_browser_screen.dart) ＋ [web_image_extractor.dart](../lib/core/web/web_image_extractor.dart) 使用官方 `webview_flutter`，支援依模式自訂預設主頁（`ReaderSettings.webHomeUrls`，可將目前頁面、任一書籤或任意網址設為主頁，不再固定包子漫畫主頁，底部並附「回到自訂主頁」按鈕）；支援網址列、上下頁、重整、手動切換懸浮廣告 CSS 過濾、Hive 網頁書籤，以及右下角「提取本頁圖片閱讀」／「提取本頁文字閱讀」一鍵轉入原生閱讀器。
- **書架與設定 JSON 一鍵備份／還原**：位於 [settings_screen.dart](../lib/ui/screens/settings_screen.dart) 底部（透過剪貼簿匯出／匯入，匯出時會自動排除敏感的 `githubToken`）。
- **現時版本顯示 ＋ GitHub App 內直接下載並安裝更新（`v1.5.3` 升級）**：
  - [github_update_service.dart](../lib/services/github_update_service.dart) ＋ [update_provider.dart](../lib/providers/update_provider.dart) ＋ [apk_installer.dart](../lib/core/platform/apk_installer.dart) ＋ [update_dialog.dart](../lib/ui/widgets/update_dialog.dart)：設定頁顯示現時版本（與 `pubspec.yaml` 同步，目前 `v1.5.37 (Build 48)`）與 GitHub 最新版本資訊，預設倉庫 `milo0924-apps/minimal_manga_reader`（含 `githubRepoSchemaVersion: 2` 舊設定自動遷移），優先讀取 `/releases/latest`（同時解析 `arm64-v8a` APK、`minimal-manga-reader-windows-setup.exe` 與 `minimal-manga-reader-windows-portable.zip`），若尚未發佈 Release 則自動備援檢查 `main` 分支的 `pubspec.yaml` 版號與最新提交。
  - **Windows 電腦原生專用版（`.exe` ＋ 免安裝 `.zip`，`v1.5.29` 新增）**：專案已補齊 `windows/` 桌面端骨架與 Inno Setup 腳本（[windows_installer.iss](../scripts/windows_installer.iss)、[build_windows_exe.ps1](../scripts/build_windows_exe.ps1)）；Windows 版直接走本機 `dart:io` 網路直連（搭配漫畫櫃自動備援），完全不受瀏覽器 CORS 與雲端代理限制，徹底解決網頁版漫畫櫃與嗶哩輕小說讀取問題；並對 `WebBrowserScreen`、`AnimeVideoView` 與 `ExternalUrlLauncher` 補齊 Windows 安全相容層。
  - **Android App 內一鍵 OTA 下載與安裝**：透過 `Dio` 串流下載新版 APK 至快取 `updates/` 並顯示即時百分比進度條（驗證 `PK` 檔頭完整度），搭配 `AndroidManifest.xml` 的 `REQUEST_INSTALL_PACKAGES`、`FileProvider`（`res/xml/file_paths.xml`）與 `MainActivity.kt` 的 `installApk` MethodChannel 直接喚起系統安裝器原地覆蓋升級（首次會自動引導開啟「允許安裝未知應用程式」，返回即點「立即安裝」免重抓）；同時保留「改用瀏覽器」備援與 Flutter Web 零 `dart:io` 條件匯入隔離。
  - [.github/workflows/build-android-apk.yml](../.github/workflows/build-android-apk.yml) 已升級為雙平台並發編譯（`ubuntu-latest` 編譯 Android APK ＋ `windows-latest` 編譯 Windows x64 Release、打包 MSVC 執行階段 DLL、建立 `minimal-manga-reader-windows-setup.exe` 與 `minimal-manga-reader-windows-portable.zip`），並於 `publish-release` 一次性發佈至 GitHub Release `vX.Y.Z`。

---

## 3. 已修正的關鍵問題（切勿退化）
1. **不可變空清單導致搜尋轉圈卡死**：`HiveLocalStorageService.loadSearchHistory()` 與 `loadWebBookmarks()` 必須回傳可變清單（`<String>[]` / `<WebBookmark>[]`），不可回傳 `const []`，且 `SearchProvider` / `WebBookmarkProvider` 初始化時一律 `List.from(...)` 並將歷史寫入包在 `try / finally` 內。
2. **Android Release Lint 與 JDK 17 相容性**：`android/build.gradle.kts` 與 `android/app/build.gradle.kts` 已關閉 `lintVital`（避免 `webview_flutter_android` 在 JDK 17 下因 `List.removeLast()` 報錯；GitHub Actions 則直接使用 JDK 21）。
3. **Android Manifest 與 SDK**：`android/app/src/main/AndroidManifest.xml` 已包含 `INTERNET` 權限、`android:usesCleartextTraffic="true"` 與 `android:label="極簡漫畫"`；`minSdk = maxOf(flutter.minSdkVersion, 23)`（相容 Firebase Auth / Firestore Android SDK）。
4. **漫畫櫃分頁限流與拷貝封面載入穩定性**：
   - `ManhuaguiSource._getHtml()` 與 `WebProxy`（`v1.5.31`～`v1.5.32` 升級）：因應漫畫櫃主站（`www/tw.manhuagui.com`）與內頁圖床（`i.hamreus.com`）同時封鎖／丟包香港部分 ISP（如 HKBN 家用寬頻）、香港節點（HKG Cloudflare Worker）、AWS（`AS16509`）與 GCP（`AS15169`），新增鎖定**德國法蘭克福（`fra1`）**的 Vercel Edge 串流代理 [api/eu-proxy.mjs](../api/eu-proxy.mjs)（搭配 `vercel.json` `/api/eu-proxy` rewrite）就近中繼至**法蘭克福 Cloudflare Worker `FRA` 節點**（圖片標頭逾時 5.5 秒快切鏡像＋零緩衝串流）；`v1.5.32` 並針對經 `/api/eu-proxy` 閱讀之漫畫櫃章節（`WebProxy.isThrottledEdgeProxyRequest`）自動將條漫 `ListView` `cacheExtent` 由 `2400` 縮減為 `360`、`ReaderPagePrefetcher` 併發數降為 `1`（220ms 間隔逐頁循序預載）且 `MangaPageImage` 支援 4 次自動退避重試，避免同時轟炸共享 IPv6 觸發 `i.hamreus.com` 併發丟包（直連來源與 5G 維持全速併發 3 ＋ `cacheExtent: 2400`）。
   - `MangaCoverImage` 已移除 `image/avif` 請求標頭（避免 Flutter Android 不支援 AVIF 解碼），加入多階段 `Dio` 位元組備援（正常標頭 → 桌面 UA → 無 Referer → 自動重寫舊拷貝 CDN 主機 → 去除 `.328x422` 縮圖後綴），並於破圖格內顯示簡要錯誤碼與主機名（長按可檢視／複製完整診斷、點擊立即重試）；`MangaCopySource` 與 `CopyNovelSource` 亦改為 `webp: '0'` 優先取得標準 JPG 封面。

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
- `python tools/verify_bilinovel_esj.py`
- `python tools/verify_dark_manga.py`
- `python tools/verify_webtoon_guazi.py`

### 編譯 Android APK 與永久固定簽章
- **固定 Release 簽章（避免每次更新顯示「未安裝應用程式」）**：`android/app/build.gradle.kts` 已支援讀取 `ANDROID_KEYSTORE_PATH`／`ANDROID_KEYSTORE_PASSWORD`／`ANDROID_KEY_ALIAS`／`ANDROID_KEY_PASSWORD` 環境變數（供 GitHub Actions）或本機被 `.gitignore` 排除的 `android/key.properties`。只要在 GitHub Repository Secrets 設定一次 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`，之後每次雲端與本機編譯的 APK 皆為相同簽章，可直接覆蓋更新無須解除安裝。
- **雲端自動編譯（最省事）**：推送到 `main` 分支即自動觸發 [.github/workflows/build-android-apk.yml](../.github/workflows/build-android-apk.yml)，約 3～4 分鐘可從 Releases 或 Actions Artifacts 下載 `minimal-manga-reader-arm64-v8a.apk`（Z Fold 6 推薦）與通用版 APK。
- **本機編譯**：執行 `scripts/build_android_apk.ps1 -SplitPerAbi`（或參考 `docs/ANDROID_BUILD_CHECKLIST.md`）。

### 網頁版（iOS Safari / PWA）與 Vercel 部署
- **跨平台 Web 相容層**：[web_proxy.dart](../lib/core/network/web_proxy.dart) 在 `kIsWeb == true` 時自動將所有來源的 HTTP 請求與防盜鏈圖片改道至同源 `/api/proxy`，Android 原生建置完全零影響；所有 `dart:io` 與 `path_provider` 均透過條件匯入隔離（`download_service_io/web.dart`、`local_file_image_io/web.dart`、`external_url_launcher_io/web.dart`）。
- **Vercel Serverless Proxy**：[api/proxy.js](../api/proxy.js) 支援 GET／POST 轉發、`Referer`/`User-Agent`/`Cookie` 還原、SSRF 內網防護與 Vercel Edge 圖片快取（24 小時）。
- **一鍵部署設定與電腦／手機跨裝置體驗**：[vercel.json](../vercel.json) ＋ [scripts/vercel_build.sh](../scripts/vercel_build.sh) ＋ [web/index.html](../web/index.html)（支援 iPhone「加入主畫面」全螢幕 PWA）。正式站：`https://minimalmangareader.vercel.app`。
  - **網頁版分享 QR Code（`v1.5.1`）**：[web_share_qr_card.dart](../lib/ui/widgets/web_share_qr_card.dart) 使用 `qr_flutter` 離線繪製高對比可掃描 QR Code 與「放大掃描」彈窗，內建於設定頁、使用說明頁與電腦版左側導航欄。
  - **電腦版與超寬螢幕響應式介面（`width >= 900dp`，`v1.5.5` 全面重設）**：[home_screen.dart](../lib/ui/screens/home_screen.dart) ＋ [desktop_content_frame.dart](../lib/ui/widgets/desktop_content_frame.dart) 左側提供 `NavigationRail` 側邊欄，書架／搜尋／歷史（`maxWidth: 1320`、詳細列表 `960`）、漫畫詳情頁（`maxWidth: 1140`、封面放大為 `156x218`、操作按鈕限寬 `440`、章節網格固定高度 `mainAxisExtent: 46` 徹底消除超寬螢幕巨型黑塊）、設定與教學頁（`820dp`）及閱讀器上下工具列（`980dp`）全數居中收斂；閱讀器完整支援方向鍵、`WASD`、`Space`、`PageUp`/`PageDown`、`+`/`-`/`0` 縮放與 `Esc` 鍵盤快捷鍵。
  - **首次開啟網頁版智慧引導（`v1.5.5`）**：[web_platform_info.dart](../lib/core/platform/web_platform_info.dart) ＋ [web_onboarding_dialog.dart](../lib/ui/widgets/web_onboarding_dialog.dart) 於首次造訪網頁版（非已安裝 PWA）自動偵測裝置：Apple iOS/iPadOS 提示建議使用 Safari 並提供「查看加入主畫面教學」直達 [user_guide_screen.dart](../lib/ui/screens/user_guide_screen.dart)（非 Safari 另附一鍵複製網址）；Android 手機建議安裝原生 APK 並提供「一鍵下載安裝 APK」按鈕（自動抓取最新 GitHub Release `arm64-v8a` APK）；支援 `beforeinstallprompt` 之瀏覽器亦提供一鍵加入主畫面按鈕（`ReaderSettings.hasSeenWebOnboarding` 僅顯示一次）。
- **Google 帳號跨裝置雲端同步（Firebase Auth + Cloud Firestore）**：[firebase_options.dart](../lib/firebase_options.dart) ＋ [cloud_sync_service.dart](../lib/services/cloud_sync_service.dart) ＋ [sync_provider.dart](../lib/providers/sync_provider.dart)。純 Dart `DefaultFirebaseOptions`（無需 `google-services.json` Gradle 外掛），Web 採 `signInWithPopup`＋iOS PWA `signInWithRedirect` 備援，Android 採 `signInWithProvider(GoogleAuthProvider())` Chrome Custom Tabs OAuth；離線測試預設注入 `NoOpCloudSyncService()` 確保 100% 離線可重現。

---

## 5. 換電腦繼續開發的標準流程
1. 在另一部電腦用 GitHub Desktop（或 `git clone`）拉下本 Private Repo。
2. 在 Antigravity 左側 **Projects** 開啟本資料夾，點擊 **New Conversation**。
3. 輸入 `@docs/PROJECT_HANDOFF.md 請先閱讀交接文件，接下來我想更新...` 即可無縫續接！
4. 每次完成新功能並 push 前，請一併更新本交接文件。
