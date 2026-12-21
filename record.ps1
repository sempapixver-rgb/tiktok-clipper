param(
  [ValidateSet('desktop','window','region')]
  [string]$Mode = 'desktop',
  [string]$WindowTitle = '',
  [int]$X = 0,
  [int]$Y = 0,
  [int]$Width = 1080,
  [int]$Height = 1920,
  [int]$Framerate = 30,
  [int]$Duration = 0,
  [string]$Output = ".\apps\tiktok-clipper\recordings\recording.mp4",
  [string]$AudioDevice = ""
)

$ErrorActionPreference = 'Stop'

function Resolve-Ffmpeg {
  $cmd = Get-Command ffmpeg -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $winget = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffmpeg.exe'
  if (Test-Path $winget) { return $winget }
  throw "ffmpeg não encontrado. Instale o FFmpeg ou reabra o terminal."
}

$ffmpeg = Resolve-Ffmpeg
$outDir = Split-Path -Parent $Output
if ($outDir -and -not (Test-Path $outDir)) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }

$args = @('-y','-f','gdigrab','-framerate',"$Framerate")

switch ($Mode) {
  'desktop' {
    $args += @('-i','desktop')
  }
  'window' {
    if (-not $WindowTitle) { throw "Informe -WindowTitle para Mode=window." }
    $args += @('-i',"title=$WindowTitle")
  }
  'region' {
    $args += @('-offset_x',"$X",'-offset_y',"$Y",'-video_size',"$($Width)x$($Height)",'-i','desktop')
  }
}

# Optional system audio (Windows DirectShow device, e.g. "Stereo Mix")
if ($AudioDevice) {
  # Note: audio capture depends on enabled DirectShow devices.
  $args = @('-y','-f','gdigrab','-framerate',"$Framerate") # rebuild with audio input
  switch ($Mode) {
    'desktop' { $args += @('-i','desktop') }
    'window' {
      if (-not $WindowTitle) { throw "Informe -WindowTitle para Mode=window." }
      $args += @('-i',"title=$WindowTitle")
    }
    'region' { $args += @('-offset_x',"$X",'-offset_y',"$Y",'-video_size',"$($Width)x$($Height)",'-i','desktop') }
  }
  $args += @('-f','dshow','-i',"audio=$AudioDevice")
}

if ($Duration -gt 0) {
  $args += @('-t',"$Duration")
}

# Encoding (good for editing + TikTok upload)
if ($AudioDevice) {
  $args += @('-c:v','libx264','-preset','veryfast','-crf','23','-pix_fmt','yuv420p','-c:a','aac','-b:a','160k')
} else {
  $args += @('-c:v','libx264','-preset','veryfast','-crf','23','-pix_fmt','yuv420p')
}

$args += $Output

Write-Host "Gravando com FFmpeg..." -ForegroundColor Cyan
Write-Host "Modo: $Mode | Saída: $Output"
if ($Duration -le 0) { Write-Host "Pressione 'q' no terminal para parar a gravação." -ForegroundColor Yellow }

& $ffmpeg @args
if ($LASTEXITCODE -ne 0) { throw "FFmpeg falhou (exit code $LASTEXITCODE)." }

Write-Host "Gravação salva em: $Output" -ForegroundColor Green
