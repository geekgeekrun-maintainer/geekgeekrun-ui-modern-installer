<#
.SYNOPSIS
  DPI screenshot matrix (Constitution VI merge gate): renders the welcome / progress / finish pages
  at 100/125/150/175/200/250 % (DUI_FORCE_SCALE) and writes dist/screens/<scale>/<page>.png plus
  dist/screens/index.html next to the design references for side-by-side review.

  Also captures the two states specs/006 added: welcome-locked.png (an old version is installed, so
  the path box is read-only and says why) and welcome-scope.png (the install-range selector, hidden
  unless it is asked for). Those two are the only pages this feature touched.

  Moving the window between real monitors with different scaling stays a manual check (quickstart §5).
#>
#Requires -Version 7.0   # Uia.psm1 is UTF-8 without BOM, which Windows PowerShell 5.1 misparses
param(
    [int[]] $Scales = @(100, 125, 150, 175, 200, 250),
    [string] $OutDir = (Join-Path $PSScriptRoot '..\dist\screens')
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Import-Module (Join-Path $root 'tests\smoke\helpers\Smoke.psm1') -Force
Import-Module (Join-Path $root 'tests\smoke\helpers\Uia.psm1') -Force
Import-Module (Join-Path $root 'tests\smoke\helpers\Win32.psm1') -Force
New-Item -ItemType Directory -Force $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path
$installer = Get-TestInstaller -Slow

# An agent session puts this repository under a file sandbox, and a process whose image lives inside
# it cannot write outside it - NSIS then fails to unpack its plug-ins into %TEMP% and the installer
# exits with code 2 before showing a window. Copying it out of the repository first removes the need
# to remember ABCD_INSTALLER_DIR.
if ($installer.StartsWith($root, 'OrdinalIgnoreCase')) {
    $staged = Join-Path ([IO.Path]::GetTempPath()) 'abcd-dpi-installer'
    New-Item -ItemType Directory -Force $staged | Out-Null
    $copy = Join-Path $staged (Split-Path $installer -Leaf)
    Copy-Item $installer $copy -Force
    try { Unblock-File -LiteralPath $copy -ErrorAction Stop } catch { }
    Write-Host "staged installer outside the repository: $copy"
    $installer = $copy
}

# The locked state only exists while an old version is recorded. The record is created for that one
# screenshot and removed again: left in place it would turn every other launch into an upgrade.
$legacyKey = 'HKCU:\Software\ABCDTest\Legacy\Uninstall'
$legacyDir = Join-Path ([IO.Path]::GetTempPath()) 'abcd-dpi-old'

function Add-LegacyRecord {
    try {
        New-Item -ItemType Directory -Force $legacyDir | Out-Null
        New-Item -Path $legacyKey -Force -ErrorAction Stop | Out-Null
        Set-ItemProperty $legacyKey DisplayName 'Old ABCD' -ErrorAction Stop
        Set-ItemProperty $legacyKey InstallLocation $legacyDir -ErrorAction Stop
        Set-ItemProperty $legacyKey UninstallString '"C:\Windows\System32\cmd.exe"' -ErrorAction Stop
        return $true
    } catch {
        # A sandboxed session may not be allowed to write this key; the locked-state screenshot is optional.
        Write-Warning "welcome-locked skipped: $_"
        return $false
    }
}
function Remove-LegacyRecord {
    Remove-Item 'HKCU:\Software\ABCDTest' -Recurse -Force -ErrorAction SilentlyContinue
}

function Save-WelcomeState {
    param([string] $Name, [int] $Scale, [hashtable] $Extra, [string] $Dir, [switch] $WithLegacy)
    if ($WithLegacy) { if (-not (Add-LegacyRecord)) { return } }
    $envs = @{ DUI_AUTOMATION = '1'; DUI_MOTION = 'on'; DUI_FORCE_SCALE = "$Scale" }
    foreach ($k in $Extra.Keys) { $envs[$k] = $Extra[$k] }
    try {
        $p = Start-Installer $installer -Environment $envs
        try {
            $h = Wait-InstallerWindow -Process $p
            Start-Sleep -Milliseconds 300
            Save-WindowShot -Hwnd $h -Path (Join-Path $Dir "$Name.png")
        } finally { if (-not $p.HasExited) { $p.Kill() } }
    } finally {
        if ($WithLegacy) { Remove-LegacyRecord }
    }
}

foreach ($s in $Scales) {
    Write-Host "== $s%"
    $dir = Join-Path $OutDir $s
    $target = New-TestTarget "dpi$s"
    $p = Start-Installer $installer -Environment @{ DUI_AUTOMATION = '1'; DUI_FORCE_SCALE = "$s"; DUI_MOTION = 'on' }
    try {
        $w = Get-InstallerWindowElement -Process $p
        $h = Wait-InstallerWindow -Process $p
        Start-Sleep -Milliseconds 300
        Save-WindowShot -Hwnd $h -Path (Join-Path $dir 'welcome.png')
        Save-WelcomeState 'welcome-locked' $s @{
            ABCD_LEGACY_UNINST_KEY = 'Software\ABCDTest\Legacy\Uninstall'
            ABCD_FIXTURE_KEY       = 'Software\ABCDTest\Legacy\Uninstall'
        } $dir -WithLegacy
        Save-WelcomeState 'welcome-scope' $s @{ ABCD_SHOW_INSTALL_SCOPE_UI = '1' } $dir
        Set-UiaValue (Find-UiaElement $w '安装路径') $target
        Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
        Complete-Agreement $w
        Find-UiaElement $w '产品介绍' -TimeoutSec 10 | Out-Null
        Start-Sleep -Milliseconds 6500   # second slide, shimmer running
        Save-WindowShot -Hwnd $h -Path (Join-Path $dir 'progress.png')
        $finish = Find-UiaElement $w '完成安装(F)' -TimeoutSec 90
        Start-Sleep -Milliseconds 300
        Save-WindowShot -Hwnd $h -Path (Join-Path $dir 'finish.png')
        $rect = Get-WindowPhysicalRect $h
        Write-Host ("   window {0}x{1} px" -f ($rect[2] - $rect[0]), ($rect[3] - $rect[1]))
        Set-UiaToggle (Find-UiaElement $w '创建桌面快捷方式(D)') $false
        Invoke-UiaElement $finish
        [void]$p.WaitForExit(10000)
    } finally {
        if (-not $p.HasExited) { $p.Kill() }
        Remove-TestInstall $target
    }
}

# Uninstall placeholder page (specs/008): install silently, start the uninstaller, click "开始卸载" and
# capture the "期待再见!" page while the slow payload is still deleting files.
foreach ($s in $Scales) {
    Write-Host "== $s% (uninstall placeholder)"
    $dir = Join-Path $OutDir $s
    $target = New-TestTarget "unshot$s"
    $since = Get-Date
    try {
        Start-ProcessDirect -FilePath $installer -Arguments @('/S', "/D=$target") -TimeoutMs 120000 | Out-Null
        $env:DUI_AUTOMATION = '1'; $env:DUI_FORCE_SCALE = "$s"; $env:DUI_MOTION = 'on'
        $since = Get-Date
        Start-ProcessDirect -FilePath (Join-Path $target 'uninstall.exe') | Out-Null
        $deadline = (Get-Date).AddSeconds(15)
        do {
            $un = Get-Process Un -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $since } | Select-Object -First 1
            Start-Sleep -Milliseconds 150
        } while (-not $un -and (Get-Date) -lt $deadline)
        if (-not $un) { throw 'uninstaller did not start' }
        $w = Get-InstallerWindowElement -Process $un
        Invoke-UiaElement (Find-UiaElement $w '开始卸载(U)')
        Find-UiaElement $w '期待再见!' -TimeoutSec 15 | Out-Null
        Start-Sleep -Milliseconds 700
        $h = Wait-InstallerWindow -Process $un
        Save-WindowShot -Hwnd $h -Path (Join-Path $dir 'uninstall-progress.png')
    } finally {
        Get-Process Un -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -ge $since } | Stop-Process -Force
        Remove-TestInstall $target
    }
}

# Review page: every scale next to the design references.
$designs = Join-Path $root 'specs\001-modern-installer-ui\assets'
Copy-Item (Join-Path $designs '*') -Destination (New-Item -ItemType Directory -Force (Join-Path $OutDir 'design')).FullName -Force
$pages = @('welcome', 'welcome-locked', 'welcome-scope', 'progress', 'finish', 'uninstall-progress') |
    Where-Object { Test-Path (Join-Path (Join-Path $OutDir $Scales[0]) "$_.png") }
$rows = foreach ($page in $pages) {
    $cells = ($Scales | ForEach-Object { "<td><div>$_%</div><a href='$_/$page.png'><img src='$_/$page.png'></a></td>" }) -join ''
    "<h2>$page</h2><table><tr>$cells</tr></table>"
}
@"
<!doctype html><meta charset="utf-8"><title>DPI matrix</title>
<style>body{font:14px 'Segoe UI',sans-serif;margin:16px}img{width:360px;border:1px solid #ccc}td{vertical-align:top;padding:4px}</style>
<h1>DPI screenshot matrix</h1>
<p>Design references: <a href="design/01-welcome.webp">welcome</a> · <a href="design/02-titlebar-hover.png">caption hover</a> ·
<a href="design/03-installing-carousel.png">installing</a> · <a href="design/04-progress-shimmer.png">shimmer</a> · <a href="design/05-finish.webp">finish</a></p>
$($rows -join "`n")
"@ | Set-Content -Path (Join-Path $OutDir 'index.html') -Encoding utf8
Remove-Item 'HKCU:\Software\ABCDTest' -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item $legacyDir -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "Wrote $OutDir\index.html"
