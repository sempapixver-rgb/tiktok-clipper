param(
  [int]$Port = 8787
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

# Simple static server + launcher (PowerShell built-in HttpListener)
$prefix = "http://localhost:$Port/"
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add($prefix)
# Aceita tambem os enderecos IP locais: o WebView2 pode resolver localhost
# para 127.0.0.1 ou ::1 e o HttpListener responde 400 se o prefixo nao bater.
$listener.Prefixes.Add("http://127.0.0.1:$Port/")
$listener.Prefixes.Add("http://[::1]:$Port/")

try {
  $listener.Start()
} catch {
  Write-Host "Não foi possível iniciar em $prefix. Tente outro -Port (ex.: -Port 8790)." -ForegroundColor Red
  throw
}

Write-Host "TikTok Clipper App rodando em $prefix" -ForegroundColor Green
Write-Host "Pressione Ctrl+C para parar." -ForegroundColor Yellow
# Abre o painel DENTRO da janela nativa do app (WebView2), nunca no navegador padrao.
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$login = Join-Path $root 'Login-TikTok.ps1'
Start-Process $psExe -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -Url "{1}"' -f $login, $prefix) | Out-Null

function Get-ContentType([string]$path) {
  switch ([System.IO.Path]::GetExtension($path).ToLower()) {
    '.html' { 'text/html; charset=utf-8' }
    '.css'  { 'text/css; charset=utf-8' }
    '.js'   { 'application/javascript; charset=utf-8' }
    '.json' { 'application/json; charset=utf-8' }
    '.png'  { 'image/png' }
    '.jpg'  { 'image/jpeg' }
    '.mp4'  { 'video/mp4' }
    default { 'application/octet-stream' }
  }
}

while ($listener.IsListening) {
  $context = $listener.GetContext()
  $req = $context.Request
  $res = $context.Response
  try {
    $localPath = $req.Url.LocalPath.TrimStart('/')
    if ([string]::IsNullOrWhiteSpace($localPath)) { $localPath = 'app.html' }

    if ($localPath -eq 'publish-status') {
      $cfg = Get-Content (Join-Path $root 'config.json') -Raw | ConvertFrom-Json
      $tokenFile = Join-Path $root '.tiktok_token'
      $status = [ordered]@{
        enabled = [bool]($cfg.publish -and $cfg.publish.enabled)
        hasToken = [bool]$env:TIKTOK_ACCESS_TOKEN -or (Test-Path $tokenFile)
        privacyLevel = if ($cfg.publish) { $cfg.publish.privacyLevel } else { 'SELF_ONLY' }
        mode = if ($cfg.publish) { $cfg.publish.mode } else { 'direct' }
      }
      $bytes = [System.Text.Encoding]::UTF8.GetBytes(($status | ConvertTo-Json -Compress))
      $res.ContentType = 'application/json; charset=utf-8'
      $res.ContentLength64 = $bytes.Length
      $res.OutputStream.Write($bytes, 0, $bytes.Length)
      $res.Close()
      continue
    }

    if ($localPath -eq 'set-token' -and $req.HttpMethod -eq 'POST') {
      $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
      $body = $reader.ReadToEnd()
      $reader.Close()
      $token = ''
      foreach ($part in $body.Split('&')) {
        if ($part -match '^token=(.*)$') {
          $token = [System.Uri]::UnescapeDataString($Matches[1]).Replace('+', ' ')
        }
      }
      $token = $token.Trim()
      $tokenPath = Join-Path $root '.tiktok_token'
      $msg = if ($token) {
        [System.IO.File]::WriteAllText($tokenPath, $token, (New-Object System.Text.UTF8Encoding($false)))
        'Token salvo neste PC. Os agentes ja podem publicar automaticamente.'
      } else {
        'Token vazio. Nada foi salvo.'
      }
      $html = '<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta http-equiv="refresh" content="2;url=/"></head><body style="font-family:Segoe UI;background:#0f1115;color:#eef2f7;padding:24px"><h2>' + $msg + '</h2><p>Voltando ao painel...</p></body></html>'
      $bytes = [System.Text.Encoding]::UTF8.GetBytes($html)
      $res.ContentType = 'text/html; charset=utf-8'
      $res.ContentLength64 = $bytes.Length
      $res.OutputStream.Write($bytes, 0, $bytes.Length)
      $res.Close()
      continue
    }

    # In-app TikTok login/upload/developers: open official page in embedded window.
    $tiktokRoutes = @{
      'login'      = 'https://www.tiktok.com/login?lang=pt-BR'
      'upload'     = 'https://www.tiktok.com/upload?lang=pt-BR'
      'developers' = 'https://developers.tiktok.com/login'
    }
    if ($localPath -eq 'menu') {
      $menuScript = Join-Path $root 'TikTokClipper.ps1'
      $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
      Start-Process $ps -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $menuScript)
      $html = '<!doctype html><html><head><meta http-equiv="refresh" content="1;url=/"></head><body>Menu aberto.</body></html>'
      $bytes = [System.Text.Encoding]::UTF8.GetBytes($html)
      $res.ContentType = 'text/html; charset=utf-8'
      $res.ContentLength64 = $bytes.Length
      $res.OutputStream.Write($bytes, 0, $bytes.Length)
      $res.Close()
      continue
    }

    if ($localPath -eq 'videos') {
      $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
      $target = Join-Path $root 'load-desktop-videos.ps1'
      Start-Process $ps -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $target)
      $msg = "Lista de videos da pasta 'Videos TikTok' aberta em uma janela."
      $html = '<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta http-equiv="refresh" content="1;url=/"></head><body>' + $msg + '</body></html>'
      $bytes = [System.Text.Encoding]::UTF8.GetBytes($html)
      $res.ContentType = 'text/html; charset=utf-8'
      $res.ContentLength64 = $bytes.Length
      $res.OutputStream.Write($bytes, 0, $bytes.Length)
      $res.Close()
      continue
    }
    if ($localPath -eq 'publish' -or $localPath -eq 'watch') {
      $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
      if ($localPath -eq 'publish') {
        $target = Join-Path $root 'set-publish.ps1'
        Start-Process $ps -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -Action toggle' -f $target)
        $msg = "Publicação automática alternada em uma janela."
      } else {
        $target = Join-Path $root 'watch-folder.ps1'
        Start-Process $ps -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $target)
        $msg = "Modo automático iniciado: vigilando a pasta 'Videos TikTok'."
      }
      $html = '<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta http-equiv="refresh" content="2;url=/"></head><body>' + $msg + '</body></html>'
      $bytes = [System.Text.Encoding]::UTF8.GetBytes($html)
      $res.ContentType = 'text/html; charset=utf-8'
      $res.ContentLength64 = $bytes.Length
      $res.OutputStream.Write($bytes, 0, $bytes.Length)
      $res.Close()
      continue
    }
    if ($tiktokRoutes.ContainsKey($localPath)) {
      $target = $tiktokRoutes[$localPath]
      $loginScript = Join-Path $root 'Login-TikTok.ps1'
      $arg = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Url "{1}"' -f $loginScript, $target
      Start-Process powershell -ArgumentList $arg
      $html = @"
<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta http-equiv="refresh" content="2;url=/"><title>TikTok Clipper</title>
<style>body{font-family:Segoe UI,Arial;background:#0f1115;color:#eef2f7;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}.box{background:#171a21;border:1px solid #2a2f3a;padding:24px;border-radius:14px}</style></head>
<body><div class="box"><h2>Janela do TikTok aberta</h2><p>Use a barra no topo da janela: Voltar, Avancar, Recarregar, Login, Upload, Menu do App e Voltar ao Menu.</p><p>Digite seus dados somente no site oficial tiktok.com.</p><p><small>Voltando ao painel...</small></p></div></body></html>
"@
      $bytes = [System.Text.Encoding]::UTF8.GetBytes($html)
      $res.ContentType = 'text/html; charset=utf-8'
      $res.ContentLength64 = $bytes.Length
      $res.OutputStream.Write($bytes, 0, $bytes.Length)
      $res.Close()
      continue
    }

    # serve only files inside app folder
    $full = Join-Path $root $localPath
    $full = [System.IO.Path]::GetFullPath($full)
    $rootFull = [System.IO.Path]::GetFullPath($root)
    if (-not $full.StartsWith($rootFull, [System.StringComparison]::OrdinalIgnoreCase)) {
      $res.StatusCode = 403
      $bytes = [System.Text.Encoding]::UTF8.GetBytes('Forbidden')
      $res.OutputStream.Write($bytes,0,$bytes.Length)
      $res.Close()
      continue
    }

    if (-not (Test-Path $full -PathType Leaf)) {
      $res.StatusCode = 404
      $bytes = [System.Text.Encoding]::UTF8.GetBytes('Not found')
      $res.OutputStream.Write($bytes,0,$bytes.Length)
      $res.Close()
      continue
    }

    $bytes = [System.IO.File]::ReadAllBytes($full)
    $res.ContentType = Get-ContentType $full
    $res.ContentLength64 = $bytes.Length
    $res.OutputStream.Write($bytes, 0, $bytes.Length)
    $res.Close()
  } catch {
    try {
      $res.StatusCode = 500
      $msg = [System.Text.Encoding]::UTF8.GetBytes($_.Exception.Message)
      $res.OutputStream.Write($msg,0,$msg.Length)
      $res.Close()
    } catch {}
  }
}
