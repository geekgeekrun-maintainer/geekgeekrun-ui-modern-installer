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
Import-Module (Join-Path $PSScriptRoot '..\..\..\scripts\Signing.psm1') -Force

# These are launched by the installer under test, and by Windows' own rules an unsigned one can be
# stopped by a prompt that no automated run can answer. Sign them with the dev certificate when there
# is one; a machine without it still builds, it just does not sign.
$cert = $null
$signTool = $null
try {
    $cert = Get-DevSigningCert
    $signTool = Get-SignToolExe
} catch {
    Write-Warning "No code-signing certificate: the fixtures stay unsigned ($($_.Exception.Message))"
}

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
    # These are launched by the installer under test; keep Windows from prompting on them. The
    # unblock happens after signing on purpose: the installer copies the file to %TEMP% before
    # running it, and the copy carries the zone marker with it, so a marked source still prompts.
    if ($cert) { Invoke-SignFile -Path $out -Thumbprint $cert.Thumbprint -SignTool $signTool }
    try { Unblock-File -LiteralPath $out -ErrorAction Stop } catch { }
}

Write-Host "Fixtures in $outDir" -ForegroundColor Green
