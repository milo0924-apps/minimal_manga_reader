<#
.SYNOPSIS
  Pre-build environment checker & automated Android Release APK builder
  for Minimal Manga Reader (Windows PowerShell 5.1 compatible).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\build_android_apk.ps1 -CheckOnly
  powershell -ExecutionPolicy Bypass -File .\scripts\build_android_apk.ps1 -SplitPerAbi
#>
param(
    [switch]$CheckOnly,
    [switch]$SplitPerAbi,
    [switch]$SkipTests
)

$ErrorActionPreference = 'Stop'

$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $ProjectRoot

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host " Minimal Manga Reader - Android Pre-Build Check & APK Build " -ForegroundColor Cyan
Write-Host " Project: $ProjectRoot" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

$missingCount = 0

function Write-Check {
    param(
        [string]$Status,
        [string]$Label,
        [string]$Detail
    )
    switch ($Status) {
        'OK'   { Write-Host "[OK]   $Label : $Detail" -ForegroundColor Green }
        'WARN' { Write-Host "[WARN] $Label : $Detail" -ForegroundColor Yellow }
        'FAIL' { Write-Host "[FAIL] $Label : $Detail" -ForegroundColor Red }
    }
}

# 1. Check Git
$gitCmd = Get-Command git -ErrorAction SilentlyContinue
if ($gitCmd) {
    $gitVer = (& git --version 2>&1) -join ' '
    Write-Check 'OK' 'Git' $gitVer
} else {
    Write-Check 'FAIL' 'Git' 'Not found on PATH (Install Git for Windows: https://git-scm.com/download/win)'
    $missingCount++
}

# 2. Check Java JDK 17+
$javacCmd = Get-Command javac -ErrorAction SilentlyContinue
if ($javacCmd) {
    $javacVer = (& javac -version 2>&1) -join ' '
    if ($javacVer -match '17\.|21\.|18\.|19\.|20\.') {
        Write-Check 'OK' 'JDK' "$javacVer ($($javacCmd.Source))"
    } else {
        Write-Check 'WARN' 'JDK' "$javacVer detected; JDK 17 is strongly recommended for Flutter/AGP 8.x"
    }
} else {
    $javaCmd = Get-Command java -ErrorAction SilentlyContinue
    if ($javaCmd) {
        Write-Check 'FAIL' 'JDK' "Only JRE found ($($javaCmd.Source)), javac missing. Install 64-bit JDK 17 (Temurin) & set JAVA_HOME."
    } else {
        Write-Check 'FAIL' 'JDK' 'Not found. Install 64-bit JDK 17 (Temurin) & set JAVA_HOME.'
    }
    $missingCount++
}

# 3. Check Flutter SDK
$flutterCmd = Get-Command flutter -ErrorAction SilentlyContinue
if ($flutterCmd) {
    Write-Check 'OK' 'Flutter SDK' $flutterCmd.Source
} else {
    Write-Check 'FAIL' 'Flutter SDK' 'Not found on PATH (Extract Flutter SDK to C:\src\flutter and add C:\src\flutter\bin to PATH)'
    $missingCount++
}

# 4. Check Android SDK
$androidCandidates = @(
    $env:ANDROID_HOME,
    $env:ANDROID_SDK_ROOT,
    "$env:LOCALAPPDATA\Android\Sdk",
    'C:\Android\Sdk'
) | Where-Object { $_ -and (Test-Path $_) }

if ($androidCandidates.Count -gt 0) {
    Write-Check 'OK' 'Android SDK' $androidCandidates[0]
} else {
    Write-Check 'FAIL' 'Android SDK' 'Not found (Install via Android Studio or Command-line Tools and set ANDROID_HOME)'
    $missingCount++
}

# 5. Check Project Source Files
$pubspecPath = Join-Path $ProjectRoot 'pubspec.yaml'
$mainDartPath = Join-Path $ProjectRoot 'lib\main.dart'
if ((Test-Path $pubspecPath) -and (Test-Path $mainDartPath)) {
    Write-Check 'OK' 'Project files' 'pubspec.yaml and lib/main.dart verified'
} else {
    Write-Check 'FAIL' 'Project files' 'pubspec.yaml or lib/main.dart missing'
    $missingCount++
}

# 6. Check Android Scaffolding & Manifest
$androidDir = Join-Path $ProjectRoot 'android'
$manifestPath = Join-Path $androidDir 'app\src\main\AndroidManifest.xml'
if (Test-Path $androidDir) {
    Write-Check 'OK' 'android/ folder' 'Present'
    if (Test-Path $manifestPath) {
        $manifestText = Get-Content $manifestPath -Raw -Encoding UTF8
        if ($manifestText -match 'android\.permission\.INTERNET') {
            Write-Check 'OK' 'INTERNET permission' 'Configured in AndroidManifest.xml'
        } else {
            Write-Check 'WARN' 'INTERNET permission' 'Missing in AndroidManifest.xml (will auto-patch during build)'
        }
    }
} else {
    Write-Check 'WARN' 'android/ folder' 'Not generated yet (will run `flutter create . --platforms=android` automatically during build)'
}

# 7. Free Disk Space
$drive = Get-PSDrive -Name ($ProjectRoot.Substring(0, 1))
$freeGb = [math]::Round($drive.Free / 1GB, 2)
if ($freeGb -ge 10) {
    Write-Check 'OK' 'Disk space' "$freeGb GB free on $($drive.Name):\"
} else {
    Write-Check 'WARN' 'Disk space' "Only $freeGb GB free on $($drive.Name):\ (recommend >= 10 GB)"
}

Write-Host ""
if ($CheckOnly) {
    if ($missingCount -eq 0) {
        Write-Host "Pre-build check PASSED! Ready to compile Android APK." -ForegroundColor Green
        exit 0
    } else {
        Write-Host "Pre-build check found $missingCount missing prerequisite(s)." -ForegroundColor Yellow
        Write-Host "See docs\ANDROID_BUILD_CHECKLIST.md for local install steps OR GitHub Actions cloud build." -ForegroundColor Yellow
        exit 1
    }
}

if ($missingCount -gt 0) {
    Write-Host "Cannot build APK locally because $missingCount required tool(s) are missing." -ForegroundColor Red
    Write-Host "Please review docs\ANDROID_BUILD_CHECKLIST.md (or use .github\workflows\build-android-apk.yml)." -ForegroundColor Yellow
    exit 1
}

# --- Automated Build Steps ---
if (-not (Test-Path $androidDir)) {
    Write-Host "`n[Step 1/5] Generating Android platform scaffolding..." -ForegroundColor Cyan
    & flutter create . --platforms=android
    if ($LASTEXITCODE -ne 0) { throw "flutter create failed with exit code $LASTEXITCODE" }
}

# Patch AndroidManifest.xml (INTERNET permission + usesCleartextTraffic + app label)
if (Test-Path $manifestPath) {
    Write-Host "`n[Step 2/5] Verifying AndroidManifest.xml permissions and label..." -ForegroundColor Cyan
    $xml = Get-Content $manifestPath -Raw -Encoding UTF8
    $modified = $false

    if ($xml -notmatch 'android\.permission\.INTERNET') {
        $xml = $xml -replace '(<manifest[^>]*>)', "`$1`r`n    <uses-permission android:name=`"android.permission.INTERNET`" />"
        $modified = $true
    }
    if ($xml -notmatch 'android:usesCleartextTraffic') {
        $xml = $xml -replace '<application', '<application android:usesCleartextTraffic="true"'
        $modified = $true
    }
    if ($xml -match 'android:label="minimal_manga_reader"') {
        $xml = $xml -replace 'android:label="minimal_manga_reader"', 'android:label="極簡漫畫"'
        $modified = $true
    }
    if ($modified) {
        Set-Content -Path $manifestPath -Value $xml -Encoding UTF8
        Write-Host "  -> Patched AndroidManifest.xml successfully." -ForegroundColor Green
    } else {
        Write-Host "  -> AndroidManifest.xml already configured." -ForegroundColor Green
    }
}

Write-Host "`n[Step 3/5] Installing Dart/Flutter packages (flutter pub get)..." -ForegroundColor Cyan
& flutter pub get
if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed with exit code $LASTEXITCODE" }

Write-Host "`n[Step 4/5] Running static analysis & tests..." -ForegroundColor Cyan
& flutter analyze
if ($LASTEXITCODE -ne 0) { throw "flutter analyze reported errors." }

if (-not $SkipTests) {
    & flutter test
    if ($LASTEXITCODE -ne 0) { throw "flutter test failed." }
}

Write-Host "`n[Step 5/5] Building Release Android APK..." -ForegroundColor Cyan
if ($SplitPerAbi) {
    & flutter build apk --release --split-per-abi
} else {
    & flutter build apk --release
}
if ($LASTEXITCODE -ne 0) { throw "flutter build apk failed with exit code $LASTEXITCODE" }

$apkDir = Join-Path $ProjectRoot 'build\app\outputs\flutter-apk'
Write-Host "`n============================================================" -ForegroundColor Green
Write-Host " BUILD SUCCEEDED! Output APK(s):" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Green
Get-ChildItem -Path $apkDir -Filter '*.apk' | ForEach-Object {
    $sizeMb = [math]::Round($_.Length / 1MB, 2)
    $hash = (Get-FileHash $_.FullName -Algorithm SHA256).Hash
    Write-Host "  File   : $($_.FullName)"
    Write-Host "  Size   : $sizeMb MB"
    Write-Host "  SHA256 : $hash`n"
}
