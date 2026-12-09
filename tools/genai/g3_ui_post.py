"""G3: turn raw generated UI art into the shipped assets.

usage: python g3_ui_post.py   (run from the repo root)

Nine-patch art is rebuilt so its centre row and column are a single stretched
line of pixels: the middle of every piece is flat by construction, which makes
the StyleBoxTexture slices stretch cleanly at any size.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageEnhance

sys.path.insert(0, str(Path(__file__).parent))
from cutout import cut  # noqa: E402

RAW = Path(r"D:\hll-genai\g3\raw")
CUT = Path(r"D:\hll-genai\g3\cut")
ROOT = Path(__file__).resolve().parents[2]
UI = ROOT / "assets" / "ui"
NP = UI / "nine"
LANCZOS = Image.Resampling.LANCZOS


def keyed(name: str) -> Image.Image:
    dst = CUT / f"{name}.png"
    cut(RAW / f"{name}.png", dst, pad=2)
    return Image.open(dst).convert("RGBA")


def nine_patch(img: Image.Image, w: int, h: int, mx: int, my: int) -> Image.Image:
    """Resize to w x h, then replace the centre cross with a stretched single line."""
    src = img.resize((w, h), LANCZOS)
    a = np.asarray(src)
    cx, cy = w // 2, h // 2
    cols = np.concatenate([a[:, :mx], np.repeat(a[:, cx : cx + 1], w - 2 * mx, axis=1), a[:, w - mx :]], axis=1)
    rows = np.concatenate([cols[:my], np.repeat(cols[cy : cy + 1], h - 2 * my, axis=0), cols[h - my :]], axis=0)
    return Image.fromarray(rows, "RGBA")


def stretch_h(img: Image.Image, w: int, h: int, mx: int) -> Image.Image:
    """Resize to h tall at the same aspect, caps of mx px, then stretch the middle to reach w wide."""
    scale = h / img.height
    sw = max(2 * mx + 2, round(img.width * scale))
    src = img.resize((sw, h), LANCZOS)
    a = np.asarray(src)
    cx = sw // 2
    out = np.concatenate([a[:, :mx], np.repeat(a[:, cx : cx + 1], w - 2 * mx, axis=1), a[:, sw - mx :]], axis=1)
    return Image.fromarray(out, "RGBA")


def tone(img: Image.Image, bright: float = 1.0, sat: float = 1.0) -> Image.Image:
    rgb = img.convert("RGB")
    rgb = ImageEnhance.Color(rgb).enhance(sat)
    rgb = ImageEnhance.Brightness(rgb).enhance(bright)
    out = rgb.convert("RGBA")
    out.putalpha(img.getchannel("A"))
    return out


def shift_down(img: Image.Image, px: int) -> Image.Image:
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.alpha_composite(img.crop((0, 0, img.width, img.height - px)), (0, px))
    return out


def buttons() -> None:
    base = keyed("button")
    w, h, mx, my = 84, 56, 24, 22
    normal = nine_patch(base, w, h, mx, my)
    states = {
        "button_normal": normal,
        "button_hover": tone(normal, 1.12, 1.1),
        "button_pressed": shift_down(tone(normal, 0.85, 1.0), 3),
        "button_disabled": tone(normal, 0.8, 0.0),
        "button_focus": tone(normal, 1.18, 1.15),
    }
    for k, v in states.items():
        v.save(NP / f"{k}.png", optimize=True)


def bars() -> None:
    frame = keyed("bar_frame")
    fill = keyed("bar_fill")
    # Legacy-size art used by the battle stage, household HUD and results card.
    stretch_h(frame, 800, 112, 56).save(UI / "bar_frame.png", optimize=True)
    stretch_h(fill, 736, 48, 24).save(UI / "bar_fill.png", optimize=True)
    lag = tone(stretch_h(fill, 736, 48, 24), 1.0, 0.25)
    arr = np.asarray(lag).astype(np.float32)
    arr[..., :3] = arr[..., :3] * 0.35 + np.array([255, 246, 224], dtype=np.float32) * 0.65 * (arr[..., 3:4] > 0)
    Image.fromarray(arr.clip(0, 255).astype(np.uint8), "RGBA").save(UI / "bar_lag.png", optimize=True)
    # 1x nine-patch pieces for the Theme ProgressBar.
    stretch_h(frame, 96, 28, 14).save(NP / "bar_background.png", optimize=True)
    stretch_h(fill, 96, 20, 10).save(NP / "bar_fill.png", optimize=True)


def panels() -> None:
    for name, out in (("panel", "panel_day"), ("panel_night", "panel_night")):
        img = Image.open(UI / f"{name}.png").convert("RGBA").resize((96, 96), LANCZOS)
        img.save(NP / f"{out}.png", optimize=True)
    for name in ("speech_bubble", "speech_bubble_night"):
        img = Image.open(UI / f"{name}.png").convert("RGBA")
        img.resize((img.width // 2, img.height // 2), LANCZOS).save(NP / f"{name}.png", optimize=True)


def banners() -> None:
    for name in ("card_morning", "card_day", "card_bedtime", "card_night"):
        keyed(name).resize((1920, 360), LANCZOS).save(UI / f"{name}.png", optimize=True)


def holds() -> None:
    for d in ("up", "down", "left", "right"):
        img = keyed(f"hold_{d}")
        h = img.height
        band = img.crop((0, int(h * 0.4), img.width, int(h * 0.6)))
        a = np.asarray(band)
        mid = a[a.shape[0] // 2 : a.shape[0] // 2 + 1]
        col = np.repeat(mid, 256, axis=0)
        strip = Image.fromarray(col, "RGBA")
        bw = 112
        strip = strip.resize((bw, 256), LANCZOS)
        out = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
        out.alpha_composite(strip, ((256 - bw) // 2, 0))
        out.save(UI / f"note_{d}_hold.png", optimize=True)


def cursors() -> None:
    (UI / "cursors").mkdir(exist_ok=True)
    for name in ("default", "pointer", "grab"):
        img = keyed(f"cursor_{name}")
        img.thumbnail((48, 48), LANCZOS)
        canvas = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
        canvas.alpha_composite(img, (0, 0))
        canvas.save(UI / "cursors" / f"cursor_{name}.png", optimize=True)
        a = np.asarray(canvas)[..., 3]
        ys, xs = np.nonzero(a > 128)
        if name == "grab":
            hot = (24, 24)
        else:
            top = ys.min()
            hot = (int(xs[ys <= top + 1].mean()), int(top))
        print("hotspot", name, hot)


if __name__ == "__main__":
    NP.mkdir(parents=True, exist_ok=True)
    CUT.mkdir(parents=True, exist_ok=True)
    buttons()
    bars()
    panels()
    banners()
    holds()
    cursors()
