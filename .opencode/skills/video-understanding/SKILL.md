---
name: video-understanding
description: Extrai frames com timestamp e transcrição SRT de um vídeo local, correlaciona imagem e fala e escreve projects/<nome>/understanding.md no TikTok Clipper.
---

# video-understanding — entender um vídeo antes de cortar ou narrar

Use esta skill quando precisar "assistir" um vídeo de forma reproduzível: extrair imagens com o instante exato, ler a fala com `transcript.srt` e produzir `understanding.md` com evidências citáveis.

## Regras

- Raiz canônica: `C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper`.
- Vídeos de entrada ficam em `C:\Users\GOOLD BEER\Desktop\Videos TikTok`.
- Notes/roteiros ficam em `projects/<nome>`. Nada deve ser salvo em `C:\Users\GOOLD BEER\Desktop\pdf ex`.
- Não altere `.ps1`, `.py`, `config.json`, `app.html` ou `README.md`.
- Apenas conteúdo próprio/autorizado. Se não conseguir inspecionar um frame, diga isso; nunca invente descrição visual.
- Prefira processamento local/offline. Modos BYOK que enviam mídia para serviços externos exigem autorização explícita.

## Preparar o projeto

```powershell
$root  = 'C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper'
$nome  = 'meu-video'
$video = 'C:\Users\GOOLD BEER\Desktop\Videos TikTok\meu-video.mp4'
$proj  = Join-Path $root "projects\$nome"
New-Item -ItemType Directory -Force -Path $proj | Out-Null
Set-Location $proj

. (Join-Path $root 'resolve-python.ps1')
$py    = Resolve-PythonExe
$ff    = if (Get-Command ffmpeg  -ErrorAction SilentlyContinue) { (Get-Command ffmpeg).Source  } else { Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffmpeg.exe' }
$probe = if (Get-Command ffprobe -ErrorAction SilentlyContinue) { (Get-Command ffprobe).Source } else { Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffprobe.exe' }
```

## 1. Metadados

```powershell
& $probe -v error `
  -show_entries format=duration:stream=index,codec_type,width,height,r_frame_rate `
  -of json $video | Set-Content -Encoding UTF8 .\metadata.json

Get-Content -Encoding UTF8 .\metadata.json
```

## 2. Frames com timestamp no nome

Cada JPEG recebe o timestamp em milissegundos. `frames/index.tsv` é o mapa frame → tempo.

```powershell
$dur = [double](& $probe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 $video)
$passo = 2.0    # 1.0 para vídeos com cortes rápidos; 3.0 para talking-head longo

New-Item -ItemType Directory -Force .\frames | Out-Null
"frame`t.timestamp_seg" | Set-Content -Encoding UTF8 .\frames\index.tsv

for ($t = 0.0; $t -lt $dur; $t += $passo) {
  $ss  = $t.ToString('0.000', [System.Globalization.CultureInfo]::InvariantCulture)
  $ms  = [int][math]::Round($t * 1000)
  $img = 'frame-{0:000000}.jpg' -f $ms
  & $ff -y -ss $ss -i $video -frames:v 1 -vf "scale='min(720,iw)':-2" -q:v 2 (Join-Path .\frames $img) 2>$null
  if (Test-Path (Join-Path .\frames $img)) {
    "$img`t$ss" | Add-Content -Encoding UTF8 .\frames\index.tsv
  }
}

Get-Content -Encoding UTF8 .\frames\index.tsv
```

Se o importante estiver em texto pequeno (tela de app, terminal, planilha), troque `min(720,iw)` por `min(1080,iw)` ou use `$passo = 1.0`.

## 3. Transcrição

```powershell
& $py (Join-Path $root 'tools_subtitles.py') `
  --input $video `
  --outdir . `
  --base-name transcript `
  --source-lang auto `
  --targets pt,en,es `
  --model small

# O gerador escreve transcript.<idioma>.srt; normalize para transcript.srt.
$srt = Get-ChildItem .\transcript.*.srt |
  Where-Object { $_.Name -ne 'transcript.srt' } |
  Sort-Object Name |
  Select-Object -First 1
if ($srt) { Copy-Item -LiteralPath $srt.FullName -Destination .\transcript.srt -Force }

Get-Content -Encoding UTF8 .\transcript.srt
```

Dependências: `faster-whisper` (ou `whisper`) e `deep-translator`. Se faltar, rode `setup.bat` na raiz do app ou instale no Python resolvido por `Resolve-PythonExe`.

## 4. Correlacionar imagem e fala

Percorra `frames/index.tsv` em ordem. Para cada linha:

1. Leia o JPEG com uma ferramenta de leitura de imagem disponível.
2. Encontre o cue de `transcript.srt` cujo intervalo contém o timestamp (tolerância ±0,5 s).
3. Escreva o que aparece, o que é dito e se um complementa/corrige o outro.
4. Registre texto na tela separadamente da fala.
5. Marque `frame não inspecionado` quando não houver leitura visual.
6. Use citações como `frame-002500.jpg @ 2,500 s` e `transcript.srt 00:00:02,400 --> 00:00:05,100`.

## 5. Escrever `understanding.md`

Salve em `projects/<nome>/understanding.md`:

```markdown
# Understanding: <nome>

**Resumo:** 2 a 4 frases sobre o que é o vídeo e para que serve.

**Origem:** <caminho do vídeo>
**Duração:** <metadata.json>
**Autorização:** própria/autorizada

## Linha do tempo

| Tempo | Frame | Imagem / texto na tela | Fala (transcript.srt) | Relação imagem↔fala | Confiança |
|-------|-------|------------------------|-----------------------|---------------------|-----------|
| 0,000 s | frame-000000.jpg | ... | ... | complementa / corrige / contradiz | alta |
| 2,500 s | frame-002500.jpg | ... | ... | ... | média |

## Visuais-chave
- 2,500 s — ... (evidência: frame-002500.jpg)
- 7,000 s — ... (evidência: frame-007000.jpg)

## Conclusões e detalhes acionáveis
- ...
- ...

## Transcrição corrigida
- 00:00:04,100 — "termo ouvido" → "termo correto" (confirmado no frame frame-004000.jpg)

## Lacunas
- [confirmar: ...]
- frame não inspecionado: ...
```

A qualidade do `understanding.md` depende de **ler cada frame contra o SRT**, não apenas resumir a transcrição.

## Alternativa com o repo clonado (MIT)

O clone shallow já está em:

```text
C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper\repos\video-understanding
```

Leia `repos\video-understanding\README.md` antes de usar. Em ambiente com Bash/WSL e as dependências locais:

```bash
cd "/c/Users/GOOLD BEER/Desktop/Videos TikTok/tiktok-clipper/repos/video-understanding"
chmod +x video-understanding.sh
./video-understanding.sh "/c/Users/GOOLD BEER/Desktop/Videos TikTok/meu-video.mp4" --interval 2s --name meu-video
```

A ferramenta gera `<nome>_understand/` com `frames/`, `transcript.srt`, `manifest.json` e `AGENT.md`. Copie esses arquivos para `projects/<nome>/` e siga as etapas 4 e 5 acima. Não edite o repo clonado.

Atenção: `VU_PROFILE=byok` envia a mídia para serviços externos (xAI/Mux). Use somente com autorização; o modo `local` é o padrão e não envia nada.

## Saída esperada

- `projects/<nome>/metadata.json`
- `projects/<nome>/frames/*.jpg`
- `projects/<nome>/frames/index.tsv`
- `projects/<nome>/transcript.srt` (e as variações pt/en/es)
- `projects/<nome>/understanding.md`
