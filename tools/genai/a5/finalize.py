"""Adds a provenance row for every generated UI PNG that has none yet, and checks the PNG rules."""
from __future__ import annotations

import pathlib

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[3]
UI = ROOT / "assets" / "ui"
RAW = pathlib.Path(r"D:\hll-genai\a5\raw")
PROV = ROOT / "assets" / "provenance.md"


def model_of(rel: str) -> str:
    stem = rel.replace("/", "__").removesuffix(".png")
    if (RAW / f"{stem}_3-pro.png").exists():
        return "Gemini 3 Pro Image"
    return "Gemini 2.5 Flash Image"


def main() -> None:
    text = PROV.read_text(encoding="utf-8")
    rows = []
    bad = []
    for png in sorted(UI.rglob("*.png")):
        rel = png.relative_to(UI).as_posix()
        key = f"assets/ui/{rel}"
        size = png.stat().st_size
        im = Image.open(png)
        if size >= 1024 * 1024 or "A" not in im.getbands():
            bad.append((key, size, im.getbands()))
        if f"| {key} |" in text:
            continue
        rows.append(
            f"| {key} | Hell Let Loose project (AI-assisted, Google {model_of(rel)}) | Generated with tools/genai/a5 "
            f"(prompts in the scripts, art direction in tools/genai/style.py), keyed from a flat green background to alpha | "
            f"Repository license (all rights reserved) | None | A5 UI and item icon pass (D250) |"
        )
    if rows:
        PROV.write_text(text.rstrip("\n") + "\n" + "\n".join(rows) + "\n", encoding="utf-8")
    print(f"added {len(rows)} rows; problems: {bad}")


if __name__ == "__main__":
    main()
