<#
.SYNOPSIS
  Runs every automated check: doctest unit tests, NSIS plug-in contract tests, smoke tests.
  Smoke tests use per-user test installers (no elevation); they are built when missing or older than the
  plug-in / skin / payload they package.

.DESCRIPTION
  The suite is split by what the session's privileges allow, and the split is chosen automatically:

    common      untagged - passes either way, always runs
    Elevation   needs an administrator token (writes HKLM, installs per-machine)
    NonElevated fails in an elevated session (WebView2 falls back to IE there)

  Elevated session: common + Elevation.  Standard session: common + NonElevated.
  Results are written under dist/test-results/<mode>/, one file per run, so the two modes never
  overwrite each other.

.EXAMPLE
  ./scripts/test.ps1                 # everything this session can run
  ./scripts/test.ps1 -Skip smoke     # unit + contract only
  ./scripts/test.ps1 -Sign           # sign the test installers (self-signed, see scripts/Signing.psm1)
  ./scripts/test.ps1 -Explain        # print which group this session runs, then stop
#>
[CmdletBinding()]
param(
    [ValidateSet('unit', 'contract', 'smoke')] [string[]] $Skip = @(),
    [ValidateSet('Release', 'Debug')] [string] $Config = 'Release',
    [switch] $Rebuild,
    # Signing keeps Windows from putting a modal "unknown publisher" prompt in front of every run,
    # which would otherwise stall any test that waits on the installer.
    [switch] $Sign,
    [switch] $Explain
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Toolchain.psm1') -Force
$root = Get-RepoRoot
$failed = 0

# Which half of the suite this session can run. The three groups are explained in the synopsis;
# untagged tests are the common ones and need no filter.
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
$mode = if ($isAdmin) { 'elevated' } else { 'standard' }
$excludeTag = if ($isAdmin) { 'NonElevated' } else { 'Elevation' }
$resultsDir = Join-Path $root (Join-Path 'dist\test-results' $mode)

Write-Host ("session: {0} ({1})" -f $mode, $(if ($isAdmin) { 'administrator' } else { 'standard user' })) -ForegroundColor Cyan
Write-Host ("runs: common + {0}; excluded by tag: {1}" -f $(if ($isAdmin) { 'Elevation' } else { 'NonElevated' }), $excludeTag)
if ($Explain) { exit 0 }

function Step($name) { Write-Host "==> $name" -ForegroundColor Cyan }

# Everything a test installer is built from. An exe older than any of these is a stale build: it packages an
# old plug-in / skin / payload, and the suite would then report failures that only that old binary has
# (a 2026-11 devbox run tested a slow installer whose agreement page still had 10 clauses).
$installerInputs = @(
    (Join-Path $root "build\win32-$($Config.ToLower())\ui\$Config\DuiInstaller.dll"),
    (Join-Path $root "build\demo-app\$Config\abcd.exe"),
    (Join-Path $PSScriptRoot 'gen-payload.ps1')
)
foreach ($dir in @('ui\skin', 'installer', 'demo-app')) {
    $path = Join-Path $root $dir
    if (Test-Path $path) {
        $installerInputs += @(Get-ChildItem $path -Recurse -File | Select-Object -ExpandProperty FullName)
    }
}

function Test-StaleInstaller([string] $Exe) {
    if (-not (Test-Path $Exe)) { return $true }
    $written = (Get-Item $Exe).LastWriteTimeUtc
    foreach ($input in $installerInputs) {
        if ((Test-Path $input) -and (Get-Item $input).LastWriteTimeUtc -gt $written) { return $true }
    }
    return $false
}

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
        $exe = Join-Path $root "dist\$name"
        if ($Rebuild -or (Test-StaleInstaller $exe)) {
            if (-not $Rebuild -and (Test-Path $exe)) { Write-Host "stale: $name is older than its inputs" }
            Step "Building $name"
            & (Join-Path $PSScriptRoot 'build.ps1') -Config $Config -InstallerOnly -NoBaseline -SkipTests -Sign:$Sign @flags
            if ($LASTEXITCODE) { throw "build of $name failed" }
        }
    }
    $analyticsExe = Join-Path $root 'dist\setup-hooks-analytics.exe'
    if ($Rebuild -or (Test-StaleInstaller $analyticsExe)) {
        if (-not $Rebuild -and (Test-Path $analyticsExe)) { Write-Host 'stale: setup-hooks-analytics.exe is older than its inputs' }
        Step 'Building setup-hooks-analytics.exe'
        & (Join-Path $PSScriptRoot 'build.ps1') -Config $Config -InstallerOnly -NoBaseline -SkipTests -Sign:$Sign -TestHooks `
            -ProductConfig (Join-Path $root 'tests\fixtures\product\analytics.json') -OutName setup-hooks-analytics.exe
        if ($LASTEXITCODE) { throw 'build of setup-hooks-analytics.exe failed' }
    }
    $pesterPaths += Join-Path $root 'tests\smoke'
}

if ($pesterPaths.Count) {
    Step 'Pester (contract / smoke)'
    Import-Module Pester -MinimumVersion 5.5.0 -Force
    New-Item -ItemType Directory -Force $resultsDir | Out-Null
    $cfg = New-PesterConfiguration
    $cfg.Run.Path = $pesterPaths
    $cfg.Run.PassThru = $true
    $cfg.Output.Verbosity = 'Detailed'
    $cfg.Filter.ExcludeTag = @($excludeTag)
    $cfg.TestResult.Enabled = $true
    $cfg.TestResult.OutputPath = Join-Path $resultsDir ('results-{0:yyyyMMdd-HHmmss}.xml' -f (Get-Date))
    $result = Invoke-Pester -Configuration $cfg
    $summary = '{0:yyyy-MM-dd HH:mm:ss}  mode={1}  passed={2} failed={3} skipped={4}' -f (Get-Date), $mode,
        $result.PassedCount, $result.FailedCount, $result.SkippedCount
    $summary | Add-Content (Join-Path $resultsDir 'summary.txt')
    Write-Host $summary -ForegroundColor Cyan
    if ($result.FailedCount -gt 0) { $failed++ }
}

if ($failed) { Write-Host "FAILED ($failed suite(s))" -ForegroundColor Red; exit 1 }
Write-Host 'All tests passed' -ForegroundColor Green
exit 0
