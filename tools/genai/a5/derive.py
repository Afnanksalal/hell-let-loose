"""Builds the UI PNGs that are derived from generated art or rasterised from the existing SVG art.

- button_hover / button_pressed / button_disabled: tonal variants of the generated button.png.
- arrow_*: the generated note arrows, dimmed, as the idle receptors.
- logo_small: the generated logo at half size.
- bar_*, card_*, note_*_hold: the existing SVG art rasterised at 1x (no generated art yet, see the A5 report).
"""
from __future__ import annotations

import io
import pathlib

import pypdfium2 as pdfium
from PIL import Image, ImageEnhance
from reportlab.graphics import renderPDF
from svglib.svglib import svg2rlg

ROOT = pathlib.Path(__file__).resolve().parents[3]
UI = ROOT / "assets" / "ui"


def tone(im: Image.Image, bright: float = 1.0, sat: float = 1.0, shift: int = 0) -> Image.Image:
    a = im.getchannel("A")
    rgb = im.convert("RGB")
    rgb = ImageEnhance.Color(rgb).enhance(sat)
    rgb = ImageEnhance.Brightness(rgb).enhance(bright)
    out = rgb.convert("RGBA")
    out.putalpha(a)
    if shift:
        shifted = Image.new("RGBA", out.size, (0, 0, 0, 0))
        shifted.paste(out, (0, shift))
        out = shifted
    return out


def raster(name: str, scale: float = 2.0) -> Image.Image:
    d = svg2rlg(str(UI / (name + ".svg")))
    tmp = UI.parent.parent / "tools" / "genai" / "a5" / "_t.pdf"
    renderPDF.drawToFile(d, str(tmp))
    pdf = pdfium.PdfDocument(str(tmp))
    page = pdf[0]
    img = page.render(scale=scale, fill_color=(0, 0, 0, 0)).to_pil().convert("RGBA")
    pdf.close()
    tmp.unlink()
    return img


def main() -> None:
    btn = Image.open(UI / "button.png").convert("RGBA")
    tone(btn, 1.12, 1.15).save(UI / "button_hover.png", optimize=True)
    tone(btn, 0.82, 1.0, shift=max(1, btn.height // 40)).save(UI / "button_pressed.png", optimize=True)
    tone(btn, 0.95, 0.15).save(UI / "button_disabled.png", optimize=True)
    for d in ("left", "down", "up", "right"):
        n = Image.open(UI / f"note_{d}.png").convert("RGBA")
        t = tone(n, 0.75, 0.55)
        a = t.getchannel("A").point(lambda v: int(v * 0.8))
        t.putalpha(a)
        t.save(UI / f"arrow_{d}.png", optimize=True)
    logo = Image.open(UI / "logo.png").convert("RGBA")
    logo.resize((logo.width // 2, logo.height // 2), Image.Resampling.LANCZOS).save(UI / "logo_small.png", optimize=True)
    for name in ["bar_fill", "bar_frame", "bar_lag", "card_morning", "card_day", "card_bedtime", "card_night",
                 "note_up_hold", "note_down_hold", "note_left_hold", "note_right_hold"]:
        im = raster(name, 8 / 3 if name.startswith(("bar", "note")) else 4 / 3)
        im.save(UI / (name + ".png"), optimize=True)
        print(name, im.size)


if __name__ == "__main__":
    main()
