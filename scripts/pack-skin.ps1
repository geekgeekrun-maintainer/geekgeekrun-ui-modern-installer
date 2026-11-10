<#
.SYNOPSIS
  Packs ui/skin into skin.zip (embedded into DuiInstaller.dll as RCDATA).
  Entries use forward slashes and keep their relative paths; .gitkeep files are skipped.
  Images are stored (not deflated): JPEG does not compress further and DuiLib decodes stored entries fastest.
#>
param(
    [Parameter(Mandatory)] [string] $SkinDir,
    [Parameter(Mandatory)] [string] $OutFile
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$root = (Resolve-Path $SkinDir).Path.TrimEnd('\')
$outDir = Split-Path $OutFile -Parent
if ($outDir -and -not (Test-Path $outDir)) { New-Item -ItemType Directory -Force $outDir | Out-Null }
$tmp = "$OutFile.tmp"
if (Test-Path $tmp) { Remove-Item -LiteralPath $tmp -Force }

$zip = [IO.Compression.ZipFile]::Open($tmp, [IO.Compression.ZipArchiveMode]::Create)
try {
    Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object Name -ne '.gitkeep' | Sort-Object FullName | ForEach-Object {
        $rel = $_.FullName.Substring($root.Length + 1).Replace('\', '/')
        $level = if ($_.Extension -in '.jpg', '.jpeg', '.png') { [IO.Compression.CompressionLevel]::NoCompression } else { [IO.Compression.CompressionLevel]::Optimal }
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $rel, $level)
    }
}
finally { $zip.Dispose() }
Move-Item -LiteralPath $tmp -Destination $OutFile -Force
Write-Host "skin.zip: $([math]::Round((Get-Item $OutFile).Length / 1KB)) KB"
