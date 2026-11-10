# Shared helpers for the smoke tests. They use the per-user test installers (no elevation needed):
#   dist/setup-user-hooks.exe       scripts/build.ps1 -InstallMode user -TestHooks
#   dist/setup-user-hooks-slow.exe  scripts/build.ps1 -InstallMode user -TestHooks -Slow
Set-StrictMode -Version Latest

$script:Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$script:UninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\ABCD'

function Get-TestInstaller {
    param([switch] $Slow)
    $name = if ($Slow) { 'setup-user-hooks-slow.exe' } else { 'setup-user-hooks.exe' }
    $path = Join-Path $script:Root "dist\$name"
    if (-not (Test-Path $path)) {
        $flags = if ($Slow) { '-TestHooks -Slow' } else { '-TestHooks' }
        throw "$name missing: run scripts/build.ps1 -InstallMode user $flags"
    }
    $path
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
    if (Test-Path $un) { Start-Process $un -ArgumentList '/S' -Wait; Start-Sleep -Milliseconds 800 }
    Get-Process abcd -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$Target*" } | Stop-Process -Force
    $base = Split-Path $Target -Parent
    if ($base -like '*abcd-*' -and [IO.Directory]::Exists($base)) { [IO.Directory]::Delete($base, $true) }
}

function Start-Installer {
    param([Parameter(Mandatory)] [string] $Path, [string[]] $Arguments = @(), [hashtable] $Environment = @{ DUI_AUTOMATION = '1' })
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
    Test-UninstallKey, Get-UninstallKeyPath, Remove-TestInstall, Start-Installer
