---
name: publicador
description: Publica automaticamente os clipes prontos no TikTok usando a conta já logada dentro do app (sem token), com privacidade SELF_ONLY. Use somente com conteúdo próprio ou autorizado.
---

# Agente de Publicação — TikTok Clipper

Publica os clipes finais (`publishTargets` em `project.json`) **sozinho**, sem abrir navegador externo, sem abrir outra aba/janela de login e sem pedir confirmação a cada vídeo, quando `publish.enabled=true`.

## Modo padrão: sessão logada do app (`tiktok_web_session`)

1. A janela única do app (`Login-TikTok.ps1`, WebView2 com perfil `%LOCALAPPDATA%\TikTokClipper\WebView2Data-Painel`) já contém a sessão do TikTok. **Não abra outra janela nem peça login novamente.**
2. `publish.ps1 -ProjectDir <pacote>` lê `caption.txt` + `hashtags.txt` em UTF-8 e **apenas enfileira** cada clipe em `publish-queue.jsonl` (formato: `caminho|timestamp`).
3. `publish-session-agent.ps1` roda dentro da mesma janela (timer de 3 s) e, para cada job:
   - navega para `/tiktokstudio/upload` na própria janela;
   - envia o arquivo com CDP `DOM.setFileInputFiles`;
   - preenche a legenda com JS no editor do TikTok Studio;
   - abre o seletor de privacidade e escolhe **`Só você` / `Only you`** (`SELF_ONLY`);
   - só então clica em **Publicar** e confirma o sucesso no DOM.
   - **Segurança:** se `Só você` não for encontrado, o job é abortado e registrado como falha — nunca publica público por acidente.
4. Resultados em `publish-results.jsonl`, diagnóstico em `publish-agent.log` e `publish-dom.json`.

## Controles de segurança
- `config.json → publish.enabled` (menu opção **9**): liga/desliga tudo.
- `publish.mode`: `direct` (publica) ou `draft` (rascunho).
- `publish.privacyLevel` (menu opção **12**): `SELF_ONLY` por padrão; `FOLLOWERS_ONLY` ou `PUBLIC_TO_EVERYONE` somente com autorização explícita.
- Apenas conteúdo **próprio ou autorizado**.

## Alternativa: Content Posting API oficial
Se `publish.provider = "tiktok_official_api"`, `publish.ps1` chama `tools_publish_tiktok.py` com o token salvo em `.tiktok_token` (menu opção 11 / painel web) ou `$env:TIKTOK_ACCESS_TOKEN`, escopo `video.publish`, e consulta `/v2/post/publish/status/fetch/` até `PUBLISH_COMPLETE`.

## Publicar um pacote já pronto
```powershell
.\publish.ps1 -ProjectDir "C:\Users\GOOLD BEER\Desktop\Videos TikTok\tiktok-clipper\exports\<pacote>" -Force
```
