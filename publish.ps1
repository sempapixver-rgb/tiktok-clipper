param(
  [Parameter(Mandatory=$true)][string]$ProjectDir,
  [switch]$Force
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$config = Get-Content (Join-Path $root 'config.json') -Raw | ConvertFrom-Json
if (-not $config.publish.enabled -and -not $Force) {
  Write-Host '[Publicação] Desativada (publish.enabled=false). Use a opcao 9 do menu para ativar.' -ForegroundColor Yellow
  exit 0
}
if ($config.publish.requireConfirmation -and -not $Force) {
  $confirm = Read-Host 'Confirma publicação automática no TikTok com sua autorização? (digite SIM)'
  if ($confirm -ne 'SIM') { Write-Host 'Publicação cancelada.' -ForegroundColor Yellow; exit 0 }
}
$metaPath = Join-Path $ProjectDir 'project.json'
if (-not (Test-Path $metaPath)) { throw 'project.json não encontrado.' }
$meta = Get-Content $metaPath -Raw -Encoding UTF8 | ConvertFrom-Json
$clips = @()
if ($meta.publishTargets -and @($meta.publishTargets).Count -gt 0) { $clips = @($meta.publishTargets) } else { $clips = @($meta.clips) }
if ($clips.Count -eq 0) { throw 'Nenhum clipe no projeto.' }

$caption = ''
if (Test-Path (Join-Path $ProjectDir 'caption.txt')) { $caption = Get-Content (Join-Path $ProjectDir 'caption.txt') -Raw -Encoding UTF8 }
if (Test-Path (Join-Path $ProjectDir 'hashtags.txt')) {
  $caption = ($caption.Trim() + "`n" + (Get-Content (Join-Path $ProjectDir 'hashtags.txt') -Raw -Encoding UTF8).Trim()).Trim()
}

$provider = if ($config.publish.provider) { $config.publish.provider } else { 'tiktok_web_session' }
$privacy = if ($config.publish.privacyLevel) { $config.publish.privacyLevel } else { 'SELF_ONLY' }

# ---------------------------------------------------------------------------
# Modo SESSAO LOGADA: o agente dentro da janela WebView2 usa a conta ja logada.
# Nao precisa de token da API nem de navegador externo.
# ---------------------------------------------------------------------------
if ($provider -eq 'tiktok_web_session') {
  $queuePath = Join-Path $root 'publish-queue.jsonl'

  # Nao abre outra janela/aba de login: o agente ja roda na janela logada do app.
  $appAberto = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -match '-File\s+"?[^"]*Login-TikTok\.ps1' }).Count -gt 0
  if (-not $appAberto) {
    Write-Host '[Publicação] AVISO: abra o app pelo atalho "TikTok Clipper" da area de trabalho para o agente publicar.' -ForegroundColor Yellow
  }

  $enviados = 0
  foreach ($clip in $clips) {
    $clipPath = Join-Path $ProjectDir $clip
    if (-not (Test-Path $clipPath)) { Write-Host "Clipe ausente: $clip" -ForegroundColor Red; continue }
    $id = ('{0}|{1}' -f $clip, (Get-Item $clipPath).Length)
    $job = [ordered]@{
      id = $id; video = $clipPath; caption = $caption
      privacyLevel = $privacy; projectDir = $ProjectDir; time = (Get-Date).ToString('s')
    }
    $line = $job | ConvertTo-Json -Compress -Depth 6
    [System.IO.File]::AppendAllText($queuePath, $line + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "Na fila do agente: $clip" -ForegroundColor Cyan
    $enviados++
  }
  Write-Host "$enviados clipe(s) enviados ao agente de publicação (conta logada, privacidade $privacy)." -ForegroundColor Green
  Write-Host "Acompanhe em publish-agent.log e publish-results.jsonl." -ForegroundColor DarkGray
  exit 0
}

# ---------------------------------------------------------------------------
# Modo API OFICIAL: exige token com escopo video.publish.
# ---------------------------------------------------------------------------
. (Join-Path $root 'resolve-python.ps1')
$python = Resolve-PythonExe
$tokenFile = Join-Path $root '.tiktok_token'
if ($config.publish.accessTokenFile) {
  $candidate = $config.publish.accessTokenFile
  if (-not [System.IO.Path]::IsPathRooted($candidate)) { $candidate = Join-Path $root $candidate }
  $tokenFile = $candidate
}
$hasToken = [bool]$env:TIKTOK_ACCESS_TOKEN -or (Test-Path $tokenFile)
if (-not $hasToken) {
  $msg = '[Publicação] Token ausente: nenhum clipe foi publicado. Configure na opcao 11 do menu ou no painel web.'
  Write-Host $msg -ForegroundColor Yellow
  @{ ok=$false; step='auth'; error=$msg; clips=$clips.Count; time=(Get-Date).ToString('s') } |
    ConvertTo-Json -Compress | Add-Content -Encoding UTF8 (Join-Path $ProjectDir 'publish-results.jsonl')
  exit 2
}

$results = @()
$mode = if ($config.publish.mode) { $config.publish.mode } else { 'direct' }
$tokenEnv = if ($config.publish.accessTokenEnv) { $config.publish.accessTokenEnv } else { 'TIKTOK_ACCESS_TOKEN' }

foreach ($clip in $clips) {
  $clipPath = Join-Path $ProjectDir $clip
  if (-not (Test-Path $clipPath)) { Write-Host "Clipe ausente: $clip" -ForegroundColor Red; continue }
  Write-Host "Publicando automaticamente: $clip" -ForegroundColor Cyan
  $args = @(
    (Join-Path $root 'tools_publish_tiktok.py'),
    '--video', $clipPath,
    '--caption', $caption,
    '--mode', $mode,
    '--privacy-level', $privacy,
    '--token-env', $tokenEnv,
    '--token-file', $tokenFile
  )
  $json = & $python @args 2>&1
  $line = ($json | Out-String).Trim()
  $ok = $false
  try { $parsed = $line | ConvertFrom-Json; $ok = [bool]$parsed.ok } catch {}
  $entry = [ordered]@{ ok=$ok; clip=$clip; time=(Get-Date).ToString('s'); result=$line }
  $results += $entry
  $entry | ConvertTo-Json -Compress -Depth 6 | Add-Content -Encoding UTF8 (Join-Path $ProjectDir 'publish-results.jsonl')
  Write-Host ($(if($ok){'OK: '}else{'FALHA: '}) + $line) -ForegroundColor $(if($ok){'Green'}else{'Red'})
}

if ($results.Count -gt 0 -and ($results | Where-Object { $_.ok }).Count -eq $results.Count) {
  Write-Host 'Todos os clipes foram publicados pelo agente.' -ForegroundColor Green
  exit 0
}
Write-Host 'Alguns clipes nao foram publicados (veja publish-results.jsonl).' -ForegroundColor Yellow
exit 1
