<#
.SYNOPSIS
  Asserts that an installer's embedded manifest declares PerMonitorV2 DPI awareness (research R2).
#>
param([Parameter(Mandatory)] [string] $Exe)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Toolchain.psm1') -Force
. (Join-Path $PSScriptRoot 'lib\BuildEnv.ps1')

$exePath = (Resolve-Path $Exe).Path
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("dui-verify-" + [guid]::NewGuid().ToString('N') + '.manifest')
& (Get-MtExe) -nologo "-inputresource:$exePath;#1" "-out:$tmp" | Out-Null
if ($LASTEXITCODE) { Write-Error "Could not extract manifest from $exePath"; exit 1 }
$xml = Read-Utf8Text -Path $tmp
Remove-Item -LiteralPath $tmp -Force

$awareness = [regex]::Match($xml, '<dpiAwareness[^>]*>([^<]+)</dpiAwareness>').Groups[1].Value
$aware = [regex]::Match($xml, '<dpiAware[^>]*>([^<]+)</dpiAware>').Groups[1].Value
if ($awareness -notmatch '^\s*PerMonitorV2\b') {
    Write-Error "$exePath : dpiAwareness is '$awareness', expected 'PerMonitorV2, PerMonitor'"
    exit 1
}
if ($aware -ne 'true/pm') {
    Write-Error "$exePath : dpiAware is '$aware', expected 'true/pm'"
    exit 1
}
Write-Host "OK  $([IO.Path]::GetFileName($exePath)): dpiAwareness='$awareness', dpiAware='$aware'"
exit 0
