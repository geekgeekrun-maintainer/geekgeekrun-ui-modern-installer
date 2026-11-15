# Shared helpers for the smoke tests. They use the test installers, which install per-user by default
# (no elevation needed since specs/006-legacy-upgrade-cleanup made one package serve both ranges):
#   dist/setup-hooks.exe            scripts/build.ps1 -TestHooks
#   dist/setup-hooks-slow.exe       scripts/build.ps1 -TestHooks -Slow
#   dist/setup-hooks-withhooks.exe  ... -TestHooks -Hooks installer/hooks/test-hooks.nsh (lifecycle hooks)
Set-StrictMode -Version Latest

$script:Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$script:UninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ABCD'

# A leftover install record turns the next install into an upgrade: the range and location are taken
# from the old version and the agreement is skipped (specs/006 FR-006 / FR-023). Every test file
# imports this module, so clearing it here gives each file a clean slate.
Remove-Item $script:UninstallKey -Recurse -Force -ErrorAction SilentlyContinue

# ~/ABCD_INSTALLED_FLAG.txt (004 agreement skip): test builds put it in ABCD_FLAG_DIR instead of the home folder.
# Every process started by the tests inherits this session folder (silent installs / uninstalls); Start-Installer
# gives each UI launch a fresh folder, so a flag left by an earlier test never skips the agreement by accident.
function New-FlagDir { Join-Path ([IO.Path]::GetTempPath()) ('abcd-flag-' + [guid]::NewGuid().ToString('N').Substring(0, 8)) }
$env:ABCD_FLAG_DIR = New-FlagDir
# ~/.geekgeekrun/storage/ui-first-launch-notice-flag (008): test builds take the ~ stand-in from
# GGR_FLAG_DIR, so agreeing in a smoke run never writes the real home folder.
$env:GGR_FLAG_DIR = New-FlagDir

function Get-TestInstaller {
    param([switch] $Slow, [switch] $Hooks)
    $name = if ($Hooks) { 'setup-hooks-withhooks.exe' } elseif ($Slow) { 'setup-hooks-slow.exe' } else { 'setup-hooks.exe' }
    # ABCD_INSTALLER_DIR runs the suites against a copy of dist\ somewhere outside this repository.
    # An agent session puts the repository under a file sandbox, and a process whose image lives
    # inside it cannot write outside it - NSIS then fails to unpack its plug-ins into %TEMP%.
    $dist = if ($env:ABCD_INSTALLER_DIR) { $env:ABCD_INSTALLER_DIR } else { Join-Path $script:Root 'dist' }
    $path = Join-Path $dist $name
    if (-not (Test-Path $path)) {
        $flags = if ($Hooks) { '-TestHooks -Hooks installer/hooks/test-hooks.nsh' } elseif ($Slow) { '-TestHooks -Slow' } else { '-TestHooks' }
        throw "$name missing: run scripts/build.ps1 $flags"
    }
    $path
}

# --- Lifecycle hooks (tests/hooks/record-hook.ps1 writes one JSON line per hook execution) ---------------
$script:HookRecord = Join-Path ([IO.Path]::GetTempPath()) 'abcd-hooks-record.txt'
function Clear-HookRecord {
    foreach ($f in @($script:HookRecord) + @(Get-ChildItem ([IO.Path]::GetTempPath()) -Filter 'abcd-hook-failed-once-*.txt' | ForEach-Object FullName)) {
        if ([IO.File]::Exists($f)) { [IO.File]::Delete($f) }
    }
}
function Read-HookRecord {
    if (-not (Test-Path $script:HookRecord)) { return @() }
    @(Get-Content -LiteralPath $script:HookRecord -Encoding utf8 | Where-Object { $_ } | ForEach-Object { $_ | ConvertFrom-Json })
}
function Get-HookLogPath([ValidateSet('setup', 'uninstall')] [string] $Flow) {
    Join-Path ([IO.Path]::GetTempPath()) "ABCD-$Flow-hooks.log"
}

function New-TestTarget {
    param([string] $Name = 'smoke')
    # Every scenario starts from "nothing installed": a leftover entry turns the install into an
    # upgrade, which takes its range and location from the old version and skips the agreement
    # (specs/006 FR-006 / FR-023).
    Remove-Item $script:UninstallKey -Recurse -Force -ErrorAction SilentlyContinue
    $base = Join-Path ([IO.Path]::GetTempPath()) ("abcd-$Name-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    [IO.Directory]::CreateDirectory($base) | Out-Null
    Join-Path $base 'abcd'
}

function Get-StartMenuShortcut { Join-Path ([Environment]::GetFolderPath('Programs')) 'ABCD.lnk' }
function Get-DesktopShortcut { Join-Path ([Environment]::GetFolderPath('Desktop')) 'ABCD.lnk' }
function Test-UninstallKey { Test-Path $script:UninstallKey }
function Get-UninstallKeyPath { $script:UninstallKey }

function Remove-TestInstall {
    <# Best-effort cleanup: silent uninstall if present, then remove the temp base folder. #>
    param([Parameter(Mandatory)] [string] $Target)
    $un = Join-Path $Target 'uninstall.exe'
    if (Test-Path $un) {
        $since = (Get-Date).AddSeconds(-1)
        Start-ProcessDirect -FilePath $un -Arguments @('/S') | Out-Null
        # uninstall.exe continues as %TEMP%\...\Un.exe (which may run lifecycle hooks): wait for it.
        Start-Sleep -Milliseconds 800
        Get-Process Un -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $since } | ForEach-Object { $_.WaitForExit(120000) | Out-Null }
        Start-Sleep -Milliseconds 300
    }
    Get-Process abcd -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$Target*" } | Stop-Process -Force
    # A per-machine install records itself in HKLM; leaving that behind makes the next install in this
    # process look like a machine-level upgrade, with the range and path taken from a folder that is
    # about to be deleted.
    Remove-Item 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ABCD' -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ABCD' -Recurse -Force -ErrorAction SilentlyContinue
    $base = Split-Path $Target -Parent
    if ($base -like '*abcd-*' -and [IO.Directory]::Exists($base)) { [IO.Directory]::Delete($base, $true) }
}

# --- Legacy upgrade fixtures (specs/006-legacy-upgrade-cleanup) ---------------------------------------
# A scratch uninstall key stands in for a real legacy install. TEST_HOOKS builds read
# ABCD_LEGACY_UNINST_KEY and never touch the real uninstall keys.
# Never put a deny ACE on a key under this root. A deny that covers ReadKey also hides the security
# descriptor, so the rule cannot be removed afterwards - not by PowerShell, not by reg.exe, not from
# an elevated session - and the key can no longer be deleted. Two earlier roots had to be abandoned
# that way. FR-013's unreadable-record case was dropped for this reason; see manual-walkthrough.md.
$script:LegacyKeyRoot = 'HKCU:\Software\ABCDTest3\Legacy'
$script:LegacyKeyRel = 'Software\ABCDTest3\Legacy\Uninstall'
$script:LegacyKeyRel2 = 'Software\ABCDTest3\Legacy2\Uninstall'

function Get-LegacyKeyPath { Join-Path $script:LegacyKeyRoot 'Uninstall' }
# The module-scoped path is not visible to tests, and "$script:LegacyKeyRel" there silently evaluates
# to an empty string - which turns Test-Path into a check on HKLM:\ itself.
function Get-MachineLegacyKeyPath { "HKLM:\$script:LegacyKeyRel" }
function Test-LegacyKey { Test-Path (Get-LegacyKeyPath) }

function Get-FixtureUninstaller {
    param([ValidateSet('ok', 'fail', 'hang')] [string] $Kind = 'ok')
    $path = Join-Path $script:Root "dist\fixtures\uninstall-$Kind.exe"
    if (-not (Test-Path $path)) { throw "dist\fixtures\uninstall-$Kind.exe missing: run tests/fixtures/legacy/build.ps1" }
    $path
}

function Remove-ScratchKey([string] $Path) {
    <#
      Removes a scratch registry tree. Remove-Item can fail on these with "Requested registry access
      is not allowed" even in an elevated session, and silently leaving one behind turns the next
      install into an upgrade - so reg.exe gets a second try.
    #>
    if (-not (Test-Path -LiteralPath $Path)) { return }
    Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $native = $Path -replace '^HKLM:', 'HKLM' -replace '^HKCU:', 'HKCU'
    & reg.exe delete $native /f 2>&1 | Out-Null
}

function New-LegacyFixture {
    <# Registers a fake legacy install and points the installer under test at it. #>
    param(
        [Parameter(Mandatory)] [string] $InstallDir,
        [string] $DisplayName = 'Old ABCD',
        # Defaults to a missing file, which exercises the dead-key branch.
        [string] $Uninstaller = '',
        # A machine-range record. Needs an elevated session; FR-007 is about a per-machine install
        # that also has to clear a leftover per-user copy.
        [switch] $Machine,
        # A second user-level record in its own key, which is what production sees when the early
        # package and this one were both installed.
        [switch] $Second
    )
    $rel = if ($Second) { $script:LegacyKeyRel2 } else { $script:LegacyKeyRel }
    $key = if ($Machine) { "HKLM:\$rel" } elseif ($Second) { "HKCU:\$rel" } else { Get-LegacyKeyPath }
    # The installer copies this file to %TEMP% and runs the copy. A zone marker travels with the copy,
    # and the resulting "do you want to run this file?" prompt has nobody to answer it - the run then
    # dies on a 120 s timeout. Clearing it here covers fixtures built before the build script did.
    if ($Uninstaller -and (Test-Path $Uninstaller)) {
        try { Unblock-File -LiteralPath $Uninstaller -ErrorAction Stop } catch { }
    }
    New-Item -Path $key -Force | Out-Null
    New-ItemProperty -Path $key -Name DisplayName -Value $DisplayName -PropertyType String -Force | Out-Null
    New-ItemProperty -Path $key -Name InstallLocation -Value $InstallDir -PropertyType String -Force | Out-Null
    New-ItemProperty -Path $key -Name UninstallString -Value ('"' + $Uninstaller + '"') -PropertyType String -Force | Out-Null
    if ($Machine) { $env:ABCD_LEGACY_UNINST_KEY_HKLM = $rel }
    elseif ($Second) { $env:ABCD_LEGACY_UNINST_KEY_2 = $rel }
    else { $env:ABCD_LEGACY_UNINST_KEY = $rel }
    # The fixture deletes what it is told to; a second record needs a second name.
    if ($env:ABCD_FIXTURE_KEY) { $env:ABCD_FIXTURE_KEY_2 = $rel } else { $env:ABCD_FIXTURE_KEY = $rel }
    $key
}

function Remove-LegacyFixture {
    # Removes both scratch subtrees (Legacy and Legacy2) in one go; neither is a real uninstall key.
    Remove-ScratchKey 'HKCU:\Software\ABCDTest3'
    # Fails silently without elevation, which is fine: a machine record only exists when one was created.
    # Removes the whole scratch root, not just the leaf - an empty leftover root is invisible in a diff
    # but still gets scanned by the next run's detection.
    Remove-ScratchKey 'HKLM:\Software\ABCDTest3'
    Remove-Item Env:\ABCD_LEGACY_UNINST_KEY -ErrorAction SilentlyContinue
    Remove-Item Env:\ABCD_LEGACY_UNINST_KEY_HKLM -ErrorAction SilentlyContinue
    Remove-Item Env:\ABCD_LEGACY_UNINST_KEY_2 -ErrorAction SilentlyContinue
    Remove-Item Env:\ABCD_FIXTURE_KEY -ErrorAction SilentlyContinue
    Remove-Item Env:\ABCD_FIXTURE_KEY_2 -ErrorAction SilentlyContinue
    Remove-Item Env:\ABCD_FIXTURE_MARKER -ErrorAction SilentlyContinue
}

function Stop-TestProcesses {
    <#
      Ends installers and products left behind by a UI case. A failed assertion can leave an
      installer window open; it then holds dist\setup*.exe and shows up in the next run, which is
      how three of them accumulated unnoticed.
    #>
    param([datetime] $Since = [datetime]::MinValue)

    foreach ($name in 'setup', 'setup-hooks', 'setup-hooks-slow', 'setup-hooks-withhooks', 'abcd', 'Un') {
        Get-Process $name -ErrorAction SilentlyContinue |
            Where-Object { $_.StartTime -ge $Since } |
            ForEach-Object {
                $path = ''
                try { $path = $_.Path } catch { }   # other-user / elevated processes have no Path
                $isOurs = ($path -like (Join-Path $script:Root 'dist\*')) -or
                          ($name -in 'Un', 'abcd' -and $path -like (Join-Path ([IO.Path]::GetTempPath()) 'abcd-*'))
                if ($path -eq '' -and $name -in 'Un', 'abcd') { $isOurs = $true }
                if ($isOurs) { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
            }
    }
    Start-Sleep -Milliseconds 300
}

function Start-ProcessDirect {
    <#
      Starts a program with CreateProcess instead of ShellExecute.

      Start-Process goes through ShellExecuteEx, and that path runs Windows' Attachment Manager: a
      file carrying a zone marker gets a modal "Do you want to run this file?" prompt. Nobody clicks
      it in an automated run, so the test waits forever. CreateProcess never asks.
    #>
    param(
        [Parameter(Mandatory)] [string] $FilePath,
        [string[]] $Arguments = @(),
        [hashtable] $Environment = @{},
        [string] $WorkingDirectory,
        [switch] $PassThru,
        [int] $TimeoutMs = 0
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    # CreateProcess from here on: with UseShellExecute still true, the EnvironmentVariables we set
    # below are ignored and the child only sees the parent's environment.
    $psi.UseShellExecute = $false
    $resolved = Resolve-Path -LiteralPath $FilePath -ErrorAction SilentlyContinue
    if (-not $resolved) { throw "Executable not found: $FilePath" }
    $psi.FileName = @($resolved)[0].Path
    if ($Arguments.Count) {
        # NSIS wants /D=<path> last and unquoted, even when the path contains spaces. Quoting it makes
        # the installer ignore it and fall back to the default location.
        $psi.Arguments = ($Arguments | ForEach-Object {
            if ($_ -match '\s' -and $_ -notmatch '^/D=') { '"' + $_ + '"' } else { $_ }
        }) -join ' '
    }
    if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }
    foreach ($k in $Environment.Keys) { $psi.EnvironmentVariables[$k] = $Environment[$k] }
    $psi.UseShellExecute = $false

    $p = [System.Diagnostics.Process]::Start($psi)
    if ($PassThru) { return $p }
    if ($TimeoutMs -gt 0) {
        if (-not $p.WaitForExit($TimeoutMs)) { $p.Kill(); throw "Timed out after ${TimeoutMs}ms: $FilePath" }
    } else {
        $p.WaitForExit()
    }
    return $p
}

function Start-Installer {
    param([Parameter(Mandatory)] [string] $Path, [string[]] $Arguments = @(), [hashtable] $Environment = @{ DUI_AUTOMATION = '1' })
    # Each UI scenario is a fresh install: with an entry left behind it becomes an upgrade, which
    # locks the path and skips the agreement (specs/006 FR-006 / FR-023).
    Remove-Item $script:UninstallKey -Recurse -Force -ErrorAction SilentlyContinue
    # Same for a legacy fixture left behind by an earlier case: it turns this run into an upgrade
    # against a directory that no longer exists, the path box turns read-only, and a UI test that
    # types into it hangs with the installer still on screen. A caller that wants a fixture says so
    # through these variables - set by New-LegacyFixture just before the call.
    if (-not ($env:ABCD_LEGACY_UNINST_KEY -or $env:ABCD_LEGACY_UNINST_KEY_HKLM -or $env:ABCD_LEGACY_UNINST_KEY_2)) {
        Remove-ScratchKey 'HKCU:\Software\ABCDTest3'
        Remove-ScratchKey 'HKLM:\Software\ABCDTest3'
    }
    $Environment = $Environment.Clone()
    if (-not $Environment.ContainsKey('ABCD_FLAG_DIR')) { $Environment.ABCD_FLAG_DIR = New-FlagDir }
    if (-not $Environment.ContainsKey('GGR_FLAG_DIR')) { $Environment.GGR_FLAG_DIR = New-FlagDir }
    Start-ProcessDirect -FilePath $Path -Arguments $Arguments -Environment $Environment -PassThru
}

Export-ModuleMember -Function Get-TestInstaller, New-TestTarget, Get-StartMenuShortcut, Get-DesktopShortcut,
    Test-UninstallKey, Get-UninstallKeyPath, Remove-TestInstall, Start-Installer, New-FlagDir, Clear-HookRecord, Read-HookRecord,
    Get-HookLogPath, Get-LegacyKeyPath, Get-MachineLegacyKeyPath, Remove-ScratchKey, Test-LegacyKey, Get-FixtureUninstaller,
    New-LegacyFixture, Remove-LegacyFixture,
    Start-ProcessDirect, Stop-TestProcesses
