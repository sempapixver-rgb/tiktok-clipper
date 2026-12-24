param(
  [string]$VideoPath = "",
  [string]$Name = "video",
  [ValidateSet('both','smart','parts')]
  [string]$Mode = 'both',
  [int]$ClipSeconds = 20,
  [int]$MaxClips = 0,
  [ValidateSet('blur','pad','crop')]
  [string]$Fit = '',
  [string]$SourceLang = 'auto',
  [string]$SubtitleLangs = 'pt,en,es',
  [string]$BurnLang = 'pt',
  [switch]$NoSubtitles,
  [switch]$NoBurn,
  [switch]$NoNarration,
  [switch]$Publish,
  [switch]$NoPublish
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$config = Get-Content (Join-Path $root 'config.json') -Raw -Encoding UTF8 | ConvertFrom-Json

function Resolve-Ffmpeg {
  $cmd = Get-Command ffmpeg -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $winget = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffmpeg.exe'
  if (Test-Path $winget) { return $winget }
  return $null
}

function Write-Utf8NoBom {
  param([string]$Path, [string]$Text)
  [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

if (-not $Fit) { $Fit = if ($config.fit) { [string]$config.fit } else { 'blur' } }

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
  $capArgs = @((Join-Path $root 'tools_make_pack.py'),'--project-dir',$projectDir,'--source-lang',$SourceLang,'--targets',$SubtitleLangs,'--model','small','--burn-lang',$BurnLang)
  if ($config.defaultKeywords) { $capArgs += @('--keywords', [string]$config.defaultKeywords) }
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
    $m = Get-Content $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $first = $m.clips | Where-Object { $_.caption_files } | Select-Object -First 1
    if ($first) {
      $prop = $null
      foreach($p in $first.caption_files.PSObject.Properties){ if($p.Name -eq $BurnLang){$prop=$p;break} }
      if(-not $prop){ $prop = $first.caption_files.PSObject.Properties | Select-Object -First 1 }
      if($prop){ $p=Join-Path $projectDir $prop.Value; if(Test-Path $p){ $caption=(Get-Content $p -Raw -Encoding UTF8).Trim() } }
    }
  } catch {}
}
if ($caption -notmatch '#') { $caption = $caption.Trim() + "`n`n#fyp #foryou #viral" }
Write-Utf8NoBom (Join-Path $projectDir 'caption.txt') ($caption.Trim() + "`n")
$tags = ($caption | Select-String -Pattern '#\w+' -AllMatches).Matches.Value | Select-Object -Unique
if ($tags) { Write-Utf8NoBom (Join-Path $projectDir 'hashtags.txt') (($tags -join ' ') + "`n") } else { Write-Utf8NoBom (Join-Path $projectDir 'hashtags.txt') "#fyp #foryou #viral`n" }

# Narração neural natural SINCRONIZADA por cena/trecho (voz feminina).
# Cada fala é gerada e posicionada no timestamp exato do clipe, com ducking do áudio original.
$narrationSync = $false
if ($config.narration -and $config.narration.enabled -and -not $NoNarration) {
  Write-Host "=== ETAPA 3.5/5: Narração neural sincronizada por cena ===" -ForegroundColor Cyan
  $voice = if ($config.narration.voice) { [string]$config.narration.voice } else { 'pt-BR-FranciscaNeural' }
  $origVol = if ($null -ne $config.narration.originalVolume) { [string]$config.narration.originalVolume } else { '0.08' }
  $oldEap = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  & $python (Join-Path $root 'tools_narrate_sync.py') --project-dir $projectDir --voice $voice --original-volume $origVol 2>&1 | ForEach-Object { Write-Host $_ }
  $ErrorActionPreference = $oldEap
  $narrationSync = (Test-Path (Join-Path $projectDir 'narration-sync.json'))
  if ($narrationSync) {
    # Reescreve caption.txt/hashtags.txt com o texto FINAL da narração (sem BOM, sem corte de palavra)
    $finalizer = Join-Path $root 'tools_finalize_pack.py'
    if (Test-Path $finalizer) {
      & $python $finalizer --project-dir $projectDir --language $BurnLang 2>&1 | ForEach-Object { Write-Host $_ }
    }
  } else { Write-Host 'Aviso: narração sincronizada não gerada nesta execução.' -ForegroundColor Yellow }
}

Write-Host "=== ETAPA 4/5: Projeto final ===" -ForegroundColor Cyan
$finalClips = @(Get-ChildItem $projectDir -Filter '*.mp4' | Where-Object { $_.Name -notlike '_tmp_*' -and $_.Name -notlike '*-nar.mp4' -and $_.Name -notlike '*.sub.*.mp4' } | Sort-Object Name | Select-Object -ExpandProperty Name)
$burned = @(Get-ChildItem $projectDir -Filter '*.sub.*.mp4' | Where-Object { $_.Name -notlike '*-nar.mp4' } | Sort-Object Name | Select-Object -ExpandProperty Name)
$chosen = if($burned.Count -gt 0){ $burned } else { $finalClips }
$targets = @($chosen | Select-Object -Unique)

if ($narrationSync) {
  $mixed = @()
  foreach ($clipName in @($targets)) {
    $mixedName = [System.IO.Path]::GetFileNameWithoutExtension($clipName) + '-nar.mp4'
    if (Test-Path (Join-Path $projectDir $mixedName)) { $mixed += $mixedName } else { $mixed += $clipName }
  }
  $targets = @($mixed)
  Write-Host "Narração sincronizada aplicada em $($targets.Count) clipe(s)." -ForegroundColor Green
}

$meta = [ordered]@{
  name=$Name; createdAt=(Get-Date).ToString('s'); source=$VideoPath; mode=$Mode; clipSeconds=$ClipSeconds
  format='1080x1920'; sourceLanguage=$SourceLang; subtitleLanguages=@($SubtitleLangs.Split(',')|%{$_.Trim()}|?{$_}); burnedSubtitleLanguage=$BurnLang
  narrationSync=$narrationSync; narrationSyncReport=if($narrationSync){'narration-sync.json'}else{$null}; narrationVoice=if($config.narration){$config.narration.voice}else{$null}; narrationOriginalVolume=if($config.narration -and $null -ne $config.narration.originalVolume){$config.narration.originalVolume}else{0.08}; narrationScript=if($understandingOk){'narration.md'}else{$null}; understandingFile=if($understandingOk){'understanding.md'}else{$null}
  clips=$finalClips; publishTargets=$targets; captionFile='caption.txt'; hashtagsFile='hashtags.txt'
  plan='clips-plan.json'; subtitlesManifest=if(Test-Path $manifestPath){'subtitles-manifest.json'}else{$null}
  status='ready'; note='Conteudo proprio/autorizado. Publique com sua autorizacao.'
}
Write-Utf8NoBom (Join-Path $projectDir 'project.json') (($meta | ConvertTo-Json -Depth 8) + "`n")

$didPublish=$false
if(-not $NoPublish -and ($Publish -or $config.publish.enabled)){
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
if($narrationSync){ Write-Host "Narração sincronizada por cena: narration-sync.json" -ForegroundColor Green }
if(-not $didPublish){ Write-Host "Publicação automática: desativada ou sem token. Use a janela do TikTok dentro do app." -ForegroundColor Yellow }
