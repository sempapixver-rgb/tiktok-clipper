param(
  [string]$Url = "https://www.tiktok.com/login?lang=pt-BR",
  [switch]$AutoPublish
)

$ErrorActionPreference = 'Stop'

# Seguranca: apenas URLs oficiais do TikTok ou o painel local do proprio app.
if ($Url -notmatch '^https://([a-z0-9-]+\.)*tiktok\.com/' -and
    $Url -notmatch '^http://(localhost|127\.0\.0\.1|\[::1\]):\d{2,5}/') {
  throw "URL invalida. Somente sites oficiais do TikTok ou o painel local do app sao permitidos."
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$menuScript = Join-Path $root 'TikTokClipper.ps1'
$navFile = Join-Path $root 'app-navigate.txt'
. (Join-Path $root 'publish-session-agent.ps1')

# Instancia unica: se a janela do app ja estiver aberta, apenas pede a ela
# que navegue para a URL solicitada. Nunca abre outra janela nem tela de login.
$outraJanela = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
  Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match '-File\s+"?[^"]*Login-TikTok\.ps1' }).Count -gt 0
if ($outraJanela) {
  try { [System.IO.File]::WriteAllText($navFile, $Url, (New-Object System.Text.UTF8Encoding($false))) } catch {}
  Write-Host 'Usando a janela do app ja aberta (sem nova aba de login).' -ForegroundColor Cyan
  exit 0
}

function Start-AppMenu {
  $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $arg = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $menuScript
  Start-Process $ps -ArgumentList $arg
}

function Find-WebView2WinForms {
  $roots = @(
    (Join-Path $root 'lib\webview2'),
    "${env:ProgramFiles(x86)}\Microsoft\EdgeWebView\Application",
    "$env:ProgramFiles\Microsoft\EdgeWebView\Application",
    "$env:LOCALAPPDATA\Microsoft\EdgeWebView\Application"
  )
  foreach ($r in $roots) {
    if ($r -and (Test-Path $r)) {
      $dll = Get-ChildItem $r -Recurse -Filter 'Microsoft.Web.WebView2.WinForms.dll' -ErrorAction SilentlyContinue |
             Sort-Object FullName -Descending |
             Select-Object -First 1
      if ($dll) { return $dll.FullName }
    }
  }
  return $null
}

# Sem fallback de navegador externo: TikTok abre somente na janela WebView2 do app.

function New-ToolButton {
  param([string]$Text, [int]$Width = 92)
  $b = New-Object System.Windows.Forms.Button
  $b.Text = $Text
  $b.Width = $Width
  $b.Height = 32
  $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
  $b.BackColor = [System.Drawing.Color]::FromArgb(42, 49, 64)
  $b.ForeColor = [System.Drawing.Color]::White
  $b.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
  $b.Margin = New-Object System.Windows.Forms.Padding(4, 8, 2, 2)
  return $b
}

$webviewDll = Find-WebView2WinForms
$usedEmbedded = $false

if ($webviewDll) {
  try {
    $webviewDir = Split-Path -Parent $webviewDll
    # WebView2Loader.dll precisa ter a mesma arquitetura do processo (x64/x86).
    $loader = if ([IntPtr]::Size -eq 8) { Join-Path $webviewDir 'WebView2Loader.dll' } else { Join-Path $webviewDir 'x86\WebView2Loader.dll' }
    if (Test-Path $loader) { $env:PATH = "$(Split-Path -Parent $loader);$env:PATH" }
    $env:PATH = "$webviewDir;$env:PATH"

    $coreDll = Join-Path $webviewDir 'Microsoft.Web.WebView2.Core.dll'
    if (Test-Path $coreDll) { Add-Type -Path $coreDll -ErrorAction Stop }
    Add-Type -Path $webviewDll -ErrorAction Stop

    $form = New-Object System.Windows.Forms.Form
    $form.Text = if ($Url -match '^http://(localhost|127\.0\.0\.1|\[::1\])') {
      'TikTok Clipper - Painel (dentro do app)'
    } else {
      'TikTok Clipper - TikTok (dentro do app)'
    }
    $form.Width = 1200
    $form.Height = 860
    $form.StartPosition = 'CenterScreen'
    $form.BackColor = [System.Drawing.Color]::FromArgb(15, 17, 21)

    $bar = New-Object System.Windows.Forms.FlowLayoutPanel
    $bar.Dock = [System.Windows.Forms.DockStyle]::Top
    $bar.Height = 52
    $bar.BackColor = [System.Drawing.Color]::FromArgb(23, 26, 33)
    $bar.Padding = New-Object System.Windows.Forms.Padding(8, 4, 8, 4)

    $btnBack = New-ToolButton -Text '← Voltar' -Width 92
    $btnForward = New-ToolButton -Text '→ Avançar' -Width 96
    $btnReload = New-ToolButton -Text '⟳ Recarregar' -Width 112
    $btnLogin = New-ToolButton -Text 'Login TikTok' -Width 116
    $btnUpload = New-ToolButton -Text 'Upload' -Width 80
    $btnMenu = New-ToolButton -Text '☰ Menu do App' -Width 140
    $btnBackMenu = New-ToolButton -Text 'Voltar ao Menu' -Width 136
    $btnPanel = New-ToolButton -Text '⌂ Painel' -Width 90
    $btnPub = New-ToolButton -Text '▶ Publicar fila' -Width 116
    $btnClose = New-ToolButton -Text '✕ Fechar' -Width 90

    $btnBack.Add_Click({
      try { if ($web.CoreWebView2.CanGoBack) { $web.CoreWebView2.GoBack() } } catch {}
    })
    $btnForward.Add_Click({
      try { if ($web.CoreWebView2.CanGoForward) { $web.CoreWebView2.GoForward() } } catch {}
    })
    $btnReload.Add_Click({
      try { $web.CoreWebView2.Reload() } catch {}
    })
    $btnLogin.Add_Click({
      try { $web.CoreWebView2.Navigate('https://www.tiktok.com/login?lang=pt-BR') } catch {}
    })
    $btnUpload.Add_Click({
      try { $web.CoreWebView2.Navigate('https://www.tiktok.com/upload?lang=pt-BR') } catch {}
    })
    $btnMenu.Add_Click({ Start-AppMenu })
    $btnBackMenu.Add_Click({
      Start-AppMenu
      $form.Close()
    })
    $btnPanel.Add_Click({
      try { $web.CoreWebView2.Navigate('http://localhost:8787/') } catch {}
    })
    $btnPub.Add_Click({
      if (Get-Command Pa-Tick -ErrorAction SilentlyContinue) { Pa-Tick }
    })
    $btnClose.Add_Click({ $form.Close() })

    foreach ($b in @($btnBack, $btnForward, $btnReload, $btnLogin, $btnUpload, $btnMenu, $btnBackMenu, $btnPanel, $btnPub, $btnClose)) {
      $bar.Controls.Add($b)
    }

    $status = New-Object System.Windows.Forms.StatusStrip
    $status.BackColor = [System.Drawing.Color]::FromArgb(23, 26, 33)
    $lblUrl = New-Object System.Windows.Forms.ToolStripStatusLabel
    $lblUrl.Text = $Url
    $lblUrl.ForeColor = [System.Drawing.Color]::FromArgb(154, 164, 178)
    $lblUrl.Spring = $true
    $status.Items.Add($lblUrl) | Out-Null

    $web = New-Object Microsoft.Web.WebView2.WinForms.WebView2
    $web.Dock = [System.Windows.Forms.DockStyle]::Fill
    # WebView2 WinForms so tem DefaultBackgroundColor (nao BackgroundColor).
    $web.DefaultBackgroundColor = [System.Drawing.Color]::FromArgb(15, 17, 21)

    $table = New-Object System.Windows.Forms.TableLayoutPanel
    $table.Dock = [System.Windows.Forms.DockStyle]::Fill
    $table.RowCount = 3
    $table.ColumnCount = 1
    $table.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 52))) | Out-Null
    $table.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100))) | Out-Null
    $table.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute, 24))) | Out-Null
    $table.Controls.Add($bar, 0, 0)
    $table.Controls.Add($web, 0, 1)
    $table.Controls.Add($status, 0, 2)
    $form.Controls.Add($table)

    # Navegacao dentro da MESMA janela (sem abrir outra aba/janela de login).
    $navTimer = New-Object System.Windows.Forms.Timer
    $navTimer.Interval = 1200
    $navTimer.Add_Tick({
      if (-not (Test-Path $navFile)) { return }
      if ($script:paJob) { return }
      try {
        $target = ([System.IO.File]::ReadAllText($navFile)).Trim()
        [System.IO.File]::Delete($navFile)
        if ($target -match '^https://([a-z0-9-]+\.)*tiktok\.com/' -or
            $target -match '^http://(localhost|127\.0\.0\.1|\[::1\]):\d{2,5}/') {
          $form.Text = if ($target -match '^http://(localhost|127\.0\.0\.1|\[::1\])') {
            'TikTok Clipper - Painel (dentro do app)'
          } else {
            'TikTok Clipper - TikTok (dentro do app)'
          }
          if ($web.CoreWebView2) { $web.CoreWebView2.Navigate($target) }
          $lblUrl.Text = $target
        }
      } catch {}
    })
    $navTimer.Start()

    # Agente de publicacao na sessao logada: roda na propria janela do app
    # (painel ou TikTok), sem abrir outra janela nem tela de login.
    Initialize-PublishSessionAgent -Form $form -Web $web -LblUrl $lblUrl -Root $root -ReturnUrl $Url

    $web.add_CoreWebView2InitializationCompleted({
      param($sender, $e)
      try {
        if (-not $e.IsSuccess) {
          $lblUrl.Text = "Erro WebView2: $($e.InitializationException.Message)"
          return
        }
        $web.CoreWebView2.add_NewWindowRequested({
          param($s, $a)
          try { $a.Handled = $true; $web.CoreWebView2.Navigate($a.Uri) } catch {}
        })
        $web.CoreWebView2.add_NavigationCompleted({
          param($s, $a)
          try {
            $lblUrl.Text = $web.Source
            $btnBack.Enabled = $web.CoreWebView2.CanGoBack
            $btnForward.Enabled = $web.CoreWebView2.CanGoForward
          } catch {}
        })
        # Nao sobrescreve a navegacao iniciada pelo agente de publicacao.
        if (-not $script:paJob) { $web.CoreWebView2.Navigate($Url) }
      } catch {
        $lblUrl.Text = "Erro ao navegar: $($_.Exception.Message)"
      }
    })
    $form.Add_Shown({
      try {
        # Perfil unico do app: contem a sessao ja logada do TikTok.
        # Painel e TikTok compartilham este perfil para nao pedir login de novo.
        $userData = Join-Path $env:LOCALAPPDATA 'TikTokClipper\WebView2Data-Painel'
        New-Item -ItemType Directory -Force -Path $userData | Out-Null
        $webviewEnv = [Microsoft.Web.WebView2.Core.CoreWebView2Environment]::CreateAsync($null, $userData, $null).GetAwaiter().GetResult()
        # Nao bloquear a thread de UI: o evento CoreWebView2InitializationCompleted
        # faz a navegacao quando o controle estiver pronto (sem deadlock).
        $web.EnsureCoreWebView2Async($webviewEnv) | Out-Null
      } catch {
        $lblUrl.Text = "Erro WebView2: $($_.Exception.Message)"
      }
    })

    Write-Host 'Abrindo TikTok em janela do app com barra de navegacao e Menu do App.' -ForegroundColor Cyan
    Write-Host 'Botoes: Voltar, Avancar, Recarregar, Login, Upload, Menu do App, Voltar ao Menu, Fechar.' -ForegroundColor DarkGray
    $usedEmbedded = $true
    [System.Windows.Forms.Application]::Run($form)
  } catch {
    # Sem fallback externo: o TikTok so abre dentro do app (janela WebView2).
    $msg = "Nao foi possivel abrir a janela interna do app (WebView2): $($_.Exception.Message)`n`nVerifique o WebView2 Runtime e tente novamente. Nenhum navegador externo sera aberto."
    Write-Host $msg -ForegroundColor Red
    try { [System.Windows.Forms.MessageBox]::Show($msg, 'TikTok Clipper - Erro interno', 'OK', 'Error') | Out-Null } catch {}
    exit 1
  }
}
