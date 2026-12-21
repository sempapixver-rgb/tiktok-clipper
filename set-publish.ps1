param(
  [ValidateSet('status','enable','disable','toggle')][string]$Action = 'status'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath = Join-Path $root 'config.json'
$config = Get-Content $configPath -Raw | ConvertFrom-Json

if (-not $config.publish) {
  $config | Add-Member -NotePropertyName 'publish' -NotePropertyValue ([ordered]@{
    enabled = $false; mode = 'draft'; provider = 'tiktok_official_api'
    requireConfirmation = $true; openUploadPage = $true
    privacyLevel = 'SELF_ONLY'; accessTokenEnv = 'TIKTOK_ACCESS_TOKEN'
  })
}

$current = [bool]$config.publish.enabled
switch ($Action) {
  'enable'  { $new = $true }
  'disable' { $new = $false }
  'toggle'  { $new = -not $current }
  default   { $new = $current }
}

if ($Action -ne 'status') {
  $config.publish.enabled = $new
  # Publicacao automatica de verdade nao pode parar pedindo confirmacao.
  $config.publish.requireConfirmation = -not $new
  $json = $config | ConvertTo-Json -Depth 8
  [System.IO.File]::WriteAllText($configPath, $json, (New-Object System.Text.UTF8Encoding($false)))
}

$state = if ($new) { 'ATIVADA' } else { 'DESATIVADA' }
$color = if ($new) { 'Green' } else { 'Yellow' }
Write-Host "[Publicacao automatica] $state" -ForegroundColor $color
if ($Action -eq 'enable') {
  Write-Host 'A confirmacao manual foi desligada. Os clipes serao enviados automaticamente.' -ForegroundColor DarkGray
  Write-Host 'Requer token em TIKTOK_ACCESS_TOKEN e app TikTok aprovado na Content Posting API.' -ForegroundColor DarkGray
}
exit 0
