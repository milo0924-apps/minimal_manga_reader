# 極簡漫畫閱讀器（Minimal Manga Reader）

個人專屬跨平台 Flutter 漫畫／輕小說／動畫閱讀器，採用 **Source Adapter Pattern** 將 UI / 本地書架與網站資料解析完全解耦。

## 跨平台下載連結（最新正式版）

| 平台 | 建議版本 | 直接下載連結 | 說明 |
| --- | --- | --- | --- |
| **Windows 電腦（推薦）** | 安裝檔（`.exe`） | [minimal-manga-reader-windows-setup.exe](https://github.com/milo0924-apps/minimal_manga_reader/releases/latest/download/minimal-manga-reader-windows-setup.exe) | 原生直連，徹底解決網頁版「漫畫櫃」與「嗶哩輕小說」讀取受限問題（免管理員權限一鍵安裝） |
| **Windows 免安裝版** | 綠色壓縮檔（`.zip`） | [minimal-manga-reader-windows-portable.zip](https://github.com/milo0924-apps/minimal_manga_reader/releases/latest/download/minimal-manga-reader-windows-portable.zip) | 解壓縮後直接執行 `minimal_manga_reader.exe` |
| **Android 手機／平板** | 64 位元（`arm64-v8a`） | [minimal-manga-reader-arm64-v8a.apk](https://github.com/milo0924-apps/minimal_manga_reader/releases/latest/download/minimal-manga-reader-arm64-v8a.apk) | Z Fold 6 與多數現代 Android 手機首選 |
| **iPhone / iPad / 網頁版** | Web / Safari PWA | [https://minimalmangareader.vercel.app](https://minimalmangareader.vercel.app) | iOS 建議以 Safari 開啟並「加入主畫面」 |
| **全部歷史版本** | GitHub Releases | [查看所有版本與更新紀錄](https://github.com/milo0924-apps/minimal_manga_reader/releases/latest) | 每次推送 `main` 自動編譯發佈 |

## 目前進度：第一步 ＋ 第二步（已完成）

### 第一步：專案架構與核心 UI
- **Source Adapter 架構**：抽象介面 `MangaSource`（`searchManga`、`getMangaDetail`、`getChapterList`、`getPageImages`）、`SourceRegistry` 與測試用 `MockMangaSource`。
- **本地書架與閱讀進度（Hive）**：免 code-gen 的 JSON-in-Hive 儲存服務，支援收藏、章節與頁數進度紀錄、下拉更新偵測新章節（顯示 `NEW` 標記，並加入請求節流避免觸發伺服器風控）。
- **核心頁面**：書架頁、搜尋頁、漫畫詳情頁、雙模式沉浸式閱讀器（條漫垂直無縫捲動 / 日漫左右翻頁＋雙指與雙擊縮放、圖片快取與下一頁預載入、夜間亮度調節）、設定頁（可切換來源與修改 `Base URL`）。

### 第二步：`MangaCopySource` 真實來源解析模組
- **完整對接 `https://www.mangacopy.com`**：[mangacopy_source.dart](lib/sources/mangacopy_source.dart) 已註冊為預設來源，並與 `MockMangaSource` 並存（可在設定頁自由切換）。
- **雙重提取與解密機制**：
  - **H5 REST API（`platform=1`）**：支援搜尋、詳情、分頁章節列表與 `chapter2` 圖片列表（內建 `ordered[words[i]] = contents[i]` 頁序還原演算法）。
  - **桌面網頁版 AES-128-CBC 解密**：[aes_cbc_helper.dart](lib/core/crypto/aes_cbc_helper.dart) 純 Dart 實作 FIPS-197 AES-128-CBC + PKCS7 解密（動態擷取頁面金鑰 `ccz` / `cct` 與 `#dnt`），可解密完整章節列表與完整頁數的 `contentKey`。
  - **圖片防盜鏈處理**：所有封面與章節圖片均自動夾帶行動版 `User-Agent` 與動態 `Referer` 標頭。

### 第三步：多來源自動路由 ＋ `MangaDexSource`（官方 REST API）
- **多來源獨立網域與自動路由**：
  - `ReaderSettings` 改為依 `sourceId` 獨立保存各自的 `Base URL`（切換來源時互不覆蓋，且向下相容舊版設定）。
  - 書架頁（含來源小標籤）、詳情頁、閱讀器與下拉檢查更新全部依據漫畫本身的 `sourceId` 自動路由對應的 `MangaSource` 與 `imageHeaders`。
  - 搜尋頁頂部新增快速來源切換列，可即時切換「拷貝漫畫」、「MangaDex (官方 API)」、「漫畫櫃 (Manhuagui)」、「漫畫人 (Manhuaren)」與「測試資料來源」。
- **官方 MangaDex v5 適配器**：[mangadex_source.dart](lib/sources/mangadex_source.dart) 優先篩選繁體中文（`zh-hk`）與簡體中文（`zh`）標題與章節，自動去重（同話優先取 `zh-hk`）並按話數數值排序，透過 `/at-home/server/{chapterId}` 載入原圖。

### 第四步：`ManhuaguiSource`（漫畫櫃）與 `ManhuarenSource`（漫畫人）
- **純 Dart LZString ＋ Packer 解包**：[lz_string_helper.dart](lib/core/crypto/lz_string_helper.dart) 實作零外部依賴的 LZString Base64 解壓縮與 Dean Edwards Packer 解包，支援漫畫櫃 `#__VIEWSTATE` 壓縮章節列表、`SMH.imgData(...)` 與漫畫人 `newImgs` 圖片陣列還原。
- **漫畫櫃（`manhuagui`）**：[manhuagui_source.dart](lib/sources/manhuagui_source.dart) 自動針對每個倒序 `<ul>` 區塊反轉還原完整正序章節、對中文路徑進行 Percent-Encoding 並補上 `e`/`m` 簽章參數，同時為 `i.hamreus.com` 夾帶 `Referer` 與 `User-Agent`。
- **漫畫人（`manhuaren`）**：[manhuaren_source.dart](lib/sources/manhuaren_source.dart) 對接 `https://www.manhuaren.com`，支援 `dm5.ashx` 原生分類與排序瀏覽、`pagerdata.ashx` 分頁搜尋、全分頁章節（連載／卷／番外）正序還原、Packer `newImgs` 圖片解包與 `*.cdndm5.com` 防盜鏈標頭。

### 第五步：三大實用閱讀體驗升級 ＋ 可見內建瀏覽器（WebView 閱讀模式）
- **離線章節下載快取**：[download_service.dart](lib/services/download_service.dart) ＋ [download_provider.dart](lib/providers/download_provider.dart) 支援詳情頁批次勾選下載與單話一鍵下載（依來源 `imageHeaders` 背景佇列下載圖片並儲存至 App 本地目錄）；閱讀器優先讀取本地檔案支援離線閱讀，設定頁可查看佔用空間與一鍵清空。
- **搜尋結果無限捲動分頁**：[search_provider.dart](lib/providers/search_provider.dart) ＋ [search_screen.dart](lib/ui/screens/search_screen.dart) 捲動至底部自動載入下一頁並自動去重，附帶底部載入動畫與「沒有更多結果了」提示。
- **獨立閱讀歷史紀錄**：[history_screen.dart](lib/ui/screens/history_screen.dart) 成為主導航列獨立「歷史」分頁，自動紀錄所有閱讀過的作品（含未收藏漫畫），支援左滑／單筆刪除與一鍵清空，且清除歷史時不會影響書架收藏。
- **可見互動式內建瀏覽器 ＋ 一鍵提取原生閱讀器**：[web_browser_screen.dart](lib/ui/screens/web_browser_screen.dart) ＋ [web_image_extractor.dart](lib/core/web/web_image_extractor.dart) 使用官方 `webview_flutter`，從書架或搜尋頁右上角地球圖示即可進入（漫畫模式預設開啟 `https://www.baozimh.com`，輕小說模式預設開啟 `https://www.bilinovel.com`，亦可輸入任意網址或使用 Hive 書籤）；支援網址列、上下頁、重整、手動開關懸浮廣告 CSS 過濾，待使用者自行瀏覽至章節頁後，點擊右下角「提取本頁圖片閱讀」或「提取本頁文字閱讀」轉入純淨原生閱讀器。

### 第六步：輕小說模式 ＋ 三大輕小說來源 ＋ 封面／分頁穩定性修復
- **書架一鍵切換輕小說模式**：書架頁 AppBar 新增「輕小說」／「切回漫畫」切換按鈕，一鍵將書架、閱讀歷史、搜尋來源與網頁模式同步切換為輕小說專用模式（漫畫與輕小說資料完全隔離）。
- **三大原生輕小說來源 ＋ 專屬輕小說閱讀器**：[novel_reader_screen.dart](lib/ui/screens/novel_reader_screen.dart) 搭配：
  1. **嗶哩輕小說（`bilinovel`）**：[bilinovel_source.dart](lib/sources/bilinovel_source.dart)，支援各大排行榜／全站書庫、分卷目錄、自動串接章節多分頁與卷內插圖。
  2. **ESJ Zone（`esjzone`）**：[esjzone_source.dart](lib/sources/esjzone_source.dart)，繁體中文日輕／Web 小說寶庫，免驗證碼支援熱門／最新／標籤分類與關鍵字搜尋。
  3. **拷貝輕小說（`copynovel`）**：[copynovel_source.dart](lib/sources/copynovel_source.dart)，公開 H5 REST API 支援繁簡搜尋、分類瀏覽與 UTF-8／GBK 自動解碼。
- **連線與封面載入修復**：漫畫櫃加入請求間隔節流、HTTP 503／逾時退避重試與 `tw.manhuagui.com` 鏡像自動備援；`MangaCoverImage` 移除不支援的 `image/avif` 請求標頭、加入多策略 `Dio` 備援重試（含舊圖床重寫、去縮圖後綴）與破圖內聯錯誤碼診斷（長按查看詳情、點擊重試）。

## 免 Flutter SDK 快速驗證腳本（Python 3 標準函式庫）

不需安裝任何第三方套件，直接執行：

```bash
# 驗證拷貝漫畫來源
python tools/verify_mangacopy.py --keyword "葬送的芙莉蓮"

# 驗證 MangaDex 官方 API 來源（中文搜尋、章節、圖片）
python tools/verify_mangadex.py --keyword "One Punch-Man"

# 驗證漫畫櫃來源（搜尋、詳情、章節、LZString 解包與防盜鏈）
python tools/verify_manhuagui.py --keyword "一拳超人"

# 驗證漫畫人來源（目錄瀏覽、搜尋、多組章節、Packer newImgs 解包與圖片載入）
python tools/verify_manhuaren.py --keyword "一拳超人"

# 驗證拷貝輕小說來源（熱門、搜尋、詳情、卷次、UTF-8/GBK 正文下載）
python tools/verify_copynovel.py
```

## 在本機編譯與執行（Android APK / 雲端編譯）

完整前置檢查清單請見：[docs/ANDROID_BUILD_CHECKLIST.md](docs/ANDROID_BUILD_CHECKLIST.md)。

### 方式 A：使用專案內建 PowerShell 自動檢查與編譯腳本
```powershell
# 1. 檢查本機建置環境（Git / JDK 17 / Flutter SDK / Android SDK）
powershell -ExecutionPolicy Bypass -File .\scripts\build_android_apk.ps1 -CheckOnly

# 2. 自動補齊 android/、修補權限、跑測試並編譯精簡版 arm64 APK
powershell -ExecutionPolicy Bypass -File .\scripts\build_android_apk.ps1 -SplitPerAbi
```

### 方式 B：免本機安裝 SDK（GitHub Actions 雲端編譯）
將專案推送至個人 Private GitHub Repo，[.github/workflows/build-android-apk.yml](.github/workflows/build-android-apk.yml) 會自動執行分析、單元測試並產出可下載安裝的 Release APK Artifact。

### 手動 Flutter 指令參考
```bash
# 1. 自動補齊 android/（及 ios/）原生平台設定檔（不會覆蓋 lib/ 與 pubspec.yaml）
flutter create . --platforms=android

# 2. 安裝相依套件
flutter pub get

# 3. 執行單元測試與元件測試
flutter test

# 4. 在連接的 Android 手機或模擬器啟動測試
flutter run

# 5. 編譯個人安裝用 Android APK
flutter build apk --release
```

編譯完成後的 APK 路徑位於：`build/app/outputs/flutter-apk/app-release.apk`。

> **Android 網路權限提醒**：執行 `flutter create . --platforms=android` 後，請確認 `android/app/src/main/AndroidManifest.xml` 中已加入 `<uses-permission android:name="android.permission.INTERNET" />`（release build 必備）。
