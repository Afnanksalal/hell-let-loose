"""Re-key the room layers (assets/environments/rooms/<room>/<tag>_<layer>.png) and the stage floors
(assets/environments/night/<stage>/floor.png).

Some layers shipped with their chroma-green background still opaque (the border flood in
env_post.full_cut stopped at content touching the frame). This keys pure green everywhere in the
shipped PNG: alpha ramps from 0 (close to #00FF00) to 255 (clearly another colour), and green
spill on the ramp is pulled down to the other channels. Idempotent. Usage:

    python tools/genai/env_rekey.py [--check]

`--check` only reports how much opaque key green each layer still has and exits 1 if any has.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
ENV = ROOT / "assets" / "environments"
LAYERS = ENV / "rooms"
LOW = 70.0  # distance to #00FF00 under which a pixel is key
HIGH = 130.0  # distance over which it is content
MAX_OPAQUE_KEY = 0.002  # share of pixels that may stay opaque key-coloured


def key_distance(rgb: np.ndarray) -> np.ndarray:
    return np.sqrt(((rgb - np.array([0.0, 255.0, 0.0], np.float32)) ** 2).sum(axis=2))


def opaque_key_share(path: Path) -> float:
    a = np.asarray(Image.open(path).convert("RGBA")).astype(np.float32)
    key = (key_distance(a[..., :3]) < LOW) & (a[..., 3] > 200)
    return float(key.mean())


def rekey(path: Path) -> None:
    a = np.asarray(Image.open(path).convert("RGBA")).astype(np.float32)
    d = key_distance(a[..., :3])
    ramp = np.clip((d - LOW) / (HIGH - LOW), 0.0, 1.0)
    alpha = np.minimum(a[..., 3], ramp * 255.0)
    rgb = a[..., :3].copy()
    edge = (ramp < 1.0) & (alpha > 0)
    cap = np.maximum(rgb[..., 0], rgb[..., 2])
    rgb[..., 1] = np.where(edge, np.minimum(rgb[..., 1], cap), rgb[..., 1])
    out = np.dstack([rgb, alpha]).clip(0, 255).astype(np.uint8)
    Image.fromarray(out, "RGBA").save(path, optimize=True)


def main() -> int:
    paths = sorted(LAYERS.glob("*/*.png")) + sorted((ENV / "night").glob("*/floor.png"))
    if "--check" in sys.argv:
        bad = [(p, opaque_key_share(p)) for p in paths]
        bad = [(p, s) for p, s in bad if s > MAX_OPAQUE_KEY]
        for p, s in bad:
            print(f"{p.relative_to(ROOT)}: {s:.1%} opaque key green")
        return 1 if bad else 0
    for p in paths:
        before = opaque_key_share(p)
        rekey(p)
        print(f"{p.relative_to(ROOT)}: {before:.1%} -> {opaque_key_share(p):.1%}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
