<#
.SYNOPSIS
  Constitution principle III: builds the classic MUI2 baseline installer with the same payload and reports
  the UI size overhead. Fails (exit 1) when the overhead exceeds the 3 MB budget.
#>
param(
    [Parameter(Mandatory)] [string] $Installer,
    [Parameter(Mandatory)] [string[]] $Defines,
    [double] $BudgetMB = 3.0
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Toolchain.psm1') -Force
$root = Get-RepoRoot
$installerPath = (Resolve-Path $Installer).Path
$baseline = Join-Path (Split-Path $installerPath -Parent) ('baseline-' + (Split-Path $installerPath -Leaf))

$baseDefines = @($Defines | Where-Object { $_ -notmatch '^/DOUTFILE=' -and $_ -notmatch '^/DPLUGIN_DIR=' }) +
               @("/DOUTFILE=$baseline", '/DBASELINE')
& (Get-MakeNsisExe) /V1 /INPUTCHARSET UTF8 @baseDefines (Join-Path $root 'installer\installer.nsi')
if ($LASTEXITCODE) { throw 'Baseline makensis failed' }

$ui = (Get-Item $installerPath).Length
$base = (Get-Item $baseline).Length
$overhead = $ui - $base
$report = @(
    "Installer         : $(Split-Path $installerPath -Leaf)  $([math]::Round($ui / 1MB, 3)) MB ($ui bytes)",
    "MUI2 baseline     : $(Split-Path $baseline -Leaf)  $([math]::Round($base / 1MB, 3)) MB ($base bytes)",
    "UI overhead       : $([math]::Round($overhead / 1MB, 3)) MB (budget $BudgetMB MB)",
    "Result            : $(if ($overhead -le $BudgetMB * 1MB) { 'PASS' } else { 'FAIL' })"
)
$reportFile = Join-Path (Split-Path $installerPath -Parent) ([IO.Path]::GetFileNameWithoutExtension($installerPath) + '-size-report.txt')
$report | Set-Content -Path $reportFile -Encoding utf8
$report | ForEach-Object { Write-Host $_ }
if ($overhead -gt $BudgetMB * 1MB) { exit 1 }
exit 0
