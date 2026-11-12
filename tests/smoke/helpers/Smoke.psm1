# Shared helpers for the smoke tests. They use the per-user test installers (no elevation needed):
#   dist/setup-user-hooks.exe       scripts/build.ps1 -InstallMode user -TestHooks
#   dist/setup-user-hooks-slow.exe  scripts/build.ps1 -InstallMode user -TestHooks -Slow
#   dist/setup-user-hooks-withhooks.exe  ... -TestHooks -Hooks installer/hooks/test-hooks.nsh (lifecycle hooks)
Set-StrictMode -Version Latest

$script:Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$script:UninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ABCD'

# ~/ABCD_INSTALLED_FLAG.txt (004 agreement skip): test builds put it in ABCD_FLAG_DIR instead of the home folder.
# Every process started by the tests inherits this session folder (silent installs / uninstalls); Start-Installer
# gives each UI launch a fresh folder, so a flag left by an earlier test never skips the agreement by accident.
function New-FlagDir { Join-Path ([IO.Path]::GetTempPath()) ('abcd-flag-' + [guid]::NewGuid().ToString('N').Substring(0, 8)) }
$env:ABCD_FLAG_DIR = New-FlagDir

function Get-TestInstaller {
    param([switch] $Slow, [switch] $Hooks)
    $name = if ($Hooks) { 'setup-user-hooks-withhooks.exe' } elseif ($Slow) { 'setup-user-hooks-slow.exe' } else { 'setup-user-hooks.exe' }
    $path = Join-Path $script:Root "dist\$name"
    if (-not (Test-Path $path)) {
        $flags = if ($Hooks) { '-TestHooks -Hooks installer/hooks/test-hooks.nsh' } elseif ($Slow) { '-TestHooks -Slow' } else { '-TestHooks' }
        throw "$name missing: run scripts/build.ps1 -InstallMode user $flags"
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
        Start-Process $un -ArgumentList '/S' -Wait
        # uninstall.exe continues as %TEMP%\...\Un.exe (which may run lifecycle hooks): wait for it.
        Start-Sleep -Milliseconds 800
        Get-Process Un -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $since } | ForEach-Object { $_.WaitForExit(120000) | Out-Null }
        Start-Sleep -Milliseconds 300
    }
    Get-Process abcd -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$Target*" } | Stop-Process -Force
    $base = Split-Path $Target -Parent
    if ($base -like '*abcd-*' -and [IO.Directory]::Exists($base)) { [IO.Directory]::Delete($base, $true) }
}

function Start-Installer {
    param([Parameter(Mandatory)] [string] $Path, [string[]] $Arguments = @(), [hashtable] $Environment = @{ DUI_AUTOMATION = '1' })
    $Environment = $Environment.Clone()
    if (-not $Environment.ContainsKey('ABCD_FLAG_DIR')) { $Environment.ABCD_FLAG_DIR = New-FlagDir }
    $saved = @{}
    foreach ($k in $Environment.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $Environment[$k]) }
    try {
        $psi = @{ FilePath = $Path; PassThru = $true }
        if ($Arguments.Count) { $psi.ArgumentList = $Arguments }
        Start-Process @psi
    } finally {
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
    }
}

Export-ModuleMember -Function Get-TestInstaller, New-TestTarget, Get-StartMenuShortcut, Get-DesktopShortcut,
    Test-UninstallKey, Get-UninstallKeyPath, Remove-TestInstall, Start-Installer, New-FlagDir, Clear-HookRecord, Read-HookRecord,
    Get-HookLogPath
