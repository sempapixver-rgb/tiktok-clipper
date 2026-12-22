# Abre o TikTok Clipper direto na janela interna (sem console e sem navegador externo).
# Usado pelo atalho da_area_de_trabalho "TikTok Clipper".
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$port = 8787
$url = "http://localhost:$port/"
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

function Test-Painel {
  try {
    $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 2
    return ($r.StatusCode -eq 200)
  } catch { return $false }
}

$iniciouServidor = $false
if (-not (Test-Painel)) {
  $run = Join-Path $root 'run-app.ps1'
  Start-Process $psExe -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Port {1}' -f $run, $port) | Out-Null
  $iniciouServidor = $true
  for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Milliseconds 500
    if (Test-Painel) { break }
  }
}

Add-Type @'
using System;
using System.Runtime.InteropServices;
public class ClipperWindow {
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
}
'@

function Get-JanelaPainel {
  Get-Process powershell -ErrorAction SilentlyContinue |
    Where-Object { $_.MainWindowTitle -match 'TikTok Clipper - Painel' } |
    Select-Object -First 1
}

$janela = Get-JanelaPainel
# Se o servidor foi iniciado agora, o proprio run-app.ps1 abre o painel:
# espera ele aparecer em vez de criar uma segunda janela.
if (-not $janela -and $iniciouServidor) {
  for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Milliseconds 500
    $janela = Get-JanelaPainel
    if ($janela) { break }
  }
}

if ($janela) {
  [ClipperWindow]::ShowWindow($janela.MainWindowHandle, 9) | Out-Null
  [ClipperWindow]::SetForegroundWindow($janela.MainWindowHandle) | Out-Null
  exit 0
}

# Servidor ja estava rodando mas a janela foi fechada: reabre somente o painel.
$login = Join-Path $root 'Login-TikTok.ps1'
Start-Process $psExe -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Url "{1}"' -f $login, $url) | Out-Null
