"""Build one age's base rig and customization swap set from the raw generations.

Usage: python build.py <age> [--previews]

Reads D:\\hll-genai\\a1\\<age>\\parts\\*.png, keys them out, scales them to the
age's proportions, pads swap frames to a shared canvas (one pivot per slot),
mirrors the right-side limbs for the left side, and writes:

  assets/characters/baby_<age>/source/master.png
  assets/characters/baby_<age>/parts/*.png, swaps/<slot>/<frame>.png
  assets/characters/baby_<age>/rig.json, preview.png, previews/<anim>.png
  assets/characters/baby_parts/<age>/<slot>/<part_id>.png (+ __piece files)
  assets/characters/baby_parts/<age>/parts.json  (placement of every piece)

Screen-left limbs are `_l`, screen-right limbs are `_r` (front view).
"""
from __future__ import annotations

import json
import shutil
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

from common import AGES, RAW, ROOT
import cutout
import anims as A
from parts import source_age

# Proportions in rig pixels (rig "scale" 0.5 brings them to screen size).
P = {
    #          head torso torso_w arm  hand leg  foot  split  eyes_w mouth_w face(eyes_y, brows_y, mouth_y)
    "baby":    (340, 230, 270, 150, 62, 110, 52, False, 0.62, 0.30, (0.50, 0.35, 0.72)),
    "toddler": (310, 260, 280, 185, 66, 150, 56, False, 0.60, 0.30, (0.50, 0.35, 0.72)),
    "kid":     (270, 300, 250, 280, 72, 300, 62, True, 0.56, 0.28, (0.50, 0.36, 0.71)),
    "teen":    (240, 380, 255, 380, 84, 420, 72, True, 0.52, 0.26, (0.48, 0.35, 0.70)),
    "adult":   (240, 420, 320, 400, 90, 400, 76, True, 0.52, 0.28, (0.48, 0.35, 0.70)),
}
EYES = ["open", "blink", "wide", "narrow", "happy", "hurt"]
BROWS = ["neutral", "angry", "worried", "raised"]
MOUTHS = ["closed", "open", "o", "wide", "smile", "frown", "tongue", "scream"]
MOUTH_W = {"wide": 1.15, "scream": 1.25, "o": 0.6, "closed": 0.8, "open": 0.95}
FACES = {  # identity face parts as expression presets
    "face_happy": ("happy", "neutral", "smile"),
    "face_sneaky": ("narrow", "angry", "tongue"),
    "face_scared": ("wide", "worried", "frown"),
    "face_determined": ("open", "angry", "closed"),
}
MiB = 1 << 20


GROUP_OF = {"baby": ["baby", "toddler"], "toddler": ["toddler", "baby"], "kid": ["kid", "teen", "adult"],
            "teen": ["teen", "kid", "adult"], "adult": ["adult", "teen", "kid"]}


def raw(name: str) -> Path | None:
    """The raw generation for a part: its own source age first, then the same age group (D294)."""
    for a in [source_age(AGE, name)] + GROUP_OF[AGE]:
        p = RAW / a / "parts" / f"{name}.png"
        if p.exists():
            return p
    return None


def have(name: str) -> bool:
    return raw(name) is not None


def keyed(name: str, tmp: Path, interior: bool = False) -> Image.Image:
    src = raw(name)
    if src is None:
        raise FileNotFoundError(name)
    dst = tmp / f"{name}.png"
    cutout.cut(src, dst)
    im = Image.open(dst).convert("RGBA")
    if interior:  # designed holes (the dino hood) keyed everywhere
        a = np.asarray(im).copy()
        g = (a[..., 1].astype(int) - np.maximum(a[..., 0], a[..., 2]).astype(int) > 90) & (a[..., 1] > 150)
        a[g, 3] = 0
        im = Image.fromarray(a, "RGBA")
        im = im.crop(im.getbbox())
    return im


def crop_at_hem(im: Image.Image) -> Image.Image:
    """Cut a torso that came back with legs at the underwear hem (the legs are their own parts).
    The hem is the lowest row that is mostly underwear cloth (light, unsaturated)."""
    a, hue, sat, val, lum = _hsv(im)
    cloth = (a[..., 3] > 0.5) & (sat < 0.25) & (lum > 0.45)
    rows = np.where(cloth.sum(axis=1) > im.width * 0.12)[0]
    if len(rows) and im.height - rows.max() > im.height * 0.08:
        return im.crop((0, 0, im.width, int(rows.max()) + 3))
    return _crop_at_crotch(im)


def _crop_at_crotch(im: Image.Image) -> Image.Image:
    al = np.asarray(im)[..., 3] > 128
    h = im.height
    crotch = None
    for y in range(h - 1, int(h * 0.5), -1):  # walk up while the bottom is two separate legs
        row = al[y]
        runs = int(np.count_nonzero(np.diff(row.astype(np.int8)) == 1)) + int(row[0])
        if runs >= 2:
            crotch = y
        elif crotch is not None and y < crotch - 3:
            break
    if crotch is None:
        return im
    hem = crotch + int(h * 0.03)
    if im.height - hem < im.height * 0.06:
        return im
    return im.crop((0, 0, im.width, min(im.height, hem)))


def derived_smear(arm: Image.Image, hand: Image.Image, arm_len: float) -> Image.Image:
    """Smear frame built from the drawn arm and hand: the arm laid horizontal and stretched, two
    ghost fists along the streak, the solid fist at the end, plus ink speed lines (D296)."""
    from PIL import ImageDraw, ImageFilter
    a = arm.rotate(90, expand=True)  # shoulder on the left
    a = a.resize((int(arm_len * 1.6), int(a.height * 0.8)), Image.Resampling.LANCZOS)
    hd = hand.rotate(90, expand=True)
    hd = hd.resize((int(hd.width * 1.1), int(hd.height * 1.1)), Image.Resampling.LANCZOS)
    W = a.width + hd.width
    H = max(a.height, hd.height) + 40
    c = Image.new("RGBA", (W, H))
    blur = a.filter(ImageFilter.BoxBlur(6))
    c.alpha_composite(blur, (0, (H - a.height) // 2))
    c.alpha_composite(a, (0, (H - a.height) // 2))
    for i, alpha in ((0.35, 90), (0.62, 150)):
        g = hd.copy()
        g.putalpha(g.getchannel("A").point(lambda v, al=alpha: v * al // 255))
        c.alpha_composite(g, (int(a.width * i), (H - hd.height) // 2))
    c.alpha_composite(hd, (a.width - hd.width // 5, (H - hd.height) // 2))
    d = ImageDraw.Draw(c)
    for k, y in enumerate((0.12, 0.88, 0.2, 0.8)):
        x0 = int(W * (0.1 + 0.08 * k))
        d.line([(x0, int(H * y)), (int(W * 0.7), int(H * y))], fill=(29, 19, 48, 255), width=5)
    return c.crop(c.getbbox())


def _hsv(im: Image.Image):
    a = np.asarray(im.convert("RGBA")).astype(np.float32) / 255.0
    rgb = a[..., :3]
    mx, mn = rgb.max(axis=2), rgb.min(axis=2)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    d = np.maximum(mx - mn, 1e-6)
    hue = np.where(mx == r, ((g - b) / d) % 6, np.where(mx == g, (b - r) / d + 2, (r - g) / d + 4)) * 60
    lum = 0.299 * r + 0.587 * g + 0.114 * b
    return a, hue, sat, mx, lum


def skin_mask(im: Image.Image) -> np.ndarray:
    a, hue, sat, val, lum = _hsv(im)
    return (a[..., 3] > 0.05) & ((hue < 45) | (hue > 315)) & (sat > 0.12) & (val > 0.35)


def skinify(im: Image.Image) -> Image.Image:
    """Turn coloured skin art into the tintable white/grey base (D297): grey = luminance over the base skin
    luminance, so `self_modulate` with a skin tone gives that tone with the drawn shading and dark ink."""
    a, hue, sat, val, lum = _hsv(im)
    m = skin_mask(im)
    base = float(np.percentile(lum[m], 80)) if m.sum() > 50 else float(lum[a[..., 3] > 0.5].max())
    g = np.clip(lum / max(base, 1e-3), 0, 1)
    # Some generations shade skin with magenta or pink instead of a darker skin tone (the teen chunky torso).
    # Luminance makes that read as grey, so magenta-hued pixels take their brightness (value) instead,
    # scaled to a normal cel shadow, and the ink stays dark (gap 2).
    vbase = float(np.percentile(val[m], 80)) if m.sum() > 50 else 1.0
    magenta = (hue > 285) & (hue < 345) & (sat > 0.25) & (val > 0.35)
    g = np.where(magenta, np.clip(val / max(vbase, 1e-3), 0, 1) * 0.82, g)
    out = np.dstack([g, g, g, a[..., 3]]) * 255
    return Image.fromarray(out.clip(0, 255).astype(np.uint8), "RGBA")


def head_skin(im: Image.Image) -> tuple[Image.Image, Image.Image]:
    """Head: the drawn blush would tint into dark blobs, so it is painted out of the skin layer and
    returned as its own soft untinted cheek layer (D297)."""
    from PIL import ImageFilter
    a, hue, sat, val, lum = _hsv(im)
    inner = np.asarray(Image.fromarray((a[..., 3] > 0.5).astype(np.uint8) * 255).filter(ImageFilter.MinFilter(int(im.width * 0.16) | 1))) > 0
    m0 = skin_mask(im)
    hm = float(np.median(hue[m0 & (hue < 60)])) if (m0 & (hue < 60)).sum() > 50 else 18.0
    dh = (hm - hue) % 360  # degrees towards pink/red from the skin's own hue
    yy, xx = np.mgrid[0:im.height, 0:im.width]
    # The pink test also catches the magenta shadow tone on the rim, ears and chin, so the blush is
    # found as one compact blob per cheek: pink, light, inside the face, in the cheek band (gap 1).
    # blush = redder than the skin (lower green/red) but not the magenta shadow (blue/red stays near the skin's)
    R, G, B = (a[..., i] + 1e-3 for i in range(3))
    k, kb = (R - G) / R, B / R
    k0, kb0 = float(np.median(k[m0])), float(np.median(kb[m0]))
    l0 = float(np.percentile(lum[m0], 80))
    pink = inner & (k > k0 + 0.06) & (kb < kb0 + 0.1) & (lum > l0 * 0.62) & (R > 0.6)  # lit cheek, not the ear's shadow
    m = skin_mask(im)
    g = np.clip(lum / max(float(np.percentile(lum[m & ~pink], 80)) if (m & ~pink).sum() > 50 else 0.8, 1e-3), 0, 1)
    cheek = np.zeros((im.height, im.width), np.float32)
    fill = np.zeros((im.height, im.width), bool)
    for x0, x1 in ((0.14, 0.46), (0.54, 0.86)):
        sel = pink & (yy > im.height * 0.40) & (yy < im.height * 0.78) & (xx > im.width * x0) & (xx < im.width * x1)
        if sel.sum() < 40:
            continue
        ys, xs = np.where(sel)
        # densest window (a filled blush beats the thin pink crescent of an ear), then measure the ellipse
        wh, ww = max(3, int(im.height * 0.08)), max(3, int(im.width * 0.12))
        S = np.pad(sel * lum ** 6, ((1, 0), (1, 0))).cumsum(0).cumsum(1)  # lit blush beats shaded pink
        win = S[wh:, ww:] - S[:-wh, ww:] - S[wh:, :-ww] + S[:-wh, :-ww]
        py, px = np.unravel_index(int(np.argmax(win)), win.shape)
        cy, cx = py + wh / 2, px + ww / 2
        near = (np.abs(ys - cy) < im.height * 0.08) & (np.abs(xs - cx) < im.width * 0.12)
        ys, xs = ys[near], xs[near]
        cy, cx = ys.mean(), xs.mean()
        ry, rx = max(4.0, ys.std() * 2.1), max(6.0, xs.std() * 2.1)
        d = ((yy - cy) / ry) ** 2 + ((xx - cx) / rx) ** 2
        fill |= (d < 1.7) & (lum > l0 * 0.45)  # paint the whole drawn blush back to plain skin, keep ink lines
        cheek = np.maximum(cheek, np.clip(1.15 - d, 0, 1) ** 0.7)
    g[fill] = 1.0
    skin = Image.fromarray((np.dstack([g, g, g, a[..., 3]]) * 255).clip(0, 255).astype(np.uint8), "RGBA")
    ch = np.zeros((im.height, im.width, 4), np.uint8)
    ch[..., 0], ch[..., 1], ch[..., 2] = 255, 96, 150
    ch[..., 3] = (cheek * 140 * (a[..., 3] > 0.5)).astype(np.uint8)
    return skin, Image.fromarray(ch, "RGBA").filter(ImageFilter.GaussianBlur(2))


def greyed(im: Image.Image) -> Image.Image:
    """Hair-tinted frames (brows): luminance over the bright tone, ink stays dark."""
    a, hue, sat, val, lum = _hsv(im)
    vis = a[..., 3] > 0.5
    top = float(np.percentile(lum[vis], 95)) if vis.sum() > 20 else 1.0
    g = np.clip(lum / max(top, 1e-3), 0, 1)
    return Image.fromarray((np.dstack([g, g, g, a[..., 3]]) * 255).clip(0, 255).astype(np.uint8), "RGBA")


def split_wear(im: Image.Image, trim_bottom: float = 0.0) -> tuple[Image.Image, Image.Image]:
    """Body art = tintable skin layer + untinted underwear layer (the diaper/shorts keep their colour)."""
    a, hue, sat, val, lum = _hsv(im)
    m = skin_mask(im)
    # underwear is the white/grey/lavender cloth: low saturation and light; everything else is skin + ink
    wear = (a[..., 3] > 0.05) & (sat < 0.32) & (lum > 0.42)
    if trim_bottom:  # thigh stubs under the hem are drawn by the leg parts (the seam fix)
        cut = int(im.height * (1 - trim_bottom))
        kill = np.zeros_like(m)
        kill[cut:] = m[cut:]
        a = a.copy()
        a[kill, 3] = 0
        im = Image.fromarray((a * 255).astype(np.uint8), "RGBA")
    w = np.asarray(im).copy()
    w[~wear, 3] = 0
    return skinify(im), Image.fromarray(w, "RGBA")


def hood_hole(im: Image.Image) -> tuple[Image.Image, tuple[int, int, int, int]]:
    """Punch out the hood's face opening: the dark (or key-green) region connected to the image centre.
    Returns the hood with a real hole and the hole's bounding box."""
    from collections import deque
    a = np.asarray(im.convert("RGBA")).copy()
    rgb = a[..., :3].astype(int)
    lum = (0.299 * rgb[..., 0] + 0.587 * rgb[..., 1] + 0.114 * rgb[..., 2])
    green = (rgb[..., 1] - np.maximum(rgb[..., 0], rgb[..., 2]) > 90)
    dark_cavity = (lum < 90) & (rgb[..., 1] >= rgb[..., 2] + 4)  # the drawn opening is a dark olive, the ink is purple
    hole_px = (dark_cavity | green) & (a[..., 3] >= 20)
    h, w = lum.shape
    seen = np.zeros((h, w), bool)
    cy, cx = int(h * 0.55), w // 2
    best = None
    for sy, sx in ((cy, cx), (int(h * 0.5), cx), (int(h * 0.6), cx)):
        if hole_px[sy, sx]:
            best = (sy, sx)
            break
    if best is None:
        return im, (w // 4, h // 4, 3 * w // 4, 3 * h // 4)
    q = deque([best])
    while q:
        y, x = q.popleft()
        if y < 0 or x < 0 or y >= h or x >= w or seen[y, x] or not hole_px[y, x]:
            continue
        seen[y, x] = True
        q.extend(((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)))
    a[seen, 3] = 0
    ys, xs = np.where(seen)
    return Image.fromarray(a, "RGBA"), (int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max()))


def by_h(im: Image.Image, h: float) -> Image.Image:
    s = h / im.height
    return im.resize((max(1, round(im.width * s)), max(1, round(h))), Image.Resampling.LANCZOS)


def by_w(im: Image.Image, w: float) -> Image.Image:
    s = w / im.width
    return im.resize((max(1, round(w)), max(1, round(im.height * s))), Image.Resampling.LANCZOS)


def fit(im: Image.Image, w: float, h: float) -> Image.Image:
    return im.resize((max(1, round(w)), max(1, round(h))), Image.Resampling.LANCZOS)


def save(im: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path, optimize=True)
    if path.stat().st_size >= MiB:
        q = im.quantize(colors=256, method=Image.Quantize.FASTOCTREE)
        q.save(path, optimize=True)
        Image.open(path).convert("RGBA").save(path, optimize=True) if path.stat().st_size >= MiB else None


def pad_set(frames: dict[str, Image.Image], anchor: str) -> tuple[dict[str, Image.Image], list[int]]:
    """Pad frames to one canvas. anchor 'center' or 'top' (top-centre aligned). Returns frames, pivot."""
    W = max(f.width for f in frames.values())
    H = max(f.height for f in frames.values())
    out = {}
    for k, f in frames.items():
        c = Image.new("RGBA", (W, H))
        x = (W - f.width) // 2
        y = (H - f.height) // 2 if anchor == "center" else 0
        c.paste(f, (x, y))
        out[k] = c
    piv = [W // 2, H // 2] if anchor == "center" else [W // 2, round(H * 0.08)]
    return out, piv


def split(im: Image.Image, joint: float) -> tuple[Image.Image, Image.Image, float]:
    """Cut a straight limb at the joint row into upper and lower pieces with rounded overlap caps (gap 3):
    the upper ends in a half disc below the joint and the lower starts with a half disc above it, both
    centred on the joint, so a bent elbow or knee shows a round joint instead of a step. Returns
    (upper, lower, lower_pivot_y); the lower piece rotates about its cap centre."""
    a = np.asarray(im.convert("RGBA")).copy()
    h, w = a.shape[:2]
    jy = int(round(joint))
    cols = np.where(a[min(max(jy, 0), h - 1), :, 3] > 128)[0]
    if len(cols) < 2:
        cols = np.array([0, w - 1])
    cx, r = (cols[0] + cols[-1]) / 2.0, max(4.0, (cols[-1] - cols[0]) / 2.0)
    yy, xx = np.mgrid[0:h, 0:w]
    disc = ((xx - cx) ** 2 + (yy - jy) ** 2) <= r * r
    up = a.copy()
    up[(yy > jy) & ~disc, 3] = 0
    lo = a.copy()
    lo[(yy < jy) & ~disc, 3] = 0
    top = max(0, int(jy - r) - 2)
    bot = min(h, int(jy + r) + 2)
    return Image.fromarray(up[:bot], "RGBA"), Image.fromarray(lo[top:], "RGBA"), float(jy - top)


def build(age: str, previews: bool) -> None:
    global AGE
    AGE = age
    head_h, torso_h, torso_w, arm_len, hand_h, leg_len, foot_h, is_split, ew, mw, (ey, by, my) = P[age]
    cdir = ROOT / "assets" / "characters" / f"base_{age}"
    pdir = ROOT / "assets" / "characters" / "baby_parts" / age
    for d in (cdir / "parts", cdir / "swaps", pdir):
        if d.exists():
            shutil.rmtree(d)
    tmp = Path(tempfile.mkdtemp())
    (cdir / "source").mkdir(parents=True, exist_ok=True)
    m = Image.open(RAW / age / "master_raw.png").convert("RGB")
    m.save(cdir / "source" / "master.png", optimize=True)

    head = by_h(keyed("head", tmp), head_h)
    torso = by_h(crop_at_hem(keyed("torso", tmp)), torso_h)
    torso = fit(torso, torso_w, torso_h) if abs(torso.width - torso_w) / torso_w > 0.25 else torso
    chunky = by_h(crop_at_hem(keyed("torso_chunky", tmp)), torso_h) if have("torso_chunky") else None
    if chunky is not None and chunky.width > torso.width * 1.3:  # generations that came back with arms: keep the trunk
        cw = int(torso.width * 1.3)
        chunky = chunky.crop(((chunky.width - cw) // 2, 0, (chunky.width + cw) // 2, chunky.height))
    arm = keyed("arm", tmp)
    arm = arm.crop((0, 0, arm.width, int(arm.height * 0.88)))  # some arms come back with a fist; the hand part covers the wrist
    arm = by_h(arm, arm_len)
    if is_split and arm.width > torso_w * 0.27:
        arm = fit(arm, torso_w * 0.27, arm.height)
    leg = by_h(keyed("leg", tmp), leg_len)
    foot = by_h(keyed("foot", tmp), foot_h)
    hands = {k: by_h(keyed(f"hand_{k}", tmp), hand_h) for k in ("open", "fist", "point") if have(f"hand_{k}")}
    if have("smear"):
        smear = by_w(keyed("smear", tmp), arm_len * 2.4)
    else:
        smear = derived_smear(arm, hands.get("fist", hands["open"]), arm_len)
    hw = head.width
    import faces as FX
    ewp = round(hw * ew)

    def eye(k):
        return by_w(keyed(f"eyes_{k}", tmp), ewp) if have(f"eyes_{k}") else FX.eyes(k, ewp, round(ewp * 0.42))

    def brow(k):
        return by_w(keyed(f"brows_{k}", tmp), ewp) if have(f"brows_{k}") else FX.brows(k, ewp, round(ewp * 0.24))

    def mou(k):
        w = round(hw * mw * MOUTH_W.get(k, 1.0))
        return by_w(keyed(f"mouth_{k}", tmp), w) if have(f"mouth_{k}") else FX.mouth(k, w, round(w * 0.62))
    eyes = {k: eye(k) for k in EYES}
    brows = {k: brow(k) for k in BROWS}
    mouths = {k: mou(k) for k in MOUTHS}
    # tintable skin (D297): every skin part becomes a white/grey base; underwear is its own untinted layer
    head, cheeks = head_skin(head)
    brows = {k: greyed(v) for k, v in brows.items()}
    arm, leg, foot, smear = skinify(arm), skinify(leg), skinify(foot), skinify(smear)
    hands = {k: skinify(v) for k, v in hands.items()}
    torso, torso_wear = split_wear(torso, 0.07)
    if chunky is not None:
        chunky, chunky_wear = split_wear(chunky, 0.07)

    tw, th = torso.width, torso.height
    aw, lw = arm.width, leg.width
    # ---------------- bones (y down, root on the ground between the feet)
    hip_y = -(foot_h * 0.8 + leg_len * 0.9)
    bones = [("root", "", 0, 0), ("hips", "root", 0, round(hip_y)), ("torso", "hips", 0, round(-th * 0.25))]
    bones.append(("head", "torso", 0, round(-th * 0.6 + th * 0.16)))
    hpx, hpy = head.width / 2, head.height * 0.95
    for n, fy in (("eyes", ey), ("brows", by), ("mouth", my), ("crown", 0.06), ("face", 0.5)):
        bones.append((n, "head", 0, round(head.height * fy - hpy)))
    sh_y = round(-th * 0.6 + th * 0.14)
    sh_x = round(tw / 2 - aw * (0.55 if not is_split else 0.3))
    hipx = round(tw * 0.22)
    limbs = {}
    for side, sx in (("l", -1), ("r", 1)):
        if is_split:
            bones += [(f"arm_upper_{side}", "torso", sx * sh_x, sh_y),
                      (f"arm_lower_{side}", f"arm_upper_{side}", 0, round(arm_len * 0.5)),
                      (f"hand_{side}", f"arm_lower_{side}", 0, round(arm_len * 0.42)),
                      (f"leg_upper_{side}", "hips", sx * hipx, 0),
                      (f"leg_lower_{side}", f"leg_upper_{side}", 0, round(leg_len * 0.5)),
                      (f"foot_{side}", f"leg_lower_{side}", 0, round(leg_len * 0.40))]
        else:
            bones += [(f"arm_{side}", "torso", sx * sh_x, sh_y),
                      (f"hand_{side}", f"arm_{side}", 0, round(arm_len * 0.9)),
                      (f"leg_{side}", "hips", sx * hipx, 0),
                      (f"foot_{side}", f"leg_{side}", 0, round(leg_len * 0.88))]
    bones.append(("smear_r", "torso", sh_x, sh_y))

    rig_bones = [{"name": n, "parent": p, "pos": [x, y]} for n, p, x, y in bones]
    parts: list[dict] = []

    def add_part(pid: str, bone: str, im: Image.Image, pivot, z: int, sub: str = "parts", tint: str = "skin") -> None:
        save(im, cdir / sub / f"{pid}.png")
        parts.append({"id": pid, "bone": bone, "file": f"{sub}/{pid}.png", "pivot": [round(pivot[0]), round(pivot[1])], "z": z, "tint": tint})

    add_part("head", "head", head, (hpx, hpy), 11)
    add_part("cheeks", "head", cheeks, (hpx, hpy), 12, tint="none")
    limb_pieces = {}  # name -> (image_r, pivot) for outfit fitting

    def limb(kind: str, im: Image.Image, z: int, end_z: int) -> None:
        for side in ("l", "r"):
            src = im if side == "r" else im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
            if is_split:
                seg = arm_len if kind == "arm" else leg_len  # the lower bone sits 0.5 * length below the upper
                up, lo, lpy = split(src, im.height * 0.06 + seg * 0.5)
                add_part(f"{kind}_upper_{side}", f"{kind}_upper_{side}", up, (up.width / 2, im.height * 0.06), z)
                add_part(f"{kind}_lower_{side}", f"{kind}_lower_{side}", lo, (lo.width / 2, lpy), z + 1 if kind == "leg" else z)
            else:
                add_part(f"{kind}_{side}", f"{kind}_{side}", src, (src.width / 2, im.height * 0.06), z)

    limb("leg", leg, 2, 4)
    for side in ("l", "r"):
        f = foot if side == "r" else foot.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        add_part(f"foot_{side}", f"foot_{side}", f, (f.width / 2, f.height * 0.15), 1)
    limb("arm", arm, 7, 9)

    swaps: dict[str, dict] = {}

    def add_slot(slot: str, bone: str, frames: dict[str, Image.Image], anchor: str, z: int, default: str, tint: str = "none") -> None:
        fr, piv = pad_set(frames, anchor)
        files = {}
        for k, im in fr.items():
            save(im, cdir / "swaps" / slot / f"{k}.png")
            files[k] = f"swaps/{slot}/{k}.png"
        swaps[slot] = {"bone": bone, "pivot": piv, "z": z, "tint": tint, "default": default, "frames": files}

    add_slot("eyes", "eyes", eyes, "center", 13, "open")
    add_slot("brows", "brows", brows, "center", 14, "neutral", "hair")
    add_slot("mouth", "mouth", mouths, "center", 13, "closed")
    add_slot("hand_r", "hand_r", hands, "top", 9, "open", "skin")
    add_slot("hand_l", "hand_l", {k: v.transpose(Image.Transpose.FLIP_LEFT_RIGHT) for k, v in hands.items()}, "top", 9, "open", "skin")
    off = Image.new("RGBA", (smear.width, smear.height))
    sw = {"off": off, "on": smear}
    for k, im in sw.items():
        save(im, cdir / "swaps" / "smear_arm_r" / f"{k}.png")
    swaps["smear_arm_r"] = {"bone": "smear_r", "pivot": [round(smear.width * 0.04), smear.height // 2], "z": 20, "tint": "skin",
                            "default": "off", "frames": {k: f"swaps/smear_arm_r/{k}.png" for k in sw}}

    # ---------------- identity swap sets (merged into the rig's slots by HllRigLibrary.base_rig)
    man: dict[str, dict] = {}
    ward: dict[str, dict] = {}  # rig slot -> {"bone", "z", "tint", "frames": {part_id: (image, pivot)}}

    def piece(pid: str, slot: str, suffix: str, bone: str, im: Image.Image, pivot, z: int, tint: str, replaces=None) -> dict:
        if suffix == "__chunky":
            return {}
        rslot = slot if slot in ("body", "body_under", "hair", "headwear") else ("outfit_torso" if suffix == "" else "outfit" + suffix[1:])
        w = ward.setdefault(rslot, {"bone": bone, "z": z, "tint": tint, "frames": {}})
        w["frames"][pid] = (im, (pivot[0], pivot[1]))
        return {}

    # bodies
    man["body_baby"] = {"slot": "body", "pieces": [piece("body_baby", "body", "", "torso", torso, (tw / 2, th * 0.6), 5, "skin", ["torso"])]}
    if chunky is not None:
        man["body_chunky"] = {"slot": "body", "pieces": [piece("body_chunky", "body", "", "torso", chunky, (chunky.width / 2, th * 0.6), 5, "skin", ["torso"])]}
    piece("body_baby", "body_under", "", "torso", torso_wear, (tw / 2, th * 0.6), 6, "none")
    if chunky is not None:
        piece("body_chunky", "body_under", "", "torso", chunky_wear, (chunky.width / 2, th * 0.6), 6, "none")
    # outfits
    gaps = []
    for oid in ("outfit_onesie", "outfit_pajamas"):
        if not all(have(n) for n in (oid, f"{oid}__arm", f"{oid}__leg")):
            gaps.append(oid)
            continue
        pcs = []
        t = fit(keyed(oid, tmp), tw * 1.08, th * 1.04)
        pcs.append(piece(oid, "outfit", "", "torso", t, (t.width / 2, t.height * 0.6), 6, "clothing"))
        sl = fit(keyed(f"{oid}__arm", tmp), aw * 1.3, arm_len * 0.92)
        lg = fit(keyed(f"{oid}__leg", tmp), lw * 1.25, leg_len * 0.98)
        for kind, im, z in (("arm", sl, 8), ("leg", lg, 3)):
            for side in ("l", "r"):
                src = im if side == "r" else im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
                if is_split:
                    full_h = im.height
                    seg = arm_len if kind == "arm" else leg_len
                    up, lo, lpy = split(src, full_h * 0.04 + seg * 0.5)
                    pcs.append(piece(oid, "outfit", f"__{kind}_upper_{side}", f"{kind}_upper_{side}", up, (up.width / 2, full_h * 0.04), z, "clothing"))
                    pcs.append(piece(oid, "outfit", f"__{kind}_lower_{side}", f"{kind}_lower_{side}", lo, (lo.width / 2, lpy), z, "clothing"))
                else:
                    pcs.append(piece(oid, "outfit", f"__{kind}_{side}", f"{kind}_{side}", src, (src.width / 2, im.height * 0.04), z, "clothing"))
        man[oid] = {"slot": "outfit", "pieces": pcs}
    if "outfit_onesie" in man and chunky is not None and have("outfit_onesie__chunky"):
        ch = fit(keyed("outfit_onesie__chunky", tmp), chunky.width * 1.06, th * 1.04)
        man["outfit_onesie"]["pieces_wide"] = [piece("outfit_onesie", "outfit", "__chunky", "torso", ch, (ch.width / 2, ch.height * 0.6), 6, "clothing")]
    # hair
    for hid, wf in (("hair_tuft_1", 0.32), ("hair_tuft_2", 0.92), ("hair_tuft_3", 0.7)):
        if not have(hid):
            gaps.append(hid)
            continue
        h = by_w(keyed(hid, tmp), hw * wf)
        man[hid] = {"slot": "hair", "pieces": [piece(hid, "hair", "", "crown", h, (h.width / 2, h.height * 0.85), 15, "hair")]}
    # headwear
    if have("hat_beanie"):
        b = by_w(keyed("hat_beanie", tmp), hw * 1.1)
        man["hat_beanie"] = {"slot": "headwear", "pieces": [piece("hat_beanie", "headwear", "", "crown", b, (b.width / 2, max(1, b.height - head_h * 0.42)), 16, "none")]}
    if have("hat_bow"):
        bw = by_w(keyed("hat_bow", tmp), hw * 0.55)
        man["hat_bow"] = {"slot": "headwear", "pieces": [piece("hat_bow", "headwear", "", "crown", bw, (bw.width / 2, bw.height * 0.75), 16, "none")]}
    if have("hat_dino"):
        dn, (x0, y0, x1, y1) = hood_hole(keyed("hat_dino", tmp, interior=True))
        s_ = (hw * 0.86) / max(1, x1 - x0)  # the opening frames the face
        dn = dn.resize((round(dn.width * s_), round(dn.height * s_)), Image.Resampling.LANCZOS)
        hx, hy = (x0 + x1) / 2 * s_, (y0 + y1) / 2 * s_
        # pivot relative to the crown bone (the headwear slot bone): the opening centre sits at 0.55 of the head
        man["hat_dino"] = {"slot": "headwear", "pieces": [piece("hat_dino", "headwear", "", "crown", dn, (hx, hy - head.height * (0.55 - 0.06)), 16, "none")]}
    gaps += [h for h in ("hat_beanie", "hat_bow", "hat_dino") if h not in man]
    # one canvas per slot so a single pivot fits every frame; the rig keeps the default frame
    for rslot, w in ward.items():
        fr = w["frames"]
        left = max(p[0] for _, p in fr.values())
        top = max(p[1] for _, p in fr.values())
        right = max(im.width - p[0] for im, p in fr.values())
        bottom = max(im.height - p[1] for im, p in fr.values())
        W, H = int(left + right) + 2, int(top + bottom) + 2
        files = {}
        default = "body_baby" if rslot.startswith("body") else "none"
        for pid, (im, p) in fr.items():
            c = Image.new("RGBA", (W, H))
            c.paste(im, (int(left - p[0]), int(top - p[1])))
            if pid == default:
                save(c, cdir / "swaps" / rslot / f"{pid}.png")
                files[pid] = f"swaps/{rslot}/{pid}.png"
            else:
                save(c, pdir / rslot / f"{pid}.png")
        if default == "none":
            save(Image.new("RGBA", (W, H)), cdir / "swaps" / rslot / "none.png")
            files["none"] = f"swaps/{rslot}/none.png"
        tint = w["tint"]
        swaps[rslot] = {"bone": w["bone"], "pivot": [int(left), int(top)], "z": w["z"], "tint": tint,
                        "default": default, "frames": files}
    anims = A.all_anims(is_split)
    for fid, (e, br, mo) in FACES.items():  # the identity face part plays the face anim of the same id
        anims[fid] = {"fps": 12, "loop": True, "length": 24,
                      "swaps": {"eyes": [[0, e], [20, "blink"], [22, e]], "brows": [[0, br]], "mouth": [[0, mo]]}}
    for an in anims.values():  # a hand pose not drawn for this age falls back to the open hand
        for slot, seq in an.get("swaps", {}).items():
            fr = swaps[slot]["frames"]
            for s in seq:
                if s[1] not in fr:
                    s[1] = swaps[slot]["default"]
    rig = {"version": 1, "id": f"base_{age}", "kind": "baby", "strict": True, "scale": 0.5, "bones": rig_bones, "parts": parts,
           "swaps": swaps, "anims": anims}
    (cdir / "rig.json").write_text(json.dumps(rig, indent=1), encoding="utf-8")
    shutil.rmtree(tmp, ignore_errors=True)
    rest_preview(cdir)
    dressed_preview(cdir, pdir)
    if previews:
        anim_previews(cdir)
    print("gaps", gaps)



SKIN = [(0xff, 0xd9, 0xb8), (0xe8, 0xa8, 0x7c), (0xb5, 0x73, 0x4a), (0x7a, 0x4a, 0x2c)]  # Palette.SKIN


def _mul(im: Image.Image, col) -> Image.Image:
    a = np.asarray(im.convert("RGBA")).astype(np.float32)
    a[..., :3] *= np.array(col, dtype=np.float32) / 255.0
    return Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGBA")


def tint_dir(d: Path, roles: dict) -> None:
    """Multiply every part and swap frame of the rig in `d` by its role colour, as self_modulate does."""
    rig = json.loads((d / "rig.json").read_text(encoding="utf-8"))
    files = [(p["file"], p.get("tint", "none")) for p in rig["parts"]]
    for sw in rig["swaps"].values():
        files += [(f, sw.get("tint", "none")) for f in sw["frames"].values()]
    for f, role in set(files):
        if role in roles:
            _mul(Image.open(d / f), roles[role]).save(d / f)


def _copy(cdir: Path) -> Path:
    d = Path(tempfile.mkdtemp()) / "c"
    shutil.copytree(cdir, d, ignore=shutil.ignore_patterns("previews", "source", "preview*.png"))
    return d


def rest_preview(cdir: Path) -> None:
    import rig_preview
    d = _copy(cdir)
    tint_dir(d, {"skin": SKIN[1]})
    shutil.copy(rig_preview.render(d), cdir / "preview.png")
    shutil.rmtree(d.parent, ignore_errors=True)


def dressed_preview(cdir: Path, pdir: Path) -> None:
    """Rest pose with several looks (swap-set frames merged as the engine does, tinted) to check alignment."""
    import rig_preview
    looks = [{"outfit": "outfit_onesie", "hair": "hair_tuft_1", "face": "face_happy", "c": (120, 200, 255), "h": (224, 160, 48), "s": 0},
             {"outfit": "outfit_pajamas", "hair": "hair_tuft_2", "headwear": "hat_bow", "face": "face_sneaky", "c": (255, 120, 190), "h": (59, 36, 24), "s": 2},
             {"body": "body_chunky", "outfit": "outfit_onesie", "headwear": "hat_dino", "face": "face_scared", "c": (150, 230, 90), "h": (0, 0, 0), "s": 1},
             {"outfit": "outfit_pajamas", "hair": "hair_tuft_3", "face": "face_determined", "c": (180, 120, 255), "h": (192, 80, 42), "s": 3},
             {"body": "body_chunky", "headwear": "hat_beanie", "face": "face_happy", "c": (255, 190, 60), "h": (0, 0, 0), "s": 1}]
    tiles = []
    for look in looks:
        d = _copy(cdir)
        rig = json.loads((d / "rig.json").read_text(encoding="utf-8"))
        for slot, sw in rig["swaps"].items():
            ident = slot.split("_")[0] if slot.startswith(("outfit", "body")) else slot
            pid = look.get(ident)
            src = pdir / slot / f"{pid}.png"
            if pid and src.exists():
                shutil.copy(src, d / "swaps" / slot / f"{pid}.png")
                sw["frames"][pid] = f"swaps/{slot}/{pid}.png"
                sw["default"] = pid
        face = rig["anims"][look["face"]]
        rig["anims"] = {"p": {"fps": 12, "loop": False, "length": 2, "swaps": {k: v[:1] for k, v in face["swaps"].items()}}}
        (d / "rig.json").write_text(json.dumps(rig), encoding="utf-8")
        tint_dir(d, {"skin": SKIN[look["s"]], "clothing": look["c"], "hair": look["h"]})
        tiles.append(Image.open(rig_preview.render(d, "p", 0)).convert("RGBA"))
        shutil.rmtree(d.parent, ignore_errors=True)
    H = max(t.height for t in tiles)
    sheet = Image.new("RGBA", (sum(t.width for t in tiles), H), (40, 30, 60, 255))
    x = 0
    for t in tiles:
        sheet.alpha_composite(t, (x, H - t.height))
        x += t.width
    sheet = by_h(sheet, 700) if sheet.height > 700 else sheet
    sheet.save(cdir / "preview_dressed.png", optimize=True)


def anim_previews(cdir: Path) -> None:
    import rig_preview
    d = _copy(cdir)
    tint_dir(d, {"skin": SKIN[1]})
    rig = json.loads((d / "rig.json").read_text(encoding="utf-8"))
    out = cdir / "previews"
    if out.exists():
        shutil.rmtree(out)
    out.mkdir()
    for name, a in rig["anims"].items():
        frames = []
        for f in range(0, a["length"], 2):
            p = rig_preview.render(d, name, f)
            frames.append(Image.open(p).convert("RGBA"))
            p.unlink()
        H = max(t.height for t in frames)
        W = max(t.width for t in frames)
        sheet = Image.new("RGBA", (W * len(frames), H), (40, 30, 60, 255))
        for i, t in enumerate(frames):
            sheet.alpha_composite(t, (i * W + (W - t.width) // 2, H - t.height))
        sheet = by_h(sheet, 260)
        sheet.save(out / f"{name}.png", optimize=True)
    shutil.rmtree(d.parent, ignore_errors=True)


if __name__ == "__main__":
    build(sys.argv[1], "--previews" in sys.argv)










