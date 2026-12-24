# Agente de publicacao pela SESSAO LOGADA do TikTok dentro do app (WebView2).
# Dot-source este arquivo de Login-TikTok.ps1 e chame Initialize-PublishSessionAgent.
# Nenhuma janela externa e nenhum token de desenvolvedor sao necessarios.

$script:paForm = $null
$script:paWeb = $null
$script:paLblUrl = $null
$script:paRoot = ''
$script:paTimer = $null
$script:paQueuePath = ''
$script:paResultsPath = ''
$script:paLogPath = ''
$script:paDonePath = ''
$script:paDomPath = ''
$script:paPending = $null
$script:paPendingHandler = $null
$script:paPendingSince = [DateTime]::MinValue
$script:paPendingName = ''
$script:paBusy = $false
$script:paJob = $null
$script:paStep = 'idle'
$script:paDeadline = [DateTime]::MinValue
$script:paRootNode = 0
$script:paFileNode = 0
$script:paDone = @{}
$script:paPrivacy = 'SELF_ONLY'
$script:paReturnUrl = ''

$script:paJsInspect = @'
(function(){
  var files = Array.from(document.querySelectorAll('input[type=file]'));
  var edits = Array.from(document.querySelectorAll('[contenteditable="true"], textarea'));
  var btns = Array.from(document.querySelectorAll('button, [role="button"]')).map(function(b){return (b.innerText||'').trim();}).filter(Boolean);
  var body = (document.body ? document.body.innerText : '').slice(0, 4000);
  var loginWall = /log in|sign in|entrar|login/i.test(location.href) || /log in to|sign in to/i.test(body.slice(0,600));
  return JSON.stringify({
    url: location.href, title: document.title,
    fileInputs: files.map(function(f){return {accept:f.accept, id:f.id, name:f.name};}),
    editors: edits.map(function(e){return {tag:e.tagName, cls:String(e.className).slice(0,120), e2e:e.getAttribute('data-e2e')};}),
    postButtons: btns.filter(function(t){return /^(post|publicar|post now|publicar agora)$/i.test(t);}),
    buttons: btns.slice(0, 30),
    privacyNodes: Array.from(document.querySelectorAll('div,button,[role=button],[data-e2e]')).map(function(x){
      return (x.innerText||'').trim();
    }).filter(function(t){ return t && t.length < 120 && /quem pode ver|who can view|s. você|only you|privacidade|visibilidade|público|amigos/i.test(t); }).slice(0, 20),
    loginWall: loginWall,
    body: body
  });
})()
'@

$script:paJsFillCaption = @'
(function(caption){
  var edits = Array.from(document.querySelectorAll('[contenteditable="true"], textarea'));
  var el = edits.find(function(x){ var t = String(x.className||'') + ' ' + String(x.getAttribute('data-e2e')||''); return /caption|description|legend/i.test(t); }) || edits[0];
  if (!el) return JSON.stringify({ok:false, error:'editor de legenda nao encontrado'});
  el.focus();
  if (el.tagName === 'TEXTAREA') {
    var setter = Object.getOwnPropertyDescriptor(window.HTMLTextAreaElement.prototype, 'value').set;
    setter.call(el, caption);
    el.dispatchEvent(new Event('input', {bubbles:true}));
  } else {
    el.innerHTML = '';
    document.execCommand('insertText', false, caption);
    el.dispatchEvent(new InputEvent('input', {bubbles:true, data:caption, inputType:'insertText'}));
  }
  return JSON.stringify({ok:true, tag:el.tagName, text:(el.innerText||el.value||'').slice(0,120)});
})
'@

$script:paJsOpenPrivacy = @'
(function(){
  function norm(s){ return (s||'').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g,''); }
  var all = Array.from(document.querySelectorAll('div,button,[role="button"],[role="combobox"],[data-e2e],span'));
  var trigger = all.find(function(x){
    var t = norm(x.innerText||'');
    var lbl = norm(x.getAttribute('aria-label')||'') + ' ' + norm(x.getAttribute('data-e2e')||'');
    return (/privacy|visibilidade|quem pode ver|who can view/.test(lbl) || /^(todos|publico|public|everyone|amigos|so voce|only you)$/.test(t)) && t.length < 60;
  });
  if (!trigger) return JSON.stringify({ok:false, error:'seletor de privacidade nao encontrado'});
  trigger.click();
  return JSON.stringify({ok:true, tag:trigger.tagName, e2e:trigger.getAttribute('data-e2e'), text:(trigger.innerText||'').trim()});
})
'@

$script:paJsChoosePrivacy = @'
(function(level){
  function norm(s){ return (s||'').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g,''); }
  var want = level === 'SELF_ONLY' ? ['so voce','apenas voce','only you','privado']
           : level === 'FOLLOWERS_ONLY' ? ['seguidores','followers']
           : ['publico','todos','everyone','public'];
  var all = Array.from(document.querySelectorAll('div,button,li,[role="option"],[role="menuitem"],[data-e2e],span'));
  var opt = all.find(function(x){
    var t = norm((x.innerText||'').trim());
    return want.some(function(w){ return t === w || t.indexOf(w) === 0; }) && t.length < 50;
  });
  if (!opt) return JSON.stringify({ok:false, error:'opcao de privacidade nao encontrada', level:level});
  opt.click();
  return JSON.stringify({ok:true, level:level, text:(opt.innerText||'').trim()});
})
'@

$script:paJsClickPost = @'
(function(){
  var els = Array.from(document.querySelectorAll('button, [role="button"], div[data-e2e]'));
  var btn = els.find(function(b){
    var t = (b.innerText||'').trim();
    return /^(post|publicar|post now|publicar agora)$/i.test(t) && !b.disabled;
  });
  if (!btn) return JSON.stringify({ok:false, error:'botao Post nao encontrado'});
  btn.click();
  return JSON.stringify({ok:true, text:(btn.innerText||'').trim()});
})
'@

$script:paJsSuccess = @'
(function(){
  var body = (document.body ? document.body.innerText : '').slice(0, 4000);
  var ok = /your video is being reviewed|video uploaded|upload complete|seu v.deo est. sendo|v.deo publicado|publicado com sucesso|postado com sucesso/i.test(body)
        || (!/\/upload/i.test(location.href) && !/\/login|sign in/i.test(location.href));
  var err = /upload failed|something went wrong|falha no upload|erro ao publicar/i.test(body);
  return JSON.stringify({url:location.href, ok:ok, err:err, body:body.slice(0,600)});
})()
'@

function Pa-Log([string]$msg) {
  $line = "[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg
  Add-Content -Path $script:paLogPath -Value $line -Encoding UTF8
  try { $script:paLblUrl.Text = $line } catch {}
}

function Pa-MarkDone([string]$id) {
  $script:paDone[$id] = $true
  Add-Content -Path $script:paDonePath -Value $id -Encoding UTF8
}

function Pa-Result($job, [bool]$ok, [string]$detail) {
  $entry = [ordered]@{
    ok = $ok; provider = 'tiktok_web_session'; id = $job.id
    clip = [System.IO.Path]::GetFileName($job.video)
    privacy = $job.privacyLevel; time = (Get-Date).ToString('s'); detail = $detail
  }
  $entry | ConvertTo-Json -Compress -Depth 6 | Add-Content -Path $script:paResultsPath -Encoding UTF8
  Pa-Log ("{0} {1}: {2}" -f $(if($ok){'PUBLICADO'}else{'FALHA'}), $entry.clip, $detail)
  if ($job.id) { Pa-MarkDone $job.id }
}

function Pa-ReturnHome {
  # Se a janela comecou no painel, volta ao painel depois de publicar (sem abrir outra janela).
  if ($script:paReturnUrl -match '^http://(localhost|127\.0\.0\.1|\[::1\])' -and
      $script:paWeb -and $script:paWeb.CoreWebView2 -and
      $script:paWeb.Source -match 'tiktok\.com') {
    try { $script:paWeb.CoreWebView2.Navigate($script:paReturnUrl) } catch {}
  }
}

function Pa-FinishJob($job, [bool]$ok, [string]$detail) {
  Pa-Result $job $ok $detail
  $script:paJob = $null
  $script:paStep = 'idle'
  Pa-ReturnHome
}

function Pa-Fail([string]$why) {
  if ($script:paJob) { Pa-FinishJob $script:paJob $false $why }
  else { Pa-Log $why }
}

# Todas as operacoes assincronas sao iniciadas e lidas na propria thread de UI
# (sem ContinueWith / delegates em threadpool, que travam no PowerShell 5.1).
function Pa-PollPending {
  if (-not $script:paPending) { $script:paBusy = $false; return }
  if (-not $script:paPending.IsCompleted) {
    # Se a pagina navegou durante o JS/CDP, a Task pode nunca completar.
    if ((Get-Date) -gt $script:paPendingSince.AddSeconds(10)) {
      Pa-Log ("Operacao travada, descartando: " + $script:paPendingName)
      $script:paPending = $null
      $script:paPendingHandler = $null
      $script:paBusy = $false
      return
    }
    $script:paBusy = $true
    return
  }
  $task = $script:paPending
  $handler = $script:paPendingHandler
  $script:paPending = $null
  $script:paPendingHandler = $null
  $script:paBusy = $false
  $text = ''
  try {
    if ($task.IsFaulted) { $text = 'ERROR: ' + $task.Exception.GetBaseException().Message }
    else { $text = [string]$task.Result }
  } catch { $text = 'ERROR: ' + $_.Exception.Message }
  if ($handler) { & $handler $text }
}

function Pa-Enqueue {
  param([string]$Kind, [string]$Method = '', [string]$Params = '{}', [string]$Code = '', [scriptblock]$Handler = $null)
  if ($script:paPending) { return }
  try {
    Pa-Log ("Pa-Enqueue: " + $Kind + " " + $Method)
    if ($Kind -eq 'cdp') {
      $script:paPending = $script:paWeb.CoreWebView2.CallDevToolsProtocolMethodAsync($Method, $Params)
    } else {
      $script:paPending = $script:paWeb.ExecuteScriptAsync($Code)
    }
    $script:paPendingHandler = $Handler
    $script:paPendingSince = Get-Date
    $script:paPendingName = ($Kind + ' ' + $Method)
    $script:paBusy = $true
  } catch {
    $script:paBusy = $false
    Pa-Log ("Erro ao agendar operacao: " + $_.Exception.Message)
    if ($Handler) { & $Handler ('ERROR: ' + $_.Exception.Message) }
  }
}

# ExecuteScriptAsync devolve string JSON codificada duas vezes; CDP devolve uma.
function Pa-ParseJson([string]$text) {
  if (-not $text -or $text -like 'ERROR:*') { return $null }
  try {
    $v = $text | ConvertFrom-Json
    if ($v -is [string]) { $v = $v | ConvertFrom-Json }
    return $v
  } catch { return $null }
}

function Pa-InspectHandler([string]$text) {
  try { [System.IO.File]::WriteAllText($script:paDomPath, $text, (New-Object System.Text.UTF8Encoding($false))) } catch {}
  if ($text -like 'ERROR:*') { Pa-Log "Inspect JS: $text"; return }
  $info = Pa-ParseJson $text
  if (-not $info) { Pa-Log 'Inspect JSON invalido'; return }
  if ($info.loginWall) { Pa-Fail 'Sessao nao logada: faca login na janela do TikTok dentro do app'; return }
  if (-not $info.fileInputs -or $info.fileInputs.Count -eq 0) {
    if ((Get-Date) -gt $script:paDeadline) {
      # A pagina publica de /upload as vezes nao redireciona: tenta o TikTok Studio direto.
      if ($script:paWeb.Source -notmatch 'studio\.tiktok\.com') {
        Pa-Log 'Tentando TikTok Studio direto...'
        $script:paWeb.CoreWebView2.Navigate('https://studio.tiktok.com/upload')
        $script:paDeadline = (Get-Date).AddSeconds(45)
        return
      }
      Pa-Fail 'Pagina de upload nao carregou input de arquivo'
    }
    $script:paStep = 'inspect'
    return
  }
  Pa-Log ("Upload pronto: {0} file input(s), {1} editor(es), Post=[{2}]" -f $info.fileInputs.Count, $info.editors.Count, ($info.postButtons -join ','))
  $script:paStep = 'cdp_enable'
}

function Pa-LoadNextJob {
  if (-not (Test-Path $script:paQueuePath)) { return }
  $lines = @(Get-Content $script:paQueuePath -ErrorAction SilentlyContinue)
  foreach ($line in $lines) {
    if (-not $line.Trim()) { continue }
    try {
      $j = $line | ConvertFrom-Json
      if (-not $j.id -or $script:paDone.ContainsKey([string]$j.id)) { continue }
      if (-not (Test-Path $j.video)) { Pa-Result $j $false "Video ausente: $($j.video)"; continue }
      $script:paJob = $j
      $script:paStep = 'ensure_page'
      $script:paDeadline = (Get-Date).AddMinutes(6)
      Pa-Log ("Novo job: {0} (privacidade {1})" -f ([System.IO.Path]::GetFileName($j.video)), $j.privacyLevel)
      return
    } catch { Pa-Log "Linha invalida na fila: $($line.Substring(0,[Math]::Min(120,$line.Length)))" }
  }
}

function Pa-Tick {
  try {
    Pa-PollPending
    if ($script:paPending) { return }
    if (-not $script:paJob) { Pa-LoadNextJob; return }
    if (-not $script:paJob) { return }
    if (-not $script:paWeb.CoreWebView2) { return }
    if ((Get-Date) -gt $script:paDeadline) { Pa-Fail 'Tempo limite do job'; return }
    $job = $script:paJob

    switch ($script:paStep) {
      'ensure_page' {
        if ($script:paWeb.Source -notmatch 'tiktok\.com/.*upload') {
          Pa-Log 'Navegando para a pagina de upload...'
          try { $script:paWeb.CoreWebView2.Navigate('https://www.tiktok.com/upload?lang=pt-BR') } catch { Pa-Fail $_.Exception.Message }
        }
        $script:paStep = 'inspect'
        $script:paDeadline = (Get-Date).AddSeconds(90)
      }
      'inspect' {
        $script:paStep = 'wait_inspect'
        Pa-Enqueue -Kind 'js' -Code $script:paJsInspect -Handler ${function:Pa-InspectHandler}
      }
      'wait_inspect' {}
      'cdp_enable' {
        $script:paStep = 'cdp_doc'
        Pa-Enqueue -Kind 'cdp' -Method 'DOM.enable' -Params '{}' -Handler {
          param($t) if ($t -like 'ERROR:*') { Pa-Fail $t }
        }
      }
      'cdp_doc' {
        $script:paStep = 'cdp_query'
        Pa-Enqueue -Kind 'cdp' -Method 'DOM.getDocument' -Params '{"depth":2}' -Handler {
          param($t)
          if ($t -like 'ERROR:*') { Pa-Fail $t; return }
          try { $script:paRootNode = [int]((Pa-ParseJson $t).root.nodeId) }
          catch { Pa-Fail "DOM.getDocument invalido: $t" }
        }
      }
      'cdp_query' {
        $script:paStep = 'cdp_setfiles'
        $p = @{ nodeId = $script:paRootNode; selector = 'input[type=file]' } | ConvertTo-Json -Compress
        Pa-Enqueue -Kind 'cdp' -Method 'DOM.querySelector' -Params $p -Handler {
          param($t)
          if ($t -like 'ERROR:*') { Pa-Fail $t; return }
          try { $script:paFileNode = [int]((Pa-ParseJson $t).nodeId) }
          catch { Pa-Fail "DOM.querySelector invalido: $t" }
        }
      }
      'cdp_setfiles' {
        if ($script:paFileNode -le 0) { Pa-Fail 'input[type=file] nao encontrado no DOM'; return }
        $script:paStep = 'wait_caption'
        $script:paDeadline = (Get-Date).AddMinutes(3)
        $p = @{ nodeId = $script:paFileNode; files = @([string]$job.video) } | ConvertTo-Json -Compress
        Pa-Log ("Enviando arquivo via CDP: {0}" -f $job.video)
        Pa-Enqueue -Kind 'cdp' -Method 'DOM.setFileInputFiles' -Params $p -Handler {
          param($t) if ($t -like 'ERROR:*') { Pa-Fail "setFileInputFiles: $t" }
        }
      }
      'wait_caption' {
        $script:paStep = 'caption_check'
        Pa-Enqueue -Kind 'js' -Code $script:paJsInspect -Handler {
          param($t)
          try {
            $o = Pa-ParseJson $t
            if ($o.editors.Count -gt 0 -and $o.postButtons.Count -gt 0) { $script:paStep = 'fill_caption' }
            elseif ((Get-Date) -gt $script:paDeadline) { Pa-Fail 'Editor de legenda / botao Post nao apareceram' }
          } catch {}
        }
      }
      'caption_check' {}
      'fill_caption' {
        $script:paStep = 'caption_filled'
        $code = '(' + $script:paJsFillCaption + ')(' + (ConvertTo-Json ([string]$job.caption) -Compress) + ')'
        Pa-Enqueue -Kind 'js' -Code $code -Handler {
          param($t)
          Pa-Log "Legenda: $t"
          if ($t -like 'ERROR:*' -or $t -match '"ok":false') { Pa-Fail "Nao foi possivel preencher legenda: $t"; return }
          $script:paStep = 'set_privacy'
        }
      }
      'caption_filled' {}
      'set_privacy' {
        $script:paStep = 'privacy_opened'
        Pa-Enqueue -Kind 'js' -Code $script:paJsOpenPrivacy -Handler {
          param($t)
          Pa-Log ("Abrir privacidade: " + $t)
          $script:paStep = 'choose_privacy'
        }
      }
      'privacy_opened' {}
      'choose_privacy' {
        $script:paStep = 'privacy_done'
        $code = '(' + $script:paJsChoosePrivacy + ')(' + (ConvertTo-Json ([string]$job.privacyLevel) -Compress) + ')'
        Pa-Enqueue -Kind 'js' -Code $code -Handler {
          param($t)
          $o = Pa-ParseJson $t
          Pa-Log ("Privacidade: " + $t)
          if (-not $o -or -not $o.ok) { Pa-Fail "Privacidade $($job.privacyLevel) nao selecionada (publicacao abortada por seguranca): $t"; return }
          $script:paStep = 'click_post'
        }
      }
      'privacy_done' {}
      'click_post' {
        $script:paStep = 'wait_success'
        $script:paDeadline = (Get-Date).AddSeconds(120)
        Pa-Log 'Clicando em Post...'
        Pa-Enqueue -Kind 'js' -Code $script:paJsClickPost -Handler {
          param($t)
          Pa-Log "Post: $t"
          if ($t -like 'ERROR:*' -or $t -match '"ok":false') { Pa-Fail "Botao Post: $t" }
        }
      }
      'wait_success' {
        $script:paStep = 'success_check'
        Pa-Enqueue -Kind 'js' -Code $script:paJsSuccess -Handler {
          param($t)
          try {
            $o = Pa-ParseJson $t
            if ($o.ok) { Pa-FinishJob $script:paJob $true "Publicado na conta logada ($($o.url))"; return }
            if ($o.err) { Pa-Fail "TikTok retornou erro: $($o.body)"; return }
            if ((Get-Date) -gt $script:paDeadline) { Pa-Fail "Confirmacao nao recebida: $($o.url) | $($o.body)" }
          } catch {}
        }
      }
      'success_check' {}
    }
  } catch {
    Pa-Log ("ERRO_NO_TICK: " + $_.Exception.Message)
  }
}

function Initialize-PublishSessionAgent {
  param($Form, $Web, $LblUrl, [string]$Root, [string]$ReturnUrl = '')

  $script:paReturnUrl = $ReturnUrl
  $configPath = Join-Path $Root 'config.json'
  $config = Get-Content $configPath -Raw | ConvertFrom-Json
  if (-not ($config.publish -and $config.publish.enabled)) { return }
  if ($config.publish.provider -eq 'tiktok_official_api') { return }

  $script:paForm = $Form
  $script:paWeb = $Web
  $script:paLblUrl = $LblUrl
  $script:paRoot = $Root
  $script:paQueuePath = Join-Path $Root 'publish-queue.jsonl'
  $script:paResultsPath = Join-Path $Root 'publish-results.jsonl'
  $script:paLogPath = Join-Path $Root 'publish-agent.log'
  $script:paDonePath = Join-Path $Root 'publish-queue.done'
  $script:paDomPath = Join-Path $Root 'publish-dom.json'
  $script:paPrivacy = if ($config.publish.privacyLevel) { $config.publish.privacyLevel } else { 'SELF_ONLY' }
  $script:paDone = @{}
  if (Test-Path $script:paDonePath) {
    Get-Content $script:paDonePath -ErrorAction SilentlyContinue | ForEach-Object {
      $k = $_.Trim()
      if ($k) { $script:paDone[$k] = $true }
    }
  }
  $script:paTimer = New-Object System.Windows.Forms.Timer
  $script:paTimer.Interval = 3000
  $script:paTimer.Add_Tick({ Pa-Tick })
  $script:paTimer.Start()
  Pa-Log 'Agente de publicacao por sessao ATIVO (conta logada dentro do app).'
}
