param()
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $root 'resolve-python.ps1')

Write-Host "=== Setup TikTok Clipper ===" -ForegroundColor Cyan

# Prefer Python 3.11 (faster-whisper/av have wheels there; Python 3.15 fails).
$python = Resolve-PythonExe
$ver = & $python --version 2>&1
Write-Host "Python detectado: $python ($ver)" -ForegroundColor DarkGray

if ($ver -match '3\.1[5-9]') {
  Write-Host "AVISO: Python muy novo para pacotes de transcricao. Instalando/ usando Python 3.11..." -ForegroundColor Yellow
  if (-not (Test-Path (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python311\python.exe'))) {
    winget install --id Python.Python.3.11 --exact -e --accept-source-agreements --accept-package-agreements --silent | Out-Null
  }
  $python = (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python311\python.exe')
  if (-not (Test-Path $python)) { throw "Nao foi possivel localizar Python 3.11 apos instalacao." }
  $ver = & $python --version 2>&1
  Write-Host "Python 3.11: $ver" -ForegroundColor Green
}

Write-Host "Atualizando pip e instalando dependencias de legenda/traducao..." -ForegroundColor Cyan
& $python -m pip install --upgrade pip setuptools wheel
& $python -m pip install faster-whisper deep-translator requests
if ($LASTEXITCODE -ne 0) {
  throw "Falha ao instalar dependencias. Rode novamente setup.bat com internet."
}

Write-Host ""
Write-Host "Dependencias instaladas com sucesso." -ForegroundColor Green
Write-Host "Testando importacao..." -ForegroundColor Cyan
& $python -c "import faster_whisper, deep_translator; print('deps ok')"
if ($LASTEXITCODE -ne 0) { throw "Dependencias instaladas mas importacao falhou." }

Write-Host ""
Write-Host "Opcional (publicacao automatica TikTok): defina TIKTOK_ACCESS_TOKEN." -ForegroundColor Yellow
Write-Host "Exemplo: `$env:TIKTOK_ACCESS_TOKEN='SEU_TOKEN'" -ForegroundColor Yellow
