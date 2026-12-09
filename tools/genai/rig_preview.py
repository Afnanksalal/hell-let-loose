"""Assemble a rig.json into a preview PNG (rest pose, or one frame of an anim).

Usage: python rig_preview.py <char_dir> [anim] [frame] [--swaps <dir>]
Writes <char_dir>/preview.png (or preview_<anim>_<frame>.png).

Mirrors HllRig (game/runtime/rig/hll_rig.gd) exactly; see docs/art/animation-and-import.md
("Transform convention"):
- pixels, y down; a bone's local transform is
  translate(pos + key offset) * rotate(key degrees, clockwise on screen) * scale(sx, sy);
  world = parent world * local (full 2x3 affine, so non-uniform scale works);
- a part or swap PNG is drawn with its pivot pixel on the bone origin;
- draw order: z, then declaration order (parts in file order, then swap slots);
- keys hold until the next key; before its first key a bone holds the first key;
  with "ease": true frames between keys use smoothstep (a loop eases from its last key
  to its first key one length later);
- a slot shows its default frame unless the anim has swapped it at or before the frame.
The rig "scale" is not applied (the preview is at art size).
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

from PIL import Image

Affine = tuple[float, float, float, float, float, float]  # a b c d e f: x' = a*x + c*y + e


def mul(m: Affine, n: Affine) -> Affine:
    a, b, c, d, e, f = m
    a2, b2, c2, d2, e2, f2 = n
    return (a * a2 + c * b2, b * a2 + d * b2, a * c2 + c * d2, b * c2 + d * d2,
            a * e2 + c * f2 + e, b * e2 + d * f2 + f)


def local(pos: tuple[float, float], deg: float, sc: tuple[float, float]) -> Affine:
    r = math.radians(deg)
    co, si = math.cos(r), math.sin(r)
    # Same as Godot Transform2D(rotation, scale, 0, position): x axis = (cos, sin) * sx.
    return (co * sc[0], si * sc[0], -si * sc[1], co * sc[1], pos[0], pos[1])


def apply(m: Affine, x: float, y: float) -> tuple[float, float]:
    a, b, c, d, e, f = m
    return a * x + c * y + e, b * x + d * y + f


def invert(m: Affine) -> Affine:
    a, b, c, d, e, f = m
    det = a * d - b * c
    ia, ib, ic, id_ = d / det, -b / det, -c / det, a / det
    return (ia, ib, ic, id_, -(ia * e + ic * f), -(ib * e + id_ * f))


def _scale(v) -> tuple[float, float]:
    return (float(v), float(v)) if isinstance(v, (int, float)) else (float(v[0]), float(v[1]))


def sample(anim: dict, bone: str, frame: int) -> tuple[float, tuple[float, float], tuple[float, float]]:
    keys = anim.get("keys", {}).get(bone) if anim else None
    if not keys:
        return 0.0, (0.0, 0.0), (1.0, 1.0)
    i = 0
    for j, k in enumerate(keys):
        if k[0] <= frame:
            i = j
        else:
            break
    a = keys[i]
    rest = (float(a[1]), (float(a[2][0]), float(a[2][1])), _scale(a[3]))
    if not anim.get("ease", False) or a[0] > frame:
        return rest
    if i + 1 < len(keys):
        b, bf = keys[i + 1], keys[i + 1][0]
    elif anim.get("loop", True) and len(keys) > 1:
        b, bf = keys[0], keys[0][0] + anim["length"]
    else:
        return rest
    if bf <= a[0]:
        return rest
    t = (frame - a[0]) / (bf - a[0])
    t = t * t * (3 - 2 * t)
    sa, sb = _scale(a[3]), _scale(b[3])
    return (a[1] + (b[1] - a[1]) * t,
            (a[2][0] + (b[2][0] - a[2][0]) * t, a[2][1] + (b[2][1] - a[2][1]) * t),
            (sa[0] + (sb[0] - sa[0]) * t, sa[1] + (sb[1] - sa[1]) * t))


def bone_world(rig: dict, anim: dict, frame: int) -> dict[str, Affine]:
    world: dict[str, Affine] = {}
    for b in rig["bones"]:  # parents are declared before children
        rot, (dx, dy), sc = sample(anim, b["name"], frame)
        m = local((b["pos"][0] + dx, b["pos"][1] + dy), rot, sc)
        world[b["name"]] = mul(world[b["parent"]], m) if b["parent"] else m
    return world


def layers(rig: dict, anim: dict, frame: int, char_dir: Path, swaps_dir: Path | None = None) -> list:
    items = []
    for p in rig.get("parts", []):
        items.append((p["z"], len(items), p["bone"], char_dir / p["file"], p["pivot"]))
    for slot, sw in rig.get("swaps", {}).items():
        chosen = sw["default"]
        for f, name in (anim.get("swaps", {}).get(slot, []) if anim else []):
            if f <= frame:
                chosen = name
        rel = sw["frames"].get(chosen)
        path = char_dir / rel if rel else (swaps_dir / slot / f"{chosen}.png" if swaps_dir else None)
        items.append((sw["z"], len(items), sw["bone"], path, sw["pivot"]))
    return sorted(items, key=lambda it: (it[0], it[1]))


def render(char_dir: Path, anim_name: str = "", frame: int = 0, swaps_dir: Path | None = None) -> Path:
    rig = json.loads((char_dir / "rig.json").read_text(encoding="utf-8"))
    anim = rig.get("anims", {}).get(anim_name, {}) if anim_name else {}
    if anim_name and not anim:
        raise SystemExit(f"no anim {anim_name!r}")
    if anim:
        frame = min(frame, anim["length"] - 1) if not anim.get("loop", True) else frame % anim["length"]
    world = bone_world(rig, anim, frame)
    placed = []
    for _z, _i, bone, path, pivot in layers(rig, anim, frame, char_dir, swaps_dir):
        im = Image.open(path).convert("RGBA")
        m = mul(world[bone], (1, 0, 0, 1, -pivot[0], -pivot[1]))
        corners = [apply(m, x, y) for x, y in ((0, 0), (im.width, 0), (0, im.height), (im.width, im.height))]
        placed.append((im, m, corners))
    xs = [x for _, _, cs in placed for x, _ in cs]
    ys = [y for _, _, cs in placed for _, y in cs]
    minx, miny = math.floor(min(xs)) - 4, math.floor(min(ys)) - 4
    w, h = math.ceil(max(xs)) - minx + 4, math.ceil(max(ys)) - miny + 4
    canvas = Image.new("RGBA", (w, h), (40, 30, 60, 255))
    for im, m, _ in placed:
        to_canvas = mul((1, 0, 0, 1, -minx, -miny), m)
        inv = invert(to_canvas)
        layer = im.transform((w, h), Image.Transform.AFFINE,
                             (inv[0], inv[2], inv[4], inv[1], inv[3], inv[5]),
                             resample=Image.Resampling.BICUBIC)
        canvas.alpha_composite(layer)
    out = char_dir / (f"preview_{anim_name}_{frame}.png" if anim_name else "preview.png")
    canvas.save(out)
    return out


if __name__ == "__main__":
    args = sys.argv[1:]
    swaps = None
    if "--swaps" in args:
        i = args.index("--swaps")
        swaps = Path(args[i + 1])
        del args[i:i + 2]
    d = Path(args[0])
    print(render(d, args[1] if len(args) > 1 else "", int(args[2]) if len(args) > 2 else 0, swaps))
