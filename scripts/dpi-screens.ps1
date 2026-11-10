<#
.SYNOPSIS
  DPI screenshot matrix (Constitution VI merge gate, T071): renders the welcome / progress / finish pages
  at 100/125/150/175/200/250 % (DUI_FORCE_SCALE) and writes dist/screens/<scale>/<page>.png plus
  dist/screens/index.html next to the design references for side-by-side review.
  Moving the window between real monitors with different scaling stays a manual check (quickstart §5).
#>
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
        Set-UiaValue (Find-UiaElement $w '安装路径') $target
        Set-UiaToggle (Find-UiaElement $w '我已阅读并接受用户协议') $true
        Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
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

# Review page: every scale next to the design references.
$designs = Join-Path $root 'specs\001-modern-installer-ui\assets'
Copy-Item (Join-Path $designs '*') -Destination (New-Item -ItemType Directory -Force (Join-Path $OutDir 'design')).FullName -Force
$rows = foreach ($page in 'welcome', 'progress', 'finish') {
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
Write-Host "Wrote $OutDir\index.html"
