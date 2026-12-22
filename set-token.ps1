param([string]$Token = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$config = Get-Content (Join-Path $root 'config.json') -Raw | ConvertFrom-Json
$target = Join-Path $root '.tiktok_token'
if ($config.publish -and $config.publish.accessTokenFile) {
  $candidate = $config.publish.accessTokenFile
  if (-not [System.IO.Path]::IsPathRooted($candidate)) { $candidate = Join-Path $root $candidate }
  $target = $candidate
}

if (-not $Token) {
  $sec = Read-Host 'Cole o access token do TikTok (nao aparece na tela)' -AsSecureString
  $Token = [System.Net.NetworkCredential]::new('', $sec).Password
}
$Token = $Token.Trim()
if (-not $Token) {
  Write-Host 'Token vazio. Nada foi salvo.' -ForegroundColor Yellow
  exit 1
}

[System.IO.File]::WriteAllText($target, $Token, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Token salvo em $target (protegido pelo .gitignore)." -ForegroundColor Green

# Valida o token contra a API oficial e mostra as privacidades permitidas.
. (Join-Path $root 'resolve-python.ps1')
$python = Resolve-PythonExe
$check = & $python (Join-Path $root 'tools_publish_tiktok.py') --video '' --caption '' --check-only --token-file $target 2>&1
Write-Host ($check | Out-String) -ForegroundColor Cyan
