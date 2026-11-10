<#
.SYNOPSIS
  SC-004 acceptance (T087): at 250 % with full motion, the progress page (carousel + shimmer) must keep
  p95 frame interval <= 20 ms and use <= 15 % of the machine's CPU (research R5).
#>
param([int] $Scale = 250, [double] $MaxP95Ms = 20, [double] $MaxCpuPercent = 15)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Import-Module (Join-Path $root 'tests\smoke\helpers\Smoke.psm1') -Force
Import-Module (Join-Path $root 'tests\smoke\helpers\Uia.psm1') -Force

$log = Join-Path ([IO.Path]::GetTempPath()) 'dui-perf.log'
if (Test-Path $log) { Remove-Item -LiteralPath $log -Force }
$target = New-TestTarget 'perf'
$p = Start-Installer (Get-TestInstaller -Slow) -Environment @{ DUI_AUTOMATION = '1'; DUI_FORCE_SCALE = "$Scale"; DUI_MOTION = 'on'; DUI_LOG = $log }
try {
    $w = Get-InstallerWindowElement -Process $p
    Set-UiaValue (Find-UiaElement $w '安装路径') $target
    Set-UiaToggle (Find-UiaElement $w '我已阅读并接受用户协议') $true
    Invoke-UiaElement (Find-UiaElement $w '开始安装(I)')
    Find-UiaElement $w '产品介绍' -TimeoutSec 10 | Out-Null
    Start-Sleep -Seconds 1
    $p.Refresh(); $cpu0 = $p.TotalProcessorTime; $t0 = Get-Date
    Start-Sleep -Seconds 10
    $p.Refresh(); $cpu1 = $p.TotalProcessorTime; $t1 = Get-Date
    $cpuPercent = 100.0 * ($cpu1 - $cpu0).TotalMilliseconds / ($t1 - $t0).TotalMilliseconds / [Environment]::ProcessorCount
    $finish = Find-UiaElement $w '完成安装(F)' -TimeoutSec 90
    Set-UiaToggle (Find-UiaElement $w '创建桌面快捷方式(D)') $false
    Invoke-UiaElement $finish
    [void]$p.WaitForExit(10000)
} finally {
    if (-not $p.HasExited) { $p.Kill() }
    Remove-TestInstall $target
}

$frames = Select-String -Path $log -Pattern 'frames n=(\d+) p50=([\d.]+) p95=([\d.]+) p99=([\d.]+) max=([\d.]+)' | Select-Object -Last 1
if (-not $frames) { throw "no frame statistics in $log" }
$g = $frames.Matches[0].Groups
$p95 = [double]$g[3].Value
"scale            : $Scale %"
"frames           : $($g[1].Value)  p50 $($g[2].Value) ms  p95 $p95 ms  p99 $($g[4].Value) ms  max $($g[5].Value) ms"
"CPU (machine)    : {0:N2} % of {1} logical processors" -f $cpuPercent, [Environment]::ProcessorCount
$ok = $p95 -le $MaxP95Ms -and $cpuPercent -le $MaxCpuPercent
"Result           : $(if ($ok) { 'PASS' } else { 'FAIL' }) (p95 <= $MaxP95Ms ms, CPU <= $MaxCpuPercent %)"
if (-not $ok) { exit 1 }
exit 0
