param(
  [string]$VideoPath = "",
  [string]$Name = "video",
  [ValidateSet('both','smart','parts')]
  [string]$Mode = 'both',
  [int]$ClipSeconds = 20,
  [int]$MaxClips = 0,
  [ValidateSet('pad','crop')]
  [string]$Fit = 'pad',
  [string]$SourceLang = 'auto',
  [string]$SubtitleLangs = 'pt,en,es',
  [string]$BurnLang = 'pt',
  [switch]$NoSubtitles,
  [switch]$NoBurn,
  [switch]$NoNarration,
  [switch]$Publish
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$config = Get-Content (Join-Path $root 'config.json') -Raw | ConvertFrom-Json

function Resolve-Ffmpeg {
  $cmd = Get-Command ffmpeg -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $winget = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffmpeg.exe'
  if (Test-Path $winget) { return $winget }
  return $null
}

function Open-TikTokUploadWindow {
  $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $login = Join-Path $root 'Login-TikTok.ps1'
  $arg = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Url "https://www.tiktok.com/upload?lang=pt-BR"' -f $login
  Start-Process $ps -ArgumentList $arg | Out-Null
  Write-Host '[TikTok] Janela de Upload aberta DENTRO do app.' -ForegroundColor Cyan
}

if (-not $VideoPath) { $VideoPath = Read-Host "Caminho do video" }
$VideoPath = $VideoPath.Trim('"')
if (-not (Test-Path $VideoPath)) { throw "Video nao encontrado: $VideoPath" }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$projectDir = Join-Path $root ("exports\{0}-{1}" -f $Name,$stamp)
New-Item -ItemType Directory -Force -Path $projectDir | Out-Null
. (Join-Path $root 'resolve-python.ps1')
$python = Resolve-PythonExe

Write-Host "=== ETAPA 1/5: Cortes inteligentes + continuacoes ===" -ForegroundColor Cyan
& $python (Join-Path $root 'tools_smart_clips.py') --input $VideoPath --outdir $projectDir --clip-seconds $ClipSeconds --max-clips $MaxClips --mode $Mode --fit $Fit --width ([int]$config.width) --height ([int]$config.height) --source-lang $SourceLang
if ($LASTEXITCODE -ne 0) { throw "Falha ao gerar cortes inteligentes." }

if (-not $NoSubtitles) {
  Write-Host "=== ETAPA 2/5: Legendas/traducoes/hashtags (automatico) ===" -ForegroundColor Cyan
  $capArgs = @((Join-Path $root 'tools_make_pack.py'),'--project-dir',$projectDir,'--source-lang',$SourceLang,'--targets',$SubtitleLangs,'--model','small','--burn-lang',$BurnLang,'--keywords',$config.defaultKeywords)
  if ($NoBurn) { $capArgs += '--no-burn' }
  & $python @capArgs
  if ($LASTEXITCODE -ne 0) { Write-Host "Aviso: legendas falharam. Rode setup.bat e tente de novo." -ForegroundColor Yellow }
} else {
  Write-Host "=== ETAPA 2/5: Legendas (pulado) ===" -ForegroundColor DarkGray
}

# Entendimento detalhado do video (Agente Narrador): frames timestampados +
# transcricao completa -> understanding.md + narration.md (roteiro detalhado).
$understandingOk = $false
if ($config.narration -and $config.narration.enabled -and -not $NoNarration) {
  $understandTool = Join-Path $root 'tools_understand_video.py'
  if (Test-Path $understandTool) {
    Write-Host "=== ETAPA 2.5/5: Entendimento do video (frames + transcricao) ===" -ForegroundColor Cyan
    try {
      . (Join-Path $root 'resolve-python.ps1')
      $pyU = Resolve-PythonExe
      & $pyU $understandTool --video $VideoPath --out-dir $projectDir 2>&1 | ForEach-Object { Write-Host $_ }
      $understandingOk = (Test-Path (Join-Path $projectDir 'narration.md'))
      if ($understandingOk) { Write-Host "Roteiro detalhado gerado: narration.md" -ForegroundColor Green }
    } catch {
      Write-Host "Aviso: entendimento detalhado indisponivel: $($_.Exception.Message)" -ForegroundColor Yellow
    }
  }
}

Write-Host "=== ETAPA 3/5: Titulo + #hashtags automaticas ===" -ForegroundColor Cyan
$manifestPath = Join-Path $projectDir 'subtitles-manifest.json'
$caption = "Novo video com cortes inteligentes #fyp #viral #tiktok"
if (Test-Path $manifestPath) {
  try {
    $m = Get-Content $manifestPath -Raw | ConvertFrom-Json
    $first = $m.clips | Where-Object { $_.caption_files } | Select-Object -First 1
    if ($first) {
      $prop = $null
      foreach($p in $first.caption_files.PSObject.Properties){ if($p.Name -eq $BurnLang){$prop=$p;break} }
      if(-not $prop){ $prop = $first.caption_files.PSObject.Properties | Select-Object -First 1 }
      if($prop){ $p=Join-Path $projectDir $prop.Value; if(Test-Path $p){ $caption=(Get-Content $p -Raw).Trim() } }
    }
  } catch {}
}
if ($caption -notmatch '#') { $caption = $caption.Trim() + "`n`n#fyp #viral #tiktok #app" }
$caption | Set-Content -Encoding UTF8 (Join-Path $projectDir 'caption.txt')
$tags = ($caption | Select-String -Pattern '#\w+' -AllMatches).Matches.Value | Select-Object -Unique
if ($tags) { ($tags -join ' ') | Set-Content -Encoding UTF8 (Join-Path $projectDir 'hashtags.txt') } else { "#fyp #viral #tiktok" | Set-Content -Encoding UTF8 (Join-Path $projectDir 'hashtags.txt') }

# Narração neural natural (voz feminina), opcional.
$narrationFile = $null
if ($config.narration -and $config.narration.enabled -and -not $NoNarration) {
  Write-Host "=== ETAPA 3.5/5: Narração neural (voz feminina) ===" -ForegroundColor Cyan
  $narPath = Join-Path $projectDir 'narration.mp3'
  $lang = if ($config.narration.language) { [string]$config.narration.language } else { 'pt-BR' }
  $voice = if ($config.narration.voice) { [string]$config.narration.voice } else { 'pt-BR-FranciscaNeural' }
  & (Join-Path $root 'narrate.ps1') -TextFile (Join-Path $projectDir 'caption.txt') -OutputAudio $narPath -Voice $voice -Language $lang
  if (Test-Path $narPath) { $narrationFile = $narPath } else { Write-Host 'Aviso: narração não gerada nesta execução.' -ForegroundColor Yellow }
}

Write-Host "=== ETAPA 4/5: Projeto final ===" -ForegroundColor Cyan
$finalClips = @(Get-ChildItem $projectDir -Filter '*.mp4' | Where-Object { $_.Name -notlike '_tmp_*' } | Sort-Object Name | Select-Object -ExpandProperty Name)
$burned = @(Get-ChildItem $projectDir -Filter '*.sub.*.mp4' | Sort-Object Name | Select-Object -ExpandProperty Name)
$targets = if($burned.Count -gt 0){ $burned } else { @($finalClips | Where-Object { $_ -notmatch '\.sub\.' }) }

if ($narrationFile) {
  $ffmpeg = Resolve-Ffmpeg
  $vol = if ($config.narration.volume) { [string]$config.narration.volume } else { '0.35' }
  $mixed = @()
  foreach ($clipName in @($targets)) {
    $clipPath = Join-Path $projectDir $clipName
    $mixedName = [System.IO.Path]::GetFileNameWithoutExtension($clipName) + '-nar.mp4'
    $mixedPath = Join-Path $projectDir $mixedName
    if ($ffmpeg) {
      $filter = "[1:a]volume={0}[n];[0:a][n]amix=inputs=2:duration=first[a]" -f $vol
      # FFmpeg escreve info no stderr; com ErrorActionPreference=Stop o PS lanca excecao.
      $oldEap = $ErrorActionPreference
      $ErrorActionPreference = 'Continue'
      & $ffmpeg -y -i $clipPath -i $narrationFile -filter_complex $filter -map '0:v' -map '[a]' -c:v copy -c:a aac -shortest $mixedPath 2>&1 | Out-Null
      $ErrorActionPreference = $oldEap
    }
    if ($ffmpeg -and $LASTEXITCODE -eq 0 -and (Test-Path $mixedPath)) { $mixed += $mixedName } else { $mixed += $clipName }
  }
  $targets = @($mixed)
  Write-Host "Narração misturada em $($targets.Count) clipe(s)." -ForegroundColor Green
}

$meta = [ordered]@{
  name=$Name; createdAt=(Get-Date).ToString('s'); source=$VideoPath; mode=$Mode; clipSeconds=$ClipSeconds
  format='1080x1920'; sourceLanguage=$SourceLang; subtitleLanguages=@($SubtitleLangs.Split(',')|%{$_.Trim()}|?{$_}); burnedSubtitleLanguage=$BurnLang
  narrationFile=if($narrationFile){[System.IO.Path]::GetFileName($narrationFile)}else{$null}; narrationVoice=if($config.narration){$config.narration.voice}else{$null}; narrationVolume=if($config.narration){$config.narration.volume}else{$null}; narrationScript=if($understandingOk){'narration.md'}else{$null}; understandingFile=if($understandingOk){'understanding.md'}else{$null}
  clips=$finalClips; publishTargets=$targets; captionFile='caption.txt'; hashtagsFile='hashtags.txt'
  plan='clips-plan.json'; subtitlesManifest=if(Test-Path $manifestPath){'subtitles-manifest.json'}else{$null}
  status='ready'; note='Conteudo proprio/autorizado. Publique com sua autorizacao.'
}
$meta | ConvertTo-Json -Depth 8 | Set-Content -Encoding UTF8 (Join-Path $projectDir 'project.json')

$didPublish=$false
if($Publish -or $config.publish.enabled){
  Write-Host "=== ETAPA 5/5: Publicando no TikTok (autorizado) ===" -ForegroundColor Cyan
  & (Join-Path $root 'publish.ps1') -ProjectDir $projectDir
  if($LASTEXITCODE -eq 0){ $didPublish=$true }
} else {
  Write-Host "=== ETAPA 5/5: Publicacao automatica DESATIVADA (menu opcao 9 para ativar) ===" -ForegroundColor DarkGray
  if($config.publish.openUploadPage){ Open-TikTokUploadWindow }
}

Write-Host ""
Write-Host "PRONTO: $projectDir" -ForegroundColor Green
Write-Host "Clipes prontos:" -ForegroundColor Green
$targets | % { Write-Host "  - $_" }
Write-Host "Legenda + #hashtags: caption.txt" -ForegroundColor Green
if($narrationFile){ Write-Host "Narração: $([System.IO.Path]::GetFileName($narrationFile))" -ForegroundColor Green }
if(-not $didPublish){ Write-Host "Publicação automática: desativada ou sem token. Use a janela do TikTok dentro do app." -ForegroundColor Yellow }
