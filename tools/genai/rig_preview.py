"""Assemble a rig.json into a preview PNG (rest pose, or one frame of an anim).

Usage: python rig_preview.py <char_dir> [anim] [frame]
Writes <char_dir>/preview.png (or preview_<anim>_<frame>.png). Mirrors the
engine rule: a key holds until the next key; rotation is about the bone origin.
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

from PIL import Image


def _held(keys: list, frame: int) -> tuple[float, tuple[float, float], float]:
    cur = (0.0, (0.0, 0.0), 1.0)
    for k in sorted(keys, key=lambda k: k[0]):
        if k[0] <= frame:
            cur = (float(k[1]), (float(k[2][0]), float(k[2][1])), float(k[3]))
    return cur


def render(char_dir: Path, anim: str = "", frame: int = 0) -> Path:
    rig = json.loads((char_dir / "rig.json").read_text(encoding="utf-8"))
    bones = {b["name"]: b for b in rig["bones"]}
    a = rig.get("anims", {}).get(anim, {}) if anim else {}
    keys = a.get("keys", {})
    world: dict[str, tuple[float, float, float, float]] = {}

    def solve(name: str) -> tuple[float, float, float, float]:
        if name in world:
            return world[name]
        b = bones[name]
        rot, (dx, dy), sc = _held(keys.get(name, []), frame)
        lx, ly = b["pos"][0] + dx, b["pos"][1] + dy
        if b["parent"]:
            px, py, pr, ps = solve(b["parent"])
            c, s = math.cos(math.radians(pr)), math.sin(math.radians(pr))
            wx, wy = px + (lx * c - ly * s) * ps, py + (lx * s + ly * c) * ps
            world[name] = (wx, wy, pr + rot, ps * sc)
        else:
            world[name] = (lx, ly, rot, sc)
        return world[name]

    layers = []
    for p in rig["parts"]:
        layers.append((p["z"], p["bone"], char_dir / p["file"], p["pivot"]))
    chosen = {}
    for slot, sw in rig.get("swaps", {}).items():
        chosen[slot] = sw["default"]
    for slot, seq in a.get("swaps", {}).items():
        for f, name in sorted(seq, key=lambda s: s[0]):
            if f <= frame:
                chosen[slot] = name
    for slot, sw in rig.get("swaps", {}).items():
        layers.append((sw["z"], sw["bone"], char_dir / sw["frames"][chosen[slot]], sw["pivot"]))

    placed = []
    for z, bone, f, pivot in sorted(layers, key=lambda l: l[0]):
        wx, wy, wr, ws = solve(bone)
        im = Image.open(f).convert("RGBA")
        if ws != 1.0:
            im = im.resize((max(1, int(im.width * ws)), max(1, int(im.height * ws))))
        px, py = pivot[0] * ws, pivot[1] * ws
        # rotate about the pivot: pad so the pivot is the centre, then rotate
        w2 = int(max(px, im.width - px) * 2) + 2
        h2 = int(max(py, im.height - py) * 2) + 2
        pad = Image.new("RGBA", (w2, h2))
        pad.paste(im, (int(w2 / 2 - px), int(h2 / 2 - py)))
        pad = pad.rotate(-wr, resample=Image.Resampling.BICUBIC, expand=True)
        placed.append((pad, wx - pad.width / 2, wy - pad.height / 2))
    minx = min(x for _, x, _ in placed)
    miny = min(y for _, _, y in placed)
    maxx = max(x + im.width for im, x, _ in placed)
    maxy = max(y + im.height for im, _, y in placed)
    canvas = Image.new("RGBA", (int(maxx - minx) + 8, int(maxy - miny) + 8), (40, 30, 60, 255))
    for im, x, y in placed:
        canvas.alpha_composite(im, (int(x - minx) + 4, int(y - miny) + 4))
    out = char_dir / (f"preview_{anim}_{frame}.png" if anim else "preview.png")
    canvas.save(out)
    return out


if __name__ == "__main__":
    d = Path(sys.argv[1])
    print(render(d, sys.argv[2] if len(sys.argv) > 2 else "", int(sys.argv[3]) if len(sys.argv) > 3 else 0))
