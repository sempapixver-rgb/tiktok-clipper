"""Narração neural natural com edge-tts (vozes neurais do Microsoft Edge).

Uso:
  python tools_edge_tts.py --text-file caption.txt --voice pt-BR-FranciscaNeural --out narration.mp3
  python tools_edge_tts.py --text "Frase curta" --rate="+10%" --out segmento.mp3
"""
import argparse
import asyncio
import re
from pathlib import Path

import edge_tts


def limpar_texto(texto: str) -> str:
    # Remove cabecalhos markdown, hashtags, marcadores de cena/timestamp
    # ([00:00:00 | cena frame.jpg]) e metadados do roteiro do narrador.
    texto = re.sub(r"(?m)^\s*#.*$", "", texto)
    texto = re.sub(r"(?m)^\s*\[[^\]]*\]\s*$", "", texto)
    texto = re.sub(r"(?m)^\s*V[ií]deo:.*$", "", texto)
    texto = re.sub(r"#\w+", "", texto)
    texto = re.sub(r"\s+", " ", texto).strip()
    return texto or "Vídeo cortado para o TikTok."


async def sintetizar(texto: str, voz: str, destino: str, rate: str = "+0%") -> None:
    destino = Path(destino)
    destino.parent.mkdir(parents=True, exist_ok=True)
    kwargs = {"rate": rate} if rate and rate != "+0%" else {}
    communicator = edge_tts.Communicate(texto, voz, **kwargs)
    await communicator.save(str(destino))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--text-file", default="")
    parser.add_argument("--text", default="")
    parser.add_argument("--voice", default="pt-BR-FranciscaNeural")
    parser.add_argument("--rate", default="+0%")
    parser.add_argument("--out", default="narration.mp3")
    args = parser.parse_args()

    raw = args.text if args.text else Path(args.text_file).read_text(encoding="utf-8", errors="replace")
    texto = limpar_texto(raw)
    asyncio.run(sintetizar(texto, args.voice, args.out, args.rate))
    print(f"OK: {args.out} ({args.voice})")


if __name__ == "__main__":
    main()
