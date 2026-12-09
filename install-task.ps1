<#
.SYNOPSIS
  Registers (or updates) a daily Task Scheduler job that runs backup.ps1.
  If the PC is off at the scheduled time, the backup runs as soon as possible after.
  Task name and time come from config.psd1.

.EXAMPLE
  .\install-task.ps1                  # uses ScheduleTime from config.psd1
  .\install-task.ps1 -ScheduleTime 20:00
  .\install-task.ps1 -Uninstall
#>
param(
    [string]$Config,
    [string]$ScheduleTime,
    [string]$TaskName,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$overrides = @{}
foreach ($k in 'Config', 'ScheduleTime', 'TaskName') { if ($PSBoundParameters.ContainsKey($k)) { $overrides[$k] = $PSBoundParameters[$k] } }
$cfg = Get-BackupConfig $overrides

if ($Uninstall) {
    Unregister-ScheduledTask -TaskName $cfg.TaskName -Confirm:$false
    Write-Host "Removed scheduled task '$($cfg.TaskName)'."
    return
}

$script = Join-Path $PSScriptRoot 'backup.ps1'
$configArg = if ($PSBoundParameters.ContainsKey('Config')) { " -Config `"$((Resolve-Path $Config).Path)`"" } else { '' }

# conhost --headless keeps a console window from flashing up every day
$action = New-ScheduledTaskAction -Execute 'conhost.exe' `
    -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$script`"$configArg"
$trigger = New-ScheduledTaskTrigger -Daily -At $cfg.ScheduleTime
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 15)
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited

Register-ScheduledTask -TaskName $cfg.TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal `
    -Description "Backs up browser bookmarks and extension settings ($script)." -Force | Out-Null

Write-Host "Scheduled task '$($cfg.TaskName)' runs daily at $($cfg.ScheduleTime) (or at the next chance if the PC was off)."
Write-Host "Changes to config.psd1 apply on the next run, except TaskName and ScheduleTime (re-run this script for those)."
