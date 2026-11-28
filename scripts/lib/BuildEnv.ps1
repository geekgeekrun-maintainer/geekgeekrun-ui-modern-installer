# Shared build helpers (specs/020-build-path-portability).
#
# Dot-source from a build script:  . (Join-Path $PSScriptRoot 'lib\BuildEnv.ps1')
# Windows PowerShell 5.1 and PowerShell 7 must both run this file: no 7-only syntax.
#
# Why the build dir moves around: one checkout is reachable through different absolute paths (E:\ on the
# workstation, Y:\ from the devbox over the SMB mapping). CMake records the source dir in CMakeCache.txt
# and refuses to reuse the cache from another path ("CMakeCache.txt directory ... is different"), so the
# cache for the other path is parked next to the canonical build\<preset> instead of being deleted.

function Get-NormalizedRepoPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path)

    $p = $Path.Trim() -replace '\\', '/'
    while ($p.Length -gt 1 -and $p.EndsWith('/')) { $p = $p.Substring(0, $p.Length - 1) }
    return $p.ToLowerInvariant()
}

function Get-PathFingerprint {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path)

    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes((Get-NormalizedRepoPath -Path $Path))
        $hash = $sha.ComputeHash($bytes)
    } finally {
        $sha.Dispose()
    }
    return (($hash[0..3] | ForEach-Object { $_.ToString('x2') }) -join '')
}

function Get-CMakeCacheRoot {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $CacheFile)

    if (-not (Test-Path -LiteralPath $CacheFile -PathType Leaf)) { return $null }
    $line = $null
    try {
        $line = Get-Content -LiteralPath $CacheFile -Encoding utf8 |
            Where-Object { $_ -match '^CMAKE_HOME_DIRECTORY:INTERNAL=(.*)$' } |
            Select-Object -First 1
    } catch {
        return $null
    }
    if (-not $line) { return $null }
    $root = ($line -split '=', 2)[1].Trim()
    if (-not $root) { return $null }
    return $root
}

# Returns the build dir to use. Parks a cache configured for another access path at
# build\<preset>@<hash8>, and restores the parked cache that belongs to this path (warm incremental build).
function Resolve-BuildDirForPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $BuildDir,
        [Parameter(Mandatory)] [string] $RepoRoot,
        [scriptblock] $Log = { param($message) Write-Host $message }
    )

    $recorded = Get-CMakeCacheRoot -CacheFile (Join-Path $BuildDir 'CMakeCache.txt')
    if ($recorded) {
        $samePath = (Get-NormalizedRepoPath -Path $recorded) -eq (Get-NormalizedRepoPath -Path $RepoRoot)
        if (-not $samePath) {
            $parked = '{0}@{1}' -f $BuildDir, (Get-PathFingerprint -Path $recorded)
            if (Test-Path -LiteralPath $parked) {
                $parked = '{0}-{1}' -f $parked, (Get-Date -Format 'yyyyMMdd-HHmmss')
            }
            # A locked directory means another build is using it: fail loudly rather than let two builds
            # write the same cache.
            Move-Item -LiteralPath $BuildDir -Destination $parked
            & $Log ("parked build dir configured for '{0}' at '{1}'" -f $recorded, $parked)
        }
    }

    $mine = '{0}@{1}' -f $BuildDir, (Get-PathFingerprint -Path $RepoRoot)
    if (-not (Test-Path -LiteralPath $BuildDir) -and (Test-Path -LiteralPath $mine)) {
        Move-Item -LiteralPath $mine -Destination $BuildDir
        & $Log ("restored parked build dir for this path: '{0}' -> '{1}'" -f $mine, $BuildDir)
    }

    return $BuildDir
}

# Get-Content -Raw defaults to the ANSI code page under Windows PowerShell 5.1, which breaks any
# BOM-less UTF-8 file the product writes (its package.json already carries Chinese text). Always read
# the files this build consumes through here.
function Read-Utf8Text {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path)

    return Get-Content -LiteralPath $Path -Raw -Encoding utf8
}
