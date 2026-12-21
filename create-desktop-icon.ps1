$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$iconPath = Join-Path $root 'app-icon.ico'

function U16([int]$v) { [BitConverter]::GetBytes([uint16]$v) }
function U32([int]$v) { [BitConverter]::GetBytes([uint32]$v) }

# Cria um icone ICO (PNG embedido, 256x256) com um "T" sobre fundo TikTok.
$bmp = New-Object System.Drawing.Bitmap 256, 256
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
$g.Clear([System.Drawing.Color]::Transparent)

$brush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 77, 109))
$g.FillEllipse($brush, 12, 12, 232, 232)
$pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(20, 20, 28), 8)
$g.DrawEllipse($pen, 12, 12, 232, 232)

$font = New-Object System.Drawing.Font('Segoe UI', 130, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
$sf = New-Object System.Drawing.StringFormat
$sf.Alignment = [System.Drawing.StringAlignment]::Center
$sf.LineAlignment = [System.Drawing.StringAlignment]::Center
$shadow = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(120, 0, 0, 0))
$g.DrawString('T', $font, $shadow, (New-Object System.Drawing.RectangleF(20, 12, 224, 232)), $sf)
$white = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
$g.DrawString('T', $font, $white, (New-Object System.Drawing.RectangleF(16, 8, 224, 232)), $sf)

$pngStream = New-Object System.IO.MemoryStream
$bmp.Save($pngStream, [System.Drawing.Imaging.ImageFormat]::Png)
$png = $pngStream.ToArray()

# ICONDIR (6 bytes) + ICONDIRENTRY (16 bytes) + PNG
$ico = New-Object byte[] (22 + $png.Length)
[Array]::Copy((U16 0), 0, $ico, 0, 2)          # reserved
[Array]::Copy((U16 1), 0, $ico, 2, 2)          # type: icon
[Array]::Copy((U16 1), 0, $ico, 4, 2)          # image count
[Array]::Copy((U16 0), 0, $ico, 6, 2)          # width 0 = 256
[Array]::Copy((U16 0), 0, $ico, 8, 2)          # height 0 = 256
$ico[8] = 0                                    # colors
$ico[9] = 0                                    # reserved
[Array]::Copy((U16 1), 0, $ico, 10, 2)         # planes
[Array]::Copy((U16 32), 0, $ico, 12, 2)        # bpp
[Array]::Copy((U32 $png.Length), 0, $ico, 14, 4) # bytes in resource
[Array]::Copy((U32 22), 0, $ico, 18, 4)        # image offset
[Array]::Copy($png, 0, $ico, 22, $png.Length)

[System.IO.File]::WriteAllBytes($iconPath, $ico)

$g.Dispose(); $font.Dispose(); $brush.Dispose(); $pen.Dispose(); $white.Dispose(); $shadow.Dispose(); $sf.Dispose(); $bmp.Dispose(); $pngStream.Dispose()

# Cria atalho na Area de Trabalho.
$desktop = [Environment]::GetFolderPath('Desktop')
$shortcutPath = Join-Path $desktop 'TikTok Clipper.lnk'
$ps1 = Join-Path $root 'TikTokClipper.ps1'
$powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

$wsh = New-Object -ComObject WScript.Shell
$sc = $wsh.CreateShortcut($shortcutPath)
$sc.TargetPath = $powershell
$sc.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $ps1
$sc.WorkingDirectory = $root
$sc.IconLocation = "$iconPath,0"
$sc.Description = 'TikTok Clipper - gravar, cortar, legendas e publicar no TikTok'
$sc.Save()

Write-Host "Icone criado: $iconPath" -ForegroundColor Green
Write-Host "Atalho criado: $shortcutPath" -ForegroundColor Green
