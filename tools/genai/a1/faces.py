"""Hand-built face swap frames in the art bible's ink (D295).

The image quota was saturated by the whole fleet, so the simple graphic face
shapes (brows, mouths and the squint/happy/hurt eyes) are drawn here as clean
ink shapes in the house style: #1d1330 ink with weight taper, a cyan/pink
offset-print rim, flat fills. Generated frames always win when they exist.
All shapes are drawn 4x and downsampled for clean edges.
"""
from __future__ import annotations

from PIL import Image, ImageDraw

INK = (29, 19, 48, 255)
CYAN = (40, 220, 255, 255)
PINK = (255, 70, 160, 255)
RED = (120, 18, 52, 255)
TONGUE = (255, 111, 145, 255)
WHITE = (250, 250, 255, 255)
SS = 4


def _canvas(w: int, h: int):
    im = Image.new("RGBA", (w * SS, h * SS))
    return im, ImageDraw.Draw(im)


def _done(im: Image.Image, w: int, h: int) -> Image.Image:
    return im.resize((w, h), Image.Resampling.LANCZOS)


def _arc_poly(cx, cy, rx, ry, a0, a1, n=24):
    import math
    return [(cx + rx * math.cos(math.radians(a0 + (a1 - a0) * i / n)), cy + ry * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


def _stroke(d, pts, w, rim=True):
    if rim:
        d.line([(x - w * 0.35, y) for x, y in pts], fill=CYAN, width=int(w), joint="curve")
    d.line(pts, fill=INK, width=int(w), joint="curve")
    for x, y in (pts[0], pts[-1]):
        d.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), fill=INK)


def eyes(kind: str, w: int, h: int) -> Image.Image:
    im, d = _canvas(w, h)
    W, H = w * SS, h * SS
    lw = max(6, W * 0.035)
    for sx in (-1, 1):
        cx, cy = W / 2 + sx * W * 0.25, H / 2
        rx, ry = W * 0.2, H * 0.36
        if kind == "happy":
            _stroke(d, _arc_poly(cx, cy + ry * 0.35, rx * 0.85, ry * 0.75, 200, 340), lw * 1.3)
        elif kind == "hurt":
            pts = [(cx - sx * rx * 0.7, cy - ry * 0.55), (cx + sx * rx * 0.6, cy), (cx - sx * rx * 0.7, cy + ry * 0.55)]
            _stroke(d, pts, lw * 1.3)
            d.ellipse((cx - rx * 0.12, cy + ry * 0.7, cx + rx * 0.12, cy + ry * 1.05), fill=CYAN, outline=INK, width=int(lw * 0.4))
        elif kind == "narrow":
            box = (cx - rx, cy - ry * 0.45, cx + rx, cy + ry * 0.55)
            d.ellipse((box[0] - lw * 0.5, box[1], box[2] - lw * 0.5, box[3]), fill=CYAN)
            d.chord(box, 0, 180, fill=WHITE, outline=INK, width=int(lw))
            px = cx + rx * 0.45
            d.pieslice((px - rx * 0.32, cy - ry * 0.25, px + rx * 0.32, cy + ry * 0.5), 0, 180, fill=INK)
            d.line([(box[0] - lw, cy + ry * 0.05), (box[2] + lw * 0.5, cy + ry * 0.05)], fill=INK, width=int(lw * 1.4))
    return _done(im, w, h)


BROW = {  # inner y, outer y, arch (fractions of the canvas height), for the screen-right brow
    "neutral": (0.55, 0.55, 0.25),
    "angry": (0.80, 0.30, 0.05),
    "worried": (0.25, 0.70, 0.10),
    "raised": (0.45, 0.45, 0.45),
}


def brows(kind: str, w: int, h: int) -> Image.Image:
    im, d = _canvas(w, h)
    W, H = w * SS, h * SS
    iy, oy, arch = BROW[kind]
    t = H * 0.32
    for sx in (-1, 1):
        x_in, x_out = W / 2 + sx * W * 0.08, W / 2 + sx * W * 0.46
        mx = (x_in + x_out) / 2
        top = [(x_in, H * iy - t * 0.5), (mx, H * (iy + oy) / 2 - H * arch - t * 0.45), (x_out, H * oy - t * 0.15)]
        bot = [(x_out, H * oy + t * 0.1), (mx, H * (iy + oy) / 2 - H * arch + t * 0.45), (x_in, H * iy + t * 0.5)]
        rim = [(x - W * 0.012, y + H * 0.04) for x, y in top + bot]
        d.polygon(rim, fill=PINK)
        d.polygon(top + bot, fill=INK)
    return _done(im, w, h)


def mouth(kind: str, w: int, h: int) -> Image.Image:
    im, d = _canvas(w, h)
    W, H = w * SS, h * SS
    lw = max(6, W * 0.05)
    cx, cy = W / 2, H / 2
    if kind == "closed":
        _stroke(d, _arc_poly(cx, cy - H * 0.25, W * 0.32, H * 0.3, 30, 150), lw)
    elif kind == "smile":
        box = (cx - W * 0.42, cy - H * 0.42, cx + W * 0.42, cy + H * 0.38)
        d.chord((box[0] - lw * 0.4, box[1], box[2] - lw * 0.4, box[3]), 0, 180, fill=CYAN)
        d.chord(box, 0, 180, fill=RED, outline=INK, width=int(lw))
        d.rectangle((cx - W * 0.3, cy - H * 0.02, cx + W * 0.3, cy + H * 0.1), fill=WHITE)
        d.pieslice((cx - W * 0.18, cy + H * 0.12, cx + W * 0.18, cy + H * 0.36), 180, 360, fill=TONGUE)
        d.chord(box, 0, 180, outline=INK, width=int(lw))
    elif kind == "frown":
        _stroke(d, _arc_poly(cx, cy + H * 0.3, W * 0.34, H * 0.32, 205, 335), lw)
    elif kind in ("open", "o", "wide", "scream"):
        rx, ry = {"open": (0.3, 0.26), "o": (0.16, 0.2), "wide": (0.42, 0.34), "scream": (0.36, 0.46)}[kind]
        box = (cx - W * rx, cy - H * ry, cx + W * rx, cy + H * ry)
        d.ellipse((box[0] - lw * 0.5, box[1], box[2] - lw * 0.5, box[3]), fill=CYAN)
        d.ellipse(box, fill=RED)
        if kind in ("wide", "scream"):
            d.chord((box[0] + lw, box[1] + lw * 0.6, box[2] - lw, box[1] + H * ry * 0.6), 180, 360, fill=WHITE)
            d.rectangle((box[0] + W * rx * 0.35, box[1] + lw * 0.6, box[2] - W * rx * 0.35, box[1] + H * ry * 0.3), fill=WHITE)
        if kind == "scream":
            d.ellipse((cx - W * 0.04, cy - H * 0.22, cx + W * 0.04, cy - H * 0.06), fill=TONGUE, outline=INK, width=int(lw * 0.35))
        d.pieslice((cx - W * rx * 0.7, cy + H * ry * 0.05, cx + W * rx * 0.7, cy + H * ry * 1.1), 180, 360, fill=TONGUE)
        d.ellipse(box, outline=INK, width=int(lw))
    elif kind == "tongue":
        d.ellipse((cx - W * 0.1 - lw * 0.4, cy - H * 0.05, cx + W * 0.2 - lw * 0.4, cy + H * 0.45), fill=CYAN)
        d.ellipse((cx - W * 0.1, cy - H * 0.05, cx + W * 0.2, cy + H * 0.45), fill=TONGUE, outline=INK, width=int(lw * 0.8))
        d.line([(cx + W * 0.05, cy), (cx + W * 0.05, cy + H * 0.25)], fill=(200, 60, 100, 255), width=int(lw * 0.5))
        _stroke(d, [(cx - W * 0.36, cy - H * 0.05), (cx - W * 0.1, cy + H * 0.02), (cx + W * 0.25, cy - H * 0.02), (cx + W * 0.38, cy - H * 0.14)], lw, rim=False)
    return _done(im, w, h)
