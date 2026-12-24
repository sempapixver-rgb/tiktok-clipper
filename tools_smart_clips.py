import argparse, json, os, re, shutil, subprocess, math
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

def resolve_ffprobe():
    p = shutil.which('ffprobe')
    if p: return p
    local = Path(os.environ.get('LOCALAPPDATA','')) / 'Microsoft/WinGet/Links/ffprobe.exe'
    if local.exists(): return str(local)
    ff = Path(resolve_ffmpeg())
    cand = ff.with_name('ffprobe.exe')
    if cand.exists(): return str(cand)
    return 'ffprobe'

def get_duration(input_path):
    ffprobe = resolve_ffprobe()
    code, out = run([ffprobe,'-v','error','-show_entries','format=duration','-of','default=noprint_wrappers=1:nokey=1', str(input_path)])
    if code != 0:
        raise RuntimeError('ffprobe falhou: ' + out[-300:])
    return float(out.strip())

def extract_audio(ffmpeg, input_path, wav_path):
    cmd = [ffmpeg,'-y','-i',str(input_path),'-vn','-ac','1','-ar','16000','-c:a','pcm_s16le',str(wav_path)]
    code,out = run(cmd)
    if code != 0:
        raise RuntimeError('Falha ao extrair audio: ' + out[-400:])
    return wav_path

def load_model(model_name, device, compute_type):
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
    except Exception:
        return (None, None)

def transcribe(audio_path, model_name='small', language=None, device='auto', compute_type='int8'):
    backend, model = load_model(model_name, device, compute_type)
    if not backend:
        return None, []
    segments=[]
    detected = language
    if backend=='faster':
        segs, info = model.transcribe(str(audio_path), language=language, beam_size=5, vad_filter=True)
        detected = info.language or language or 'pt'
        for s in segs:
            t=(s.text or '').strip()
            if t:
                segments.append({'start':float(s.start),'end':float(s.end),'text':t})
    else:
        kwargs={}
        if language: kwargs['language']=language
        result=model.transcribe(str(audio_path), **kwargs)
        detected=result.get('language', language or 'pt')
        for s in result.get('segments',[]):
            t=str(s.get('text','')).strip()
            if t:
                segments.append({'start':float(s.get('start',0)),'end':float(s.get('end',0)),'text':t})
    return detected, segments

HOOK_WORDS = {
 'pt': ['como','por que','porque','segredo','dica','truque','novo','melhor','incrivel','incrível','erro','nunca','sempre','pare','olha','veja','aprenda','rápido','rapido','facil','fácil','grátis','gratis','dinheiro','resultado','funciona','passo'],
 'en': ['how','why','secret','tip','trick','new','best','amazing','mistake','never','always','stop','look','watch','learn','fast','easy','free','money','result','works','step'],
 'es': ['como','por que','porque','secreto','consejo','truco','nuevo','mejor','increible','increíble','error','nunca','siempre','mira','aprende','rapido','rápido','facil','fácil','gratis','dinero','resultado','funciona','paso']
}

def score_text(text, lang):
    t=text.lower()
    score=0.0
    # questions/exclamations
    score += t.count('?') * 2.0
    score += t.count('!') * 1.0
    # numbers
    score += len(re.findall(r'\b\d+\b', t)) * 0.8
    # hook words
    words = HOOK_WORDS.get((lang or 'pt')[:2], HOOK_WORDS['pt']) + HOOK_WORDS['en']
    for w in words:
        if w in t: score += 0.8
    # length sweet spot
    n = len(t.split())
    if 6 <= n <= 30: score += 1.5
    elif n > 0: score += 0.3
    # short punchy
    if n <= 12 and ('?' in t or '!' in t): score += 0.8
    return score

def build_windows(segments, clip_seconds, total_duration, lang):
    # create candidate windows aligned to segment boundaries
    candidates=[]
    if not segments:
        # sequential fallback
        start=0.0; i=0
        while start < total_duration - 1:
            dur=min(clip_seconds, total_duration-start)
            if dur < 4: break
            candidates.append({'start':start,'end':start+dur,'score':1.0,'text':'','kind':'sequential'})
            start += max(1, dur - 0.2)
            i+=1
        return candidates
    # score each segment
    for s in segments:
        s['score']=score_text(s['text'], lang)
    # merge into windows around segments
    for i,s in enumerate(segments):
        start=s['start']
        end=min(total_duration, start+clip_seconds)
        # extend end to include following segments within window
        texts=[s['text']]
        j=i+1
        while j < len(segments) and segments[j]['end'] <= start+clip_seconds+2:
            texts.append(segments[j]['text'])
            end=min(total_duration, max(end, segments[j]['end']))
            j+=1
        # if too short, extend a bit
        if end-start < min(8, clip_seconds/2):
            end=min(total_duration, start+min(clip_seconds, total_duration-start))
        if end-start < 4: continue
        win_score = sum(x['score'] for x in segments[i:j]) + score_text(' '.join(texts), lang)*0.3
        # slight preference for earlier but not too much
        win_score += max(0, 1.0 - (start/max(total_duration,1))*0.3)
        candidates.append({'start':max(0,start),'end':min(total_duration,end),'score':win_score,'text':' '.join(texts).strip(),'kind':'smart'})
    # sort by score desc
    candidates.sort(key=lambda x: x['score'], reverse=True)
    return candidates

def pick_non_overlapping(candidates, max_clips, min_gap=1.0):
    picked=[]
    for c in candidates:
        ok=True
        for p in picked:
            # overlap check
            if not (c['end'] <= p['start']+min_gap or c['start'] >= p['end']-min_gap):
                ok=False; break
        if ok:
            picked.append(c)
        if max_clips>0 and len(picked)>=max_clips: break
    # sort by start for output
    picked.sort(key=lambda x:x['start'])
    return picked

def make_sequential_parts(total_duration, clip_seconds, max_clips):
    parts=[]; start=0.0; idx=1
    while start < total_duration - 1:
        dur=min(clip_seconds, total_duration-start)
        if dur < 4: break
        parts.append({'start':start,'end':start+dur,'score':0.0,'text':f'Parte {idx}','kind':'part','part':idx})
        start += dur
        idx+=1
        if max_clips>0 and len(parts)>=max_clips: break
    # if last part is tiny, merge
    if len(parts)>=2 and (parts[-1]['end']-parts[-1]['start']) < 4:
        parts[-2]['end']=parts[-1]['end']
        parts.pop()
    return parts

def ensure_dir(p): Path(p).mkdir(parents=True, exist_ok=True)

def render_clip(ffmpeg, inp, outp, start, duration, width, height, fit, text=None, fontfile=None):
    filter_complex = None
    if fit=='blur':
        # Preenche 9:16 com fundo desfocado + imagem nitida centralizada (sem barras pretas).
        filter_complex = (
            f"[0:v]split=2[bg][fg];"
            f"[bg]scale={width}:{height}:force_original_aspect_ratio=increase,"
            f"crop={width}:{height},gblur=sigma=28,eq=brightness=-0.12[bg2];"
            f"[fg]scale={width}:{height}:force_original_aspect_ratio=decrease[fg2];"
            f"[bg2][fg2]overlay=(W-w)/2:(H-h)/2,setsar=1[v]"
        )
        vf = None
    elif fit=='crop':
        vf = f"scale={width}:{height}:force_original_aspect_ratio=increase,crop={width}:{height},setsar=1"
    else:
        vf = f"scale={width}:{height}:force_original_aspect_ratio=decrease,pad={width}:{height}:(ow-iw)/2:(oh-ih)/2:black,setsar=1"
    if text and vf is not None:
        safe = text.replace('\\','\\\\').replace("'", "\\'").replace(':','\\:').replace('%','\\%').replace('\n',' ')
        fontfile = (fontfile or 'C\\:/Windows/Fonts/arial.ttf')
        vf = vf + f",drawtext=fontfile='{fontfile}':text='{safe[:80]}':fontcolor=white:fontsize=52:borderw=3:bordercolor=black:x=(w-text_w)/2:y=h-180"
    cmd=[ffmpeg,'-y','-ss',str(start),'-i',str(inp),'-t',str(duration)]
    if filter_complex:
        cmd += ['-filter_complex',filter_complex,'-map','[v]','-map','0:a']
    else:
        cmd += ['-vf',vf]
    cmd += ['-c:v','libx264','-preset','veryfast','-crf','20','-c:a','aac','-b:a','160k','-movflags','+faststart',str(outp)]
    return run(cmd)

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--input', required=True)
    ap.add_argument('--outdir', required=True)
    ap.add_argument('--clip-seconds', type=int, default=20)
    ap.add_argument('--max-clips', type=int, default=0)
    ap.add_argument('--mode', choices=['smart','parts','both'], default='both')
    ap.add_argument('--fit', choices=['blur','pad','crop'], default='blur')
    ap.add_argument('--width', type=int, default=1080)
    ap.add_argument('--height', type=int, default=1920)
    ap.add_argument('--source-lang', default='auto')
    ap.add_argument('--model', default='small')
    ap.add_argument('--device', default='auto')
    ap.add_argument('--compute-type', default='int8')
    ap.add_argument('--burn-text', default='')
    args=ap.parse_args()

    inp=Path(args.input)
    outdir=Path(args.outdir); ensure_dir(outdir)
    ffmpeg=resolve_ffmpeg()
    total=get_duration(inp)
    src_lang=None if args.source_lang=='auto' else args.source_lang

    detected=None
    segments=[]
    # try transcription for smart mode
    if args.mode in ('smart','both'):
        tmp_wav = outdir / '_tmp_audio.wav'
        try:
            extract_audio(ffmpeg, inp, tmp_wav)
            detected, segments = transcribe(tmp_wav, args.model, src_lang, args.device, args.compute_type)
        except Exception as e:
            detected = src_lang or 'pt'
            segments = []
        finally:
            try:
                if tmp_wav.exists(): tmp_wav.unlink()
            except: pass

    plan={'ok':True,'input':str(inp),'duration':total,'detected_language':detected,'clips':[]}
    clips_to_render=[]

    if args.mode in ('smart','both'):
        cands = build_windows(segments, args.clip_seconds, total, detected or 'pt')
        picks = pick_non_overlapping(cands, args.max_clips if args.max_clips>0 else 6, min_gap=0.5)
        # if no segments/smart picks, fallback to parts
        if not picks:
            picks = make_sequential_parts(total, args.clip_seconds, args.max_clips)
        for i,p in enumerate(picks,1):
            hook = p.get('text','').strip()
            hook_short = re.sub(r'\s+',' ', hook)[:70]
            clips_to_render.append({
                'name': f"clip-{i:02d}-smart.mp4",
                'start': round(p['start'],3),
                'duration': round(max(1,p['end']-p['start']),3),
                'kind': 'smart',
                'hook': hook_short,
                'score': round(float(p.get('score',0)),3)
            })

    if args.mode in ('parts',) or (args.mode=='both' and len(clips_to_render)==0):
        parts = make_sequential_parts(total, args.clip_seconds, args.max_clips)
        for i,p in enumerate(parts,1):
            clips_to_render.append({
                'name': f"part-{i:02d}.mp4",
                'start': round(p['start'],3),
                'duration': round(max(1,p['end']-p['start']),3),
                'kind': 'part',
                'hook': f'Parte {i}',
                'score': 0
            })
    elif args.mode=='both':
        # also add sequential parts if video is long and we got few smart picks
        parts = make_sequential_parts(total, args.clip_seconds, args.max_clips)
        # keep smart clips as main; add parts only when no smart clips were produced
        if len(clips_to_render) < 2 and len(parts) > len(clips_to_render):
            # replace with parts but keep first smart as bonus
            bonus = clips_to_render[:1]
            clips_to_render = []
            for i,p in enumerate(parts,1):
                clips_to_render.append({'name':f"part-{i:02d}.mp4",'start':round(p['start'],3),'duration':round(max(1,p['end']-p['start']),3),'kind':'part','hook':f'Parte {i}','score':0})
            for b in bonus:
                b['name']=b['name'].replace('smart','highlight')
                clips_to_render.insert(0,b)

    # render
    rendered=[]
    for c in clips_to_render:
        outp = outdir / c['name']
        overlay = args.burn_text if args.burn_text else (c.get('hook') if c.get('kind')=='smart' else '')
        # don't overlay long/noisy text; keep clean by default
        overlay = None
        code,out = render_clip(ffmpeg, inp, outp, c['start'], c['duration'], args.width, args.height, args.fit, overlay, None)
        c['rendered'] = code==0
        c['output'] = c['name']
        if code!=0:
            c['error'] = out[-400:]
        rendered.append(c)

    plan['clips']=rendered
    plan['count']=len([c for c in rendered if c.get('rendered')])
    (outdir/'clips-plan.json').write_text(json.dumps(plan, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps(plan, ensure_ascii=False))

if __name__ == '__main__':
    main()
