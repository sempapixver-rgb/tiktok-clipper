"""Publica clipes no TikTok pela Content Posting API oficial (conteudo proprio/autorizado).

Modos:
  direct -> publica o video com --privacy-level (ex.: SELF_ONLY)
  draft  -> envia para a caixa de entrada/rascunhos do criador

Requer access token com escopo video.publish (direct) ou video.upload (draft),
em TIKTOK_ACCESS_TOKEN ou no arquivo indicado por --token-file.
Referencia: developers.tiktok.com Content Posting API (2026).
"""
import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

API_BASE = 'https://open.tiktokapis.com'
CHUNK_SIZE = 10 * 1024 * 1024  # 10 MB (entre 5 MB e 64 MB)
MIN_CHUNK = 5 * 1024 * 1024


def http_json(method, url, token, payload=None, timeout=90):
    data = None
    headers = {'Authorization': f'Bearer {token}'}
    if payload is not None:
        data = json.dumps(payload).encode('utf-8')
        headers['Content-Type'] = 'application/json; charset=UTF-8'
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            body = r.read().decode('utf-8', errors='replace')
            return r.status, (json.loads(body) if body else {})
    except urllib.error.HTTPError as e:
        body = e.read().decode('utf-8', errors='replace')
        try:
            return e.code, json.loads(body)
        except Exception:
            return e.code, {'raw': body}
    except Exception as e:
        return 0, {'error': {'code': 'network_error', 'message': str(e)}}


def error_info(resp):
    err = resp.get('error', {}) if isinstance(resp, dict) else {}
    if isinstance(err, dict):
        return err.get('code'), err.get('message')
    return None, str(err)


def plan_chunks(size):
    """Plano de chunks segundo as regras oficiais da API."""
    if size < MIN_CHUNK:
        return size, 1
    chunk_size = CHUNK_SIZE
    total = max(1, size // chunk_size)
    return chunk_size, total


def upload_chunks(upload_url, video_path, chunk_size, total_chunks):
    size = os.path.getsize(video_path)
    with open(video_path, 'rb') as f:
        for index in range(total_chunks):
            start = index * chunk_size
            last = size - 1 if index == total_chunks - 1 else (start + chunk_size - 1)
            chunk = f.read(last - start + 1)
            if not chunk:
                break
            headers = {
                'Content-Type': 'video/mp4',
                'Content-Length': str(len(chunk)),
                'Content-Range': f'bytes {start}-{last}/{size}',
                'X-First-Bytes': str(start),
                'X-Bytes': str(len(chunk)),
                'X-Total-Bytes': str(size),
            }
            req = urllib.request.Request(upload_url, data=chunk, headers=headers, method='PUT')
            with urllib.request.urlopen(req, timeout=600) as r:
                code = r.status
                r.read()
                if code not in (200, 201, 206):
                    raise RuntimeError(f'Upload chunk {index + 1}/{total_chunks} retornou HTTP {code}')


def poll_status(token, publish_id, attempts=24, interval=5):
    url = f'{API_BASE}/v2/post/publish/status/fetch/'
    for _ in range(attempts):
        status, resp = http_json('POST', url, token, {'publish_id': publish_id})
        code, msg = error_info(resp)
        data = resp.get('data', {}) if isinstance(resp, dict) else {}
        state = data.get('status')
        if status < 300 and state:
            return {
                'ok': state in ('PUBLISH_COMPLETE', 'SEND_TO_USER_INBOX'),
                'status': state,
                'fail_reason': data.get('fail_reason'),
                'publishes': data.get('publishes'),
            }
        if status in (401, 403):
            return {'ok': False, 'status': 'auth_error', 'code': code, 'message': msg, 'http': status}
        time.sleep(interval)
    return {'ok': False, 'status': 'timeout', 'message': 'Status nao confirmado a tempo'}


def fail(step, **extra):
    out = {'ok': False, 'step': step, **extra}
    print(json.dumps(out, ensure_ascii=False))
    sys.exit(1 if step != 'auth' else 2)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--video', required=True)
    ap.add_argument('--caption', required=True)
    ap.add_argument('--mode', choices=['direct', 'draft'], default='direct')
    ap.add_argument('--privacy-level', default='SELF_ONLY')
    ap.add_argument('--token-env', default='TIKTOK_ACCESS_TOKEN')
    ap.add_argument('--token-file', default='')
    ap.add_argument('--poll', type=int, default=1)
    ap.add_argument('--check-only', action='store_true', help='Apenas valida o token e mostra privacidades permitidas')
    args = ap.parse_args()

    token = (os.environ.get(args.token_env) or '').strip()
    token_source = f'env:{args.token_env}'
    if not token and args.token_file and os.path.isfile(args.token_file):
        token = Path(args.token_file).read_text(encoding='utf-8-sig').strip()
        token_source = 'file'

    if not token:
        fail('auth', code='missing_token',
             error='Token ausente. Configure na opcao 11 do menu ou no painel web (token da API oficial).')

    video_path = args.video
    if not args.check_only and not os.path.isfile(video_path):
        fail('file', error=f'Video nao encontrado: {video_path}')

    caption = args.caption[:2200]
    video_size = 0 if args.check_only else os.path.getsize(video_path)
    chunk_size, total_chunks = plan_chunks(video_size)

    # Consulta as opcoes de privacidade permitidas para este token/conta.
    c_status, c_resp = http_json('POST', f'{API_BASE}/v2/post/publish/creator_info/query/', token, {})
    c_code, c_msg = error_info(c_resp)
    if c_status >= 300 or (c_code not in (None, 'ok')):
        hint = ('Token invalido/expirado ou sem escopo video.publish / video.upload.'
                if c_status in (401, 403) else None)
        fail('creator_info', http=c_status, code=c_code, message=c_msg, hint=hint, response=c_resp)

    c_data = c_resp.get('data', {}) if isinstance(c_resp, dict) else {}
    allowed = c_data.get('privacy_level_options') or []
    if args.check_only:
        print(json.dumps({
            'ok': True, 'step': 'token_valid', 'token_source': token_source,
            'privacy_level_options': allowed,
            'max_video_post_duration_sec': c_data.get('max_video_post_duration_sec'),
            'creator_username': c_data.get('creator_username'),
        }, ensure_ascii=False))
        sys.exit(0)
    privacy = args.privacy_level
    if args.mode == 'direct' and allowed and privacy not in allowed:
        privacy = allowed[0]

    init_url = (f'{API_BASE}/v2/post/publish/inbox/video/init/'
                if args.mode == 'draft' else f'{API_BASE}/v2/post/publish/video/init/')
    source_info = {
        'source': 'FILE_UPLOAD',
        'video_size': video_size,
        'chunk_size': chunk_size,
        'total_chunk_count': total_chunks,
    }
    init_payload = {'source_info': source_info}
    if args.mode == 'direct':
        init_payload['post_info'] = {
            'title': caption,
            'privacy_level': privacy,
            'disable_duet': False,
            'disable_comment': False,
            'disable_stitch': False,
            'video_cover_timestamp_ms': 1000,
        }

    status, resp = http_json('POST', init_url, token, init_payload)
    code, msg = error_info(resp)
    if status >= 300 or (code not in (None, 'ok')):
        hint = ('Token sem escopo video.publish ou app nao aprovado na Content Posting API.'
                if status in (401, 403) else None)
        fail('init', http=status, code=code, message=msg, hint=hint, response=resp)

    data = resp.get('data', {}) if isinstance(resp, dict) else {}
    publish_id = data.get('publish_id')
    upload_url = data.get('upload_url')
    if not upload_url:
        fail('init', error='upload_url ausente na resposta', response=resp)

    try:
        upload_chunks(upload_url, video_path, chunk_size, total_chunks)
    except Exception as e:
        fail('upload', publish_id=publish_id, error=f'Falha no upload: {e}')

    result = {
        'ok': True, 'step': 'uploaded', 'publish_id': publish_id,
        'mode': args.mode,
        'privacy_level': privacy if args.mode == 'direct' else 'draft_inbox',
        'video': os.path.basename(video_path),
        'chunks': total_chunks,
        'token_source': token_source,
    }

    if args.poll and publish_id:
        result['publish_status'] = poll_status(token, publish_id)
        result['ok'] = bool(result['publish_status'].get('ok'))

    print(json.dumps(result, ensure_ascii=False))
    sys.exit(0 if result['ok'] else 1)


if __name__ == '__main__':
    main()
