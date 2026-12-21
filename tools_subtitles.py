import argparse, json, os, sys, subprocess, shutil
from pathlib import Path

def run(cmd):
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    return p.returncode, p.stdout

def which(name):
    return shutil.which(name)

def load_whisper_model(model_name, device, compute_type):
    # try faster-whisper first
    try:
        from faster_whisper import WhisperModel
        model = WhisperModel(model_name, device=device, compute_type=compute_type)
        return ('faster', model)
    except Exception:
        pass
    try:
        import whisper
        model = whisper.load_model(model_name)
        return ('whisper', model)
    except Exception as e:
        raise RuntimeError('Nenhum backend de transcrição encontrado. Instale: pip install faster-whisper deep-translator') from e

def transcribe_segments(audio_path, model_name='small', language=None, device='auto', compute_type='int8'):
    backend, model = load_whisper_model(model_name, device, compute_type)
    segments_out = []
    detected = language
    if backend == 'faster':
        segs, info = model.transcribe(audio_path, language=language, vad_filter=True)
        detected = info.language or language or 'en'
        for s in segs:
            segments_out.append({'start': float(s.start), 'end': float(s.end), 'text': s.text.strip()})
    else:
        # openai-whisper
        kwargs = {}
        if language:
            kwargs['language'] = language
        result = model.transcribe(audio_path, **kwargs)
        detected = result.get('language', language or 'en')
        for s in result.get('segments', []):
            segments_out.append({'start': float(s.get('start',0)), 'end': float(s.get('end',0)), 'text': str(s.get('text','')).strip()})
    return detected, [s for s in segments_out if s['text']]

def fmt_ts(seconds):
    ms = int(round(seconds * 1000))
    h = ms // 3600000
    ms %= 3600000
    m = ms // 60000
    ms %= 60000
    s = ms // 1000
    ms %= 1000
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"

def write_srt(segments, path):
    lines = []
    for i, seg in enumerate(segments, 1):
        lines.append(str(i))
        lines.append(f"{fmt_ts(seg['start'])} --> {fmt_ts(seg['end'])}")
        lines.append(seg['text'])
        lines.append('')
    Path(path).write_text('\n'.join(lines), encoding='utf-8')

def translate_segments(segments, target, source='auto'):
    try:
        from deep_translator import GoogleTranslator
    except Exception as e:
        raise RuntimeError('deep-translator não instalado. Instale: pip install deep-translator') from e
    translator = GoogleTranslator(source=source if source and source!='auto' else 'auto', target=target)
    out = []
    # batch by chunks to reduce calls
    texts = [s['text'] for s in segments]
    translated = []
    chunk = []
    chunk_idx = []
    max_chars = 3500
    cur = 0
    def flush():
        nonlocal chunk, chunk_idx, cur, translated
        if not chunk: return
        joined = "\n<<<SPLIT>>>\n".join(chunk)
        try:
            res = translator.translate(joined)
        except Exception:
            # fallback one by one
            res_parts = []
            for t in chunk:
                try:
                    res_parts.append(translator.translate(t))
                except Exception:
                    res_parts.append(t)
            res = "\n<<<SPLIT>>>\n".join(res_parts)
        parts = res.split("<<<SPLIT>>>")
        if len(parts) != len(chunk):
            # fallback one by one
            parts = []
            for t in chunk:
                try:
                    parts.append(translator.translate(t))
                except Exception:
                    parts.append(t)
        translated.extend([p.strip() for p in parts])
        chunk=[]; chunk_idx=[]; cur=0
    for t in texts:
        if cur + len(t) > max_chars and chunk:
            flush()
        chunk.append(t); cur += len(t)
    flush()
    for s, t in zip(segments, translated):
        out.append({'start': s['start'], 'end': s['end'], 'text': t or s['text']})
    return out

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--input', required=True)
    ap.add_argument('--outdir', required=True)
    ap.add_argument('--base-name', required=True)
    ap.add_argument('--source-lang', default='auto')
    ap.add_argument('--targets', default='pt,en,es')
    ap.add_argument('--model', default='small')
    ap.add_argument('--device', default='auto')
    ap.add_argument('--compute-type', default='int8')
    args = ap.parse_args()

    inp = args.input
    outdir = Path(args.outdir)
    outdir.mkdir(parents=True, exist_ok=True)
    base = args.base_name
    src_lang = None if args.source_lang == 'auto' else args.source_lang

    detected, segments = transcribe_segments(inp, model_name=args.model, language=src_lang, device=args.device, compute_type=args.compute_type)
    if not segments:
        # create empty placeholder
        segments = [{'start':0.0,'end':1.0,'text':'[sem fala detectada]'}]

    # source/original srt
    src_code = (src_lang or detected or 'orig')
    src_path = outdir / f"{base}.{src_code}.srt"
    write_srt(segments, src_path)

    targets = [t.strip() for t in args.targets.split(',') if t.strip()]
    results = {'detected_language': detected, 'source_srt': str(src_path), 'srts': {src_code: str(src_path)}}

    for tgt in targets:
        if tgt == src_code:
            results['srts'][tgt] = str(src_path)
            continue
        try:
            tseg = translate_segments(segments, target=tgt, source=detected or 'auto')
            p = outdir / f"{base}.{tgt}.srt"
            write_srt(tseg, p)
            results['srts'][tgt] = str(p)
        except Exception as e:
            results.setdefault('errors', {})[tgt] = str(e)

    meta = outdir / f"{base}.subtitles.json"
    meta.write_text(json.dumps(results, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps(results, ensure_ascii=False))

if __name__ == '__main__':
    main()
