param(
  [Parameter(Mandatory=$true)][string]$VideoPath,
  [string]$Start = "00:00:00",
  [string]$Duration = "00:00:20",
  [string]$Output = ".\apps\tiktok-clipper\exports\clip.mp4",
  [ValidateSet('pad','crop')]
  [string]$Fit = 'pad',
  [int]$Width = 1080,
  [int]$Height = 1920,
  [string]$Text = "",
  [string]$FontFile = "C\\:/Windows/Fonts/arial.ttf"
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
if (-not (Test-Path $VideoPath)) { throw "Arquivo de entrada não encontrado: $VideoPath" }

$outDir = Split-Path -Parent $Output
if ($outDir -and -not (Test-Path $outDir)) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }

# Base video filter: format to TikTok vertical 9:16
if ($Fit -eq 'crop') {
  $vf = "scale=${Width}:${Height}:force_original_aspect_ratio=increase,crop=${Width}:${Height},setsar=1"
} else {
  $vf = "scale=${Width}:${Height}:force_original_aspect_ratio=decrease,pad=${Width}:${Height}:(ow-iw)/2:(oh-ih)/2:black,setsar=1"
}

# Optional top text overlay (simple)
if ($Text) {
  $safeText = $Text.Replace("'", "\'").Replace(':','\:').Replace('%','\%')
  $vf = $vf + ",drawtext=fontfile='$FontFile':text='$safeText':fontcolor=white:fontsize=56:borderw=3:bordercolor=black:x=(w-text_w)/2:y=120"
}

$args = @(
  '-y',
  '-ss', $Start,
  '-i', $VideoPath,
  '-t', $Duration,
  '-vf', $vf,
  '-c:v','libx264','-preset','veryfast','-crf','23',
  '-c:a','aac','-b:a','160k',
  '-movflags','+faststart',
  $Output
)

Write-Host "Gerando clipe TikTok..." -ForegroundColor Cyan
Write-Host "Entrada: $VideoPath"
Write-Host "Início: $Start | Duração: $Duration | Fit: $Fit"
Write-Host "Saída: $Output"

& $ffmpeg @args
if ($LASTEXITCODE -ne 0) { throw "FFmpeg falhou (exit code $LASTEXITCODE)." }

Write-Host "Clipe salvo em: $Output" -ForegroundColor Green
