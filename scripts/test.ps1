<#
.SYNOPSIS
  Runs every automated check: doctest unit tests, NSIS plug-in contract tests, smoke tests.
  Smoke tests use per-user test installers (no elevation); they are built when missing.
.EXAMPLE
  ./scripts/test.ps1                 # everything
  ./scripts/test.ps1 -Skip smoke     # unit + contract only
  ./scripts/test.ps1 -Sign           # sign the test installers (self-signed, see scripts/Signing.psm1)
#>
[CmdletBinding()]
param(
    [ValidateSet('unit', 'contract', 'smoke')] [string[]] $Skip = @(),
    [ValidateSet('Release', 'Debug')] [string] $Config = 'Release',
    [switch] $Rebuild,
    # Signing keeps Windows from putting a modal "unknown publisher" prompt in front of every run,
    # which would otherwise stall any test that waits on the installer.
    [switch] $Sign
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Toolchain.psm1') -Force
$root = Get-RepoRoot
$failed = 0

function Step($name) { Write-Host "==> $name" -ForegroundColor Cyan }

if ($Rebuild -or -not (Test-Path (Join-Path $root "build\win32-$($Config.ToLower())\ui\$Config\DuiInstaller.dll"))) {
    Step 'Building'
    & (Join-Path $PSScriptRoot 'build.ps1') -Config $Config -NoBaseline -Sign:$Sign
    if ($LASTEXITCODE) { throw 'build failed' }
}

if ('unit' -notin $Skip) {
    Step 'Unit tests (doctest)'
    $ctest = Join-Path (Split-Path (Get-CMakeExe) -Parent) 'ctest.exe'
    & $ctest --preset "win32-$($Config.ToLower())" --test-dir (Join-Path $root "build\win32-$($Config.ToLower())")
    if ($LASTEXITCODE) { $failed++ }
}

$pesterPaths = @()
if ('contract' -notin $Skip) { $pesterPaths += Join-Path $root 'tests\contract' }
if ('smoke' -notin $Skip) {
    $hooksCfg = Join-Path $root 'installer\hooks\test-hooks.nsh'
    # Hashtables, not string arrays: array splatting passes '-TestHooks' as a positional value (the payload path).
    foreach ($flags in @(@{ TestHooks = $true }, @{ TestHooks = $true; Slow = $true }, @{ TestHooks = $true; Hooks = $hooksCfg })) {
        $name = if ($flags.Slow) { 'setup-hooks-slow.exe' } elseif ($flags.Hooks) { 'setup-hooks-withhooks.exe' } else { 'setup-hooks.exe' }
        if ($Rebuild -or -not (Test-Path (Join-Path $root "dist\$name"))) {
            Step "Building $name"
            & (Join-Path $PSScriptRoot 'build.ps1') -Config $Config -InstallerOnly -NoBaseline -SkipTests -Sign:$Sign @flags
            if ($LASTEXITCODE) { throw "build of $name failed" }
        }
    }
    $pesterPaths += Join-Path $root 'tests\smoke'
}

if ($pesterPaths.Count) {
    Step 'Pester (contract / smoke)'
    Import-Module Pester -MinimumVersion 5.5.0 -Force
    $cfg = New-PesterConfiguration
    $cfg.Run.Path = $pesterPaths
    $cfg.Run.PassThru = $true
    $cfg.Output.Verbosity = 'Detailed'
    $cfg.TestResult.Enabled = $true
    $cfg.TestResult.OutputPath = Join-Path $root 'dist\test-results.xml'
    $result = Invoke-Pester -Configuration $cfg
    if ($result.FailedCount -gt 0) { $failed++ }
}

if ($failed) { Write-Host "FAILED ($failed suite(s))" -ForegroundColor Red; exit 1 }
Write-Host 'All tests passed' -ForegroundColor Green
exit 0
