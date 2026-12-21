param(
  [Parameter(Mandatory=$true)][string]$VideoPath,
  [int]$ClipSeconds = 20,
  [int]$MaxClips = 0,
  [string]$OutputDir = ".\apps\tiktok-clipper\exports",
  [ValidateSet('pad','crop')]
  [string]$Fit = 'pad',
  [int]$Width = 1080,
  [int]$Height = 1920
)

$ErrorActionPreference = 'Stop'

function Resolve-Ffmpeg {
  $cmd = Get-Command ffmpeg -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $winget = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffmpeg.exe'
  if (Test-Path $winget) { return $winget }
  throw "ffmpeg não encontrado. Instale o FFmpeg ou reabra o terminal."
}
function Resolve-Ffprobe {
  $cmd = Get-Command ffprobe -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $winget = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffprobe.exe'
  if (Test-Path $winget) { return $winget }
  # fallback: try ffmpeg dir
  $ff = Resolve-Ffmpeg
  $p = Join-Path (Split-Path -Parent $ff) 'ffprobe.exe'
  if (Test-Path $p) { return $p }
  throw "ffprobe não encontrado."
}

if (-not (Test-Path $VideoPath)) { throw "Arquivo de entrada não encontrado: $VideoPath" }
if ($ClipSeconds -le 0) { throw "ClipSeconds deve ser > 0" }
if (-not (Test-Path $OutputDir)) { New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null }

$ffprobe = Resolve-Ffprobe
$ffmpeg = Resolve-Ffmpeg

$durRaw = & $ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$VideoPath"
if ($LASTEXITCODE -ne 0) { throw "ffprobe falhou ao ler duração." }
$total = [double]::Parse($durRaw, [System.Globalization.CultureInfo]::InvariantCulture)

$base = [System.IO.Path]::GetFileNameWithoutExtension($VideoPath)
$start = 0.0
$i = 1

while ($start -lt $total) {
  if ($MaxClips -gt 0 -and $i -gt $MaxClips) { break }
  $remaining = $total - $start
  $len = [Math]::Min($ClipSeconds, $remaining)
  if ($len -lt 1) { break }

  $out = Join-Path $OutputDir ("{0}-clip-{1:D2}.mp4" -f $base, $i)
  $startTs = [TimeSpan]::FromSeconds($start).ToString("hh\:mm\:ss")
  $durTs = [TimeSpan]::FromSeconds($len).ToString("hh\:mm\:ss")

  if ($Fit -eq 'crop') {
    $vf = "scale=${Width}:${Height}:force_original_aspect_ratio=increase,crop=${Width}:${Height},setsar=1"
  } else {
    $vf = "scale=${Width}:${Height}:force_original_aspect_ratio=decrease,pad=${Width}:${Height}:(ow-iw)/2:(oh-ih)/2:black,setsar=1"
  }

  $args = @('-y','-ss',$startTs,'-i',$VideoPath,'-t',$durTs,'-vf',$vf,'-c:v','libx264','-preset','veryfast','-crf','23','-c:a','aac','-b:a','160k','-movflags','+faststart',$out)
  Write-Host "Gerando $out ($startTs / $durTs)" -ForegroundColor Cyan
  & $ffmpeg @args
  if ($LASTEXITCODE -ne 0) { throw "FFmpeg falhou no clipe $i (exit code $LASTEXITCODE)." }

  $start += $ClipSeconds
  $i++
}

Write-Host "Clipes gerados em: $OutputDir" -ForegroundColor Green
