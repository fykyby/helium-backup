# helium-backup

Automatic daily backups of [Helium](https://helium.computer/) bookmarks and extensions, for when the browser has no sync.
It also works with any other Chromium browser (Chrome, Brave, Edge, ...) once you point the config at its profile.

Passwords are not included; use a password manager for those.

## What gets backed up

Each run writes `helium-backup-<date>_<time>.zip` to the backup folder. Each zip contains:

| File | What it is |
|---|---|
| `Bookmarks` | The browser's own bookmarks file, used by `restore.ps1` |
| `bookmarks.html` | Standard bookmarks export that any browser can import |
| `extensions.md` / `extensions.json` | Installed extensions with Web Store links |
| `Local Extension Settings\<id>`, `Sync Extension Settings\<id>`, `IndexedDB\chrome-extension_<id>_0...` | Each extension's saved settings |

A typical backup is under 1 MB. Only the newest `Keep` backups are kept.

**Not included:**
- Extension code: extensions are reinstalled from the Web Store.
- Data of extensions listed in `SkipIds`: by default uBlock Origin, whose settings share one ~65 MB database with its filter cache, and Bitwarden.
- Files the browser has locked at that moment. These are listed in `last-run.log`.

## Requirements

- Windows 10/11 with Windows PowerShell 5.1 (built in). No other software is needed.

## Setup

1. Put this folder somewhere permanent. The scheduled task runs the scripts from here.
2. Edit [`config.psd1`](config.psd1):

   | Setting | Meaning |
   |---|---|
   | `ProfileDir` | Browser profile folder. Helium: `%LOCALAPPDATA%\imput\Helium\User Data\Default` |
   | `BrowserExe` | Browser executable. `restore.ps1` uses it to check whether the browser is running and to open Web Store pages |
   | `Destination` | Folder for the zips. A synced folder (Nextcloud, OneDrive, ...) keeps them off this PC |
   | `Keep` | Number of backups to keep |
   | `SkipIds` | Extension IDs whose data is not backed up |
   | `TaskName`, `ScheduleTime` | Name and daily time of the scheduled task |

   Paths can use environment variables such as `%LOCALAPPDATA%`.
   To find an extension's ID, open `chrome://extensions` in the browser and turn on developer mode.

3. Run a backup once to check that it works:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\backup.ps1
   ```
4. Create the daily task:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install-task.ps1
   ```
   If the PC is off at `ScheduleTime`, the backup runs as soon as it's back on. No window appears.

Changes to `config.psd1` apply on the next run. The exceptions are `TaskName` and `ScheduleTime`: run `install-task.ps1` again after changing those.

## Checking that it runs

- `last-run.log` in the backup folder shows the result of the last run (`OK` or `FAILED`) and any skipped files.
- In Task Scheduler, the task's *Last Run Result* should be `0x0`.
- To run it right away: `Start-ScheduledTask 'Helium backup'`

## Restoring

1. On the new or reset system, install the browser and start it once so it creates a profile.
2. Run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\restore.ps1
   ```
   This uses the newest zip in `Destination`. To use a different one, add `-Backup <path-to-zip>`.
3. If extensions are missing, the script lists them and offers to open their Web Store pages, then stops.
   Install them, close the browser, and run the script again. Extension settings only take effect for extensions that are installed.
4. With the browser closed, the script restores bookmarks and extension settings.
   Everything it replaces is moved to `User Data\pre-restore-<date>` first, so a restore can be undone.

Options:
- `-SkipBookmarks` restores only extension settings.
- `-SkipExtensionSettings` restores only bookmarks.

If bookmarks look wrong after a restore, import `bookmarks.html` from the zip instead (Bookmarks manager → Import).

**Bookmarks only, any browser:** open the zip and import `bookmarks.html`. Nothing else is needed.

## Overrides and multiple setups

Any config value can be overridden for one run with a parameter of the same name, for example:

```powershell
.\backup.ps1 -Destination E:\usb-backup -Keep 10
```

To back up a second browser or profile, copy `config.psd1` (for example to `config-chrome.psd1`), edit the copy, and pass it with `-Config`:

```powershell
.\backup.ps1 -Config .\config-chrome.psd1
.\install-task.ps1 -Config .\config-chrome.psd1    # give it a different TaskName
```

Give each setup its own `Destination`, because every setup names its zips `helium-backup-*` and only the newest `Keep` are kept in each folder.

## Uninstall

```powershell
powershell -ExecutionPolicy Bypass -File .\install-task.ps1 -Uninstall
```
Then delete this folder. Existing backups in `Destination` are not touched.

## Files

| File | Purpose |
|---|---|
| `config.psd1` | Settings |
| `backup.ps1` | Makes one backup and deletes old ones |
| `restore.ps1` | Restores a backup |
| `install-task.ps1` | Creates or removes the daily scheduled task |
| `common.ps1` | Shared config loading, used by the other scripts |
