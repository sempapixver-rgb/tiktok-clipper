---
name: narracao-natural
description: Escreve roteiro de narração pt-BR trecho a trecho com timing e gera narration.mp3 com edge-tts pt-BR-FranciscaNeural, mixando no vídeo com FFmpeg.
---

# narracao-natural — roteiro e voz neural feminina

Use esta skill depois de `video-understanding`: ela transforma `understanding.md` + `transcript.srt` em `narration.md`, sintetiza `narration.mp3` com `pt-BR-FranciscaNeural` e mistura o áudio no clipe 9:16.

## Regras

- Raiz: `C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper`.
- Trabalhe sempre com o diretório de trabalho no projeto: `projects/<nome>`.
- Nada em `C:\Users\GOOLD BEER\Desktop\pdf ex`.
- Não altere `.ps1`, `.py`, `config.json`, `app.html` ou `README.md`.
- Apenas texto próprio/autorizado. `edge-tts` usa o serviço online da Microsoft Edge: o texto enviado deve ser seu ou autorizado; não use para material protegido.
- Voz obrigatória: `pt-BR-FranciscaNeural`. Não troque por SAPI/offline e não use `-ForceSapi`. Se falhar, informe o erro.
- A duração da narração deve caber no clipe. Se não couber, encurte o texto.

## Preparar

```powershell
$root = 'C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper'
$nome = 'meu-video'
$proj = Join-Path $root "projects\$nome"
New-Item -ItemType Directory -Force -Path $proj | Out-Null
Set-Location $proj

. (Join-Path $root 'resolve-python.ps1')
$py    = Resolve-PythonExe
$ff    = if (Get-Command ffmpeg  -ErrorAction SilentlyContinue) { (Get-Command ffmpeg).Source  } else { Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffmpeg.exe' }
$probe = if (Get-Command ffprobe -ErrorAction SilentlyContinue) { (Get-Command ffprobe).Source } else { Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffprobe.exe' }
```

Entradas esperadas em `projects/<nome>`: `understanding.md`, `transcript.srt`, `frames/index.tsv` e o clipe a narrar (`clip.mp4` ou `exports/<nome>-<timestamp>/...`). Se o clipe estiver em `exports`, copie-o para o projeto com outro nome (por exemplo `clip.mp4`) para não sobrescrever o pacote final.

## 1. Escrever `narration.md`

Leia `understanding.md`, `transcript.srt` e os frames citados. Escreva um trecho por trecho, com tempo de início/fim, imagem observada, fala original e narração proposta.

```markdown
# Narração — <nome>

- Voz: pt-BR-FranciscaNeural (edge-tts)
- Idioma: pt-BR
- Duração alvo: <segundos do clipe>
- Autorização: conteúdo próprio/autorizado

| # | Início | Fim | Duração | Frame | Imagem | Fala original | Narração pt-BR | Texto na tela | Notas |
|---|--------|-----|---------|-------|--------|---------------|----------------|---------------|-------|
| 1 | 00:00.0 | 00:02.4 | 2,4 s | frame-000000.jpg @ 0,0 s | ... | ... | ... | ... | gancho |
| 2 | 00:02.4 | 00:07.8 | 5,4 s | frame-002400.jpg @ 2,4 s | ... | ... | ... | ... | explicação |
```

Diretrizes de escrita:

- Ritmo: 2 a 2,5 palavras/segundo; ~35–55 palavras em um clipe de 20 s.
- Gancho nos primeiros 2 s; uma ideia por trecho; CTA somente se pedido.
- Narração natural, direta, em pt-BR. Prefira "você" e verbos no presente.
- Não repita hashtags, emojis, timestamps nem sintaxe Markdown no texto falado.
- Se a imagem corrigir a fala, narre o que a imagem comprova e registre a correção nas Notas.
- Use `[confirmar: ...]` para incertezas; nunca invente dado, preço ou promessa.
- Some as durações e confira se fecham com o clipe.

## 2. Gerar `narration.txt` (texto puro para TTS)

Crie `.\narration.txt` em UTF-8 apenas com as frases da coluna "Narração pt-BR", uma por linha, na ordem do roteiro. Exemplo:

```text
Olha só o que este app faz em vinte segundos.
Você grava a tela, ele corta no formato do TikTok e ainda escreve a legenda.
No final, o pacote já está pronto para publicar.
```

## 3. Instalar/verificar edge-tts e a voz neural

```powershell
# Instalação única no Python 3.11 do app
& $py -m pip install edge-tts

# Confirmar que a voz existe
& $py -m edge_tts --list-voices | Select-String 'pt-BR-FranciscaNeural'
```

## 4. Sintetizar `narration.mp3`

Use o wrapper do próprio app, que chama `edge_tts.Communicate` com a voz escolhida:

```powershell
& $py (Join-Path $root 'tools_edge_tts.py') `
  --text-file .\narration.txt `
  --voice pt-BR-FranciscaNeural `
  --out .\narration.mp3
```

Não use `narrate.ps1 -ForceSapi`. Se precisar testar a voz isoladamente com a CLI da lib:

```powershell
& $py -m edge_tts --voice pt-BR-FranciscaNeural --text "Teste de voz neural." --write-media .\voz-teste.mp3
```

Conferir a duração:

```powershell
& $probe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 .\narration.mp3
```

Se `narration.mp3` for maior que o clipe, reduza palavras em `narration.txt` e gere de novo. Se o comando falhar por rede/serviço, reporte; não substitua por voz local sem autorização.

## 5. Mixar no vídeo com FFmpeg

Preservando o áudio original como fundo (volume 0,35 para a narração):

```powershell
& $ff -y -i .\clip.mp4 -i .\narration.mp3 `
  -filter_complex "[1:a]volume=0.35[n];[0:a][n]amix=inputs=2:duration=first[a]" `
  -map 0:v -map "[a]" -c:v copy -c:a aac -shortest .\clip-nar.mp4
```

Com atraso de 1,5 s antes da narração (útil quando o trecho começa depois do início do arquivo):

```powershell
& $ff -y -i .\clip.mp4 -i .\narration.mp3 `
  -filter_complex "[1:a]adelay=1500|1500,volume=0.35[n];[0:a][n]amix=inputs=2:duration=first[a]" `
  -map 0:v -map "[a]" -c:v copy -c:a aac -shortest .\clip-nar.mp4
```

Duck do áudio original (0,18) com narração mais presente (0,45):

```powershell
& $ff -y -i .\clip.mp4 -i .\narration.mp3 `
  -filter_complex "[0:a]volume=0.18[orig];[1:a]volume=0.45[n];[orig][n]amix=inputs=2:duration=first[a]" `
  -map 0:v -map "[a]" -c:v copy -c:a aac -shortest .\clip-nar.mp4
```

Sem áudio original:

```powershell
& $ff -y -i .\clip.mp4 -i .\narration.mp3 `
  -filter_complex "[1:a]volume=1.0[a]" `
  -map 0:v -map "[a]" -c:v copy -c:a aac -shortest .\clip-nar.mp4
```

Conferir o resultado:

```powershell
& $probe -v error -show_entries stream=codec_type,width,height -show_entries format=duration -of json .\clip-nar.mp4
```

## Saída esperada

- `projects/<nome>/narration.md`
- `projects/<nome>/narration.txt`
- `projects/<nome>/narration.mp3` — `pt-BR-FranciscaNeural`
- `projects/<nome>/clip-nar.mp4` — quando o mix foi aplicado

Informe a duração da narração, trechos `[confirmar: ...]` e qualquer falha do `edge-tts`.
