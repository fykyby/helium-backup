# Dot-sourced by the other scripts. Loads config.psd1 (or the file given by -Config)
# and lets parameters passed on the command line override its values.

function Get-BackupConfig($BoundParameters) {
    $path = if ($BoundParameters.ContainsKey('Config')) { $BoundParameters['Config'] } else { Join-Path $PSScriptRoot 'config.psd1' }
    if (-not (Test-Path $path)) { throw "Config file not found: $path" }
    $config = Import-PowerShellDataFile $path

    foreach ($key in $BoundParameters.Keys) {
        if ($key -ne 'Config') { $config[$key] = $BoundParameters[$key] }
    }
    foreach ($key in 'ProfileDir', 'BrowserExe', 'Destination') {
        if ($config[$key]) { $config[$key] = [Environment]::ExpandEnvironmentVariables($config[$key]) }
    }
    if (-not $config.SkipIds) { $config.SkipIds = @() }
    return $config
}
