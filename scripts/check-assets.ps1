<#
.SYNOPSIS
  Constitution VI gate: every bitmap referenced by the skin XML must exist at 100% plus
  @125/@150/@175/@200/@250, with pixel sizes = base x scale (+-1 px). Exit code 1 on any problem.
  Transparent illustration layers (Carousel slides/masks and AlphaImage images/masks) are high-res
  masters (lossless PNG or JPEG + grayscale alpha mask) rendered at the active DPI, so they only need
  to exist and decode.
#>
param([string] $SkinDir = (Join-Path $PSScriptRoot '..\ui\skin'))
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
. (Join-Path $PSScriptRoot 'lib\BuildEnv.ps1')

$scales = 125, 150, 175, 200, 250
$skin = (Resolve-Path $SkinDir).Path
$refs = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$masters = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($xml in Get-ChildItem $skin -Filter *.xml -Recurse) {
    $text = Read-Utf8Text -Path $xml.FullName
    foreach ($m in [regex]::Matches($text, '\b(?:image|mask|bkimage|foreimage|normalimage|hotimage|pushedimage|disabledimage)="([^"]+)"')) {
        $v = $m.Groups[1].Value
        $file = if ($v -match "file='([^']+)'") { $Matches[1] } else { $v }
        [void]$refs.Add($file)
    }
    foreach ($pattern in '\bslides="([^"]+)"', '\bmasks="([^"]+)"') {
        foreach ($m in [regex]::Matches($text, $pattern)) {
            foreach ($s in $m.Groups[1].Value -split ';') { if ($s) { [void]$refs.Add($s) } }
        }
    }
    # Lossless single-master layers: Carousel illustration slides and AlphaImage layers.
    foreach ($tag in [regex]::Matches($text, '(?s)<Carousel\b[^>]*>')) {
        foreach ($pattern in '\bslides="([^"]+)"', '\bmasks="([^"]+)"') {
            $m = [regex]::Match($tag.Value, $pattern)
            if ($m.Success) {
                foreach ($s in $m.Groups[1].Value -split ';') { if ($s) { [void]$masters.Add($s) } }
            }
        }
    }
    foreach ($tag in [regex]::Matches($text, '(?s)<AlphaImage\b[^>]*>')) {
        foreach ($attr in 'image', 'mask') {
            $m = [regex]::Match($tag.Value, "\b$attr=`"([^`"]+)`"")
            if ($m.Success) { [void]$masters.Add($m.Groups[1].Value) }
        }
    }
}

$errors = 0
function Fail($msg) { Write-Host "  FAIL $msg" -ForegroundColor Red; $script:errors++ }

$masterCount = 0
foreach ($ref in $refs | Sort-Object) {
    $base = Join-Path $skin $ref
    if (-not (Test-Path $base)) { Fail "$ref (base image missing)"; continue }
    $isMaster = $masters.Contains($ref)
    if ($isMaster) {
        $mi = [Drawing.Image]::FromFile($base)
        $mi.Dispose()
        $masterCount++
        continue
    }
    if ([IO.Path]::GetExtension($ref) -notin '.jpg', '.jpeg') {
        Write-Host "  WARN $ref is not a JPEG (photographic assets should be JPEG, research R12)" -ForegroundColor Yellow
    }
    $img = [Drawing.Image]::FromFile($base)
    $bw = $img.Width; $bh = $img.Height
    $img.Dispose()
    foreach ($s in $scales) {
        $scaled = $base -replace '(\.[^.\\/]+)$', "@$s`$1"
        $rel = $ref -replace '(\.[^.\\/]+)$', "@$s`$1"
        if (-not (Test-Path $scaled)) { Fail "$rel missing"; continue }
        $si = [Drawing.Image]::FromFile($scaled)
        $ew = [math]::Round($bw * $s / 100); $eh = [math]::Round($bh * $s / 100)
        if ([math]::Abs($si.Width - $ew) -gt 1 -or [math]::Abs($si.Height - $eh) -gt 1) {
            Fail "$rel is $($si.Width)x$($si.Height), expected ${ew}x${eh}"
        }
        $si.Dispose()
    }
}

if ($errors) {
    Write-Host "check-assets: $errors problem(s) in $($refs.Count) referenced bitmap(s)" -ForegroundColor Red
    exit 1
}
Write-Host "check-assets: OK ($($refs.Count) bitmaps: $($refs.Count - $masterCount) x 6 scales, $masterCount lossless single-master)"
exit 0
