param(
  [string]$Url = "https://www.tiktok.com/login?lang=pt-BR"
)

$ErrorActionPreference = 'Stop'

# Seguranca: apenas URLs oficiais do TikTok.
if ($Url -notmatch '^https://([a-z0-9-]+\.)*tiktok\.com/') {
  throw "URL invalida. Somente sites oficiais do TikTok sao permitidos."
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$menuScript = Join-Path $root 'TikTokClipper.ps1'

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

function Open-ChromeAppWindow {
  param([string]$TargetUrl)
  $candidates = @(
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
    "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
  )
  foreach ($c in $candidates) {
    if ($c -and (Test-Path $c)) {
      Start-Process $c -ArgumentList @("--app=$TargetUrl", "--window-size=1100,820", "--window-position=center,center")
      return $true
    }
  }
  return $false
}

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
    $form.Text = 'TikTok Clipper - TikTok (dentro do app)'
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
    $btnClose.Add_Click({ $form.Close() })

    foreach ($b in @($btnBack, $btnForward, $btnReload, $btnLogin, $btnUpload, $btnMenu, $btnBackMenu, $btnClose)) {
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

    $form.Add_Shown({
      try {
        # Pasta de dados explicita: a pasta padrao do WebView2 causa E_ACCESSDENIED neste PC.
        $userData = Join-Path $env:LOCALAPPDATA 'TikTokClipper\WebView2Data'
        New-Item -ItemType Directory -Force -Path $userData | Out-Null
        $webviewEnv = [Microsoft.Web.WebView2.Core.CoreWebView2Environment]::CreateAsync($null, $userData, $null).GetAwaiter().GetResult()
        $web.EnsureCoreWebView2Async($webviewEnv).GetAwaiter().GetResult()
        try {
          $web.CoreWebView2.Add_NewWindowRequested({
            param($sender, $e)
            try {
              $e.Handled = $true
              $web.CoreWebView2.Navigate($e.Uri)
            } catch {}
          })
        } catch {}
        try {
          $web.CoreWebView2.NavigationCompleted += {
            param($sender, $e)
            try {
              $lblUrl.Text = $web.Source
              $btnBack.Enabled = $web.CoreWebView2.CanGoBack
              $btnForward.Enabled = $web.CoreWebView2.CanGoForward
            } catch {}
          }
        } catch {}
        try { $web.CoreWebView2.Navigate($Url) } catch {
          $lblUrl.Text = "Erro ao navegar: $($_.Exception.Message)"
        }
      } catch {
        $lblUrl.Text = "Erro WebView2: $($_.Exception.Message)"
      }
    })

    Write-Host 'Abrindo TikTok em janela do app com barra de navegacao e Menu do App.' -ForegroundColor Cyan
    Write-Host 'Botoes: Voltar, Avancar, Recarregar, Login, Upload, Menu do App, Voltar ao Menu, Fechar.' -ForegroundColor DarkGray
    $usedEmbedded = $true
    [System.Windows.Forms.Application]::Run($form)
  } catch {
    Write-Host "WebView2 indisponivel, usando janela Chrome app: $($_.Exception.Message)" -ForegroundColor Yellow
    $usedEmbedded = $false
  }
}

if (-not $usedEmbedded) {
  if (Open-ChromeAppWindow -TargetUrl $Url) {
    Write-Host 'Abrindo login do TikTok em janela de app (Chrome --app).' -ForegroundColor Cyan
  } else {
    Write-Host 'Abrindo login do TikTok no navegador padrao.' -ForegroundColor Cyan
    Start-Process $Url
  }
  Write-Host 'Digite seus dados somente na pagina oficial tiktok.com.' -ForegroundColor Yellow
}
