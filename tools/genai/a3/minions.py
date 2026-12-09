"""Shared minion rig and part library (A3, D238).

Files: assets/characters/minions/<slot>/<part id>.png, one per HllBossPart in
game/data/bosses/parts/ (slot = body, trait, ability, weak, quirk), plus the shared
limbs in assets/characters/minions/parts/. One rig.json: every slot is a swap slot whose
frames are the part ids, so a generated combination is just five swap choices.

Usage: python minions.py gen | build | combos
"""

from __future__ import annotations

import json
import os
import random
import sys
from pathlib import Path

os.environ.setdefault("HLL_WORKER", "a3")
os.environ.setdefault("HLL_WORKER_CAP_USD", "95")
sys.path.insert(0, str(Path(__file__).resolve().parent))

import common as C  # noqa: E402
from common import K, _anim  # noqa: E402
from PIL import Image  # noqa: E402

RAW = C.RAW_DIR / "minions"
OUT = C.CHARS / "minions"
MASTER = RAW / "master.png"

MASTER_CONCEPT = (
    "a small household-object minion monster: a living grumpy tube sock with a goofy face, short black "
    "rubber-hose cartoon arms with white four-finger gloves and two stubby rubber-hose legs in tiny red sneakers"
)

BODY_RULE = (
    "a chunky squat living-object monster body, roughly as wide as it is tall, front view, with a big smooth "
    "plain blank surface in the upper middle where a separate face sticker will go. ABSOLUTELY NO face, NO eyes, NO button eyes, NO nose, NO mouth, NO arms, NO legs, NO feet: only the object itself. "
    "The object: "
)
BODIES = {
    "body_cereal_box": "a dented cereal box with a torn top flap and a few cereal loops spilling",
    "body_duck": "a fat yellow rubber duck body, round belly, small orange beak on top (beak only, no eyes)",
    "body_lampshade": "a frilly tilted pink lampshade with a dangling pull-chain",
    "body_mop": "a shaggy wet grey mop head bunched into a round blob with the stub of the wooden handle on top",
    "body_pillow": "a squishy rumpled white pillow with a striped pillowcase and corner tufts",
    "body_slipper": "a big fuzzy pink bunny slipper standing on its heel, ears flopped",
    "body_sock": "a lumpy green tube sock with yellow stripes, toe at the top",
    "body_teddy": "a FACELESS patched brown teddy bear torso with stitched seams, torso and head as one round blob with two round ears on top; the face area is a plain smooth tan felt patch with NO eyes, NO buttons, NO nose, NO mouth",
}
TRAIT_RULE = (
    "a ring of surface effects arranged around an EMPTY centre (no character, no object in the middle), "
    "as a decorative overlay that frames a creature: "
)
TRAITS = {
    "trait_crusty": "flaky dried crust chips, crumbs and cracked yellow crust patches",
    "trait_fuzzy": "puffs of fuzz, lint tufts and stray hairs",
    "trait_glittery": "bright sparkles, glitter specks and four-point twinkle stars in pink, cyan and gold",
    "trait_gooey": "dripping lime-green goo drips, slime blobs and a small puddle at the bottom",
    "trait_moldy": "fuzzy blue-green mold spots and little mushroom sprouts",
    "trait_smelly": "wavy green stink lines and a couple of buzzing flies",
    "trait_soggy": "water drips, splashes and small puddle droplets in blue",
    "trait_squeaky": "squeak sound-burst shapes and small bouncing rubber toy bubbles (no text)",
}
ABILITY_RULE = "ONE small held prop or weapon on its own, no hand, no character, drawn upright: "
ABILITIES = {
    "ability_bubble_burp": "a big wobbly soap bubble with a swirly rainbow sheen",
    "ability_crumb_barrage": "a fistful-sized pile of cookie crumbs and a half-eaten cookie",
    "ability_drool_drip": "a dripping glob of clear blue drool on a string",
    "ability_honk_of_doom": "a red rubber bicycle clown horn with a squeeze bulb",
    "ability_lint_lob": "a fluffy grey wad of dryer lint",
    "ability_pillow_smother": "a small fluffy throw pillow",
    "ability_slipper_slap": "a single floppy plaid house slipper",
    "ability_static_shock": "a rubbed purple balloon crackling with tiny blue lightning bolts",
}
WEAK_RULE = "ONE small round game badge icon (a weak-point marker) with a pink glowing rim and burst lines, showing only: "
WEAKS = {
    "weak_binky_blast": "a baby pacifier (binky)",
    "weak_diaper_bomb": "a folded baby diaper with a lit fuse",
    "weak_spit_up_splash": "a splash of white baby spit-up milk",
    "weak_teething_chomp": "a colourful baby teething ring",
}
QUIRK_RULE = (
    "ONE floating cartoon monster FACE only (eyes, brows, mouth and the named accessory) with no head, no skin "
    "shape, no body behind it, the features floating on the green background, wide format: "
)
QUIRKS = {
    "quirk_braggart": "smug half-lidded eyes, one raised eyebrow, a cocky toothy grin, a tiny tilted gold crown above",
    "quirk_bunker": "wary eyes peeking out from under a tiny blanket-fort hood flap, a determined frown",
    "quirk_flitter": "darting excited eyes, a giggling open mouth, two tiny fluttering bug wings beside the face",
    "quirk_glutton": "greedy wide eyes, a huge drooling open mouth with crumbs on the lips",
    "quirk_grump": "angry slanted eyes, a single thick unibrow, a grumpy jutting underbite with one tooth",
    "quirk_hoarder": "shifty sideways eyes, a sly grin, a candy wrapper stuck to one cheek",
    "quirk_slobberer": "dopey happy eyes, a big tongue hanging out with slobber drips",
    "quirk_sneezer": "watery squinting eyes, a red runny nose, a mouth mid-ah-choo",
}
LIMBS = {
    "arm_r": "ONE stubby dark purple noodle arm hanging straight down ending in a chunky lime-green three-finger mitten hand, the shoulder end rounded",
    "leg_r": "ONE short black rubber-hose cartoon leg hanging straight down ending in a tiny red sneaker, the hip end rounded",
}
SLOTS = {"body": BODIES, "trait": TRAITS, "ability": ABILITIES, "weak": WEAKS, "quirk": QUIRKS}
RULES = {"body": BODY_RULE, "trait": TRAIT_RULE, "ability": ABILITY_RULE, "weak": WEAK_RULE, "quirk": QUIRK_RULE}
# canvas (w, h), content box (w, h) and the pivot fraction of each slot's frames
CANVAS = {"body": ((400, 400), (360, 360), (0.5, 1.0)), "trait": ((560, 560), (540, 540), (0.5, 0.5)),
          "ability": ((180, 180), (170, 170), (0.3, 0.8)), "weak": ((96, 96), (92, 92), (0.5, 0.5)),
          "quirk": ((230, 170), (220, 160), (0.5, 0.5))}


def jobs() -> list[tuple]:
    out = []
    for slot, table in SLOTS.items():
        for pid, desc in table.items():
            out.append((f"minions/{pid}", C.part_prompt(RULES[slot] + desc), RAW / f"{pid}.png", [MASTER], C.FLASH))
    for lid, desc in LIMBS.items():
        out.append((f"minions/{lid}", C.part_prompt(desc), RAW / f"{lid}.png", [MASTER], C.FLASH))
    return out


def gen() -> None:
    C.run_parallel([("minions/master", C.master_prompt(MASTER_CONCEPT), MASTER, None, C.PRO)], 1)
    errs = C.run_parallel(jobs(), 6)
    print("errors:", errs)


def _fit(im: Image.Image, canvas, box, pivot) -> Image.Image:
    f = min(box[0] / im.width, box[1] / im.height)
    im = im.resize((max(1, round(im.width * f)), max(1, round(im.height * f))), Image.Resampling.LANCZOS)
    cv = Image.new("RGBA", canvas, (0, 0, 0, 0))
    if pivot == (0.5, 1.0):  # feet on the bottom edge
        x, y = (canvas[0] - im.width) // 2, canvas[1] - im.height
    else:
        x, y = (canvas[0] - im.width) // 2, (canvas[1] - im.height) // 2
    cv.alpha_composite(im, (x, y))
    return cv


def _anchors(body: Image.Image) -> dict:
    """Where limbs and face sit on this body (pixels in its 400x400 canvas)."""
    a = body.getchannel("A")
    bbox = a.getbbox()
    l, t, r, b = bbox
    h = b - t
    arm_y = t + round(h * 0.55)
    row = [x for x in range(body.width) if a.getpixel((x, arm_y)) > 128]
    al, ar = (min(row), max(row)) if row else (l, r)
    hip_y = b - 6
    hrow = [x for x in range(body.width) if a.getpixel((x, hip_y)) > 128]
    hl, hr = (min(hrow), max(hrow)) if hrow else (l, r)
    cx = (l + r) / 2
    return {"arm_l": [al + 6, arm_y], "arm_r": [ar - 6, arm_y], "face": [cx, t + round(h * 0.42)],
            "leg_l": [cx - min(60, (hr - hl) / 4), hip_y], "leg_r": [cx + min(60, (hr - hl) / 4), hip_y],
            "weak": [cx, t + round(h * 0.75)], "top": [cx, t]}


def build() -> dict:
    frames: dict[str, dict[str, str]] = {}
    anchors: dict[str, dict] = {}
    for slot, table in SLOTS.items():
        canvas, box, pivot = CANVAS[slot]
        frames[slot] = {}
        for pid in table:
            im = C._cut(RAW / f"{pid}.png")
            if slot == "trait":  # rings enclose key colour the border fill cannot reach
                import numpy as np
                rgb = np.asarray(Image.open(RAW / f"{pid}.png").convert("RGB")).astype(np.float32)
                k = np.median(rgb[:2].reshape(-1, 3), axis=0)
                cut = RAW / f"{pid}.cut.png"
                a = np.asarray(im).copy()
                full = np.asarray(Image.open(RAW / f"{pid}.png").convert("RGB"))
                # recompute on the uncropped image, then crop to the same box as the cut
                d = np.sqrt(((rgb - k) ** 2).sum(axis=2))
                alpha = np.where(d < 110, 0, 255).astype(np.uint8)
                rgba = np.dstack([full, alpha])
                im = Image.fromarray(rgba, "RGBA")
                im = im.crop(im.getbbox())
                del a, cut
            cv = _fit(im, canvas, box, pivot)
            C._save(cv, OUT / slot / f"{pid}.png")
            frames[slot][pid] = f"{slot}/{pid}.png"
            if slot == "body":
                anchors[pid] = _anchors(cv)
    # shared limbs: arms 150 px, legs 90 px tall; left side mirrored from the right
    limb_info = {}
    for lid, h in (("arm_r", 230), ("leg_r", 120)):
        im = C._cut(RAW / f"{lid}.png")
        im = im.resize((max(1, round(im.width * h / im.height)), h), Image.Resampling.LANCZOS)
        C._save(im, OUT / "parts" / f"{lid}.png")
        mirror = im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        lid_l = lid.replace("_r", "_l")
        C._save(mirror, OUT / "parts" / f"{lid_l}.png")
        limb_info[lid] = limb_info[lid_l] = [round(im.width / 2, 1), 8.0]
    # default bone positions = the median body's anchors, relative to the body bone (body pivot = feet)
    keys = ["arm_l", "arm_r", "face", "leg_l", "leg_r", "weak"]
    med = {}
    for k in keys:
        xs = sorted(a[k][0] for a in anchors.values())
        ys = sorted(a[k][1] for a in anchors.values())
        med[k] = [xs[len(xs) // 2] - 200, ys[len(ys) // 2] - 400]
    rel = {pid: {k: [round(a[k][0] - 200, 1), round(a[k][1] - 400, 1)] for k in keys} for pid, a in anchors.items()}
    bones = [
        {"name": "root", "parent": "", "pos": [0, 0]},
        {"name": "body", "parent": "root", "pos": [0, -60]},
        {"name": "leg_l", "parent": "body", "pos": med["leg_l"]},
        {"name": "leg_r", "parent": "body", "pos": med["leg_r"]},
        {"name": "arm_l", "parent": "body", "pos": med["arm_l"]},
        {"name": "arm_r", "parent": "body", "pos": med["arm_r"]},
        {"name": "hand_r", "parent": "arm_r", "pos": [0, 215]},
        {"name": "face", "parent": "body", "pos": med["face"]},
        {"name": "weak", "parent": "body", "pos": med["weak"]},
        {"name": "trait", "parent": "body", "pos": [0, -180]},
    ]
    parts = [
        {"id": "leg_l", "bone": "leg_l", "file": "parts/leg_l.png", "pivot": limb_info["leg_l"], "z": 0},
        {"id": "leg_r", "bone": "leg_r", "file": "parts/leg_r.png", "pivot": limb_info["leg_r"], "z": 0},
        {"id": "arm_l", "bone": "arm_l", "file": "parts/arm_l.png", "pivot": limb_info["arm_l"], "z": 3},
        {"id": "arm_r", "bone": "arm_r", "file": "parts/arm_r.png", "pivot": limb_info["arm_r"], "z": 5},
    ]
    z = {"trait": -1, "body": 2, "quirk": 6, "weak": 7, "ability": 8}
    bone = {"trait": "trait", "body": "body", "quirk": "face", "weak": "weak", "ability": "hand_r"}
    swaps = {}
    for slot, fr in frames.items():
        canvas, _, pv = CANVAS[slot]
        swaps[slot] = {"bone": bone[slot], "pivot": [canvas[0] * pv[0], canvas[1] * pv[1]], "z": z[slot],
                       "default": next(iter(fr)), "frames": fr}
    # the weak badge only shows when the weak point opens: add a hidden frame
    C._save(Image.new("RGBA", (8, 8)), OUT / "weak" / "closed.png")
    swaps["weak"]["frames"]["closed"] = "weak/closed.png"
    swaps["weak"]["default"] = "closed"
    rig = {"version": 1, "id": "minions", "scale": 0.5, "bones": bones, "parts": parts, "swaps": swaps,
           "anims": minion_anims(), "body_anchors": rel}
    (OUT / "rig.json").write_text(json.dumps(rig, indent=1), encoding="utf-8")
    bad = C.validate(rig, OUT)
    if bad:
        raise SystemExit("; ".join(bad[:10]))
    return rig


def minion_anims() -> dict:
    a = {}
    a["battle_idle"] = _anim(24, {"body": [K(0), K(6, 0, 0, -8, 1.02), K(12, 0, 0, 0), K(18, 0, 0, -8, 1.02), K(24)],
                                   "arm_l": [K(0, 25), K(6, 33), K(12, 25), K(18, 17), K(24, 25)],
                                   "arm_r": [K(0, -25), K(6, -33), K(12, -25), K(18, -17), K(24, -25)],
                                   "face": [K(0), K(12, 0, 0, -3), K(24)], "trait": [K(0), K(12, 4), K(24)]}, loop=True)
    a["telegraph"] = _anim(16, {"body": [K(0), K(2, 0, 12, 6, 0.96), K(6, 0, 16, 8, 0.94), K(10, 0, 12, 6, 0.95), K(14, 0, 16, 8, 0.94), K(16, 0, 16, 8, 0.94)],
                                 "arm_r": [K(0), K(2, -60), K(6, -150), K(16, -150)], "arm_l": [K(0), K(6, 30), K(16, 30)]})
    a["attack"] = _anim(20, {"body": [K(0), K(2, 0, 16, 6, 0.95), K(6, 0, 20, 8, 0.94), K(8, 0, -120, -10, 1.08), K(12, 0, -130, -6, 1.06), K(16, 0, -40), K(20)],
                              "arm_r": [K(0), K(2, -60), K(6, -160), K(8, 70), K(12, 90), K(16, 20), K(20)],
                              "face": [K(0), K(8, 0, -6, 0), K(16, 0)]}, {"weak": [[0, "closed"]]})
    a["hurt"] = _anim(12, {"body": [K(0), K(2, 8, 40, 0, 0.92), K(4, -4, 24, 0, 1.04), K(6, 2, 30, 0), K(9, 0, 8), K(12)],
                            "face": [K(0), K(2, 10, 6, 0), K(8, 0)]})
    a["ko"] = _anim(16, {"body": [K(0), K(2, 6, 20, 0), K(4, 20, 50, 20, 0.96), K(8, 60, 90, 90, 0.9), K(12, 85, 110, 120, 0.88), K(16, 85, 110, 120, 0.88)],
                          "arm_l": [K(0), K(6, 60), K(16, 80)], "arm_r": [K(0), K(6, -60), K(16, -80)]}, {"weak": [[0, "closed"]]})
    a["victory"] = _anim(20, {"body": [K(0), K(2, 0, 0, -40, 1.06), K(6, 0, 0, 0, 0.94), K(8, 0, 0, -40, 1.06), K(12, 0, 0, 0, 0.94), K(16, 0), K(20)],
                               "arm_l": [K(0), K(2, 150), K(12, 150), K(16, 0)], "arm_r": [K(0), K(2, -150), K(12, -150), K(16, 0)]})
    a["weak_open"] = _anim(24, {"body": [K(0), K(4, -4, 6, 6), K(8, 4, -6, 6), K(12, -4, 6, 6), K(16, 4, -6, 6), K(24)],
                                 "face": [K(0), K(6, 10), K(12, -10), K(18, 10), K(24)]}, {"weak": [[0, "weak_binky_blast"]]}, loop=True)
    a["special"] = a["attack"]
    return a


def combos(n: int = 10, seed: int = 7) -> Path:
    """Render n random part combinations with per-body anchors into one sheet."""
    import rig_preview as RP

    rig = json.loads((OUT / "rig.json").read_text(encoding="utf-8"))
    rng = random.Random(seed)
    cells = []
    tmp = OUT / "_combo"
    tmp.mkdir(exist_ok=True)
    for i in range(n):
        r = json.loads(json.dumps(rig))
        pick = {s: rng.choice([k for k in r["swaps"][s]["frames"] if k != "closed"]) for s in SLOTS}
        for s, v in pick.items():
            r["swaps"][s]["default"] = v
        anc = r["body_anchors"][pick["body"]]
        for b in r["bones"]:
            if b["name"] in anc:
                b["pos"] = anc[b["name"]]
        d = tmp / str(i)
        d.mkdir(exist_ok=True)
        r2 = json.loads(json.dumps(r))
        for p in r2["parts"]:
            p["file"] = str(OUT / p["file"])
        for s in r2["swaps"].values():
            s["frames"] = {k: str(OUT / v) for k, v in s["frames"].items()}
        (d / "rig.json").write_text(json.dumps(r2), encoding="utf-8")
        cells.append((RP.render(d, "battle_idle", 0), pick))
    cell = 300
    sh = Image.new("RGBA", (cell * 5, cell * 2), (40, 30, 60, 255))
    for i, (p, _) in enumerate(cells):
        im = Image.open(p)
        im.thumbnail((cell - 8, cell - 8))
        sh.alpha_composite(im, ((i % 5) * cell + 4, (i // 5) * cell + 4))
    out = RAW / "combos.png"
    sh.save(out)
    import shutil
    shutil.rmtree(tmp)
    for _, pick in cells:
        print(pick)
    return out


if __name__ == "__main__":
    step = sys.argv[1]
    if step == "gen":
        gen()
    elif step == "build":
        build()
        print("built minions")
    elif step == "combos":
        print(combos())







