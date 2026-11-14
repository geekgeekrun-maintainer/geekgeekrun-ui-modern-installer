<#
.SYNOPSIS
  Builds the stand-in legacy uninstallers used by tests/smoke/LegacyUpgrade.Tests.ps1.

.DESCRIPTION
  Each fixture is an ordinary silent installer; the installer under test only cares that the file
  exists, runs with /S and exits with a code. The fourth failure mode ("uninstaller missing") needs
  no fixture - the test points UninstallString at a path that does not exist.
#>
[CmdletBinding()]
param([switch] $Force)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\..\scripts\Toolchain.psm1') -Force

$outDir = Join-Path (Get-RepoRoot) 'dist\fixtures'
New-Item -ItemType Directory -Force $outDir | Out-Null
$makensis = Get-MakeNsisExe

foreach ($name in @('uninstall-ok', 'uninstall-fail', 'uninstall-hang')) {
    $script = Join-Path $PSScriptRoot "$name.nsi"
    $out = Join-Path $outDir "$name.exe"
    if (-not $Force -and (Test-Path $out) -and (Get-Item $out).LastWriteTime -gt (Get-Item $script).LastWriteTime) {
        Write-Host "$name.exe up to date"
        continue
    }
    Write-Host "makensis -> $name.exe"
    & $makensis /V2 /INPUTCHARSET UTF8 $script
    if ($LASTEXITCODE) { throw "makensis failed for $name.nsi" }
    # These are launched by the installer under test; keep Windows from prompting on them.
    try { Unblock-File -LiteralPath $out -ErrorAction Stop } catch { }
}

Write-Host "Fixtures in $outDir" -ForegroundColor Green
