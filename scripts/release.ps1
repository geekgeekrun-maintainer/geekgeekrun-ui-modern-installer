<#
.SYNOPSIS
  Creates a timestamped installer release branch and pushes it to trigger GitHub Actions.

.DESCRIPTION
  Updates installer-release.json with a new version in the form ggr-installer-<YYYYMMDDHHmmss>,
  commits it on the current branch, creates releasing/<version>, and pushes that branch.
  The branch push triggers .github/workflows/release-prebuilt.yml, which builds the self-contained
  prebuilt bundle, publishes a versioned GitHub Release, and moves the ggr-installer-latest marker tag.

.EXAMPLE
  ./scripts/release.ps1
  ./scripts/release.ps1 -NoPush       # create the branch and commit locally only
#>
[CmdletBinding()]
param(
    [switch] $NoPush,
    [switch] $AllowDirty
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

function Invoke-Git {
    param([Parameter(Mandatory)] [string[]] $GitArgs)
    & git -C $root @GitArgs
    if ($LASTEXITCODE) { throw "git $($GitArgs -join ' ') failed ($LASTEXITCODE)" }
}

$status = @(& git -C $root status --porcelain)
if ($status.Count -gt 0 -and -not $AllowDirty) {
    throw 'Working tree is not clean: commit or stash changes before releasing (or pass -AllowDirty).'
}

$currentBranch = (& git -C $root rev-parse --abbrev-ref HEAD).Trim()
if ($currentBranch -ne 'ggr') {
    throw "Release must be created from the 'ggr' branch (current: '$currentBranch')."
}

$timestamp = Get-Date -Format 'yyyyMMddHHmmss'
$version = "ggr-installer-$timestamp"
$releaseBranch = "releasing/$version"

$existing = @(& git -C $root show-ref --verify --quiet "refs/heads/$releaseBranch" 2>$null)
if ($LASTEXITCODE -eq 0) { throw "Local branch already exists: $releaseBranch" }
if (-not $NoPush) {
    $remoteRef = (& git -C $root ls-remote --heads origin "refs/heads/$releaseBranch" 2>$null)
    if ($LASTEXITCODE) { throw 'Could not query origin for existing release branches.' }
    if ($remoteRef) { throw "Remote branch already exists: $releaseBranch" }
}

$now = Get-Date
$releaseFile = Join-Path $root 'installer-release.json'
$release = [ordered]@{
    version   = $version
    timestamp = $timestamp
    createdAt = $now.ToString('o')
}
$release | ConvertTo-Json | Set-Content -LiteralPath $releaseFile -Encoding utf8

Invoke-Git -GitArgs @('add', 'installer-release.json')
Invoke-Git -GitArgs @('commit', '-m', "chore(release): $version")
Invoke-Git -GitArgs @('checkout', '-b', $releaseBranch)

if (-not $NoPush) {
    Invoke-Git -GitArgs @('push', '-u', 'origin', $releaseBranch)
}

Write-Host "Version:        $version" -ForegroundColor Green
Write-Host "Release branch: $releaseBranch"
if ($NoPush) {
    Write-Host 'Not pushed (-NoPush). Push the branch to trigger the release workflow.'
} else {
    Write-Host 'Branch pushed. GitHub Actions will create the versioned Release and move ggr-installer-latest.'
}
