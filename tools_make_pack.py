import argparse, json, os, subprocess, sys, shutil
from pathlib import Path

def run(cmd):
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    return p.returncode, p.stdout

def resolve_ffmpeg():
    p = shutil.which('ffmpeg')
    if p: return p
    local = Path(os.environ.get('LOCALAPPDATA','')) / 'Microsoft/WinGet/Links/ffmpeg.exe'
    if local.exists(): return str(local)
    return 'ffmpeg'

def fmt_ts(seconds):
    ms = int(round(max(0, seconds) * 1000))
    h = ms // 3600000; ms %= 3600000
    m = ms // 60000; ms %= 60000
    s = ms // 1000; ms %= 1000
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"

def write_srt(segments, path):
    lines = []
    for i, seg in enumerate(segments, 1):
        lines.append(str(i))
        lines.append(f"{fmt_ts(seg['start'])} --> {fmt_ts(seg['end'])}")
        lines.append(seg['text'].strip())
        lines.append('')
    Path(path).write_text('\n'.join(lines), encoding='utf-8')

def load_model(model_name, device, compute_type):
    try:
        from faster_whisper import WhisperModel
        model = WhisperModel(model_name, device=device, compute_type=compute_type)
        return ('faster', model)
    except Exception:
        pass
    import whisper
    model = whisper.load_model(model_name)
    return ('whisper', model)

def transcribe(audio_path, model_name, language, device, compute_type):
    backend, model = load_model(model_name, device, compute_type)
    segments_out = []
    detected = language
    if backend == 'faster':
        segs, info = model.transcribe(audio_path, language=language, vad_filter=True)
        detected = info.language or language or 'pt'
        for s in segs:
            txt = (s.text or '').strip()
            if txt:
                segments_out.append({'start': float(s.start), 'end': float(s.end), 'text': txt})
    else:
        kwargs = {}
        if language: kwargs['language'] = language
        result = model.transcribe(audio_path, **kwargs)
        detected = result.get('language', language or 'pt')
        for s in result.get('segments', []):
            txt = str(s.get('text','')).strip()
            if txt:
                segments_out.append({'start': float(s.get('start',0)), 'end': float(s.get('end',0)), 'text': txt})
    if not segments_out:
        segments_out = [{'start':0.0,'end':1.0,'text':'...'}]
    return detected, segments_out

def translate_segments(segments, target, source):
    from deep_translator import GoogleTranslator
    translator = GoogleTranslator(source=source if source and source!='auto' else 'auto', target=target)
    texts = [s['text'] for s in segments]
    out_texts = []
    chunk=[]; max_chars=3000; cur=0
    def flush():
        nonlocal chunk, cur
        if not chunk: return
        joined = "\n<<<SPLIT>>>\n".join(chunk)
        try:
            res = translator.translate(joined)
            parts = [p.strip() for p in res.split('<<<SPLIT>>>')]
            if len(parts) != len(chunk):
                raise ValueError('split mismatch')
        except Exception:
            parts=[]
            for t in chunk:
                try: parts.append((translator.translate(t) or t).strip())
                except Exception: parts.append(t)
        out_texts.extend(parts)
        chunk=[]; cur=0
    for t in texts:
        if cur + len(t) > max_chars and chunk:
            flush()
        chunk.append(t); cur += len(t)
    flush()
    if len(out_texts) != len(texts):
        out_texts = texts
    return [{'start':s['start'],'end':s['end'],'text':t} for s,t in zip(segments,out_texts)]

def burn_subtitles(ffmpeg, inp, srt_path, outp, font='Arial'):
    # Windows ffmpeg subtitle filter needs escaped path
    srt = str(Path(srt_path).resolve()).replace('\\','/').replace(':','\\:')
    vf = f"subtitles='{srt}':force_style='FontName={font},FontSize=18,Outline=2,Shadow=1,MarginV=40'"
    cmd = [ffmpeg,'-y','-i',str(inp),'-vf',vf,'-c:v','libx264','-preset','veryfast','-crf','23','-c:a','copy','-movflags','+faststart',str(outp)]
    return run(cmd)

def make_caption(text, lang, keywords=''):
    clean = ' '.join(text.split())
    clean = clean[:180].strip()
    if not clean:
        clean = 'Confira este vídeo!' if lang.startswith('pt') else 'Check this out!'
    hooks = {
        'pt': ['Você viu isso?', 'Olha isso!', 'Dica rápida:', 'Isso muda tudo:'],
        'en': ['Did you see this?', 'Watch this!', 'Quick tip:', 'This changes everything:'],
        'es': ['¿Viste esto?', '¡Mira esto!', 'Consejo rápido:', 'Esto lo cambia todo:'],
    }
    hook = hooks.get(lang[:2], hooks['en'])[0]
    base = f"{hook} {clean}".strip()
    tags = {
        'pt': '#fyp #foryou #viral #dicas #app',
        'en': '#fyp #foryou #viral #tips #app',
        'es': '#fyp #parati #viral #tips #app',
    }
    kw = ''
    if keywords:
        parts = [p.strip() for p in keywords.replace('#','').split(',') if p.strip()]
        kw = ' '.join('#'+p.replace(' ','') for p in parts[:5])
    return (base + "\n\n" + (kw + ' ' if kw else '') + tags.get(lang[:2], tags['en'])).strip()

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--project-dir', required=True)
    ap.add_argument('--source-lang', default='auto')
    ap.add_argument('--targets', default='pt,en,es')
    ap.add_argument('--model', default='small')
    ap.add_argument('--device', default='auto')
    ap.add_argument('--compute-type', default='int8')
    ap.add_argument('--burn-lang', default='pt')
    ap.add_argument('--no-burn', action='store_true')
    ap.add_argument('--keywords', default='')
    args = ap.parse_args()

    project = Path(args.project_dir)
    clips = sorted(project.glob('*.mp4'))
    clips = [c for c in clips if '.sub.' not in c.name and not c.name.startswith('_tmp_')]
    if not clips:
        print(json.dumps({'ok': False, 'error': 'Nenhum clipe .mp4 encontrado no projeto.'}, ensure_ascii=False))
        sys.exit(1)

    ffmpeg = resolve_ffmpeg()
    targets = [t.strip() for t in args.targets.split(',') if t.strip()]
    src_lang = None if args.source_lang == 'auto' else args.source_lang

    manifest = {'ok': True, 'project_dir': str(project), 'clips': []}
    detected_global = src_lang or 'auto'

    for clip in clips:
        clip_info = {'clip': clip.name, 'srts': {}, 'caption_files': {}}
        audio = clip.with_suffix('.wav')
        # extract audio
        cmd = [ffmpeg,'-y','-i',str(clip),'-vn','-ac','1','-ar','16000','-c:a','pcm_s16le',str(audio)]
        code, out = run(cmd)
        if code != 0:
            clip_info['error'] = 'Falha ao extrair áudio: ' + out[-500:]
            manifest['clips'].append(clip_info)
            continue
        try:
            detected, segments = transcribe(str(audio), args.model, src_lang, args.device, args.compute_type)
        except Exception as e:
            clip_info['error'] = f'Falha na transcrição: {e}'
            manifest['clips'].append(clip_info)
            try: audio.unlink()
            except: pass
            continue
        detected_global = detected
        src_code = (src_lang or detected or 'orig')[:2]
        src_srt = project / f"{clip.stem}.{src_code}.srt"
        write_srt(segments, src_srt)
        clip_info['detected_language'] = detected
        clip_info['srts'][src_code] = src_srt.name
        clip_info['transcript'] = ' '.join(s['text'] for s in segments)[:1000]

        # translations
        for tgt in targets:
            tcode = tgt[:2]
            if tcode == src_code:
                clip_info['srts'][tcode] = src_srt.name
                continue
            try:
                tseg = translate_segments(segments, tcode, detected or 'auto')
                tsrt = project / f"{clip.stem}.{tcode}.srt"
                write_srt(tseg, tsrt)
                clip_info['srts'][tcode] = tsrt.name
            except Exception as e:
                clip_info.setdefault('subtitle_errors', {})[tcode] = str(e)

        # captions per language
        for lang in targets:
            l = lang[:2]
            srt_name = clip_info['srts'].get(l) or clip_info['srts'].get(src_code)
            txt = clip_info.get('transcript','')
            if srt_name and srt_name != src_srt.name and (project / srt_name).exists():
                # use translated text roughly by reading srt texts
                try:
                    raw = (project / srt_name).read_text(encoding='utf-8', errors='ignore').splitlines()
                    txt2 = ' '.join([ln for ln in raw if ln and not ln.strip().isdigit() and '-->' not in ln])
                    if txt2.strip(): txt = txt2
                except Exception:
                    pass
            cap = make_caption(txt, l, args.keywords)
            cap_path = project / f"{clip.stem}.caption.{l}.txt"
            cap_path.write_text(cap, encoding='utf-8')
            clip_info['caption_files'][l] = cap_path.name

        # burn subtitles
        if not args.no_burn:
            burn_lang = (args.burn_lang or src_code)[:2]
            burn_srt = clip_info['srts'].get(burn_lang) or clip_info['srts'].get(src_code)
            if burn_srt and (project / burn_srt).exists():
                out_burn = project / f"{clip.stem}.sub.{burn_lang}.mp4"
                code, out = burn_subtitles(ffmpeg, clip, project / burn_srt, out_burn)
                if code == 0:
                    clip_info['burned'] = out_burn.name
                    clip_info['burn_lang'] = burn_lang
                else:
                    clip_info['burn_error'] = out[-500:]

        try: audio.unlink()
        except: pass
        manifest['clips'].append(clip_info)

    manifest['detected_language'] = detected_global
    (project / 'subtitles-manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps(manifest, ensure_ascii=False))

if __name__ == '__main__':
    main()
