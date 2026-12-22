param(
  [int]$PollSeconds = 0,
  [switch]$Once
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath = Join-Path $root 'config.json'
$config = Get-Content $configPath -Raw | ConvertFrom-Json
$folder = $config.videoSourceFolder
if (-not $folder) { $folder = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Videos TikTok' }
$folder = $folder.Trim('"').Trim("'")
if (-not (Test-Path $folder)) { New-Item -ItemType Directory -Force -Path $folder | Out-Null }
if ($PollSeconds -le 0) { $PollSeconds = 15; if ($config.watch -and $config.watch.pollSeconds) { $PollSeconds = [int]$config.watch.pollSeconds } }

$statePath = Join-Path $root 'watch-processed.json'
$processed = @()
if (Test-Path $statePath) {
  try { $processed = @(Get-Content $statePath -Raw | ConvertFrom-Json | ForEach-Object { [string]$_ }) } catch { $processed = @() }
}

$exts = @('.mp4', '.mov', '.mkv', '.avi', '.webm', '.m4v', '.m4a')
$subLangs = if ($config.subtitleLanguages) { ($config.subtitleLanguages -join ',') } else { 'pt,en,es' }
$burnLang = if ($config.burnSubtitles) { $config.subtitleBurnLanguage } else { 'pt' }
if (-not $burnLang) { $burnLang = 'pt' }
$fit = if ($config.fit) { $config.fit } else { 'pad' }
$clipSeconds = if ($config.clipSeconds) { [int]$config.clipSeconds } else { 20 }
function Get-AutoPublish {
  # Rele o config a cada ciclo: ativar/desativar no menu tem efeito imediato.
  try {
    $c = Get-Content $configPath -Raw | ConvertFrom-Json
    return [bool]($c.publish -and $c.publish.enabled)
  } catch { return $false }
}

function Save-State {
  $arr = @($processed | Where-Object { $_ } | Select-Object -Unique)
  $json = $arr | ConvertTo-Json -Depth 4
  [System.IO.File]::WriteAllText($statePath, $json, (New-Object System.Text.UTF8Encoding($false)))
}

Write-Host "=== Modo automatico: vigilando '$folder' ===" -ForegroundColor Cyan
Write-Host "Cada video novo: cortes -> legendas -> narração -> titulo/hashtags -> publicação." -ForegroundColor DarkGray
Write-Host "Publicação automatica: $(if(Get-AutoPublish){'ATIVADA'}else{'desativada (use o menu, opcao 9)'})" -ForegroundColor DarkGray
Write-Host "Intervalo: $PollSeconds s. Ctrl+C para parar." -ForegroundColor DarkGray

while ($true) {
  $autoPublish = Get-AutoPublish
  $videos = @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue |
    Where-Object { $exts -contains $_.Extension.ToLowerInvariant() } |
    Sort-Object LastWriteTime -Descending)

  foreach ($v in $videos) {
    $key = "$($v.Name)|$($v.Length)|$($v.LastWriteTime.Ticks)"
    if ($processed -contains $key) { continue }

    # Espera o arquivo terminar de copiar antes de processar.
    $size1 = $v.Length
    Start-Sleep -Seconds 2
    $check = Get-Item -LiteralPath $v.FullName -ErrorAction SilentlyContinue
    if (-not $check -or $check.Length -ne $size1) { continue }

    $name = [System.IO.Path]::GetFileNameWithoutExtension($v.Name)
    $name = ($name -replace '[^a-zA-Z0-9_-]', '-').Trim('-')
    if (-not $name) { $name = 'video' }

    Write-Host ""
    Write-Host "[Agente] Novo video: $($v.Name)" -ForegroundColor Cyan
    $params = @('-VideoPath', $v.FullName, '-Name', $name, '-Mode', 'both', '-ClipSeconds', $clipSeconds, '-Fit', $fit, '-SubtitleLangs', $subLangs, '-BurnLang', $burnLang)
    if ($autoPublish) { $params += '-Publish' }
    & (Join-Path $root 'one-click.ps1') @params

    $processed += $key
    Save-State
    Write-Host "[Agente] Concluido: $($v.Name)" -ForegroundColor Green
  }

  if ($Once) { break }
  Start-Sleep -Seconds $PollSeconds
}
