"""Turn a generated image on a flat key colour into a trimmed RGBA sprite.

The generator is asked for a flat chroma background (default pure green
#00FF00). We flood-fill from the border with a colour-distance tolerance, so
key-coloured pixels inside the character (rare, but possible) are kept, then
soften the edge and remove key-colour spill from the outline.
"""

from __future__ import annotations

import sys
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

KEYS = {"green": (0, 255, 0), "magenta": (255, 0, 255), "blue": (0, 0, 255)}


def _border_fill(dist: np.ndarray, tol: float) -> np.ndarray:
    h, w = dist.shape
    bg = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        q.append((0, x))
        q.append((h - 1, x))
    for y in range(h):
        q.append((y, 0))
        q.append((y, w - 1))
    while q:
        y, x = q.popleft()
        if bg[y, x] or dist[y, x] > tol:
            continue
        bg[y, x] = True
        if y > 0:
            q.append((y - 1, x))
        if y < h - 1:
            q.append((y + 1, x))
        if x > 0:
            q.append((y, x - 1))
        if x < w - 1:
            q.append((y, x + 1))
    return bg


def cut(src: Path, dst: Path, key: str = "green", tol: float = 120.0, pad: int = 4) -> tuple[int, int]:
    img = Image.open(src).convert("RGB")
    rgb = np.asarray(img).astype(np.float32)
    # Key on the real background colour: the median of the outer 2 px border.
    border = np.concatenate([rgb[:2].reshape(-1, 3), rgb[-2:].reshape(-1, 3), rgb[:, :2].reshape(-1, 3), rgb[:, -2:].reshape(-1, 3)])
    k = np.median(border, axis=0)
    dist = np.sqrt(((rgb - k) ** 2).sum(axis=2))
    bg = _border_fill(dist, tol)
    alpha = np.where(bg, 0, 255).astype(np.uint8)
    a_img = Image.fromarray(alpha).filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(0.8))
    alpha = np.asarray(a_img).astype(np.float32) / 255.0
    # Spill removal: pull the key channel down to the other channels near edges.
    out = rgb.copy()
    edge = (alpha > 0) & (alpha < 1) | (dist < tol * 1.6)
    if key == "green":
        cap = np.maximum(out[..., 0], out[..., 2])
        out[..., 1] = np.where(edge, np.minimum(out[..., 1], cap), out[..., 1])
    elif key == "magenta":
        cap = out[..., 1]
        out[..., 0] = np.where(edge, np.minimum(out[..., 0], np.maximum(cap, out[..., 0] * 0.6)), out[..., 0])
        out[..., 2] = np.where(edge, np.minimum(out[..., 2], np.maximum(cap, out[..., 2] * 0.6)), out[..., 2])
    rgba = np.dstack([out, alpha * 255.0]).clip(0, 255).astype(np.uint8)
    res = Image.fromarray(rgba, "RGBA")
    box = res.getbbox()
    if box is None:
        raise ValueError(f"{src}: nothing left after keying")
    l, t, r, b = box
    res = res.crop((max(0, l - pad), max(0, t - pad), min(res.width, r + pad), min(res.height, b + pad)))
    dst.parent.mkdir(parents=True, exist_ok=True)
    res.save(dst, optimize=True)
    return res.size


def pixelize(src: Path, dst: Path, cell: int = 4, colors: int = 24) -> None:
    """Snap an effect image to a chunky pixel grid with a limited palette."""
    img = Image.open(src).convert("RGBA")
    small = img.resize((max(1, img.width // cell), max(1, img.height // cell)), Image.Resampling.BOX)
    a = small.getchannel("A").point(lambda v: 255 if v >= 128 else 0)
    q = small.convert("RGB").quantize(colors=colors, method=Image.Quantize.MEDIANCUT).convert("RGB")
    q.putalpha(a)
    q.resize((small.width * cell, small.height * cell), Image.Resampling.NEAREST).save(dst, optimize=True)


if __name__ == "__main__":
    print(cut(Path(sys.argv[1]), Path(sys.argv[2]), *(sys.argv[3:4] or ["green"])))
