"""Narração feminina sincronizada com cada cena/clipe (edge-tts + FFmpeg).

Diferente da narração antiga (um MP3 do vídeo inteiro misturado do segundo 0
em todos os clipes), este tool:
  1. Lê os timestamps de fala/cena (narration.md do Agente Narrador ou transcript.json);
  2. Para CADA clipe final (com legenda queimada quando existir), seleciona os
     trechos daquele intervalo do vídeo original;
  3. Sintetiza cada fala com voz neural em ritmo natural (no máximo +20% de
     aceleração suave, sem distorção por atempo) e posiciona cada fala no
     instante mais próximo do timestamp da cena, sem sobreposição;
  4. Abaixa o áudio original (ducking) para a narração não competir com ele.

Uso:
  python tools_narrate_sync.py --project-dir exports/<pacote> --voice pt-BR-FranciscaNeural
"""
import argparse
import asyncio
import json
import math
import re
import shutil
import subprocess
from pathlib import Path

import edge_tts


def find_bin(name: str) -> str:
    exe = shutil.which(name)
    if exe:
        return exe
    links = Path.home() / "AppData/Local/Microsoft/WinGet/Links" / f"{name}.exe"
    if links.exists():
        return str(links)
    winget = Path.home() / "AppData/Local/Microsoft/WinGet/Packages"
    for found in winget.glob(f"*/{name}-*/bin/{name}.exe"):
        return str(found)
    raise RuntimeError(f"{name} nao encontrado no PATH")


def limpar(texto: str) -> str:
    texto = re.sub(r"\[confirmar:[^\]]*\]", "", texto)
    texto = re.sub(r"#\w+", "", texto)
    texto = re.sub(r"[*_`>|]+", "", texto)
    texto = re.sub(r"\s+", " ", texto).strip()
    return texto.strip()


def parse_ts(ts: str) -> float:
    # HH:MM:SS:mmm ou MM:SS:mmm ou HH:MM:SS,mmm
    m = re.match(r"(?:(\d+):)?(\d+):(\d+)[:,\.](\d+)", ts.strip())
    if not m:
        return 0.0
    h, mi, s, ms = m.groups()
    return (int(h or 0) * 3600) + int(mi) * 60 + int(s) + int((ms or "0")[:3]) / 1000.0


def parse_table_script(lines: list) -> list:
    """Lê narration.md no formato de tabela do Agente Narrador."""
    header = None
    for line in lines:
        if line.strip().startswith("|") and re.search(r"In[ií]cio", line, re.I) and re.search(r"Narra[cç][aã]o", line, re.I):
            header = [c.strip().lower() for c in line.strip().strip("|").split("|")]
            break
    if not header:
        return []
    idx_start = next((i for i, c in enumerate(header) if "in" in c and "cio" in c), None)
    idx_end = next((i for i, c in enumerate(header) if c.startswith("fim")), None)
    idx_text = next((i for i, c in enumerate(header) if "narra" in c and "sugerida" in c), None)
    if idx_start is None or idx_text is None:
        return []
    segs = []
    for line in lines:
        if not line.strip().startswith("|") or re.match(r"^\s*\|[\s\-:|]+\|\s*$", line):
            continue
        cols = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cols) <= max(idx_start, idx_text) or cols[idx_start].lower().startswith("in"):
            continue
        m = re.search(r"(\d+):(\d+)(?:[:.](\d+))?", cols[idx_start])
        if not m:
            continue
        h = int(m.group(1)) if int(m.group(1)) < 100 else 0
        mi = int(m.group(2)) if h else int(m.group(1))
        s = int(m.group(3)) if m.group(3) and h else (int(m.group(2)) if m.group(3) else 0)
        start = h * 3600 + mi * 60 + s
        end = None
        if idx_end is not None and len(cols) > idx_end:
            me = re.search(r"(\d+):(\d+)(?:[:.](\d+))?", cols[idx_end])
            if me:
                eh = int(me.group(1)) if int(me.group(1)) < 100 else 0
                emi = int(me.group(2)) if eh else int(me.group(1))
                es = int(me.group(3)) if me.group(3) and eh else (int(me.group(2)) if me.group(3) else 0)
                end = eh * 3600 + emi * 60 + es
        txt = limpar(cols[idx_text])
        if txt:
            segs.append({"start": float(start), "end": float(end) if end else None, "text": txt})
    for i, s in enumerate(segs):
        if not s["end"]:
            s["end"] = segs[i + 1]["start"] if i + 1 < len(segs) else s["start"] + 5.0
    return segs


def load_segments(project_dir: Path) -> list:
    """Prioriza narration.md com timestamps (tabela do narrador ou marcadores); senão transcript.json."""
    script = project_dir / "narration.md"
    if script.exists():
        lines = script.read_text(encoding="utf-8", errors="replace").splitlines()
        segs = parse_table_script(lines)
        if not segs:
            cur = None
            for line in lines:
                m = re.match(r"^\[(\d{2}:\d{2}:\d{2}[:,.]\d{3})\s*\|", line.strip())
                if m:
                    if cur and cur["text"]:
                        segs.append(cur)
                    cur = {"start": parse_ts(m.group(1)), "end": None, "text": ""}
                elif cur is not None:
                    t = line.strip()
                    if t and not t.startswith("#") and not t.startswith("Vídeo:"):
                        cur["text"] += (" " if cur["text"] else "") + limpar(t)
            if cur and cur["text"]:
                segs.append(cur)
            for i, s in enumerate(segs):
                s["end"] = segs[i + 1]["start"] if i + 1 < len(segs) else s["start"] + 5.0
        if segs:
            return [s for s in segs if s["text"]]
    tr = project_dir / "transcript.json"
    if tr.exists():
        data = json.loads(tr.read_text(encoding="utf-8", errors="replace"))
        return [
            {"start": float(s["start"]), "end": float(s["end"]), "text": limpar(s["text"])}
            for s in data.get("segments", []) if limpar(s.get("text", ""))
        ]
    return []


async def synth(texto: str, voice: str, destino: Path, rate: str = "+0%") -> None:
    kwargs = {"rate": rate} if rate != "+0%" else {}
    await edge_tts.Communicate(texto, voice, **kwargs).save(str(destino))


def duration_of(ffprobe: str, path: Path) -> float:
    r = subprocess.run(
        [ffprobe, "-v", "error", "-show_entries", "format=duration",
         "-of", "default=noprint_wrappers=1:nokey=1", str(path)],
        capture_output=True, text=True, check=False,
    )
    try:
        return float(r.stdout.strip())
    except Exception:
        return 0.0


def target_clips(project: Path) -> list:
    """Lista de (nome_do_clipe_base, arquivo_video_final) preservando legenda queimada."""
    plan_path = project / "clips-plan.json"
    if not plan_path.exists():
        raise SystemExit("clips-plan.json nao encontrado")
    plan = json.loads(plan_path.read_text(encoding="utf-8", errors="replace"))
    burned_map = {}
    manifest = project / "subtitles-manifest.json"
    if manifest.exists():
        data = json.loads(manifest.read_text(encoding="utf-8", errors="replace"))
        burned_map = {e["clip"]: e.get("burned") for e in data.get("clips", []) if e.get("burned")}
    out = []
    for c in plan.get("clips", []):
        base = c.get("output") or c.get("name")
        final = burned_map.get(base) or base
        if (project / final).exists():
            out.append((base, final, float(c.get("start", 0.0)), float(c.get("duration", 0.0))))
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--project-dir", required=True)
    ap.add_argument("--voice", default="pt-BR-FranciscaNeural")
    ap.add_argument("--original-volume", type=float, default=0.08)
    ap.add_argument("--narration-volume", type=float, default=1.0)
    ap.add_argument("--max-rate", type=int, default=20)
    args = ap.parse_args()

    project = Path(args.project_dir).resolve()
    segs = load_segments(project)
    ffmpeg = find_bin("ffmpeg")
    ffprobe = find_bin("ffprobe")
    tmp_dir = project / "_nar_tmp"
    tmp_dir.mkdir(parents=True, exist_ok=True)
    report = {
        "voice": args.voice, "originalVolume": args.original_volume,
        "strategy": "por cena, ritmo natural, sem sobreposicao", "clips": [],
    }

    for ci, (base, final_name, start_orig, dur) in enumerate(target_clips(project), 1):
        clip_path = project / final_name
        out_path = project / f"{Path(final_name).stem}-nar.mp4"
        rel = [s for s in segs if s["end"] > start_orig + 0.05 and s["start"] < start_orig + dur - 0.05]
        if not rel:
            continue

        # 1) Sintetiza em ritmo natural (+0%) e mede a duração real de cada fala.
        items = []
        for si, s in enumerate(rel):
            rel_start = max(0.0, float(s["start"]) - start_orig)
            txt = s["text"]
            path = tmp_dir / f"nar_{ci}_{si}.mp3"
            asyncio.run(synth(txt, args.voice, path, "+0%"))
            items.append({"text": txt, "anchor": rel_start, "path": path, "dur": duration_of(ffprobe, path)})

        # 2) Se a soma das falas não cabe no clipe, acelera suavemente (<= max_rate),
        #    mantendo a voz natural (sem atempo agressivo).
        total = sum(i["dur"] for i in items)
        rate = 0
        if total > dur * 0.96:
            rate = int(min(args.max_rate, max(5, math.ceil((total / (dur * 0.92) - 1) * 100))))
            for i in items:
                p = tmp_dir / f"nar_{ci}_{i['anchor']:.2f}_r{rate}.mp3"
                asyncio.run(synth(i["text"], args.voice, p, f"+{rate}%"))
                d = duration_of(ffprobe, p)
                if d > 0 and d < i["dur"]:
                    i["path"], i["dur"] = p, d

        # 3) Posiciona cada fala o mais próximo possível da cena, sem sobrepor.
        prev_end = 0.0
        placed = []
        for i in items:
            st = max(i["anchor"], prev_end + 0.06)
            if st + i["dur"] > dur:
                st = max(prev_end + 0.04, dur - i["dur"])
            if st >= dur - 0.3:
                continue
            avail = dur - st
            atempo = 1.0
            if i["dur"] > avail * 1.02:
                atempo = min(1.12, i["dur"] / (avail * 0.98))
            placed.append({
                "text": i["text"], "clipStart": round(st, 2),
                "anchor": round(i["anchor"], 2), "duration": round(min(i["dur"] / atempo, avail), 2),
                "rate": f"+{rate}%", "atempo": round(atempo, 3), "audio": i["path"].name,
            })
            prev_end = st + min(i["dur"] / atempo, avail)

        cmd = [ffmpeg, "-y", "-i", str(clip_path)]
        charts = [f"[0:a]volume={args.original_volume},aresample=48000[orig]"]
        labels = ["[orig]"]
        for si, p in enumerate(placed):
            cmd += ["-i", str(tmp_dir / p["audio"])]
            idx = (len(cmd) - 4) // 2
            delay_ms = int(round(p["clipStart"] * 1000))
            chain = f"volume={args.narration_volume}"
            if p["atempo"] > 1.01:
                chain += f",atempo={p['atempo']:.3f}"
            chain += f",apad,atrim=0:{p['duration']:.3f},afade=t=in:st=0:d=0.04,afade=t=out:st={max(0.0, p['duration'] - 0.08):.3f}:d=0.08,adelay={delay_ms}:all=1,aresample=48000"
            charts.append(f"[{idx}:a]{chain}[s{si}]")
            labels.append(f"[s{si}]")
        charts.append("".join(labels) + f"amix=inputs={len(labels)}:duration=first:dropout_transition=0:normalize=0,alimiter=limit=0.95[aout]")
        cmd += [
            "-filter_complex", ";".join(charts),
            "-map", "0:v", "-map", "[aout]",
            "-c:v", "copy", "-c:a", "aac", "-b:a", "128k",
            "-t", f"{dur:.3f}", str(out_path),
        ]
        r = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, check=False)
        if r.returncode != 0 or not out_path.exists():
            print(f"FALHA na mixagem sincronizada de {final_name}: {r.stderr[-400:]}")
            continue
        report["clips"].append({"clip": base, "videoBase": final_name, "output": out_path.name, "segments": placed})
        print(f"OK sincronizado: {out_path.name} ({len(placed)} trecho(s), ritmo +{rate}%)")

    (project / "narration-sync.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    shutil.rmtree(tmp_dir, ignore_errors=True)


if __name__ == "__main__":
    main()
