"""Narração feminina sincronizada com cada cena/clipe (edge-tts + FFmpeg).

Fluxo:
  1. Lê os timestamps de fala/cena (narration.md do Agente Narrador ou transcript.json);
  2. Agrupa falas curtas contíguas em blocos naturais e alinha os inícios aos
     cortes de cena reais detectados no vídeo;
  3. Sintetiza cada bloco com voz neural em ritmo natural (rate mínimo necessário,
     no máximo +20%; atempo suave apenas como último recurso) e posiciona sem
     sobreposição, preservando ~0,3 s de respiro no fim;
  4. Re-queima a legenda no tempo exato da narração final (uma única legenda,
     nunca duplicada) e abaixa o áudio original (ducking).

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
                    if t and not t.startswith("#") and not t.startswith("Vídeo:") and not t.startswith("["):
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


def detect_cuts(ffmpeg: str, video: Path) -> list:
    """Detecta cortes de cena reais (mudanças bruscas de quadro)."""
    r = subprocess.run(
        [ffmpeg, "-hide_banner", "-i", str(video),
         "-vf", "select='gt(scene,0.08)',showinfo", "-f", "null", "NUL"],
        stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, check=False,
    )
    cuts = []
    for m in re.finditer(r"pts_time:([0-9.]+)", r.stderr or ""):
        t = float(m.group(1))
        if not cuts or t - cuts[-1] > 0.25:
            cuts.append(round(t, 3))
    return cuts


def snap_anchor(anchor: float, cuts: list, prev_end: float, tolerance: float = 0.9) -> float:
    """Alinha o início da fala a um corte de cena, sem cruzar a fala anterior.

    Se houver pausa longa (> 1,4 s) antes do anchor, antecipa a fala para o
    primeiro corte de cena após a fala anterior (evita 'buraco' de silêncio).
    """
    if not cuts:
        return anchor
    if anchor - prev_end > 1.4:
        early = [c for c in cuts if prev_end + 0.12 <= c <= anchor + 0.3]
        if early:
            return early[0]
    best = None
    for c in cuts:
        if c >= prev_end + 0.12 and abs(c - anchor) <= tolerance:
            if best is None or abs(c - anchor) < abs(best - anchor):
                best = c
    return best if best is not None else anchor


def split_long_segments(segs: list, max_chars: int = 125, max_seconds: float = 8.0) -> list:
    """Divide segmentos longos do ASR em frases, estimando timestamps por tamanho."""
    out = []
    for s in segs:
        txt = s.get("text", "").strip()
        dur = max(0.2, float(s.get("end", 0)) - float(s.get("start", 0)))
        if len(txt) <= max_chars and dur <= max_seconds:
            out.append({"start": float(s["start"]), "end": float(s["end"]), "text": txt})
            continue
        pieces = [p.strip() for p in re.split(r"(?<=[.!?])\s+", txt) if p.strip()]
        if len(pieces) <= 1 and len(txt) > max_chars:
            # divide em virgulas quando nao ha ponto final no meio
            chunks, cur = [], ""
            for part in txt.split(","):
                cand = (cur + ", " + part).strip() if cur else part.strip()
                if cur and len(cand) > max_chars:
                    chunks.append(cur.rstrip() + ",")
                    cur = part.strip()
                else:
                    cur = cand
            if cur:
                chunks.append(cur.rstrip())
            pieces = [c for c in chunks if c]
        if len(pieces) <= 1:
            out.append({"start": float(s["start"]), "end": float(s["end"]), "text": txt})
            continue
        total_chars = sum(len(p) for p in pieces)
        t = float(s["start"])
        for p in pieces:
            span = dur * (len(p) / total_chars)
            out.append({"start": round(t, 3), "end": round(t + span, 3), "text": p})
            t += span
    return out


def group_segments(rel: list, max_pause: float = 0.45, max_chars: int = 125) -> list:
    """Agrupa falas curtas contíguas em blocos naturais, sem criar um monólogo único."""
    groups = []
    for s in rel:
        txt = s["text"].strip()
        if not txt:
            continue
        if groups:
            g = groups[-1]
            prev = g["text"].rstrip()
            can_join = (
                s["start"] - g["end"] <= max_pause
                and len(prev) + len(txt) + 1 <= max_chars
                and prev[-1] not in ".!?…"
            )
            if can_join:
                sep = " " if txt[0].isupper() else ", "
                g["text"] = prev + sep + txt
                g["end"] = s["end"]
                continue
        groups.append({"start": s["start"], "end": s["end"], "text": txt})
    return groups


def wrap_srt_text(text: str, max_chars: int = 36) -> str:
    words = text.split()
    lines, cur = [], ""
    for w in words:
        if cur and len(cur) + len(w) + 1 > max_chars:
            lines.append(cur)
            cur = w
        else:
            cur = (cur + " " + w).strip()
    if cur:
        lines.append(cur)
    return "\n".join(lines)


def fmt_srt(seconds: float) -> str:
    ms = max(0, int(round(seconds * 1000)))
    h, rem = divmod(ms, 3600000)
    m, rem = divmod(rem, 60000)
    s, ms = divmod(rem, 1000)
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


def write_srt(items: list, path: Path) -> None:
    lines = []
    for i, it in enumerate(items, 1):
        lines.append(str(i))
        lines.append(f"{fmt_srt(it['clipStart'])} --> {fmt_srt(it['clipStart'] + it['duration'])}")
        lines.append(wrap_srt_text(it["text"]))
        lines.append("")
    path.write_text("\n".join(lines), encoding="utf-8")


def escape_srt_filter(path: Path) -> str:
    return str(path.resolve()).replace("\\", "/").replace(":", "\\:").replace("'", "\\'")


def target_clips(project: Path) -> list:
    """Lista de (nome_do_clipe_base, arquivo_video_final, inicio, duracao)."""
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


def place_items(items: list, dur: float, tail_pad: float, max_atempo: float, cuts: list = None) -> tuple:
    """Posiciona os blocos nos cortes de cena/anchors, sem sobreposição e SEM cortar texto."""
    placed, warnings = [], []
    prev_end = 0.0
    for it in items:
        anchor = snap_anchor(it["anchor"], cuts or [], prev_end, tolerance=0.9)
        st = max(anchor, prev_end + 0.06)
        avail = max(0.1, (dur - tail_pad) - st)
        # acelera suavemente o quanto for preciso para a fala INTEIRA caber
        atempo = max(1.0, it["dur"] / (avail * 0.985))
        if atempo > max_atempo or st >= dur - tail_pad - 0.25:
            warnings.append(f"trecho nao coube sem acelerar demais (atempo {atempo:.2f}): {it['text'][:60]}")
            continue
        real_dur = it["dur"] / atempo
        placed.append({
            "text": it["text"], "clipStart": round(st, 2),
            "anchor": round(anchor, 2), "duration": round(real_dur, 2),
            "atempo": round(atempo, 3), "audio": it["path"].name,
        })
        prev_end = st + real_dur
    return placed, warnings


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--project-dir", required=True)
    ap.add_argument("--voice", default="pt-BR-FranciscaNeural")
    ap.add_argument("--original-volume", type=float, default=0.08)
    ap.add_argument("--narration-volume", type=float, default=1.0)
    ap.add_argument("--max-rate", type=int, default=20)
    ap.add_argument("--no-reburn", action="store_true")
    args = ap.parse_args()

    project = Path(args.project_dir).resolve()
    segs = split_long_segments(load_segments(project))
    ffmpeg = find_bin("ffmpeg")
    ffprobe = find_bin("ffprobe")
    tmp_dir = project / "_nar_tmp"
    tmp_dir.mkdir(parents=True, exist_ok=True)
    tail_pad = 0.30
    report = {
        "voice": args.voice, "originalVolume": args.original_volume,
        "strategy": "por cena, agrupamento natural, legendas sincronizadas", "clips": [],
    }
    manifest_path = project / "subtitles-manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8", errors="replace")) if manifest_path.exists() else None

    for ci, (base, final_name, start_orig, dur) in enumerate(target_clips(project), 1):
        rel = [{"start": max(0.0, float(s["start"]) - start_orig),
                "end": min(dur + 0.5, float(s["end"]) - start_orig), "text": s["text"]}
               for s in segs if s["end"] > start_orig + 0.05 and s["start"] < start_orig + dur - 0.05]
        if not rel:
            continue
        groups = group_segments(rel)
        cuts = detect_cuts(ffmpeg, project / base)

        # Sintetiza no ritmo mais natural que caiba nos slots (0..max_rate, passo 2%).
        cache = {}
        def synth_rate(rate: int) -> list:
            out = []
            for gi, g in enumerate(groups):
                key = (gi, rate)
                if key not in cache:
                    p = tmp_dir / f"nar_{ci}_{gi}_r{rate}.mp3"
                    asyncio.run(synth(g["text"], args.voice, p, f"+{rate}%"))
                    cache[key] = {"path": p, "dur": duration_of(ffprobe, p)}
                out.append({"text": g["text"], "anchor": g["start"], **cache[key]})
            return out

        items = synth_rate(0)
        total_base = sum(i["dur"] for i in items)
        rate_min = min(args.max_rate, max(0, int(math.ceil((total_base / max(1.0, dur - tail_pad - 0.55) - 1) * 100 / 2) * 2)))
        chosen = None
        best = None
        for r in range(rate_min, args.max_rate + 1, 2):
            cand = synth_rate(r)
            pl, warns = place_items(cand, dur, tail_pad, max_atempo=1.14, cuts=cuts)
            entry = (r, cand, pl, warns)
            if best is None or (len(pl), -len(warns)) > (len(best[2]), -len(best[3])):
                best = entry
            drift = max((p["clipStart"] - p["anchor"] for p in pl), default=0.0)
            if len(pl) == len(cand) and drift <= 0.9 and all(p["atempo"] <= 1.06 for p in pl):
                break
        rate, items, placed, warnings = best
        for p in placed:
            for it in items:
                if it["path"].name == p["audio"]:
                    p["rate"] = f"+{rate}%"
                    break

        # Legenda sincronizada: re-queima sobre o clipe BASE (sem legenda antiga).
        srt_path = project / f"{Path(base).stem}.sync.pt.srt"
        write_srt(placed, srt_path)
        out_path = project / f"{Path(base).stem}.sub.pt-nar.mp4"
        video_base = project / base
        use_base = video_base.exists()
        source_video = video_base if use_base else project / final_name

        cmd = [ffmpeg, "-y", "-i", str(source_video)]
        charts = []
        if not args.no_reburn:
            # libass escala MarginV/FontSize de SRT por ~6.67x (PlayRes padrao 288 -> 1920)
            # FontSize=15 + MarginV=68 => legenda em ~48%..78% da altura, fora da UI do TikTok
            style = "FontName=Arial,FontSize=15,Outline=3,Shadow=1,Alignment=2,MarginV=68"
            charts.append(f"[0:v]subtitles='{escape_srt_filter(srt_path)}':force_style='{style}'[v]")
        charts.append(f"[0:a]volume={args.original_volume},aresample=48000[orig]")
        labels = ["[orig]"]
        for si, p in enumerate(placed):
            cmd += ["-i", str(tmp_dir / p["audio"])]
            idx = (len(cmd) - 4) // 2
            delay_ms = int(round(p["clipStart"] * 1000))
            chain = (
                "silenceremove=start_periods=1:start_duration=0.02:start_threshold=-45dB,"
                "areverse,silenceremove=start_periods=1:start_duration=0.03:start_threshold=-45dB,"
                "areverse,volume=" + str(args.narration_volume)
            )
            if p["atempo"] > 1.01:
                chain += f",atempo={p['atempo']:.3f}"
            chain += (
                f",apad,atrim=0:{p['duration']:.3f},"
                f"afade=t=in:st=0:d=0.04,afade=t=out:st={max(0.0, p['duration'] - 0.08):.3f}:d=0.08,"
                f"adelay={delay_ms}:all=1,aresample=48000"
            )
            charts.append(f"[{idx}:a]{chain}[s{si}]")
            labels.append(f"[s{si}]")
        charts.append("".join(labels) + f"amix=inputs={len(labels)}:duration=first:dropout_transition=0:normalize=0,alimiter=limit=0.95[aout]")
        cmd += ["-filter_complex", ";".join(charts),
                "-map", "[v]" if not args.no_reburn else "0:v", "-map", "[aout]",
                "-c:v", "copy" if args.no_reburn else "libx264",
                "-preset", "veryfast", "-crf", "20",
                "-c:a", "aac", "-b:a", "128k", "-t", f"{dur:.3f}", str(out_path)]
        r = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, check=False)
        if r.returncode != 0 or not out_path.exists():
            print(f"FALHA na mixagem sincronizada de {final_name}: {r.stderr[-500:]}")
            continue
        report["clips"].append({
            "clip": base, "videoBase": base if use_base else final_name,
            "output": out_path.name, "subtitleFile": srt_path.name,
            "cuts": cuts, "segments": placed, "warnings": warnings,
        })
        if warnings:
            print(f"AVISO: {len(warnings)} trecho(s) nao couberam no clipe: {warnings[0]}")
        if manifest:
            for entry in manifest.get("clips", []):
                if entry.get("clip") == base:
                    entry["burned"] = out_path.name
                    entry["srts"]["pt"] = srt_path.name
                    entry["burn_lang"] = "pt"
        print(f"OK sincronizado: {out_path.name} ({len(placed)} trecho(s), ritmo +{rate}%, cortes {len(cuts)})")

    (project / "narration-sync.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    if manifest:
        manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    shutil.rmtree(tmp_dir, ignore_errors=True)


if __name__ == "__main__":
    main()
