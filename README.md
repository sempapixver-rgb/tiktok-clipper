# TikTok Clipper (local) - automatico

App local (Windows + PowerShell + Python + FFmpeg) para **video proprio/autorizado**: voce envia UM video e ele:
- acha partes interessantes (por falas/palavras-chave; fallback: divisao em partes)
- faz cortes inteligentes + continuacoes do mesmo video
- formata tudo para TikTok (1080x1920, 9:16)
- gera legendas SRT em varios idiomas (pt/en/es por padrao), traduz e queima legenda no video
- cria **narracao neural natural em voz feminina sincronizada por cena** (edge-tts, `pt-BR-FranciscaNeural`), alinhando cada fala aos cortes de cena e re-queimando a legenda exatamente nos tempos finais da narração
- cria titulo/legenda e **hashtags automaticamente**
- prepara publicacao e, se autorizado, publica sozinho **usando a conta ja logada dentro do app** (sem token de desenvolvedor; API oficial como alternativa)

> Uso apenas com conteudo seu/autorizado. Nao inclui download/rip de filmes protegidos.

## Instalacao (1 vez)
1. Rode `setup.bat` (instala faster-whisper + deep-translator para legendas/traducao).
2. A narracao neural usa `edge-tts` (ja instalado no Python 3.11; reinstale com `python -m pip install edge-tts` se faltar).
3. FFmpeg ja esta instalado neste PC.

## Como usar (o mais automatico)
- Arraste um video para `UM-CLICK.bat`
- Ou coloque o video na pasta `C:/Users/<usuario>/Desktop/Videos TikTok` e use o menu opcao `10`
- Ou pela linha de comando:
```powershell
powershell -ExecutionPolicy Bypass -File .\one-click.ps1 -VideoPath "C:\caminho\video.mp4" -Name "meu-video" -Mode both -ClipSeconds 20 -Fit blur -SubtitleLangs "pt,en,es" -BurnLang pt
```

### Parametros principais
- `-Mode both`: acha trechos interessantes **e** mantem continuacoes/partes do video
- `-Mode smart`: so trechos interessantes
- `-Mode parts`: so divisao sequencial (continuacoes)
- `-ClipSeconds 20`: tamanho de cada clipe
- `-Fit blur|pad|crop`: `blur` (padrao) = fundo desfocado + imagem nitida central sem barras pretas; `pad` = nao corta nada (barras pretas); `crop` = preenche 9:16 cortando as bordas
- `-SubtitleLangs pt,en,es`: idiomas das legendas
- `-BurnLang pt`: idioma da legenda queimada no video
- `-NoNarration`: pula a narracao neural
- `-NoPublish`: gera tudo sem enfileirar publicacao
- `-Publish`: publica automaticamente (conta logada no app, `SELF_ONLY`)

## Onde ficam os resultados
- `exports/<nome>-<timestamp>/`
  - clipes prontos
  - `*.srt` (legendas por idioma)
  - `caption.txt` (legenda com hashtags geradas automaticamente)
  - `hashtags.txt`
  - `clips-plan.json`
  - `subtitles-manifest.json`
  - `understanding.md` + `narration.md` + `transcript.srt`/`transcript.json` + `frames/` (Agente Narrador)
  - `narration-sync.json` (timestamps, ritmo e trechos de cada fala) e clipes `*-nar.mp4` (legenda queimada + narração sincronizada)
  - `project.json`

## Menu interativo
- `TikTokClipper.bat` abre menu com agentes (Automatico, Gravador, Cortes, Publicacao) e as opcoes:
  - `8` carregar videos da pasta
  - `9` ativar/desativar publicacao automatica
  - `10` modo automático: vigiar a pasta e processar tudo sozinho

## Modo automatico e narracao
- Coloque o video em `C:/Users/<usuario>/Desktop/Videos TikTok`.
- Menu opcao `10` (ou botao no painel web): o app detecta arquivos novos e roda cortes -> legendas -> narracao -> hashtags -> publicacao (se ativada na opcao 9).
- A etapa 2.5 (`tools_understand_video.py`) e automatica: extrai frames timestampados + transcricao completa e grava `understanding.md`, `transcript.srt`/`transcript.json` e `narration.md` com timestamps de cena. O Agente Narrador (`.opencode/agents/narrador.md`) tambem pode escrever `narration.md` em tabela com `Início | Fim | Narração pt-BR sugerida`.
- A etapa 3.5 (`tools_narrate_sync.py`) sintetiza **cada trecho** com `pt-BR-FranciscaNeural` (edge-tts), alinha o inicio ao corte de cena mais proximo, agrupa falas curtas sem criar monologo, usa o ritmo mais natural que caiba (ate `+20%` + `atempo` suave, **sem cortar texto**), abaixa o audio original para `config.json → narration.originalVolume` (padrao `0.08`), reserva `0,30 s` de respiro final e **re-queima uma unica legenda sincronizada** (`*.sync.pt.srt`, zona segura acima da UI do TikTok). O detalhamento (e eventuais `warnings`) fica em `narration-sync.json`; `tools_finalize_pack.py` consolida o texto falado em `caption.txt`/`hashtags.txt` (UTF-8 sem BOM).
- `narrate.ps1` / `tools_edge_tts.py` continuam disponiveis para sintese avulsa de um texto.
- O entendimento do video usa a skill/repo `video-understanding` em `repos/`.

## Carregar vídeos da pasta "Videos TikTok" (Área de Trabalho)
- Menu: opção **8) Carregar videos da pasta 'Videos TikTok'**.
- Painel web: botão **Carregar vídeos da pasta "Videos TikTok"**.
- O script `load-desktop-videos.ps1` lista `.mp4/.mov/.mkv/.avi/.webm/.m4v`, você escolhe o número ou digita `t` para processar todos com o fluxo completo (`one-click.ps1`).
- Pasta configurada em `config.json`: `videoSourceFolder` (padrão: `C:/Users/<usuario>/Desktop/Videos TikTok`).
- Também há a opção `o` para apenas abrir a pasta.

## Login no TikTok pelo navegador (dentro do app)
- No painel web (`run-app.ps1` / `TikTokClipper.bat` -> opcao 5): clique em **Abrir login do TikTok (dentro do app)**. Isso abre uma janela WebView2 encaixada no app.
- No menu do app: opcao **6) Abrir login do TikTok dentro do app** (WebView2; fallback para Chrome --app).
- A janela do TikTok tem uma **barra no topo** com: `← Voltar`, `→ Avançar`, `⟳ Recarregar`, `Login TikTok`, `Upload`, `☰ Menu do App`, `Voltar ao Menu` e `✕ Fechar`.
- `Menu do App` abre o menu completo em outra janela **sem fechar** o TikTok. `Voltar ao Menu` fecha a janela do TikTok e abre o menu.
- Atalho direto: `LOGIN-TIKTOK.bat` (chama `Login-TikTok.ps1`, que abre a janela interna).
- **Sem fallback externo:** o TikTok abre exclusivamente na janela WebView2 do app. Se o WebView2 falhar, o app exibe o erro internamente e nao abre Chrome/Edge/navegador padrao.
- Link oficial: https://www.tiktok.com/login?lang=pt-BR
- Upload manual: https://www.tiktok.com/upload?lang=pt-BR
- API/token de teste: https://developers.tiktok.com/login
- O app nao pede/exibe sua senha; ele apenas abre os sites oficiais no navegador.

## Publicacao automatica no TikTok (conta ja logada)
1. Abra o app pelo atalho `TikTok Clipper` na area de trabalho e faca login **uma unica vez** na janela WebView2 (perfil `%LOCALAPPDATA%\TikTokClipper\WebView2Data-Painel`).
2. Ative pelo menu: opção **9) Publicacao automatica: ATIVAR/DESATIVAR** (ou `set-publish.ps1 -Action toggle`). `config.json → publish.provider = "tiktok_web_session"` e `publish.privacyLevel = "SELF_ONLY"` (padrao: so voce ve).
3. Rode com `-Publish` ou use o modo automatico (opcao 10). `publish.ps1` apenas enfileira os clipes em `publish-queue.jsonl`; o agente `publish-session-agent.ps1`, dentro da **mesma janela logada**, envia o arquivo por CDP, preenche a legenda, seleciona `Somente você` e clica em Publicar. Se `Somente você` nao for encontrado, a publicacao e abortada por seguranca (nunca publica publico por acidente).
4. Acompanhe `publish-agent.log`, `publish-dom.json` e `publish-results.jsonl`.

**Alternativa (API oficial):** configure `publish.provider = "tiktok_official_api"` e salve o token em `.tiktok_token` (menu opcao 11 / painel web) ou `$env:TIKTOK_ACCESS_TOKEN`, com escopo `video.publish`. Nao e necessario para o modo padrao de sessao logada.

## Arquivos principais
- `one-click.ps1` -> fluxo completo (entrada -> cortes -> legendas -> narracao -> hashtags -> publicacao)
- `auto.ps1` -> fluxo alternativo com gravacao + narracao
- `watch-folder.ps1` -> vigia a pasta e processa videos novos sozinho
- `set-publish.ps1` -> ativa/desativa publicacao automatica
- `tools_understand_video.py` -> frames timestampados + transcricao -> `understanding.md` / `narration.md`
- `tools_narrate_sync.py` -> narração neural feminina sincronizada por cena + re-queima da legenda + mix FFmpeg (`narration-sync.json`)
- `tools_finalize_pack.py` -> consolida `caption.txt`/`hashtags.txt` a partir da narração final (sem BOM)
- `narrate.ps1` / `tools_edge_tts.py` -> sintese neural feminina avulsa (edge-tts)
- `tools_smart_clips.py` -> deteccao de partes interessantes e cortes
- `tools_make_pack.py` -> transcricao, traducao, SRT, legenda queimada, caption/hashtags
- `tools_publish_tiktok.py` -> chamada a TikTok Content Posting API (alternativa)
- `publish.ps1` -> enfileira clipes (sessao logada) ou chama a API oficial
- `publish-session-agent.ps1` -> agente dentro da janela WebView2 logada (CDP + JS, `SELF_ONLY`)
- `Login-TikTok.ps1` -> janela unica WebView2 (TikTok dentro do app, perfil com sessao)
- `record.ps1`, `clip.ps1`, `make-clips.ps1` -> utilitarios
