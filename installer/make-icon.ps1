# Vẽ icon app (ô vuông bo góc, 3 cột đo + viên pin) và đóng gói thành traysense.ico nhiều kích thước.
# Chạy: powershell -ExecutionPolicy Bypass -File installer\make-icon.ps1
Add-Type -AssemblyName System.Drawing
$root  = Split-Path $PSScriptRoot -Parent
$out   = Join-Path $root 'traysense.ico'
$sizes = 16, 20, 24, 32, 40, 48, 64, 256

function RoundRect([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $d = 2 * $r
    $p.AddArc($x, $y, $d, $d, 180, 90)
    $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}

function Draw-Icon([int]$S) {
    $bmp = New-Object Drawing.Bitmap $S, $S, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'; $g.Clear([Drawing.Color]::Transparent)
    $u = $S / 16.0                                     # thiết kế trên lưới 16x16

    # Nền: ô bo góc, gradient xanh đậm -> xanh ngọc
    $m = if ($S -le 20) { 0 } else { 0.5 * $u }
    $bg = RoundRect $m $m ($S - 2 * $m) ($S - 2 * $m) (3.4 * $u)
    $br = New-Object Drawing.Drawing2D.LinearGradientBrush ((New-Object Drawing.PointF 0, 0), (New-Object Drawing.PointF $S, $S),
          [Drawing.Color]::FromArgb(255, 30, 41, 99), [Drawing.Color]::FromArgb(255, 14, 116, 144))
    $g.FillPath($br, $bg)

    # 3 cột đo (CPU / RAM / GPU) cao dần, màu giống TraySense
    $cols = @([Drawing.Color]::FromArgb(255, 80, 190, 255), [Drawing.Color]::FromArgb(255, 185, 145, 255), [Drawing.Color]::FromArgb(255, 118, 215, 90))
    $hts  = 5.0, 7.5, 10.0
    $small = $S -le 24
    $bw = if ($small) { 2.2 } else { 2.0 }
    $x0 = if ($small) { 2.2 } else { 2.4 }
    $gap = if ($small) { 0.9 } else { 0.8 }
    if ($S -le 16) { $bw = 2.4; $x0 = 2.4; $gap = 1.0 }
    $base = 13.2
    for ($i = 0; $i -lt 3; $i++) {
        $x = $x0 + $i * ($bw + $gap)
        $p = RoundRect ($x * $u) (($base - $hts[$i]) * $u) ($bw * $u) ($hts[$i] * $u) ([Math]::Max(0.6, 0.5 * $u))
        $g.FillPath((New-Object Drawing.SolidBrush $cols[$i]), $p)
    }

    # Viên pin dọc ở góc phải (bỏ ở 16 px cho rõ)
    if ($S -gt 16) {
        $bx = if ($small) { 11.5 } else { 11.0 }
        $bwid = if ($small) { 2.8 } else { 3.0 }
        $by = 4.6; $bh = 8.6
        $pen = New-Object Drawing.Pen ([Drawing.Color]::White), ([Math]::Max(1.0, 0.75 * $u))
        $g.DrawPath($pen, (RoundRect ($bx * $u) ($by * $u) ($bwid * $u) ($bh * $u) (0.8 * $u)))
        $g.FillRectangle([Drawing.Brushes]::White, (($bx + 0.9) * $u), (($by - 1.0) * $u), (1.4 * $u), (1.0 * $u))
        $fill = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(255, 74, 222, 128))
        $g.FillPath($fill, (RoundRect (($bx + 0.75) * $u) (($by + 3.4) * $u) (($bwid - 1.5) * $u) (($bh - 4.15) * $u) (0.35 * $u)))
    } else {
        $fill = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(255, 74, 222, 128))
        $g.FillRectangle($fill, 12.2, 6.0, 1.8, 7.2)        # 16 px: chỉ một vạch pin xanh
    }
    $g.Dispose()
    return $bmp
}

# Ảnh 32-bit kiểu DIB cho ICO (BITMAPINFOHEADER + BGRA từ dưới lên + mặt nạ AND rỗng)
function To-Dib([Drawing.Bitmap]$b) {
    $s = $b.Width
    $ms = New-Object IO.MemoryStream
    $w = New-Object IO.BinaryWriter $ms
    $w.Write([UInt32]40); $w.Write([Int32]$s); $w.Write([Int32]($s * 2)); $w.Write([UInt16]1); $w.Write([UInt16]32)
    $w.Write([UInt32]0); $w.Write([UInt32]0); $w.Write([Int32]0); $w.Write([Int32]0); $w.Write([UInt32]0); $w.Write([UInt32]0)
    for ($y = $s - 1; $y -ge 0; $y--) {
        for ($x = 0; $x -lt $s; $x++) { $c = $b.GetPixel($x, $y); $w.Write([byte]$c.B); $w.Write([byte]$c.G); $w.Write([byte]$c.R); $w.Write([byte]$c.A) }
    }
    $maskRow = [int]([Math]::Ceiling($s / 32.0) * 4)
    $w.Write((New-Object byte[] ($maskRow * $s)))
    return ,$ms.ToArray()
}

# Đóng gói ICO: 256 px lưu PNG, các cỡ nhỏ lưu DIB (đọc được ở mọi nơi)
$imgs = foreach ($s in $sizes) {
    $b = Draw-Icon $s
    if ($s -eq 256) {
        $ms = New-Object IO.MemoryStream
        $b.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
        [byte[]]$data = $ms.ToArray()
    } else { [byte[]]$data = To-Dib $b }
    $b.Dispose()
    ,@($s, $data)
}
$fs = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter $fs
$w.Write([UInt16]0); $w.Write([UInt16]1); $w.Write([UInt16]$imgs.Count)
$offset = 6 + 16 * $imgs.Count
foreach ($i in $imgs) {
    $s = $i[0]; $data = $i[1]
    $w.Write([byte]($s % 256)); $w.Write([byte]($s % 256)); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([UInt16]1); $w.Write([UInt16]32); $w.Write([UInt32]$data.Length); $w.Write([UInt32]$offset)
    $offset += $data.Length
}
foreach ($i in $imgs) { $w.Write([byte[]]$i[1]) }
[IO.File]::WriteAllBytes($out, $fs.ToArray())
Write-Output "OK -> $out ($((Get-Item $out).Length) bytes)"
