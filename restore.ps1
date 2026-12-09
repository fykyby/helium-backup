<#
.SYNOPSIS
  Restores a backup made by backup.ps1 into Helium.

  Steps:
    1. Reinstall your extensions first (the script lists any that are missing and
       can open their Web Store pages in Helium).
    2. Close Helium.
    3. Run this script. It restores bookmarks and extension settings.

  Everything it replaces is first moved to "User Data\pre-restore-<date>",
  so a restore can be undone by hand.

.EXAMPLE
  .\restore.ps1                      # newest backup in the default folder
  .\restore.ps1 -Backup D:\...\helium-backup-2026-12-09_1200.zip
  .\restore.ps1 -SkipBookmarks       # extension settings only

  Paths come from config.psd1 (Destination is where backups are looked for).
#>
param(
    [string]$Backup,
    [string]$Config,
    [string]$Destination,
    [string]$ProfileDir,
    [string]$BrowserExe,
    [switch]$SkipBookmarks,
    [switch]$SkipExtensionSettings
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$overrides = @{}
foreach ($k in 'Config', 'Destination', 'ProfileDir', 'BrowserExe') { if ($PSBoundParameters.ContainsKey($k)) { $overrides[$k] = $PSBoundParameters[$k] } }
$cfg = Get-BackupConfig $overrides
$ProfileDir = $cfg.ProfileDir
$BrowserExe = $cfg.BrowserExe
$BrowserDir = if ($BrowserExe) { Split-Path $BrowserExe } else { $null }

if (-not (Test-Path $ProfileDir)) { throw "Profile not found: $ProfileDir (start the browser once, or fix ProfileDir in config.psd1)" }

if (-not $Backup) {
    $Backup = Get-ChildItem $cfg.Destination -Filter 'helium-backup-*.zip' -EA SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
    if (-not $Backup) { throw "No helium-backup-*.zip found in $($cfg.Destination)" }
}
Write-Host "Backup:  $Backup"
Write-Host "Profile: $ProfileDir`n"

$work = Join-Path $env:TEMP ('helium-restore-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::ExtractToDirectory($Backup, $work)

try {
    # ForEach-Object unrolls the array (PowerShell 5 returns a JSON array as one object)
    $extensions = @(Get-Content (Join-Path $work 'extensions.json') -Raw | ConvertFrom-Json | ForEach-Object { $_ })

    # ---------- 1. Missing extensions ----------
    $missing = @($extensions | Where-Object { -not (Test-Path (Join-Path $ProfileDir "Extensions\$($_.id)")) })
    if ($missing.Count -gt 0 -and -not $SkipExtensionSettings) {
        Write-Host 'These extensions are not installed yet:' -ForegroundColor Yellow
        $missing | ForEach-Object { Write-Host "  - $($_.name)  $($_.url)" }
        Write-Host "`nTheir settings only come back if they are installed BEFORE restoring."
        $ans = Read-Host 'Open their Web Store pages in the browser now and stop here? [Y/n]'
        if ($ans -notmatch '^[nN]') {
            $urls = @($missing | Where-Object url | ForEach-Object url)
            if ($urls.Count -gt 0) {
                if ($BrowserExe -and (Test-Path $BrowserExe)) { Start-Process $BrowserExe -ArgumentList $urls } else { $urls | ForEach-Object { Start-Process $_ } }
            }
            Write-Host "`nInstall them, close the browser, then run this script again."
            return
        }
    }

    # ---------- 2. Browser must be closed ----------
    if ($BrowserDir) {
        while (Get-Process -EA SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($BrowserDir, 'OrdinalIgnoreCase') }) {
            Read-Host 'The browser is running. Close it (check the tray too), then press Enter'
        }
    } else {
        Read-Host 'Make sure the browser is closed, then press Enter'
    }

    $safety = Join-Path (Split-Path $ProfileDir) ('pre-restore-' + (Get-Date -Format 'yyyy-MM-dd_HHmmss'))
    New-Item -ItemType Directory -Path $safety | Out-Null
    function Set-Aside($path) {
        if (Test-Path $path) {
            $rel = $path.Substring($ProfileDir.Length).TrimStart('\')
            $dst = Join-Path $safety $rel
            New-Item -ItemType Directory -Path (Split-Path $dst) -Force | Out-Null
            Move-Item $path $dst
        }
    }

    # ---------- 3. Bookmarks ----------
    if (-not $SkipBookmarks) {
        # Helium also keeps an encrypted copy that would win over the plain file.
        # Moving it aside makes Helium load the restored file and re-create it.
        foreach ($f in 'Bookmarks', 'Bookmarks.bak', 'EncryptedBookmarks2', 'EncryptedBookmarks2.bak') {
            Set-Aside (Join-Path $ProfileDir $f)
        }
        Copy-Item (Join-Path $work 'Bookmarks') (Join-Path $ProfileDir 'Bookmarks')
        Write-Host 'Bookmarks restored.' -ForegroundColor Green
    }

    # ---------- 4. Extension settings ----------
    if (-not $SkipExtensionSettings) {
        $stores = @()
        foreach ($area in 'Local Extension Settings', 'Sync Extension Settings', 'IndexedDB') {
            $dir = Join-Path $work $area
            if (Test-Path $dir) { $stores += Get-ChildItem $dir -Directory | ForEach-Object { @{ Area = $area; Item = $_ } } }
        }
        foreach ($s in $stores) {
            $target = Join-Path $ProfileDir "$($s.Area)\$($s.Item.Name)"
            Set-Aside $target
            New-Item -ItemType Directory -Path (Split-Path $target) -Force | Out-Null
            Copy-Item $s.Item.FullName $target -Recurse
        }
        $restoredIds = $stores | ForEach-Object { $_.Item.Name -replace '^chrome-extension_|_0\.indexeddb\.leveldb$' } | Sort-Object -Unique
        $names = $extensions | Where-Object { $_.id -in $restoredIds } | ForEach-Object name
        Write-Host "Extension settings restored for: $($names -join ', ')" -ForegroundColor Green
    }

    Write-Host "`nPrevious files were moved to: $safety"
    Write-Host 'Start Helium and check that everything is there. If it is, you can delete that folder.'
    Write-Host 'If bookmarks look wrong, import bookmarks.html from the zip instead (Bookmarks manager > Import).'
}
finally {
    Remove-Item $work -Recurse -Force -EA SilentlyContinue
}
