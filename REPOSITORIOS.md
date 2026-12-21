# REPOSITORIOS.md

Referências de projetos de terceiros úteis ao fluxo do TikTok Clipper. Use este arquivo antes de copiar código ou adotar uma técnica: cada projeto tem sua própria licença.

Licenças conferidas nas páginas públicas/READMEs dos repositórios em 21/12/2026 (a API do GitHub retornou 403, então a conferência foi feita pelas páginas dos repositórios e pelo clone local quando disponível).

| Projeto | Link | Licença | Para que serve no nosso fluxo | Status local |
|---|---|---|---|---|
| stevederico/video-understanding | https://github.com/stevederico/video-understanding | MIT | Extrai **frames com timestamp** (nome do arquivo = instante exato) + `transcript.srt`/`segments.json` e guia o agente a escrever `understanding.md` correlacionando imagem e fala. Etapa 1 mecânica (ffmpeg + Whisper local), etapa 2 analítica. | Clonado shallow em `repos\video-understanding` |
| CosmoJelly/short-form-video-generator | https://github.com/CosmoJelly/short-form-video-generator | MIT | Pipeline local de vídeos curtos: roteiro, narração XTTS-v2, Whisper para legendas e render vertical 1080×1920 com FFmpeg. Serve de referência para o pipeline local; nosso app usa `edge-tts` por padrão. | Não clonado |
| vincentsch/explainroo | https://github.com/vincentsch/explainroo | MIT | Estúdio de explainer videos comandado por agente: `script.md` + `scenes.js`, voz local Kokoro, timing por Whisper, render com Chrome/FFmpeg. Útil como referência para roteiro com timing, checagem de frames e corte por palavras (`explainroo check`, `verify`, `cut`). | Não clonado |
| HKUDS/VideoAgent | https://github.com/HKUDS/VideoAgent | MIT | Framework agêntico para **entendimento, edição e remake** de vídeo: detecção de cenas, transcrição, narração e edição em linguagem natural. Referência para seleção de trechos e linha do tempo. O modo Light usa OpenRouter/OpenAI-compatible; enviar mídia só com autorização. | Não clonado |
| D2I-ai/Qwen-VL-Narrator | https://github.com/D2I-ai/Qwen-VL-Narrator | Apache-2.0 | Modelo Qwen2-VL 7B especializado em **descrição fina de clipes**: personagens, cenário, ações, planos, iluminação e transições. Pode enriquecer `understanding.md` quando houver GPU; não processa áudio, então use junto com o SRT. | Não clonado |
| HUANGCHIHHUNGLeo/claude-real-video | https://github.com/HUANGCHIHHUNGLeo/claude-real-video | MIT | CLI `crv`: keyframes cientes de cena com deduplicação, timestamps reais por frame, transcrição local Whisper e `MANIFEST.txt` para o agente "assistir" o vídeo. Excelente alternativa/complemento à extração fixa de frames. | Não clonado |
| rany2/edge-tts (biblioteca `edge-tts`) | https://github.com/rany2/edge-tts | GPL-3.0 | Biblioteca/CLI Python para as vozes neurais online do Microsoft Edge, sem chave de API. É a base de `tools_edge_tts.py` e da voz `pt-BR-FranciscaNeural`. O texto é enviado ao serviço online da Microsoft; use apenas conteúdo próprio/autorizado e respeite a GPL-3.0. | Instalada via `pip` quando `setup.bat`/`narrate.ps1` preparam o ambiente |

## Clone já realizado

O comando abaixo foi executado com sucesso (shallow, `--depth 1`):

```powershell
git clone --depth 1 https://github.com/stevederico/video-understanding.git `
  "C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper\repos\video-understanding"
```

Se precisar refazer em outra máquina:

```powershell
$dest = 'C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper\repos\video-understanding'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
git clone --depth 1 https://github.com/stevederico/video-understanding.git $dest
```

## Como usar no fluxo

1. **Entender o vídeo:** `video-understanding` (clone local) ou a skill `.opencode/skills/video-understanding` gera frames + `transcript.srt` → `projects/<nome>/understanding.md`.
2. **Melhorar descrição visual (opcional):** `claude-real-video` para keyframes deduplicados ou `Qwen-VL-Narrator` para descrição fina; `VideoAgent` para cenas/linha do tempo.
3. **Roteiro e narração:** skill `.opencode/skills/narracao-natural` usa `understanding.md` + `edge-tts` (`pt-BR-FranciscaNeural`) → `narration.md` e `narration.mp3`.
4. **Pipeline/vídeo curto:** `short-form-video-generator` e `explainroo` servem de referência; não substituem o app local sem revisão.
5. **Publicação:** skill `.opencode/skills/publicacao-tiktok` prepara `exports/<nome>-<timestamp>` e publica via WebView2 ou API oficial.

## Observações de licença

- MIT/Apache-2.0 são compatíveis com uso local e modificação, mantendo os avisos de copyright conforme cada `LICENSE`.
- `edge-tts` é **GPL-3.0**: se você distribuir um binário/derivado que o incorpora, revise as obrigações da GPL. No app, ele é uma dependência Python instalada via `pip`.
- `Qwen-VL-Narrator` é Apache-2.0; o modelo associado pode ter termos próprios na Hugging Face — confira antes de uso comercial.
- Nenhum repositório aqui autoriza republicar conteúdo de terceiros. Use apenas mídia própria/autorizada.
