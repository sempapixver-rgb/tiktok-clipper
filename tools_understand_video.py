"""Entendimento detalhado do vídeo para o Agente Narrador.

Extrai frames com timestamp, transcreve com faster-whisper (com timestamps de
palavra) e produz:
  - frames/frame_XXXXXX.jpg  (+ frames/manifest.json)
  - transcript.srt
  - transcript.json
  - understanding.md   (linha do tempo: imagem + fala)
  - narration.md       (roteiro detalhado para narração em pt-BR)

Uso:
  python tools_understand_video.py --video caminho.mp4 --out-dir projects/meu-video [--interval 3]
"""
import argparse
import json
import subprocess
import shutil
from pathlib import Path


def find_ffmpeg() -> str:
    exe = shutil.which("ffmpeg")
    if exe:
        return exe
    links = Path.home() / "AppData/Local/Microsoft/WinGet/Links/ffmpeg.exe"
    if links.exists():
        return str(links)
    raise RuntimeError("ffmpeg nao encontrado no PATH")


def fmt_ts(seconds: float, srt: bool = False) -> str:
    ms = max(0, int(round(seconds * 1000)))
    h, rem = divmod(ms, 3600000)
    m, rem = divmod(rem, 60000)
    s, ms = divmod(rem, 1000)
    sep = "," if srt else ":"
    return f"{h:02d}:{m:02d}:{s:02d}{sep}{ms:03d}"


def extract_frames(ffmpeg: str, video: Path, frames_dir: Path, interval: float) -> list:
    frames_dir.mkdir(parents=True, exist_ok=True)
    cmd = [
        ffmpeg, "-y", "-i", str(video),
        "-vf", f"fps=1/{interval},scale=720:-2",
        "-q:v", "4",
        str(frames_dir / "frame_%06d.jpg"),
    ]
    subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    items = []
    for i, path in enumerate(sorted(frames_dir.glob("frame_*.jpg"))):
        items.append({"index": i, "time": round(i * interval, 2), "path": str(path)})
    (frames_dir / "manifest.json").write_text(
        json.dumps({"interval": interval, "frames": items}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    return items


PT_PROMPT = (
    'Portugu\u00eas do Brasil. Fala natural em v\u00eddeo: casa, fam\u00edlia, filho, '
    'pol\u00edcia, cadeia, sandu\u00edche, cigarro, inadequado, bullying, historinha.'
)

def transcribe(video: Path, out_dir: Path, model_size: str = "small", beam_size: int = 5):
    from faster_whisper import WhisperModel

    model = WhisperModel(model_size, device="cpu", compute_type="int8")
    segments, info = model.transcribe(
        str(video), language="pt", beam_size=beam_size, vad_filter=False,
        initial_prompt=PT_PROMPT, condition_on_previous_text=True, word_timestamps=False,
    )
    segs = []
    for seg in segments:
        segs.append({
            "start": round(float(seg.start), 2),
            "end": round(float(seg.end), 2),
            "text": seg.text.strip(),
        })

    srt_lines = []
    for i, s in enumerate(segs, 1):
        srt_lines.append(str(i))
        srt_lines.append(f"{fmt_ts(s['start'], True)} --> {fmt_ts(s['end'], True)}")
        srt_lines.append(s["text"])
        srt_lines.append("")
    (out_dir / "transcript.srt").write_text("\n".join(srt_lines), encoding="utf-8")
    (out_dir / "transcript.json").write_text(
        json.dumps({"language": info.language, "segments": segs}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    return segs


def build_documents(segs: list, frames: list, out_dir: Path, video: Path) -> None:
    # Linha do tempo cruzando frames e fala.
    lines = [
        f"# Entendimento do vídeo: {video.name}",
        "",
        f"- Frames extraídos: {len(frames)} (a cada {frames[0]['time'] if frames else 0} s aproximadamente)",
        f"- Trechos transcritos: {len(segs)}",
        "- Agente responsável: `.opencode/agents/narrador.md`",
        "",
        "## Linha do tempo (imagem + fala)",
        "",
    ]
    for s in segs:
        mid = (s["start"] + s["end"]) / 2
        near = min(frames, key=lambda f: abs(f["time"] - mid)) if frames else None
        frame_ref = f"`{Path(near['path']).name}` (~{fmt_ts(near['time'])})" if near else "(sem frame)"
        lines.append(f"- **[{fmt_ts(s['start'])} → {fmt_ts(s['end'])}]** {frame_ref}")
        lines.append(f"  Fala: {s['text']}")
    lines.append("")
    lines.append("## Frames disponíveis")
    lines.append("")
    for f in frames:
        lines.append(f"- `{Path(f['path']).name}` — {fmt_ts(f['time'])}")
    (out_dir / "understanding.md").write_text("\n".join(lines), encoding="utf-8")

    # Roteiro detalhado para narração: preserva cada trecho falado, em ordem,
    # com transições naturais e marcação de cena quando a fala muda de momento.
    nar = [
        "# Roteiro de narração detalhada (Agente Narrador)",
        "",
        f"Vídeo: {video.name}",
        "",
    ]
    for s in segs:
        mid = (s["start"] + s["end"]) / 2
        near = min(frames, key=lambda f: abs(f["time"] - mid)) if frames else None
        # Um timestamp por fala: mantem a sincronia fina mesmo quando a cena nao muda
        if near:
            nar.append(f"[{fmt_ts(s['start'])} | cena {Path(near['path']).name}]")
        nar.append(s["text"])
        nar.append("")
    if not segs:
        nar.append("(Sem fala detectada; descreva os frames listados em understanding.md.)")
        nar.append("")
    (out_dir / "narration.md").write_text("\n".join(nar), encoding="utf-8")


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--video", required=True)
    p.add_argument("--out-dir", required=True)
    p.add_argument("--interval", type=float, default=3.0)
    p.add_argument("--model", default="small")
    p.add_argument("--beam-size", type=int, default=5)
    p.add_argument("--skip-frames", action="store_true")
    args = p.parse_args()

    video = Path(args.video).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    frames = [] if args.skip_frames else extract_frames(find_ffmpeg(), video, out_dir / "frames", args.interval)
    segs = transcribe(video, out_dir, args.model, args.beam_size)
    build_documents(segs, frames, out_dir, video)

    print(json.dumps({
        "ok": True,
        "video": str(video),
        "frames": len(frames),
        "segments": len(segs),
        "understanding": str(out_dir / "understanding.md"),
        "narration": str(out_dir / "narration.md"),
    }, ensure_ascii=False))


if __name__ == "__main__":
    main()
