<#
.SYNOPSIS
  Builds the Windows x64 Release EXE, bundles MSVC runtime DLLs, and packages
  both a Portable ZIP and (if Inno Setup is installed) a Setup EXE installer.
#>
param(
  [string]$OutDir = "dist-windows"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot
try {
  flutter pub get
  flutter build windows --release

  $releaseDir = Join-Path $RepoRoot "build\windows\x64\runner\Release"
  if (-not (Test-Path (Join-Path $releaseDir "minimal_manga_reader.exe"))) {
    throw "Windows release build missing minimal_manga_reader.exe"
  }

  $distDir = Join-Path $RepoRoot $OutDir
  New-Item -ItemType Directory -Force -Path $distDir | Out-Null

  # Package portable ZIP
  $zipPath = Join-Path $distDir "minimal-manga-reader-windows-portable.zip"
  if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
  Compress-Archive -Path "$releaseDir\*" -DestinationPath $zipPath -Force
  Write-Host "Built portable ZIP: $zipPath"

  # Package Setup EXE if Inno Setup (ISCC.exe) is available
  [string]$isccExe = ""
  $cmd = Get-Command iscc -ErrorAction SilentlyContinue
  if ($cmd -and $cmd.Source) {
    $isccExe = $cmd.Source
  }
  if (-not $isccExe) {
    $defaultIscc = "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
    if (Test-Path $defaultIscc) { $isccExe = $defaultIscc }
  }
  if ($isccExe) {
    $verLine = (Select-String -Path (Join-Path $RepoRoot "pubspec.yaml") -Pattern '^version:\s*([^\s+]+)').Matches[0].Groups[1].Value
    & $isccExe "/DAppVersion=$verLine" "/DReleaseDir=$releaseDir" "/DOutputDir=$distDir" (Join-Path $RepoRoot "scripts\windows_installer.iss")
    Write-Host "Built Setup EXE in: $distDir"
  } else {
    Write-Host "Inno Setup (ISCC.exe) not found locally; skipped Setup EXE packaging."
  }
} finally {
  Pop-Location
}
