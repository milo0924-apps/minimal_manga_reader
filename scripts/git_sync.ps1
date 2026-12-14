<#
.SYNOPSIS
  Helper script to push/pull updates using either system Git or the local portable Git.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\git_sync.ps1 -Action status
  powershell -ExecutionPolicy Bypass -File .\scripts\git_sync.ps1 -Action push -Message "Update reader UI"
  powershell -ExecutionPolicy Bypass -File .\scripts\git_sync.ps1 -Action pull
#>
param(
    [ValidateSet('status', 'pull', 'push')]
    [string]$Action = 'status',
    [string]$Message = 'Update minimal_manga_reader'
)

$ErrorActionPreference = 'Stop'
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $ProjectRoot

$gitCmd = Get-Command git -ErrorAction SilentlyContinue
if ($gitCmd) {
    $git = $gitCmd.Source
} else {
    $portableGit = 'C:\Users\itosec03\.gemini\antigravity\scratch\flutter_toolchain\git\cmd\git.exe'
    if (Test-Path $portableGit) {
        $git = $portableGit
    } else {
        throw 'Git not found. Please install Git for Windows or GitHub Desktop.'
    }
}

switch ($Action) {
    'status' {
        & $git status
    }
    'pull' {
        & $git pull --rebase
    }
    'push' {
        & $git add -A
        $changes = & $git status --porcelain
        if ($changes) {
            & $git commit -m $Message
        } else {
            Write-Host 'No local changes to commit.' -ForegroundColor Yellow
        }
        & $git push
    }
}
