<#
.SYNOPSIS
  Builds (unless -SkipBuild) and packages a self-contained precompiled release bundle consumed by
  geekgeekrun's packaging script.

.DESCRIPTION
  The bundle contains the precompiled plug-ins (DuiInstaller.dll, HookRunner.dll), prebuilt.json,
  the packaging scripts, installer/ and ui/skin/. A product build can download this zip from the
  GitHub Release, extract it, and run its scripts/build.ps1 in prebuilt mode without checking out
  this repository or compiling C++; only NSIS 3.13 and mt.exe are needed on the build machine.
  At package time the product agreement page/skin is injected into a copy of DuiInstaller.dll.

.EXAMPLE
  ./scripts/prebuild.ps1
  ./scripts/prebuild.ps1 -SkipBuild   # reuse existing Release binaries
#>
[CmdletBinding()]
param(
    [string] $OutFile,
    [ValidateSet('Release', 'Debug')] [string] $Config = 'Release',
    [switch] $SkipBuild,
    # Installer release version reported by analytics (ggr-installer-<YYYYMMDDHHmmss>). When omitted,
    # installer-release.json or a releasing/ggr-installer-* branch name is used, then ggr-installer-dev.
    [string] $InstallerVersion
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
Import-Module (Join-Path $PSScriptRoot 'Toolchain.psm1') -Force
$root = Get-RepoRoot

if (-not $OutFile) {
    $OutFile = Join-Path $root 'prebuilt\nsis-modern-ui-prebuilt.zip'
}

$preset = "win32-$($Config.ToLower())"
$buildDir = Join-Path $root "build\$preset"
$pluginDll = Join-Path $buildDir "ui\$Config\DuiInstaller.dll"
$hookRunnerDll = Join-Path $buildDir "hookrunner\$Config\HookRunner.dll"

if (-not $SkipBuild) {
    Write-Host '==> Building Release plug-ins (via scripts/build.ps1)' -ForegroundColor Cyan
    $probeOut = 'setup-prebuild-check.exe'
    & (Join-Path $PSScriptRoot 'build.ps1') -Config $Config -NoBaseline -SkipTests -OutName $probeOut
    if ($LASTEXITCODE) { throw 'Prebuild compile failed' }
    Remove-Item -LiteralPath (Join-Path $root "dist\$probeOut") -Force -ErrorAction SilentlyContinue
}

if (-not (Test-Path -LiteralPath $pluginDll)) { throw "DuiInstaller.dll not found: $pluginDll (run scripts/prebuild.ps1 without -SkipBuild)" }
if (-not (Test-Path -LiteralPath $hookRunnerDll)) { throw "HookRunner.dll not found: $hookRunnerDll" }

$contract = 'unknown'
$appHeader = Join-Path $root 'ui\src\plugin\App.h'
if (Test-Path -LiteralPath $appHeader) {
    $m = [regex]::Match((Get-Content -LiteralPath $appHeader -Raw -Encoding utf8), 'kVersion\s*=\s*L"([^"]+)"')
    if ($m.Success) { $contract = $m.Groups[1].Value }
}
$commit = ''
try { $commit = (& git -C $root rev-parse HEAD 2>$null).Trim() } catch { }
$branch = ''
try { $branch = (& git -C $root rev-parse --abbrev-ref HEAD 2>$null).Trim() } catch { }
$dirty = $false
try { $dirty = [bool](& git -C $root status --porcelain 2>$null) } catch { }

$resolvedInstallerVersion = $InstallerVersion
if (-not $resolvedInstallerVersion) {
    $releaseFile = Join-Path $root 'installer-release.json'
    if (Test-Path -LiteralPath $releaseFile) {
        try {
            $release = Get-Content -LiteralPath $releaseFile -Raw -Encoding utf8 | ConvertFrom-Json
            if ($release.version) { $resolvedInstallerVersion = [string] $release.version }
        } catch { }
    }
}
if (-not $resolvedInstallerVersion) {
    $m = [regex]::Match($branch, '^releasing/(ggr-installer-\d{14})$')
    if ($m.Success) { $resolvedInstallerVersion = $m.Groups[1].Value }
}
if (-not $resolvedInstallerVersion) { $resolvedInstallerVersion = 'ggr-installer-dev' }
if ($resolvedInstallerVersion -notmatch '^[A-Za-z0-9._+-]+$') {
    throw "Installer version contains characters unsafe for NSIS defines: $resolvedInstallerVersion"
}

$meta = [ordered]@{
    schema           = 3
    selfContained    = $true
    contractVersion  = $contract
    installerVersion = $resolvedInstallerVersion
    installerCommit  = $commit
    gitCommit        = $commit
    gitBranch        = $branch
    gitDirty         = $dirty
    builtUtc         = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    files            = [ordered]@{
        'DuiInstaller.dll' = (Get-FileHash -LiteralPath $pluginDll -Algorithm SHA256).Hash.ToLowerInvariant()
        'HookRunner.dll'   = (Get-FileHash -LiteralPath $hookRunnerDll -Algorithm SHA256).Hash.ToLowerInvariant()
    }
}

# Everything required by scripts/build.ps1 -PrebuiltBundle. Keep this list explicit so the release
# bundle does not accidentally grow build outputs or dev-only tools.
$bundleFiles = New-Object 'System.Collections.Generic.List[object]'
$added = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
function Add-BundleFile([string] $Source, [string] $Entry) {
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        throw "Required bundle file not found: $Source"
    }
    $entryName = $Entry.Replace('\', '/')
    if ($added.Add($entryName)) {
        $bundleFiles.Add([pscustomobject]@{ Path = (Resolve-Path -LiteralPath $Source).Path; Entry = $entryName })
    }
}
function Add-BundleTree([string] $Dir, [string] $Prefix) {
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) {
        throw "Required bundle directory not found: $Dir"
    }
    $base = (Resolve-Path -LiteralPath $Dir).Path.TrimEnd('\')
    Get-ChildItem -LiteralPath $base -Recurse -File |
        Where-Object Name -ne '.gitkeep' |
        Sort-Object FullName |
        ForEach-Object {
            $rel = $_.FullName.Substring($base.Length + 1).Replace('\', '/')
            Add-BundleFile $_.FullName "$Prefix/$rel"
        }
}

foreach ($name in @(
    'build.ps1', 'Toolchain.psm1', 'check-assets.ps1', 'pack-skin.ps1', 'inject-skin.ps1',
    'gen-payload.ps1', 'verify-manifest.ps1', 'size-report.ps1', 'Signing.psm1')) {
    Add-BundleFile (Join-Path $root "scripts\$name") "scripts/$name"
}
Add-BundleTree (Join-Path $root 'scripts\lib') 'scripts/lib'
Add-BundleTree (Join-Path $root 'installer') 'installer'
Add-BundleTree (Join-Path $root 'ui\skin') 'ui/skin'
Add-BundleFile $pluginDll 'prebuilt/DuiInstaller.dll'
Add-BundleFile $hookRunnerDll 'prebuilt/HookRunner.dll'

$outDir = Split-Path -Parent $OutFile
if ($outDir -and -not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }
$tmpMeta = Join-Path ([IO.Path]::GetTempPath()) ("nsis-prebuilt-" + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.json')
$tmpZip = "$OutFile.tmp"
try {
    $meta | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $tmpMeta -Encoding utf8
    if (Test-Path -LiteralPath $tmpZip) { Remove-Item -LiteralPath $tmpZip -Force }
    $zip = [IO.Compression.ZipFile]::Open($tmpZip, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($item in $bundleFiles) {
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, $item.Path, $item.Entry, [IO.Compression.CompressionLevel]::Optimal)
        }
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $zip, $tmpMeta, 'prebuilt.json', [IO.Compression.CompressionLevel]::Optimal)
    } finally { $zip.Dispose() }
    Move-Item -LiteralPath $tmpZip -Destination $OutFile -Force
} finally {
    Remove-Item -LiteralPath $tmpMeta -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue
}

$size = (Get-Item -LiteralPath $OutFile).Length
Write-Host ("Built self-contained prebuilt bundle {0} ({1:N2} MB, contract {2}, commit {3})" -f $OutFile, ($size / 1MB), $contract, $commit) -ForegroundColor Green
