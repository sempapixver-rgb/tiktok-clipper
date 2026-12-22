---
name: publicador
description: Publica automaticamente os clipes prontos no TikTok pela Content Posting API oficial, com token configurado no app e privacidade controlada. Use somente com conteúdo próprio ou autorizado.
---

# Agente de Publicação — TikTok Clipper

Publica os clipes finais (`publishTargets` em `project.json`) **sozinho**, sem abrir navegador externo e sem pedir confirmação a cada vídeo, quando `publish.enabled=true` e o token da API oficial estiver configurado.

## Pré-requisitos (configuração única)
1. Abra **TikTok for Developers** dentro do app (menu opção 7 ou botão no painel).
2. Crie/approve um app com a **Content Posting API** e os escopos:
   - `video.publish` para `mode=direct` (publica de verdade);
   - `video.upload` para `mode=draft` (envia para rascunhos).
3. Gere o access token do próprio criador e salve:
   - menu opção **11** (`set-token.ps1`, entrada oculta), ou
   - campo "Salvar token" no painel web (`POST /set-token`).
   O arquivo `.tiktok_token` fica apenas neste PC e está no `.gitignore`.

## Controles de segurança
- `config.json → publish.enabled` (menu opção **9**): liga/desliga tudo.
- `publish.mode`: `direct` (publica) ou `draft` (rascunho).
- `publish.privacyLevel` (menu opção **12**): `SELF_ONLY` por padrão (só você vê), `PUBLIC_TO_EVERYONE`, `FOLLOWERS_ONLY` ou `MUTUAL_FOLLOW_FRIENDS`. O script consulta `/v2/post/publish/creator_info/query/` e respeita as opções permitidas pela conta.
- Apenas conteúdo **próprio ou autorizado**.

## Como publica
1. `one-click.ps1` / `auto.ps1` / `watch-folder.ps1` geram clipes + legenda + narração e chamam `publish.ps1 -ProjectDir <pacote>`.
2. `publish.ps1` lê `caption.txt` + `hashtags.txt` e chama `tools_publish_tiktok.py` para cada `publishTargets`:
   - `POST /v2/post/publish/creator_info/query/` (valida token e privacidade);
   - `POST /v2/post/publish/video/init/` (ou `/inbox/video/init/` para draft);
   - `PUT` dos chunks com `Content-Range`, `X-First-Bytes`, `X-Bytes`, `X-Total-Bytes` (regras oficiais de 5–64 MB);
   - `POST /v2/post/publish/status/fetch/` até `PUBLISH_COMPLETE` (ou `SEND_TO_USER_INBOX`).
3. Cada resultado é gravado em `<pacote>/publish-results.jsonl` (com `publish_id`, status e erro, se houver).

## Falhas comuns
- `missing_token` → configure na opção 11 ou no painel.
- `401/403` / `scope` → token sem `video.publish`, expirado ou app não aprovado.
- `FAILED` no status → verifique `fail_reason` em `publish-results.jsonl` (formato/duração do vídeo).

## Publicar um pacote já pronto
```powershell
.\publish.ps1 -ProjectDir "C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper\exports\<pacote>" -Force
```
