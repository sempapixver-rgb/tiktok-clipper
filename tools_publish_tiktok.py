import argparse, json, os, sys, time, mimetypes
from pathlib import Path
import urllib.request

API_BASE = 'https://open.tiktokapis.com'

def http_json(method, url, token, payload=None):
    data = None
    headers = {'Authorization': f'Bearer {token}'}
    if payload is not None:
        data = json.dumps(payload).encode('utf-8')
        headers['Content-Type'] = 'application/json; charset=utf-8'
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            body = r.read().decode('utf-8', errors='replace')
            return r.status, json.loads(body) if body else {}
    except urllib.error.HTTPError as e:
        body = e.read().decode('utf-8', errors='replace')
        try:
            return e.code, json.loads(body)
        except Exception:
            return e.code, {'raw': body}

def upload_video(upload_url, video_path):
    # TikTok upload endpoint expects PUT with Content-Range for file_upload; we send whole file in one chunk.
    size = os.path.getsize(video_path)
    with open(video_path, 'rb') as f:
        data = f.read()
    headers = {
        'Content-Type': 'video/mp4',
        'Content-Length': str(size),
        'Content-Range': f'bytes 0-{size-1}/{size}'
    }
    req = urllib.request.Request(upload_url, data=data, headers=headers, method='PUT')
    with urllib.request.urlopen(req, timeout=300) as r:
        body = r.read().decode('utf-8', errors='replace')
        return r.status, body

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--video', required=True)
    ap.add_argument('--caption', required=True)
    ap.add_argument('--mode', choices=['draft','direct'], default='draft')
    ap.add_argument('--privacy-level', default='SELF_ONLY')
    ap.add_argument('--token-env', default='TIKTOK_ACCESS_TOKEN')
    args = ap.parse_args()

    token = os.environ.get(args.token_env)
    if not token:
        print(json.dumps({'ok': False, 'error': f'Missing env var {args.token_env}. Não publiquei automaticamente.'}, ensure_ascii=False))
        sys.exit(2)

    video_path = args.video
    caption = args.caption[:2200]
    video_size = os.path.getsize(video_path)

    init_url = f"{API_BASE}/v2/post/publish/inbox/video/init/" if args.mode == 'draft' else f"{API_BASE}/v2/post/publish/video/init/"
    init_payload = {
        'post_info': {
            'title': caption,
            'privacy_level': args.privacy_level,
            'disable_duet': False,
            'disable_comment': False,
            'disable_stitch': False,
            'video_cover_timestamp_ms': 1000
        },
        'source_info': {
            'source': 'FILE_UPLOAD',
            'video_size': video_size,
            'chunk_size': video_size,
            'total_chunk_count': 1
        }
    }
    # inbox/draft endpoint is simpler; keep compatible payload
    if args.mode == 'draft':
        init_payload = {
            'source_info': {
                'source': 'FILE_UPLOAD',
                'video_size': video_size,
                'chunk_size': video_size,
                'total_chunk_count': 1
            }
        }

    status, resp = http_json('POST', init_url, token, init_payload)
    if status >= 300 or (isinstance(resp, dict) and resp.get('error', {}).get('code') not in (None, 'ok')):
        print(json.dumps({'ok': False, 'step': 'init', 'status': status, 'response': resp}, ensure_ascii=False))
        sys.exit(1)

    publish_id = resp.get('data', {}).get('publish_id')
    upload_url = resp.get('data', {}).get('upload_url')
    if not upload_url:
        print(json.dumps({'ok': False, 'step': 'init', 'error': 'upload_url ausente', 'response': resp}, ensure_ascii=False))
        sys.exit(1)

    up_status, up_body = upload_video(upload_url, video_path)
    result = {'ok': True, 'step': 'uploaded', 'publish_id': publish_id, 'upload_status': up_status, 'mode': args.mode, 'init_response': resp}
    if up_status >= 300:
        result['ok'] = False
        result['error'] = 'upload failed'
        result['upload_body'] = up_body[:1000]
        print(json.dumps(result, ensure_ascii=False))
        sys.exit(1)

    print(json.dumps(result, ensure_ascii=False))

if __name__ == '__main__':
    main()
