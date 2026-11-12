<#
.SYNOPSIS
  One-command build: plugin DLL + demo payload + NSIS installer (Constitution principle V).

.EXAMPLE
  ./scripts/build.ps1                         # dist/setup.exe (per-machine, demo payload)
  ./scripts/build.ps1 -InstallMode user       # dist/setup-user.exe (no admin needed)
  ./scripts/build.ps1 -TestHooks -Slow        # dist/setup-test.exe (for smoke / UI tests)
  ./scripts/build.ps1 -Payload firefox        # package C:\Program Files\Mozilla Firefox as payload
  ./scripts/build.ps1 -Hooks installer/hooks.nsh   # with lifecycle hooks (specs/003-lifecycle-hooks, docs/hooks.md)
#>
[CmdletBinding()]
param(
    [ValidateSet('Release', 'Debug')] [string] $Config = 'Release',
    [ValidateSet('machine', 'user')] [string] $InstallMode = 'machine',
    # 'demo' (default), 'firefox', or a directory path to package.
    [string] $Payload = 'demo',
    [switch] $TestHooks,
    [switch] $Slow,
    [switch] $SkipTests,
    [switch] $NoBaseline,
    [switch] $InstallerOnly,
    # Lifecycle hook configuration (.nsh with HOOK_<name>_* defines); output name gets "-withhooks".
    [string] $Hooks,
    [string] $OutName
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Toolchain.psm1') -Force

$root = Get-RepoRoot
$preset = "win32-$($Config.ToLower())"
$buildDir = Join-Path $root "build\$preset"
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null

function Step($name) { Write-Host "==> $name" -ForegroundColor Cyan }

Step 'Checking pinned toolchain'
$tc = Assert-Toolchain
$tc | Format-List | Out-String | Write-Host
$cmake = Get-CMakeExe
$makensis = Get-MakeNsisExe

if (-not (Test-Path (Join-Path $root 'third_party\duilib\DuiLib\UIlib.h'))) {
    Step 'Initializing submodules'
    git -C $root submodule update --init --recursive
    if ($LASTEXITCODE) { throw 'git submodule update failed' }
}

if (-not $InstallerOnly) {
    Step "CMake configure ($preset)"
    & $cmake --preset $preset -S $root
    if ($LASTEXITCODE) { throw 'CMake configure failed' }

    Step "CMake build ($Config)"
    & $cmake --build --preset $preset
    if ($LASTEXITCODE) { throw 'CMake build failed' }

    Step 'Checking plug-in imports (Windows 10 1507)'
    & (Join-Path $PSScriptRoot 'verify-imports.ps1') -Dll (Join-Path $buildDir "ui\$Config\DuiInstaller.dll"), (Join-Path $buildDir "hookrunner\$Config\HookRunner.dll")
    if ($LASTEXITCODE) { throw 'Import check failed' }

    if (-not $SkipTests) {
        Step 'Unit tests'
        & (Join-Path $buildDir "tests\unit\$Config\core_tests.exe")
        if ($LASTEXITCODE) { throw 'Unit tests failed' }
    }
}

Step 'Checking bitmap scale variants'
& (Join-Path $PSScriptRoot 'check-assets.ps1')
if ($LASTEXITCODE) { throw 'Asset check failed' }

$pluginDir = Join-Path $buildDir "ui\$Config"
if (-not (Test-Path (Join-Path $pluginDir 'DuiInstaller.dll'))) { throw "DuiInstaller.dll not found in $pluginDir" }
$hookRunnerDir = Join-Path $buildDir "hookrunner\$Config"
if ($Hooks) {
    if (-not (Test-Path (Join-Path $hookRunnerDir 'HookRunner.dll'))) { throw "HookRunner.dll not found in $hookRunnerDir" }
    $hooksFile = (Resolve-Path $Hooks).Path
}

Step 'Generating payload script'
switch ($Payload) {
    'demo' {
        $payloadDir = Join-Path $buildDir ($(if ($Slow) { 'payload\demo-slow' } else { 'payload\demo' }))
        New-Item -ItemType Directory -Force $payloadDir | Out-Null
        Copy-Item (Join-Path $buildDir "demo-app\$Config\abcd.exe") $payloadDir -Force
        Copy-Item (Join-Path $root 'demo-app\readme.txt') $payloadDir -Force
        if ($Slow) {
            # 40 filler files x 600 ms (SLOW_PAYLOAD) ~= 25 s of visible progress for carousel / shimmer checks.
            $filler = Join-Path $payloadDir 'filler'
            New-Item -ItemType Directory -Force $filler | Out-Null
            $rng = [Random]::new(42)
            for ($i = 1; $i -le 40; $i++) {
                $f = Join-Path $filler ('part{0:D2}.dat' -f $i)
                if (-not (Test-Path $f)) { $buf = [byte[]]::new(65536); $rng.NextBytes($buf); [IO.File]::WriteAllBytes($f, $buf) }
            }
        }
        $productExe = 'abcd.exe'
    }
    'firefox' {
        $payloadDir = 'C:\Program Files\Mozilla Firefox'
        $productExe = 'firefox.exe'
    }
    default {
        $payloadDir = (Resolve-Path $Payload).Path
        $productExe = (Get-ChildItem $payloadDir -Filter *.exe | Select-Object -First 1).Name
    }
}
$payloadNsh = Join-Path $buildDir 'payload.nsh'
& (Join-Path $PSScriptRoot 'gen-payload.ps1') -PayloadDir $payloadDir -OutFile $payloadNsh
if ($LASTEXITCODE) { throw 'Payload generation failed' }

if (-not $OutName) {
    $OutName = 'setup'
    if ($InstallMode -eq 'user') { $OutName += '-user' }
    if ($TestHooks) { $OutName += '-hooks' }
    if ($Hooks) { $OutName += '-withhooks' }
    if ($Slow) { $OutName += '-slow' }
    if ($Payload -ne 'demo') { $OutName += "-$((Split-Path $payloadDir -Leaf) -replace '\s','')".ToLower() }
    $OutName += '.exe'
}
$outFile = Join-Path $dist $OutName

$defines = @(
    '/DPRODUCT_NAME=ABCD', '/DPRODUCT_DIR=abcd', "/DPRODUCT_EXE=$productExe", '/DPRODUCT_VERSION=1.0.0',
    "/DMT_EXE=$($tc.MtExe)", "/DPLUGIN_DIR=$pluginDir", "/DPAYLOAD_NSH=$payloadNsh",
    "/DINSTALL_MODE=$InstallMode", "/DOUTFILE=$outFile"
)
if ($TestHooks) { $defines += '/DTEST_HOOKS' }
if ($Hooks) { $defines += "/DHOOKRUNNER_DIR=$hookRunnerDir", "/DHOOKS_FILE=$hooksFile" }
if ($Slow) { $defines += '/DSLOW_PAYLOAD' }

Step "makensis -> $OutName"
& $makensis /V2 /INPUTCHARSET UTF8 @defines (Join-Path $root 'installer\installer.nsi')
if ($LASTEXITCODE) { throw 'makensis failed' }

Step 'Verifying DPI awareness manifest'
& (Join-Path $PSScriptRoot 'verify-manifest.ps1') -Exe $outFile
if ($LASTEXITCODE) { throw 'Manifest verification failed' }

if (-not $NoBaseline) {
    Step 'Size report (vs classic MUI2 baseline)'
    & (Join-Path $PSScriptRoot 'size-report.ps1') -Installer $outFile -Defines $defines
    if ($LASTEXITCODE) { throw 'Size report failed (UI overhead exceeds budget?)' }
}

Write-Host "Built $outFile ($([math]::Round((Get-Item $outFile).Length / 1MB, 2)) MB)" -ForegroundColor Green
