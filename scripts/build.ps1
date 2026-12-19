<#
.SYNOPSIS
  One-command build: plugin DLL + demo payload + NSIS installer (Constitution principle V).

.EXAMPLE
  ./scripts/build.ps1                         # dist/setup.exe (one package: per-user by default,
                                              #   per-machine with /allusers; specs/006-legacy-upgrade-cleanup)
  ./scripts/build.ps1 -TestHooks -Slow        # dist/setup-test.exe (for smoke / UI tests)
  ./scripts/build.ps1 -Payload firefox        # package C:\Program Files\Mozilla Firefox as payload
  ./scripts/build.ps1 -Hooks installer/hooks.nsh   # with lifecycle hooks (specs/003-lifecycle-hooks, docs/hooks.md)
#>
[CmdletBinding()]
param(
    [ValidateSet('Release', 'Debug')] [string] $Config = 'Release',
    # 'demo' (default), 'firefox', or a directory path to package.
    [string] $Payload = 'demo',
    [switch] $TestHooks,
    [switch] $Slow,
    [switch] $SkipTests,
    [switch] $NoBaseline,
    [switch] $InstallerOnly,
    # Lifecycle hook configuration (.nsh with HOOK_<name>_* defines); output name gets "-withhooks".
    [string] $Hooks,
    [string] $OutName,
    # Product identity JSON (name, dir, exe, guid, publisher, icon, uninstallerIcon, urls, dataDirs...). Without it the
    # demo defaults (ABCD) stay in effect, so test builds are unchanged.
    [string] $ProductConfig,
    # Overrides the version in the product config (or the demo default).
    [string] $ProductVersion,
    # Authenticode-sign the installer and the uninstaller it carries. Plain builds stay unsigned;
    # TEST ONLY. -Sign creates a self-signed certificate trusted only by this user so that automated
    # runs do not stop at a Windows "unknown publisher" prompt. Production packaging deliberately
    # does not sign: a release is packaged without this switch.
    [switch] $Sign,
    # Use this certificate instead (a real one for release builds); implies signing.
    [string] $SignThumbprint,
    # Product agreement page built by the product repo (page.html or its folder). Its folder replaces
    # ui/skin/agreement in the skin; without it the demo page is used (specs/008-product-agreement-page).
    [string] $AgreementPage,
    # Precompiled DuiInstaller.dll/HookRunner.dll bundle (zip or directory, see scripts/prebuild.ps1).
    # When set, CMake/MSVC are not invoked at all; skin.zip (with -AgreementPage) is injected into a copy
    # of DuiInstaller.dll with UpdateResource and NSIS packages the installer.
    [string] $PrebuiltBundle,
    # Installer package identity reported by analytics (defaults to prebuilt.json / installer-release.json).
    [string] $InstallerVersion,
    [string] $InstallerCommitHash
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Toolchain.psm1') -Force

$root = Get-RepoRoot
$preset = "win32-$($Config.ToLower())"
$buildDir = Join-Path $root "build\$preset"
# The same checkout is reachable through another absolute path on the other machine (E:\ here, Y:\ from
# the devbox). CMake refuses a cache recorded for a different source path, so park that one and restore
# the cache that belongs to this path (specs/020-build-path-portability).
. (Join-Path $PSScriptRoot 'lib\BuildEnv.ps1')
$buildDir = Resolve-BuildDirForPath -BuildDir $buildDir -RepoRoot $root -Log {
    param($message) Write-Host "==> $message" -ForegroundColor DarkGray
}
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null

function Step($name) { Write-Host "==> $name" -ForegroundColor Cyan }

$prebuiltMode = -not [string]::IsNullOrWhiteSpace($PrebuiltBundle)
$prebuiltBundlePath = ''
$bundleInstallerVersion = ''
$bundleInstallerCommit = ''
$makensis = Get-MakeNsisExe
if ($prebuiltMode) {
    if (-not (Test-Path -LiteralPath $PrebuiltBundle)) { throw "Prebuilt bundle not found: $PrebuiltBundle" }
    $prebuiltBundlePath = (Resolve-Path -LiteralPath $PrebuiltBundle).Path
    $mtExe = Get-MtExe
    Step 'Using prebuilt bundle (no CMake/MSVC build)'
    Write-Host "  bundle: $prebuiltBundlePath"
    Write-Host "  NSIS:   $((& $makensis /VERSION).Trim())"
    Write-Host "  mt.exe: $mtExe"
} else {
    Step 'Checking pinned toolchain'
    $tc = Assert-Toolchain
    $tc | Format-List | Out-String | Write-Host
    $mtExe = $tc.MtExe
    $cmake = Get-CMakeExe

    if (-not (Test-Path (Join-Path $root 'third_party\duilib\DuiLib\UIlib.h'))) {
        Step 'Initializing submodules'
        git -C $root submodule update --init --recursive
        if ($LASTEXITCODE) { throw 'git submodule update failed' }
    }
}

$agreementPagePath = ''
if ($AgreementPage) {
    if (-not (Test-Path -LiteralPath $AgreementPage)) { throw "Agreement page not found: $AgreementPage" }
    $agreementPagePath = (Resolve-Path -LiteralPath $AgreementPage).Path
}

# A changed agreement page has to be re-packed into the skin, so -InstallerOnly cannot skip CMake then.
if (-not $prebuiltMode -and (-not $InstallerOnly -or $agreementPagePath)) {
    Step "CMake configure ($preset)"
    $configureArgs = @('--preset', $preset, '-S', $root)
    # Always pass it: an empty value clears a page chosen by an earlier build, otherwise the CMake cache
    # would keep injecting that product page into later demo builds.
    $configureArgs += "-DAGREEMENT_PAGE=$agreementPagePath"
    & $cmake @configureArgs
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

if ($prebuiltMode) {
    New-Item -ItemType Directory -Force $buildDir | Out-Null
    $prebuiltWorkDir = Join-Path $buildDir 'prebuilt'
    $extractDir = Join-Path $prebuiltWorkDir 'bundle'
    if (Test-Path -LiteralPath $extractDir) { Remove-Item -LiteralPath $extractDir -Recurse -Force }
    New-Item -ItemType Directory -Force $prebuiltWorkDir, $extractDir | Out-Null
    if (Test-Path -LiteralPath $prebuiltBundlePath -PathType Container) {
        $bundleRoot = $prebuiltBundlePath
    } else {
        Expand-Archive -LiteralPath $prebuiltBundlePath -DestinationPath $extractDir -Force
        $bundleRoot = $extractDir
    }
    $builtDll = Get-ChildItem -LiteralPath $bundleRoot -Filter 'DuiInstaller.dll' -File -Recurse | Select-Object -First 1
    $builtHook = Get-ChildItem -LiteralPath $bundleRoot -Filter 'HookRunner.dll' -File -Recurse | Select-Object -First 1
    if (-not $builtDll) { throw "DuiInstaller.dll not found in prebuilt bundle: $prebuiltBundlePath" }
    if ($Hooks -and -not $builtHook) { throw "HookRunner.dll not found in prebuilt bundle: $prebuiltBundlePath" }
    $prebuiltMetaFile = Join-Path $bundleRoot 'prebuilt.json'
    if (-not (Test-Path -LiteralPath $prebuiltMetaFile)) {
        $foundMeta = Get-ChildItem -LiteralPath $bundleRoot -Filter 'prebuilt.json' -File -Recurse | Select-Object -First 1
        if ($foundMeta) { $prebuiltMetaFile = $foundMeta.FullName }
    }
    if (Test-Path -LiteralPath $prebuiltMetaFile) {
        $prebuiltMeta = Read-Utf8Text -Path $prebuiltMetaFile | ConvertFrom-Json
        if (($prebuiltMeta.PSObject.Properties.Name -contains 'installerVersion') -and $prebuiltMeta.installerVersion) {
            $bundleInstallerVersion = [string] $prebuiltMeta.installerVersion
        }
        if (($prebuiltMeta.PSObject.Properties.Name -contains 'installerCommit') -and $prebuiltMeta.installerCommit) {
            $bundleInstallerCommit = [string] $prebuiltMeta.installerCommit
        } elseif (($prebuiltMeta.PSObject.Properties.Name -contains 'gitCommit') -and $prebuiltMeta.gitCommit) {
            $bundleInstallerCommit = [string] $prebuiltMeta.gitCommit
        }
    }
    $pluginDir = Join-Path $prebuiltWorkDir 'plugin'
    if (Test-Path -LiteralPath $pluginDir) { Remove-Item -LiteralPath $pluginDir -Recurse -Force }
    New-Item -ItemType Directory -Force $pluginDir | Out-Null
    Copy-Item -LiteralPath $builtDll.FullName -Destination (Join-Path $pluginDir 'DuiInstaller.dll') -Force
    if ($builtHook) { Copy-Item -LiteralPath $builtHook.FullName -Destination (Join-Path $pluginDir 'HookRunner.dll') -Force }
    $skinZip = Join-Path $prebuiltWorkDir 'skin.zip'
    $packArgs = @{ SkinDir = (Join-Path $root 'ui\skin'); OutFile = $skinZip }
    if ($agreementPagePath) { $packArgs.AgreementPage = $agreementPagePath }
    & (Join-Path $PSScriptRoot 'pack-skin.ps1') @packArgs
    & (Join-Path $PSScriptRoot 'inject-skin.ps1') -Dll (Join-Path $pluginDir 'DuiInstaller.dll') -SkinZip $skinZip
    $hookRunnerDir = $pluginDir
    if ($Hooks) { $hooksFile = (Resolve-Path $Hooks).Path }
} else {
    $pluginDir = Join-Path $buildDir "ui\$Config"
    if (-not (Test-Path (Join-Path $pluginDir 'DuiInstaller.dll'))) { throw "DuiInstaller.dll not found in $pluginDir" }
    $hookRunnerDir = Join-Path $buildDir "hookrunner\$Config"
    if ($Hooks) {
        if (-not (Test-Path (Join-Path $hookRunnerDir 'HookRunner.dll'))) { throw "HookRunner.dll not found in $hookRunnerDir" }
        $hooksFile = (Resolve-Path $Hooks).Path
    }
}

Step 'Generating payload script'
# Arguments that make the product quit by itself (PRODUCT_QUIT_ARGS, installer/include/RunningApp.nsh). Only the
# demo payload implements the flag; other payloads are stopped with taskkill alone.
$productQuitArgs = ''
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
        $productQuitArgs = '--installer-request-quit'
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

# --- product identity ----------------------------------------------------------------------------
# Everything the installer knows about the product (name, GUID, icons, data directories) comes from
# one JSON file. The values go into a generated .nsh instead of /D switches: Chinese text and spaces
# do not survive an ANSI command line, and a generated file keeps the quoting under our control.
# Without -ProductConfig the demo defaults stay in effect and test builds are unchanged.
$identity = [ordered]@{
    name                  = 'ABCD'
    dir                   = 'abcd'
    exe                   = $productExe
    version               = '1.0.0'
    publisher             = 'ABCD Demo'
    description           = ''
    copyright             = ''
    branding              = ''
    brandName             = '甲乙丙丁'
    guid                  = ''
    icon                  = ''
    uninstallerIcon       = ''
    finishWebsiteUrl      = ''
    uninstallDoneUrl      = ''
    buildVersion          = ''
    buildHash             = ''
    preUninstallArgs      = ''
    preUninstallTimeoutMs = '60000'
    cleanInstallDir       = ''
    gtagMeasurementId     = ''
    gtagApiSecret         = ''
    dataDirs              = @()
}
# The electron-builder package this installer replaces (installer/include/Legacy.nsh). Empty means
# there is no separate previous package; the product's own key is still scanned.
$legacy = [ordered]@{
    uninstallKey   = ''
    exe            = ''
    oldUninstaller = ''
}
$configPath = ''
if ($ProductConfig) {
    $configPath = (Resolve-Path -LiteralPath $ProductConfig).Path
    $cfg = Read-Utf8Text -Path $configPath | ConvertFrom-Json
    foreach ($p in @('name', 'dir', 'exe', 'version', 'publisher', 'description', 'copyright', 'branding',
                     'guid', 'icon', 'uninstallerIcon', 'brandName', 'finishWebsiteUrl', 'uninstallDoneUrl',
                     'buildVersion', 'buildHash', 'preUninstallArgs', 'preUninstallTimeoutMs',
                     'cleanInstallDir', 'gtagMeasurementId', 'gtagApiSecret')) {
        if ($cfg.PSObject.Properties.Name -contains $p) { $identity[$p] = [string] $cfg.$p }
    }
    if ($cfg.PSObject.Properties.Name -contains 'dataDirs') {
        $identity.dataDirs = @($cfg.dataDirs | ForEach-Object { [string] $_ })
    }
    if (-not $identity.cleanInstallDir) {
        # Product data dirs under the user profile (e.g. $PROFILE\.geekgeekrun) double as the clean-install dir.
        $homeData = @($identity.dataDirs | Where-Object { $_ -match '^\$PROFILE\\' })
        if ($homeData.Count -gt 0) { $identity.cleanInstallDir = $homeData[0] }
    }
    if (($cfg.PSObject.Properties.Name -contains 'legacy') -and $cfg.legacy) {
        foreach ($p in @('uninstallKey', 'exe', 'oldUninstaller')) {
            if ($cfg.legacy.PSObject.Properties.Name -contains $p) { $legacy[$p] = [string] $cfg.legacy.$p }
        }
    }
    foreach ($iconKey in 'icon', 'uninstallerIcon') {
        if ($identity[$iconKey]) {
            if (-not [IO.Path]::IsPathRooted($identity[$iconKey])) {
                $identity[$iconKey] = Join-Path (Split-Path -Parent $configPath) $identity[$iconKey]
            }
            $identity[$iconKey] = (Resolve-Path -LiteralPath $identity[$iconKey]).Path
        }
    }
}
if ($ProductVersion) { $identity.version = $ProductVersion }
if (($identity.gtagMeasurementId -and -not $identity.gtagApiSecret) -or
    (-not $identity.gtagMeasurementId -and $identity.gtagApiSecret)) {
    throw 'gtagMeasurementId and gtagApiSecret must be provided together (or both left empty)'
}
if ($identity.version -notmatch '^\d+\.\d+\.\d+(\.\d+)?$') {
    throw "Product version must have 3 or 4 numeric parts: $($identity.version)"
}

# Installer package identity for analytics: installer_version is the release version
# (ggr-installer-<timestamp>) from the prebuilt bundle or installer-release.json, falling back to the
# product version for source/demo builds. installer_commit_hash identifies the installer build commit.
$resolvedInstallerVersion = $InstallerVersion
if (-not $resolvedInstallerVersion) { $resolvedInstallerVersion = $bundleInstallerVersion }
if (-not $resolvedInstallerVersion) {
    $releaseFile = Join-Path $root 'installer-release.json'
    if (Test-Path -LiteralPath $releaseFile) {
        try {
            $release = Read-Utf8Text -Path $releaseFile | ConvertFrom-Json
            if ($release.version) { $resolvedInstallerVersion = [string] $release.version }
        } catch { }
    }
}
if (-not $resolvedInstallerVersion) { $resolvedInstallerVersion = $identity.version }
$resolvedInstallerCommit = $InstallerCommitHash
if (-not $resolvedInstallerCommit) { $resolvedInstallerCommit = $bundleInstallerCommit }
if (-not $resolvedInstallerCommit) {
    try {
        $head = & git -C $root rev-parse HEAD 2>$null
        if ($LASTEXITCODE -eq 0 -and $head) { $resolvedInstallerCommit = ([string] $head).Trim() }
    } catch { }
}
if (-not $resolvedInstallerCommit) { $resolvedInstallerCommit = $identity.buildHash }
foreach ($pair in @(@('installer version', $resolvedInstallerVersion), @('installer commit', $resolvedInstallerCommit))) {
    if ($pair[1] -and $pair[1] -notmatch '^[A-Za-z0-9._+-]+$') {
        throw "Invalid $($pair[0]) for NSIS define: $($pair[1])"
    }
}

$productDefines = ''
$productDataNsh = ''
if ($configPath -or $ProductVersion) {
    $productDefines = Join-Path $buildDir 'product-defines.nsh'
    function NsisStr([string] $value) {
        # $$ is a literal dollar sign in NSIS; $\" is a quote inside a string.
        '"' + $value.Replace('$', '$$').Replace('"', '$\"') + '"'
    }
    $v4 = $identity.version
    if (($v4 -split '\.').Count -eq 3) { $v4 += '.0' }
    $lines = @(
        '; Generated by scripts/build.ps1 from the product config. Do not edit.',
        "!define PRODUCT_NAME $(NsisStr $identity.name)",
        "!define PRODUCT_DIR $(NsisStr $identity.dir)",
        "!define PRODUCT_EXE $(NsisStr $identity.exe)",
        "!define PRODUCT_VERSION $(NsisStr $identity.version)",
        "!define PRODUCT_VERSION_4 $(NsisStr $v4)",
        "!define PRODUCT_PUBLISHER $(NsisStr $identity.publisher)"
    )
    foreach ($item in @(
        @('PRODUCT_DESCRIPTION', $identity.description),
        @('PRODUCT_COPYRIGHT', $identity.copyright),
        @('PRODUCT_BRANDING', $identity.branding),
        @('PRODUCT_BRAND_NAME', $identity.brandName),
        @('PRODUCT_GUID', $identity.guid),
        @('INSTALLER_ICON', $identity.icon),
        @('UNINSTALLER_ICON', $identity.uninstallerIcon),
        @('FINISH_WEBSITE_URL', $identity.finishWebsiteUrl),
        @('UNINSTALL_DONE_URL', $identity.uninstallDoneUrl),
        @('PRODUCT_BUILD', $identity.buildVersion),
        @('PRODUCT_COMMIT', $identity.buildHash),
        @('PRODUCT_PRE_UNINSTALL_ARGS', $identity.preUninstallArgs),
        @('LEGACY_UNINST_KEY', $legacy.uninstallKey),
        @('LEGACY_EXE', $legacy.exe),
        @('LEGACY_OLD_UNINSTALLER', $legacy.oldUninstaller))) {
        if ($item[1]) { $lines += "!define $($item[0]) $(NsisStr $item[1])" }
    }
    if ($identity.gtagMeasurementId) {
        $lines += "!define GTAG_MEASUREMENT_ID $(NsisStr $identity.gtagMeasurementId)"
        $lines += "!define GTAG_API_SECRET $(NsisStr $identity.gtagApiSecret)"
    }
    if ($identity.cleanInstallDir) {
        # Keep NSIS variables ($PROFILE) unescaped; only escape quotes.
        $lines += '!define PRODUCT_CLEAN_DIR "' + $identity.cleanInstallDir.Replace('"', '$\"') + '"'
    }
    if ($identity.preUninstallArgs) {
        $timeout = 60000
        if (-not [int]::TryParse([string] $identity.preUninstallTimeoutMs, [ref] $timeout) -or $timeout -le 0) {
            $timeout = 60000
        }
        $lines += "!define PRODUCT_PRE_UNINSTALL_TIMEOUT_MS $timeout"
    }
    # Only a real product config disables the feedback checkbox when it has no URL; a -ProductVersion-only
    # demo build keeps installer.nsi's defaults (UNINSTALL_FEEDBACK=1, example.com).
    if ($configPath) {
        $feedback = if ($identity.uninstallDoneUrl) { '1' } else { '0' }
        $lines += "!define UNINSTALL_FEEDBACK $(NsisStr $feedback)"
        if ($identity.uninstallDoneUrl) {
            $sep = if ($identity.uninstallDoneUrl.Contains('?')) { '&' } else { '?' }
            $lines += "!define UNINSTALL_DONE_SEP $(NsisStr $sep)"
        }
    }
    [IO.File]::WriteAllLines($productDefines, $lines, (New-Object System.Text.UTF8Encoding($true)))

    if ($identity.dataDirs.Count -gt 0) {
        $productDataNsh = Join-Path $buildDir 'product-data.nsh'
        $dataLines = @('; Generated by scripts/build.ps1 from the product config. Do not edit.',
                       '!macro DuiDeleteProductData')
        foreach ($d in $identity.dataDirs) {
            # $APPDATA and friends are NSIS variables and must stay unescaped.
            $dataLines += '  RMDir /r "' + $d.Replace('"', '$\"') + '"'
        }
        $dataLines += '!macroend'
        [IO.File]::WriteAllLines($productDataNsh, $dataLines, (New-Object System.Text.UTF8Encoding($true)))
    }
}

if (-not $OutName) {
    $OutName = 'setup'
    if ($TestHooks) { $OutName += '-hooks' }
    if ($Hooks) { $OutName += '-withhooks' }
    if ($Slow) { $OutName += '-slow' }
    if ($Payload -ne 'demo') { $OutName += "-$((Split-Path $payloadDir -Leaf) -replace '\s','')".ToLower() }
    $OutName += '.exe'
}
$outFile = Join-Path $dist $OutName

$defines = @()
if (-not $productDefines) {
    $defines += '/DPRODUCT_NAME=ABCD', '/DPRODUCT_DIR=abcd', "/DPRODUCT_EXE=$productExe", '/DPRODUCT_VERSION=1.0.0'
}
$defines += "/DMT_EXE=$mtExe", "/DPLUGIN_DIR=$pluginDir", "/DPAYLOAD_NSH=$payloadNsh", "/DOUTFILE=$outFile"
if ($productDefines) { $defines += "/DPRODUCT_DEFS=$productDefines" }
if ($productDataNsh) { $defines += "/DPRODUCT_DATA_NSH=$productDataNsh" }
if ($resolvedInstallerVersion) { $defines += "/DDUI_ANALYTICS_INSTALLER_VERSION=$resolvedInstallerVersion" }
if ($resolvedInstallerCommit) { $defines += "/DDUI_ANALYTICS_INSTALLER_COMMIT_HASH=$resolvedInstallerCommit" }
if ($productQuitArgs) { $defines += "/DPRODUCT_QUIT_ARGS=$productQuitArgs" }
if ($TestHooks) { $defines += '/DTEST_HOOKS' }
if ($Hooks) { $defines += "/DHOOKRUNNER_DIR=$hookRunnerDir", "/DHOOKS_FILE=$hooksFile" }
if ($Slow) { $defines += '/DSLOW_PAYLOAD' }

if ($Sign -or $SignThumbprint) {
    Step 'Preparing code-signing certificate'
    Import-Module (Join-Path $PSScriptRoot 'Signing.psm1') -Force
    $cert = Get-DevSigningCert -Thumbprint $SignThumbprint -Create:([bool]$Sign)
    $signTool = Get-SignToolExe
    Write-Host "  subject:    $($cert.Subject)"
    Write-Host "  thumbprint: $($cert.Thumbprint)"
    # !uninstfinalize signs the uninstaller NSIS embeds into the installer; the installer itself is
    # signed below, once makensis has produced it.
    $defines += "/DSIGNTOOL=$signTool", "/DSIGN_SHA1=$($cert.Thumbprint)"
}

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

if ($Sign -or $SignThumbprint) {
    Step 'Signing'
    Invoke-SignFile -Path $outFile -Thumbprint $cert.Thumbprint -SignTool $signTool
    if (-not (Test-Signature -Path $outFile -SignTool $signTool)) { throw "Signature verification failed for $outFile" }
}

# Drop the Mark-of-the-Web on the freshly built installer. Without this, Windows shows the
# "unknown publisher" / "file from the Internet" prompts - both are modal, and any automated test
# that waits on the installer would hang until someone clicks them.
# Unblock-File clears the zone on the file; signing can recreate the stream in some setups, so the
# stream is also removed explicitly afterwards.
try { Unblock-File -LiteralPath $outFile -ErrorAction Stop } catch { Write-Warning "Unblock-File failed: $_" }
try { Remove-Item -LiteralPath $outFile -Stream Zone.Identifier -ErrorAction Stop } catch { }

Write-Host "Built $outFile ($([math]::Round((Get-Item $outFile).Length / 1MB, 2)) MB)" -ForegroundColor Green
# An agent session runs this repository under a file sandbox (workspace-write): a process started
# from inside the workspace cannot write outside it, so NSIS fails to unpack its plug-ins into
# %TEMP% and shows "Error writing temporary file". Same file, copied out of the workspace, installs.
Write-Host "  Note: a non-elevated double-click of this file from inside the workspace can hit that NSIS box." -ForegroundColor DarkGray
Write-Host "        Run it elevated, or copy it somewhere outside the workspace first." -ForegroundColor DarkGray
