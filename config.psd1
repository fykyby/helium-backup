# Settings for backup.ps1, restore.ps1 and install-task.ps1.
# Paths may use environment variables like %LOCALAPPDATA% or %USERPROFILE%.
# Any setting can also be overridden for one run with the matching script parameter.
@{
    # Browser profile folder (contains Bookmarks, Preferences, Extensions, ...).
    # Other Chromium browsers work too, e.g. %LOCALAPPDATA%\Google\Chrome\User Data\Default
    ProfileDir   = '%LOCALAPPDATA%\imput\Helium\User Data\Default'

    # Browser executable. Used by restore.ps1 to detect if the browser is running
    # and to open Web Store pages for missing extensions.
    BrowserExe   = 'C:\Program Files\imput\Helium\Application\chrome.exe'

    # Where backup zips are written and where restore.ps1 looks for them.
    Destination  = 'D:\nextcloud\personal\browser'

    # How many backups to keep. Older ones are deleted after each run.
    Keep         = 7

    # Extensions whose data is NOT backed up (they still appear in the extension list).
    # The ID is the long string in the extension's Web Store URL or on the extensions page.
    SkipIds      = @(
        'blockjmkbacgjkknlgpkjjiijinjdanf'  # uBlock Origin (Helium build): settings share a ~65 MB DB with filter cache
        'nngceckbapebfimnlniiiahkandclblb'  # Bitwarden: vault cache, not needed
    )

    # Scheduled task (install-task.ps1). Re-run install-task.ps1 after changing these.
    TaskName     = 'Helium backup'
    ScheduleTime = '00:00'
}
