param(
  [string]$Folder = "",
  [switch]$OpenFolderOnly
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath = Join-Path $root 'config.json'
$config = if (Test-Path $configPath) { Get-Content $configPath -Raw | ConvertFrom-Json } else { $null }

if (-not $Folder) { if ($config -and $config.videoSourceFolder) { $Folder = $config.videoSourceFolder } }
if (-not $Folder) { $Folder = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Videos TikTok' }
$Folder = $Folder.Trim('"').Trim("'")
if (-not (Test-Path $Folder)) { New-Item -ItemType Directory -Force -Path $Folder | Out-Null }

if ($OpenFolderOnly) { Start-Process $Folder; Write-Host "Pasta aberta: $Folder" -ForegroundColor Green; return }

$exts = @('.mp4', '.mov', '.mkv', '.avi', '.webm', '.m4v', '.m4a')
$videos = @(Get-ChildItem -LiteralPath $Folder -File -ErrorAction SilentlyContinue |
  Where-Object { $exts -contains $_.Extension.ToLowerInvariant() } |
  Sort-Object LastWriteTime -Descending)

Write-Host "=== Videos TikTok na area de trabalho ===" -ForegroundColor Cyan
Write-Host "Pasta: $Folder" -ForegroundColor DarkGray
Write-Host ""

if ($videos.Count -eq 0) {
  Write-Host "Nenhum video encontrado nessa pasta." -ForegroundColor Yellow
  Write-Host "Coloque seus videos em: $Folder" -ForegroundColor Yellow
  Write-Host ""
  $open = Read-Host "Abrir a pasta agora? (s/n) [s]"; if (-not $open) { $open = 's' }
  if ($open -eq 's') { Start-Process $Folder }
  return
}

for ($i = 0; $i -lt $videos.Count; $i++) {
  $v = $videos[$i]
  Write-Host ("[{0}] {1}  ({2:N1} MB)" -f ($i + 1), $v.Name, ($v.Length / 1MB)) -ForegroundColor White
}

Write-Host ""
Write-Host "Digite o numero do video, 't' para TODOS, 'o' para abrir a pasta, ou Enter para cancelar." -ForegroundColor DarkGray
$sel = Read-Host "Escolha"

if ([string]::IsNullOrWhiteSpace($sel)) { return }
if ($sel -eq 'o') { Start-Process $Folder; return }

$chosen = @()
if ($sel -eq 't') {
  $chosen = $videos
} else {
  $idx = 0
  if ([int]::TryParse($sel, [ref]$idx) -and $idx -ge 1 -and $idx -le $videos.Count) {
    $chosen = @($videos[$idx - 1])
  } else {
    Write-Host "Escolha invalida." -ForegroundColor Red
    return
  }
}

$subLangs = if ($config -and $config.subtitleLanguages) { ($config.subtitleLanguages -join ',') } else { 'pt,en,es' }
$burnLang = if ($config -and $config.burnSubtitles) { $config.subtitleBurnLanguage } else { 'pt' }
if (-not $burnLang) { $burnLang = 'pt' }
$fit = if ($config -and $config.fit) { $config.fit } else { 'pad' }
$clipSeconds = if ($config -and $config.clipSeconds) { [int]$config.clipSeconds } else { 20 }

foreach ($v in $chosen) {
  $name = [System.IO.Path]::GetFileNameWithoutExtension($v.Name)
  $name = ($name -replace '[^a-zA-Z0-9_-]', '-').Trim('-')
  if (-not $name) { $name = 'video' }
  Write-Host ""
  Write-Host "Processando: $($v.Name)" -ForegroundColor Cyan
  & (Join-Path $root 'one-click.ps1') -VideoPath $v.FullName -Name $name -Mode both -ClipSeconds $clipSeconds -Fit $fit -SubtitleLangs $subLangs -BurnLang $burnLang
  if ($LASTEXITCODE -ne 0) { Write-Host "Aviso: falha ao processar $($v.Name)" -ForegroundColor Yellow }
}

Write-Host ""
Write-Host "Concluido. Resultados em: apps\tiktok-clipper\exports" -ForegroundColor Green
