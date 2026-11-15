<#
.SYNOPSIS
  Packs ui/skin into skin.zip (embedded into DuiInstaller.dll as RCDATA).
  Entries use forward slashes and keep their relative paths; .gitkeep files are skipped.
  Images are stored (not deflated): JPEG does not compress further and DuiLib decodes stored entries fastest.

  -AgreementPage <page.html | folder> replaces the whole agreement/ folder with the product's built page
  (specs/008-product-agreement-page): the installer must ship the page built by the product repo, not a
  copy maintained here. Without it the demo page in ui/skin/agreement stays in effect.
#>
param(
    [Parameter(Mandatory)] [string] $SkinDir,
    [Parameter(Mandatory)] [string] $OutFile,
    [string] $AgreementPage
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$agreementRoot = $null
if ($AgreementPage) {
    if (-not (Test-Path -LiteralPath $AgreementPage)) {
        throw "Agreement page not found: $AgreementPage"
    }
    $resolved = (Resolve-Path -LiteralPath $AgreementPage).Path
    if (Test-Path -LiteralPath $resolved -PathType Container) {
        $agreementRoot = $resolved.TrimEnd('\')
        if (-not (Test-Path -LiteralPath (Join-Path $agreementRoot 'page.html'))) {
            throw "Agreement folder has no page.html: $agreementRoot"
        }
    } else {
        if ([IO.Path]::GetFileName($resolved) -ne 'page.html') {
            throw "Agreement page must be named page.html: $resolved"
        }
        $agreementRoot = Split-Path $resolved -Parent
    }
}

$root = (Resolve-Path $SkinDir).Path.TrimEnd('\')
$outDir = Split-Path $OutFile -Parent
if ($outDir -and -not (Test-Path $outDir)) { New-Item -ItemType Directory -Force $outDir | Out-Null }
$tmp = "$OutFile.tmp"
if (Test-Path $tmp) { Remove-Item -LiteralPath $tmp -Force }

# rel -> full path; later entries with the same rel are ignored.
$added = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$entries = New-Object 'System.Collections.Generic.List[object]'
function Add-Entry([string] $full, [string] $rel) {
    if (-not $added.Add($rel)) { return }
    $entries.Add([pscustomobject]@{ Full = $full; Rel = $rel })
}

Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object Name -ne '.gitkeep' | Sort-Object FullName | ForEach-Object {
    $rel = $_.FullName.Substring($root.Length + 1).Replace('\', '/')
    # The product page owns agreement/ entirely: do not mix in this repo's demo clauses.
    if ($agreementRoot -and $rel.StartsWith('agreement/', [StringComparison]::OrdinalIgnoreCase)) { return }
    Add-Entry $_.FullName $rel
}

if ($agreementRoot) {
    Get-ChildItem -LiteralPath $agreementRoot -Recurse -File | Where-Object Name -ne '.gitkeep' | Sort-Object FullName | ForEach-Object {
        $rel = 'agreement/' + $_.FullName.Substring($agreementRoot.Length + 1).Replace('\', '/')
        Add-Entry $_.FullName $rel
    }
}

$zip = [IO.Compression.ZipFile]::Open($tmp, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($entry in $entries) {
        $level = if ([IO.Path]::GetExtension($entry.Full) -in '.jpg', '.jpeg', '.png') { [IO.Compression.CompressionLevel]::NoCompression } else { [IO.Compression.CompressionLevel]::Optimal }
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $entry.Full, $entry.Rel, $level)
    }
}
finally { $zip.Dispose() }
Move-Item -LiteralPath $tmp -Destination $OutFile -Force
Write-Host "skin.zip: $([math]::Round((Get-Item $OutFile).Length / 1KB)) KB"
