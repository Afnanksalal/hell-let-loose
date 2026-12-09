"""Dialogue portraits per age and emotion, composed from the age's own rig art (D213).

Usage: python portraits.py <age>
Writes assets/characters/portraits/babies/<age>/<emotion>.png (512x512 RGBA):
a bust (head, face swaps, shoulders, the default orange tuft) on a Spider-Verse
style badge: an offset colour disc with halftone dots and a misregistered ink ring.
"""
from __future__ import annotations

import json
import math
import shutil
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from common import ROOT
import rig_preview

EMO = {  # eyes, brows, mouth, backdrop colour
    "happy": ("happy", "neutral", "smile", (0, 214, 255)),
    "scared": ("wide", "worried", "o", (140, 70, 230)),
    "sneaky": ("narrow", "angry", "tongue", (150, 230, 40)),
    "determined": ("open", "angry", "closed", (255, 140, 20)),
    "hurt": ("hurt", "worried", "wide", (255, 60, 110)),
    "victory": ("happy", "raised", "scream", (255, 205, 30)),
}
CROP = {"baby": 0.66, "toddler": 0.58, "kid": 0.47, "teen": 0.40, "adult": 0.38}
HAIR_RGB = (255, 128, 40)
INK = (29, 19, 48, 255)


def badge(col: tuple[int, int, int], size: int = 512) -> Image.Image:
    im = Image.new("RGBA", (size, size))
    d = ImageDraw.Draw(im)
    c = size // 2
    r = int(size * 0.46)
    off = tuple(min(255, v + 60) for v in col)
    d.ellipse((c - r + 10, c - r + 6, c + r + 10, c + r + 6), fill=(255, 60, 160, 255))  # misprint
    d.ellipse((c - r, c - r, c + r, c + r), fill=col + (255,), outline=INK, width=10)
    dots = ImageDraw.Draw(im)
    step = 18
    for y in range(c - r, c + r, step):
        for x in range(c - r, c + r, step):
            dist = math.hypot(x - c, y - c)
            if dist < r - 14:
                rad = 2 + 5 * (dist / r)
                dots.ellipse((x - rad, y - rad, x + rad, y + rad), fill=off + (255,))
    d.ellipse((c - r, c - r, c + r, c + r), outline=INK, width=10)
    return im


def bust(age: str, eyes: str, brows: str, mouth: str) -> Image.Image:
    cdir = ROOT / "assets" / "characters" / f"base_{age}"
    pdir = ROOT / "assets" / "characters" / "baby_parts" / age
    rig = json.loads((cdir / "rig.json").read_text(encoding="utf-8"))
    tmp = Path(tempfile.mkdtemp()) / "c"
    shutil.copytree(cdir, tmp, ignore=shutil.ignore_patterns("previews", "source"))
    hair = pdir / "hair" / "hair_tuft_1.png"
    if hair.exists() and "hair" in rig["swaps"]:  # the default orange tuft when it is drawn for this age
        a = np.asarray(Image.open(hair).convert("RGBA")).astype(np.float32)
        a[..., :3] *= np.array(HAIR_RGB, dtype=np.float32) / 255.0
        Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGBA").save(tmp / "swaps" / "hair" / "tuft.png")
        rig["swaps"]["hair"]["frames"]["tuft"] = "swaps/hair/tuft.png"
        rig["swaps"]["hair"]["default"] = "tuft"
    rig["anims"] = {"p": {"fps": 12, "loop": False, "length": 2, "keys": {"head": [[0, -4, [0, 0], 1.0]]},
                          "swaps": {"eyes": [[0, eyes]], "brows": [[0, brows]], "mouth": [[0, mouth]]}}}
    (tmp / "rig.json").write_text(json.dumps(rig), encoding="utf-8")
    out = Image.open(rig_preview.render(tmp, "p", 0)).convert("RGBA")
    shutil.rmtree(tmp.parent, ignore_errors=True)
    # rig_preview paints an opaque backdrop; key it back out
    arr = np.asarray(out).copy()
    bg = (arr[..., 0] == 40) & (arr[..., 1] == 30) & (arr[..., 2] == 60)
    arr[bg, 3] = 0
    out = Image.fromarray(arr, "RGBA")
    out = out.crop(out.getbbox())
    return out.crop((0, 0, out.width, int(out.height * CROP[age])))


def make(age: str) -> None:
    dst = ROOT / "assets" / "characters" / "portraits" / "babies" / age
    dst.mkdir(parents=True, exist_ok=True)
    for emo, (e, b, m, col) in EMO.items():
        bg = badge(col)
        b_im = bust(age, e, b, m)
        s = min(470 / b_im.width, 470 / b_im.height)
        b_im = b_im.resize((int(b_im.width * s), int(b_im.height * s)), Image.Resampling.LANCZOS)
        # circular mask so the shoulders end inside the badge bottom edge
        mask = Image.new("L", bg.size, 0)
        ImageDraw.Draw(mask).ellipse((20, 20, 492, 492), fill=255)
        layer = Image.new("RGBA", bg.size)
        layer.alpha_composite(b_im, ((512 - b_im.width) // 2, 512 - b_im.height - 14))
        la = np.asarray(layer).copy()
        top = np.zeros((512, 512), bool)
        top[: 256, :] = True  # the head may break out of the badge at the top
        la[..., 3] = np.where(top | (np.asarray(mask) > 0), la[..., 3], 0)
        bg.alpha_composite(Image.fromarray(la, "RGBA"))
        bg.save(dst / f"{emo}.png", optimize=True)


if __name__ == "__main__":
    for a in sys.argv[1:]:
        make(a)
