# Pinned toolchain resolution (Constitution principle V, research R14).
# Every lookup fails loudly when the installed version does not match the pinned one.

Set-StrictMode -Version Latest

$script:Pinned = @{
    Nsis        = 'v3.13'
    VsMajorMinor = '17.14'
    MsvcPrefix  = '14.44.'
    Sdk         = '10.0.22621.0'
    CMakeMajorMinor = '3.31'
    WebView2Sdk = '1.0.2903.40'   # cmake/webview2.cmake (NuGet cache or nuget.org, SHA-512 checked)
}

function Get-PinnedVersions { $script:Pinned.Clone() }

function Get-RepoRoot { (Resolve-Path (Join-Path $PSScriptRoot '..')).Path }

function Get-VsInstall {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path $vswhere)) { throw "vswhere.exe not found: install Visual Studio 2022 $($script:Pinned.VsMajorMinor)." }
    $json = & $vswhere -products * -version '[17.0,18.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -format json | ConvertFrom-Json
    $match = $json | Where-Object { $_.catalog.productDisplayVersion -like "$($script:Pinned.VsMajorMinor).*" } | Select-Object -First 1
    if (-not $match) {
        $found = ($json | ForEach-Object { $_.catalog.productDisplayVersion }) -join ', '
        throw "Visual Studio 2022 $($script:Pinned.VsMajorMinor).x with C++ tools is required (found: $found)."
    }
    $msvcRoot = Join-Path $match.installationPath 'VC\Tools\MSVC'
    $msvc = Get-ChildItem $msvcRoot -Directory | Where-Object Name -like "$($script:Pinned.MsvcPrefix)*" | Select-Object -First 1
    if (-not $msvc) { throw "MSVC toolset $($script:Pinned.MsvcPrefix)* not found under $msvcRoot." }
    [pscustomobject]@{ Path = $match.installationPath; Version = $match.catalog.productDisplayVersion; Msvc = $msvc.Name }
}

function Get-CMakeExe {
    $vs = Get-VsInstall
    $candidates = @(
        (Join-Path $vs.Path 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'),
        (Get-Command cmake -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue)
    ) | Where-Object { $_ -and (Test-Path $_) }
    foreach ($c in $candidates) {
        $v = (& $c --version | Select-Object -First 1) -replace '^cmake version\s+', ''
        if ($v -like "$($script:Pinned.CMakeMajorMinor).*") { return $c }
    }
    throw "CMake $($script:Pinned.CMakeMajorMinor).x is required (use the one bundled with VS $($script:Pinned.VsMajorMinor))."
}

function Get-SdkBin {
    $bin = Join-Path ${env:ProgramFiles(x86)} "Windows Kits\10\bin\$($script:Pinned.Sdk)"
    if (-not (Test-Path $bin)) { throw "Windows SDK $($script:Pinned.Sdk) is required (missing $bin)." }
    $bin
}

function Get-MtExe {
    # Prefer the pinned SDK; prebuilt packaging only needs mt.exe and may run on a runner that has
    # another Windows SDK build installed. Full toolchain validation still requires the pinned SDK
    # through Get-SdkBin in Assert-Toolchain.
    $pinnedBin = Join-Path ${env:ProgramFiles(x86)} "Windows Kits\10\bin\$($script:Pinned.Sdk)"
    $pinnedMt = Join-Path $pinnedBin 'x86\mt.exe'
    if (Test-Path $pinnedMt) { return $pinnedMt }
    $kitsBin = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    if (Test-Path $kitsBin) {
        $candidates = Get-ChildItem -LiteralPath $kitsBin -Directory |
            Sort-Object Name -Descending |
            ForEach-Object { Join-Path $_.FullName 'x86\mt.exe' } |
            Where-Object { Test-Path $_ }
        if ($candidates) { return @($candidates)[0] }
    }
    throw "mt.exe not found (expected Windows SDK $($script:Pinned.Sdk) or another installed Windows SDK under $kitsBin)."
}

function Get-NsisDir {
    $dir = if ($env:NSIS_DIR) { $env:NSIS_DIR } else { Join-Path ${env:ProgramFiles(x86)} 'NSIS' }
    $makensis = Join-Path $dir 'makensis.exe'
    if (-not (Test-Path $makensis)) { throw "makensis.exe not found in $dir (set NSIS_DIR)." }
    $v = (& $makensis /VERSION).Trim()
    if ($v -ne $script:Pinned.Nsis) { throw "NSIS $($script:Pinned.Nsis) is required (found $v at $dir)." }
    $dir
}

function Get-MakeNsisExe { Join-Path (Get-NsisDir) 'makensis.exe' }

function Assert-Toolchain {
    $vs = Get-VsInstall
    $null = Get-SdkBin
    [pscustomobject]@{
        VisualStudio = "$($vs.Version) (MSVC $($vs.Msvc))"
        Sdk          = $script:Pinned.Sdk
        CMake        = (& (Get-CMakeExe) --version | Select-Object -First 1)
        Nsis         = (& (Get-MakeNsisExe) /VERSION).Trim()
        MtExe        = Get-MtExe
    }
}

Export-ModuleMember -Function Get-PinnedVersions, Get-RepoRoot, Get-VsInstall, Get-CMakeExe, Get-SdkBin, Get-MtExe, Get-NsisDir, Get-MakeNsisExe, Assert-Toolchain
