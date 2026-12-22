param(
  [string]$VideoPath = "",
  [ValidateSet('desktop','window','region','none')]
  [string]$RecordMode = 'none',
  [string]$WindowTitle = "",
  [int]$RecordDuration = 0,
  [int]$X = 0,
  [int]$Y = 0,
  [int]$CaptureWidth = 1080,
  [int]$CaptureHeight = 1920,
  [int]$ClipSeconds = 20,
  [int]$MaxClips = 0,
  [ValidateSet('pad','crop')]
  [string]$Fit = 'pad',
  [string]$Text = "",
  [string]$Name = "projeto",
  [string]$SourceLang = "auto",
  [string]$SubtitleLangs = "pt,en,es",
  [string]$BurnLang = "pt",
  [switch]$NoSubtitles,
  [switch]$NoBurn,
  [switch]$NoNarration,
  [switch]$Publish,
  [switch]$SkipSetupCheck
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath = Join-Path $root 'config.json'
$config = Get-Content $configPath -Raw | ConvertFrom-Json

$recordingsDir = Join-Path $root 'recordings'
$exportsDir = Join-Path $root 'exports'
if (-not (Test-Path $recordingsDir)) { New-Item -ItemType Directory -Force -Path $recordingsDir | Out-Null }
if (-not (Test-Path $exportsDir)) { New-Item -ItemType Directory -Force -Path $exportsDir | Out-Null }

function Resolve-Ffmpeg {
  $cmd = Get-Command ffmpeg -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $winget = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffmpeg.exe'
  if (Test-Path $winget) { return $winget }
  throw "ffmpeg nao encontrado. Instale o FFmpeg ou reabra o terminal."
}
function Resolve-Python {
  . (Join-Path $root 'resolve-python.ps1')
  return (Resolve-PythonExe)
}
function Open-TikTokUploadWindow {
  $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $login = Join-Path $root 'Login-TikTok.ps1'
  $arg = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Url "https://www.tiktok.com/upload?lang=pt-BR"' -f $login
  Start-Process $ps -ArgumentList $arg | Out-Null
  Write-Host '[TikTok] Janela de Upload aberta DENTRO do app.' -ForegroundColor Cyan
}

$ffmpeg = Resolve-Ffmpeg
$python = Resolve-Python
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$projectDir = Join-Path $exportsDir ("{0}-{1}" -f $Name, $stamp)
New-Item -ItemType Directory -Force -Path $projectDir | Out-Null

# Step 1: record or use input
$source = $VideoPath
if ($RecordMode -ne 'none') {
  $source = Join-Path $recordingsDir ("{0}-{1}.mp4" -f $Name, $stamp)
  $recordScript = Join-Path $root 'record.ps1'
  $recordArgs = @{
    Mode = $RecordMode
    WindowTitle = $WindowTitle
    Duration = $RecordDuration
    Output = $source
    Framerate = [int]$config.framerate
    X = $X; Y = $Y; Width = $CaptureWidth; Height = $CaptureHeight
  }
  Write-Host "=== ETAPA 1/6: Gravando ===" -ForegroundColor Cyan
  & $recordScript @recordArgs
}

if (-not $source) { throw "Informe -VideoPath ou use -RecordMode (desktop/window/region)." }
if (-not (Test-Path $source)) { throw "Video de entrada nao encontrado: $source" }

# Step 2: make clips
Write-Host "=== ETAPA 2/6: Gerando cortes ===" -ForegroundColor Cyan
$makeScript = Join-Path $root 'make-clips.ps1'
& $makeScript -VideoPath $source -ClipSeconds $ClipSeconds -MaxClips $MaxClips -OutputDir $projectDir -Fit $Fit -Width ([int]$config.width) -Height ([int]$config.height)

# Step 3: optional text overlay pass (first clip)
if ($Text) {
  Write-Host "=== ETAPA 3/6: Aplicando texto no primeiro clipe ===" -ForegroundColor Cyan
  $first = Get-ChildItem $projectDir -Filter "*.mp4" | Sort-Object Name | Select-Object -First 1
  if ($first) {
    $tmp = Join-Path $projectDir ("_tmp_" + $first.Name)
    $safeText = $Text.Replace("'", "\'").Replace(':','\:').Replace('%','\%')
    $font = $config.fontFile
    $vf = "drawtext=fontfile='$font':text='$safeText':fontcolor=white:fontsize=56:borderw=3:bordercolor=black:x=(w-text_w)/2:y=120"
    & $ffmpeg -y -i $first.FullName -vf $vf -c:v libx264 -preset veryfast -crf 23 -c:a copy -movflags +faststart $tmp
    if ($LASTEXITCODE -eq 0) { Move-Item -Force $tmp $first.FullName }
  }
} else {
  Write-Host "=== ETAPA 3/6: Texto manual (pulado) ===" -ForegroundColor DarkGray
}

# Step 4: subtitles + captions + hashtags
$subsOk = $false
if (-not $NoSubtitles) {
  Write-Host "=== ETAPA 4/6: Gerando legendas, traducoes e hashtags (automatico) ===" -ForegroundColor Cyan
  $tools = Join-Path $root 'tools_make_pack.py'
  $burnLangArg = $BurnLang
  $argsPy = @($tools,'--project-dir', $projectDir,'--source-lang', $SourceLang,'--targets', $SubtitleLangs,'--model','small','--burn-lang',$burnLangArg,'--keywords', $config.defaultKeywords)
  if ($NoBurn) { $argsPy += '--no-burn' }
  $pyOut = & $python @argsPy 2>&1
  $pyExit = $LASTEXITCODE
  $pyOut | ForEach-Object { Write-Host $_ }
  if ($pyExit -eq 0) { $subsOk = $true } else { Write-Host "Aviso: falha ao gerar legendas automaticamente. Rode setup.ps1 e tente novamente. Os clipes foram gerados." -ForegroundColor Yellow }
} else {
  Write-Host "=== ETAPA 4/6: Legendas (pulado) ===" -ForegroundColor DarkGray
}

# Step 5: publish pack / metadata
# Entendimento detalhado do video (Agente Narrador): frames + transcricao.
$understandingOk = $false
if ($config.narration -and $config.narration.enabled -and -not $NoNarration) {
  $understandTool = Join-Path $root 'tools_understand_video.py'
  if (Test-Path $understandTool) {
    Write-Host "=== ETAPA 4.4/6: Entendimento do video (frames + transcricao) ===" -ForegroundColor Cyan
    try {
      $pyU = Resolve-Python
      & $pyU $understandTool --video $source --out-dir $projectDir 2>&1 | Out-Null
      $understandingOk = (Test-Path (Join-Path $projectDir 'narration.md'))
      if ($understandingOk) { Write-Host "Roteiro detalhado gerado: narration.md" -ForegroundColor Green }
    } catch {
      Write-Host "Aviso: entendimento detalhado indisponivel: $($_.Exception.Message)" -ForegroundColor Yellow
    }
  }
}

Write-Host "=== ETAPA 5/6: Criando pacote de publicacao ===" -ForegroundColor Cyan
$metaFile = Join-Path $projectDir 'project.json'
$manifestFile = Join-Path $projectDir 'subtitles-manifest.json'
$manifest = $null
if (Test-Path $manifestFile) { try { $manifest = Get-Content $manifestFile -Raw | ConvertFrom-Json } catch {} }

# Pick best caption/hashtags (auto)
$caption = ""
$hashtags = $config.defaultHashtags
if ($manifest -and $manifest.clips -and $manifest.clips.Count -gt 0) {
  $firstClip = $manifest.clips[0]
  $capLang = $BurnLang
  $capProp = $firstClip.caption_files.PSObject.Properties | Where-Object { $_.Name -eq $capLang } | Select-Object -First 1
  if (-not $capProp) { $capProp = $firstClip.caption_files.PSObject.Properties | Select-Object -First 1 }
  if ($capProp) {
    $capPath = Join-Path $projectDir $capProp.Value
    if (Test-Path $capPath) { $caption = (Get-Content $capPath -Raw).Trim() }
  }
}
if (-not $caption) { $caption = "Novo video #fyp #viral" }
# ensure hashtags exist
if ($caption -notmatch '#') { $caption = $caption.Trim() + "`n`n" + $hashtags }

$captionFile = Join-Path $projectDir 'caption.txt'
$hashtagsFile = Join-Path $projectDir 'hashtags.txt'
$caption | Set-Content -Encoding UTF8 $captionFile
# extract hashtags line
$tags = ($caption | Select-String -Pattern '#\w+' -AllMatches).Matches.Value | Select-Object -Unique
if ($tags) { ($tags -join ' ') | Set-Content -Encoding UTF8 $hashtagsFile } else { $hashtags | Set-Content -Encoding UTF8 $hashtagsFile }

# Narração neural natural (voz feminina), opcional.
$narrationFile = $null
if ($config.narration -and $config.narration.enabled -and -not $NoNarration) {
  Write-Host "=== ETAPA 4.5/6: Narração neural (voz feminina) ===" -ForegroundColor Cyan
  $narPath = Join-Path $projectDir 'narration.mp3'
  $lang = if ($config.narration.language) { [string]$config.narration.language } else { 'pt-BR' }
  $voice = if ($config.narration.voice) { [string]$config.narration.voice } else { 'pt-BR-FranciscaNeural' }
  & (Join-Path $root 'narrate.ps1') -TextFile $captionFile -OutputAudio $narPath -Voice $voice -Language $lang
  if (Test-Path $narPath) { $narrationFile = $narPath } else { Write-Host 'Aviso: narração não gerada nesta execução.' -ForegroundColor Yellow }
}

$finalClips = @(Get-ChildItem $projectDir -Filter "*.mp4" | Where-Object { $_.Name -notlike '_tmp_*' } | Sort-Object Name | Select-Object -ExpandProperty Name)
$publishTargets = @()
if (-not $NoBurn) {
  $burned = @(Get-ChildItem $projectDir -Filter "*.sub.*.mp4" | Sort-Object Name | Select-Object -ExpandProperty Name)
  if ($burned.Count -gt 0) { $publishTargets = $burned } else { $publishTargets = @($finalClips | Where-Object { $_ -notmatch '\.sub\.' }) }
} else {
  $publishTargets = @($finalClips | Where-Object { $_ -notmatch '\.sub\.' })
}

if ($narrationFile) {
  $vol = if ($config.narration.volume) { [string]$config.narration.volume } else { '0.35' }
  $mixed = @()
  foreach ($clipName in @($publishTargets)) {
    $clipPath = Join-Path $projectDir $clipName
    $mixedName = [System.IO.Path]::GetFileNameWithoutExtension($clipName) + '-nar.mp4'
    $mixedPath = Join-Path $projectDir $mixedName
    $filter = "[1:a]volume={0}[n];[0:a][n]amix=inputs=2:duration=first[a]" -f $vol
    $oldEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $ffmpeg -y -i $clipPath -i $narrationFile -filter_complex $filter -map '0:v' -map '[a]' -c:v copy -c:a aac -shortest $mixedPath 2>&1 | Out-Null
    $ErrorActionPreference = $oldEap
    if ($LASTEXITCODE -eq 0 -and (Test-Path $mixedPath)) { $mixed += $mixedName } else { $mixed += $clipName }
  }
  $publishTargets = @($mixed)
  Write-Host "Narração misturada em $($publishTargets.Count) clipe(s)." -ForegroundColor Green
}

$meta = [ordered]@{
  name = $Name
  createdAt = (Get-Date).ToString('s')
  source = $source
  clipSeconds = $ClipSeconds
  fit = $Fit
  format = "1080x1920"
  sourceLanguage = $SourceLang
  subtitleLanguages = @($SubtitleLangs.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
  burnedSubtitleLanguage = $BurnLang
  narrationFile = if ($narrationFile) { [System.IO.Path]::GetFileName($narrationFile) } else { $null }
  narrationVoice = if ($config.narration) { $config.narration.voice } else { $null }
  clips = $finalClips
  publishTargets = $publishTargets
  captionFile = 'caption.txt'
  hashtagsFile = 'hashtags.txt'
  subtitlesManifest = if (Test-Path $manifestFile) { 'subtitles-manifest.json' } else { $null }
  status = 'ready'
  note = 'Conteudo proprio/autorizado. Publicacao automatica so com autorizacao e credenciais TikTok.'
}
$meta | ConvertTo-Json -Depth 8 | Set-Content -Encoding UTF8 $metaFile

# Step 6: publish (optional/authorized)
$didPublish = $false
if ($Publish -or $config.publish.enabled) {
  Write-Host "=== ETAPA 6/6: Publicacao TikTok (requer autorizacao) ===" -ForegroundColor Cyan
  & (Join-Path $root 'publish.ps1') -ProjectDir $projectDir
  if ($LASTEXITCODE -eq 0) { $didPublish = $true }
} else {
  Write-Host "=== ETAPA 6/6: Publicacao automatica DESATIVADA (menu opcao 9 para ativar) ===" -ForegroundColor DarkGray
  if ($config.publish.openUploadPage) { Open-TikTokUploadWindow }
}

Write-Host ""
Write-Host "==========================================" -ForegroundColor Green
Write-Host "PRONTO! Projeto gerado em:" -ForegroundColor Green
Write-Host "  $projectDir" -ForegroundColor Green
Write-Host "Clipes para publicar:" -ForegroundColor Green
$publishTargets | ForEach-Object { Write-Host "  - $_" }
Write-Host "Legenda/hashtags: caption.txt / hashtags.txt" -ForegroundColor Green
if ($subsOk) { Write-Host "Legendas: geradas (SRT + versao queimada quando disponivel)" -ForegroundColor Green }
if ($narrationFile) { Write-Host "Narração neural: $([System.IO.Path]::GetFileName($narrationFile))" -ForegroundColor Green }
if (-not $didPublish) { Write-Host "Publicacao: janela do TikTok aberta dentro do app. Ative a publicacao automatica na opcao 9 do menu." -ForegroundColor Yellow }
Write-Host "==========================================" -ForegroundColor Green

# Open folder for convenience
Start-Process $projectDir | Out-Null
