param(
  [Parameter(Mandatory=$true)][string]$ProjectDir
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$config = Get-Content (Join-Path $root 'config.json') -Raw | ConvertFrom-Json
if (-not $config.publish.enabled) {
  Write-Host '[Publicação] Desativada no config.json (publish.enabled=false).' -ForegroundColor Yellow
  exit 0
}
if ($config.publish.requireConfirmation) {
  $confirm = Read-Host 'Confirma publicação automática no TikTok com sua autorização? (digite SIM)'
  if ($confirm -ne 'SIM') { Write-Host 'Publicação cancelada.' -ForegroundColor Yellow; exit 0 }
}
. (Join-Path $root 'resolve-python.ps1')
$python = Resolve-PythonExe
$metaPath = Join-Path $ProjectDir 'project.json'
if (-not (Test-Path $metaPath)) { throw 'project.json não encontrado.' }
$meta = Get-Content $metaPath -Raw | ConvertFrom-Json
$clips = @()
if ($meta.publishTargets -and @($meta.publishTargets).Count -gt 0) { $clips = @($meta.publishTargets) } else { $clips = @($meta.clips) }
if ($clips.Count -eq 0) { throw 'Nenhum clipe no projeto.' }
$caption = ''
if (Test-Path (Join-Path $ProjectDir 'caption.txt')) { $caption = Get-Content (Join-Path $ProjectDir 'caption.txt') -Raw }
if (Test-Path (Join-Path $ProjectDir 'hashtags.txt')) { $caption = ($caption.Trim() + "
" + (Get-Content (Join-Path $ProjectDir 'hashtags.txt') -Raw).Trim()).Trim() }
$results = @()
foreach ($clip in $clips) {
  $clipPath = Join-Path $ProjectDir $clip
  Write-Host "Publicando: $clip" -ForegroundColor Cyan
  $json = & $python (Join-Path $root 'tools_publish_tiktok.py') --video $clipPath --caption $caption --mode ($config.publish.mode) --privacy-level ($config.publish.privacyLevel) --token-env ($config.publish.accessTokenEnv)
  $results += $json
  Write-Host $json
}
$results | Set-Content -Encoding UTF8 (Join-Path $ProjectDir 'publish-results.jsonl')
Write-Host 'Publicação finalizada (ver publish-results.jsonl).' -ForegroundColor Green
