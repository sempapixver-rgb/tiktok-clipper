---
name: publicacao-tiktok
description: Prepara o pacote em exports/<nome>-<timestamp>, valida o MP4 9:16 e publica no TikTok pela janela WebView2 do app ou pela API oficial com token.
---

# publicacao-tiktok — do pacote ao TikTok

Use esta skill ao final do fluxo. Ela cobre duas rotas: **upload manual na janela WebView2 do app** (padrão) e **API oficial com token** (somente com autorização e credenciais aprovadas).

## Regras

- Raiz: `C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper`.
- Pacote final: `exports/<nome>-<yyyyMMdd-HHmmss>`.
- Nada deve ser salvo em `C:\Users\GOOLD BEER\Desktop\pdf ex`.
- Não altere `.ps1`, `.py`, `config.json`, `app.html` ou `README.md`. Para habilitar publicação automática, **peça ao usuário** para ajustar `config.json`; não faça isso por conta própria.
- Apenas conteúdo próprio/autorizado. Não republicue filmes, séries ou vídeos de terceiros sem permissão.
- Credenciais: digite login/senha **somente** na página oficial `tiktok.com` dentro da janela WebView2. O app não pede senha. Nunca salve token em arquivo versionado.
- Sem token/API aprovada, o fluxo termina no pacote pronto e na janela de upload manual.
- Publique como rascunho/`SELF_ONLY` por padrão; altere para `direct`/público só com confirmação explícita.

## Preparar o pacote (caminho recomendado)

`auto.ps1` já gera clipes 9:16, legendas pt/en/es, caption, narração e `project.json`:

```powershell
$root  = 'C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper'
$video = 'C:\Users\GOOLD BEER\Desktop\Videos TikTok\meu-video.mp4'

powershell -NoProfile -ExecutionPolicy Bypass -File "$root\auto.ps1" `
  -VideoPath $video `
  -Name 'meu-video' `
  -ClipSeconds 20 `
  -Fit pad `
  -SourceLang auto `
  -SubtitleLangs 'pt,en,es' `
  -BurnLang pt
```

O pacote fica em `exports\meu-video-<timestamp>`. localize o mais recente:

```powershell
$pkg = Get-ChildItem (Join-Path $root 'exports') -Directory |
  Sort-Object LastWriteTime -Descending |
  Select-Object -First 1
$pkg.FullName
Get-ChildItem $pkg.FullName | Select-Object Name,Length
```

Se o pacote já existir, apenas use `$pkg`. Para refazer legendas/queima sem rodar o pipeline inteiro:

```powershell
. (Join-Path $root 'resolve-python.ps1')
$py = Resolve-PythonExe
& $py "$root\tools_make_pack.py" `
  --project-dir $pkg.FullName `
  --source-lang auto `
  --targets pt,en,es `
  --model small `
  --burn-lang pt `
  --keywords 'meu app, dica, novidade'
```

`tools_make_pack.py` gera `subtitles-manifest.json`, SRTs e `.sub.<lang>.mp4`; o `project.json` é criado pelo `auto.ps1`. Se você montou o pacote manualmente, crie/ajuste `project.json` com `publishTargets` apontando para os MP4s finais antes de publicar.

## Validar o pacote

```powershell
$meta = Get-Content (Join-Path $pkg.FullName 'project.json') -Raw | ConvertFrom-Json
$meta | Select-Object name,createdAt,status,publishTargets,captionFile,hashtagsFile

$target = if (@($meta.publishTargets).Count -gt 0) { @($meta.publishTargets)[0] } else { @($meta.clips)[0] }
$clipPath = Join-Path $pkg.FullName $target
Test-Path $clipPath

$ffprobe = if (Get-Command ffprobe -ErrorAction SilentlyContinue) { (Get-Command ffprobe).Source } else { Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\ffprobe.exe' }
& $ffprobe -v error -select_streams v:0 `
  -show_entries stream=codec_name,width,height,r_frame_rate `
  -show_entries format=duration `
  -of json $clipPath
```

Confira: 1080x1920 (9:16), `status = ready`, `caption.txt`/`hashtags.txt` presentes e duração coerente. A legenda enviada à API é limitada a 2200 caracteres por `tools_publish_tiktok.py`.

```powershell
Get-Content (Join-Path $pkg.FullName 'caption.txt') -Encoding UTF8
Get-Content (Join-Path $pkg.FullName 'hashtags.txt') -Encoding UTF8
```

## Rota A — WebView2 dentro do app (padrão)

Abra diretamente a janela de upload oficial:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$root\Login-TikTok.ps1" `
  -Url "https://www.tiktok.com/upload?lang=pt-BR"
```

Ou abra o menu e use a opção 6 (login) / opção 5 (painel web → "Abrir login do TikTok (dentro do app)"):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$root\TikTokClipper.ps1"
```

Na janela do TikTok, use a barra superior: **Voltar, Avançar, Recarregar, Login, Upload, Menu do App, Voltar ao Menu, Fechar**. Se WebView2 não estiver disponível, o script abre o Chrome em modo `--app`; nesse caso também é uma janela separada, sem credenciais no app.

Passos manuais:

1. Clique em **Upload** na barra da janela.
2. Selecione o MP4 indicado em `project.json → publishTargets` dentro de `exports/<nome>-<timestamp>`.
3. Cole o texto de `caption.txt` (com as hashtags de `hashtags.txt`).
4. Escolha visibilidade/privacidade e confira a capa e os direitos de uso da mídia.
5. Publique somente após conferir tudo. O app não automatiza cliques dentro do site.

Para login: use `https://www.tiktok.com/login?lang=pt-BR`. Para criar token: `https://developers.tiktok.com/login`. Digite dados apenas nesses sites oficiais.

## Rota B — API oficial com token

Pré-requisitos: app no TikTok for Developers aprovado com escopo `video.publish` e token de usuário válido. Peça ao usuário para definir `publish.enabled = true` no `config.json` se for usar `publish.ps1`.

```powershell
# Token apenas na sessão atual; nunca escreva em arquivo do projeto.
$env:TIKTOK_ACCESS_TOKEN = 'SEU_TOKEN'

powershell -NoProfile -ExecutionPolicy Bypass -File "$root\publish.ps1" `
  -ProjectDir $pkg.FullName
```

`publish.ps1` usa `publish.mode` (`draft` por padrão), `privacyLevel` (`SELF_ONLY` por padrão), pede `SIM` quando `requireConfirmation` está ativo e grava `publish-results.jsonl` no pacote. Sem token, ele não publica.

Equivalente chamando a ferramenta diretamente:

```powershell
. (Join-Path $root 'resolve-python.ps1')
$py = Resolve-PythonExe

$caption = (Get-Content (Join-Path $pkg.FullName 'caption.txt') -Raw)
$clips = @($meta.publishTargets)
if ($clips.Count -eq 0) { $clips = @($meta.clips) }

foreach ($clip in $clips) {
  & $py "$root\tools_publish_tiktok.py" `
    --video (Join-Path $pkg.FullName $clip) `
    --caption $caption `
    --mode draft `
    --privacy-level SELF_ONLY `
    --token-env TIKTOK_ACCESS_TOKEN
}
```

O `--mode direct` publica imediatamente; use somente com autorização explícita. O token é lido de `$env:TIKTOK_ACCESS_TOKEN` por padrão; não mude isso para um valor fixo no código.

## Conferir resultado e histórico

```powershell
Get-Content (Join-Path $pkg.FullName 'publish-results.jsonl') -Encoding UTF8
```

Trate `ok: true` com `publish_id` como publicado/iniciado. Com `ok: false`, `status >= 300` ou resultado ausente, **não** afirme que publicou: informe o erro ao usuário.

Quando houver registro permitido, acrescente uma linha em `HISTORICO.md` na raiz do projeto com: data, `<nome>`, pacote usado, rota (WebView2/API), `mode`, `privacyLevel` e `publish_id`/resultado.

## Saída esperada

- Pacote validado em `exports/<nome>-<timestamp>`.
- Upload manual na janela WebView2 do app **ou** `publish-results.jsonl` com `publish_id` via API.
- Nenhuma credencial salva no repositório e nenhum arquivo gravado em `pdf ex`.
