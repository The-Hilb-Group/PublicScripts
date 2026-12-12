#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Installs / upgrades ImageRight 26R1 (Vertafore) and its companion components.

.DESCRIPTION
    Run modes (chosen from a menu when the script is run interactively):
      Option 1 - Install ImageRight Suite       : installs or upgrades ImageRight, upgrades any optional apps already installed, and applies the latest patches.
      Option 2 - Install Single ImageRight App  : installs one app from the suite (or an optional app) with its config, and applies its latest patches.
      Option 3 - Install ImageRight Updates     : applies the latest patches only.
      Option 4 - Uninstall ImageRight           : removes ImageRight, the Sagitta Launcher, and their folders (no confirmation prompt).
      Option 5 - ImageRight Health Check        : read-only quick check: the core apps (green present, yellow needs an update, red missing), other ImageRight products, and the status of each config file.
      Option 6 - ImageRight Config Update       : replaces the configs with the THGx (6.1) or RIV (6.2) set and restarts the running ImageRight services.
      Option 7 - ImageRight Permissions Check   : checks, and fixes, Users' Full Control on the ImageRight folders.
      Option 8 - Destructive ImageRight Removal : last resort if option 4 fails: deletes leftovers you select (interactive only).
    For automation, pass -Option 1, 2, 3, 4, 5, 6.1, 6.2, 7, or 8 to skip the menu (option 2 also needs -App). If no
    -Option is given and the session is not interactive (no one to answer a prompt), option 1 is used (no other
    option is ever chosen by default). Option 8 refuses to run when not interactive, because the findings must be
    reviewed. In an interactive session the menu comes back after each option finishes and keeps coming back until
    Q is chosen. With -Option (or when not interactive) the script runs that one option and exits.

    Flow (option 1; option 3 runs only steps 1 and 9, numbered 1-2 on the console):
      1. Pre-checks (admin, C:\Temp, running apps)
      2. Check every core app (the nine suite apps plus the Sagitta Launcher): each must be installed and on its
         expected version. If all are current, steps 3-7 are skipped but the optional apps and patching
         (steps 8-9) still run. If any is missing or behind, only those apps go through steps 3-7. Also checks
         which optional apps (Scanner, Enterprise Management Console, Workflow Studio) are installed and need
         upgrading
      3. Reuse an existing installer zip if its SHA-256 matches (e.g., left over from an interrupted run);
         otherwise download the installer zip from the Azure cloud URL (BITS first, Invoke-WebRequest as
         fallback) and verify its SHA-256 hash. The config package (when an app being upgraded has a config
         file) is downloaded in the same step, and so is the optional app package when an optional app needs
         upgrading (all SHA-256 verified)
      4. Expand archive and confirm the MSIs of the apps being upgraded exist, and that the config package
         holds their config files (all verified before anything is uninstalled)
      5. Uninstall only the apps being upgraded (an app that isn't installed has nothing to remove)
      6. Install those apps' MSIs in the required order (each logged)
      7. Install the matching configs (THGx or RIV, see Configuration install) for the upgraded apps that
         have a config file, check them, restart the installer service if it was upgraded, and apply folder
         permissions (both ImageRight folders)
      8. Upgrade the optional apps that are already installed and below their expected version (Scanner,
         Enterprise Management Console, Workflow Studio). Each gets its MSI from the optional app package
         and its config from the config package. Apps that are not installed are never installed here (use
         option 2)
      9. Apply the latest ImageRight patches (.msp) on every run: first detect which ImageRight apps are
         installed (if none, stop here without downloading anything), then discover the patches for those
         apps on the vendor release notes page, check this machine, and download, install, verify, and clean
         up only what is needed. After every patch run the IrPsPrintService service is restarted (or
         started if it isn't running)
     10. Cleanup (always runs)

    Exit codes:  0 = success / already current,  3010 = success, reboot required,  1 = failure
                 Patch failures are logged as warnings and do NOT change the exit code; the base install
                 result decides it (3010 is still returned if a patch requires a reboot). A failed optional
                 app upgrade in option 1 does make the exit code 1 (after patching has still run).
                 Quitting from the menu exits 0 if no option was run; otherwise it exits with the exit code
                 of the last option that ran.
                 Option 2: 0 = installed (or already current), 3010 = reboot required, 1 = failure. Patch
                 failures are warnings only, as in option 1.
                 Option 4: exits 1 if any product failed to uninstall or any folder could not be fully deleted.
                 Options 5 and 6: 0 = every config passes the check, 1 = any config issue or update error.
                 Option 7: 0 = Users have Full Control on both folders (already, or after applying it),
                 1 = a folder is missing or the permission could not be applied.
                 Option 8: 0 = nothing found, nothing selected, or everything selected was removed;
                 1 = any selected item failed to delete, or the session was not interactive.

.PARAMETER Option
    Runs one option without the menu (see Run modes above): 1 = Install ImageRight Suite, 2 = Install Single ImageRight
    App (with -App), 3 = Install ImageRight Updates, 4 = Uninstall ImageRight, 5 = Health Check, 6.1 / 6.2 = Config
    Update (THGx / RIV), 7 = Permissions Check, 8 = Destructive Removal. If omitted, the menu is shown; in a
    non-interactive session option 1 runs.

.PARAMETER App
    The app option 2 installs (the menu asks if it is left out; -App on its own means option 2): IRDocumentConverter,
    ImageRight.PDFPrinter, IRDesktop, FrontEnd, IRConnect, IRAdobePlugin, IRMicrosoftAddin, IRInstallerService,
    IRBrowserPlugin, IRScanner, or IRAdminApps (the Enterprise Management Console and Workflow Studio).

.PARAMETER SkipPatches
    Skips the patching step of options 1 and 2.

.PARAMETER riv
    Options 1 and 2: installs the RIV configs. Without it each machine keeps the config set it already has
    (THGx for a new install).

.EXAMPLE
    .\ImageRight-Toolkit.ps1
    Shows the menu.

.EXAMPLE
    .\ImageRight-Toolkit.ps1 -Option 1
    Installs or upgrades ImageRight (and any optional apps already installed), then applies the latest patches,
    with no menu. Use this form for automation.

.EXAMPLE
    .\ImageRight-Toolkit.ps1 -Option 1 -riv
    The same, but forces the RIV configs instead of keeping the machine's existing set.

.EXAMPLE
    .\ImageRight-Toolkit.ps1 -Option 2 -App IRDesktop
    Installs just the Desktop Client (and its config), then applies its latest patches.

.EXAMPLE
    .\ImageRight-Toolkit.ps1 -Option 3
    Applies the latest ImageRight patches only.

.NOTES
    Version      : 2.0.0
    Baseline date: 2026-10-12
    Target       : ImageRight 26R1 (Vertafore)

    Baseline behavior - changes from here should bump the version and be logged below:
      - Download is verified by SHA-256 hash against $ExpectedSha256 (no size comparison against the server).
        A hash mismatch fails the download immediately (no retry). The hash must be updated whenever the
        installer package changes.
        If the hash is missing/invalid the script refuses to download (fails closed).
        The config package is verified the same way against $ConfigExpectedSha256 (also fails closed, and
        must be updated whenever the config package changes).
      - BUILTIN\Users keeps FullControl on 'C:\Program Files (x86)\ImageRight' and 'C:\ProgramData\ImageRight'
        (Vertafore requirement); the install flow (option 1) applies it to both folders.
      - Install order of MSIs is critical and must not change ($CoreApps is in install order).
      - Browser extension policy push is disabled ($InstallBrowserExtensions = $false).
      - Expected versions are variables in the settings ($SuiteMinVersion 26.1, $DocConverterMinVersion 9.0,
        $SagittaMinVersion 1.5; an app is current on that major.minor or later). Update them when versions change.

    Run modes:
      - Menu and automation: an interactive run shows the menu and returns to it after each option until Q. With
        -Option, or when not interactive, the script runs that one option and exits (option 1 if no -Option was
        given). A plain -Option 6 asks which config set (interactive only); automation uses 6.1 or 6.2. State is
        reset for every run, and the log in $LogPath is appended to after the first run.
      - Option 1 (install) is the full flow described above, including the optional app upgrades and patching.
      - Option 2 (single app) installs one app. Interactively a menu lists the nine suite apps by name (1-9) and 0 for the
        optional apps (the Scanner, or the Enterprise Management Console and Workflow Studio together); automation
        passes -App. An app that is not
        installed is installed; one installed below the version being installed is uninstalled and reinstalled; one
        already at or above it is skipped. An app that has a config file gets that config installed too (see
        Configuration install). The patch step then runs for just that app (an app with no patch skips it);
        -SkipPatches skips it.
      - Option 3 (updates) only runs the patch step: no version check, download, or install, and no cleanup lines.
      - Option 4 (uninstall) stops ImageRight, uninstalls ImageRight and the Sagitta Launcher, and deletes
        $ForceRemoveFolders. It continues past individual failures, then exits 1 if anything failed. Per-user
        data (AppData, HKCU) is not touched. Confirm the Sagitta Launcher's Add/Remove Programs name matches
        $SagittaDisplayNamePattern before relying on it.
      - Option 5 (health check) is a short, read-only report. It always looks for the core apps ($CoreApps: the nine
        suite apps in $BaseApps plus the Sagitta Launcher, found by their Add/Remove Programs names) and shows each
        with its version: green when present, yellow when it is below the app's version line (26.1.* for the suite
        apps, 9.0.* for the Document Converter, 1.5.* for the Sagitta Launcher; the settings variables), and red as NOT
        INSTALLED when missing. Any other ImageRight products (Add/Remove Programs entries named ImageRight) are
        listed with their versions too (the optional apps are held to 26.1.*, the rest are always green). Then comes one line per config in $IRConfigFiles with the database
        it points to ($ConfigDatabases) or its problem; configs for companion apps that aren't installed share a
        single line. A missing core app or core config fails the check; a multi-database file or an absent companion
        app does not. Apps that need an update are named in the result area ("PASS - 2 app(s) need to be updated" or
        a note under FAIL) but do not change the exit code. Exit 0 = pass, 1 = any issue. (The detailed per-file report is what the install and config
        update options write to the log.)
      - Option 6 (config update) downloads the config package, backs up each present config to
        $ConfigBackupRoot\<timestamp>, replaces it with the THGx (6.1) or RIV (6.2) file, then re-runs the check.
        After the files are replaced, every running ImageRight service (name or display name contains ImageRight, plus
        $PrintServiceName) is restarted; services that aren't running are left alone and a restart problem is only a
        warning. The downloaded package is removed afterward (set $ConfigKeepPackage to keep it). Exit 0 = success,
        1 = any update error or failed re-check.
      - Option 7 (permissions check) verifies that BUILTIN\Users has Full Control on the ImageRight folders and
        applies it with the same routine the install flow uses where it is missing. A missing folder fails the
        check. It needs no prompts, so it works non-interactively. Exit 0 = pass, 1 = any problem.
      - Option 8 (destructive removal) is the last resort when option 4 fails. It does not run any uninstaller: it
        scans by name (starting with $DeepRemoveTerms, plus names found in Add/Remove Programs) for files, registry
        keys, Windows Installer registrations, and services, lists the findings with nothing selected, and
        permanently deletes the ones you choose (no backup). Nothing inside C:\Windows is ever deleted (including
        through junctions or links), matching scheduled tasks are only listed, and $DeepExcludeNames (SharedAccess,
        shpamsvc) is never offered. Interactive sessions only. Exit 0 = nothing found, nothing selected, or all
        removed; 1 = any failure.

    Configuration install (option 1):
      - The installer zip no longer contains config files. Option 1 downloads the config package
        ($ConfigPackageUrl) and installs the matching configs (see below), using the
        same logic as option 6 (Update-ImageRightConfigs), except that nothing is backed up: each present
        config (the defaults the MSIs just installed) is simply overwritten from the package folder, since
        those defaults hold nothing worth keeping. A missing required config is
        copied in; companion configs for apps that aren't installed are skipped. For an install the missing
        folder (for example C:\ProgramData\ImageRight\Integration) is created.
      - The config package is downloaded, extracted, and checked for the config files of the apps being upgraded in
        steps 3-4, before anything is uninstalled, so a missing package never leaves a machine without them. Step 7
        then installs those configs and re-checks them; any error or failed check stops the run with exit code 1.
        Only the configs of the apps just upgraded are touched. The downloaded package is removed during cleanup. (Option 6 still backs up before replacing.)
      - Which set is installed: -riv forces RIV. Otherwise, before anything is removed, the script reads the config
        files already on the machine (the $IRConfigFiles entries, using the $ConfigDatabases strings): all THGx
        means the THGx set, all Riverlands means the RIV set, so an upgrade keeps each machine on its own database.
        With no existing configs it installs THGx. Option 2 uses the same rule for an app that has a config file.
        If the existing configs match no single set (a multi-database instance, a database with no set such as
        THG3, an unreadable file, or a mix of databases), option 1 saves them to $ConfigBackupRoot\upgrade-<timestamp>
        and puts the files of the upgraded apps back after the install instead of replacing them (option 2 warns and uses
        THGx). Option 6 and -riv are how to move a machine to a different set. -riv is valid with options 1 and 2.

    Console output and the log:
      - The console is kept short: step headers, the key milestones (the version decision, what is being
        downloaded, installed, or removed, and each result), every warning and error, and a one-line summary for
        the config and patch work (for example "THGx configs: 4 replaced, 1 copied, 4 skipped, 0 error(s)" and
        "Patching: 3 installed, 4 already installed, 0 failed"). Everything else is hidden from the console.
      - Nothing is lost: $LogPath (C:\Temp\Debug.txt) receives ALL output with a timestamp and level on every
        line (STEP / INFO / OK / WARN / OUT), including the per-file config reports, the config check, the patch
        discovery details and summary table, and every message hidden from the console. The first run of a
        session overwrites it; later runs from the menu append. msiexec also keeps its own verbose log for each
        MSI in $MsiLogFolder.
      - Add -Verbose to put every message back on the console (the log is the same either way). Options 5
        (health check) and 7 (permissions check) are reports, so they still print their full report on the console.
      - When a hidden report finds a problem the console shows a warning with the count and the log path.
      - Patch and config package downloads show the file name and its size ("Downloaded IRDesktop.Patch.....msp
        (12.3 MB)", "Downloaded IR-Configs.zip (480 KB)") instead of BITS progress lines; the BITS progress is
        still written to the log. The installer and optional app packages are large, so they keep their progress.

    Packages and optional apps:
      - Option 2 installs from two downloads. The nine suite MSIs (IRDocumentConverter, ImageRight.PDFPrinter,
        IRDesktop, FrontEnd, IRConnect, IRAdobePlugin, IRMicrosoftAddIn, IRInstallerService, IRBrowserPlugin) come
        from the installer package ($ZipUrl). The optional apps (IRScanner, IRAdmin, IRWFStudio) come from a separate
        package ($AdminZipUrl, extracted to $AdminFolder). Both are SHA-256 verified ($ExpectedSha256,
        $AdminExpectedSha256). $BaseApps and $OptionalApps list each app's MSI, the config entries it owns in
        $IRConfigFiles, and its patch prefix.
      - Apps with a config file: IRDesktop, IRInstallerService, IRConnect, FrontEnd (the two AMS360 Link files),
        IRScanner, IRAdmin (the EMC config), and IRWFStudio. The config is copied from the config package (the set the
        machine already uses, or RIV with -riv), creating its folder if needed, without a backup. The other apps have
        no config file. IRDocumentConverter, ImageRight.PDFPrinter, and IRInstallerService have no patch defined.
      - The product name is read from the MSI to find an installed copy. An installed copy is current when it is on
        the app's version line or later (MinVersion: 26.1.* for most apps, 9.0.* for the Document Converter), so a
        patched build counts as current and the app is skipped; anything older is uninstalled and reinstalled.
      - Option 1 never installs an optional app that isn't there. In step 2 it checks each installed one: only those
        below $SuiteMinVersion (26.1.*) are upgraded (the core upgrade leaves the optional apps alone). Their package
        is downloaded and verified in steps 3-4, before anything is removed, and step 8 installs them and their configs.
        A failure there is a warning that still lets patching run, but it makes the run exit 1.

    Patching (Step 9):
      - Runs on every execution, after the base install (or on its own when ImageRight is already
        current). Finds the newest patch for each ImageRight component on the vendor release notes page
        ($PatchReleaseNotesUrl) and applies only what is missing on this machine.
      - Option 2 runs this same step after installing, limited to the patches for the app it installs. Patches for
        other apps are not looked up or downloaded.
      - Required components (expected everywhere) log a warning if the base app is missing; optional
        components are skipped quietly when the base app is not installed.
      - Detection gate: the base apps are detected first. If none are installed, the step ends before the
        release notes page is even fetched. Patches for apps that aren't installed are never looked up,
        downloaded, or checked.
      - Patches are not hash-verified: they come from a known-good vendor source and the vendor page
        publishes no hashes. The .msp is validated by reading its patch metadata before it is applied,
        and every apply is verified against Windows Installer's patch registration afterward.
      - $PatchRegisteredNames maps each patch prefix to the display name Windows registers for it
        (e.g. 'ImageRight Desktop Patch'), so the name note in the console only appears when an .msp
        registers under an unexpected name. The name carries no version, so it is NOT used to skip a
        download; whether a patch is applied is always decided by its patch code.
      - Options 1 and 3: after every patch run (whether or not any patch was installed) the $PrintServiceName service
        is restarted when it is running and started when it is not. A problem with the service is a warning only.
        Nothing is done to the service with -SkipPatches or in option 2.
      - Patch failures are logged as warnings and do not change the exit code. Failed .msp files are kept
        in $PatchDestination for investigation. Use -SkipPatches to skip this step.
      - Patch msiexec logs are written to $MsiLogFolder alongside the base install logs.

    Download source:
      - All installs download from the Azure cloud URL ($ZipUrl).
      - BITS (Start-BitsTransfer) is tried first, with progress reported to the console. If BITS is
        unavailable or fails, the script falls back to Invoke-WebRequest. After a BITS failure, BITS is
        skipped for the rest of the run. The SHA-256 check applies regardless of download method.

    Change log (option numbers in the 1.x entries are the numbers of their time; see 2.0.0 for the mapping):
      1.0.0  2026-10-12  Initial commit.
      1.1.0  2026-10-20  - Downloads use BITS with Invoke-WebRequest as a fallback (and a -TestBits switch, removed in 2.0.0).
                         - Patching step: finds the latest ImageRight patches (.msp) on the vendor release notes page,
                           checks the machine first, and installs only what is needed. Runs on every execution;
                           failures are warnings; -SkipPatches skips it.
                         - Run-mode menu with -Option (1 = updates, 2 = install; non-interactive runs use 2), plus a
                           force-uninstall option (3).
                         - Fixes: patch/product code packing, and an error when quitting from the menu.
      1.2.0  2026-10-23  - Config check (4) and config update (5.1 THGx / 5.2 RIV) options.
                         - Patching is gated on detecting the base apps first, so nothing is downloaded for apps that
                           aren't installed.
                         - The menu loops until Q; run logic moved into Invoke-RunMode with per-run state; options
                           1, 4, and 5 print no cleanup lines.
      1.3.0  2026-11-04  - Destructive removal option (7): deletes selected ImageRight/Sagitta leftovers without running
                           uninstallers; never touches C:\Windows; SharedAccess and shpamsvc are never offered.
                         - Config checker reports whether each app is installed and checks AMS360Link.exe.config
                           (the "AMS360 Pointer"); permissions check option (6) for BUILTIN\Users Full Control, which
                           the install flow now applies to both ImageRight folders.
                         - Configs come from a separate config package (THGx by default, RIV with -riv) instead of the
                           installer zip, fetched and verified before the uninstall; the install flow does not back up
                           the default configs.
      2.0.0  2026-12-04  Major rewrite into an ImageRight toolkit for 26R1.
                         - Updated for the 26R1 release (package, release notes, hashes, required version, labels); the
                           script file is now ImageRight-Toolkit.ps1.
                         - Option 1 now looks at every core app, not just ImageRight Desktop, and only the apps that are
                           missing or below their expected version are uninstalled and reinstalled (in install order),
                           with configs for just those apps. The expected versions (26.1, 9.0 for the Document
                           Converter, 1.5 for the Sagitta Launcher) are variables in the settings.
                         - Menu reworked: 1 Install ImageRight Suite, 2 Install Single ImageRight App (any one app in the
                           suite, or the optional apps, chosen from a submenu or with -App), 3 Install ImageRight
                           Updates, 4 Uninstall, 5 Config Check, 6 Config Update (6.1 THGx / 6.2 RIV), 7 Permissions
                           Check, 8 Destructive Removal. Old numbers (1.x): update is now 3, install is now 1, and
                           old 3 = 4, 4 = 5, 5 = 6, 6 = 7, 7 = 8.
                         - Optional apps (Scanner, Enterprise Management Console, Workflow Studio) come from a SHA-256
                           verified package: option 1 upgrades the ones already installed (new step 8). Option 2
                           installs one app, installs its config file if it has one, and patches just that app; an
                           app already on its version line (26.1.*, or 9.0.* for the Document Converter) is skipped.
                           -SkipPatches works with options 1 and 2.
                         - Configs: the config package is SHA-256 verified, and an upgrade keeps each machine on its
                           existing THGx or RIV set (-riv forces RIV; configs that match neither are kept as they are).
                         - Compact console output with a full log in $LogPath; -Verbose shows everything.
                         - Option 5 is now a short health check: the core apps with their versions (green when present,
                           yellow when below its version line and called out in the result, red and failing the
                           check when missing), other ImageRight products, and one line per config file (the detailed
                           config report still goes to the log).
                         - Options 1 and 3 restart (or start) the IrPsPrintService service after every patch run, and option 6
                           restarts the running ImageRight services after it replaces the configs.
                         - Removed -TestBits (a BITS failure already falls back to Invoke-WebRequest).
#>

[CmdletBinding()]
param(
    [ValidateSet('1', '2', '3', '4', '5', '6', '6.1', '6.2', '7', '8')][string]$Option,
    [ValidateSet('IRDocumentConverter', 'ImageRight.PDFPrinter', 'IRDesktop', 'FrontEnd', 'IRConnect', 'IRAdobePlugin',
                 'IRMicrosoftAddin', 'IRInstallerService', 'IRBrowserPlugin', 'IRScanner', 'IRAdminApps')][string]$App,
    [switch]$SkipPatches,
    [switch]$riv
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

# ----------------------------------------------------------------------------
# Settings
# ----------------------------------------------------------------------------
$ScriptVersion    = '2.0.0'                       # Keep in sync with Version in .NOTES above
$AppDisplayName   = 'ImageRight Desktop'          # Must match DisplayName in Add/Remove Programs exactly
# --- Expected versions (change these when the versions change) ---
# An installed app is current when it is on this major.minor or later (26.1 means 26.1.*). Used by option 1 (which core
# apps need to be installed or upgraded), option 2 (skip an app that is already current), and the health check.
$SuiteMinVersion        = [version]'26.1'         # the ImageRight suite apps and the optional apps
$DocConverterMinVersion = [version]'9.0'          # the Document Converter has its own numbering
$SagittaMinVersion      = [version]'1.5'          # the Sagitta Launcher
$TempRoot         = 'C:\Temp'
$ZipUrl           = 'https://eusthginfrastructure.blob.core.windows.net/thg-software-deploy/26R1.zip'
$ExpectedSha256   = 'AB002070C68B04F640E7CF348D8ADE8F165A09C979C2A7194E20AF0DF87B1D1F'   # SHA-256 of 26R1.zip; update with every package change
$ZipPath          = Join-Path $TempRoot '26R1.zip'
$InstallerFolder  = Join-Path $TempRoot 'IR26R1'
$MsiLogFolder     = Join-Path $TempRoot 'ImageRightInstallLogs'
$LogPath          = Join-Path $TempRoot 'Debug.txt'            # Receives ALL output (the console only shows the key lines)
$IRFolderPath     = 'C:\Program Files (x86)\ImageRight'
$IRServiceName    = 'ImageRightInstallerService'
$PrintServiceName = 'IrPsPrintService'          # restarted (or started) after the patch step of options 1 and 3

# --- ImageRight folder permissions (option 7) ---
$IRPermissionSid     = 'S-1-5-32-545'            # BUILTIN\Users must have Full Control on the folders below (Vertafore requirement)
$IRPermissionFolders = @(
    'C:\Program Files (x86)\ImageRight',
    'C:\ProgramData\ImageRight'
)
$DownloadRetries  = 3
$BitsJobName      = 'ImageRight26R1Download'
$BitsNoProgressTimeoutSec = 120                  # Fail the BITS transfer if no bytes move for this long
$BitsReportIntervalSec    = 10                   # How often BITS progress is printed to the console

# --- ImageRight patching (Step 9) ---
$PatchReleaseNotesUrl     = 'https://help.vertafore.com/imagerightbrowserclient/content/releasenotes_26r1.htm'
$PatchDestination         = 'C:\Temp\IR_Patches'
$PatchSkipOptional        = $false               # $true = don't process the optional list at all
$PatchCleanupDelaySeconds = 5                    # Wait before cleanup (and between retries) so file locks can clear
$PatchCleanupRetries      = 3                    # How many times to try deleting a locked file
$RunStamp                 = Get-Date -Format 'yyyyMMdd_HHmmss'

# Patch prefix -> Programs and Features display name of the base app. Processed in this order.
# Wildcards are allowed in the display name (e.g. 'ImageRight Desktop*').
# Required: expected on every machine. A missing base app is logged as a warning and the patch is skipped.
$PatchRequiredApps = [ordered]@{
    'FrontEnd.Patch'         = 'ImageRight Front End Integration'
    'IRMicrosoftAddIn.Patch' = 'ImageRight Microsoft Add In'
    'IRConnect.Patch'        = 'ImageRight Connect'
    'IRDesktop.Patch'        = 'ImageRight Desktop'
    'IRAdobe.Patch'          = 'ImageRight Adobe Plug-In'
    'IRBrowser.Patch'        = 'ImageRight Browser Plug-in'
}

# Optional: only patched if the base app is installed; skipped quietly if not.
$PatchOptionalApps = [ordered]@{
    'IRWFStudio.Patch' = 'ImageRight Workflow Studio'
    'IRAdmin.Patch'    = 'Imageright Enterprise Management Console'
    'IRScanner.Patch'  = 'ImageRight Scanner'
}

# Patch prefix -> the display name Windows Installer registers for that patch (shown under
# "View installed updates" and read from the .msp's own metadata). Used only to recognise the patch by
# name: the console note about a name mismatch appears only if an .msp registers under a different name.
# The name has no version in it, so it is not used to skip downloads. Prefixes without an entry fall back
# to comparing against the patch file name from the release notes.
$PatchRegisteredNames = @{
    'FrontEnd.Patch'         = 'ImageRight Front End Integration Patch'
    'IRMicrosoftAddIn.Patch' = 'ImageRight Microsoft Add In Patch'
    'IRConnect.Patch'        = 'ImageRight Connect Patch'
    'IRDesktop.Patch'        = 'ImageRight Desktop Patch'
    'IRAdobe.Patch'          = 'ImageRight Adobe Patch'
    'IRBrowser.Patch'        = 'ImageRight Browser Patch'
    'IRWFStudio.Patch'       = 'ImageRight Workflow Studio Patch'
    'IRAdmin.Patch'          = 'ImageRight Enterprise Management Console Patch'
    'IRScanner.Patch'        = 'ImageRight Scanner Patch'
}

# --- Force uninstall (option 4) ---
$SagittaDisplayNamePattern = '*Sagitta*Launcher*'   # Add/Remove Programs name of the Sagitta Launcher (wildcards ok)
$ForceRemoveFolders        = @(
    'C:\Program Files (x86)\ImageRight',
    'C:\ProgramData\ImageRight'
)
$ForceRemoveRetries        = 3                      # Attempts to delete a folder whose files are locked
$ForceRemoveDelaySeconds   = 5

# --- IR configuration check / update (options 5 and 6) ---
$ConfigPackageUrl      = 'https://eusthginfrastructure.blob.core.windows.net/thg-software-deploy/IR-Configs.zip'
$ConfigExpectedSha256  = '6DD3F1C197F50EA82E11D001FCEF511795D20E21E77455CA0D314EC5BDF462CE'   # SHA-256 of IR-Configs.zip; update with every config package change
$ConfigZipPath         = Join-Path $TempRoot 'ImageRightConfigs.zip'
$ConfigExtractPath     = Join-Path $TempRoot 'ImageRightConfigs'
$ConfigBackupRoot      = Join-Path $TempRoot 'ImageRightConfigBackup'
$ConfigKeepPackage     = $false                  # $true = leave the downloaded zip and extracted files in place (troubleshooting)

# Identifying string (case-insensitive, literal match) -> database name
$ConfigDatabases = [ordered]@{
    '3033888'  = 'THGx'
    '1005220'  = 'Riverlands'
    '1019668a' = 'THG3'
}

# Database name found in an existing config -> config package profile. A database with no entry here (for example THG3)
# has no config set in the package, so an existing config that points to it is kept as it is during an upgrade.
$ConfigDatabaseProfiles = @{
    'THGx'       = 'THGx'
    'Riverlands' = 'RIV'
}

# Update option -> folder name inside the config package
$ConfigPackageFolders = @{
    'THGx' = 'THGx'
    'RIV'  = 'RIV'
}

# Required = core app; its config must exist on all devices. Optional = companion app config. AppName = the Add/Remove
# Programs name of the app (wildcards ok), used to report whether the app is installed. (AMS360 Link is an integration
# installed with the Front End Integration app, so it uses that app's name; the same goes for its secondary
# AMS360Link.exe.config.)
# RequiredText = a literal string the file must contain. A config with RequiredText is checked for that text instead of
# a database string (use it for files that don't point to a database).
$IRConfigFiles = @(
    [PSCustomObject]@{ Name = 'ImageRight Desktop';              Required = $true;  AppName = 'ImageRight Desktop'; Path = 'C:\Program Files (x86)\ImageRight\Clients\imageright.desktop.exe.config' }
    [PSCustomObject]@{ Name = 'ImageRight Installer Service';    Required = $true;  AppName = 'ImageRight Installer Service'; Path = 'C:\Program Files (x86)\ImageRight\InstallerService\IRInstallerService.exe.config' }
    [PSCustomObject]@{ Name = 'ImageRight Connect';              Required = $true;  AppName = 'ImageRight Connect'; Path = 'C:\Program Files (x86)\ImageRight\IRConnect\ImageRight.Connect.exe.config' }
    [PSCustomObject]@{ Name = 'ImageRight AMS360 Link';          Required = $true;  AppName = 'ImageRight Front End Integration'; Path = 'C:\ProgramData\ImageRight\Integration\AMS360Link.config' }
    [PSCustomObject]@{ Name = 'ImageRight AMS360 Link (exe config)'; Required = $true;  AppName = 'ImageRight Front End Integration'; Path = 'C:\ProgramData\ImageRight\Integration\AMS360Link.exe.config'; RequiredText = '<value>C:\ProgramData\ImageRight\Integration\AMS360Link.config</value>' }
    [PSCustomObject]@{ Name = 'ImageRight EMC';                  Required = $false; AppName = 'Imageright Enterprise Management Console'; Path = 'C:\Program Files (x86)\ImageRight\Clients\imageright.emc.exe.config' }
    [PSCustomObject]@{ Name = 'ImageRight Workflow Studio';      Required = $false; AppName = 'ImageRight Workflow Studio'; Path = 'C:\Program Files (x86)\ImageRight\Clients\imageright.workflow.studio.exe.config' }
    [PSCustomObject]@{ Name = 'ImageRight Scanner';              Required = $false; AppName = 'ImageRight Scanner'; Path = 'C:\Program Files (x86)\ImageRight\Clients\imageright.scanner.exe.config' }
    [PSCustomObject]@{ Name = 'ImageRight Configuration Editor'; Required = $false; AppName = 'ImageRight Configuration Editor'; Path = 'C:\Program Files (x86)\ImageRight\Clients\imageright.configuration.editor.exe.config' }
)

# --- Optional apps: Scanner, Enterprise Management Console, Workflow Studio (option 2, and the option 1 upgrade) ---
$AdminZipUrl         = 'https://eusthginfrastructure.blob.core.windows.net/thg-software-deploy/IR26R1-Admin.zip'
$AdminExpectedSha256 = '06B9CCB9C42A6BDE69450F48C5491CE9107F6C183F1D0B7892BF62C6D52EE479'   # SHA-256 of IR26R1-Admin.zip; update with every package change
$AdminZipPath        = Join-Path $TempRoot 'IR26R1-Admin.zip'
$AdminFolder         = Join-Path $TempRoot 'IR26R1-Admin'          # the zip extracts to this folder, which holds the MSIs


# Key = short id. Name = display name for messages. AppName = Add/Remove Programs name (wildcards ok). Msi = file in the
# admin package folder. ConfigNames = the $IRConfigFiles entries (by Name) that belong to the app. PatchPrefix = the prefix in
# $PatchOptionalApps, used to patch just this app after option 2. Package = which download holds the MSI. MinVersion = the
# version line the app should be on: an installed copy at that major.minor or later (26.1.*) is current.
$OptionalApps = @(
    [pscustomobject]@{ Key = 'Scanner';  Name = 'ImageRight Scanner';                       AppName = 'ImageRight Scanner';                       Msi = 'IRScanner.msi';  ConfigNames = @('ImageRight Scanner');         PatchPrefix = 'IRScanner.Patch'; Package = 'Admin'; MinVersion = $SuiteMinVersion }
    [pscustomobject]@{ Key = 'Admin';    Name = 'ImageRight Enterprise Management Console'; AppName = 'Imageright Enterprise Management Console'; Msi = 'IRAdmin.msi';    ConfigNames = @('ImageRight EMC');             PatchPrefix = 'IRAdmin.Patch'; Package = 'Admin'; MinVersion = $SuiteMinVersion }
    [pscustomobject]@{ Key = 'WFStudio'; Name = 'ImageRight Workflow Studio';               AppName = 'ImageRight Workflow Studio';               Msi = 'IRWFStudio.msi'; ConfigNames = @('ImageRight Workflow Studio'); PatchPrefix = 'IRWFStudio.Patch'; Package = 'Admin'; MinVersion = $SuiteMinVersion }
)

# Apps option 2 can install one at a time from the installer package ($ZipUrl). Msi = file in $InstallerFolder. The
# name used to find an installed copy, and the version it must reach, are read from the MSI itself. ConfigNames = the
# $IRConfigFiles entries installed with the app (none for an app without a config file). PatchPrefix = the prefix in
# $PatchRequiredApps used to patch just this app ($null = no patch is defined for it). MinVersion = the version line the
# app should be on: an installed copy at that major.minor or later is current (26.1 means 26.1.*; the Document Converter
# has its own numbering, 9.0.*).
$BaseApps = @(
    [pscustomobject]@{ Key = 'IRDocumentConverter';   Name = 'ImageRight Document Converter'; Msi = 'IRDocumentConverter.64.msi';   Package = 'Installer'; MinVersion = $DocConverterMinVersion; ConfigNames = @();                                                                    PatchPrefix = $null }
    [pscustomobject]@{ Key = 'ImageRight.PDFPrinter'; Name = 'ImageRight PDF Printer';        Msi = 'ImageRight.PDFPrinter.64.msi'; Package = 'Installer'; MinVersion = $SuiteMinVersion; ConfigNames = @();                                                                    PatchPrefix = $null }
    [pscustomobject]@{ Key = 'IRDesktop';             Name = 'ImageRight Desktop';            Msi = 'IRDesktop.msi';                Package = 'Installer'; MinVersion = $SuiteMinVersion; ConfigNames = @('ImageRight Desktop');                                         PatchPrefix = 'IRDesktop.Patch' }
    [pscustomobject]@{ Key = 'FrontEnd';              Name = 'ImageRight Front End Integration'; Msi = 'FrontEnd.msi';                 Package = 'Installer'; MinVersion = $SuiteMinVersion; ConfigNames = @('ImageRight AMS360 Link', 'ImageRight AMS360 Link (exe config)'); PatchPrefix = 'FrontEnd.Patch' }
    [pscustomobject]@{ Key = 'IRConnect';             Name = 'ImageRight Connect';            Msi = 'IRConnect.msi';                Package = 'Installer'; MinVersion = $SuiteMinVersion; ConfigNames = @('ImageRight Connect');                                         PatchPrefix = 'IRConnect.Patch' }
    [pscustomobject]@{ Key = 'IRAdobePlugin';         Name = 'ImageRight Adobe Plug-In';      Msi = 'IRAdobePlugin.msi';            Package = 'Installer'; MinVersion = $SuiteMinVersion; ConfigNames = @();                                                                    PatchPrefix = 'IRAdobe.Patch' }
    [pscustomobject]@{ Key = 'IRMicrosoftAddin';      Name = 'ImageRight Microsoft Add In';   Msi = 'IRMicrosoftAddIn.msi';         Package = 'Installer'; MinVersion = $SuiteMinVersion; ConfigNames = @();                                                                    PatchPrefix = 'IRMicrosoftAddIn.Patch' }
    [pscustomobject]@{ Key = 'IRInstallerService';    Name = 'ImageRight Installer Service';  Msi = 'IRInstallerService.msi';       Package = 'Installer'; MinVersion = $SuiteMinVersion; ConfigNames = @('ImageRight Installer Service');                               PatchPrefix = $null }
    [pscustomobject]@{ Key = 'IRBrowserPlugin';       Name = 'ImageRight Browser Plug-in';    Msi = 'IRBrowserPlugin.msi';          Package = 'Installer'; MinVersion = $SuiteMinVersion; ConfigNames = @();                                                                    PatchPrefix = 'IRBrowser.Patch' }
)

# The core apps, IN INSTALL ORDER (the order is critical and must not change): the suite apps above, with the Sagitta
# Launcher between the Installer Service and the Browser Plugin (it is not offered one at a time by option 2). Option 1
# installs or upgrades the ones that are missing or behind, in this order, and the health check looks for all of them.
# AppName = the Add/Remove Programs name (wildcards ok) when it differs from Name.
# 1638 = another version of this product is already installed; not an error for the launcher.
$SagittaLauncher = [pscustomobject]@{ Key = 'SagittaLauncher'; Name = 'Sagitta Launcher'; AppName = $SagittaDisplayNamePattern; Msi = 'Sagitta.Launcher.msi'; Package = 'Installer'; ConfigNames = @(); PatchPrefix = $null; MinVersion = $SagittaMinVersion; ExtraOkCodes = @(1638) }
$CoreApps = @($BaseApps[0..7]) + @($SagittaLauncher) + @($BaseApps[8])

# --- Destructive removal (option 8) ---
# Name prefixes matched (case-insensitive) against files, folders, registry keys, services, and scheduled
# tasks. Names and install folders found in Add/Remove Programs are added to these automatically.
$DeepRemoveTerms = @('ImageRight', 'Sagitta Launcher')

# Search terms that are too generic to match on.
$DeepGenericTerms = @(
    'Microsoft', 'Windows', 'Common Files', 'Intel', 'AMD', 'NVIDIA', 'Google', 'Apple',
    'Packages', 'Temp', 'Programs', 'Installer', 'Setup', 'Update', 'Updater', 'Driver',
    'Drivers', 'Classes', 'Policies', 'Clients', 'RegisteredApplications', 'WOW6432Node',
    'ODBC', 'bin', 'app', 'x64', 'x86', 'current', 'Program Files', 'Microsoft Corporation'
)

# Folders that must never be flagged for deletion themselves.
$DeepProtectedPaths = @(
    $env:SystemDrive, $env:windir, $env:ProgramFiles, ${env:ProgramFiles(x86)},
    $env:ProgramData, $env:APPDATA, $env:LOCALAPPDATA, "$env:LOCALAPPDATA\Programs",
    $env:USERPROFILE, $env:PUBLIC, "$env:PUBLIC\Desktop",
    "$env:ProgramFiles\Common Files", "${env:ProgramFiles(x86)}\Common Files",
    "$env:ProgramData\Microsoft\Windows\Start Menu\Programs",
    "$env:APPDATA\Microsoft\Windows\Start Menu\Programs",
    [Environment]::GetFolderPath('Desktop')
) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }

# Option 8 must NEVER delete anything inside these folders (or any of their subfolders), whatever the scan finds.
$DeepNeverDeleteRoots = @('C:\Windows', $env:windir, $env:SystemRoot) |
    Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') } | Sort-Object -Unique

# Option 8 never lists or removes these (core Windows items that must be left alone). Matched case-insensitively
# against a service's name and against each segment of a file, folder, or registry path.
$DeepExcludeNames = @('SharedAccess', 'shpamsvc')

# Browser extension push is currently disabled (matches the original script).
# Set to $true to re-enable.
$InstallBrowserExtensions = $false

$script:RebootRequired = $false
$script:BitsDisabled   = $false                  # Set after a BITS failure so remaining attempts use Invoke-WebRequest
$script:TotalSteps     = 10                      # Adjusted per option after the mode is chosen
$script:OptionalStep   = 8
$script:PatchStep      = 9
$script:CleanupStep    = 10
$script:ShowDetail     = ($VerbosePreference -eq 'Continue')   # -Verbose shows every message on the console (the log always has them)
$script:SuppressBitsProgress = $false           # True while patches download: the console shows the patch name and size instead of BITS progress
$script:ConsoleMuteDepth = 0                     # >0 while a block of output is hidden from the console (see Invoke-Muted)
$script:LogReady       = $false                  # True while a run is logging to $LogPath
$script:ConfigPackageReady = $false              # Set once the config package has been downloaded, verified, and extracted this run
$script:AdminPackageReady  = $false              # Same for the optional app (admin) package
$script:InstallerPackageReady = $false           # Same for the installer package when option 2 installs a single app from it
$script:UninstallFailureCount = 0
$script:PatchFailureCount = 0

# ----------------------------------------------------------------------------
# Console output helpers
# ----------------------------------------------------------------------------
function Add-LogLine {
    # Appends a line (or several) to the log with a timestamp and level. Silent if logging isn't active.
    param(
        [string]$Level = 'INFO',
        [AllowEmptyString()][string]$Message = ''
    )

    if (-not $script:LogReady) { return }

    try {
        $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        $lines = if ($Message.Length -eq 0) { @('') } else { @($Message -split "\r?\n") }
        $out   = foreach ($l in $lines) {
            if ($l.Length -eq 0) { '' } else { '{0} [{1,-5}] {2}' -f $stamp, $Level, $l }
        }
        Add-Content -LiteralPath $LogPath -Value $out -Encoding UTF8 -ErrorAction Stop
    }
    catch { }
}

function Start-RunLog {
    # Starts the log for a run: the first run of a session overwrites the file, later runs (from the menu) append.
    try {
        $dir = Split-Path -Path $LogPath -Parent
        if ($dir -and -not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }

        $header = "===== {0}  script v{1}  {2}  {3}\{4} =====" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $ScriptVersion, $env:COMPUTERNAME, $env:USERDOMAIN, $env:USERNAME
        if ($script:RunCount -le 1) {
            Set-Content -LiteralPath $LogPath -Value $header -Encoding UTF8 -ErrorAction Stop
        }
        else {
            Add-Content -LiteralPath $LogPath -Value @('', $header) -Encoding UTF8 -ErrorAction Stop
        }
        $script:LogReady = $true
    }
    catch {
        $script:LogReady = $false
        Write-Warn "Could not start the log at ${LogPath}: $($_.Exception.Message)"
    }
}

function Invoke-Muted {
    # Runs a script block with the console muted: whatever it prints still goes to the log, but not to the console.
    # Returns the script block's output (for example an error count). -Verbose shows everything again.
    param([Parameter(Mandatory = $true)][scriptblock]$ScriptBlock)

    $script:ConsoleMuteDepth++
    try     { & $ScriptBlock }
    finally { $script:ConsoleMuteDepth-- }
}

function Write-Host {
    # Replaces the built-in Write-Host so that everything the script prints also goes to the log, and so a block of
    # output can be hidden from the console (Invoke-Muted) while the log still receives all of it.
    [CmdletBinding()]
    param(
        [Parameter(Position = 0, ValueFromPipeline = $true)][AllowNull()][AllowEmptyString()][object]$Object,
        [object]$Separator,
        [System.ConsoleColor]$ForegroundColor,
        [System.ConsoleColor]$BackgroundColor,
        [switch]$NoNewline
    )

    process {
        $text = if ($null -eq $Object) { '' } else { "$Object" }
        Add-LogLine -Level 'OUT' -Message $text

        if ($script:ConsoleMuteDepth -gt 0 -and -not $script:ShowDetail) { return }

        $params = @{ Object = $text }
        if ($PSBoundParameters.ContainsKey('ForegroundColor')) { $params['ForegroundColor'] = $ForegroundColor }
        if ($PSBoundParameters.ContainsKey('BackgroundColor')) { $params['BackgroundColor'] = $BackgroundColor }
        if ($NoNewline) { $params['NoNewline'] = $true }
        Microsoft.PowerShell.Utility\Write-Host @params
    }
}

# Console messages. Everything is written to the log. On the console: steps and warnings always; info/ok lines only when
# they are marked -Key (the milestones and results), or when -Verbose is used.
function Write-Step {
    param([int]$Number, [string]$Message)
    $line = "[Step {0}/{1}] {2}" -f $Number, $script:TotalSteps, $Message
    Add-LogLine -Level 'STEP' -Message $line
    Microsoft.PowerShell.Utility\Write-Host ""
    Microsoft.PowerShell.Utility\Write-Host ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $line) -ForegroundColor Cyan
}

function Write-Info {
    param([string]$Message, [switch]$Key)
    Add-LogLine -Level 'INFO' -Message $Message
    if ($Key -or $script:ShowDetail) {
        Microsoft.PowerShell.Utility\Write-Host ("[{0}]     {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message)
    }
}

function Write-Ok {
    param([string]$Message, [switch]$Key)
    Add-LogLine -Level 'OK' -Message $Message
    if ($Key -or $script:ShowDetail) {
        Microsoft.PowerShell.Utility\Write-Host ("[{0}]     {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message) -ForegroundColor Green
    }
}

function Write-Warn {
    param([string]$Message)
    Add-LogLine -Level 'WARN' -Message $Message
    Microsoft.PowerShell.Utility\Write-Host ("[{0}]     WARNING: {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message) -ForegroundColor Yellow
}

# ----------------------------------------------------------------------------
# Pre-checks
# ----------------------------------------------------------------------------
function Initialize-Environment {
    if (-not (Test-Path -LiteralPath $TempRoot)) {
        New-Item -ItemType Directory -Path $TempRoot -Force | Out-Null
    }
    if (-not (Test-Path -LiteralPath $MsiLogFolder)) {
        New-Item -ItemType Directory -Path $MsiLogFolder -Force | Out-Null
    }

    # Windows PowerShell 5.1: make sure TLS 1.2 is available for the download
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    }
    catch {
        Write-Warn "Could not set TLS 1.2: $($_.Exception.Message)"
    }
}

function Stop-RunningApps {
    $irProcs = Get-Process -Name 'ImageRight*' -ErrorAction SilentlyContinue
    if ($irProcs) {
        Write-Info "Closing running ImageRight processes: $((($irProcs | Select-Object -ExpandProperty Name -Unique) -join ', '))"
        $irProcs | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
    }

    # Office / Acrobat can block the add-in and plugin installers or force a reboot
    foreach ($name in 'OUTLOOK', 'WINWORD', 'EXCEL', 'Acrobat', 'AcroRd32') {
        if (Get-Process -Name $name -ErrorAction SilentlyContinue) {
            Write-Warn "$name is running. The Microsoft/Adobe add-in installs may require a reboot."
        }
    }
}

# ----------------------------------------------------------------------------
# Version detection (registry based - avoids Win32_Product)
# ----------------------------------------------------------------------------
$UninstallRegistryPaths = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
)

function Get-SuiteUpgradePlan {
    # Option 1's decision. Looks at every core app ($CoreApps) and returns the status objects (App, Entry, State) of
    # the ones that are missing, below their expected version (MinVersion), or whose version can't be read, in
    # install order. Returns nothing when every core app is current. Only these apps are then uninstalled and
    # reinstalled.
    $needs = @(Get-CoreAppStatus | Where-Object { $_.State -in 'Missing', 'Outdated', 'Unknown' })
    if ($needs.Count -eq 0) {
        Write-Ok "All core apps are installed and on their expected version. Base install not needed." -Key
        return
    }

    Write-Info "$($needs.Count) core app(s) need to be installed or upgraded (only these are touched):" -Key
    foreach ($n in $needs) {
        switch ($n.State) {
            'Missing'  { $why = 'not installed' }
            'Outdated' { $why = "$($n.Entry.DisplayVersion) is below $(Format-VersionLine $n.App.MinVersion)" }
            default    { $why = "version '$($n.Entry.DisplayVersion)' could not be read" }
        }
        Write-Info "  $($n.App.Name): $why" -Key
    }
    $needs
}

# ----------------------------------------------------------------------------
# Download + SHA-256 verification
# ----------------------------------------------------------------------------
function Start-BitsDownload {
    # Downloads a file with BITS as an asynchronous job that is polled so progress can be shown.
    # Throws on any failure so the caller can fall back to Invoke-WebRequest.
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$Destination
    )

    if (-not (Get-Command -Name Start-BitsTransfer -ErrorAction SilentlyContinue)) {
        throw "Start-BitsTransfer is not available on this system."
    }
    Import-Module BitsTransfer -ErrorAction Stop

    # Clear any stale job with the same name (e.g., left behind by an interrupted run)
    Get-BitsTransfer -Name $BitsJobName -AllUsers -ErrorAction SilentlyContinue |
        Remove-BitsTransfer -ErrorAction SilentlyContinue

    $job       = $null
    $completed = $false

    try {
        $job = Start-BitsTransfer -Source $Url -Destination $Destination -DisplayName $BitsJobName `
            -Priority Foreground -Asynchronous -ErrorAction Stop

        $lastBytes    = [uint64]0
        $lastProgress = Get-Date
        $lastReport   = Get-Date '2000-01-01'

        while ($true) {
            $job   = Get-BitsTransfer -JobId $job.JobId -ErrorAction Stop
            $state = [string]$job.JobState
            $now   = Get-Date

            if ($state -eq 'Transferred') {
                Complete-BitsTransfer -BitsJob $job -ErrorAction Stop
                $completed = $true
                if (-not (Test-Path -LiteralPath $Destination)) {
                    throw "BITS reported success but the file was not found at $Destination."
                }
                return
            }

            if ($state -in 'Error', 'Cancelled') {
                $desc = ''
                try { $desc = $job.ErrorDescription } catch { }
                throw "BITS job ended in state '$state'. $desc"
            }

            if ($state -eq 'Suspended') {
                Resume-BitsTransfer -BitsJob $job -Asynchronous | Out-Null
            }

            # Stall detection
            $bytes = [uint64]$job.BytesTransferred
            if ($bytes -ne $lastBytes) {
                $lastBytes    = $bytes
                $lastProgress = $now
            }
            elseif (($now - $lastProgress).TotalSeconds -gt $BitsNoProgressTimeoutSec) {
                throw "BITS made no progress for $BitsNoProgressTimeoutSec seconds (state: $state)."
            }

            # Periodic console progress
            if (($now - $lastReport).TotalSeconds -ge $BitsReportIntervalSec) {
                $lastReport   = $now
                $showProgress = -not $script:SuppressBitsProgress
                $total        = [double]$job.BytesTotal
                if ($total -gt 0 -and $total -lt [double][uint64]::MaxValue) {
                    Write-Info ("BITS {0}: {1:N1} of {2:N1} MB ({3:N0}%)" -f $state, ($bytes / 1MB), ($total / 1MB), (100 * $bytes / $total)) -Key:$showProgress
                }
                else {
                    Write-Info ("BITS {0}: {1:N1} MB downloaded" -f $state, ($bytes / 1MB)) -Key:$showProgress
                }
            }

            Start-Sleep -Seconds 2
        }
    }
    finally {
        if (-not $completed -and $job) {
            Remove-BitsTransfer -BitsJob $job -ErrorAction SilentlyContinue
        }
    }
}

function Save-FileWithFallback {
    # Downloads a file using BITS first; falls back to Invoke-WebRequest if BITS is unavailable or fails.
    # Throws only if the Invoke-WebRequest fallback also fails (the caller handles retries).
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$Destination
    )

    if (-not $script:BitsDisabled) {
        try {
            Write-Info "Download method: BITS"
            Start-BitsDownload -Url $Url -Destination $Destination
            Write-Ok "BITS transfer complete."
            return
        }
        catch {
            Write-Warn "BITS download failed: $($_.Exception.Message)"
            $script:BitsDisabled = $true
            if (Test-Path -LiteralPath $Destination) {
                Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
            }
            Write-Info "Falling back to Invoke-WebRequest..." -Key
        }
    }
    else {
        Write-Info "BITS was unavailable earlier in this run. Using Invoke-WebRequest."
    }

    Write-Info "Download method: Invoke-WebRequest"
    Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing
    Write-Ok "Invoke-WebRequest download complete."
}

function Save-InstallerFromSource {
    # Tries to download and hash-verify the zip from a single source. Returns $true on success, $false on failure.
    param(
        [Parameter(Mandatory = $true)][string]$Label,
        [Parameter(Mandatory = $true)][string]$Url
    )

    Write-Info "Source: $Label"

    for ($attempt = 1; $attempt -le $DownloadRetries; $attempt++) {
        if (Test-Path -LiteralPath $ZipPath) {
            Remove-Item -LiteralPath $ZipPath -Force
        }

        Write-Info "Downloading installer from $Label (attempt $attempt of $DownloadRetries). This can take several minutes..." -Key
        try {
            Save-FileWithFallback -Url $Url -Destination $ZipPath
        }
        catch {
            Write-Warn "Download attempt $attempt failed: $($_.Exception.Message)"
            if ($attempt -lt $DownloadRetries) { Start-Sleep -Seconds 5 }
            continue
        }

        $size = (Get-Item -LiteralPath $ZipPath).Length
        Write-Info ("Download complete ({0:N0} bytes, {1:N1} MB). Verifying SHA-256 hash..." -f $size, ($size / 1MB))

        $actualHash = (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash
        if ($actualHash -ieq $ExpectedSha256) {
            Write-Ok "Download from $Label verified (SHA-256 match)." -Key
            return $true
        }

        # A hash mismatch is not retried: discard the file and fail immediately.
        Write-Warn "SHA-256 mismatch from $Label. Expected $ExpectedSha256 but got $actualHash. Discarding download."
        Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
        return $false
    }

    # Leave nothing partial behind after failed attempts
    if (Test-Path -LiteralPath $ZipPath) {
        Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
    }
    Write-Warn "Download from $Label failed after $DownloadRetries attempts."
    return $false
}

function Test-ExistingInstallerPackage {
    # Returns $true if a zip from a previous run (e.g., interrupted by another installation) is present
    # and its SHA-256 matches $ExpectedSha256. Otherwise removes it (if present) and returns $false.
    # The SHA-256 check alone is sufficient; no size comparison is needed.
    if (-not (Test-Path -LiteralPath $ZipPath)) {
        Write-Info "No existing installer zip found. A download is required."
        return $false
    }

    Write-Info "Existing installer zip found at $ZipPath. Verifying it..."

    try {
        $size = (Get-Item -LiteralPath $ZipPath).Length
        $hash = (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash
    }
    catch {
        Write-Warn "Could not read the existing zip: $($_.Exception.Message). It will be re-downloaded."
        Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
        return $false
    }

    if ($hash -ieq $ExpectedSha256) {
        Write-Ok ("Existing zip is valid ({0:N0} bytes, SHA-256 verified). Skipping download." -f $size) -Key
        return $true
    }

    Write-Warn ("Existing zip failed verification ({0:N0} bytes, SHA-256 {1}). Deleting and re-downloading." -f $size, $hash)
    Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
    return $false
}

function Get-InstallerPackage {
    if ($ExpectedSha256 -notmatch '^[0-9A-Fa-f]{64}$') {
        throw "ExpectedSha256 is missing or is not a valid 64-character SHA-256 value. Refusing to download an unverifiable package."
    }

    # Reuse a verified leftover zip instead of downloading again
    if (Test-ExistingInstallerPackage) {
        return
    }

    if (Save-InstallerFromSource -Label 'Cloud (Azure)' -Url $ZipUrl) {
        return
    }

    throw "Installer download from the cloud source failed."
}

function Expand-InstallerPackage {
    Write-Info "Extracting installer files to $TempRoot ..."
    Unblock-File -LiteralPath $ZipPath
    Expand-Archive -LiteralPath $ZipPath -DestinationPath $TempRoot -Force

    if (-not (Test-Path -LiteralPath $InstallerFolder)) {
        throw "Installer payload folder was not found after extraction: $InstallerFolder"
    }
    Write-Ok "Extraction complete."
}

# ----------------------------------------------------------------------------
# MSI helper
# ----------------------------------------------------------------------------
function Invoke-MsiStep {
    param(
        [Parameter(Mandatory = $true)][string]$StepName,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [int[]]$ExtraOkCodes = @()
    )

    $okCodes = @(0, 3010, 1641) + $ExtraOkCodes

    $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $Arguments -Wait -PassThru -WindowStyle Hidden

    if ($null -eq $process) {
        throw "$StepName failed: msiexec did not start."
    }

    $code = $process.ExitCode
    if ($code -notin $okCodes) {
        throw "$StepName failed with exit code $code. See logs in $MsiLogFolder"
    }

    if ($code -in 3010, 1641) {
        $script:RebootRequired = $true
        Write-Warn "$StepName completed and requested a reboot ($code)."
    }
    elseif ($code -in $ExtraOkCodes) {
        Write-Warn "$StepName returned exit code $code (treated as success)."
    }
    else {
        Write-Ok "$StepName completed."
    }
}

# ----------------------------------------------------------------------------
# Install
# ----------------------------------------------------------------------------
function Restart-ImageRightService {
    $svc = Get-Service -Name $IRServiceName -ErrorAction SilentlyContinue
    if (-not $svc) {
        Write-Warn "Service '$IRServiceName' not found. Verify the service name with Get-Service."
        return
    }
    Write-Info "Restarting service '$IRServiceName'..."
    Restart-Service -Name $IRServiceName -Force
    Write-Ok "Service restarted."
}

function Restart-RunningImageRightServices {
    # Restarts every ImageRight service that is running right now (its name or display name contains ImageRight, plus the
    # print service $PrintServiceName). A service that isn't running is left alone. A problem restarting one is a
    # warning only.
    $services = @(Get-Service -ErrorAction SilentlyContinue | Where-Object {
        $_.Status -eq 'Running' -and
        ($_.Name -like '*ImageRight*' -or $_.DisplayName -like '*ImageRight*' -or $_.Name -eq $PrintServiceName)
    })

    if ($services.Count -eq 0) {
        Write-Info "No ImageRight services are running, so none were restarted." -Key
        return
    }

    $restarted = @()
    foreach ($svc in $services) {
        try {
            Write-Info "Restarting service '$($svc.Name)'..."
            Restart-Service -Name $svc.Name -Force -ErrorAction Stop
            $restarted += $svc.Name
        }
        catch {
            Write-Warn "Could not restart service '$($svc.Name)': $($_.Exception.Message)"
        }
    }

    if ($restarted.Count -gt 0) {
        Write-Ok "Restarted $($restarted.Count) running ImageRight service(s): $($restarted -join ', ')" -Key
    }
}

function Update-PrintService {
    # After the patch step: restart the print service if it is running, start it if it is not.
    # A problem here is a warning only; it does not change the exit code.
    $svc = Get-Service -Name $PrintServiceName -ErrorAction SilentlyContinue
    if (-not $svc) {
        Write-Warn "Service '$PrintServiceName' was not found, so it was not restarted or started."
        return
    }

    try {
        if ($svc.Status -eq 'Running') {
            Write-Info "Patching is done: restarting service '$PrintServiceName'..." -Key
            Restart-Service -Name $PrintServiceName -Force -ErrorAction Stop
        }
        else {
            Write-Info "Patching is done and service '$PrintServiceName' is $($svc.Status): starting it..." -Key
            Start-Service -Name $PrintServiceName -ErrorAction Stop
        }

        $after = Get-Service -Name $PrintServiceName
        if ($after.Status -eq 'Running') { Write-Ok "Service '$PrintServiceName' is running." -Key }
        else                              { Write-Warn "Service '$PrintServiceName' is $($after.Status) after the action." }
    }
    catch {
        Write-Warn "Could not restart or start service '$PrintServiceName': $($_.Exception.Message)"
    }
}

# ----------------------------------------------------------------------------
# Permissions
# Vendor requirement (Vertafore): local Users group needs FullControl on the
# ImageRight program folder. Uses the well-known SID for BUILTIN\Users so it
# works on any OS language.
# ----------------------------------------------------------------------------
function Set-IRFolderPermissions {
    # Grants BUILTIN\Users Full Control on a folder (this folder, subfolders and files). With no -Path it uses the
    # ImageRight program folder. The install flow (option 1) and option 7 pass each folder in $IRPermissionFolders.
    param([string]$Path = $IRFolderPath)

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "ImageRight folder does not exist: $Path"
    }

    Write-Info "Granting BUILTIN\Users FullControl on $Path (vendor requirement)..."

    $usersSid = New-Object System.Security.Principal.SecurityIdentifier($IRPermissionSid)
    $acl = Get-Acl -LiteralPath $Path

    $accessRule = New-Object System.Security.AccessControl.FileSystemAccessRule(
        $usersSid,
        'FullControl',
        'ContainerInherit,ObjectInherit',
        'None',
        'Allow'
    )

    $acl.AddAccessRule($accessRule)
    Set-Acl -LiteralPath $Path -AclObject $acl
    Write-Ok "Folder permissions applied."
}

# ----------------------------------------------------------------------------
# Browser extensions (disabled by default - see $InstallBrowserExtensions)
# ----------------------------------------------------------------------------
function Add-ExtensionPolicy {
    param(
        [Parameter(Mandatory = $true)][ValidateSet('Chrome', 'Edge')][string]$Browser,
        [Parameter(Mandatory = $true)][string]$ExtensionID
    )

    $policyPath = switch ($Browser) {
        'Chrome' { 'HKLM:\SOFTWARE\Policies\Google\Chrome\ExtensionInstallForcelist' }
        'Edge'   { 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\ExtensionInstallForcelist' }
    }

    if (-not (Test-Path -LiteralPath $policyPath)) {
        New-Item -Path $policyPath -Force | Out-Null
    }

    $props = (Get-ItemProperty -Path $policyPath -ErrorAction SilentlyContinue).PSObject.Properties |
        Where-Object { $_.Name -match '^\d+$' }

    $storeUrl = if ($Browser -eq 'Chrome') { 'https://clients2.google.com/service/update2/crx' } else { 'https://edge.microsoft.com/extensionwebstorebase/v1/crx' }
    $value = "$ExtensionID;$storeUrl"

    if ($props.Value -contains $value) { return }

    $max = ($props | ForEach-Object { [int]$_.Name } | Measure-Object -Maximum).Maximum
    $nextIndex = if ($null -eq $max) { 1 } else { $max + 1 }

    New-ItemProperty -Path $policyPath -Name ([string]$nextIndex) -PropertyType String -Value $value -Force | Out-Null
}

function Install-BrowserExtensions {
    $extensions = @{
        Chrome = @('lmjkddpocmpfpfelefmjeikplccmchaj')
        Edge   = @('bbcadncpbhofkhfbpokeflalmknkfjip')
    }

    foreach ($browser in $extensions.Keys) {
        foreach ($extensionId in $extensions[$browser]) {
            Add-ExtensionPolicy -Browser $browser -ExtensionID $extensionId
        }
    }
}

# ----------------------------------------------------------------------------
# Cleanup
# ----------------------------------------------------------------------------
function Remove-InstallerFiles {
    Set-Location -LiteralPath $TempRoot -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $InstallerFolder -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
}

# ----------------------------------------------------------------------------
# ImageRight patching (Step 9)
# Finds the latest .msp patches on the vendor release notes page, checks this machine first, then
# downloads, installs, verifies, and cleans up only what is actually needed.
# ----------------------------------------------------------------------------
function Format-FileSize {
    # "820 KB" below 1 MB, otherwise "12.3 MB".
    param([double]$Bytes)
    if ($Bytes -lt 1MB) { '{0:N0} KB' -f ($Bytes / 1KB) } else { '{0:N1} MB' -f ($Bytes / 1MB) }
}

function Write-PatchLog {
    # Maps the patch logic's log levels onto the script's output helpers. Everything is logged; on the console only
    # warnings, errors, and lines marked -Key appear.
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message,
        [ValidateSet('INFO', 'WARN', 'ERROR', 'SUCCESS', 'SKIP')][string]$Level = 'INFO',
        [switch]$Key
    )

    if ([string]::IsNullOrEmpty($Message)) {
        Add-LogLine -Level 'INFO' -Message ''
        return
    }

    switch ($Level) {
        'SUCCESS' { Write-Ok $Message -Key:$Key }
        'WARN'    { Write-Warn $Message }
        'ERROR'   { Write-Host ("[{0}]     ERROR: {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message) -ForegroundColor Red }
        'SKIP'    { Write-Info $Message -Key:$Key }
        default   { Write-Info $Message -Key:$Key }
    }
}

function Get-NaturalSortKey {
    param([string]$Value)
    # Pad every run of digits so string sorting = numeric sorting ("10" > "9")
    [regex]::Replace($Value, '\d+', { param($m) $m.Value.PadLeft(10, '0') })
}

function ConvertTo-PlainText {
    param([string]$Html)
    [System.Web.HttpUtility]::HtmlDecode(($Html -replace '<[^>]+>', ' '))
}

function Get-InstalledApplication {
    # Every entry from Programs and Features (64-bit, 32-bit, and per-user uninstall keys).
    # Reads the registry directly instead of Win32_Product, which is slow and can trigger MSI repairs.
    Get-ItemProperty -Path $UninstallRegistryPaths -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName } |
        Select-Object DisplayName, DisplayVersion, Publisher, InstallLocation, PSPath
}

function Test-AppInstalled {
    # Returns the matching Programs and Features entry (or $null) for a display name.
    # Matching is case-insensitive; wildcards are supported.
    param(
        [Parameter(Mandatory = $true)][string]$DisplayName,
        [object[]]$InstalledApps = (Get-InstalledApplication)
    )

    $InstalledApps |
        Where-Object { $_.DisplayName -like $DisplayName } |
        Select-Object -First 1
}

function Get-RegisteredPatch {
    # Lists every patch Windows Installer has registered per-machine, with its display name and state
    # (1 = Applied, 2 = Superseded, 4 = Obsoleted). These are the entries shown under "View installed updates".
    $root = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData\S-1-5-18\Products\*\Patches\*'

    Get-ChildItem -Path $root -ErrorAction SilentlyContinue | ForEach-Object {
        $props = Get-ItemProperty -Path $_.PSPath -ErrorAction SilentlyContinue
        [pscustomobject]@{
            DisplayName = $props.DisplayName
            State       = $props.State
            PackedPatch = $_.PSChildName
        }
    } | Where-Object { $_.DisplayName }
}

function Find-RegisteredPatchByName {
    # Looks for an Applied or Superseded patch whose display name contains the patch name from the
    # release notes, so the download can be skipped when Windows already has it.
    param(
        [Parameter(Mandatory = $true)][string]$PatchName,
        [object[]]$RegisteredPatches
    )

    $name = $PatchName -replace '\.msp$', ''
    $RegisteredPatches |
        Where-Object { $_.State -in 1, 2 -and $_.DisplayName -like "*$name*" } |
        Select-Object -First 1
}

function Invoke-ComMember {
    # Late-bound COM call; the WindowsInstaller object needs this in Windows PowerShell 5.1.
    param($Object, [string]$Name, [System.Reflection.BindingFlags]$Kind, [object[]]$Arguments = @())
    $Object.GetType().InvokeMember($Name, $Kind, $null, $Object, $Arguments)
}

function ConvertTo-CompressedGuid {
    # Converts {GUID} to the "packed" form Windows Installer uses for registry key names.
    param([Parameter(Mandatory = $true)][string]$Guid)

    $g = $Guid.Trim('{}').Replace('-', '').ToUpper()
    $reverse = { param($s) -join ($s.ToCharArray()[($s.Length - 1)..0]) }

    $packed = (& $reverse $g.Substring(0, 8)) + (& $reverse $g.Substring(8, 4)) + (& $reverse $g.Substring(12, 4))
    for ($i = 16; $i -lt 32; $i += 2) {
        # Cast to string so this is concatenation, not char arithmetic
        $packed += ([string]$g[$i + 1]) + ([string]$g[$i])
    }
    $packed
}

function Get-MspInfo {
    # Reads an .msp file and returns:
    #   PatchCode      - GUID Windows uses to track the patch
    #   TargetProducts - ProductCodes the patch can be applied to
    #   DisplayName    - friendly name from the patch metadata (if present)
    param([Parameter(Mandatory = $true)][string]$Path)

    $installer = New-Object -ComObject WindowsInstaller.Installer
    $summary = $db = $view = $record = $null
    try {
        $summary = Invoke-ComMember $installer 'SummaryInformation' 'GetProperty' @($Path, 0)

        # Property 9 (Revision Number): patch code, followed by any codes it obsoletes
        $revision = [string](Invoke-ComMember $summary 'Property' 'GetProperty' @(9))
        if ($revision.Length -lt 38) { throw "No patch code found in $Path" }
        $patchCode = $revision.Substring(0, 38)

        # Property 7 (Template): semicolon-separated list of target ProductCodes
        $template = [string](Invoke-ComMember $summary 'Property' 'GetProperty' @(7))
        $targets  = @($template -split ';' | Where-Object { $_ -match '^\{[0-9A-Fa-f\-]{36}\}$' })

        # Friendly name from the MsiPatchMetadata table (optional - not every patch has it)
        $displayName = $null
        try {
            $db     = Invoke-ComMember $installer 'OpenDatabase' 'InvokeMethod' @($Path, 32)  # 32 = open as patch file
            $query  = "SELECT ``Value`` FROM ``MsiPatchMetadata`` WHERE ``Property``='DisplayName'"
            $view   = Invoke-ComMember $db 'OpenView' 'InvokeMethod' @($query)
            Invoke-ComMember $view 'Execute' 'InvokeMethod' | Out-Null
            $record = Invoke-ComMember $view 'Fetch' 'InvokeMethod'
            if ($record) { $displayName = Invoke-ComMember $record 'StringData' 'GetProperty' @(1) }
        }
        catch { Write-Verbose "No MsiPatchMetadata DisplayName in $Path" }

        [pscustomobject]@{
            PatchCode      = $patchCode
            TargetProducts = $targets
            DisplayName    = $displayName
        }
    }
    finally {
        # Release every COM object that touched the file, otherwise Windows Installer
        # can keep a handle open on the .msp and block cleanup later
        if ($view) { try { Invoke-ComMember $view 'Close' 'InvokeMethod' | Out-Null } catch { } }
        foreach ($com in @($record, $view, $db, $summary, $installer)) {
            if ($com) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($com) }
        }
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
    }
}

function Get-InstalledTargetProduct {
    # Returns the target ProductCodes that are installed per-machine on this computer.
    param([string[]]$ProductCodes)

    foreach ($code in $ProductCodes) {
        $packed = ConvertTo-CompressedGuid $code
        if (Test-Path "HKLM:\SOFTWARE\Classes\Installer\Products\$packed") { $code }
    }
}

function Get-MspInstallState {
    # Checks Windows Installer's registration of a patch against each installed target product.
    # State values: 1 = Applied, 2 = Superseded, 4 = Obsoleted. Returns one object per installed target product.
    param(
        [Parameter(Mandatory = $true)][string]$PatchCode,
        [string[]]$InstalledProducts
    )

    $packedPatch = ConvertTo-CompressedGuid $PatchCode
    $userData    = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData\S-1-5-18'

    foreach ($product in $InstalledProducts) {
        $packedProduct = ConvertTo-CompressedGuid $product
        $key = "$userData\Products\$packedProduct\Patches\$packedPatch"

        if (Test-Path $key) {
            $props = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
            $state = switch ($props.State) {
                1       { 'Applied' }
                2       { 'Superseded' }
                4       { 'Obsoleted' }
                default { "Unknown ($($props.State))" }
            }
            [pscustomobject]@{ ProductCode = $product; Registered = $true; State = $state; DisplayName = $props.DisplayName }
        }
        else {
            [pscustomobject]@{ ProductCode = $product; Registered = $false; State = 'Not registered'; DisplayName = $null }
        }
    }
}

function Test-MspApplied {
    # $true if the patch is Applied (or Superseded by a newer one) on every installed target product.
    param([object[]]$States)
    [bool]($States -and -not ($States | Where-Object { $_.State -notin 'Applied', 'Superseded' }))
}

function Install-ImageRightPatch {
    # Applies one .msp silently with a verbose msiexec log. Returns the exit code.
    param(
        [Parameter(Mandatory = $true)][string]$MspPath,
        [Parameter(Mandatory = $true)][string]$LogDirectory
    )

    $baseName  = [IO.Path]::GetFileNameWithoutExtension($MspPath)
    $msiLog    = Join-Path $LogDirectory "Patch_${baseName}_$RunStamp.msi.log"
    $arguments = "/p `"$MspPath`" /qn /norestart /l*v `"$msiLog`""

    Write-PatchLog "  Running: msiexec.exe $arguments"
    $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $arguments -Wait -PassThru -WindowStyle Hidden
    Write-PatchLog "  msiexec log: $msiLog"
    return $process.ExitCode
}

function Get-InstallOutcome {
    # Translates common msiexec exit codes.
    param([int]$ExitCode)
    switch ($ExitCode) {
        0       { 'Installed' }
        3010    { 'Installed (reboot required)' }
        1641    { 'Installed (reboot initiated)' }
        1642    { 'Not applicable' }                        # target product/version not found
        1618    { 'Failed (another install in progress)' }
        1603    { 'Failed (fatal error - see msiexec log)' }
        default { "Failed (exit $ExitCode)" }
    }
}

function Remove-PatchFile {
    # Deletes downloaded .msp files for patches that installed successfully, were already installed, or
    # don't apply to this machine. Failed patches are kept so they can be investigated.
    param(
        [Parameter(Mandatory = $true)][object[]]$Results,
        [Parameter(Mandatory = $true)][string]$DownloadFolder,
        [int]$Retries = 3,
        [int]$DelaySeconds = 5
    )

    $removable = 'Already installed', 'Not applicable'

    foreach ($r in $Results) {
        if ($r.Install -notlike 'Installed*' -and $r.Install -notin $removable) { continue }
        if (-not $r.Path -or -not (Test-Path -LiteralPath $r.Path)) { continue }

        for ($attempt = 1; $attempt -le $Retries; $attempt++) {
            try {
                Remove-Item -LiteralPath $r.Path -Force -ErrorAction Stop
                Write-PatchLog "  Removed $($r.Path)"
                $r.Cleanup = 'Removed'
                break
            }
            catch {
                if ($attempt -lt $Retries) {
                    Write-PatchLog "  $($r.Path) is locked (attempt $attempt of $Retries) - waiting $DelaySeconds seconds." -Level SKIP
                    Start-Sleep -Seconds $DelaySeconds
                }
                else {
                    Write-PatchLog "  Could not remove $($r.Path) after $Retries attempts: $($_.Exception.Message)" -Level WARN
                    $r.Cleanup = 'Failed (locked)'
                }
            }
        }
    }

    # Remove the download folder itself if nothing is left in it
    if ((Test-Path -LiteralPath $DownloadFolder) -and -not (Get-ChildItem -LiteralPath $DownloadFolder -Force)) {
        Remove-Item -LiteralPath $DownloadFolder -Force
        Write-PatchLog "  Removed empty folder $DownloadFolder"
    }
}

function Invoke-ImageRightPatching {
    # Runs the full patch flow. Sets $script:PatchFailureCount (and $script:RebootRequired if needed).
    # Produces no pipeline output. With -Prefixes (option 2) only the patches with those prefixes are handled,
    # whichever list they are in; $PatchSkipOptional does not apply to such an explicit request.
    param([string[]]$Prefixes)

    $limited = $PSBoundParameters.ContainsKey('Prefixes')
    Add-Type -AssemblyName System.Web
    $script:PatchFailureCount = 0

    # --- Build the work list (blank entries ignored) --------------------------
    $workList = @()
    foreach ($key in $PatchRequiredApps.Keys) {
        if ([string]::IsNullOrWhiteSpace($key)) { continue }
        if ($limited -and ($key -notin $Prefixes)) { continue }
        $workList += [pscustomobject]@{ Prefix = $key; Category = 'Required'; BaseApp = $PatchRequiredApps[$key] }
    }
    if ((-not $PatchSkipOptional) -or $limited) {
        foreach ($key in $PatchOptionalApps.Keys) {
            if ([string]::IsNullOrWhiteSpace($key)) { continue }
            if ($limited -and ($key -notin $Prefixes)) { continue }
            $workList += [pscustomobject]@{ Prefix = $key; Category = 'Optional'; BaseApp = $PatchOptionalApps[$key] }
        }
    }

    # --- Gate: detect the base apps first -------------------------------------
    # Nothing is looked up or downloaded for an app that isn't installed. If none of the apps are present,
    # the whole patch process ends here and the release notes page isn't even fetched.
    Write-PatchLog ''
    Write-PatchLog '=== Detecting installed ImageRight applications ==='

    $installedApps       = @(Get-InstalledApplication)
    $detectedApps        = @{}      # patch prefix -> installed app entry
    $detectedItems       = @()
    $missingRequiredApps = @()

    foreach ($item in $workList) {
        $app = Test-AppInstalled -DisplayName $item.BaseApp -InstalledApps $installedApps
        if ($app) {
            $detectedApps[$item.Prefix] = $app
            $detectedItems += $item
            Write-Verbose "  Detected: $($app.DisplayName) $($app.DisplayVersion)"
        }
        elseif ($item.Category -eq 'Required') {
            Write-PatchLog "  Required app '$($item.BaseApp)' is NOT installed - skipping its patch." -Level WARN
            $missingRequiredApps += $item.BaseApp
        }
        else {
            Write-PatchLog "  '$($item.BaseApp)' not installed - skipping." -Level SKIP
        }
    }

    if (@($detectedItems).Count -eq 0) {
        Write-PatchLog 'No ImageRight applications were detected on this machine - patching skipped (nothing was downloaded).' -Key
        return
    }

    Write-PatchLog "$(@($detectedItems).Count) of $(@($workList).Count) ImageRight application(s) detected - checking for patches..." -Key
    $workList = $detectedItems

    # Only now that there is something to patch: snapshot the patches Windows already has registered
    $registeredPatches = @(Get-RegisteredPatch)
    Write-Verbose "Found $($installedApps.Count) apps and $($registeredPatches.Count) registered patches."

    # --- Read the release notes page ------------------------------------------
    try {
        $response = Invoke-WebRequest -Uri $PatchReleaseNotesUrl -UseBasicParsing -ErrorAction Stop
        Write-PatchLog "Downloaded release notes: $PatchReleaseNotesUrl"
    }
    catch {
        Write-PatchLog "Failed to download $PatchReleaseNotesUrl : $($_.Exception.Message)" -Level ERROR
        $script:PatchFailureCount = 1
        return
    }

    $pageText = ConvertTo-PlainText $response.Content
    $baseUri  = [Uri]$PatchReleaseNotesUrl

    # Every link on the page with its absolute URL, file name, and visible text
    $links = foreach ($link in $response.Links) {
        if (-not $link.href -or $link.href -match '^(#|mailto:|javascript:)') { continue }
        try   { $absolute = [Uri]::new($baseUri, [System.Web.HttpUtility]::HtmlDecode($link.href)) }
        catch { continue }

        [pscustomobject]@{
            Url      = $absolute.AbsoluteUri
            FileName = [Uri]::UnescapeDataString([IO.Path]::GetFileName($absolute.AbsolutePath))
            Text     = (ConvertTo-PlainText $link.outerHTML).Trim()
        }
    }

    $results = [System.Collections.Generic.List[object]]::new()

    # --- Discover latest patches and check this machine -----------------------
    $currentCategory = $null
    foreach ($item in $workList) {
        $prefix = $item.Prefix

        if ($item.Category -ne $currentCategory) {
            $currentCategory = $item.Category
            Write-PatchLog ''
            Write-PatchLog "=== Checking $currentCategory patches ==="
        }

        $r = [pscustomobject]@{
            Category       = $item.Category
            Prefix         = $prefix
            BaseApp        = $item.BaseApp
            BaseInstalled  = $false
            BaseVersion    = $null
            Latest         = $null
            Url            = $null
            Path           = $null
            Check          = $null
            Download       = $null
            PatchCode      = $null
            TargetProducts = $null
            ExitCode       = $null
            Install        = $null
            Verified       = $null
            Cleanup        = $null
        }
        $results.Add($r)

        # Latest patch name on the page
        $pattern = '(?i)\b' + [regex]::Escape($prefix) + '[\w.\-]*'
        $textMatches = [regex]::Matches($pageText, $pattern) |
            ForEach-Object { $_.Value.TrimEnd('.', '-', '_') } |
            Sort-Object -Unique

        $r.Latest = $textMatches |
            Sort-Object { Get-NaturalSortKey $_ } -Descending |
            Select-Object -First 1

        if (-not $r.Latest) {
            Write-PatchLog ("{0,-25} : no matches found on page" -f "$prefix*") -Level WARN
            $r.Check = 'Not found on page'
            continue
        }
        Write-PatchLog ("{0,-25} : latest is {1}" -f "$prefix*", $r.Latest)
        Write-Verbose ("  All text matches: " + ($textMatches -join ', '))

        # Base app (already confirmed present by the detection gate above)
        $app = $detectedApps[$prefix]
        $r.BaseInstalled = $true
        $r.BaseVersion   = $app.DisplayVersion
        Write-Verbose "  Base app found: $($app.DisplayName) $($app.DisplayVersion)"

        # Already installed? (matched by name against Windows' registered patches)
        $existing = Find-RegisteredPatchByName -PatchName $r.Latest -RegisteredPatches $registeredPatches
        if ($existing) {
            Write-PatchLog "  Already installed: '$($existing.DisplayName)' - no download needed." -Level SKIP
            $r.Check    = 'Already installed'
            $r.Install  = 'Already installed'
            $r.Verified = $true
            continue
        }

        # Find the .msp download link for that name
        $candidateLinks = $links | Where-Object {
            $_.FileName -like '*.msp' -and ($_.FileName -match $pattern -or $_.Text -match $pattern)
        }
        Write-Verbose ("  Candidate .msp links: " + (($candidateLinks.Url) -join ', '))

        $link = $candidateLinks |
            Where-Object { $_.FileName -like "$($r.Latest)*" -or $_.Text -like "*$($r.Latest)*" } |
            Select-Object -First 1

        if (-not $link) {
            Write-PatchLog "  No .msp download link found on the page for $($r.Latest)." -Level WARN
            $r.Check = 'No link'
            continue
        }

        $r.Url   = $link.Url
        $r.Path  = Join-Path $PatchDestination $link.FileName
        $r.Check = 'Needed'
        Write-PatchLog "  Needed - will download $($link.FileName)" -Level SUCCESS
    }

    # --- Download what's needed -----------------------------------------------
    $toDownload = @($results | Where-Object { $_.Check -eq 'Needed' })

    Write-PatchLog ''
    Write-PatchLog '=== Downloading patches ==='

    if (-not $toDownload) {
        Write-PatchLog 'Nothing to download - this machine is up to date.' -Level SUCCESS -Key
    }
    else {
        if (-not (Test-Path -LiteralPath $PatchDestination)) {
            New-Item -Path $PatchDestination -ItemType Directory -Force | Out-Null
        }

        foreach ($r in $toDownload) {
            $fileName = Split-Path $r.Path -Leaf

            # Always fetch a fresh copy; a leftover file may be partial or stale
            if (Test-Path -LiteralPath $r.Path) {
                Remove-Item -LiteralPath $r.Path -Force -ErrorAction SilentlyContinue
            }

            Write-PatchLog "$fileName : downloading $($r.Url)"
            try {
                # Patches are small, so BITS progress lines would just flash by (or read 0.0 MB). The console shows the
                # patch name and its size once the download is done; the BITS progress still goes to the log.
                $script:SuppressBitsProgress = $true
                Save-FileWithFallback -Url $r.Url -Destination $r.Path

                if (-not (Test-Path -LiteralPath $r.Path) -or (Get-Item -LiteralPath $r.Path).Length -le 0) {
                    throw "Downloaded file is missing or empty."
                }
                Write-PatchLog "  Saved to $($r.Path)" -Level SUCCESS
                Write-PatchLog ("Downloaded {0} ({1})" -f $fileName, (Format-FileSize (Get-Item -LiteralPath $r.Path).Length)) -Key
                $r.Download = 'Downloaded'
            }
            catch {
                Write-PatchLog "  Download failed for $fileName : $($_.Exception.Message)" -Level ERROR
                $r.Download = 'Failed'
            }
            finally {
                $script:SuppressBitsProgress = $false
            }
        }
    }

    # --- Install, verify, clean up --------------------------------------------
    $toInstall = @($results | Where-Object { $_.Check -eq 'Needed' -and $_.Download -eq 'Downloaded' })

    if (-not $toInstall) {
        Write-PatchLog ''
        Write-PatchLog 'Nothing to install.'
    }
    else {
        # Final check by patch code, then install (required first, then optional)
        Write-PatchLog ''
        Write-PatchLog "Installing $($toInstall.Count) patch(es)..." -Key
        Write-PatchLog '=== Installing patches ==='

        foreach ($r in $toInstall) {
            Write-PatchLog "$($r.Latest)"
            try {
                $info        = Get-MspInfo -Path $r.Path
                $r.PatchCode = $info.PatchCode
                Write-PatchLog "  Patch code: $($info.PatchCode)"
                if ($info.DisplayName) {
                    Write-PatchLog "  Registers in Windows as: $($info.DisplayName)"

                    $expectedName = $null
                    if ($PatchRegisteredNames.ContainsKey($r.Prefix)) { $expectedName = $PatchRegisteredNames[$r.Prefix] }

                    if ($expectedName) {
                        if ($info.DisplayName -notlike "*$expectedName*") {
                            Write-PatchLog "  Note: registered name '$($info.DisplayName)' does not match the mapped name '$expectedName' for $($r.Prefix). Update `$PatchRegisteredNames if Windows lists this patch differently." -Level WARN
                        }
                    }
                    elseif ($info.DisplayName -notlike "*$($r.Latest -replace '\.msp$', '')*") {
                        Write-PatchLog "  Note: this name doesn't contain '$($r.Latest)' and no name mapping exists for $($r.Prefix), so the pre-download name check can't detect it." -Level WARN
                    }
                }

                # Only apply if at least one target product is installed
                $r.TargetProducts = @(Get-InstalledTargetProduct -ProductCodes $info.TargetProducts)
                if (-not $r.TargetProducts) {
                    Write-PatchLog '  None of the products this patch targets are installed - skipping.' -Level WARN
                    $r.Install = 'Not applicable'
                    continue
                }
                Write-PatchLog "  Target product(s) installed: $($r.TargetProducts -join ', ')"

                # Backstop: catches patches whose registered name didn't match by name
                $states = @(Get-MspInstallState -PatchCode $r.PatchCode -InstalledProducts $r.TargetProducts)
                if (Test-MspApplied $states) {
                    Write-PatchLog "  Already applied ($(($states.State | Sort-Object -Unique) -join ', ')) - skipping." -Level SKIP
                    $r.Install  = 'Already installed'
                    $r.Verified = $true
                    continue
                }

                $r.ExitCode = Install-ImageRightPatch -MspPath $r.Path -LogDirectory $MsiLogFolder
                $r.Install  = Get-InstallOutcome $r.ExitCode
                if ($r.ExitCode -in 3010, 1641) { $script:RebootRequired = $true }

                $level = if ($r.Install -like 'Installed*') { 'SUCCESS' } elseif ($r.Install -eq 'Not applicable') { 'WARN' } else { 'ERROR' }
                Write-PatchLog "  Result: $($r.Install) (exit code $($r.ExitCode))" -Level $level
            }
            catch {
                Write-PatchLog "  Install error: $($_.Exception.Message)" -Level ERROR
                $r.Install = 'Failed (error)'
            }
        }

        # Verify against Windows Installer's patch registration
        Write-PatchLog ''
        Write-PatchLog '=== Verifying patches ==='

        foreach ($r in $toInstall) {
            if ($r.Install -notlike 'Installed*') { continue }

            $states     = @(Get-MspInstallState -PatchCode $r.PatchCode -InstalledProducts $r.TargetProducts)
            $r.Verified = Test-MspApplied $states

            foreach ($st in $states) {
                $level = if ($st.State -in 'Applied', 'Superseded') { 'SUCCESS' } else { 'ERROR' }
                Write-PatchLog "$($r.Latest) on $($st.ProductCode): $($st.State)" -Level $level
            }
        }

        # Clean up
        Write-PatchLog ''
        Write-PatchLog '=== Cleaning up patch files ==='
        Write-PatchLog "Waiting $PatchCleanupDelaySeconds seconds for file locks to clear..."
        Start-Sleep -Seconds $PatchCleanupDelaySeconds
        Remove-PatchFile -Results $toInstall -DownloadFolder $PatchDestination `
            -Retries $PatchCleanupRetries -DelaySeconds $PatchCleanupDelaySeconds
    }

    # --- Summary --------------------------------------------------------------
    Write-PatchLog ''
    Write-PatchLog '=== Patch summary ==='
    $summaryText = $results | Format-Table Category, Prefix, Latest, Check, Download, Install, Verified, Cleanup -AutoSize | Out-String -Width 250
    Invoke-Muted { Write-Host $summaryText }

    if (@($missingRequiredApps).Count -gt 0) {
        Write-PatchLog "Required base app(s) missing on this machine: $($missingRequiredApps -join ', ')" -Level WARN
    }

    $failed = @($results | Where-Object {
        $_.Download -eq 'Failed' -or $_.Install -like 'Failed*' -or $_.Verified -eq $false
    })

    if ($script:RebootRequired) {
        Write-PatchLog 'A reboot is required to finish installing one or more patches.' -Level WARN
    }

    $script:PatchFailureCount = $failed.Count
    if ($failed.Count -eq 0) {
        Write-PatchLog 'Patching completed successfully.' -Level SUCCESS
    }

    # One-line result for the console (the full table above is in the log)
    $patchedCount = @($results | Where-Object { $_.Install -like 'Installed*' }).Count
    $currentCount = @($results | Where-Object { $_.Install -eq 'Already installed' }).Count
    $patchLine    = "Patching: $patchedCount installed, $currentCount already installed, $($failed.Count) failed."
    if ($failed.Count -gt 0) { Write-PatchLog "$patchLine Details are in the log: $LogPath" -Level WARN }
    else                     { Write-PatchLog $patchLine -Key }
}

# ----------------------------------------------------------------------------
# Force uninstall (option 4)
# Uninstalls ImageRight and the Sagitta Launcher, then deletes their folders. Continues past individual
# failures so the folders are still removed; failures are counted and reported at the end.
# ----------------------------------------------------------------------------
function Invoke-ForceUninstall {
    $script:UninstallFailureCount = 0

    # Stop anything that could hold files open
    $procs = Get-Process -Name 'ImageRight*', 'Sagitta*' -ErrorAction SilentlyContinue
    if ($procs) {
        Write-Info "Stopping processes: $((($procs | Select-Object -ExpandProperty Name -Unique) -join ', '))"
        $procs | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
    }

    $svc = Get-Service -Name $IRServiceName -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Stopped') {
        Write-Info "Stopping service '$IRServiceName'..."
        Stop-Service -Name $IRServiceName -Force -ErrorAction SilentlyContinue
    }

    # Find every matching product (Sagitta Launcher first, then ImageRight), without duplicates
    $allApps = @(Get-ItemProperty -Path $UninstallRegistryPaths -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName })

    $seen    = @{}
    $targets = @()
    foreach ($pattern in @($SagittaDisplayNamePattern, '*ImageRight*')) {
        foreach ($item in @($allApps | Where-Object { $_.DisplayName -like $pattern })) {
            if ($seen.ContainsKey($item.PSChildName)) { continue }
            $seen[$item.PSChildName] = $true
            $targets += $item
        }
    }

    if (@($targets).Count -eq 0) {
        Write-Info "No ImageRight or Sagitta Launcher products found in Add/Remove Programs."
        return
    }

    $total = @($targets).Count
    $n     = 0
    foreach ($item in $targets) {
        $n++
        $productCode = $item.PSChildName

        if ($productCode -notmatch '^\{[0-9A-Fa-f\-]{36}\}$') {
            Write-Warn "Cannot uninstall non-MSI entry '$($item.DisplayName)' automatically. Remove it manually."
            $script:UninstallFailureCount++
            continue
        }

        Write-Info "Uninstalling '$($item.DisplayName)' $($item.DisplayVersion) ($n of $total)..." -Key

        $logFile = Join-Path $MsiLogFolder ("ForceUninstall_{0}.log" -f ($productCode -replace '[{}]', ''))
        $msiArgs = @('/x', "`"$productCode`"", '/qn', '/norestart', "/l*v `"$logFile`"")

        try {
            # 1605 = product not installed (stale entry) - treat as OK
            Invoke-MsiStep -StepName "Uninstall $($item.DisplayName)" -Arguments $msiArgs -ExtraOkCodes @(1605)
        }
        catch {
            Write-Warn "$($_.Exception.Message)"
            $script:UninstallFailureCount++
        }
    }
}

function Remove-ImageRightFolders {
    foreach ($folder in $ForceRemoveFolders) {
        # Safety net: only ever delete a folder literally named ImageRight
        if ($folder -notmatch '\\ImageRight$') {
            Write-Warn "Refusing to delete unexpected path: $folder"
            $script:UninstallFailureCount++
            continue
        }

        if (-not (Test-Path -LiteralPath $folder)) {
            Write-Info "Not present, nothing to delete: $folder"
            continue
        }

        Write-Info "Deleting $folder ..." -Key
        for ($attempt = 1; $attempt -le $ForceRemoveRetries; $attempt++) {
            try {
                Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction Stop
                break
            }
            catch {
                if ($attempt -lt $ForceRemoveRetries) {
                    Write-Warn "Some files in $folder are in use (attempt $attempt of $ForceRemoveRetries): $($_.Exception.Message) Retrying in $ForceRemoveDelaySeconds seconds."
                    Start-Sleep -Seconds $ForceRemoveDelaySeconds
                }
            }
        }

        if (Test-Path -LiteralPath $folder) {
            Write-Warn "Could not fully delete $folder. Files may be in use; a reboot and a second run may be needed."
            $script:UninstallFailureCount++
        }
        else {
            Write-Ok "Deleted $folder"
        }
    }
}

# ----------------------------------------------------------------------------
# ImageRight configuration check / update (options 5 and 6)
# ----------------------------------------------------------------------------
function Get-ConfigCheckResults {
    # Looks at every config in $IRConfigFiles (prints nothing). One object per config; Database is its status: a
    # database name (THGx / Riverlands / THG3), Multiple, None (no known database), Unreadable, TextFound /
    # TextMissing (configs checked for text instead of a database), Missing (required file missing), ConfigMissing
    # (the app is installed but its config is missing), or NotInstalled (companion app not installed).
    $InstalledApps = @(Get-InstalledApplication)

    foreach ($Config in $IRConfigFiles) {
        $File   = $Config.Path
        $Exists = Test-Path -LiteralPath $File -PathType Leaf
        $Found  = @()
        $Note   = ''
        $ReadOK = $false

        # Is the app itself installed? (only entries that have an AppName)
        $AppDetected = $false
        if ($Config.AppName) {
            $AppDetected = [bool](Test-AppInstalled -DisplayName $Config.AppName -InstalledApps $InstalledApps)
        }

        $TextFound = $false
        if ($Exists) {
            try {
                if ($Config.RequiredText) {
                    # No database in this file: just confirm the required text is inside it (literal, case-insensitive)
                    $TextFound = [bool](Select-String -LiteralPath $File -Pattern $Config.RequiredText -SimpleMatch -Quiet -ErrorAction Stop)
                }
                else {
                    foreach ($Key in $ConfigDatabases.Keys) {
                        if (Select-String -LiteralPath $File -Pattern $Key -SimpleMatch -Quiet -ErrorAction Stop) {
                            $Found += $ConfigDatabases[$Key]
                        }
                    }
                }
                $ReadOK = $true
            }
            catch {
                $Note = "Could not read file: $($_.Exception.Message)"
            }
        }

        if (-not $Exists) {
            if ($Config.Required)  { $Status = 'Missing' }
            elseif ($AppDetected)  { $Status = 'ConfigMissing' }
            else                   { $Status = 'NotInstalled' }
        }
        elseif (-not $ReadOK)          { $Status = 'Unreadable' }
        elseif ($Config.RequiredText)  { $Status = if ($TextFound) { 'TextFound' } else { 'TextMissing' } }
        elseif ($Found.Count -eq 1)    { $Status = $Found[0] }
        elseif ($Found.Count -gt 1)    { $Status = 'Multiple' }
        else                           { $Status = 'None' }

        [PSCustomObject]@{
            Name         = $Config.Name
            File         = $File
            Required     = $Config.Required
            Present      = $Exists
            AppName      = $Config.AppName
            AppInstalled = $AppDetected
            Database     = $Status
            Matches      = $Found
            Note         = $Note
            RequiredText = $Config.RequiredText
        }
    }
}

function Get-ConfigIssueCount {
    # How many configs fail the check: everything except a known database, a multi-database file, a config whose
    # companion app isn't installed, an installed app with no config, and a found required text.
    param([object[]]$Results)

    $PassStatuses = @($ConfigDatabases.Values) + 'Multiple' + 'NotInstalled' + 'ConfigMissing' + 'TextFound'
    @($Results | Where-Object { $PassStatuses -notcontains $_.Database }).Count
}

function Test-ImageRightConfigs {
    # Detailed per-file report (the install and config update options write it to the log). Returns the failure
    # count (0 = pass).
    Write-Host ""
    Write-Host "ImageRight config check on $env:COMPUTERNAME" -ForegroundColor Cyan
    Write-Host ("-" * 70)

    $Results = @(Get-ConfigCheckResults)

    foreach ($r in $Results) {
        Write-Host ""
        Write-Host $r.Name

        if ($r.AppName) {
            if ($r.AppInstalled) { Write-Host "   App Installed    : YES" -ForegroundColor Green }
            else                 { Write-Host "   App Installed    : NO"  -ForegroundColor DarkGray }
        }

        $label = if ($r.RequiredText) { 'AMS360 Pointer  ' } else { 'Database Found  ' }

        switch ($r.Database) {
            'Missing'       { Write-Host "   Config Present   : NO (required file missing)" -ForegroundColor Red }
            'ConfigMissing' { Write-Host "   Config Present   : NO (the app is installed but its config file is missing)" -ForegroundColor Yellow }
            'NotInstalled'  { Write-Host "   Config Present   : NO (companion app not installed)" -ForegroundColor DarkGray }
            default         { Write-Host "   Config Present   : YES" -ForegroundColor Green }
        }

        switch ($r.Database) {
            { $_ -in 'Missing', 'ConfigMissing', 'NotInstalled' } { Write-Host "   $label : N/A" -ForegroundColor DarkGray }
            'Unreadable'  { Write-Host "   $label : ERROR - $($r.Note)" -ForegroundColor Yellow }
            'TextFound'   { Write-Host "   AMS360 Pointer   : FOUND" -ForegroundColor Green }
            'TextMissing' { Write-Host "   AMS360 Pointer   : NOT FOUND ($($r.RequiredText))" -ForegroundColor Red }
            'Multiple' {
                Write-Host "   Database Found   : MULTI-DATABASE ($($r.Matches -join ', '))" -ForegroundColor Yellow
                Write-Host "   Note             : Special instance - user can toggle between databases" -ForegroundColor Yellow
            }
            'None'        { Write-Host "   Database Found   : NONE (no known database string)" -ForegroundColor Red }
            default       { Write-Host "   Database Found   : $($r.Database)" -ForegroundColor Green }
        }
    }

    # Summary
    Write-Host ""
    Write-Host ("-" * 70)
    $RequiredCount = @($IRConfigFiles | Where-Object { $_.Required }).Count
    $OptionalCount = @($IRConfigFiles).Count - $RequiredCount
    Write-Host "Summary ($RequiredCount required, $OptionalCount optional):" -ForegroundColor Cyan
    foreach ($Name in $ConfigDatabases.Values) {
        $Count = @($Results | Where-Object { $_.Database -eq $Name }).Count
        if ($Count) { Write-Host ("  {0,-24}: {1}" -f $Name, $Count) -ForegroundColor Green }
    }
    $NotInstalled = @($Results | Where-Object { $_.Database -eq "NotInstalled" }).Count
    $Multiple     = @($Results | Where-Object { $_.Database -eq "Multiple" }).Count
    $NoDb         = @($Results | Where-Object { $_.Database -eq "None" }).Count
    $Missing      = @($Results | Where-Object { $_.Database -eq "Missing" }).Count
    $ReadErrors   = @($Results | Where-Object { $_.Database -eq "Unreadable" }).Count
    if ($NotInstalled) { Write-Host "  Optional not installed  : $NotInstalled" -ForegroundColor DarkGray }
    if ($Multiple)     { Write-Host "  Multi-database files    : $Multiple"     -ForegroundColor Yellow }
    if ($NoDb)         { Write-Host "  No database             : $NoDb"         -ForegroundColor Red }
    if ($Missing)      { Write-Host "  Required files missing  : $Missing"      -ForegroundColor Red }
    if ($ReadErrors)   { Write-Host "  Unreadable files        : $ReadErrors"   -ForegroundColor Yellow }
    $AppNoConfig = @($Results | Where-Object { $_.Database -eq "ConfigMissing" }).Count
    if ($AppNoConfig)  { Write-Host "  Installed app, no config: $AppNoConfig"  -ForegroundColor Yellow }
    $TextOk  = @($Results | Where-Object { $_.Database -eq "TextFound" }).Count
    $TextBad = @($Results | Where-Object { $_.Database -eq "TextMissing" }).Count
    if ($TextOk)       { Write-Host "  AMS360 pointer found    : $TextOk"       -ForegroundColor Green }
    if ($TextBad)      { Write-Host "  AMS360 pointer missing  : $TextBad"      -ForegroundColor Red }

    # Apps: installed or not (core apps first, then companion apps)
    foreach ($Group in @(@{ Title = 'Core apps'; Required = $true }, @{ Title = 'Companion apps'; Required = $false })) {
        $GroupApps = @($Results | Where-Object { $_.AppName -and ($_.Required -eq $Group.Required) } |
            Group-Object AppName | ForEach-Object { $_.Group[0] })
        if ($GroupApps.Count -gt 0) {
            Write-Host ""
            Write-Host "$($Group.Title):" -ForegroundColor Cyan
            foreach ($c in $GroupApps) {
                if ($c.AppInstalled) { Write-Host ("  {0,-32}: YES" -f $c.Name) -ForegroundColor Green }
                else                 { Write-Host ("  {0,-32}: NO"  -f $c.Name) -ForegroundColor DarkGray }
            }
        }
    }

    # Multi-database (special instance) notice
    if ($Multiple) {
        $MultiDbs = @($Results | Where-Object { $_.Database -eq "Multiple" } | ForEach-Object { $_.Matches }) | Select-Object -Unique
        Write-Host ""
        Write-Host "NOTE: Multi-database instance detected." -ForegroundColor Yellow
        Write-Host "      This user can toggle between: $($MultiDbs -join ', ')" -ForegroundColor Yellow
    }

    # Pass = no required files missing, and every present file maps to at least one known database
    $Failures = Get-ConfigIssueCount -Results $Results

    Write-Host ""
    if ($Failures -eq 0) {
        Write-Host "RESULT: PASS" -ForegroundColor Green
    }
    else {
        Write-Host "RESULT: FAIL ($Failures issue(s))" -ForegroundColor Red
    }
    Write-Host ""

    return $Failures
}


function Format-VersionLine {
    # "26.1" -> "26.1.*": the version line an app is expected to be on.
    param([Parameter(Mandatory = $true)][version]$Version)
    '{0}.{1}.*' -f $Version.Major, $Version.Minor
}

function Get-AppVersionState {
    # Compares an installed version with the version it should be at: 'Current', 'Outdated', or 'Unknown' (the
    # installed version can't be read).
    param([string]$InstalledVersion, [Parameter(Mandatory = $true)][version]$Required)

    $v = $null
    try { $v = [version]$InstalledVersion } catch { return 'Unknown' }
    if ($v -lt $Required) { 'Outdated' } else { 'Current' }
}

function Get-CoreAppStatus {
    # One object per core app ($CoreApps): the app, its Add/Remove Programs entry (or $null), and State: Missing,
    # Outdated (below its MinVersion), Unknown (version can't be read), or Current.
    param([object[]]$InstalledApps = (Get-InstalledApplication))

    foreach ($core in $CoreApps) {
        $lookup = if ($core.AppName) { $core.AppName } else { $core.Name }
        $entry  = Test-AppInstalled -DisplayName $lookup -InstalledApps $InstalledApps
        $state  = if ($entry) { Get-AppVersionState -InstalledVersion $entry.DisplayVersion -Required $core.MinVersion } else { 'Missing' }
        [pscustomobject]@{ App = $core; Entry = $entry; State = $state }
    }
}

function Invoke-ImageRightHealthCheck {
    # Option 5: a short, read-only health report. Always looks for the core apps ($CoreApps): present ones are green,
    # one below its version line (26.1.* for the suite apps, 9.0.* for the Document Converter, 1.5.* for the Sagitta
    # Launcher) is yellow, a missing one is red. Other ImageRight products are listed with their versions, then one
    # line per config. A missing core app counts as an issue; an app that needs an update is called out in the result
    # but does not fail the check. Returns the issue count (0 = pass).
    Write-Host ""
    Write-Host "ImageRight health check on $env:COMPUTERNAME" -ForegroundColor Cyan
    Write-Host ("-" * 70)

    $installedApps = @(Get-InstalledApplication)
    $outdated      = @()

    Write-Host "Core apps" -ForegroundColor Cyan
    $coreMissing = 0
    $coreFound   = @()
    foreach ($c in @(Get-CoreAppStatus -InstalledApps $installedApps)) {
        if ($c.State -eq 'Missing') {
            $coreMissing++
            Write-Host ("  {0,-46} NOT INSTALLED" -f $c.App.Name) -ForegroundColor Red
            continue
        }

        $coreFound += $c.Entry.DisplayName
        switch ($c.State) {
            'Outdated' { $color = 'Yellow'; $note = "  needs update (expected $(Format-VersionLine $c.App.MinVersion) or later)"; $outdated += $c.Entry.DisplayName }
            'Unknown'  { $color = 'Yellow'; $note = '  (version not readable)' }
            default    { $color = 'Green';  $note = '' }
        }
        Write-Host ("  {0,-46} {1}{2}" -f $c.Entry.DisplayName, $c.Entry.DisplayVersion, $note) -ForegroundColor $color
    }

    $others = @($installedApps |
        Where-Object { $_.DisplayName -like '*ImageRight*' -or $_.DisplayName -like $SagittaDisplayNamePattern } |
        Where-Object { $coreFound -notcontains $_.DisplayName } |
        Sort-Object DisplayName, DisplayVersion -Unique)

    if ($others.Count -gt 0) {
        Write-Host ""
        Write-Host "Other ImageRight products ($($others.Count))" -ForegroundColor Cyan
        foreach ($p in $others) {
            # An optional app (Scanner, EMC, Workflow Studio) is held to its version line; anything else is just listed
            $optional = $OptionalApps | Where-Object { $p.DisplayName -like $_.AppName } | Select-Object -First 1
            $color = 'Green'
            $note  = ''
            if ($optional) {
                switch (Get-AppVersionState -InstalledVersion $p.DisplayVersion -Required $optional.MinVersion) {
                    'Outdated' { $color = 'Yellow'; $note = "  needs update (expected $(Format-VersionLine $optional.MinVersion) or later)"; $outdated += $p.DisplayName }
                    'Unknown'  { $color = 'Yellow'; $note = '  (version not readable)' }
                }
            }
            Write-Host ("  {0,-46} {1}{2}" -f $p.DisplayName, $p.DisplayVersion, $note) -ForegroundColor $color
        }
    }

    $results = @(Get-ConfigCheckResults)
    Write-Host ""
    Write-Host "Config files" -ForegroundColor Cyan

    $notExpected = @()
    foreach ($r in $results) {
        if ($r.Database -eq 'NotInstalled') { $notExpected += ($r.Name -replace '^ImageRight ', ''); continue }

        switch ($r.Database) {
            'Missing'       { $text = 'MISSING (required)';                  $color = 'Red' }
            'ConfigMissing' { $text = 'missing (the app is installed)';      $color = 'Yellow' }
            'Unreadable'    { $text = 'UNREADABLE';                          $color = 'Red' }
            'TextFound'     { $text = 'AMS360 pointer OK';                   $color = 'Green' }
            'TextMissing'   { $text = 'AMS360 pointer NOT FOUND';            $color = 'Red' }
            'Multiple'      { $text = "MULTI-DATABASE ($($r.Matches -join ', '))"; $color = 'Yellow' }
            'None'          { $text = 'NO known database';                   $color = 'Red' }
            default         { $text = $r.Database;                           $color = 'Green' }
        }
        Write-Host ("  {0,-38} {1}" -f $r.Name, $text) -ForegroundColor $color
    }
    if ($notExpected.Count -gt 0) {
        Write-Host ("  Not installed, so no config expected: {0}" -f ($notExpected -join ', ')) -ForegroundColor DarkGray
    }

    $issues = (Get-ConfigIssueCount -Results $results) + $coreMissing
    Write-Host ""
    if ($issues -gt 0) {
        Write-Host "RESULT: FAIL ($issues issue(s))" -ForegroundColor Red
        if ($outdated.Count -gt 0) {
            Write-Host "        $($outdated.Count) app(s) also need to be updated" -ForegroundColor Yellow
        }
    }
    elseif ($outdated.Count -gt 0) {
        Write-Host "RESULT: PASS - $($outdated.Count) app(s) need to be updated" -ForegroundColor Yellow
    }
    else {
        Write-Host "RESULT: PASS" -ForegroundColor Green
    }
    if ($outdated.Count -gt 0) {
        Write-Host "        To update: $($outdated -join ', ')  (run option 1)" -ForegroundColor Yellow
    }
    Write-Host ""

    return $issues
}

function Get-ConfigPackage {
    # Downloads (BITS first, Invoke-WebRequest fallback), verifies its SHA-256 hash, and extracts the config
    # package. Throws if it cannot be downloaded, fails verification, or cannot be extracted.
    if ($ConfigExpectedSha256 -notmatch '^[0-9A-Fa-f]{64}$') {
        throw "ConfigExpectedSha256 is missing or is not a valid 64-character SHA-256 value. Refusing to download an unverifiable package."
    }

    Write-Info "Config package: $ConfigPackageUrl"

    # Clear any previous download/extraction so stale files are never used
    foreach ($item in @($ConfigZipPath, $ConfigExtractPath)) {
        if (Test-Path -LiteralPath $item) {
            Remove-Item -LiteralPath $item -Recurse -Force -ErrorAction Stop
        }
    }

    $downloaded   = $false
    $hashMismatch = $null
    for ($attempt = 1; $attempt -le $DownloadRetries; $attempt++) {
        Write-Info "Downloading config package (attempt $attempt of $DownloadRetries)..." -Key
        try {
            # The package is small, so BITS progress lines would just flash by (or read 0.0 MB). The console shows the
            # package name and its size once the download is done; the BITS progress still goes to the log.
            $script:SuppressBitsProgress = $true
            Save-FileWithFallback -Url $ConfigPackageUrl -Destination $ConfigZipPath

            if ((Test-Path -LiteralPath $ConfigZipPath) -and (Get-Item -LiteralPath $ConfigZipPath).Length -gt 0) {
                Write-Info ("Downloaded {0} ({1})" -f $ConfigPackageUrl.Split('/')[-1], (Format-FileSize (Get-Item -LiteralPath $ConfigZipPath).Length)) -Key
                Write-Info "Verifying SHA-256 hash..."
                $actualHash = (Get-FileHash -LiteralPath $ConfigZipPath -Algorithm SHA256).Hash
                if ($actualHash -ieq $ConfigExpectedSha256) {
                    Write-Ok "Config package verified (SHA-256 match)." -Key
                    $downloaded = $true
                }
                else {
                    # A hash mismatch is not retried: stop and fail
                    $hashMismatch = $actualHash
                }
                break
            }
            Write-Warn "The downloaded file is missing or empty."
        }
        catch {
            Write-Warn "Download attempt $attempt failed: $($_.Exception.Message)"
        }
        finally {
            $script:SuppressBitsProgress = $false
        }

        if (Test-Path -LiteralPath $ConfigZipPath) {
            Remove-Item -LiteralPath $ConfigZipPath -Force -ErrorAction SilentlyContinue
        }
        if ($attempt -lt $DownloadRetries) { Start-Sleep -Seconds 5 }
    }

    if ($hashMismatch) {
        Remove-Item -LiteralPath $ConfigZipPath -Force -ErrorAction SilentlyContinue
        throw "SHA-256 mismatch for the config package. Expected $ConfigExpectedSha256 but got $hashMismatch. The download was discarded."
    }

    if (-not $downloaded) {
        throw "The config package could not be downloaded from $ConfigPackageUrl."
    }

    Write-Ok ("Downloaded {0:N1} MB." -f ((Get-Item -LiteralPath $ConfigZipPath).Length / 1MB))

    Write-Info "Extracting to $ConfigExtractPath ..."
    Expand-Archive -LiteralPath $ConfigZipPath -DestinationPath $ConfigExtractPath -Force -ErrorAction Stop
    Write-Ok "Extraction complete."
    $script:ConfigPackageReady = $true
}

function Remove-ConfigPackage {
    # Removes the downloaded zip and extracted folder, quietly (only failures are reported). Backups are left in place.
    if ($ConfigKeepPackage) {
        Write-Info "Package cleanup skipped (`$ConfigKeepPackage is set). Files left in $TempRoot"
        return
    }

    foreach ($item in @($ConfigZipPath, $ConfigExtractPath)) {
        if (Test-Path -LiteralPath $item) {
            try {
                Remove-Item -LiteralPath $item -Recurse -Force -ErrorAction Stop
            }
            catch {
                Write-Warn "Could not remove $item - $($_.Exception.Message)"
            }
        }
    }
}

function Write-ConfigUpdateSummary {
    # One-line console result for a (muted) Update-ImageRightConfigs run; the per-file detail is in the log.
    param([string]$Label, [int]$Errors)

    $line = "$Label configs: $($script:CfgReplaced) replaced, $($script:CfgCopied) copied, $($script:CfgSkipped) skipped, $Errors error(s)."
    if ($Errors -gt 0) { Write-Warn "$line Details are in the log: $LogPath" }
    else               { Write-Ok $line -Key }

    if ($script:CfgBackupFolder) { Write-Info "Originals backed up to: $($script:CfgBackupFolder)" -Key }
}

function Write-ConfigCheckSummary {
    # One-line console result for a (muted) Test-ImageRightConfigs run; the full report is in the log.
    param([int]$Issues)

    if ($Issues -gt 0) { Write-Warn "Config check: FAIL ($Issues issue(s)). Details are in the log: $LogPath" }
    else               { Write-Ok "Config check: PASS" -Key }
}

function Get-InstalledConfigProfile {
    # Looks at the ImageRight config files already on this machine and works out which config set they belong to.
    # Profile = 'THGx' or 'RIV' (every config with a database points to the same one), 'None' (no config with a
    # known database), or 'Mixed' (a multi-database file, a database with no config set such as THG3, an unreadable
    # file, or configs that point to different databases).
    $profiles = @()
    $unmapped = @()

    foreach ($c in $IRConfigFiles) {
        if ($c.RequiredText) { continue }                                          # this file has no database in it
        if (-not (Test-Path -LiteralPath $c.Path -PathType Leaf)) { continue }

        $dbs = @()
        try {
            foreach ($key in $ConfigDatabases.Keys) {
                if (Select-String -LiteralPath $c.Path -Pattern $key -SimpleMatch -Quiet -ErrorAction Stop) {
                    $dbs += $ConfigDatabases[$key]
                }
            }
        }
        catch {
            $unmapped += "$($c.Name): could not be read"
            continue
        }

        if ($dbs.Count -eq 0) { continue }
        if ($dbs.Count -gt 1) {
            $unmapped += "$($c.Name): multi-database ($($dbs -join ', '))"
        }
        elseif ($ConfigDatabaseProfiles.ContainsKey($dbs[0])) {
            $profiles += $ConfigDatabaseProfiles[$dbs[0]]
        }
        else {
            $unmapped += "$($c.Name): $($dbs[0])"
        }
    }

    $distinct = @($profiles | Sort-Object -Unique)
    if ($unmapped.Count -gt 0) { return [pscustomobject]@{ Profile = 'Mixed'; Detail = ($unmapped -join '; ') } }
    if ($distinct.Count -eq 0) { return [pscustomobject]@{ Profile = 'None';  Detail = 'no config with a known database was found' } }
    if ($distinct.Count -gt 1) { return [pscustomobject]@{ Profile = 'Mixed'; Detail = 'the configs point to different databases' } }
    [pscustomobject]@{ Profile = $distinct[0]; Detail = "$($profiles.Count) config file(s)" }
}

function Save-ConfigSnapshot {
    # Copies every config file that exists (from $IRConfigFiles) into a new folder under $ConfigBackupRoot and
    # returns that folder. Used before an upgrade removes the existing install, to keep configs as they are.
    $folder = Join-Path $ConfigBackupRoot ("upgrade-{0}" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    New-Item -ItemType Directory -Path $folder -Force | Out-Null

    $count = 0
    foreach ($c in $IRConfigFiles) {
        if (Test-Path -LiteralPath $c.Path -PathType Leaf) {
            Copy-Item -LiteralPath $c.Path -Destination (Join-Path $folder (Split-Path -Path $c.Path -Leaf)) -Force -ErrorAction Stop
            $count++
        }
    }
    Write-Info "Saved $count existing config file(s) to $folder"
    $folder
}

function Restore-ConfigSnapshot {
    # Puts saved config files back where they were (creating folders as needed). With -OnlyNames, only those
    # $IRConfigFiles entries. Returns the error count.
    param(
        [Parameter(Mandatory = $true)][string]$Folder,
        [string[]]$OnlyNames
    )

    $errors = 0
    Write-Host ""
    Write-Host "Restoring saved config files from $Folder" -ForegroundColor Cyan
    foreach ($c in $IRConfigFiles) {
        if ($OnlyNames -and ($c.Name -notin $OnlyNames)) { continue }

        $saved = Join-Path $Folder (Split-Path -Path $c.Path -Leaf)
        if (-not (Test-Path -LiteralPath $saved -PathType Leaf)) { continue }

        try {
            $dir = Split-Path -Path $c.Path -Parent
            if (-not (Test-Path -LiteralPath $dir -PathType Container)) {
                New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null
            }
            Copy-Item -LiteralPath $saved -Destination $c.Path -Force -ErrorAction Stop
            Write-Host "   $($c.Name): restored" -ForegroundColor Green
        }
        catch {
            Write-Host "   $($c.Name): FAILED - $($_.Exception.Message)" -ForegroundColor Red
            $errors++
        }
    }
    return $errors
}

function Resolve-ConfigProfile {
    # Chooses the config set to install. -Riv (an explicit choice) wins. Otherwise the configs already on this
    # machine decide, so an upgrade keeps THGx machines on THGx and RIV machines on RIV; with nothing to go by it is
    # THGx. When the existing configs map to no single set: with -AllowPreserve they are saved and will be restored
    # after the install instead of being replaced; without it a warning is shown and THGx is used.
    # Returns Profile / Preserve / Snapshot.
    param([switch]$Riv, [switch]$AllowPreserve)

    $result = [pscustomobject]@{ Profile = 'THGx'; Preserve = $false; Snapshot = $null }

    if ($Riv) {
        $result.Profile = 'RIV'
        Write-Info "Config set: RIV (-riv was specified)." -Key
        return $result
    }

    $found = Get-InstalledConfigProfile
    switch ($found.Profile) {
        'THGx' { Write-Info "Config set: THGx (the existing configs point to THGx)." -Key }
        'RIV'  {
            $result.Profile = 'RIV'
            Write-Info "Config set: RIV (the existing configs point to Riverlands)." -Key
        }
        'None' { Write-Info "Config set: THGx (there are no existing configs to go by)." -Key }
        default {
            if ($AllowPreserve) {
                $result.Preserve = $true
                $result.Snapshot = Save-ConfigSnapshot
                Write-Warn "The existing configs match no single THGx or RIV set ($($found.Detail)). They were saved to $($result.Snapshot) and will be put back after the install instead of being replaced."
            }
            else {
                Write-Warn "The existing configs match no single THGx or RIV set ($($found.Detail)). The THGx configs will be used; use -riv for RIV."
            }
        }
    }
    $result
}

function Get-ConfigSourceFolder {
    # Finds the THGx / RIV folder anywhere in the extracted config package (handles a wrapping top-level folder).
    param([Parameter(Mandatory = $true)][string]$ConfigName)

    $folderName = $ConfigPackageFolders[$ConfigName]
    $folder = Get-ChildItem -LiteralPath $ConfigExtractPath -Directory -Recurse |
        Where-Object { $_.Name -eq $folderName } |
        Select-Object -First 1

    if (-not $folder) {
        throw "Folder '$folderName' was not found in the config package."
    }
    $folder.FullName
}

function Update-ImageRightConfigs {
    # Backs up and replaces each present config from the source folder. Returns the error count.
    # With -CreateMissingFolders (the install flow), a required config whose folder doesn't exist yet gets the
    # folder created instead of failing as "application not installed".
    # With -NoBackup (the install flow), existing configs are simply overwritten: the defaults the MSIs just
    # installed hold nothing worth keeping.
    # With -OnlyNames (the optional app installs), only the config entries with those Names are processed, and a
    # missing config is copied in even if it is an optional (companion) one, because the app was just installed.
    param(
        [string]$SourceFolder,
        [string]$Label,
        [switch]$CreateMissingFolders,
        [switch]$NoBackup,
        [string[]]$OnlyNames
    )

    $script:CfgReplaced = 0
    $script:CfgCopied   = 0
    $script:CfgSkipped  = 0
    $script:CfgBackupFolder = $null

    if (-not $NoBackup) {
        $BackupFolder = Join-Path $ConfigBackupRoot (Get-Date -Format "yyyyMMdd-HHmmss")
        New-Item -ItemType Directory -Path $BackupFolder -Force | Out-Null
        $script:CfgBackupFolder = $BackupFolder
    }

    Write-Host ""
    Write-Host "Replacing config files with $Label versions" -ForegroundColor Cyan
    Write-Host ("-" * 70)

    $Errors = 0
    foreach ($Config in $IRConfigFiles) {
        if ($OnlyNames -and ($Config.Name -notin $OnlyNames)) { continue }

        $FileName = Split-Path -Path $Config.Path -Leaf
        $Source   = Join-Path $SourceFolder $FileName

        Write-Host ""
        Write-Host $Config.Name

        $Present = Test-Path -LiteralPath $Config.Path -PathType Leaf

        # Optional config not present = companion app not installed; leave it alone
        if (-not $Present -and -not $Config.Required -and -not $OnlyNames) {
            Write-Host "   Action           : SKIPPED (companion app not installed)" -ForegroundColor DarkGray
            $script:CfgSkipped++
            continue
        }
        # Required config missing AND its folder missing = application not installed
        $TargetFolder = Split-Path -Path $Config.Path -Parent
        if (-not $Present -and -not (Test-Path -LiteralPath $TargetFolder -PathType Container)) {
            if ($CreateMissingFolders) {
                try {
                    New-Item -ItemType Directory -Path $TargetFolder -Force -ErrorAction Stop | Out-Null
                }
                catch {
                    Write-Host "   Action           : FAILED - could not create $TargetFolder - $($_.Exception.Message)" -ForegroundColor Red
                    $Errors++
                    continue
                }
            }
            else {
                Write-Host "   Action           : FAILED (application not installed - folder missing: $TargetFolder)" -ForegroundColor Red
                $Errors++
                continue
            }
        }
        if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
            Write-Host "   Action           : FAILED ($FileName not found in $Label package folder)" -ForegroundColor Red
            $Errors++
            continue
        }

        try {
            if ($Present) {
                if (-not $NoBackup) {
                    Copy-Item -LiteralPath $Config.Path -Destination (Join-Path $BackupFolder $FileName) -Force -ErrorAction Stop
                }
                Copy-Item -LiteralPath $Source -Destination $Config.Path -Force -ErrorAction Stop
                Write-Host "   Action           : REPLACED with $Label config" -ForegroundColor Green
                $script:CfgReplaced++
            }
            else {
                # Required config missing but application folder exists: copy it in
                Copy-Item -LiteralPath $Source -Destination $Config.Path -Force -ErrorAction Stop
                Write-Host "   Action           : COPIED $Label config (config was missing)" -ForegroundColor Green
                $script:CfgCopied++
            }
        }
        catch {
            Write-Host "   Action           : FAILED - $($_.Exception.Message)" -ForegroundColor Red
            $Errors++
        }
    }

    if (-not $NoBackup) {
        Write-Host ""
        Write-Host "Original files backed up to: $BackupFolder" -ForegroundColor Cyan
    }
    return $Errors
}

# ----------------------------------------------------------------------------
# Optional apps: ImageRight Scanner, Enterprise Management Console, Workflow Studio
# Installed ad hoc by option 2, and upgraded by option 1 only when they are already installed.
# ----------------------------------------------------------------------------
function Get-AdminPackage {
    # Downloads (BITS first, Invoke-WebRequest fallback), SHA-256 verifies, and extracts the optional app (admin)
    # package. Throws if it cannot be downloaded, fails verification, or cannot be extracted.
    if ($AdminExpectedSha256 -notmatch '^[0-9A-Fa-f]{64}$') {
        throw "AdminExpectedSha256 is missing or is not a valid 64-character SHA-256 value. Refusing to download an unverifiable package."
    }

    Write-Info "Optional app package: $AdminZipUrl"

    # Clear any previous download/extraction so stale files are never used
    foreach ($item in @($AdminZipPath, $AdminFolder)) {
        if (Test-Path -LiteralPath $item) {
            Remove-Item -LiteralPath $item -Recurse -Force -ErrorAction Stop
        }
    }

    $downloaded   = $false
    $hashMismatch = $null
    for ($attempt = 1; $attempt -le $DownloadRetries; $attempt++) {
        Write-Info "Downloading optional app package (attempt $attempt of $DownloadRetries). This can take several minutes..." -Key
        try {
            Save-FileWithFallback -Url $AdminZipUrl -Destination $AdminZipPath

            if ((Test-Path -LiteralPath $AdminZipPath) -and (Get-Item -LiteralPath $AdminZipPath).Length -gt 0) {
                Write-Info "Download complete. Verifying SHA-256 hash..."
                $actualHash = (Get-FileHash -LiteralPath $AdminZipPath -Algorithm SHA256).Hash
                if ($actualHash -ieq $AdminExpectedSha256) {
                    Write-Ok "Optional app package verified (SHA-256 match)." -Key
                    $downloaded = $true
                }
                else {
                    # A hash mismatch is not retried: stop and fail
                    $hashMismatch = $actualHash
                }
                break
            }
            Write-Warn "The downloaded file is missing or empty."
        }
        catch {
            Write-Warn "Download attempt $attempt failed: $($_.Exception.Message)"
        }

        if (Test-Path -LiteralPath $AdminZipPath) {
            Remove-Item -LiteralPath $AdminZipPath -Force -ErrorAction SilentlyContinue
        }
        if ($attempt -lt $DownloadRetries) { Start-Sleep -Seconds 5 }
    }

    if ($hashMismatch) {
        Remove-Item -LiteralPath $AdminZipPath -Force -ErrorAction SilentlyContinue
        throw "SHA-256 mismatch for the optional app package. Expected $AdminExpectedSha256 but got $hashMismatch. The download was discarded."
    }

    if (-not $downloaded) {
        throw "The optional app package could not be downloaded from $AdminZipUrl."
    }

    Write-Info "Extracting optional app package to $TempRoot ..."
    Unblock-File -LiteralPath $AdminZipPath
    Expand-Archive -LiteralPath $AdminZipPath -DestinationPath $TempRoot -Force -ErrorAction Stop

    if (-not (Test-Path -LiteralPath $AdminFolder)) {
        throw "The optional app folder was not found after extraction: $AdminFolder"
    }
    Write-Ok "Extraction complete."
    $script:AdminPackageReady = $true
}

function Remove-AdminPackage {
    # Removes the downloaded optional app zip and extracted folder, quietly (only failures are reported).
    if ($ConfigKeepPackage) { return }

    foreach ($item in @($AdminZipPath, $AdminFolder)) {
        if (Test-Path -LiteralPath $item) {
            try {
                Remove-Item -LiteralPath $item -Recurse -Force -ErrorAction Stop
            }
            catch {
                Write-Warn "Could not remove $item - $($_.Exception.Message)"
            }
        }
    }
}

function Initialize-AdminPackage {
    # Makes sure the optional app package is downloaded, verified, and extracted (once per run), then confirms the
    # MSIs for the given apps are in it. Throws if any is missing.
    param([Parameter(Mandatory = $true)][object[]]$Apps)

    if (-not $script:AdminPackageReady) { Get-AdminPackage }

    $missing = @()
    foreach ($a in $Apps) {
        $f = Join-Path $AdminFolder $a.Msi
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { $missing += $f }
    }
    if ($missing.Count -gt 0) {
        throw "The optional app package is missing MSI file(s):`n  $($missing -join "`n  ")"
    }
    Write-Ok "All required optional app MSI files are present."
}

function Get-MsiProductInfo {
    # Reads ProductName and ProductVersion from the Property table of an .msi file (nothing is installed or changed).
    # Either value is $null if it can't be read.
    param([Parameter(Mandatory = $true)][string]$Path)

    $result    = [ordered]@{ ProductName = $null; ProductVersion = $null }
    $installer = New-Object -ComObject WindowsInstaller.Installer
    $db        = $null
    try {
        $db = Invoke-ComMember $installer 'OpenDatabase' 'InvokeMethod' @($Path, 0)    # 0 = read-only
        foreach ($property in 'ProductName', 'ProductVersion') {
            $view = $record = $null
            try {
                $query  = "SELECT ``Value`` FROM ``Property`` WHERE ``Property``='$property'"
                $view   = Invoke-ComMember $db 'OpenView' 'InvokeMethod' @($query)
                Invoke-ComMember $view 'Execute' 'InvokeMethod' | Out-Null
                $record = Invoke-ComMember $view 'Fetch' 'InvokeMethod'
                if ($record) { $result[$property] = Invoke-ComMember $record 'StringData' 'GetProperty' @(1) }
            }
            finally {
                if ($view) { try { Invoke-ComMember $view 'Close' 'InvokeMethod' | Out-Null } catch { } }
                foreach ($com in @($record, $view)) {
                    if ($com) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($com) }
                }
            }
        }
    }
    catch { Write-Verbose "Could not read the properties of ${Path}: $($_.Exception.Message)" }
    finally {
        foreach ($com in @($db, $installer)) {
            if ($com) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($com) }
        }
    }
    [pscustomobject]$result
}

function Get-AppMsiPath {
    # Where an app's MSI is after its package has been extracted.
    param([Parameter(Mandatory = $true)]$App)
    if ($App.Package -eq 'Installer') { Join-Path $InstallerFolder $App.Msi } else { Join-Path $AdminFolder $App.Msi }
}

function Get-AppsForChoice {
    # Turns a -App / menu choice into the app definition(s) to install.
    param([Parameter(Mandatory = $true)][string]$Choice)

    $apps = switch ($Choice) {
        'IRScanner'   { @($OptionalApps | Where-Object { $_.Key -eq 'Scanner' }) }
        'IRAdminApps' { @($OptionalApps | Where-Object { $_.Key -in 'Admin', 'WFStudio' }) }
        default       { @($BaseApps | Where-Object { $_.Key -eq $Choice }) }
    }
    if (@($apps).Count -eq 0) { throw "Unknown app '$Choice'." }
    @($apps)
}

function Initialize-AppPackages {
    # Makes sure the package(s) the given apps come from are downloaded, verified, and extracted (once per run), then
    # confirms each app's MSI is there. Throws if any is missing.
    param([Parameter(Mandatory = $true)][object[]]$Apps)

    $installerApps = @($Apps | Where-Object { $_.Package -eq 'Installer' })
    if ($installerApps.Count -gt 0) {
        if (-not $script:InstallerPackageReady) {
            Get-InstallerPackage
            Expand-InstallerPackage
            $script:InstallerPackageReady = $true
        }
        $missing = @($installerApps | ForEach-Object { Get-AppMsiPath -App $_ } | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) })
        if ($missing.Count -gt 0) {
            throw "The installer package is missing MSI file(s):`n  $($missing -join "`n  ")"
        }
        Write-Ok "All required installer MSI files are present."
    }

    $adminApps = @($Apps | Where-Object { $_.Package -eq 'Admin' })
    if ($adminApps.Count -gt 0) { Initialize-AdminPackage -Apps $adminApps }
}

function Initialize-ConfigSource {
    # Makes sure the config package is downloaded, verified, and extracted (once per run), finds the THGx / RIV
    # folder in it, and confirms the named config files are in that folder. Returns the folder path.
    param(
        [Parameter(Mandatory = $true)][string]$ConfigName,
        [string[]]$ConfigNames = @()
    )

    if (-not $script:ConfigPackageReady) { Get-ConfigPackage }

    $source  = Get-ConfigSourceFolder -ConfigName $ConfigName
    $missing = @()
    foreach ($c in $IRConfigFiles) {
        if ($c.Name -notin $ConfigNames) { continue }
        $f = Join-Path $source (Split-Path -Path $c.Path -Leaf)
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { $missing += $f }
    }
    if ($missing.Count -gt 0) {
        throw "The $ConfigName config package folder is missing config file(s):`n  $($missing -join "`n  ")"
    }
    $source
}

function Get-OptionalAppPlan {
    # Which optional apps need upgrading in option 1. They are only ever upgraded when already installed, and only
    # those below their MinVersion (26.1.*); the core upgrade leaves them alone. Emits the app definitions that need
    # work.
    $installedApps = @(Get-InstalledApplication)
    foreach ($app in $OptionalApps) {
        $entry = Test-AppInstalled -DisplayName $app.AppName -InstalledApps $installedApps
        if (-not $entry) {
            Write-Info "  $($app.Name): not installed - skipped (optional apps are only upgraded when already present)."
            continue
        }

        $installed = $null
        try { $installed = [version]$entry.DisplayVersion } catch { }

        if (-not $installed) {
            Write-Warn "$($app.Name): installed but version '$($entry.DisplayVersion)' could not be parsed - will be upgraded."
            $app
        }
        elseif ($installed -lt $app.MinVersion) {
            Write-Info "  $($app.Name) ${installed}: below $(Format-VersionLine $app.MinVersion) - will be upgraded." -Key
            $app
        }
        else {
            Write-Info "  $($app.Name) ${installed}: already on $(Format-VersionLine $app.MinVersion) or later - skipped."
        }
    }
}

function Uninstall-InstalledEntry {
    # Silently uninstalls one Add/Remove Programs entry (an MSI product). Throws on failure.
    param([Parameter(Mandatory = $true)]$Entry)

    $productCode = Split-Path -Path $Entry.PSPath -Leaf
    if ($productCode -notmatch '^\{[0-9A-Fa-f\-]{36}\}$') {
        throw "'$($Entry.DisplayName)' is not an MSI product and cannot be uninstalled automatically."
    }

    $logFile = Join-Path $MsiLogFolder ("Uninstall_{0}.log" -f ($productCode -replace '[{}]', ''))
    $msiArgs = @('/x', "`"$productCode`"", '/qn', '/norestart', "/l*v `"$logFile`"")

    # 1605 = product not installed (stale entry) - treat as OK
    Invoke-MsiStep -StepName "Uninstall $($Entry.DisplayName)" -Arguments $msiArgs -ExtraOkCodes @(1605)
}

function Install-AppMsi {
    # Installs one app's MSI (from the installer or optional app package), silently, with a verbose log.
    param([Parameter(Mandatory = $true)]$App)

    $msi     = Get-AppMsiPath -App $App
    $logFile = Join-Path $MsiLogFolder "Install_$($App.Key).log"
    $msiArgs = @('/i', "`"$msi`"", '/quiet', '/norestart', 'ALLUSERS=1', "/l*v `"$logFile`"")

    $extra = @()
    if ($App.ExtraOkCodes) { $extra = @($App.ExtraOkCodes) }

    Write-Info "Installing $($App.Name)..." -Key
    Invoke-MsiStep -StepName $App.Name -Arguments $msiArgs -ExtraOkCodes $extra
}

function Install-ImageRightApps {
    # Installs (or upgrades) the given apps from their packages, then copies each installed app's config (if it has
    # one) from the config package (no backup, folders created as needed). An installed copy is uninstalled first.
    # With -SkipIfCurrent (option 2) an app that is already installed at or above the version being installed is
    # left alone. With -SnapshotFolder (an upgrade that is keeping the existing configs) the saved config files are
    # put back instead of being copied from the config package.
    # Throws on any failure.
    param(
        [Parameter(Mandatory = $true)][object[]]$Apps,
        [Parameter(Mandatory = $true)][string]$ConfigName,
        [switch]$SkipIfCurrent,
        [string]$SnapshotFolder
    )

    # Packages are normally ready already (fetched and verified earlier); this fetches them if they are not
    Initialize-AppPackages -Apps $Apps
    $configNames  = @($Apps | ForEach-Object { $_.ConfigNames })
    $configSource = $null
    if ((-not $SnapshotFolder) -and $configNames.Count -gt 0) {
        $configSource = Initialize-ConfigSource -ConfigName $ConfigName -ConfigNames $configNames
    }

    $installedApps = @(Get-InstalledApplication)
    $installedNow  = @()

    foreach ($app in $Apps) {
        # The MSI says what it installs: its product name finds an installed copy, its version is the target
        $info        = Get-MsiProductInfo -Path (Get-AppMsiPath -App $app)
        $displayName = if ($app.AppName) { $app.AppName } else { $info.ProductName }
        $entry       = $null
        if ($displayName) { $entry = Test-AppInstalled -DisplayName $displayName -InstalledApps $installedApps }

        if ($entry -and $SkipIfCurrent) {
            $version = $null
            try { $version = [version]$entry.DisplayVersion } catch { }
            # Current means on the app's version line (26.1.*) or later; the MSI's own version is only the fallback
            $target = $null
            if ($app.MinVersion) { $target = $app.MinVersion }
            else { try { $target = [version]$info.ProductVersion } catch { } }

            if ($version -and $target -and $version -ge $target) {
                Write-Ok "$($app.Name) $version is already installed (expected $(Format-VersionLine $target) or later). Nothing to do." -Key
                continue
            }
        }

        if ($entry) {
            Write-Info "Removing the existing $($app.Name) $($entry.DisplayVersion) first..."
            Uninstall-InstalledEntry -Entry $entry
        }

        Install-AppMsi -App $app
        $installedNow += $app
    }

    if ($installedNow.Count -eq 0) {
        Write-Info "No apps were installed, so no configuration was applied."
        return
    }

    $names = @($installedNow | ForEach-Object { $_.ConfigNames })
    if ($names.Count -eq 0) {
        Write-Info "No config file is defined for the installed app(s)."
        return
    }

    if ($SnapshotFolder) {
        Write-Info "Restoring the existing configs for: $(($installedNow | ForEach-Object { $_.Name }) -join ', ')" -Key
        $restoreErrors = Invoke-Muted { Restore-ConfigSnapshot -Folder $SnapshotFolder -OnlyNames $names }
        if ($restoreErrors -gt 0) {
            throw "Restoring the saved configs finished with $restoreErrors error(s). See the log: $LogPath"
        }
        Write-Ok "Existing configs restored." -Key
        return
    }

    Write-Info "Installing the $ConfigName configs for: $(($installedNow | ForEach-Object { $_.Name }) -join ', ')" -Key
    $errors = Invoke-Muted { Update-ImageRightConfigs -SourceFolder $configSource -Label $ConfigName -CreateMissingFolders -NoBackup -OnlyNames $names }
    Write-ConfigUpdateSummary -Label $ConfigName -Errors $errors
    if ($errors -gt 0) {
        throw "Installing the $ConfigName configs finished with $errors error(s). See the log: $LogPath"
    }
}

# ----------------------------------------------------------------------------
# ImageRight folder permissions check (option 7)
# Verifies BUILTIN\Users (S-1-5-32-545) has Full Control on the ImageRight folders and applies it, with the same
# logic as the install flow (Set-IRFolderPermissions), where it is missing.
# ----------------------------------------------------------------------------
function Test-UsersFullControl {
    # Does the Users SID have an Allow Full Control rule on this folder that applies to the folder, its
    # subfolders, and its files? Returns Exists / HasFullControl / Detail.
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        return [pscustomobject]@{ Exists = $false; HasFullControl = $false; Detail = 'folder does not exist' }
    }

    $acl   = Get-Acl -LiteralPath $Path
    $rules = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]) |
        Where-Object { $_.IdentityReference.Value -eq $IRPermissionSid })

    $full = [int][System.Security.AccessControl.FileSystemRights]::FullControl
    $good = @($rules | Where-Object {
        $_.AccessControlType -eq 'Allow' -and
        (([int]$_.FileSystemRights -band $full) -eq $full) -and
        (([int]$_.InheritanceFlags -band 3) -eq 3) -and       # ContainerInherit + ObjectInherit
        (([int]$_.PropagationFlags -band 2) -eq 0)            # not InheritOnly
    })

    if ($good.Count -gt 0) {
        return [pscustomobject]@{ Exists = $true; HasFullControl = $true; Detail = 'Full Control on this folder, subfolders and files' }
    }

    if ($rules.Count -eq 0) {
        $detail = 'BUILTIN\Users has no entry'
    }
    else {
        $detail = 'current: ' + (($rules | ForEach-Object { "$($_.AccessControlType) $($_.FileSystemRights) [$($_.InheritanceFlags)]" }) -join '; ')
    }
    [pscustomobject]@{ Exists = $true; HasFullControl = $false; Detail = $detail }
}

function Invoke-ImageRightPermissions {
    # Checks each folder in $IRPermissionFolders. Where Users already have Full Control there is nothing to do;
    # where they don't, applies it and re-checks. Sets $script:PermissionFailureCount (0 = pass).
    $script:PermissionFailureCount = 0

    Write-Host ""
    Write-Host "ImageRight permissions check on $env:COMPUTERNAME" -ForegroundColor Cyan
    Write-Host ("-" * 70)

    foreach ($folder in $IRPermissionFolders) {
        Write-Host ""
        Write-Host $folder

        $state = Test-UsersFullControl -Path $folder
        if (-not $state.Exists) {
            Write-Host "   Folder Present   : NO (nothing to apply - is ImageRight installed?)" -ForegroundColor Red
            $script:PermissionFailureCount++
            continue
        }
        Write-Host "   Folder Present   : YES" -ForegroundColor Green

        if ($state.HasFullControl) {
            Write-Host "   Full Control     : YES (BUILTIN\Users, $IRPermissionSid) - nothing to do" -ForegroundColor Green
            continue
        }

        Write-Host "   Full Control     : NO ($($state.Detail))" -ForegroundColor Yellow
        try {
            Set-IRFolderPermissions -Path $folder

            $after = Test-UsersFullControl -Path $folder
            if ($after.HasFullControl) {
                Write-Host "   Action           : APPLIED - BUILTIN\Users now has Full Control" -ForegroundColor Green
            }
            else {
                Write-Host "   Action           : FAILED - the permission is still not present after applying ($($after.Detail))" -ForegroundColor Red
                $script:PermissionFailureCount++
            }
        }
        catch {
            Write-Host "   Action           : FAILED - $($_.Exception.Message)" -ForegroundColor Red
            $script:PermissionFailureCount++
        }
    }

    Write-Host ""
    Write-Host ("-" * 70)
    if ($script:PermissionFailureCount -eq 0) {
        Write-Host "RESULT: PASS" -ForegroundColor Green
    }
    else {
        Write-Host "RESULT: FAIL ($($script:PermissionFailureCount) issue(s))" -ForegroundColor Red
    }
    Write-Host ""
}

# ----------------------------------------------------------------------------
# Destructive removal (option 8)
# Built from the Revo-style deep uninstaller in leftover-only mode: the applications' own uninstallers are
# NOT run. Scans by name, shows the findings, and permanently deletes the ones you select.
# ----------------------------------------------------------------------------
function Get-CleanName {
    param([string]$Text)
    if (-not $Text) { return $null }
    $t = $Text -replace '\s*\([^)]*\)', ''            # drop "(x64)", "(64-bit)", etc.
    $t = $t   -replace '\s+v?\d+\.\d+.*$', ''         # drop trailing version "23.01", "v2.4.1 ..."
    $t = $t   -replace '\s+(x64|x86|64-bit|32-bit)$', ''
    $t.Trim()
}

function Get-CleanPublisher {
    param([string]$Text)
    if (-not $Text) { return $null }
    ($Text -replace '[,\.]?\s*(Inc\.?|LLC|L\.L\.C\.|Ltd\.?|Limited|Corporation|Corp\.?|GmbH|Co\.?|S\.A\.?|AG)\s*$', '').Trim()
}

function Test-ProtectedPath {
    param([string]$Path)
    if (-not $Path) { return $true }
    $p = $Path.TrimEnd('\')
    if (-not $p) { return $true }
    if ($DeepProtectedPaths -contains $p) { return $true }
    if ($env:windir -and $p.StartsWith($env:windir, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    $false
}

function Test-NameMatch {
    param([string]$Name, [string[]]$Terms)
    if (-not $Name) { return $false }
    foreach ($t in $Terms) {
        if ($Name.StartsWith($t, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    $false
}

function ConvertFrom-Selection {
    param([string]$Text, [int]$Max)
    if (-not $Text) { return @() }
    if ($Text -match '^\s*all\s*$') { return 1..$Max }
    $out = @()
    foreach ($part in ($Text -split ',')) {
        $p = $part.Trim()
        if ($p -match '^(\d+)\s*-\s*(\d+)$') { $out += [int]$Matches[1]..[int]$Matches[2] }
        elseif ($p -match '^\d+$')         { $out += [int]$p }
    }
    $out | Where-Object { $_ -ge 1 -and $_ -le $Max } | Sort-Object -Unique
}

function Add-FindingIndex {
    param([object[]]$Items)
    $i = 0
    foreach ($x in $Items) {
        $i++
        $x | Add-Member -NotePropertyName Id -NotePropertyValue $i -Force -PassThru
    }
}

function Test-InsideWindowsDirectory {
    # $true if $Path is (or is inside) any folder in $DeepNeverDeleteRoots. Fails closed: a path that can't
    # be resolved is treated as protected.
    param([string]$Path)
    if (-not $Path) { return $true }

    try {
        # Strip \\?\ and \??\ prefixes, and turn \\localhost\C$\... admin-share paths into C:\...
        $full = $Path -replace '^\\\\\?\\', '' -replace '^\\\?\?\\', ''
        $uncAdmin = '^\\\\(?:localhost|127\.0\.0\.1|' + [regex]::Escape($env:COMPUTERNAME) + ')\\([A-Za-z])\$(?=\\|$)'
        $full = $full -replace $uncAdmin, '$1:'
        $full = [IO.Path]::GetFullPath($full).TrimEnd('\')
    }
    catch { return $true }

    foreach ($root in $DeepNeverDeleteRoots) {
        if ($full.Equals($root, [StringComparison]::OrdinalIgnoreCase) -or
            $full.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    $false
}

function Test-IsLink {
    # $true for a junction or symbolic link (not for other reparse points such as cloud placeholders).
    param($Item)
    if (-not $Item) { return $false }
    [bool](($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and ("$($Item.LinkType)" -in 'Junction', 'SymbolicLink'))
}

function Get-LinkTargetPaths {
    # Full path(s) a junction/symlink points to ($null-free; empty if the target can't be read).
    param($Link)

    $paths = @()
    $raw   = @()
    try { $raw = @($Link.Target) } catch { }

    foreach ($t in $raw) {
        if (-not $t) { continue }
        $t = ("$t") -replace '^\\\\\?\\', '' -replace '^\\\?\?\\', ''
        try {
            if (-not [IO.Path]::IsPathRooted($t)) {
                $t = Join-Path (Split-Path -Path $Link.FullName -Parent) $t
            }
            $paths += [IO.Path]::GetFullPath($t)
        }
        catch { $paths += $t }
    }
    $paths
}

function Test-LinkPointsIntoWindows {
    # $true if a link targets the Windows directory, or if its target can't be determined (fail closed).
    param($Link)

    $targets = @(Get-LinkTargetPaths $Link)
    if ($targets.Count -eq 0) { return $true }
    foreach ($t in $targets) {
        if (Test-InsideWindowsDirectory $t) { return $true }
    }
    $false
}

function Get-InnerLinks {
    # Every junction/symbolic link inside $Path (or $Path itself if it is one). Walks the tree by hand and
    # never follows a link, so it can't be led into another folder.
    param([string]$Path)

    $root = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $root) { return }
    if (Test-IsLink $root) { $root; return }
    if (-not $root.PSIsContainer) { return }

    $stack = New-Object System.Collections.Generic.Stack[string]
    $stack.Push($root.FullName)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        foreach ($child in (Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) {
            if (Test-IsLink $child)        { $child }
            elseif ($child.PSIsContainer)  { $stack.Push($child.FullName) }
        }
    }
}

function Get-WindowsDirectoryRisk {
    # Returns a reason (string) if deleting $Path could touch anything inside the Windows directory,
    # otherwise $null.
    param([string]$Path)

    if (Test-InsideWindowsDirectory $Path) { return 'it is inside the Windows directory' }

    # The path itself, or any parent folder, being a link into Windows
    $p = $Path
    while ($p) {
        $item = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
        if ($item -and (Test-IsLink $item) -and (Test-LinkPointsIntoWindows $item)) {
            return "'$p' is a link that points into (or can't be shown to stay out of) the Windows directory"
        }
        $parent = Split-Path -Path $p -Parent
        if (-not $parent -or $parent -eq $p) { break }
        $p = $parent
    }

    # Any link inside the folder that reaches into Windows
    foreach ($link in @(Get-InnerLinks -Path $Path)) {
        if (Test-LinkPointsIntoWindows $link) {
            return "it contains a link ('$($link.FullName)') that points into (or can't be shown to stay out of) the Windows directory"
        }
    }

    $null
}

function Remove-PathSafely {
    # Deletes a file or folder tree without ever following a junction or symbolic link: links inside the
    # tree are removed first (the link only, never its target), then the rest is deleted.
    param([Parameter(Mandatory = $true)][string]$Path)

    foreach ($link in @(Get-InnerLinks -Path $Path)) {
        if ($link.PSIsContainer) { [System.IO.Directory]::Delete($link.FullName) }
        else                     { [System.IO.File]::Delete($link.FullName) }
    }

    if (Test-Path -LiteralPath $Path) {
        Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
    }
}

function Test-ExcludedFinding {
    # $true if a finding is one of the always-excluded items in $DeepExcludeNames: a service with that name,
    # or any file/folder/registry/task path that has that name as one of its segments.
    param($Item)

    foreach ($name in $DeepExcludeNames) {
        if ($Item.Type -eq 'Service' -and $Item.Path -ieq $name) { return $true }
        if ($Item.Path) {
            foreach ($segment in ($Item.Path -split '\\')) {
                if ($segment -ieq $name) { return $true }
            }
        }
    }
    $false
}

function Stop-ImageRightForRemoval {
    # Stops anything that could hold files open: ImageRight/Sagitta processes and the installer service.
    $procs = Get-Process -Name 'ImageRight*', 'Sagitta*' -ErrorAction SilentlyContinue
    if ($procs) {
        Write-Info "Stopping processes: $((($procs | Select-Object -ExpandProperty Name -Unique) -join ', '))"
        $procs | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
    }

    $svc = Get-Service -Name $IRServiceName -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Stopped') {
        Write-Info "Stopping service '$IRServiceName'..."
        Stop-Service -Name $IRServiceName -Force -ErrorAction SilentlyContinue
    }
}

function Get-IRRemovalEntries {
    # Every Add/Remove Programs entry for ImageRight or the Sagitta Launcher. No filtering on uninstall
    # strings or system-component flags, because broken entries are exactly what this option is for.
    Get-ItemProperty -Path $UninstallRegistryPaths -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -and ($_.DisplayName -like '*ImageRight*' -or $_.DisplayName -like $SagittaDisplayNamePattern) } |
        Select-Object DisplayName, DisplayVersion, Publisher, InstallLocation,
            @{ n = 'KeyName';     e = { $_.PSChildName } },
            @{ n = 'RegistryKey'; e = { $_.PSPath -replace '^Microsoft\.PowerShell\.Core\\Registry::', '' } }
}

function Get-RemovalSearchTerms {
    # The fixed terms plus names / install-folder names taken from the Add/Remove Programs entries.
    param([object[]]$Entries)

    $terms = @($DeepRemoveTerms)
    foreach ($e in $Entries) {
        $terms += Get-CleanName $e.DisplayName
        if ($e.KeyName -and $e.KeyName -notmatch '^\{?[0-9A-Fa-f\-]{36}\}?') {
            $terms += Get-CleanName ($e.KeyName -replace '_is1$', '')
        }
        if ($e.InstallLocation) {
            $loc = $e.InstallLocation.Trim('"').TrimEnd('\')
            if ($loc -and -not (Test-ProtectedPath $loc)) { $terms += Split-Path $loc -Leaf }
        }
    }
    $terms | Where-Object { $_ -and $_.Length -ge 3 -and $DeepGenericTerms -notcontains $_ } |
        Sort-Object -Unique
}

function Find-IRLeftovers {
    param([object[]]$Entries, [string[]]$Terms, [string[]]$Publishers)

    $findings = New-Object System.Collections.Generic.List[object]
    $add = {
        param($Type, $Path, $Reason, $TaskName, $TaskPath)
        $findings.Add([pscustomobject]@{
            Type = $Type; Path = $Path; Reason = $Reason; TaskName = $TaskName; TaskPath = $TaskPath
        })
    }

    $pubs = @($Publishers | Where-Object { $_ -and $_.Length -ge 3 -and ($DeepGenericTerms -notcontains $_) } | Sort-Object -Unique)

    # 1. Add/Remove Programs entries left behind
    foreach ($e in $Entries) {
        if ($e.RegistryKey -and (Test-Path -LiteralPath "Registry::$($e.RegistryKey)")) {
            & $add 'Registry' $e.RegistryKey 'Add/Remove Programs entry'
        }
    }

    # 2. Install folders (from the entries, plus the known ImageRight folders)
    $locs = @()
    foreach ($e in $Entries) {
        if ($e.InstallLocation) {
            $l = $e.InstallLocation.Trim('"').TrimEnd('\')
            if ($l -and -not (Test-ProtectedPath $l)) { $locs += $l }
        }
    }
    foreach ($f in $ForceRemoveFolders) {
        if (-not (Test-ProtectedPath $f)) { $locs += $f }
    }
    $locs = @($locs | Sort-Object -Unique)
    foreach ($l in $locs) {
        if (Test-Path -LiteralPath $l) { & $add 'Folder' $l 'Install location / known ImageRight folder' }
    }

    # 3. Common file system locations (top level + one level under a publisher folder)
    $fsRoots = @(
        $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData,
        $env:APPDATA, $env:LOCALAPPDATA, "$env:LOCALAPPDATA\Programs",
        "$env:ProgramData\Microsoft\Windows\Start Menu\Programs",
        "$env:APPDATA\Microsoft\Windows\Start Menu\Programs",
        [Environment]::GetFolderPath('Desktop'), "$env:PUBLIC\Desktop"
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Sort-Object -Unique

    foreach ($root in $fsRoots) {
        foreach ($child in (Get-ChildItem -LiteralPath $root -Force -ErrorAction SilentlyContinue)) {
            $n    = if ($child.PSIsContainer) { $child.Name } else { $child.BaseName }
            $type = if ($child.PSIsContainer) { 'Folder' } else { 'File' }
            if (Test-NameMatch $n $Terms) {
                if (-not (Test-ProtectedPath $child.FullName)) { & $add $type $child.FullName "Name match in $root" }
            }
            elseif ($child.PSIsContainer -and ($pubs -contains $child.Name)) {
                foreach ($sub in (Get-ChildItem -LiteralPath $child.FullName -Force -ErrorAction SilentlyContinue)) {
                    $sn    = if ($sub.PSIsContainer) { $sub.Name } else { $sub.BaseName }
                    $stype = if ($sub.PSIsContainer) { 'Folder' } else { 'File' }
                    if (Test-NameMatch $sn $Terms) { & $add $stype $sub.FullName "Under publisher folder '$($child.Name)'" }
                }
            }
        }
    }

    # 4. Registry (direct children of SOFTWARE, plus Publisher\Product)
    $regRoots = 'HKEY_LOCAL_MACHINE\SOFTWARE', 'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node', 'HKEY_CURRENT_USER\Software'
    foreach ($r in $regRoots) {
        foreach ($key in (Get-ChildItem -LiteralPath "Registry::$r" -ErrorAction SilentlyContinue)) {
            if (Test-NameMatch $key.PSChildName $Terms) {
                & $add 'Registry' $key.Name "Key name match under $r"
            }
            elseif ($pubs -contains $key.PSChildName) {
                foreach ($sub in (Get-ChildItem -LiteralPath $key.PSPath -ErrorAction SilentlyContinue)) {
                    if (Test-NameMatch $sub.PSChildName $Terms) { & $add 'Registry' $sub.Name "Under publisher key '$($key.PSChildName)'" }
                }
            }
        }
    }

    # 5. Windows Installer product registrations. If these survive, a later reinstall can think the
    #    product is still installed (exit 1638 / maintenance mode) even though the files are gone.
    $installerProducts = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\Installer\Products'
    foreach ($key in (Get-ChildItem -LiteralPath $installerProducts -ErrorAction SilentlyContinue)) {
        $productName = (Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue).ProductName
        if (Test-NameMatch $productName $Terms) {
            $packed = $key.PSChildName
            & $add 'Registry' $key.Name "Windows Installer registration for '$productName'"
            foreach ($rel in @(
                "HKEY_LOCAL_MACHINE\SOFTWARE\Classes\Installer\Features\$packed",
                "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData\S-1-5-18\Products\$packed"
            )) {
                if (Test-Path -LiteralPath "Registry::$rel") { & $add 'Registry' $rel "Windows Installer data for '$productName'" }
            }
        }
    }

    # 6. Services
    foreach ($svc in (Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) {
        $hit = (Test-NameMatch $svc.Name $Terms) -or (Test-NameMatch $svc.DisplayName $Terms)
        if (-not $hit -and $svc.PathName) {
            foreach ($l in $locs) {
                if ($svc.PathName.IndexOf($l, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $hit = $true; break }
            }
        }
        if ($hit) { & $add 'Service' $svc.Name "Service '$($svc.DisplayName)' -> $($svc.PathName)" }
    }

    # 7. Scheduled tasks (skips Microsoft's own task folders)
    foreach ($task in (Get-ScheduledTask -ErrorAction SilentlyContinue)) {
        if ($task.TaskPath -like '\Microsoft\*') { continue }
        $hit = Test-NameMatch $task.TaskName $Terms
        if (-not $hit) {
            foreach ($a in $task.Actions) {
                if (-not $a.Execute) { continue }
                foreach ($l in $locs) {
                    if ($a.Execute.IndexOf($l, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $hit = $true; break }
                }
            }
        }
        if ($hit) { & $add 'ScheduledTask' "$($task.TaskPath)$($task.TaskName)" 'Task name or action match' $task.TaskName $task.TaskPath }
    }

    # De-duplicate, and drop items already covered by a flagged parent folder/key
    $unique = @($findings | Group-Object { "$($_.Type)|$($_.Path)" } | ForEach-Object { $_.Group[0] })
    $result = foreach ($f in $unique) {
        $parent = $unique | Where-Object {
            ($_.Type -eq 'Folder' -or $_.Type -eq 'Registry') -and
            $f.Path.StartsWith($_.Path + '\', [StringComparison]::OrdinalIgnoreCase)
        }
        if (-not $parent) { $f }
    }
    @($result)
}

function Get-DeepRemovalFindings {
    # Stops the running apps, builds the search terms, scans, and returns the indexed findings
    # (nothing is returned when there are no findings).
    Write-Warn "This option does NOT run the applications' own uninstallers. Use it only when option 4 could not remove them."
    Write-Info "Safety: nothing inside C:\Windows (or reached through a link into it) is ever deleted." -Key
    Stop-ImageRightForRemoval

    $entries = @(Get-IRRemovalEntries)
    if ($entries.Count -gt 0) {
        Write-Info "Add/Remove Programs entries found ($($entries.Count)):"
        foreach ($e in $entries) { Write-Info "  $($e.DisplayName) $($e.DisplayVersion)" }
    }
    else {
        Write-Info "No ImageRight or Sagitta Launcher entries in Add/Remove Programs (scanning by name only)."
    }

    $terms      = @(Get-RemovalSearchTerms -Entries $entries)
    $publishers = @($entries | ForEach-Object { Get-CleanPublisher $_.Publisher } | Where-Object { $_ } | Sort-Object -Unique)
    Write-Info "Search terms: $($terms -join ' | ')$(if ($publishers) { '   Publisher: ' + ($publishers -join ', ') })"

    Write-Info "Scanning files, folders, registry, Windows Installer data, services, and scheduled tasks..." -Key
    $found = @(Find-IRLeftovers -Entries $entries -Terms $terms -Publishers $publishers)

    # Never list or offer the always-excluded items (see $DeepExcludeNames)
    foreach ($f in @($found | Where-Object { Test-ExcludedFinding $_ })) {
        Write-Verbose "Excluded (always): [$($f.Type)] $($f.Path)"
    }
    $found = @($found | Where-Object { -not (Test-ExcludedFinding $_) })

    # Scheduled tasks are stored as files under C:\Windows\System32\Tasks, which this option never
    # modifies, so matching tasks are only listed for manual removal.
    $taskFindings = @($found | Where-Object { $_.Type -eq 'ScheduledTask' })
    $found        = @($found | Where-Object { $_.Type -ne 'ScheduledTask' })
    if ($taskFindings.Count -gt 0) {
        Write-Warn "Scheduled task(s) matched but will NOT be removed (their definitions are stored inside C:\Windows, which this option never modifies):"
        foreach ($t in $taskFindings) { Write-Info "  $($t.Path)   [$($t.Reason)]" -Key }
        Write-Info "  To remove one yourself: Unregister-ScheduledTask -TaskName '<name>' -Confirm:`$false" -Key
    }

    # Never offer anything inside (or reaching into) the Windows directory
    $safe = @()
    foreach ($f in $found) {
        $risk = $null
        if ($f.Type -in 'Folder', 'File') { $risk = Get-WindowsDirectoryRisk -Path $f.Path }

        if ($risk) { Write-Warn "Excluded (protected): [$($f.Type)] $($f.Path) - $risk" }
        else       { $safe += $f }
    }
    $found = @($safe)

    if ($found.Count -eq 0) { return }

    Add-FindingIndex $found
}

function Select-LeftoverItems {
    # Console review: lists the findings (nothing is pre-selected) and returns the ones the user picks.
    param([object[]]$Items, [string]$Title)

    $Items = @($Items)
    Write-Host ""
    Write-Host $Title -ForegroundColor Cyan
    $Items | Select-Object Id, Type, Path, Reason | Format-Table -AutoSize -Wrap | Out-String -Width 220 | Write-Host

    $answer = Read-Host "Enter Ids to DELETE (e.g. 1,3,5-7), 'all', or blank for none"
    $ids = @(ConvertFrom-Selection $answer $Items.Count)
    $Items | Where-Object { $ids -contains $_.Id }
}

function Remove-LeftoverItems {
    # Permanently deletes the selected findings (no backup). Sets $script:DeepRemovedCount, DeepSkippedCount
    # and DeepFailedCount. Nothing inside the Windows directory is ever deleted: every folder/file is
    # re-checked right before it is touched, and items that fail the check are skipped.
    param([object[]]$Items)

    $script:DeepRemovedCount = 0
    $script:DeepSkippedCount = 0
    $script:DeepFailedCount  = 0

    # Services first (they can hold files open), then folders/files, then registry
    $order = @{ 'Service' = 1; 'Folder' = 2; 'File' = 3; 'Registry' = 4 }

    foreach ($item in @($Items | Sort-Object { $order[$_.Type] })) {
        try {
            $blocked = $null
            if ($item.Type -in 'Folder', 'File') { $blocked = Get-WindowsDirectoryRisk -Path $item.Path }

            if ($blocked) {
                Write-Warn "SKIPPED (protected): [$($item.Type)] $($item.Path) - $blocked"
                $script:DeepSkippedCount++
                continue
            }

            if (Test-ExcludedFinding $item) {
                Write-Warn "SKIPPED (always excluded): [$($item.Type)] $($item.Path)"
                $script:DeepSkippedCount++
                continue
            }

            $handled = $true
            switch ($item.Type) {
                { $_ -in 'Folder', 'File' } {
                    Write-Info "Deleting [$($item.Type)] $($item.Path)" -Key
                    for ($attempt = 1; $attempt -le $ForceRemoveRetries; $attempt++) {
                        try {
                            Remove-PathSafely -Path $item.Path
                            break
                        }
                        catch {
                            if ($attempt -ge $ForceRemoveRetries) { throw }
                            Write-Warn "In use (attempt $attempt of $ForceRemoveRetries): $($_.Exception.Message) Retrying in $ForceRemoveDelaySeconds seconds."
                            Start-Sleep -Seconds $ForceRemoveDelaySeconds
                        }
                    }
                }
                'Registry' {
                    Write-Info "Deleting [Registry] $($item.Path)" -Key
                    Remove-Item -LiteralPath "Registry::$($item.Path)" -Recurse -Force -ErrorAction Stop
                }
                'Service' {
                    Write-Info "Stopping and deleting [Service] $($item.Path)" -Key
                    Stop-Service -Name $item.Path -Force -ErrorAction SilentlyContinue
                    & sc.exe delete $item.Path | Out-Null
                    if ($LASTEXITCODE -ne 0) { throw "sc.exe delete failed (exit $LASTEXITCODE)" }
                }
                default {
                    # Anything else (including scheduled tasks) is never removed by this option
                    $handled = $false
                    Write-Warn "SKIPPED: this option does not remove items of type '$($item.Type)': $($item.Path)"
                    $script:DeepSkippedCount++
                }
            }

            if ($handled) { $script:DeepRemovedCount++ }
        }
        catch {
            Write-Warn "Failed: [$($item.Type)] $($item.Path) - $($_.Exception.Message)"
            $script:DeepFailedCount++
        }
    }
}

# ----------------------------------------------------------------------------
# Run-mode menu
# ----------------------------------------------------------------------------
function Test-InteractiveSession {
    # $true if someone can answer a prompt. False for SYSTEM / service / redirected-input sessions
    # (Intune, SCCM, most RMM shells), so the script never hangs waiting for a menu choice.
    if ($Host.Name -match 'ISE') { return $true }
    if (-not [Environment]::UserInteractive) { return $false }
    try {
        if ([Console]::IsInputRedirected) { return $false }
    }
    catch { }
    return $true
}

function Show-OptionalAppMenu {
    # Sub-menu of the single-app menu. Returns 'IRScanner' or 'IRAdminApps', or $null for Back.
    while ($true) {
        Write-Host ""
        Write-Host "  Install Optional Apps:"
        Write-Host "    1) ImageRight Scanner"
        Write-Host "    2) ImageRight Enterprise Management Console and Workflow Studio"
        Write-Host "    B) Back"
        Write-Host ""

        $choice = (Read-Host "Select an app").Trim()
        switch -Regex ($choice) {
            '^1$'    { return 'IRScanner' }
            '^2$'    { return 'IRAdminApps' }
            '^[Bb]$' { return $null }
            default  { Write-Warn "'$choice' is not a valid selection. Enter 1, 2, or B." }
        }
    }
}

function Show-AppMenu {
    # Menu for option 2 (Install Single ImageRight App). Lists the suite apps by name and returns the app to install
    # (the Key that -App takes), or $null for Back.
    while ($true) {
        Write-Host ""
        Write-Host "  Install a single ImageRight app:"
        for ($i = 0; $i -lt $BaseApps.Count; $i++) {
            Write-Host ("    {0}) {1}" -f ($i + 1), $BaseApps[$i].Name)
        }
        Write-Host "    0) Install Optional Apps"
        Write-Host "    B) Back"
        Write-Host ""

        $choice = (Read-Host "Select an app").Trim()
        if ($choice -match '^[1-9]$' -and [int]$choice -le $BaseApps.Count) {
            return $BaseApps[[int]$choice - 1].Key
        }
        elseif ($choice -match '^0$') {
            $optional = Show-OptionalAppMenu
            if ($optional) { return $optional }
        }
        elseif ($choice -match '^[Bb]$') {
            return $null
        }
        else {
            Write-Warn "'$choice' is not a valid selection. Enter 1-$($BaseApps.Count), 0, or B."
        }
    }
}

function Show-ConfigMenu {
    # Sub-menu for option 6. Returns '6.1' (THGx), '6.2' (RIV), or $null for Back.
    while ($true) {
        Write-Host ""
        Write-Host "  ImageRight Config Update - choose a configuration:"
        Write-Host "    1) THGx"
        Write-Host "    2) RIV"
        Write-Host "    B) Back"
        Write-Host ""

        $choice = (Read-Host "Select a configuration").Trim()
        switch -Regex ($choice) {
            '^(1|6\.1)$' { return '6.1' }
            '^(2|6\.2)$' { return '6.2' }
            '^[Bb]$'     { return $null }
            default      { Write-Warn "'$choice' is not a valid selection. Enter 1, 2, or B." }
        }
    }
}

function Show-ModeMenu {
    # Returns '1' to '5', '6.1' (config update THGx), '6.2' (config update RIV), '7', '8', or '0' (quit).
    while ($true) {
        Write-Host ""
        Write-Host "================================================================" -ForegroundColor Cyan
        Write-Host "|                     ImageRight Toolkit                       |" -ForegroundColor Cyan
        Write-Host "================================================================" -ForegroundColor Cyan
        Write-Host "  1) Install ImageRight Suite"
        Write-Host "  2) Install Single ImageRight App"
        Write-Host "  3) Install ImageRight Updates"
        Write-Host "  4) Uninstall ImageRight"
        Write-Host "  5) ImageRight Health Check"
        Write-Host "  6) ImageRight Config Update"
        Write-Host "  7) ImageRight Permissions Check"
        Write-Host "  8) Destructive ImageRight Removal"
        Write-Host "  Q) Quit"
        Write-Host ""

        $choice = (Read-Host "Select an option").Trim()
        switch -Regex ($choice) {
            '^[1-5]$' { return $choice }
            '^6$'     {
                $sub = Show-ConfigMenu
                if ($sub) { return $sub }
            }
            '^[78]$'  { return $choice }
            '^[Qq]$'  { return '0' }
            default   { Write-Warn "'$choice' is not a valid selection. Enter a number from 1 to 8, or Q." }
        }
    }
}

# ----------------------------------------------------------------------------
# Run one selected option (the interactive menu can run several in one session)
# ----------------------------------------------------------------------------
function Invoke-RunMode {
    # Runs one option ('1'-'8', '6.1', '6.2') start to finish and sets $script:RunExitCode. -AppChoice is the app for option 2.
    # The result is passed back through $script:RunExitCode (not the pipeline).
    param(
        [Parameter(Mandatory = $true)][string]$Selected,
        [string]$AppChoice
    )

    $script:RunExitCode = 1
    $script:RunCount++

    # Fresh state for every run, so one option never affects the next
    $script:RebootRequired        = $false
    $script:PatchFailureCount     = 0
    $script:UninstallFailureCount = 0
    $script:DeepRemovedCount      = 0
    $script:DeepSkippedCount      = 0
    $script:PermissionFailureCount = 0
    $script:DeepFailedCount       = 0
    $script:BitsDisabled          = $false
    $script:RunStamp              = Get-Date -Format 'yyyyMMdd_HHmmss'
    $script:TotalSteps            = 10
    $script:OptionalStep          = 8
    $script:PatchStep             = 9
    $script:CleanupStep           = 10
    $script:ConfigPackageReady    = $false
    $script:AdminPackageReady     = $false
    $script:InstallerPackageReady = $false
    $script:SuppressBitsProgress  = $false

    $RunMode       = 0
    $ConfigProfile = $null
    switch ($Selected) {
        '6.1'   { $RunMode = 6; $ConfigProfile = 'THGx' }
        '6.2'   { $RunMode = 6; $ConfigProfile = 'RIV' }
        default { $RunMode = [int]$Selected }
    }

    if (($RunMode -notin 1, 2) -and $SkipPatches) {
        Write-Host "-SkipPatches applies only to the install options 1 and 2." -ForegroundColor Red
        return
    }

    if (($RunMode -notin 1, 2) -and $riv) {
        Write-Host "-riv applies only to the install options 1 and 2. For the config update use option 6.2." -ForegroundColor Red
        return
    }

    # Options 1 and 2 start from THGx; the config set is then matched to the machine (or forced to RIV with -riv)
    # once the flow runs (see Resolve-ConfigProfile)
    if ($RunMode -in 1, 2) {
        $ConfigProfile = if ($riv) { 'RIV' } else { 'THGx' }
    }

    # Option 8 deletes things by name, so a person must review the findings first
    if ($RunMode -eq 8 -and -not (Test-InteractiveSession)) {
        Write-Host "Option 8 (destructive removal) needs an interactive session so the findings can be reviewed before anything is deleted. Nothing was changed." -ForegroundColor Red
        return
    }

    $UpdateOnly    = ($RunMode -eq 3)
    $AdHocInstall  = ($RunMode -eq 2)
    $UninstallOnly = ($RunMode -eq 4)
    $CheckOnly     = ($RunMode -eq 5)
    $ConfigUpdate  = ($RunMode -eq 6)
    $PermCheck     = ($RunMode -eq 7)
    $DeepRemove    = ($RunMode -eq 8)

    # The app(s) option 2 installs, and the patches that go with them
    $AdHocApps = @()
    if ($AdHocInstall) {
        if (-not $AppChoice) {
            Write-Host "Option 2 (Install Single ImageRight App) needs an app. Nothing was changed." -ForegroundColor Red
            return
        }
        $AdHocApps = @(Get-AppsForChoice -Choice $AppChoice)
    }
    $adHocPrefixes = @($AdHocApps | Where-Object { $_.PatchPrefix } | ForEach-Object { $_.PatchPrefix })

    $rivNote   = if ($riv) { ' (RIV configs)' } else { '' }
    $ModeLabel = switch ($RunMode) {
        1 { "Option 1 - Install ImageRight Suite$rivNote" }
        2 { "Option 2 - Install Single ImageRight App ($AppChoice)$rivNote" }
        3 { 'Option 3 - Install ImageRight Updates' }
        4 { 'Option 4 - Uninstall ImageRight' }
        5 { 'Option 5 - ImageRight Health Check' }
        6 { "Option $Selected - ImageRight Config Update ($ConfigProfile)" }
        7 { 'Option 7 - ImageRight Permissions Check' }
        8 { 'Option 8 - Destructive ImageRight Removal' }
    }
    if ($UpdateOnly) {
        $script:TotalSteps  = 2
        $script:PatchStep   = 2
        $script:CleanupStep = 2
    }
    elseif ($AdHocInstall) {
        $script:TotalSteps  = 5
        $script:PatchStep   = 4
        $script:CleanupStep = 5
    }
    elseif ($UninstallOnly) {
        $script:TotalSteps  = 4
        $script:CleanupStep = 4
    }
    elseif ($CheckOnly) {
        $script:TotalSteps  = 2
        $script:CleanupStep = 2
    }
    elseif ($ConfigUpdate) {
        $script:TotalSteps  = 4
        $script:CleanupStep = 4
    }
    elseif ($DeepRemove) {
        $script:TotalSteps  = 4
        $script:CleanupStep = 4
    }
    elseif ($PermCheck) {
        $script:TotalSteps  = 2
        $script:CleanupStep = 2
    }

    $ExitCode = 1

    try {
        Initialize-Environment
        Start-RunLog
        Write-Step 1 'Pre-checks'

        Write-Info "Script version $ScriptVersion. Mode: $ModeLabel" -Key
        if ($CheckOnly -or $ConfigUpdate -or $PermCheck) {
            Write-Info "Running ImageRight applications are left open in this mode."
        }
        else {
            Stop-RunningApps
        }
        Write-Ok "Pre-checks complete."

        if ($CheckOnly) {
            Write-Step 2 'Checking ImageRight products and configuration files'
            $configFailures = Invoke-ImageRightHealthCheck

            if ($configFailures -eq 0) {
                $ExitCode = 0
            }
            else {
                Write-Warn "The health check found $configFailures issue(s). Exit code 1."
                $ExitCode = 1
            }
        }
        elseif ($ConfigUpdate) {
            $runningIR = Get-Process -Name 'imageright*', 'IRInstallerService' -ErrorAction SilentlyContinue
            if ($runningIR) {
                Write-Warn "ImageRight processes are running ($((($runningIR | Select-Object -ExpandProperty ProcessName -Unique) -join ', '))). The apps pick up the new configs when they are restarted; running ImageRight services are restarted automatically after the files are replaced."
            }

            Write-Step 2 'Downloading and extracting the config package'
            Get-ConfigPackage

            # Locate the profile folder anywhere in the extracted package (handles a wrapping top-level folder)
            $packageFolderName = $ConfigPackageFolders[$ConfigProfile]
            $configSource = Get-ChildItem -LiteralPath $ConfigExtractPath -Directory -Recurse |
                Where-Object { $_.Name -eq $packageFolderName } |
                Select-Object -First 1
            if (-not $configSource) {
                throw "Folder '$packageFolderName' was not found in the config package."
            }

            Write-Step 3 "Replacing configuration files with $ConfigProfile versions"
            $updateErrors = Invoke-Muted { Update-ImageRightConfigs -SourceFolder $configSource.FullName -Label $ConfigProfile }
            Write-ConfigUpdateSummary -Label $ConfigProfile -Errors $updateErrors

            # The services read their configs at start, so restart the running ones once the files are replaced
            if (($script:CfgReplaced + $script:CfgCopied) -gt 0) {
                Restart-RunningImageRightServices
            }
            else {
                Write-Info "No config files were changed, so no services were restarted."
            }

            Write-Step 4 'Verifying configuration files'
            $configFailures = Invoke-Muted { Test-ImageRightConfigs }
            Write-ConfigCheckSummary -Issues $configFailures

            if ($updateErrors -gt 0 -or $configFailures -gt 0) {
                Write-Warn "Configuration update finished with $updateErrors update error(s) and $configFailures check issue(s). Exit code 1."
                $ExitCode = 1
            }
            else {
                Write-Ok "ImageRight configuration updated to $ConfigProfile." -Key
                $ExitCode = 0
            }
        }
        elseif ($PermCheck) {
            Write-Step 2 'Checking ImageRight folder permissions'
            Invoke-ImageRightPermissions

            if ($script:PermissionFailureCount -gt 0) {
                Write-Warn "The permissions check found $($script:PermissionFailureCount) problem(s). Exit code 1."
                $ExitCode = 1
            }
            else {
                $ExitCode = 0
            }
        }
        elseif ($DeepRemove) {
            Write-Step 2 'Scanning for ImageRight and Sagitta Launcher remnants'
            $deepFindings = @(Get-DeepRemovalFindings)

            if ($deepFindings.Count -eq 0) {
                Write-Ok "No ImageRight or Sagitta Launcher remnants were found." -Key
                $ExitCode = 0
            }
            else {
                Write-Step 3 'Reviewing findings'
                $deepSelected = @(Select-LeftoverItems -Items $deepFindings -Title "Remnants of ImageRight and the Sagitta Launcher - select ONLY items you're sure about")

                if ($deepSelected.Count -eq 0) {
                    Write-Info "Nothing selected. No changes made." -Key
                    $ExitCode = 0
                }
                else {
                    Write-Step 4 'Removing selected items'
                    Remove-LeftoverItems -Items $deepSelected

                    if ($script:DeepSkippedCount -gt 0) {
                        Write-Warn "$($script:DeepSkippedCount) selected item(s) were skipped because they are protected (inside the Windows directory or linked into it)."
                    }

                    if ($script:DeepFailedCount -gt 0) {
                        Write-Warn "Removed $($script:DeepRemovedCount) item(s); $($script:DeepFailedCount) failed. Locked items may need a reboot and a second run."
                        $ExitCode = 1
                    }
                    else {
                        Write-Ok "Removed $($script:DeepRemovedCount) item(s)." -Key
                        $ExitCode = 0
                    }
                }
            }
        }
        elseif ($UninstallOnly) {
            Write-Step 2 'Uninstalling ImageRight and the Sagitta Launcher'
            Invoke-ForceUninstall

            Write-Step 3 'Removing ImageRight folders'
            Remove-ImageRightFolders

            if ($script:UninstallFailureCount -gt 0) {
                throw "Force uninstall finished with $($script:UninstallFailureCount) problem(s). Review the output above and the logs in $MsiLogFolder."
            }

            if ($script:RebootRequired) {
                Write-Warn "ImageRight and the Sagitta Launcher were removed, but a reboot is required to finish (exit code 3010)."
                $ExitCode = 3010
            }
            else {
                Write-Ok "ImageRight and the Sagitta Launcher were removed." -Key
                $ExitCode = 0
            }
        }
        elseif ($AdHocInstall) {
            Write-Step 2 'Downloading and verifying packages'
            $adHocConfigNames = @($AdHocApps | ForEach-Object { $_.ConfigNames })
            if ($adHocConfigNames.Count -gt 0) {
                # Only an app with a config file needs a config set; match it to the machine (or RIV with -riv)
                $configChoice  = Resolve-ConfigProfile -Riv:$riv
                $ConfigProfile = $configChoice.Profile
            }
            Initialize-AppPackages -Apps $AdHocApps
            if ($adHocConfigNames.Count -gt 0) {
                $null = Initialize-ConfigSource -ConfigName $ConfigProfile -ConfigNames $adHocConfigNames
            }

            Write-Step 3 'Installing the app and applying its configuration'
            Install-ImageRightApps -Apps $AdHocApps -ConfigName $ConfigProfile -SkipIfCurrent

            # Patch just the app(s) this option installs. Failures here are warnings only, as in option 1.
            Write-Step $script:PatchStep 'Applying latest patches for the installed app(s)'
            if ($SkipPatches) {
                Write-Info "Patching skipped (-SkipPatches)." -Key
            }
            elseif ($adHocPrefixes.Count -eq 0) {
                Write-Info "No patches are defined for this app, so there is nothing to patch." -Key
            }
            else {
                try {
                    Invoke-ImageRightPatching -Prefixes $adHocPrefixes
                }
                catch {
                    Write-Warn "Patching stopped unexpectedly: $($_.Exception.Message)"
                    if ($script:PatchFailureCount -lt 1) { $script:PatchFailureCount = 1 }
                }

                if ($script:PatchFailureCount -gt 0) {
                    Write-Warn "$($script:PatchFailureCount) patch item(s) failed or could not be applied. This does not affect the exit code. Review the output above and the logs in $MsiLogFolder."
                }
            }

            if ($script:RebootRequired) {
                Write-Warn "Install and patching complete. A reboot is required (exit code 3010)."
                $ExitCode = 3010
            }
            else {
                Write-Ok "Install and patching complete." -Key
                $ExitCode = 0
            }
        }
        else {
            $optionalPlan    = @()
            $optionalFailed  = $false
            $preserveConfigs = $false
            $configSnapshot  = $null
            $upgradeStatus   = @()
            $upgradeApps     = @()

            if ($UpdateOnly) {
                Write-Info "Applying updates only. The base install steps are skipped."

                $desktopApp = Get-ItemProperty -Path $UninstallRegistryPaths -ErrorAction SilentlyContinue |
                    Where-Object { $_.DisplayName -eq $AppDisplayName } |
                    Select-Object -First 1
                if (-not $desktopApp) {
                    Write-Warn "'$AppDisplayName' is not installed on this machine, so most patches will be skipped. Use option 1 to install it."
                }
                $skipBaseInstall = $true
            }
            else {
                Write-Step 2 'Checking the installed apps'
                $upgradeStatus   = @(Get-SuiteUpgradePlan)
                $upgradeApps     = @($upgradeStatus | ForEach-Object { $_.App })
                $skipBaseInstall = ($upgradeApps.Count -eq 0)

                Write-Info "Checking the optional apps (Scanner, Enterprise Management Console, Workflow Studio)..."
                $optionalPlan = @(Get-OptionalAppPlan)

                # If any configs will be installed, decide which set now, while the existing configs are still on disk
                $upgradeConfigNames = @($upgradeApps | ForEach-Object { $_.ConfigNames })
                if (($upgradeConfigNames.Count -gt 0) -or ($optionalPlan.Count -gt 0)) {
                    $configChoice    = Resolve-ConfigProfile -Riv:$riv -AllowPreserve
                    $ConfigProfile   = $configChoice.Profile
                    $preserveConfigs = $configChoice.Preserve
                    $configSnapshot  = $configChoice.Snapshot
                }
            }

            if (-not $skipBaseInstall) {
                $upgradeConfigNames = @($upgradeApps | ForEach-Object { $_.ConfigNames })
                $fetchConfigs       = (-not $preserveConfigs) -and ($upgradeConfigNames.Count -gt 0)

                Write-Step 3 'Downloading packages'
                Get-InstallerPackage
                if ($fetchConfigs) { Get-ConfigPackage }          # not needed when the existing configs are being kept
                if ($optionalPlan.Count -gt 0) { Get-AdminPackage }

                Write-Step 4 'Extracting and verifying packages'
                Expand-InstallerPackage
                $script:InstallerPackageReady = $true
                Initialize-AppPackages -Apps $upgradeApps
                if ($fetchConfigs) {
                    $configSource = Initialize-ConfigSource -ConfigName $ConfigProfile -ConfigNames $upgradeConfigNames
                }
                if ($optionalPlan.Count -gt 0) {
                    # Verified now, before anything is removed, so the optional apps can be upgraded afterward
                    Initialize-AdminPackage -Apps $optionalPlan
                    if (-not $preserveConfigs) {
                        $null = Initialize-ConfigSource -ConfigName $ConfigProfile -ConfigNames @($optionalPlan | ForEach-Object { $_.ConfigNames })
                    }
                }

                Write-Step 5 'Removing the apps being upgraded'
                $toRemove = @($upgradeStatus | Where-Object { $_.Entry })
                if ($toRemove.Count -eq 0) {
                    Write-Info "None of these apps is installed yet, so there is nothing to remove."
                }
                else {
                    Write-Info "Uninstalling $($toRemove.Count) app(s)..." -Key
                    for ($i = $toRemove.Count - 1; $i -ge 0; $i--) {          # reverse of the install order
                        Write-Info "Uninstalling $($toRemove[$i].App.Name) $($toRemove[$i].Entry.DisplayVersion) ($($toRemove.Count - $i) of $($toRemove.Count)) ..."
                        Uninstall-InstalledEntry -Entry $toRemove[$i].Entry
                    }
                }

                Write-Step 6 'Installing the apps'
                foreach ($app in $upgradeApps) {          # $CoreApps is in install order
                    Install-AppMsi -App $app
                }

                Write-Step 7 'Applying configuration, service restart, and permissions'
                if ($upgradeConfigNames.Count -gt 0) {
                    if ($preserveConfigs) {
                        Write-Info "Putting the existing configs back (saved before the upgrade)..." -Key
                        $installErrors = Invoke-Muted { Restore-ConfigSnapshot -Folder $configSnapshot -OnlyNames $upgradeConfigNames }
                        if ($installErrors -gt 0) { Write-Warn "Restoring the saved configs finished with $installErrors error(s). Details are in the log: $LogPath" }
                        else                      { Write-Ok "Existing configs restored." -Key }
                    }
                    else {
                        Write-Info "Installing the $ConfigProfile configs for the upgraded apps..." -Key
                        $installErrors = Invoke-Muted { Update-ImageRightConfigs -SourceFolder $configSource -Label $ConfigProfile -CreateMissingFolders -NoBackup -OnlyNames $upgradeConfigNames }
                        Write-ConfigUpdateSummary -Label $ConfigProfile -Errors $installErrors
                    }

                    # The full report goes to the log; pass or fail is decided by the configs of the apps just upgraded
                    $null          = Invoke-Muted { Test-ImageRightConfigs }
                    $installIssues = Get-ConfigIssueCount -Results @(Get-ConfigCheckResults | Where-Object { $_.Name -in $upgradeConfigNames })
                    Write-ConfigCheckSummary -Issues $installIssues
                    if ($installErrors -gt 0 -or $installIssues -gt 0) {
                        throw "Installing the $ConfigProfile configs finished with $installErrors error(s) and $installIssues check issue(s). See the log: $LogPath"
                    }
                }
                else {
                    Write-Info "None of the upgraded apps has a config file, so no configuration was applied."
                }

                if (@($upgradeApps | ForEach-Object { $_.Key }) -contains 'IRInstallerService') {
                    Restart-ImageRightService
                    Write-Ok "Installer service restarted." -Key
                }
                foreach ($permFolder in $IRPermissionFolders) {
                    if (Test-Path -LiteralPath $permFolder) { Set-IRFolderPermissions -Path $permFolder }
                }
                Write-Ok "Full Control granted to BUILTIN\Users on the ImageRight folders." -Key
                if ($InstallBrowserExtensions) {
                    Write-Info "Configuring browser extension policies..."
                    Install-BrowserExtensions
                }
            }
            elseif (-not $UpdateOnly) {
                Write-Info "Steps 3-7 (base install) skipped - every core app is already current." -Key
            }

            # Optional apps (Scanner, EMC, Workflow Studio): only ever upgraded when already installed
            if (-not $UpdateOnly) {
                Write-Step $script:OptionalStep 'Upgrading optional ImageRight apps'
                if ($optionalPlan.Count -eq 0) {
                    Write-Info "No optional apps need an upgrade." -Key
                }
                else {
                    try {
                        $optionalArgs = @{ Apps = $optionalPlan; ConfigName = $ConfigProfile }
                        if ($preserveConfigs) { $optionalArgs['SnapshotFolder'] = $configSnapshot }
                        Install-ImageRightApps @optionalArgs
                    }
                    catch {
                        Write-Warn "The optional app upgrade failed: $($_.Exception.Message)"
                        $optionalFailed = $true
                    }
                }
            }

            # Patching always runs, even when the base install is current. Failures here are warnings only.
            Write-Step $script:PatchStep 'Applying latest ImageRight patches'
            if ($SkipPatches) {
                Write-Info "Patching skipped (-SkipPatches)." -Key
            }
            else {
                try {
                    Invoke-ImageRightPatching
                }
                catch {
                    Write-Warn "Patching stopped unexpectedly: $($_.Exception.Message)"
                    if ($script:PatchFailureCount -lt 1) { $script:PatchFailureCount = 1 }
                }

                if ($script:PatchFailureCount -gt 0) {
                    Write-Warn "$($script:PatchFailureCount) patch item(s) failed or could not be applied. This does not affect the exit code. Review the output above and the logs in $MsiLogFolder."
                }

                # After every patch run, restart the print service (or start it if it isn't running)
                Update-PrintService
            }

            if ($optionalFailed) {
                Write-Warn "One or more optional apps could not be upgraded. Exit code 1."
                $ExitCode = 1
            }
            elseif ($script:RebootRequired) {
                Write-Warn "ImageRight install/patching complete. A reboot is required (exit code 3010)."
                $ExitCode = 3010
            }
            else {
                if ($UpdateOnly) { Write-Ok "ImageRight patching complete." -Key }
                else             { Write-Ok "ImageRight install/patching complete." -Key }
                $ExitCode = 0
            }
        }
    }
    catch {
        Write-Host ""
        Write-Host "Installer execution failed: $($_.Exception.Message)" -ForegroundColor Red
        $ExitCode = 1
    }
    finally {
        # Options 3, 5, 6, 7, and 8 print no cleanup or closing summary lines. Option 6 still removes its downloaded
        # package here, quietly (only a failure to remove it is reported).
        if ($ConfigUpdate) {
            Remove-ConfigPackage
        }

        if (-not ($UpdateOnly -or $CheckOnly -or $ConfigUpdate -or $DeepRemove -or $PermCheck)) {
            Write-Step $script:CleanupStep 'Cleaning up temporary files'
            if ($UninstallOnly) {
                Write-Info "No installer files were used in this mode."
            }
            elseif ($AdHocInstall) {
                Remove-InstallerFiles
                Remove-AdminPackage
                Remove-ConfigPackage
            }
            else {
                Remove-InstallerFiles
                Remove-ConfigPackage
                Remove-AdminPackage
            }
            Write-Info "MSI logs: $MsiLogFolder" -Key
            Write-Info "Log: $LogPath" -Key
            Write-Host ""
            Write-Host ("[{0}] Finished with exit code {1}." -f (Get-Date -Format 'HH:mm:ss'), $ExitCode) -ForegroundColor Cyan
        }

        Add-LogLine -Level 'INFO' -Message "Run finished with exit code $ExitCode."
        $script:LogReady = $false
    }


    $script:RunExitCode = $ExitCode
}

# ----------------------------------------------------------------------------
# Main
# ----------------------------------------------------------------------------
$script:RunCount    = 0
$script:RunExitCode = 0

# --- Explicit -Option (or -App, which means option 2): run that one option and exit with its exit code (automation) ---
# NOTE: $Option has a ValidateSet attribute that stays attached to the variable, so it is only read, never
# reassigned. The resolved choice lives in $selected.
$explicitOption = $Option
if ($App -and [string]::IsNullOrEmpty($explicitOption)) { $explicitOption = '2' }

if (-not [string]::IsNullOrEmpty($explicitOption)) {
    $selected  = $explicitOption
    $appChoice = $App

    if ($appChoice -and $selected -ne '2') {
        Write-Host "-App applies only to option 2 (Install Single ImageRight App)." -ForegroundColor Red
        exit 1
    }

    # A plain -Option 6 needs a configuration: ask interactively, otherwise require 6.1 or 6.2
    if ($selected -eq '6') {
        if (Test-InteractiveSession) {
            $selected = Show-ConfigMenu
            if (-not $selected) {
                Write-Host "No option selected. Exiting without making any changes."
                exit 0
            }
        }
        else {
            Write-Host "Option 6 (ImageRight Config Update) needs a configuration. Use -Option 6.1 (THGx) or -Option 6.2 (RIV)." -ForegroundColor Red
            exit 1
        }
    }

    # Option 2 needs to know which app: ask interactively, otherwise require -App
    if ($selected -eq '2' -and -not $appChoice) {
        if (Test-InteractiveSession) {
            $appChoice = Show-AppMenu
            if (-not $appChoice) {
                Write-Host "No option selected. Exiting without making any changes."
                exit 0
            }
        }
        else {
            Write-Host "Option 2 (Install Single ImageRight App) needs an app. Use -App with one of the names in the help." -ForegroundColor Red
            exit 1
        }
    }

    Invoke-RunMode -Selected $selected -AppChoice $appChoice
    exit $script:RunExitCode
}

# --- No -Option and nobody to answer a prompt: default to option 1, run once, and exit ---
if (-not (Test-InteractiveSession)) {
    Write-Info "Non-interactive session and no -Option supplied: defaulting to option 1 (Install ImageRight Suite)." -Key
    Invoke-RunMode -Selected '1'
    exit $script:RunExitCode
}

# --- Interactive: show the menu again after each option finishes, until Q is chosen ---
while ($true) {
    $selected  = Show-ModeMenu
    if ($selected -eq '0') { break }

    $appChoice = $null
    if ($selected -eq '2') {
        $appChoice = Show-AppMenu
        if (-not $appChoice) { continue }
    }

    Invoke-RunMode -Selected $selected -AppChoice $appChoice
}

if ($script:RunCount -eq 0) {
    Write-Host "No option selected. Exiting without making any changes."
    exit 0
}

Write-Host ""
Write-Host "Exiting."
exit $script:RunExitCode
