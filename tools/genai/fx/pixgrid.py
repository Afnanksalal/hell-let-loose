"""Low-resolution pixel canvas for effect sprite sheets.

Every effect frame is drawn on a small grid of palette indices (one cell = one
"big pixel"), then upscaled with nearest-neighbour so each cell becomes a
CELL x CELL block (4 px by default). Drawing in palette indices means every
frame of a sheet shares the exact same colours: no anti-aliasing, no drift.

Index 0 is always transparent. Index 1 is always the ink outline colour.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np
from PIL import Image

CELL = 4
INK = "#1d1330"

# The shared bright effect palette. Effects pick a subset by name.
COLORS: dict[str, str] = {
    "ink": INK,
    "white": "#ffffff",
    "cream": "#fff4d6",
    "yellow": "#ffe23d",
    "gold": "#ffb81f",
    "tangerine": "#ff7a1f",
    "red": "#ff3b4e",
    "pink": "#ff3d8b",
    "rose": "#ff9ccb",
    "grape": "#8f3dff",
    "lilac": "#c9a2ff",
    "blue": "#3d7bff",
    "cyan": "#2de2ff",
    "ice": "#b8f6ff",
    "lime": "#a6ff3d",
    "green": "#3ddc6a",
    "stink": "#b9d63a",
    "stink_dark": "#6f8f22",
    "brown": "#9a6232",
    "brown_dark": "#5c3517",
    "smoke": "#e6def2",
    "smoke_dark": "#a99cc4",
    "night": "#5a4dff",
}


def hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


@dataclass
class Palette:
    """An ordered list of colour names. Index 0 transparent, 1 ink."""

    names: list[str]
    index: dict[str, int] = field(init=False)

    def __post_init__(self) -> None:
        if self.names[:1] != ["ink"]:
            self.names = ["ink"] + [n for n in self.names if n != "ink"]
        self.index = {n: i + 1 for i, n in enumerate(self.names)}

    def __getitem__(self, name: str) -> int:
        return self.index[name]

    def rgba_table(self) -> np.ndarray:
        table = np.zeros((len(self.names) + 1, 4), dtype=np.uint8)
        for n, i in self.index.items():
            table[i, :3] = hex_rgb(COLORS[n])
            table[i, 3] = 255
        return table

    def hexes(self) -> list[str]:
        return [COLORS[n] for n in self.names]


class Canvas:
    """A grid of palette indices, origin top-left, y down."""

    def __init__(self, w: int, h: int) -> None:
        self.w = w
        self.h = h
        self.px = np.zeros((h, w), dtype=np.uint8)

    # --- primitives -----------------------------------------------------

    def put(self, x: float, y: float, c: int) -> None:
        xi, yi = int(round(x)), int(round(y))
        if 0 <= xi < self.w and 0 <= yi < self.h:
            self.px[yi, xi] = c

    def _grid(self) -> tuple[np.ndarray, np.ndarray]:
        ys, xs = np.mgrid[0 : self.h, 0 : self.w]
        return xs + 0.5, ys + 0.5

    def disc(self, cx: float, cy: float, r: float, c: int) -> None:
        if r <= 0:
            return
        xs, ys = self._grid()
        m = (xs - cx) ** 2 + (ys - cy) ** 2 <= r * r
        self.px[m] = c

    def ellipse(self, cx: float, cy: float, rx: float, ry: float, c: int) -> None:
        if rx <= 0 or ry <= 0:
            return
        xs, ys = self._grid()
        m = ((xs - cx) / rx) ** 2 + ((ys - cy) / ry) ** 2 <= 1.0
        self.px[m] = c

    def ring(self, cx: float, cy: float, r: float, thick: float, c: int) -> None:
        if r <= 0 or thick <= 0:
            return
        xs, ys = self._grid()
        d = np.sqrt((xs - cx) ** 2 + (ys - cy) ** 2)
        m = (d <= r) & (d >= r - thick)
        self.px[m] = c

    def rect(self, x0: float, y0: float, w: float, h: float, c: int) -> None:
        x0i, y0i = int(round(x0)), int(round(y0))
        x1i, y1i = x0i + max(1, int(round(w))), y0i + max(1, int(round(h)))
        self.px[max(0, y0i) : max(0, min(self.h, y1i)), max(0, x0i) : max(0, min(self.w, x1i))] = c

    def polygon(self, pts: list[tuple[float, float]], c: int) -> None:
        """Even-odd fill of a polygon in cell coordinates."""
        xs, ys = self._grid()
        inside = np.zeros((self.h, self.w), dtype=bool)
        n = len(pts)
        for i in range(n):
            x1, y1 = pts[i]
            x2, y2 = pts[(i + 1) % n]
            if y1 == y2:
                continue
            cond = (ys >= min(y1, y2)) & (ys < max(y1, y2))
            xint = x1 + (ys - y1) * (x2 - x1) / (y2 - y1)
            inside ^= cond & (xs < xint)
        self.px[inside] = c

    def star(self, cx: float, cy: float, r_out: float, r_in: float, points: int, rot: float, c: int) -> None:
        pts = []
        for i in range(points * 2):
            a = rot + math.pi * i / points - math.pi / 2
            r = r_out if i % 2 == 0 else r_in
            pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
        self.polygon(pts, c)

    def diamond(self, cx: float, cy: float, rx: float, ry: float, c: int) -> None:
        self.polygon([(cx, cy - ry), (cx + rx, cy), (cx, cy + ry), (cx - rx, cy)], c)

    def line(self, x0: float, y0: float, x1: float, y1: float, c: int, width: float = 1.0) -> None:
        steps = int(max(abs(x1 - x0), abs(y1 - y0)) * 2) + 1
        for i in range(steps + 1):
            t = i / max(1, steps)
            x = x0 + (x1 - x0) * t
            y = y0 + (y1 - y0) * t
            if width <= 1.0:
                self.put(x - 0.5, y - 0.5, c)
            else:
                self.disc(x, y, width / 2.0, c)

    def ray(self, cx: float, cy: float, angle: float, r0: float, r1: float, width: float, c: int) -> None:
        """A tapered spike from radius r0 to r1 (a wedge, wide at r0)."""
        dx, dy = math.cos(angle), math.sin(angle)
        nx, ny = -dy, dx
        hw = width / 2.0
        p0 = (cx + dx * r0 + nx * hw, cy + dy * r0 + ny * hw)
        p1 = (cx + dx * r0 - nx * hw, cy + dy * r0 - ny * hw)
        tip = (cx + dx * r1, cy + dy * r1)
        self.polygon([p0, tip, p1], c)

    def teardrop(self, cx: float, cy: float, r: float, c: int, up: bool = True) -> None:
        """A drop: a disc with a point. `up` points the tip up."""
        self.disc(cx, cy, r, c)
        s = -1 if up else 1
        self.polygon([(cx - r * 0.9, cy + s * r * 0.2), (cx, cy + s * r * 2.2), (cx + r * 0.9, cy + s * r * 0.2)], c)

    def bitmap(self, rows: list[str], x0: int, y0: int, colors: dict[str, int], scale: int = 1) -> None:
        """Stamp an ASCII bitmap. '.' or ' ' is skipped; other chars map through `colors`."""
        for j, row in enumerate(rows):
            for i, ch in enumerate(row):
                if ch in ". ":
                    continue
                c = colors.get(ch)
                if c is None:
                    continue
                self.rect(x0 + i * scale, y0 + j * scale, scale, scale, c)

    def stamp(self, idx: np.ndarray, cx: float, cy: float, scale: float = 1.0, keep: np.ndarray | None = None) -> None:
        """Paste an index image centred on (cx, cy), nearest-neighbour scaled."""
        if scale <= 0:
            return
        sh, sw = idx.shape
        dw, dh = max(1, int(round(sw * scale))), max(1, int(round(sh * scale)))
        ys = (np.arange(dh) / scale).astype(int).clip(0, sh - 1)
        xs = (np.arange(dw) / scale).astype(int).clip(0, sw - 1)
        scaled = idx[np.ix_(ys, xs)]
        if keep is not None:
            scaled = np.where(keep[np.ix_(ys, xs)], scaled, 0)
        x0 = int(round(cx - dw / 2))
        y0 = int(round(cy - dh / 2))
        for j in range(dh):
            yy = y0 + j
            if not 0 <= yy < self.h:
                continue
            for i in range(dw):
                xx = x0 + i
                v = scaled[j, i]
                if v and 0 <= xx < self.w:
                    self.px[yy, xx] = v

    # --- passes ---------------------------------------------------------

    def outline(self, ink: int = 1, diagonal: bool = False) -> None:
        """Paint ink on every empty cell touching a filled one."""
        filled = self.px > 0
        grow = np.zeros_like(filled)
        grow[1:, :] |= filled[:-1, :]
        grow[:-1, :] |= filled[1:, :]
        grow[:, 1:] |= filled[:, :-1]
        grow[:, :-1] |= filled[:, 1:]
        if diagonal:
            grow[1:, 1:] |= filled[:-1, :-1]
            grow[:-1, :-1] |= filled[1:, 1:]
            grow[1:, :-1] |= filled[:-1, 1:]
            grow[:-1, 1:] |= filled[1:, :-1]
        self.px[grow & ~filled] = ink

    def erase_disc(self, cx: float, cy: float, r: float) -> None:
        self.disc(cx, cy, r, 0)

    def dither_erase(self, amount: float, rng: np.random.Generator) -> None:
        """Remove a random fraction of filled cells (dissolve)."""
        if amount <= 0:
            return
        m = rng.random(self.px.shape) < amount
        self.px[m] = 0

    def checker_erase(self, phase: int = 0) -> None:
        """Remove every other cell in a checkerboard (a clean 50% fade)."""
        ys, xs = np.mgrid[0 : self.h, 0 : self.w]
        self.px[((xs + ys + phase) % 2) == 0] = 0

    def recolor(self, src: int, dst: int) -> None:
        self.px[self.px == src] = dst


def to_rgba(canvas: Canvas, pal: Palette, cell: int = CELL) -> Image.Image:
    table = pal.rgba_table()
    rgba = table[canvas.px]
    img = Image.fromarray(rgba, "RGBA")
    return img.resize((canvas.w * cell, canvas.h * cell), Image.Resampling.NEAREST)


def pack_sheet(frames: list[Image.Image], columns: int) -> Image.Image:
    fw, fh = frames[0].size
    rows = math.ceil(len(frames) / columns)
    sheet = Image.new("RGBA", (fw * columns, fh * rows), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        sheet.paste(f, ((i % columns) * fw, (i // columns) * fh))
    return sheet


def stamp_from_image(path: Path, pal: Palette, cells: int, tol: float = 110.0) -> np.ndarray:
    """Turn a generated reference on a green key into a palette-index stamp.

    The image is keyed on its border colour, trimmed, box-downscaled so its
    longest side is `cells`, and each kept pixel snapped to the nearest
    palette colour. Ink is kept, so the model's outline survives.
    """
    img = Image.open(path).convert("RGB")
    rgb = np.asarray(img).astype(np.float32)
    border = np.concatenate([rgb[:2].reshape(-1, 3), rgb[-2:].reshape(-1, 3), rgb[:, :2].reshape(-1, 3), rgb[:, -2:].reshape(-1, 3)])
    key = np.median(border, axis=0)
    dist = np.sqrt(((rgb - key) ** 2).sum(axis=2))
    # Flood fill from the border (reuse the cut-out logic's idea, vectorised by iteration).
    bg = np.zeros(dist.shape, dtype=bool)
    near = dist <= tol
    bg[0, :] = near[0, :]
    bg[-1, :] = near[-1, :]
    bg[:, 0] = near[:, 0]
    bg[:, -1] = near[:, -1]
    while True:
        grown = bg.copy()
        grown[1:, :] |= bg[:-1, :]
        grown[:-1, :] |= bg[1:, :]
        grown[:, 1:] |= bg[:, :-1]
        grown[:, :-1] |= bg[:, 1:]
        grown &= near
        if (grown == bg).all():
            break
        bg = grown
    alpha = ~bg
    ys, xs = np.where(alpha)
    if len(xs) == 0:
        raise ValueError(f"{path}: nothing left after keying")
    rgb = rgb[ys.min() : ys.max() + 1, xs.min() : xs.max() + 1]
    alpha = alpha[ys.min() : ys.max() + 1, xs.min() : xs.max() + 1]
    h, w = alpha.shape
    s = cells / max(h, w)
    tw, th = max(1, int(round(w * s))), max(1, int(round(h * s)))
    small = np.asarray(Image.fromarray(rgb.astype(np.uint8)).resize((tw, th), Image.Resampling.BOX)).astype(np.float32)
    a_small = np.asarray(Image.fromarray((alpha * 255).astype(np.uint8)).resize((tw, th), Image.Resampling.BOX)) >= 128
    table = pal.rgba_table()[1:, :3].astype(np.float32)
    d = ((small[:, :, None, :] - table[None, None, :, :]) ** 2).sum(axis=3)
    idx = (d.argmin(axis=2) + 1).astype(np.uint8)
    idx[~a_small] = 0
    return idx


def save_stamp(idx: np.ndarray, pal: Palette, path: Path) -> None:
    """Store a stamp as a small RGBA PNG (exact palette colours, editable by hand)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(pal.rgba_table()[idx], "RGBA").save(path, optimize=True)


def load_stamp(path: Path, pal: Palette) -> np.ndarray:
    """Read a stamp PNG back into palette indices (nearest colour; alpha < 128 is empty)."""
    img = np.asarray(Image.open(path).convert("RGBA")).astype(np.float32)
    table = pal.rgba_table()[1:, :3].astype(np.float32)
    d = ((img[:, :, None, :3] - table[None, None, :, :]) ** 2).sum(axis=3)
    idx = (d.argmin(axis=2) + 1).astype(np.uint8)
    idx[img[:, :, 3] < 128] = 0
    return idx


def ease_out(t: float) -> float:
    return 1.0 - (1.0 - t) ** 2


def ease_in(t: float) -> float:
    return t * t
