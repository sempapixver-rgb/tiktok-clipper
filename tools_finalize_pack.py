"""Consolida a legenda da publicacao a partir da narração sincronizada final.

Evita os tres problemas do fluxo antigo:
  - BOM UTF-8 no inicio de caption.txt (PS 5.1 Set-Content -Encoding UTF8);
  - truncamento no meio de palavra (clean[:180]);
  - texto/hashtags divergentes da narração e do conteúdo.

Uso:
  python tools_finalize_pack.py --project-dir exports/<pacote>
"""
import argparse
import importlib.util
import json
import re
from pathlib import Path


def load_pack_module(project: Path):
    spec = importlib.util.spec_from_file_location("tools_make_pack", project.parent.parent / "tools_make_pack.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def clean_sentences(text: str) -> str:
    text = re.sub(r"\s+", " ", text).strip()
    if text and text[-1] in ",;:":
        text = text[:-1].rstrip()
    if text and text[-1] not in ".!?…":
        text += "."
    return text


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--project-dir", required=True)
    ap.add_argument("--language", default="pt")
    args = ap.parse_args()

    project = Path(args.project_dir).resolve()
    sync = project / "narration-sync.json"
    if not sync.exists():
        raise SystemExit("narration-sync.json nao encontrado")
    report = json.loads(sync.read_text(encoding="utf-8"))
    parts = []
    for clip in report.get("clips", []):
        for seg in clip.get("segments", []):
            t = clean_sentences(seg.get("text", ""))
            if t and t not in parts:
                parts.append(t)
    full = " ".join(parts).strip()
    if not full:
        raise SystemExit("Nenhum texto narrado encontrado")

    lang = args.language[:2]
    hooks = {
        'pt': 'Você viu isso?',
        'en': 'Did you see this?',
        'es': '¿Viste esto?',
    }
    hook = hooks.get(lang, hooks['pt'])
    base = full
    if len(base) > 190:
        cut = base[:190].rsplit(' ', 1)[0].rstrip(',.;:!?')
        base = cut + '\u2026'

    pack = load_pack_module(project)
    tags = pack.hashtags_from_text(full, "", lang)
    caption = f"{hook} {base}\n\n{tags}" if hook else f"{base}\n\n{tags}"

    # UTF-8 sem BOM
    (project / 'caption.txt').write_text(caption, encoding='utf-8', newline='\n')
    (project / 'hashtags.txt').write_text(tags + '\n', encoding='utf-8', newline='\n')
    print(json.dumps({'ok': True, 'caption': 'caption.txt', 'hashtags': tags, 'chars': len(base)}, ensure_ascii=False))


if __name__ == '__main__':
    main()
