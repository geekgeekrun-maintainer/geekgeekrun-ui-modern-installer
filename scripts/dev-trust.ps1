<#
.SYNOPSIS
  One-time developer setup: stop Windows from intercepting the build outputs.

.DESCRIPTION
  The installers are unsigned, so Windows puts two modal prompts in front of them:
    - "unknown publisher" (attachment manager, for files carrying Mark-of-the-Web)
    - SmartScreen "Windows protected your PC"
  and Defender's first-run scan of a freshly built exe can stall an install for a minute.

  Any automated test that waits on the installer hangs until someone clicks those dialogs, which is
  why this exists. Run it once per machine; `scripts/build.ps1` already unblocks each new build.

  The Defender part needs an elevated shell. The unblocking part does not.

.EXAMPLE
  ./scripts/dev-trust.ps1                 # unblock dist\; exclude this repository only
  ./scripts/dev-trust.ps1 -SkipDefender   # only unblock files
  ./scripts/dev-trust.ps1 -IncludeTemp    # also exclude %TEMP% (see the warning below)
#>
[CmdletBinding()]
param(
    [switch] $SkipDefender,
    # Excluding all of %TEMP% is a real loss of protection: it is the usual drop location for malware,
    # and the exclusion persists even if Defender is turned off now and re-enabled later. Only pass
    # this if the installs under test are being scanned mid-run.
    [switch] $IncludeTemp,
    [string] $TempPath = $env:TEMP
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Toolchain.psm1') -Force
$root = Get-RepoRoot

function Step($name) { Write-Host "==> $name" -ForegroundColor Cyan }

Step 'Unblocking build outputs and scripts'
$unblocked = 0
# Scripts as well as binaries: a .ps1 or .psm1 that came with the repository makes PowerShell stop and
# ask "do you want to run this script?" every time it is imported, which is the same class of blocking
# prompt as the exe one and just as fatal to an automated run.
$patterns = @(
    @{ Path = (Join-Path $root 'dist');      Include = '*.exe', '*.dll' }
    @{ Path = $root;                         Include = '*.ps1', '*.psm1', '*.psd1' }
)
foreach ($set in $patterns) {
    Get-ChildItem -Path $set.Path -Recurse -Include $set.Include -ErrorAction SilentlyContinue | ForEach-Object {
        if (Get-Item $_.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue) {
            Unblock-File -LiteralPath $_.FullName
            $unblocked++
        }
    }
}
Write-Host "$unblocked file(s) unblocked"

if ($SkipDefender) {
    Write-Host 'Skipping Defender exclusions (-SkipDefender)'
    exit 0
}

Step 'Adding Microsoft Defender exclusions'
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Warning 'Not elevated: re-run from an administrator shell to add the Defender exclusions.'
    Write-Host  "    Add-MpPreference -ExclusionPath '$root'"
    Write-Host  "    Add-MpPreference -ExclusionPath '$TempPath'"
    exit 0
}

$paths = @($root)
if ($IncludeTemp) {
    Write-Warning "Excluding all of ${TempPath}: anything dropped there will no longer be scanned."
    $paths += $TempPath
}

foreach ($path in $paths) {
    if (-not (Test-Path $path)) { Write-Warning "Skipping missing path: $path"; continue }
    try {
        Add-MpPreference -ExclusionPath $path -ErrorAction Stop
        Write-Host "excluded: $path"
    } catch {
        Write-Warning "Could not exclude ${path}: $($_.Exception.Message)"
    }
}

Write-Host 'To undo: Remove-MpPreference -ExclusionPath <path>   (list: Get-MpPreference | Select -Expand ExclusionPath)' -ForegroundColor DarkGray
Write-Host 'Done. Rebuild, then tests should run without any prompt.' -ForegroundColor Green
