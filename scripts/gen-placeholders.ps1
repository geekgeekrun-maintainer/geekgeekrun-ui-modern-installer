<#
.SYNOPSIS
  Generates the placeholder photographic images (hero, carousel slides, finish background) at every
  shipped scale: 1x plus @125/@150/@175/@200/@250 (Constitution VI). JPEG q85 (research R12).
#>
param(
    [string] $OutDir = (Join-Path $PSScriptRoot '..\ui\skin\images'),
    [int] $Quality = 85
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$scales = 100, 125, 150, 175, 200, 250
$images = @(
    @{ Name = 'hero';      W = 760; H = 360; Text = $null }
    @{ Name = 'slide1';    W = 760; H = 415; Text = '轮播图1' }
    @{ Name = 'slide2';    W = 760; H = 415; Text = '轮播图2' }
    @{ Name = 'slide3';    W = 760; H = 415; Text = '轮播图3' }
    @{ Name = 'slide4';    W = 760; H = 415; Text = '轮播图4' }
    @{ Name = 'finish_bg'; W = 760; H = 490; Text = $null }
)

$codec = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
$params = New-Object Drawing.Imaging.EncoderParameters 1
$params.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality, [long]$Quality)
New-Item -ItemType Directory -Force $OutDir | Out-Null

foreach ($img in $images) {
    foreach ($s in $scales) {
        $w = [int][math]::Round($img.W * $s / 100)
        $h = [int][math]::Round($img.H * $s / 100)
        $bmp = New-Object Drawing.Bitmap $w, $h, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
        $g = [Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode = 'AntiAlias'
        $g.TextRenderingHint = 'AntiAliasGridFit'
        # Diagonal gradient: blue (#3D9AC6) bottom-left -> magenta (#A0005A) top-right, like the design.
        $rect = New-Object Drawing.Rectangle 0, 0, $w, $h
        $brush = New-Object Drawing.Drawing2D.LinearGradientBrush (New-Object Drawing.Point 0, $h), (New-Object Drawing.Point $w, 0), ([Drawing.Color]::FromArgb(0x3D, 0x9A, 0xC6)), ([Drawing.Color]::FromArgb(0xA0, 0x00, 0x5A))
        $blend = New-Object Drawing.Drawing2D.ColorBlend 4
        $blend.Colors = @([Drawing.Color]::FromArgb(0x3D, 0x9A, 0xC6), [Drawing.Color]::FromArgb(0x66, 0x5C, 0x9C), [Drawing.Color]::FromArgb(0x9A, 0x10, 0x64), [Drawing.Color]::FromArgb(0xA0, 0x00, 0x5A))
        $blend.Positions = @(0.0, 0.42, 0.8, 1.0)
        $brush.InterpolationColors = $blend
        $g.FillRectangle($brush, $rect)
        if ($img.Text) {
            $font = New-Object Drawing.Font 'Microsoft YaHei UI', ([float](100 * $s / 100)), ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel)
            $fmt = New-Object Drawing.StringFormat
            $fmt.Alignment = 'Center'
            $fmt.LineAlignment = 'Center'
            $textRect = New-Object Drawing.RectangleF 0, ([float](-14 * $s / 100)), $w, $h
            $g.DrawString($img.Text, $font, [Drawing.Brushes]::White, $textRect, $fmt)
            $font.Dispose()
        }
        $g.Dispose()
        $brush.Dispose()
        $suffix = if ($s -eq 100) { '' } else { "@$s" }
        $file = Join-Path $OutDir "$($img.Name)$suffix.jpg"
        $bmp.Save($file, $codec, $params)
        $bmp.Dispose()
    }
}
$total = (Get-ChildItem $OutDir -Filter *.jpg | Measure-Object Length -Sum).Sum
Write-Host ("Generated {0} images, {1:N0} KB" -f (Get-ChildItem $OutDir -Filter *.jpg).Count, ($total / 1KB))
