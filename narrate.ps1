param(
  [Parameter(Mandatory=$true)][string]$TextFile,
  [string]$OutputAudio = "",
  [string]$Voice = "pt-BR-FranciscaNeural",
  [string]$Language = "pt-BR",
  [switch]$ForceSapi
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path

# Prioriza o roteiro detalhado do Agente Narrador quando existir.
$narrationScript = Join-Path (Split-Path -Parent $TextFile) 'narration.md'
if (-not $ForceSapi -and (Test-Path $narrationScript)) {
  $TextFile = $narrationScript
}
if (-not (Test-Path $TextFile)) { throw "Arquivo de texto nao encontrado: $TextFile" }
if (-not $OutputAudio) { $OutputAudio = Join-Path (Split-Path -Parent $TextFile) 'narration.mp3' }

if (-not $ForceSapi) {
  try {
    . (Join-Path $root 'resolve-python.ps1')
    $python = Resolve-PythonExe
    $tool = Join-Path $root 'tools_edge_tts.py'
    if (Test-Path $tool) {
      Write-Host "[Narracao] Voz neural: $Voice" -ForegroundColor DarkGray
      $out = & $python $tool --text-file $TextFile --voice $Voice --out $OutputAudio 2>&1
      $out | ForEach-Object { Write-Host $_ }
      if ($LASTEXITCODE -eq 0 -and (Test-Path $OutputAudio)) {
        Write-Host "[Narracao] Audio natural gerado: $OutputAudio" -ForegroundColor Green
        exit 0
      }
    }
  } catch {
    Write-Host "[Narracao] edge-tts indisponivel: $($_.Exception.Message)" -ForegroundColor Yellow
  }
}

# Fallback offline: voz feminina instalada no Windows (SAPI).
try {
  Add-Type -AssemblyName System.Speech -ErrorAction Stop
  $synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
  $text = Get-Content $TextFile -Raw
  $text = [regex]::Replace($text, '(?m)^\s*#.*$', '')
  $text = [regex]::Replace($text, '(?m)^\s*\[[^\]]*\]\s*$', '')
  $text = [regex]::Replace($text, '(?m)^\s*V[ií]deo:.*$', '')
  $text = [regex]::Replace($text, '#\w+', '')
  $text = [regex]::Replace($text, '\s+', ' ').Trim()
  if (-not $text) { $text = 'Video cortado para o TikTok.' }

  $voices = @($synth.GetInstalledVoices() | ForEach-Object { $_.VoiceInfo })
  $prefix = ($Language -split '-')[0].ToLowerInvariant()
  $voiceInfo = $voices | Where-Object {
    $_.Culture.Name.ToLowerInvariant().StartsWith($prefix) -and
    $_.Gender -eq [System.Speech.Synthesis.VoiceGender]::Female
  } | Select-Object -First 1
  if (-not $voiceInfo) {
    $voiceInfo = $voices | Where-Object { $_.Gender -eq [System.Speech.Synthesis.VoiceGender]::Female } | Select-Object -First 1
  }
  if ($voiceInfo) {
    $synth.SelectVoice($voiceInfo.Name)
    Write-Host "[Narracao] Voz feminina local: $($voiceInfo.Name)" -ForegroundColor DarkGray
  }

  $wav = [System.IO.Path]::ChangeExtension($OutputAudio, '.wav')
  $dir = Split-Path -Parent $wav
  if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
  $synth.SetOutputToWaveFile($wav)
  $synth.Speak($text)
  $synth.SetOutputToNull()
  $synth.Dispose()
  Write-Host "[Narracao] Audio local gerado: $wav" -ForegroundColor Yellow
  exit 0
} catch {
  Write-Host "[Narracao] Indisponivel: $($_.Exception.Message)" -ForegroundColor Red
  exit 1
}
