# Render U+27A4 as transparent, tintable icons. No font is installed or distributed.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$root = Split-Path $PSScriptRoot -Parent
$output = Join-Path $root 'ShiriCalendar\@Resources\Images\Wind'
[IO.Directory]::CreateDirectory($output) | Out-Null
$directions = @('n', 'nne', 'ne', 'ene', 'e', 'ese', 'se', 'sse', 's', 'ssw', 'sw', 'wsw', 'w', 'wnw', 'nw', 'nnw')
$family = New-Object Drawing.FontFamily('Segoe UI Symbol')
$glyph = New-Object Drawing.Drawing2D.GraphicsPath
try {
    # Build the actual Unicode glyph, then center its ink rather than its font box.
    $glyph.AddString([string][char]0x27A4, $family, 0, 96, [Drawing.PointF]::Empty, [Drawing.StringFormat]::GenericTypographic)
    $bounds = $glyph.GetBounds()
    $matrix = New-Object Drawing.Drawing2D.Matrix
    try {
        $matrix.Translate(-($bounds.X + $bounds.Width / 2), -($bounds.Y + $bounds.Height / 2))
        $glyph.Transform($matrix)
        $matrix.Reset()
        $factor = 66 / [math]::Max($bounds.Width, $bounds.Height)
        $matrix.Scale($factor, $factor)
        $glyph.Transform($matrix)
    } finally { $matrix.Dispose() }
    foreach ($name in @($directions) + @('unknown')) {
        $bitmap = New-Object Drawing.Bitmap(128, 128, ([Drawing.Imaging.PixelFormat]::Format32bppArgb))
        $graphics = [Drawing.Graphics]::FromImage($bitmap)
        $pen = New-Object Drawing.Pen([Drawing.Color]::White, 6)
        try {
            $graphics.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
            $graphics.Clear([Drawing.Color]::Transparent)
            $graphics.DrawEllipse($pen, 10, 10, 108, 108)
            $graphics.TranslateTransform(64, 64)
            if ($name -eq 'unknown') {
                $graphics.FillEllipse([Drawing.Brushes]::White, -6, -6, 12, 12)
            } else {
                # U+27A4 points right. Positive GDI+ rotations are clockwise.
                # A north wind travels south: 0-degree origin -> 90-degree rotation.
                $angle = ([array]::IndexOf($directions, $name) * 22.5 + 90) % 360
                $graphics.RotateTransform($angle)
                $graphics.FillPath([Drawing.Brushes]::White, $glyph)
            }
            $bitmap.Save((Join-Path $output ($name + '.png')), [Drawing.Imaging.ImageFormat]::Png)
        } finally { $pen.Dispose(); $graphics.Dispose(); $bitmap.Dispose() }
    }
} finally { $glyph.Dispose(); $family.Dispose() }
Write-Output 'Generated 17 transparent wind icons (circled U+27A4; 16 directions + unknown).'
