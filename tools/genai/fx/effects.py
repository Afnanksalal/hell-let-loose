"""The Hell Let Loose pixel effects set, authored procedurally.

Each effect is a draw function over a low-res palette-index canvas (one cell
becomes a 4x4 block on export). Particle parameters come from a seeded RNG
that is re-created for every frame, so a particle keeps its identity from
frame to frame and the whole sheet is reproducible from the seed alone.

    python tools/genai/fx/effects.py            # build every effect
    python tools/genai/fx/effects.py hit_light  # build some
    python tools/genai/fx/effects.py --preview  # also write previews to D:\\hll-genai\\fx-preview

Output: assets/fx/<id>/sheet.png and assets/fx/<id>/fx.json.
"""

from __future__ import annotations

import json
import math
import sys
import zlib
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import pixgrid  # noqa: E402
from pixgrid import Canvas, Palette, ease_in, ease_out  # noqa: E402

REPO = HERE.parents[2]
OUT = REPO / "assets" / "fx"
STAMPS = HERE / "stamps"
PREVIEW = Path(r"D:\hll-genai\fx-preview")

TAU = math.tau


@dataclass
class Ctx:
    cv: Canvas
    P: Palette
    t: float  # 0..1 over the effect (loops: phase 0..1)
    i: int  # frame index
    n: int  # frame count
    seed: int
    cx: float = 0.0
    cy: float = 0.0

    def rng(self, salt: int = 0) -> np.random.Generator:
        return np.random.default_rng(self.seed * 7919 + salt)


@dataclass
class Spec:
    id: str
    draw: Callable[[Ctx], None]
    palette: list[str]
    frames: int
    fps: int = 24
    cells: tuple[int, int] = (32, 32)
    loop: bool = False
    blend: str = "normal"
    anchor: str = "center"  # center | bottom
    outline: bool = True
    desc: str = ""
    stamps: list[str] = field(default_factory=list)


_stamp_cache: dict[tuple[str, tuple[str, ...]], np.ndarray] = {}


def stamp(name: str, P: Palette) -> np.ndarray:
    key = (name, tuple(P.names))
    if key not in _stamp_cache:
        idx = pixgrid.load_stamp(STAMPS / f"{name}.png", P)
        _stamp_cache[key] = idx
    return _stamp_cache[key]


# --- shared motifs -----------------------------------------------------------


def spark(cv: Canvas, x: float, y: float, s: float, c: int, core: int | None = None) -> None:
    """A four-point twinkle of arm length s (cells)."""
    s = max(0.0, s)
    if s < 0.6:
        cv.put(x, y, c)
        return
    cv.diamond(x, y, s * 0.35 + 0.6, s, c)
    cv.diamond(x, y, s, s * 0.35 + 0.6, c)
    if core is not None and s >= 2:
        cv.rect(x - 0.5, y - 0.5, 1, 1, core)


def burst_particles(
    x: Ctx, count: int, dist: float, size: float, colors: list[int], salt: int = 1, gravity: float = 0.0, spread: float = TAU, base: float = 0.0, shape: str = "disc"
) -> None:
    r = x.rng(salt)
    ang = base + (r.random(count) - 0.5) * spread if spread < TAU else r.random(count) * TAU
    spd = 0.55 + 0.45 * r.random(count)
    sz = 0.6 + 0.4 * r.random(count)
    col = r.integers(0, len(colors), count)
    e = ease_out(x.t)
    for k in range(count):
        d = dist * spd[k] * e
        px = x.cx + math.cos(ang[k]) * d
        py = x.cy + math.sin(ang[k]) * d + gravity * x.t * x.t
        s = size * sz[k] * (1.0 - x.t) ** 0.8
        if s <= 0.25:
            continue
        c = colors[col[k]]
        if shape == "spark":
            spark(x.cv, px, py, s * 1.6, c)
        elif shape == "square":
            x.cv.rect(px - s / 2, py - s / 2, s, s, c)
        else:
            x.cv.disc(px, py, s, c)


def puff_cluster(x: Ctx, count: int, radius: float, blob: float, fill: str, shade: str, salt: int = 3, rise: float = 0.0, grow: float = 1.0, light: str | None = None) -> None:
    """Round smoke blobs that grow, drift out and shrink away."""
    P, cv = x.P, x.cv
    r = x.rng(salt)
    ang = r.random(count) * TAU
    dd = 0.4 + 0.6 * r.random(count)
    bs = 0.7 + 0.5 * r.random(count)
    t = x.t
    grow_t = ease_out(min(1.0, (t + 0.15) * 2.0))
    shrink = 1.0 if t < 0.45 else max(0.0, 1.0 - (t - 0.45) / 0.55)
    for k in range(count):
        d = radius * dd[k] * (0.35 + 0.65 * ease_out(t)) * grow
        px = x.cx + math.cos(ang[k]) * d
        py = x.cy + math.sin(ang[k]) * d * 0.7 - rise * t
        s = blob * bs[k] * grow_t * shrink
        if s < 0.6:
            continue
        cv.disc(px, py, s, P[fill])
        cv.disc(px + s * 0.3, py + s * 0.35, s * 0.6, P[shade])
        cv.disc(px - s * 0.15, py - s * 0.15, s * 0.7, P[fill])
        if light and s > 2.2:
            cv.disc(px - s * 0.35, py - s * 0.4, s * 0.28, P[light])


def rays(x: Ctx, count: int, r0: float, r1: float, width: float, c: int, rot: float = 0.0, jitter: float = 0.0, salt: int = 5) -> None:
    r = x.rng(salt)
    for k in range(count):
        a = rot + TAU * k / count + (r.random() - 0.5) * jitter
        ln = r1 * (0.75 + 0.25 * r.random()) if jitter else r1
        x.cv.ray(x.cx, x.cy, a, r0, ln, width, c)


def fade(x: Ctx, start: float) -> None:
    """Checker-dissolve the frame once t passes `start` (held, never smooth)."""
    if x.t >= start + (1.0 - start) * 0.5:
        x.cv.checker_erase(x.i)
        x.cv.dither_erase(0.35, x.rng(900 + x.i))
    elif x.t >= start:
        x.cv.dither_erase(0.22, x.rng(900 + x.i))


def glyph(x: Ctx, rows: list[str], cx: float, cy: float, colors: dict[str, int], scale: int = 1) -> None:
    w = max(len(r) for r in rows) * scale
    h = len(rows) * scale
    x.cv.bitmap(rows, int(round(cx - w / 2)), int(round(cy - h / 2)), colors, scale)


def pop_scale(t: float, peak: float = 1.25) -> float:
    """Anticipation-free cartoon pop: overshoot then settle (held per frame)."""
    if t < 0.12:
        return peak * t / 0.12
    if t < 0.25:
        return peak - (peak - 1.0) * (t - 0.12) / 0.13
    return 1.0


# --- effects -----------------------------------------------------------------


def hit_light(x: Ctx) -> None:
    P, cv, t = x.P, x.cv, x.t
    if t < 0.2:
        cv.disc(x.cx, x.cy, 5 + 4 * t / 0.2, P["white"])
        rays(x, 6, 3, 9 + 4 * t / 0.2, 3.5, P["yellow"], rot=0.3, jitter=0.6)
        cv.disc(x.cx, x.cy, 4, P["white"])
    elif t < 0.75:
        k = (t - 0.2) / 0.55
        rays(x, 6, 4 + 6 * k, 13 - 1 * k, 3.2 - 1.6 * k, P["yellow"], rot=0.3, jitter=0.6)
        cv.ring(x.cx, x.cy, 6 + 6 * k, 2 - k, P["white"])
    burst_particles(x, 7, 11, 2.2, [P["yellow"], P["white"], P["tangerine"]], shape="square")


def hit_heavy(x: Ctx) -> None:
    P, cv, t = x.P, x.cv, x.t
    if t < 0.1:
        cv.disc(x.cx, x.cy, 12, P["white"])
        cv.disc(x.cx, x.cy, 6, P["yellow"])
    elif t < 0.75:
        k = (t - 0.1) / 0.65
        cv.star(x.cx, x.cy, 17 - 6 * k, 8 - 4 * k, 7, 0.2 + 0.2 * (x.i // 2), P["tangerine"])
        cv.star(x.cx, x.cy, 12 - 5 * k, 6 - 3 * k, 7, 0.2 + 0.2 * (x.i // 2), P["yellow"])
        cv.disc(x.cx, x.cy, 5 - 3 * k, P["white"])
        if k < 0.6:
            cv.ring(x.cx, x.cy, 12 + 9 * k, 2, P["white"])
    burst_particles(x, 10, 17, 2.6, [P["yellow"], P["tangerine"], P["red"]], gravity=6, shape="square")
    fade(x, 0.8)


def hit_crit(x: Ctx) -> None:
    P, cv, t = x.P, x.cv, x.t
    if t < 0.08:
        cv.disc(x.cx, x.cy, 20, P["white"])
        cv.star(x.cx, x.cy, 14, 6, 5, 0.0, P["yellow"])
        return
    if t < 0.8:
        k = (t - 0.08) / 0.72
        rays(x, 12, 4 + 6 * k, 22 - 4 * k, 3.5 - 2 * k, P["pink"], rot=0.13, jitter=0.4, salt=6)
        cv.star(x.cx, x.cy, 15 - 4 * k, 7 - 2 * k, 5, 0.0, P["yellow"])
        cv.star(x.cx, x.cy, 9 - 3 * k, 4 - 1.5 * k, 5, 0.0, P["white"])
        cv.ring(x.cx, x.cy, 8 + 14 * k, 2.5, P["cyan"])
    burst_particles(x, 14, 22, 2.4, [P["yellow"], P["pink"], P["cyan"], P["white"]], shape="spark", salt=7)
    fade(x, 0.8)


def note_perfect(x: Ctx) -> None:
    P, cv, t = x.P, x.cv, x.t
    s = pop_scale(t, 1.35)
    cv.star(x.cx, x.cy, 10 * s, 4.5 * s, 5, 0.0, P["yellow"])
    cv.star(x.cx, x.cy - 0.5, 6 * s, 2.7 * s, 5, 0.0, P["white"])
    if t < 0.6:
        cv.ring(x.cx, x.cy, 8 + 6 * ease_out(t / 0.6), 2, P["cyan"])
    burst_particles(x, 8, 12, 2.0, [P["pink"], P["cyan"], P["yellow"]], shape="spark")
    fade(x, 0.75)


def note_good(x: Ctx) -> None:
    P, cv, t = x.P, x.cv, x.t
    s = pop_scale(t, 1.2)
    cv.diamond(x.cx, x.cy, 7 * s, 7 * s, P["lime"])
    cv.diamond(x.cx, x.cy, 4 * s, 4 * s, P["white"])
    if t < 0.5:
        cv.ring(x.cx, x.cy, 7 + 8 * ease_out(t / 0.5), 1.5, P["green"])
    burst_particles(x, 6, 12, 1.4, [P["lime"], P["green"]], shape="square")
    fade(x, 0.7)


def note_miss(x: Ctx) -> None:
    P, cv, t = x.P, x.cv, x.t
    dy = 6 * ease_in(t)
    shake = (1 if x.i % 2 else -1) * (1.5 if t < 0.4 else 0)
    k = 7
    cv.line(x.cx - k + shake, x.cy - k + dy, x.cx + k + shake, x.cy + k + dy, P["red"], 4)
    cv.line(x.cx + k + shake, x.cy - k + dy, x.cx - k + shake, x.cy + k + dy, P["red"], 4)
    cv.line(x.cx - k + 1 + shake, x.cy - k + 1 + dy, x.cx + k - 2 + shake, x.cy + k - 2 + dy, P["rose"], 1)
    burst_particles(x, 5, 10, 1.4, [P["smoke_dark"], P["grape"]], gravity=8, shape="square")
    fade(x, 0.65)


def dust_puff(x: Ctx) -> None:
    x.cy = x.cv.h - 9
    puff_cluster(x, 6, 10, 4.5, "smoke", "smoke_dark", rise=4, light="white")


def footstep_puff(x: Ctx) -> None:
    x.cy = x.cv.h - 6
    r = x.rng(2)
    for side in (-1, 1):
        x2 = Ctx(x.cv, x.P, x.t, x.i, x.n, x.seed + side, x.cx + side * 4 * (1 + x.t), x.cy - 1 * x.t)
        puff_cluster(x2, 2, 2, 2.6 + r.random() * 0.4, "smoke", "smoke_dark", salt=11 + side)


def smoke_puff(x: Ctx) -> None:
    puff_cluster(x, 9, 14, 6.5, "smoke", "smoke_dark", rise=6, light="white")


def sweat_drops(x: Ctx) -> None:
    P = x.P
    for k, (ox, oy, ph) in enumerate([(-9, -6, 0.0), (8, -9, 0.33), (11, -1, 0.66)]):
        t = (x.t + ph) % 1.0
        side = -1 if ox < 0 else 1
        px = x.cx + ox + side * 5 * t
        py = x.cy + oy - 4 * math.sin(t * math.pi) + 10 * ease_in(t)
        if t > 0.85:
            continue
        x.cv.teardrop(px, py, 1.8, P["cyan"])
        x.cv.put(px - 0.6, py - 0.8, P["white"])


def ko_stars(x: Ctx) -> None:
    P = x.P
    # Draw back-to-front so the near stars overlap the far ones.
    items = []
    for k in range(3):
        a = TAU * (x.t + k / 3)
        items.append((math.sin(a), "star", a))
    a = TAU * (x.t + 1 / 6)
    items.append((math.sin(a), "bird", a))
    for depth, kind, a in sorted(items):
        px = x.cx + math.cos(a) * 12
        py = x.cy + math.sin(a) * 4
        if kind == "star":
            s = 4.5 if depth > 0 else 3.5
            x.cv.star(px, py, s, s * 0.5, 5, 0.0, P["yellow"])
            x.cv.disc(px, py, 1.0, P["white"])
        else:
            x.cv.disc(px, py, 1.6, P["cyan"])
            x.cv.put(px + 1.5, py - 0.5, P["yellow"])


def ko_burst(x: Ctx) -> None:
    P, cv, t = x.P, x.cv, x.t
    if t < 0.05:
        cv.disc(x.cx, x.cy, 18, P["white"])
        return
    if t < 0.8:
        k = (t - 0.05) / 0.75
        rot = 0.1 + 0.15 * (x.i % 2)
        cv.star(x.cx, x.cy, 24 - 7 * k, 13 - 4 * k, 9, rot, P["red"])
        cv.star(x.cx, x.cy, 18 - 5 * k, 10 - 3 * k, 9, rot, P["yellow"])
        cv.ellipse(x.cx, x.cy, 11 - 2 * k, 6.5 - k, P["white"])
        glyph(x, ["K..K..OOO.", "K.K..O...O", "KK...O...O", "K.K..O...O", "K..K..OOO."], x.cx, x.cy, {"K": P["ink"], "O": P["ink"]}, scale=2 if k < 0.7 else 1)
    burst_particles(x, 12, 26, 2.2, [P["yellow"], P["red"], P["white"]], gravity=8, shape="spark")
    fade(x, 0.8)


def heal_sparkle(x: Ctx) -> None:
    P = x.P
    r = x.rng(4)
    for k in range(9):
        ph = r.random()
        t = (x.t * 1.2 + ph) % 1.0 if x.t < 0.9 else 1.0
        if t >= 1.0:
            continue
        px = x.cx + (r.random() - 0.5) * 22
        py = x.cy + 10 - 22 * t
        s = 3.0 * math.sin(t * math.pi)
        spark(x.cv, px, py, s, P["lime"] if k % 3 else P["white"], P["white"])
    if x.t < 0.4:
        x.cv.ellipse(x.cx, x.cy + 10, 5 + 6 * x.t / 0.4, 2.5 + 1.5 * x.t / 0.4, P["green"])
        x.cv.ellipse(x.cx, x.cy + 10, 3.5 + 6 * x.t / 0.4, 1.4 + 1.5 * x.t / 0.4, 0)


def heart_pop(x: Ctx) -> None:
    st = stamp("heart", x.P)
    t = x.t
    s = pop_scale(t, 1.4) * (1.0 - 0.6 * max(0.0, t - 0.6) / 0.4)
    x.cv.stamp(st, x.cx, x.cy - 6 * t, s)
    burst_particles(x, 6, 14, 1.3, [x.P["rose"], x.P["white"]], shape="spark")
    fade(x, 0.8)


def status_pop(x: Ctx, icon: Callable[[Ctx, float], None], ring: str, dots: list[str]) -> None:
    t = x.t
    s = pop_scale(t, 1.35)
    if t < 0.4:
        x.cv.ring(x.cx, x.cy, 6 + 9 * ease_out(t / 0.4), 2, x.P[ring])
    icon(x, s)
    burst_particles(x, 6, 13, 1.4, [x.P[d] for d in dots], shape="square")
    fade(x, 0.82)


def status_sleepy(x: Ctx) -> None:
    def icon(x: Ctx, s: float) -> None:
        P = x.P
        z = ["ZZZZ", "...Z", "..Z.", ".Z..", "ZZZZ"]
        for k in range(3):
            ph = (x.t * 1.5 + k / 3) % 1.0
            sc = 1 + (k == 0)
            glyph(x, z, x.cx - 6 + k * 6, x.cy + 4 - k * 6 - 3 * ph, {"Z": P["ice"] if k else P["white"]}, scale=sc)
    status_pop(x, icon, "blue", ["ice", "lilac"])


def status_sticky(x: Ctx) -> None:
    def icon(x: Ctx, s: float) -> None:
        P = x.P
        x.cv.ellipse(x.cx, x.cy - 2, 9 * s, 5 * s, P["green"])
        for k, ox in enumerate([-5, 0, 5]):
            ln = 3 + 6 * ((x.t * 2 + k * 0.3) % 1.0)
            x.cv.rect(x.cx + ox - 1, x.cy, 2, ln * s, P["green"])
            x.cv.disc(x.cx + ox, x.cy + ln * s, 1.6 * s, P["green"])
        x.cv.ellipse(x.cx - 3, x.cy - 4, 3 * s, 1.4 * s, P["lime"])
    status_pop(x, icon, "lime", ["green", "lime"])


def status_hyped(x: Ctx) -> None:
    def icon(x: Ctx, s: float) -> None:
        P = x.P
        bolt = [(2, -9), (-4, 1), (0, 1), (-2, 9), (5, -2), (1, -2), (4, -9)]
        x.cv.polygon([(x.cx + a * s, x.cy + b * s) for a, b in bolt], P["yellow"])
        x.cv.polygon([(x.cx + (a * 0.5 + 0.5) * s, x.cy + b * 0.5 * s) for a, b in bolt], P["white"])
        if x.i % 2 == 0:
            spark(x.cv, x.cx - 9, x.cy - 5, 2.5, P["gold"])
            spark(x.cv, x.cx + 9, x.cy + 4, 2.5, P["gold"])
    status_pop(x, icon, "gold", ["yellow", "gold"])


def status_spooked(x: Ctx) -> None:
    def icon(x: Ctx, s: float) -> None:
        st = stamp("ghost", x.P)
        wob = 1 if x.i % 2 else -1
        x.cv.stamp(st, x.cx + wob, x.cy, 0.8 * s)
        for k in (-1, 1):
            x.cv.line(x.cx + k * 11, x.cy - 4, x.cx + k * 13, x.cy - 1, x.P["pink"], 1)
            x.cv.line(x.cx + k * 11, x.cy + 1, x.cx + k * 13, x.cy + 4, x.P["pink"], 1)
    status_pop(x, icon, "pink", ["pink", "lilac"])


def status_cozy(x: Ctx) -> None:
    def icon(x: Ctx, s: float) -> None:
        st = stamp("heart", x.P)
        x.cv.stamp(st, x.cx, x.cy, s)
        for k in range(2):
            ph = (x.t + k * 0.5) % 1.0
            x.cv.stamp(st, x.cx + (-9 if k else 9), x.cy - 4 - 8 * ph, 0.45 * (1 - ph) + 0.1)
    status_pop(x, icon, "rose", ["rose", "pink"])


def status_resist(x: Ctx) -> None:
    def icon(x: Ctx, s: float) -> None:
        P = x.P
        r = 8 * s
        x.cv.polygon([(x.cx - r, x.cy - r * 0.8), (x.cx + r, x.cy - r * 0.8), (x.cx + r, x.cy), (x.cx, x.cy + r * 1.1), (x.cx - r, x.cy)], P["cyan"])
        r2 = r * 0.65
        x.cv.polygon([(x.cx - r2, x.cy - r2 * 0.8), (x.cx + r2, x.cy - r2 * 0.8), (x.cx + r2, x.cy), (x.cx, x.cy + r2 * 1.1), (x.cx - r2, x.cy)], P["blue"])
        x.cv.star(x.cx, x.cy - 1, 3.5 * s, 1.6 * s, 5, 0, P["white"])
    status_pop(x, icon, "ice", ["ice", "cyan"])


def guard_break(x: Ctx) -> None:
    P, t = x.P, x.t
    if t < 0.2:
        x2 = Ctx(x.cv, P, 0.5, x.i, x.n, x.seed, x.cx, x.cy)
        r = 10
        x.cv.polygon([(x.cx - r, x.cy - r * 0.8), (x.cx + r, x.cy - r * 0.8), (x.cx + r, x.cy), (x.cx, x.cy + r * 1.1), (x.cx - r, x.cy)], P["cyan"])
        x.cv.line(x.cx - 2, x.cy - 8, x.cx + 2, x.cy + 8, P["white"], 1.5 if t > 0.1 else 0.5)
        del x2
        return
    k = (t - 0.2) / 0.8
    r = x.rng(12)
    for s in range(7):
        a = r.random() * TAU
        d = 4 + 16 * ease_out(k)
        px = x.cx + math.cos(a) * d
        py = x.cy + math.sin(a) * d + 10 * k * k
        sz = 3.5 * (1 - k * 0.6)
        rot = a + k * 5
        x.cv.polygon([(px + math.cos(rot) * sz, py + math.sin(rot) * sz), (px + math.cos(rot + 2.2) * sz, py + math.sin(rot + 2.2) * sz), (px + math.cos(rot + 4.0) * sz * 0.6, py + math.sin(rot + 4.0) * sz * 0.6)], P["cyan"] if s % 2 else P["ice"])
    if k < 0.4:
        rays(x, 8, 3, 14, 2, P["white"], rot=0.2)
    fade(x, 0.8)


def diaper_splat(x: Ctx) -> None:
    P, cv, t = x.P, x.cv, x.t
    if t < 0.2:
        k = t / 0.2
        st = stamp("diaper", P)
        cv.stamp(st, x.cx, x.cy - 12 + 12 * k, 1.0 + 0.25 * k)
        return
    k = (t - 0.2) / 0.8
    r = x.rng(13)
    sq = 1.0 - 0.25 * k
    cv.ellipse(x.cx, x.cy + 4, 14 * sq + 2, 6 * sq, P["brown"])
    for s in range(9):
        a = math.pi + r.random() * math.pi
        d = (8 + 10 * r.random()) * ease_out(min(1, k * 1.6))
        px = x.cx + math.cos(a) * d * 1.3
        py = x.cy + 4 + math.sin(a) * d * 0.8 + 14 * max(0.0, k - 0.3) ** 2
        cv.disc(px, py, 2.6 * (1 - k * 0.5), P["brown"] if s % 3 else P["stink"])
    cv.ellipse(x.cx - 3, x.cy + 2, 5 * sq, 2 * sq, P["brown_dark"])
    cv.disc(x.cx + 5, x.cy + 2, 1.2, P["cream"])
    # stink lines
    for s in (-1, 0, 1):
        ph = (t * 2 + s * 0.3) % 1
        for j in range(3):
            cv.put(x.cx + s * 6 + (1 if (j + x.i // 2) % 2 else -1), x.cy - 4 - j * 2 - ph * 4, P["stink"])
    fade(x, 0.85)


def toot_cloud(x: Ctx) -> None:
    P, t = x.P, x.t
    st = stamp("stink_cloud", P)
    s = (0.5 + 0.8 * ease_out(min(1.0, t * 2))) * (1.0 - 0.3 * max(0.0, t - 0.6) / 0.4)
    wob = 1 if (x.i // 2) % 2 else 0
    x.cv.stamp(st, x.cx - 2 + 4 * t, x.cy - 4 * t + wob, s * 1.2)
    burst_particles(x, 6, 14, 2.2, [P["stink"], P["stink_dark"]], spread=1.6, base=0.0)
    for k in range(3):
        ph = (t * 1.5 + k / 3) % 1.0
        x.cv.disc(x.cx + 8 + 6 * ph, x.cy - 10 + k * 3 - 6 * ph, 1.2, P["lime"])
    fade(x, 0.8)


def ghost_poof(x: Ctx) -> None:
    P, t = x.P, x.t
    st = stamp("ghost", P)
    if t < 0.35:
        s = pop_scale(t / 0.35 * 0.4, 1.2)
        x.cv.stamp(st, x.cx, x.cy - 3 * t, s * 1.1)
    puff_t = max(0.0, (t - 0.3) / 0.7)
    if t >= 0.3:
        x2 = Ctx(x.cv, P, puff_t, x.i, x.n, x.seed, x.cx, x.cy)
        puff_cluster(x2, 8, 13, 5.5, "smoke", "lilac", rise=4, light="white")
        burst_particles(x2, 8, 16, 2.0, [P["lilac"], P["white"]], shape="spark")


def boss_telegraph(x: Ctx) -> None:
    P, t = x.P, x.t
    on = (x.i // 2) % 2 == 0
    r = 10 + 10 * ((t * 2) % 1.0)
    x.cv.ring(x.cx, x.cy, r, 2.5, P["red"] if on else P["tangerine"])
    x.cv.ring(x.cx, x.cy, max(1, r - 7), 1.5, P["yellow"])
    tri = [(x.cx, x.cy - 10), (x.cx + 10, x.cy + 8), (x.cx - 10, x.cy + 8)]
    x.cv.polygon(tri, P["red"] if on else P["yellow"])
    tri2 = [(x.cx, x.cy - 6), (x.cx + 6.5, x.cy + 6), (x.cx - 6.5, x.cy + 6)]
    x.cv.polygon(tri2, P["yellow"] if on else P["white"])
    glyph(x, ["XX", "XX", "XX", "..", "XX"], x.cx, x.cy + 1, {"X": P["ink"]})


def confetti(x: Ctx) -> None:
    P = x.P
    r = x.rng(14)
    cols = [P["pink"], P["cyan"], P["yellow"], P["lime"], P["grape"], P["tangerine"]]
    t = x.t
    if t < 0.15:
        rays(x, 8, 2, 6 + 30 * t, 2.5, P["yellow"] if x.i % 2 else P["white"] if "white" in P.index else P["yellow"], rot=0.2)
    for k in range(30):
        a = -math.pi / 2 + (r.random() - 0.5) * 2.8
        v = 30 + 26 * r.random()
        # Fast burst out, then air drag and a slow flutter down.
        travel = v * (1 - (1 - min(1.0, t * 2.2)) ** 3) * 0.55
        px = x.cx + math.cos(a) * travel + math.sin(t * 14 + k) * 2.5 * t
        py = x.cy + 4 + math.sin(a) * travel + 22 * max(0.0, t - 0.3) ** 1.5
        flip = int(t * 12 + k) % 3
        c = cols[k % len(cols)]
        if flip == 0:
            x.cv.rect(px, py, 3, 2, c)
        elif flip == 1:
            x.cv.rect(px, py, 1, 3, c)
        else:
            x.cv.rect(px, py, 2, 2, c)
    fade(x, 0.75)


def sneak_alert(x: Ctx) -> None:
    P, t = x.P, x.t
    s = pop_scale(t, 1.5)
    dy = -2 * ease_out(min(1, t * 3))
    bang = [".XXX.", ".XXX.", ".XXX.", ".XXX.", "..X..", "..X..", ".....", ".XXX.", ".XXX."]
    sc = 2 if s > 0.6 else 1
    x.cv.diamond(x.cx, x.cy + dy, 11 * s, 13 * s, P["red"])
    x.cv.diamond(x.cx, x.cy + dy, 8.5 * s, 10.5 * s, P["yellow"])
    if s > 0.4:
        glyph(x, bang, x.cx, x.cy + dy, {"X": P["ink"]}, scale=sc)
    if t < 0.5:
        rays(x, 6, 13, 17, 2, P["white"], rot=-math.pi / 2)
    fade(x, 0.85)


def suspicion_question(x: Ctx) -> None:
    P, t = x.P, x.t
    s = pop_scale(t, 1.35)
    tilt = 1 if (x.i // 3) % 2 else -1
    q = [".QQQ.", "Q...Q", "....Q", "...Q.", "..Q..", "..Q..", ".....", "..Q.."]
    x.cv.disc(x.cx, x.cy, 11 * s, P["grape"])
    x.cv.disc(x.cx, x.cy, 9 * s, P["lilac"])
    if s > 0.5:
        glyph(x, q, x.cx + tilt * (t > 0.3), x.cy, {"Q": P["white"]}, scale=2)
    fade(x, 0.85)


def level_up(x: Ctx) -> None:
    P, cv, t = x.P, x.cv, x.t
    base = cv.h - 6
    for k, ox in enumerate([-14, -7, 7, 14]):
        ph = t * 2.2 - k * 0.12
        if not 0.0 < ph < 1.0:
            continue
        top = base - 4 - 34 * ease_out(ph)
        ln = 10 * (1 - ph) + 2
        cv.rect(x.cx + ox - 1, top, 2, ln, P["yellow"] if k % 2 else P["gold"])
    if t > 0.15:
        k = min(1.0, (t - 0.15) / 0.3)
        y = base - 16 - 18 * ease_out(k)
        s = pop_scale(k * 0.4, 1.3)
        cv.star(x.cx, y, 9 * s, 4 * s, 5, 0, P["yellow"])
        cv.star(x.cx, y, 5 * s, 2.2 * s, 5, 0, P["white"])
        arrow = ["..A..", ".AAA.", "AAAAA", ".AAA.", ".AAA."]
        glyph(x, arrow, x.cx, y + 13, {"A": P["lime"]}, scale=2)
    if t < 0.4:
        cv.ellipse(x.cx, base, 6 + 14 * t / 0.4, 2 + 2 * t / 0.4, P["cyan"])
    burst_particles(Ctx(cv, P, t, x.i, x.n, x.seed, x.cx, base - 20), 12, 22, 2.2, [P["yellow"], P["white"], P["cyan"]], shape="spark")
    fade(x, 0.82)


def craft_success(x: Ctx) -> None:
    P, t = x.P, x.t
    st = stamp("wrench", P)
    rot_frames = [0, 1, 2, 1, 0]
    s = pop_scale(t, 1.3)
    wob = rot_frames[x.i % len(rot_frames)] - 1
    x.cv.stamp(st, x.cx + wob, x.cy - abs(wob), s)
    if t < 0.5:
        x.cv.ring(x.cx, x.cy, 8 + 12 * ease_out(t / 0.5), 2, P["gold"])
    burst_particles(x, 10, 18, 2.4, [P["yellow"], P["white"], P["tangerine"]], shape="spark")
    fade(x, 0.82)


def unlock_key(x: Ctx) -> None:
    P, t = x.P, x.t
    st = stamp("key", P)
    s = pop_scale(t, 1.3)
    turn = 1 if 0.3 < t < 0.5 else 0
    x.cv.stamp(st if not turn else np.fliplr(st), x.cx, x.cy - 3 * ease_out(t), s)
    if t > 0.3:
        k = (t - 0.3) / 0.7
        rays(x, 10, 9 + 4 * k, 15 + 4 * k, 2 * (1 - k) + 0.5, P["yellow"], rot=0.1)
    burst_particles(x, 8, 18, 2.0, [P["gold"], P["white"]], shape="spark")
    fade(x, 0.85)


def combo_burst(x: Ctx) -> None:
    P, t = x.P, x.t
    if t < 0.5:
        k = t / 0.5
        x.cv.star(x.cx, x.cy, 18 * pop_scale(k * 0.5, 1.2), 9, 8, k * 0.8, P["cyan"])
        x.cv.star(x.cx, x.cy, 13 * pop_scale(k * 0.5, 1.2), 6, 8, -k * 0.8, P["pink"])
        x.cv.star(x.cx, x.cy, 7, 3.5, 4, 0, P["white"])
    for k in range(2):
        ph = min(1.0, t * 1.6 - k * 0.25)
        if 0 < ph < 1:
            x.cv.ring(x.cx, x.cy, 6 + 18 * ease_out(ph), 2, P["yellow"] if k else P["white"])
    burst_particles(x, 16, 22, 2.2, [P["cyan"], P["pink"], P["yellow"]], shape="spark")
    fade(x, 0.8)


def shockwave(x: Ctx) -> None:
    P, t = x.P, x.t
    x.cy = x.cv.h * 0.6
    r = 4 + 26 * ease_out(t)
    th = 4 * (1 - t) + 1
    x.cv.ellipse(x.cx, x.cy, r, r * 0.4, P["white"])
    x.cv.ellipse(x.cx, x.cy, max(0.1, r - th), max(0.1, (r - th) * 0.4), 0)
    rr = max(1.0, r - 5)
    if t < 0.7:
        x.cv.ellipse(x.cx, x.cy, rr, rr * 0.4, P["cyan"])
        x.cv.ellipse(x.cx, x.cy, max(0.1, rr - 1.5), max(0.1, (rr - 1.5) * 0.4), 0)
    burst_particles(Ctx(x.cv, P, t, x.i, x.n, x.seed, x.cx, x.cy), 10, 26, 1.6, [P["smoke"], P["white"]], spread=1.2, base=-math.pi / 2, shape="square")
    fade(x, 0.8)


def cry_tears(x: Ctx) -> None:
    P = x.P
    for side in (-1, 1):
        # a gushing stream from each eye, then arcing drops
        x.cv.ellipse(x.cx + side * 5, x.cy - 7, 2.5, 1.5, P["ice"])
        for k in range(3):
            t = (x.t + k / 3) % 1.0
            px = x.cx + side * (6 + 8 * t)
            py = x.cy - 7 - 6 * math.sin(t * math.pi) + 18 * t * t
            x.cv.teardrop(px, py, 2.4 * (1 - 0.3 * t), P["cyan"], up=True)
            x.cv.put(px - 0.5, py - 0.5, P["white"])


def sugar_rush(x: Ctx) -> None:
    P = x.P
    r = x.rng(15)
    for k in range(8):
        ph = (x.t + r.random()) % 1.0
        y = 4 + r.random() * (x.cv.h - 8)
        ln = 5 + 6 * r.random()
        px = x.cv.w - (x.cv.w + ln) * ph
        x.cv.rect(px, y, ln, 1, P["white"] if k % 2 else P["yellow"])
    for k in range(3):
        ph = (x.t * 2 + k / 3) % 1.0
        spark(x.cv, x.cx + (k - 1) * 9, x.cy - 6 + 4 * math.sin(ph * TAU), 2.5 * math.sin(ph * math.pi), P["pink"])


def escape_glow(x: Ctx) -> None:
    P, t = x.P, x.t
    for k in range(3):
        ph = min(1.0, t * 1.4 - k * 0.2)
        if 0 < ph < 1:
            x.cv.ring(x.cx, x.cy, 3 + 11 * ease_out(ph), 2, [P["night"], P["lilac"], P["cyan"]][k])
    r = x.rng(16)
    for k in range(10):
        ph = (t * 1.3 + r.random()) % 1.0
        a = r.random() * TAU
        d = 4 + 12 * ph
        spark(x.cv, x.cx + math.cos(a) * d, x.cy + math.sin(a) * d - 6 * ph, 2.4 * math.sin(ph * math.pi), P["ice"] if k % 2 else P["white"])
    fade(x, 0.85)


def milk_splash(x: Ctx) -> None:
    P, cv, t = x.P, x.cv, x.t
    if t < 0.25:
        cv.stamp(stamp("bottle", P), x.cx, x.cy - 4, 1.2 + 0.5 * (x.i % 2))
        return
    k = (t - 0.25) / 0.75
    x2 = Ctx(cv, P, k, x.i, x.n, x.seed, x.cx, x.cy)
    if k < 0.3:
        cv.ellipse(x.cx, x.cy - 2 - 6 * k, 4, 6 + 10 * k, P["white"])
    burst_particles(x2, 12, 18, 3.0, [P["white"], P["cream"]], gravity=12, spread=2.6, base=-math.pi / 2)
    cv.ellipse(x.cx, x.cy + 9, 6 + 6 * k, 2.5 + k, P["white"])
    cv.ellipse(x.cx - 2, x.cy + 8.5, 3 + 2 * k, 1, P["cream"])
    fade(x, 0.8)


def drool_drip(x: Ctx) -> None:
    P = x.P
    t = x.t
    ln = 2 + 10 * ease_in(min(1.0, t / 0.7))
    if t < 0.7:
        x.cv.rect(x.cx - 1, x.cy - 10, 2, ln, P["ice"])
        x.cv.teardrop(x.cx, x.cy - 10 + ln, 2.6, P["ice"], up=True)
        x.cv.put(x.cx - 0.3, x.cy - 10 + ln - 0.5, P["white"])
    else:
        k = (t - 0.7) / 0.3
        x.cv.ellipse(x.cx, x.cy + 6, 3 + 5 * k, 1 + k, P["ice"])
        for s in (-1, 1):
            x.cv.disc(x.cx + s * (3 + 5 * k), x.cy + 5 - 4 * math.sin(k * math.pi), 1.0, P["cyan"])


SPECS: list[Spec] = [
    Spec("hit_light", hit_light, ["white", "yellow", "tangerine"], 8, desc="light hit spark"),
    Spec("hit_heavy", hit_heavy, ["white", "yellow", "tangerine", "red"], 10, cells=(48, 48), desc="heavy hit impact"),
    Spec("hit_crit", hit_crit, ["white", "yellow", "pink", "cyan"], 12, cells=(56, 56), desc="critical hit flash and starburst"),
    Spec("note_perfect", note_perfect, ["white", "yellow", "pink", "cyan"], 10, desc="rhythm note PERFECT burst"),
    Spec("note_good", note_good, ["white", "lime", "green"], 8, desc="rhythm note GOOD burst"),
    Spec("note_miss", note_miss, ["red", "rose", "grape", "smoke_dark"], 8, desc="rhythm note MISS cross"),
    Spec("dust_puff", dust_puff, ["white", "smoke", "smoke_dark"], 8, fps=12, anchor="bottom", desc="landing dust puff"),
    Spec("footstep_puff", footstep_puff, ["smoke", "smoke_dark"], 6, fps=12, cells=(24, 16), anchor="bottom", desc="footstep puffs"),
    Spec("smoke_puff", smoke_puff, ["white", "smoke", "smoke_dark"], 10, fps=12, cells=(40, 40), desc="big smoke puff"),
    Spec("sweat_drops", sweat_drops, ["white", "cyan"], 8, fps=12, loop=True, desc="nervous sweat drops"),
    Spec("ko_stars", ko_stars, ["white", "yellow", "cyan"], 12, fps=12, loop=True, cells=(40, 22), desc="dizzy stars circling a KO'd head"),
    Spec("ko_burst", ko_burst, ["white", "yellow", "red"], 12, cells=(56, 56), desc="knock-out burst"),
    Spec("heal_sparkle", heal_sparkle, ["white", "lime", "green"], 12, fps=12, desc="rising heal sparkles"),
    Spec("heart_pop", heart_pop, ["pink", "rose", "red", "white"], 10, fps=12, desc="heart pop", stamps=["heart"]),
    Spec("status_sleepy", status_sleepy, ["white", "ice", "lilac", "blue"], 12, fps=12, desc="sleepy status applied"),
    Spec("status_sticky", status_sticky, ["green", "lime"], 12, fps=12, desc="sticky status applied"),
    Spec("status_hyped", status_hyped, ["white", "yellow", "gold"], 12, fps=12, desc="hyped status applied"),
    Spec("status_spooked", status_spooked, ["white", "smoke", "smoke_dark", "lilac", "pink"], 12, fps=12, desc="spooked status applied", stamps=["ghost"]),
    Spec("status_cozy", status_cozy, ["pink", "rose", "red", "white"], 12, fps=12, desc="cozy status applied", stamps=["heart"]),
    Spec("status_resist", status_resist, ["white", "ice", "cyan", "blue"], 10, fps=12, desc="status resisted / guarded"),
    Spec("guard_break", guard_break, ["white", "ice", "cyan"], 10, desc="guard shatters"),
    Spec("diaper_splat", diaper_splat, ["white", "smoke", "rose", "pink", "cream", "brown", "brown_dark", "stink"], 12, cells=(40, 40), desc="diaper bomb splat", stamps=["diaper"]),
    Spec("toot_cloud", toot_cloud, ["stink", "stink_dark", "lime", "cream"], 12, fps=12, cells=(40, 32), desc="toot gas cloud", stamps=["stink_cloud"]),
    Spec("ghost_poof", ghost_poof, ["white", "smoke", "smoke_dark", "lilac"], 12, fps=12, cells=(40, 40), desc="ghost appears and poofs", stamps=["ghost"]),
    Spec("boss_telegraph", boss_telegraph, ["white", "yellow", "tangerine", "red"], 8, fps=12, loop=True, cells=(48, 48), desc="boss attack warning flash"),
    Spec("confetti", confetti, ["pink", "cyan", "yellow", "lime", "grape", "tangerine"], 16, fps=12, cells=(48, 48), outline=False, desc="victory confetti"),
    Spec("sneak_alert", sneak_alert, ["white", "yellow", "red"], 10, fps=12, desc="spotted! exclamation"),
    Spec("suspicion_question", suspicion_question, ["white", "grape", "lilac"], 10, fps=12, desc="parent suspicious ?"),
    Spec("level_up", level_up, ["white", "yellow", "gold", "lime", "cyan"], 16, fps=12, cells=(48, 56), anchor="bottom", desc="grew up / level up burst"),
    Spec("craft_success", craft_success, ["white", "yellow", "gold", "tangerine", "smoke", "smoke_dark"], 12, fps=12, desc="crafting success", stamps=["wrench"]),
    Spec("unlock_key", unlock_key, ["white", "yellow", "gold", "tangerine"], 12, fps=12, desc="unlock", stamps=["key"]),
    Spec("combo_burst", combo_burst, ["white", "yellow", "pink", "cyan"], 12, cells=(56, 56), desc="team combo burst"),
    Spec("shockwave", shockwave, ["white", "smoke", "cyan"], 10, cells=(64, 32), anchor="bottom", outline=False, desc="ground shockwave / stagger"),
    Spec("cry_tears", cry_tears, ["white", "ice", "cyan"], 8, fps=12, loop=True, desc="crying tears"),
    Spec("sugar_rush", sugar_rush, ["white", "yellow", "pink"], 8, fps=12, loop=True, outline=False, desc="sugar rush speed lines"),
    Spec("escape_glow", escape_glow, ["white", "ice", "cyan", "lilac", "night"], 12, fps=12, desc="escaped into the night / returned home"),
    Spec("milk_splash", milk_splash, ["white", "cream", "pink", "rose", "smoke_dark"], 10, fps=12, desc="milk splash", stamps=["bottle"]),
    Spec("drool_drip", drool_drip, ["white", "ice", "cyan"], 10, fps=12, desc="drool drip"),
]

BY_ID = {s.id: s for s in SPECS}


def seed_of(fx_id: str) -> int:
    return zlib.crc32(fx_id.encode()) & 0x7FFFFFFF


def render(spec: Spec) -> tuple[list, Palette]:
    P = Palette(spec.palette)
    w, h = spec.cells
    frames = []
    seed = seed_of(spec.id)
    for i in range(spec.frames):
        t = i / spec.frames if spec.loop else i / max(1, spec.frames - 1)
        cv = Canvas(w, h)
        ctx = Ctx(cv, P, t, i, spec.frames, seed, w / 2, h / 2)
        spec.draw(ctx)
        # keep a one-cell margin for the outline
        cv.px[0, :] = 0
        cv.px[-1, :] = 0
        cv.px[:, 0] = 0
        cv.px[:, -1] = 0
        if spec.outline:
            cv.outline(P["ink"])
        frames.append(pixgrid.to_rgba(cv, P))
    return frames, P


def build(spec: Spec, preview: bool = False) -> dict:
    frames, P = render(spec)
    cols = min(spec.frames, 8)
    sheet = pixgrid.pack_sheet(frames, cols)
    d = OUT / spec.id
    d.mkdir(parents=True, exist_ok=True)
    sheet.save(d / "sheet.png", optimize=True)
    fw, fh = frames[0].size
    anchor = [fw // 2, fh // 2] if spec.anchor == "center" else [fw // 2, fh - 4 * 3]
    meta = {
        "version": 1,
        "id": spec.id,
        "sheet": "sheet.png",
        "frame_size": [fw, fh],
        "frames": spec.frames,
        "columns": cols,
        "fps": spec.fps,
        "loop": spec.loop,
        "anchor": anchor,
        "blend": spec.blend,
        "grid": pixgrid.CELL,
        "palette": P.hexes(),
        "seed": seed_of(spec.id),
        "description": spec.desc,
        "source": "tools/genai/fx/effects.py",
        "stamps": spec.stamps,
    }
    (d / "fx.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8", newline="\n")
    if preview:
        PREVIEW.mkdir(parents=True, exist_ok=True)
        from PIL import Image

        bg = Image.new("RGBA", sheet.size, (70, 60, 110, 255))
        bg.alpha_composite(sheet)
        bg.save(PREVIEW / f"{spec.id}.png")
    return meta


def main(argv: list[str]) -> None:
    preview = "--preview" in argv
    ids = [a for a in argv if not a.startswith("--")] or [s.id for s in SPECS]
    for fx_id in ids:
        meta = build(BY_ID[fx_id], preview)
        size = (OUT / fx_id / "sheet.png").stat().st_size
        print(f"{fx_id}: {meta['frames']}f {meta['frame_size']} {size} B")


if __name__ == "__main__":
    main(sys.argv[1:])
