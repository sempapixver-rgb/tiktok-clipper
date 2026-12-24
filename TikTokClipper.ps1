param()

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

function Banner {
  Clear-Host
  Write-Host "=============================================" -ForegroundColor Magenta
  Write-Host "   TikTok Clipper - App Local (Auto)         " -ForegroundColor White
  Write-Host "   Conteúdo próprio/autorizado apenas        " -ForegroundColor DarkYellow
  Write-Host "=============================================" -ForegroundColor Magenta
  Write-Host ""
}

function Pause-Enter { Write-Host ""; Read-Host "Pressione Enter para continuar" | Out-Null }

function Start-TikTokWindow {
  param(
    [Parameter(Mandatory=$true)][string]$Url,
    [Parameter(Mandatory=$true)][string]$Title
  )
  $script = Join-Path $root 'Login-TikTok.ps1'
  $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $navFile = Join-Path $root 'app-navigate.txt'
  $appAberto = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -match '-File\s+"?[^"]*Login-TikTok\.ps1' }).Count -gt 0
  if ($appAberto) {
    [System.IO.File]::WriteAllText($navFile, $Url, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "[$Title] Abrindo na janela do app ja logada (sem outra aba de login)." -ForegroundColor Cyan
  } else {
    $arg = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Url "{1}"' -f $script, $Url
    Start-Process $ps -ArgumentList $arg
    Write-Host "[$Title] Janela aberta na sessao ja logada do app." -ForegroundColor Cyan
  }
  Write-Host "Use a barra do topo: Voltar, Avancar, Painel, Menu do App." -ForegroundColor DarkGray
}

function Open-TikTokLogin {
  Banner
  Start-TikTokWindow -Url "https://www.tiktok.com/login?lang=pt-BR" -Title "Login TikTok"
  Write-Host "URL oficial: https://www.tiktok.com/login?lang=pt-BR" -ForegroundColor Yellow
  Write-Host "Digite seus dados somente na pagina oficial tiktok.com. O app nao pede sua senha." -ForegroundColor DarkGray
  Pause-Enter
}

function Open-TikTokDevelopers {
  Banner
  Start-TikTokWindow -Url "https://developers.tiktok.com/login" -Title "TikTok for Developers"
  Write-Host "URL oficial: https://developers.tiktok.com/login" -ForegroundColor Yellow
  Pause-Enter
}

function Agent-Recorder {
  Banner
  Write-Host "[Agente Gravador] Vou configurar a gravação do seu app." -ForegroundColor Cyan
  $mode = Read-Host "Modo (desktop/window/region) [desktop]"
  if (-not $mode) { $mode = 'desktop' }
  $name = Read-Host "Nome do projeto [meu-app]"; if (-not $name) { $name = 'meu-app' }
  $dur = Read-Host "Duração em segundos (0 = parar com tecla q) [30]"; if (-not $dur) { $dur = '30' }
  $wt = ""
  $x=0;$y=0;$cw=1080;$ch=1920
  if ($mode -eq 'window') { $wt = Read-Host "Título exato da janela" }
  if ($mode -eq 'region') {
    $x = [int](Read-Host "X [0]")
    $y = [int](Read-Host "Y [0]")
    $cw = [int](Read-Host "Largura [720]")
    $ch = [int](Read-Host "Altura [1280]")
  }
  $out = Join-Path $root ("recordings\{0}-{1}.mp4" -f $name, (Get-Date -Format 'yyyyMMdd-HHmmss'))
  & (Join-Path $root 'record.ps1') -Mode $mode -WindowTitle $wt -Duration ([int]$dur) -Output $out -X $x -Y $y -Width $cw -Height $ch
  Write-Host "Arquivo: $out" -ForegroundColor Green
  Pause-Enter
}

function Agent-Cuts {
  Banner
  Write-Host "[Agente de Cortes] Vou gerar clipes no formato TikTok (9:16)." -ForegroundColor Cyan
  $videoPathInput = Read-Host "Caminho do vídeo de entrada"
  if (-not $videoPathInput) { Write-Host "Entrada vazia."; Pause-Enter; return }
  $clipSeconds = Read-Host "Duração de cada clipe (s) [20]"; if (-not $clipSeconds) { $clipSeconds = '20' }
  $max = Read-Host "Máx. clipes (0=todos) [0]"; if (-not $max) { $max = '0' }
  $fit = Read-Host "Fit (pad/crop) [pad]"; if (-not $fit) { $fit = 'pad' }
  $name = Read-Host "Nome do projeto [cortes]"; if (-not $name) { $name = 'cortes' }
  $outDir = Join-Path $root ("exports\{0}-{1}" -f $name, (Get-Date -Format 'yyyyMMdd-HHmmss'))
  New-Item -ItemType Directory -Force -Path $outDir | Out-Null
  & (Join-Path $root 'make-clips.ps1') -VideoPath $videoPathInput -ClipSeconds ([int]$clipSeconds) -MaxClips ([int]$max) -OutputDir $outDir -Fit $fit
  # publish pack
  "Escreva aqui a legenda do TikTok." | Set-Content -Encoding UTF8 (Join-Path $outDir 'caption.txt')
  "#tiktok #video #cortes" | Set-Content -Encoding UTF8 (Join-Path $outDir 'hashtags.txt')
  @{ name=$name; createdAt=(Get-Date).ToString('s'); source=$videoPathInput; clips=@(Get-ChildItem $outDir -Filter *.mp4 | Select-Object -ExpandProperty Name); status='ready_for_manual_publish' } | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 (Join-Path $outDir 'project.json')
  Write-Host "Projeto pronto: $outDir" -ForegroundColor Green
  Pause-Enter
}

function Agent-Auto {
  Banner
  Write-Host "[Agente Automático] Gravar + cortar + pacote de publicação." -ForegroundColor Cyan
  $name = Read-Host "Nome do projeto [meu-app]"; if (-not $name) { $name='meu-app' }
  $mode = Read-Host "Modo gravação (desktop/window/region/none) [desktop]"; if (-not $mode) { $mode='desktop' }
  $videoPathInput = ""
  if ($mode -eq 'none') { $videoPathInput = Read-Host "Caminho do vídeo existente" }
  $wt = ""; if ($mode -eq 'window') { $wt = Read-Host "Título exato da janela" }
  $dur = Read-Host "Duração da gravação (s, 0=manual) [30]"; if (-not $dur) { $dur='30' }
  $clipSeconds = Read-Host "Duração por clipe (s) [20]"; if (-not $clipSeconds) { $clipSeconds='20' }
  $max = Read-Host "Máx. clipes (0=todos) [0]"; if (-not $max) { $max='0' }
  $fit = Read-Host "Fit (pad/crop) [pad]"; if (-not $fit) { $fit='pad' }
  $text = Read-Host "Texto no primeiro clipe (opcional)"
  $args = @{ Name=$name; RecordMode=$mode; RecordDuration=[int]$dur; ClipSeconds=[int]$clipSeconds; MaxClips=[int]$max; Fit=$fit }
  if ($videoPathInput) { $args.VideoPath = $videoPathInput }
  if ($wt) { $args.WindowTitle = $wt }
  if ($text) { $args.Text = $text }
  & (Join-Path $root 'auto.ps1') @args
  Pause-Enter
}

function Agent-Publish {
  Banner
  $cfg = Get-Content (Join-Path $root 'config.json') -Raw | ConvertFrom-Json
  Write-Host "[Agente de Publicação] Envio automatico pela API oficial do TikTok." -ForegroundColor Cyan
  Write-Host "Publicação automatica: $(if($cfg.publish.enabled){'ATIVADA'}else{'DESATIVADA (opcao 9)'})" -ForegroundColor Yellow
  Write-Host "Privacidade atual: $($cfg.publish.privacyLevel)" -ForegroundColor DarkGray
  $tokenPath = Join-Path $root '.tiktok_token'
  if (-not $env:TIKTOK_ACCESS_TOKEN -and -not (Test-Path $tokenPath)) {
    Write-Host "Token AUSENTE. Configure na opcao 11 antes de publicar." -ForegroundColor Red
  }
  $dir = Read-Host "Pasta do projeto exportado (Enter para o mais recente em exports)"
  if (-not $dir) {
    $latest = Get-ChildItem (Join-Path $root 'exports') -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $dir = if ($latest) { $latest.FullName } else { Join-Path $root 'exports' }
  }
  if (-not (Test-Path $dir)) { Write-Host "Pasta não encontrada: $dir" -ForegroundColor Red; Pause-Enter; return }
  $send = Read-Host "Publicar os clipes desta pasta agora? (s/n) [s]"; if (-not $send) { $send='s' }
  if ($send -eq 's') {
    & (Join-Path $root 'publish.ps1') -ProjectDir $dir -Force
  } else {
    Start-Process $dir
    $open = Read-Host "Abrir TikTok Upload DENTRO do app? (s/n) [s]"; if (-not $open) { $open='s' }
    if ($open -eq 's') { Start-TikTokWindow -Url "https://www.tiktok.com/upload?lang=pt-BR" -Title "Upload TikTok" }
  }
  Pause-Enter
}

function Set-PublishAuto {
  Banner
  & (Join-Path $root 'set-publish.ps1') -Action toggle | Out-Host
  Pause-Enter
}

function Set-PublishToken {
  Banner
  Write-Host "[Token da API] Necessario para os agentes publicarem sozinhos." -ForegroundColor Cyan
  Write-Host "1) Abra TikTok for Developers (opcao 7), crie um app e autorize os escopos" -ForegroundColor DarkGray
  Write-Host "   video.publish (direct) ou video.upload (draft)." -ForegroundColor DarkGray
  Write-Host "2) Gere o access token do proprio criador e cole abaixo." -ForegroundColor DarkGray
  & (Join-Path $root 'set-token.ps1')
  Pause-Enter
}

function Set-PublishPrivacy {
  Banner
  $configPath = Join-Path $root 'config.json'
  $cfg = Get-Content $configPath -Raw | ConvertFrom-Json
  Write-Host "Privacidade atual: $($cfg.publish.privacyLevel)" -ForegroundColor Cyan
  Write-Host "1) SELF_ONLY (apenas voce - recomendado para testar)" -ForegroundColor White
  Write-Host "2) PUBLIC_TO_EVERYONE (publico)" -ForegroundColor White
  Write-Host "3) FOLLOWERS_ONLY (seguidores)" -ForegroundColor White
  Write-Host "4) MUTUAL_FOLLOW_FRIENDS (amigos em comum)" -ForegroundColor White
  $opt = Read-Host "Escolha"
  $map = @{ '1'='SELF_ONLY'; '2'='PUBLIC_TO_EVERYONE'; '3'='FOLLOWERS_ONLY'; '4'='MUTUAL_FOLLOW_FRIENDS' }
  if ($map.ContainsKey($opt)) {
    $cfg.publish.privacyLevel = $map[$opt]
    [System.IO.File]::WriteAllText($configPath, ($cfg | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "Privacidade definida para $($map[$opt])." -ForegroundColor Green
  }
  Pause-Enter
}

function Watch-Folder {
  Banner
  Write-Host '[Modo automatico] Vou vigiar a pasta e processar cada video novo sozinho.' -ForegroundColor Cyan
  & (Join-Path $root 'watch-folder.ps1')
  Pause-Enter
}

while ($true) {
  Banner
  Write-Host "1) Agente Automático (gravar + cortar + pacote)" -ForegroundColor White
  Write-Host "2) Agente Gravador (gravar tela/janela/região)" -ForegroundColor White
  Write-Host "3) Agente de Cortes (gerar clipes 9:16)" -ForegroundColor White
  Write-Host "4) Agente de Publicação (abrir pasta/TikTok upload)" -ForegroundColor White
  Write-Host "5) Abrir painel web local (app.html)" -ForegroundColor White
  Write-Host "6) Abrir TikTok na janela ja logada (sem novo login)" -ForegroundColor White
  Write-Host "7) Abrir TikTok for Developers (token/API)" -ForegroundColor White
  Write-Host "8) Carregar videos da pasta 'Videos TikTok' (area de trabalho)" -ForegroundColor White
  Write-Host "9) Publicacao automatica: ATIVAR/DESATIVAR" -ForegroundColor White
  Write-Host "10) Modo automatico: vigiar pasta e processar tudo sozinho" -ForegroundColor White
  Write-Host "11) Configurar token de publicacao (API oficial)" -ForegroundColor White
  Write-Host "12) Privacidade das publicacoes (SELF_ONLY / publico)" -ForegroundColor White
  Write-Host "0) Sair" -ForegroundColor DarkGray
  Write-Host ""
  $choice = Read-Host "Escolha"
  switch ($choice) {
    '1' { Agent-Auto }
    '2' { Agent-Recorder }
    '3' { Agent-Cuts }
    '4' { Agent-Publish }
    '5' { & (Join-Path $root 'run-app.ps1') }
    '6' { Open-TikTokLogin }
    '7' { Open-TikTokDevelopers }
    '8' { & (Join-Path $root 'load-desktop-videos.ps1') }
    '9' { Set-PublishAuto }
    '10' { Watch-Folder }
    '11' { Set-PublishToken }
    '12' { Set-PublishPrivacy }
    '0' { break }
    default { }
  }
}
