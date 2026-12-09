"""Builds assets/environments/rooms/fore_layout.json from the shipped fore layers.

A fore layer is a full-frame transparent plate whose objects (curtains, a toy at the edge) are
meant to frame a room. Drawn at full size over the whole room they hide most of it, so the game
draws each object on its own, shrunk by the room's `scale` and kept at the same relative place
in the room's free space. This tool finds the objects (connected blobs of opaque pixels) and
writes their source rectangles, normalized to the layer. Run it again after a layer changes:

    python tools/genai/env_fore_layout.py

A blob that spans nearly the whole frame is a wall or floor plate, not an occluder; it is left
out and reported (`plate`). A room's scale is in SCALES.
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as nd

ROOT = Path(__file__).resolve().parents[2]
ROOMS = ROOT / "assets" / "environments" / "rooms"
OUT = ROOMS / "fore_layout.json"
# Share of the room's width a framing object is drawn at, per room (1.0 = as painted).
SCALES = {
    "nursery": 0.5,
    "hallway": 0.5,
    "kitchen": 0.5,
    "closet": 0.45,
    "bathroom": 0.45,
    "bedroom": 0.45,
}
MIN_AREA = 0.004  # smaller blobs are specks and stay out
PLATE = 0.85  # a blob wider and taller than this share of the frame is a plate
STEP = 4


def clean_lines(path: Path) -> None:
    """Removes the thin outline some layers carry around the whole frame (idempotent)."""
    img = Image.open(path).convert("RGBA")
    a = np.asarray(img).copy()
    solid = a[..., 3] > 40
    opened = nd.binary_opening(solid, structure=np.ones((13, 13), bool))
    if opened.sum() == solid.sum():
        return
    a[..., 3] = np.where(opened, a[..., 3], 0)
    Image.fromarray(a, "RGBA").save(path, optimize=True)


def pieces(path: Path) -> tuple[list[list[float]], int]:
    a = np.asarray(Image.open(path).convert("RGBA"))[..., 3] > 40
    small = nd.binary_closing(a[::STEP, ::STEP], iterations=2)
    labels, _ = nd.label(small)
    h, w = small.shape
    out: list[list[float]] = []
    plates = 0
    for sl in nd.find_objects(labels):
        y0, y1, x0, x1 = sl[0].start, sl[0].stop, sl[1].start, sl[1].stop
        if (x1 - x0) * (y1 - y0) < MIN_AREA * w * h:
            continue
        if (x1 - x0) > PLATE * w and (y1 - y0) > PLATE * h:
            plates += 1
            continue
        out.append([round(x0 / w, 4), round(y0 / h, 4), round((x1 - x0) / w, 4), round((y1 - y0) / h, 4)])
    return out, plates


def main() -> int:
    layout: dict[str, dict] = {}
    for room, scale in SCALES.items():
        entry: dict = {"scale": scale}
        for tag in ("day", "night"):
            path = ROOMS / room / f"{tag}_fore.png"
            if not path.exists():
                continue
            clean_lines(path)
            found, plates = pieces(path)
            entry[tag] = found
            print(f"{room} {tag}: {len(found)} pieces, {plates} plate(s)")
        layout[room] = entry
    OUT.write_text(json.dumps(layout, indent=1) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
