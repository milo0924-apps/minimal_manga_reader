# Android APK 建置前檢查清單與環境準備指南

本清單專為 `minimal_manga_reader`（極簡漫畫閱讀器）整理，涵蓋 **本機編譯（Windows）** 與 **免安裝 SDK 的 GitHub Actions 雲端編譯** 兩種方式。

---

## 一、本機環境前置檢查（Windows）

在執行 `flutter build apk` 前，請確認以下 4 項工具皆已安裝並加入環境變數：

| 檢查項目 | 版本需求 | 檢查指令 | 備註 |
| :--- | :--- | :--- | :--- |
| **Git for Windows** | 2.30+ | `git --version` | Flutter SDK 相依必備 |
| **Java JDK（64 位元）** | **JDK 17**（推薦 Temurin / Oracle JDK 17） | `javac -version` | Android Gradle Plugin 8.x **不支援 Java 8 JRE**，須設定 `JAVA_HOME` 指向 JDK 17 |
| **Flutter SDK** | **3.22+**（Dart 3.3+） | `flutter --version` | 建議解壓至不含中文與空白的路徑，例如 `C:\src\flutter` |
| **Android SDK** | API 34+ / Platform-Tools / Build-Tools | `flutter doctor` | 可透過 Android Studio 或 Android Command-line Tools 安裝，並執行 `flutter doctor --android-licenses` 同意授權 |

> 磁碟空間需求：本機完整安裝約需 **8～12 GB** 可用空間。

---

## 二、專案層級建置前檢查清單

當本機安裝好 Flutter SDK 後，執行專案內的自動化腳本 `scripts/build_android_apk.ps1`（或手動逐項檢查）：

- [ ] **補齊 Android 原生專案骨架**
  - 執行 `flutter create . --platforms=android`（此指令只會補建 `android/` 目錄，**不會覆蓋**現有的 `lib/`、`test/` 與 `pubspec.yaml`）。
- [ ] **確認 `android/app/src/main/AndroidManifest.xml` 權限與名稱**
  - 已加入網路權限（Release APK 必備，缺少會無法連網）：
    ```xml
    <uses-permission android:name="android.permission.INTERNET" />
    ```
  - 建議在 `<application ...>` 加入：
    - `android:label="極簡漫畫"`
    - `android:usesCleartextTraffic="true"`（避免部分外部圖片跳轉或內建 WebView 瀏覽 HTTP 頁面遭攔截）
- [ ] **確認 `android/app/build.gradle`（或 `build.gradle.kts`）SDK 版本**
  - `minSdk` ≥ **21**（`webview_flutter` 4.x 必要需求；現代 Flutter 3.22+ 範本預設即為 21+）。
  - `compileSdk` ≥ **34**（對應 `path_provider` / `webview_flutter`）。
  - 可視個人需求修改 `applicationId`（例如 `com.personal.minimal_manga_reader`）。
- [ ] **相依套件與靜態／單元測試通過**
  - `flutter pub get`
  - `flutter analyze`（確認零錯誤）
  - `flutter test`（通過 `mock_source_test`、`mangacopy_source_test`、`mangadex_source_test`、`manhuagui_source_test`、`features_v2_test`、`web_browser_test`、`widget_test`）
- [ ] **編譯 Release APK**
  - 通用單檔 APK：`flutter build apk --release`
    - 產出：`build/app/outputs/flutter-apk/app-release.apk`
  - 精簡分架構 APK（推薦，檔案小一半以上）：`flutter build apk --release --split-per-abi`
    - 現代 Android 手機安裝 `app-arm64-v8a-release.apk` 即可。

---

## 三、快速建置方式

### 方式 A：本機一鍵檢查與編譯（PowerShell）

1. 先在本機安裝（若尚未安裝）：
   - Git for Windows：https://git-scm.com/download/win
   - Eclipse Temurin JDK 17（Windows x64 MSI）：https://adoptium.net/temurin/releases/?version=17
   - Flutter SDK（Windows ZIP，解壓至 `C:\src\flutter` 並將 `C:\src\flutter\bin` 加入系統 `PATH`）：https://docs.flutter.dev/get-started/install/windows/mobile
   - Android Studio（開啟後於 SDK Manager 安裝 Android SDK Command-line Tools 與 Android 14/15 SDK）：https://developer.android.com/studio
2. 接受 Android 授權：
   ```powershell
   flutter doctor --android-licenses
   ```
3. 執行專案內建的檢查與編譯腳本：
   ```powershell
   # 僅檢查本機環境與設定（不編譯）
   powershell -ExecutionPolicy Bypass -File .\scripts\build_android_apk.ps1 -CheckOnly

   # 自動補齊 android/、修補 Manifest、執行測試並編譯 arm64-v8a 精簡 Release APK
   powershell -ExecutionPolicy Bypass -File .\scripts\build_android_apk.ps1 -SplitPerAbi
   ```

### 方式 B：免本機安裝任何 SDK — GitHub Actions 雲端編譯 APK

專案已內建 [.github/workflows/build-android-apk.yml](../.github/workflows/build-android-apk.yml)：

1. 在 GitHub 建立一個 **Private（私人）** Repository。
2. 將整個 `minimal_manga_reader` 專案上傳（push）至 `main` 分支（或於 GitHub 網頁上的 **Actions** 分頁手動點擊 **Run workflow**）。
3. 約 3～4 分鐘後，即可在該次 Workflow 的 **Artifacts** 區塊直接下載編譯完成且通過全部單元測試的 `minimal-manga-reader-apk`（內含 `app-arm64-v8a-release.apk` 與通用 `app-release.apk`），傳到手機安裝即可。

---

## 四、手機安裝注意事項

- 個人編譯的 Release APK（未上架 Google Play）在 Android 手機點擊安裝時，系統會提示開啟「允許安裝未知來源應用程式」，允許即可安裝。
- 若日後重新編譯新版 APK 希望「直接覆蓋安裝並保留書架／歷史紀錄」，請使用同一組簽章金鑰（Keystore），否則覆蓋安裝會提示簽章不一致而須先移除舊版。
