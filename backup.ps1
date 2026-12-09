<#
.SYNOPSIS
  Backs up Helium bookmarks, the extension list and extension settings to a dated zip.

  What goes in the zip:
    Bookmarks                     raw Chromium bookmarks file (for restore.ps1)
    bookmarks.html                import into any browser
    extensions.json / .md         installed extensions with Web Store links
    Local Extension Settings\<id> chrome.storage.local per extension
    Sync Extension Settings\<id>  chrome.storage.sync per extension
    IndexedDB\chrome-extension_<id>_0.indexeddb.leveldb

  Skipped: extension code (reinstall from the store), extensions listed in SkipIds
  in config.psd1, and files the browser has locked.

  Settings come from config.psd1; any parameter given here overrides it for this run.

.EXAMPLE
  .\backup.ps1
  .\backup.ps1 -Destination E:\backups -Keep 10
#>
param(
    [string]$Config,
    [string]$ProfileDir,
    [string]$Destination,
    [int]$Keep,
    [string[]]$SkipIds
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$cfg = Get-BackupConfig $PSBoundParameters
$ProfileDir  = $cfg.ProfileDir
$Destination = $cfg.Destination
$Keep        = [int]$cfg.Keep
$SkipIds     = @($cfg.SkipIds)
if ($Keep -lt 1) { throw "Keep must be at least 1 (got $Keep)" }

$warnings = New-Object System.Collections.Generic.List[string]
function Warn($msg) { $warnings.Add($msg); Write-Warning $msg }

if (-not (Test-Path $ProfileDir)) { throw "Helium profile not found: $ProfileDir" }
New-Item -ItemType Directory -Path $Destination -Force | Out-Null

$stamp = Get-Date -Format 'yyyy-MM-dd_HHmm'
$stage = Join-Path $env:TEMP "helium-backup-$stamp"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage | Out-Null

try {
    # ---------- Bookmarks ----------
    $bmFile = Join-Path $ProfileDir 'Bookmarks'
    Copy-Item $bmFile $stage
    $bm = Get-Content $bmFile -Raw -Encoding UTF8 | ConvertFrom-Json

    function HtmlEnc([string]$s) { [System.Net.WebUtility]::HtmlEncode($s) }
    function UnixTime($chromeTime) {
        # Chromium stores microseconds since 1601-01-01
        if (-not $chromeTime) { return 0 }
        [int64]([int64]$chromeTime / 1000000 - 11644473600)
    }
    function Write-Node($node, $sb, [int]$depth) {
        $pad = '    ' * $depth
        if ($node.type -eq 'folder') {
            [void]$sb.AppendLine("$pad<DT><H3 ADD_DATE=`"$(UnixTime $node.date_added)`">$(HtmlEnc $node.name)</H3>")
            [void]$sb.AppendLine("$pad<DL><p>")
            foreach ($c in $node.children) { Write-Node $c $sb ($depth + 1) }
            [void]$sb.AppendLine("$pad</DL><p>")
        } else {
            [void]$sb.AppendLine("$pad<DT><A HREF=`"$(HtmlEnc $node.url)`" ADD_DATE=`"$(UnixTime $node.date_added)`">$(HtmlEnc $node.name)</A>")
        }
    }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<!DOCTYPE NETSCAPE-Bookmark-file-1>')
    [void]$sb.AppendLine('<META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">')
    [void]$sb.AppendLine('<TITLE>Bookmarks</TITLE>')
    [void]$sb.AppendLine('<H1>Bookmarks</H1>')
    [void]$sb.AppendLine('<DL><p>')
    foreach ($root in 'bookmark_bar', 'other', 'synced') {
        $node = $bm.roots.$root
        if ($node -and $node.children.Count -gt 0) {
            if ($root -eq 'bookmark_bar') {
                # Browsers recognise this attribute as the bookmarks bar on import
                [void]$sb.AppendLine("    <DT><H3 PERSONAL_TOOLBAR_FOLDER=`"true`">$(HtmlEnc $node.name)</H3>")
                [void]$sb.AppendLine('    <DL><p>')
                foreach ($c in $node.children) { Write-Node $c $sb 2 }
                [void]$sb.AppendLine('    </DL><p>')
            } else {
                Write-Node $node $sb 1
            }
        }
    }
    [void]$sb.AppendLine('</DL><p>')
    [IO.File]::WriteAllText((Join-Path $stage 'bookmarks.html'), $sb.ToString(), (New-Object System.Text.UTF8Encoding $false))

    # ---------- Extension list ----------
    $settings = @{}
    foreach ($f in 'Preferences', 'Secure Preferences') {
        $p = Join-Path $ProfileDir $f
        if (-not (Test-Path $p)) { continue }
        $json = Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($json.extensions.settings) {
            foreach ($prop in $json.extensions.settings.PSObject.Properties) { $settings[$prop.Name] = $prop.Value }
        }
    }

    $extensions = foreach ($id in $settings.Keys) {
        $s = $settings[$id]
        # 1 = installed from store/crx, 4 = unpacked. Skips Helium's built-in components.
        if ($s.location -notin 1, 4) { continue }
        $name = $s.manifest.name
        $version = $s.manifest.version
        if (-not $name -or $name -like '__MSG_*') {
            $mf = Get-ChildItem (Join-Path $ProfileDir "Extensions\$id") -Filter manifest.json -Recurse -EA SilentlyContinue | Select-Object -First 1
            if ($mf) { $m = Get-Content $mf.FullName -Raw | ConvertFrom-Json; if ($m.name -notlike '__MSG_*') { $name = $m.name }; $version = $m.version }
        }
        if (-not $name) { $name = $id }
        [pscustomobject]@{
            id            = $id
            name          = $name.Trim()
            version       = $version
            enabled       = -not ($s.disable_reasons -and @($s.disable_reasons).Count -gt 0) -and $s.state -ne 0
            fromWebStore  = [bool]$s.from_webstore
            url           = if ($s.from_webstore) { "https://chromewebstore.google.com/detail/$id" } else { $null }
            dataBackedUp  = $id -notin $SkipIds
        }
    }
    $extensions = @($extensions | Sort-Object name)
    $extensions | ConvertTo-Json -Depth 3 | Set-Content (Join-Path $stage 'extensions.json') -Encoding UTF8

    $md = @("# Helium extensions ($stamp)", '')
    foreach ($e in $extensions) {
        $line = if ($e.url) { "- [$($e.name)]($($e.url))" } else { "- $($e.name) ($($e.id), not from Web Store)" }
        if (-not $e.enabled) { $line += ' (disabled)' }
        if (-not $e.dataBackedUp) { $line += ' (settings not backed up)' }
        $md += $line
    }
    $md | Set-Content (Join-Path $stage 'extensions.md') -Encoding UTF8

    # ---------- Extension settings ----------
    function Copy-Store($src, $dst) {
        New-Item -ItemType Directory -Path $dst -Force | Out-Null
        foreach ($f in Get-ChildItem $src -File -Recurse) {
            if ($f.Name -eq 'LOCK') { continue }
            $target = Join-Path $dst $f.FullName.Substring($src.Length).TrimStart('\')
            New-Item -ItemType Directory -Path (Split-Path $target) -Force | Out-Null
            try { Copy-Item $f.FullName $target -Force }
            catch { Warn "Skipped locked file: $($f.FullName)" }
        }
    }

    foreach ($e in $extensions | Where-Object dataBackedUp) {
        foreach ($area in 'Local Extension Settings', 'Sync Extension Settings') {
            $src = Join-Path $ProfileDir "$area\$($e.id)"
            if (Test-Path $src) { Copy-Store $src (Join-Path $stage "$area\$($e.id)") }
        }
        $idb = Join-Path $ProfileDir "IndexedDB\chrome-extension_$($e.id)_0.indexeddb.leveldb"
        if (Test-Path $idb) { Copy-Store $idb (Join-Path $stage "IndexedDB\chrome-extension_$($e.id)_0.indexeddb.leveldb") }
    }

    # ---------- Zip ----------
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = Join-Path $Destination "helium-backup-$stamp.zip"
    $tmpZip = "$zip.partial"
    if (Test-Path $tmpZip) { Remove-Item $tmpZip -Force }
    [IO.Compression.ZipFile]::CreateFromDirectory($stage, $tmpZip, 'Optimal', $false)
    Move-Item $tmpZip $zip -Force

    # ---------- Keep only the newest $Keep backups ----------
    Get-ChildItem $Destination -Filter 'helium-backup-*.zip' |
        Sort-Object Name -Descending |
        Select-Object -Skip $Keep |
        Remove-Item -Force

    $sizeMb = '{0:N1}' -f ((Get-Item $zip).Length / 1MB)
    $status = "OK  $stamp  $zip ($sizeMb MB, $($extensions.Count) extensions)"
}
catch {
    $status = "FAILED  $stamp  $($_.Exception.Message)"
    throw
}
finally {
    Remove-Item $stage -Recurse -Force -EA SilentlyContinue
    $log = @($status) + ($warnings | ForEach-Object { "    $_" })
    if (Test-Path $Destination) { $log | Set-Content (Join-Path $Destination 'last-run.log') -Encoding UTF8 }
    Write-Host $status
}
