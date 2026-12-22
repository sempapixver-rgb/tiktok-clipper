# TikTok Clipper (local) - automatico

App local (Windows + PowerShell + Python + FFmpeg) para **video proprio/autorizado**: voce envia UM video e ele:
- acha partes interessantes (por falas/palavras-chave; fallback: divisao em partes)
- faz cortes inteligentes + continuacoes do mesmo video
- formata tudo para TikTok (1080x1920, 9:16)
- gera legendas SRT em varios idiomas (pt/en/es por padrao), traduz e queima legenda no video
- cria **narracao neural natural em voz feminina** (edge-tts, `pt-BR-FranciscaNeural`) e mistura no clipe
- cria titulo/legenda e **hashtags automaticamente**
- prepara publicacao e, se autorizado/credenciais configuradas, publica pela TikTok Content Posting API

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
powershell -ExecutionPolicy Bypass -File .\one-click.ps1 -VideoPath "C:\caminho\video.mp4" -Name "meu-video" -Mode both -ClipSeconds 20 -Fit pad -SubtitleLangs "pt,en,es" -BurnLang pt
```

### Parametros principais
- `-Mode both`: acha trechos interessantes **e** mantem continuacoes/partes do video
- `-Mode smart`: so trechos interessantes
- `-Mode parts`: so divisao sequencial (continuacoes)
- `-ClipSeconds 20`: tamanho de cada clipe
- `-Fit pad|crop`: pad = nao corta nada, crop = preenche 9:16
- `-SubtitleLangs pt,en,es`: idiomas das legendas
- `-BurnLang pt`: idioma da legenda queimada no video
- `-NoNarration`: pula a narracao neural
- `-Publish`: publica automaticamente (requer autorizacao + TIKTOK_ACCESS_TOKEN)

## Onde ficam os resultados
- `exports/<nome>-<timestamp>/`
  - clipes prontos
  - `*.srt` (legendas por idioma)
  - `caption.txt` (legenda com hashtags geradas automaticamente)
  - `hashtags.txt`
  - `clips-plan.json`
  - `subtitles-manifest.json`
  - `narration.mp3` (narração neural) e clipes `*-nar.mp4` (com voz misturada)
  - `project.json`

## Menu interativo
- `TikTokClipper.bat` abre menu com agentes (Automatico, Gravador, Cortes, Publicacao) e as opcoes:
  - `8` carregar videos da pasta
  - `9` ativar/desativar publicacao automatica
  - `10` modo automático: vigiar a pasta e processar tudo sozinho

## Modo automatico e narracao
- Coloque o video em `C:/Users/<usuario>/Desktop/Videos TikTok`.
- Menu opcao `10` (ou botao no painel web): o app detecta arquivos novos e roda cortes -> legendas -> narracao -> hashtags -> publicacao (se ativada na opcao 9).
- O Agente Narrador (`.opencode/agents/narrador.md`) cruza frames e transcricao para escrever uma narracao detalhada; a voz e gerada por `tools_edge_tts.py` com `pt-BR-FranciscaNeural` (feminina, natural). Se edge-tts falhar, usa voz feminina local do Windows como fallback.
- A etapa 2.5 (`tools_understand_video.py`) e automatica: extrai frames timestampados + transcricao completa e grava `understanding.md`, `transcript.srt` e `narration.md` no projeto; `narrate.ps1` usa `narration.md` como roteiro (marcacoes de cena sao removidas antes da sintese).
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

## Publicacao automatica no TikTok
1. Crie/registre um app de teste no TikTok for Developers.
2. Obtenha access token com escopo `video.publish` (via OAuth do TikTok).
3. Defina no PowerShell:
```powershell
$env:TIKTOK_ACCESS_TOKEN = "SEU_TOKEN"
```
4. Ative pelo menu: opção **9) Publicacao automatica: ATIVAR/DESATIVAR** (ou `set-publish.ps1 -Action toggle`).
   Isso liga `publish.enabled` e desliga a confirmacao manual para o fluxo ser realmente automatico.
5. Rode com `-Publish` ou use o modo automatico (opcao 10).

Se nao houver token/credenciais, o app gera tudo e abre o upload dentro do app (nao publica sozinho).

## Arquivos principais
- `one-click.ps1` -> fluxo completo (entrada -> cortes -> legendas -> narracao -> hashtags -> publicacao)
- `auto.ps1` -> fluxo alternativo com gravacao + narracao
- `watch-folder.ps1` -> vigia a pasta e processa videos novos sozinho
- `set-publish.ps1` -> ativa/desativa publicacao automatica
- `narrate.ps1` / `tools_edge_tts.py` -> narração neural feminina (edge-tts)
- `tools_smart_clips.py` -> deteccao de partes interessantes e cortes
- `tools_make_pack.py` -> transcricao, traducao, SRT, legenda queimada, caption/hashtags
- `tools_publish_tiktok.py` -> chamada a TikTok Content Posting API
- `publish.ps1` -> orquestra publicacao autorizada
- `record.ps1`, `clip.ps1`, `make-clips.ps1` -> utilitarios
- `Login-TikTok.ps1` -> janela WebView2 (TikTok dentro do app)
