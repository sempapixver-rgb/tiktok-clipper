# AGENTS.md — TikTok Clipper

Este é o diretório **canônico** do app local TikTok Clipper (Windows + PowerShell + Python 3.11 + FFmpeg). Todo código, execução, saída, agente e skill deste fluxo vivem aqui.

## Pastas canônicas

| Finalidade | Caminho |
|---|---|
| Entrada de vídeos | `C:\Users\GOOLD BEER\Desktop\Videos TikTok` |
| Código, app e saída | `C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper` |
| Gravações de tela/brutas | `C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper\recordings` |
| Clipes finais/publicáveis | `C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper\exports\<nome>-<timestamp>` |
| Entendimento, frames, roteiros e narração intermediária | `C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper\projects\<nome>` |
| Agentes | `C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper\.opencode\agents` |
| Skills | `C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper\.opencode\skills` |
| Repositórios clonados | `C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper\repos` |
| Histórico de execuções/publicações | `C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper\HISTORICO.md` |

O `<timestamp>` dos pacotes segue o formato usado por `auto.ps1`: `yyyyMMdd-HHmmss` (ex.: `meu-video-20261221-143012`). Use `<nome>` como slug curto, sem acentos, para ligar `projects/<nome>` ao pacote `exports/<nome>-<timestamp>`.

## Regra de ouro: nunca escrever na pasta antiga

`C:\Users\GOOLD BEER\Desktop\pdf ex` é legado. **Nada deve ser salvo, modificado ou gerado lá.** Ela serve apenas como origem de agentes já migrados. Se precisar de algo lá, leia/copie para dentro do `tiktok-clipper`; nunca grave de volta.

## Regras de trabalho

- Para rodar scripts do app, use como diretório base `C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper`. Para tarefas de entendimento/narração, mude o cwd para `projects/<nome>` e referencie os scripts pelo caminho absoluto da raiz.
- Não altere `.ps1`, `.py`, `config.json`, `app.html` ou `README.md` sem pedido explícito do usuário. Outro processo pode estar editando esses arquivos.
- Resolva Python sempre com `. <root>\resolve-python.ps1; Resolve-PythonExe`. Resolva FFmpeg/FFprobe pelo `PATH` ou por `$env:LOCALAPPDATA\Microsoft\WinGet\Links\`.
- Use somente conteúdo próprio ou autorizado. Não processe, narre ou publique material protegido sem permissão.
- Publique por padrão como `SELF_ONLY` (apenas o próprio criador). A publicação automática dos agentes usa **a conta já logada na janela WebView2 única do app** (`publish.provider = "tiktok_web_session"`), sem abrir outra aba/janela de login nem exigir token de desenvolvedor; ligar/desligar em `publish.enabled` (menu opção 9). A Content Posting API oficial permanece como alternativa com token salvo apenas neste PC em `.tiktok_token` (ignorado pelo Git) ou em `TIKTOK_ACCESS_TOKEN`. Nunca exponha o token em logs ou no repositório.
- A narração é sincronizada por cena: `tools_narrate_sync.py` lê `narration.md`/`transcript.json`, sintetiza cada trecho com `pt-BR-FranciscaNeural`, posiciona no timestamp da cena, abaixa o áudio original (`narration.originalVolume`, padrão `0.08`) e preserva a legenda queimada; o relatório fica em `narration-sync.json`.
- Ao final de execuções relevantes, registre em `HISTORICO.md` (quando permitido): data, nome do projeto, pacote, etapas e resultado.
- Consulte `REPOSITORIOS.md` antes de adotar código de terceiros; respeite a licença de cada dependência.

## Agentes disponíveis

- `ad-copy.md` — roteiro/copy de anúncio curto
- `ad-storyboard.md` — storyboard cena a cena
- `ad-video.md` — agente principal de vídeo de propaganda
- `hyperframes-dev.md` — implementação/render com HyperFrames
- `tiktok-clipper.md` — operação do app local
- `narrador.md` — "assiste" o vídeo por frames + SRT, escreve `narration.md` com timing e apoia a narração sincronizada em `pt-BR-FranciscaNeural`
- `publicador.md` — publica automaticamente os clipes na sessão TikTok já logada do app (`SELF_ONLY`, log em `publish-results.jsonl`; API oficial como alternativa)

## Skills disponíveis

- `.opencode/skills/video-understanding` — frames com timestamp + transcrição → `understanding.md`
- `.opencode/skills/narracao-natural` — roteiro com timing + edge-tts + mix FFmpeg
- `.opencode/skills/publicacao-tiktok` — pacote, WebView2 ou API oficial

## Fluxo resumido

1. Coloque o vídeo em `C:\Users\GOOLD BEER\Desktop\Videos TikTok`.
2. Rode `auto.ps1` (ou grave em `recordings` com `record.ps1`).
3. Para entendimento detalhado/narração autoral, use as skills em `projects/<nome>`.
4. Clipes e metadados finais ficam em `exports/<nome>-<timestamp>`.
5. Os agentes publicam sozinhos via `publish.ps1` + `publish-session-agent.ps1` quando `publish.enabled=true`, usando a conta já logada na janela do app; se desativado, apenas enfileiram/aguardam sem publicar.
