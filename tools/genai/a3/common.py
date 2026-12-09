"""A3 pipeline: generate, cut, lay out and animate boss and minion rigs.

Everything is driven by a spec dict (see specs_bosses.py). Raw generations are cached in
RAW_DIR and never regenerated; processed parts go to assets/characters/<id>/.
Layout is by attachment fractions: a child bone sits at fraction ``at`` of its parent's
image, and the child's own joint is its ``pivot`` fraction. Previews verify the result.
"""

from __future__ import annotations

import json
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import cutout  # noqa: E402
import genai  # noqa: E402
import style  # noqa: E402

REPO = HERE.parents[2]
CHARS = REPO / "assets" / "characters"
RAW_DIR = Path(r"D:\hll-genai\a3\raw")
PRO = "gemini-3-pro-image"
FLASH = "gemini-2.5-flash-image"


# --------------------------------------------------------------------------- generation
def gen(name: str, prompt: str, raw: Path, refs: list[Path] | None = None, model: str = FLASH) -> Path:
    if raw.exists():
        return raw
    raw.parent.mkdir(parents=True, exist_ok=True)
    import random
    import time

    last: Exception | None = None
    for attempt in range(40):
        try:
            return genai.image(prompt, raw, refs=refs, model=model, label=name)
        except genai.GenError as e:
            last = e
            if str(e)[:3] == "429":
                # a throttled call is not billed: give the reservation back, wait, retry
                genai._reserve(model, -genai.PRICE[model], f"refund 429 {name}")
                time.sleep(2 + random.random() * 4)
                continue
            raise
    raise last  # type: ignore[misc]


def run_parallel(jobs: list[tuple], workers: int = 6) -> list[str]:
    errs: list[str] = []

    def one(j: tuple) -> None:
        try:
            gen(*j)
            print("done", j[0], flush=True)
        except genai.BudgetExceeded:
            raise
        except Exception as e:  # noqa: BLE001
            errs.append(f"{j[0]}: {e}")

    with ThreadPoolExecutor(workers) as ex:
        list(ex.map(one, jobs))
    return errs


def master_prompt(concept: str) -> str:
    return (
        f"{style.STYLE}\nDraw ONE full-body villain character for a toddler-themed rhythm battle game: {concept}\n"
        "Spooky-funny: menacing but goofy and lovable, readable silhouette even at 300 pixels tall, "
        "big expressive face, clear separate limbs/appendages, facing left in a 3/4 view, "
        "the whole figure visible and centred with margin, standing pose with a hint of attitude.\n"
        f"{style.KEY_BG}"
    )


def part_prompt(desc: str) -> str:
    return (
        "TASK: draw ONE isolated body part for a cut-out animation rig, NOT the whole character. "
        "The reference image shows the full character only so you can copy its colours, materials, outline and "
        "shading. Do NOT redraw the full character, do NOT draw any other body part, do NOT draw a second copy.\n"
        f"{style.PART_RULES}\nDraw ONLY this one part, alone, centred, filling most of the frame: {desc}\n"
        f"{style.STYLE}\n{style.KEY_BG}"
    )


# --------------------------------------------------------------------------- image helpers
def _cut(raw: Path) -> Image.Image:
    tmp = raw.with_suffix(".cut.png")
    if not tmp.exists():
        cutout.cut(raw, tmp, pad=2)
    return Image.open(tmp).convert("RGBA")


def _save(im: Image.Image, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    im.save(dst, optimize=True)
    if dst.stat().st_size > 900_000:
        a = im.getchannel("A")
        q = im.convert("RGB").quantize(colors=200, method=Image.Quantize.MEDIANCUT).convert("RGB")
        q.putalpha(a)
        q.save(dst, optimize=True)
    assert dst.stat().st_size < 1_048_576, dst
    assert max(im.size) <= 1024, (dst, im.size)


def _blank() -> Image.Image:
    return Image.new("RGBA", (8, 8), (0, 0, 0, 0))


# --------------------------------------------------------------------------- build
def _elements(spec: dict) -> list[dict]:
    """parts and swap slots in one list: {kind,id,bone,parent,at,pivot,z,...}."""
    out = []
    for p in spec["parts"]:
        out.append({"kind": "part", **p})
    for s in spec["swaps"]:
        out.append({"kind": "swap", **s})
    return out


def build(spec: dict, root: Path | None = None) -> dict:
    """Process cached raw images into parts/swaps and write rig.json. Returns the rig dict."""
    cid = spec["id"]
    base = (root or CHARS) / cid
    raw_dir = RAW_DIR / cid
    elems = _elements(spec)
    info: dict[str, dict] = {}  # id -> {w,h,pivot(px)} of the element's default image
    # 1. images
    for e in elems:
        eid = e["id"]
        if e["kind"] == "part":
            if e.get("mirror_of"):
                im = Image.open(base / "parts" / f"{e['mirror_of']}.png").transpose(Image.Transpose.FLIP_LEFT_RIGHT)
                _save(im, base / "parts" / f"{eid}.png")
                sx, sy = spec_pivot(elems, e["mirror_of"])
                info[eid] = {"w": im.width, "h": im.height, "pivot": [round((1 - sx) * im.width, 1), round(sy * im.height, 1)]}
                continue
            im = _cut(raw_dir / f"{eid}.png")
            f = e["h"] / im.height
            im = im.resize((max(1, round(im.width * f)), e["h"]), Image.Resampling.LANCZOS)
            if im.width > 1000:
                im = im.resize((1000, round(im.height * 1000 / im.width)), Image.Resampling.LANCZOS)
            _save(im, base / "parts" / f"{eid}.png")
            info[eid] = {"w": im.width, "h": im.height, "pivot": [round(e["pivot"][0] * im.width, 1), round(e["pivot"][1] * im.height, 1)]}
        else:
            frames = e["frames"]  # name -> desc or None (transparent)
            ref_name = e["default"] if frames[e["default"]] is not None else next(k for k, v in frames.items() if v is not None)
            ref = _cut(raw_dir / f"{eid}_{ref_name}.png")
            f = e["h"] / ref.height
            imgs: dict[str, Image.Image | None] = {}
            for fn, d in frames.items():
                if d is None:
                    imgs[fn] = None
                    continue
                im = _cut(raw_dir / f"{eid}_{fn}.png")
                imgs[fn] = im.resize((max(1, round(im.width * f)), max(1, round(im.height * f))), Image.Resampling.LANCZOS)
            W = max(i.width for i in imgs.values() if i is not None)
            H = max(i.height for i in imgs.values() if i is not None)
            fx, fy = e["pivot"]
            names = {}
            for fn, im in imgs.items():
                cv = Image.new("RGBA", (W, H), (0, 0, 0, 0))
                if im is not None:
                    cv.alpha_composite(im, (round(fx * W - fx * im.width), round(fy * H - fy * im.height)))
                _save(cv, base / "swaps" / eid / f"{fn}.png")
                names[fn] = f"swaps/{eid}/{fn}.png"
            info[eid] = {"w": W, "h": H, "pivot": [round(fx * W, 1), round(fy * H, 1)], "frames": names}
    # 2. bones and placement
    bones = [{"name": "root", "parent": "", "pos": [0, 0]}, {"name": "body", "parent": "root", "pos": [0, -spec["lift"]]}]
    by_id = {e["id"]: e for e in elems}
    for e in elems:
        eid = e["id"]
        if eid == "body":
            continue
        par = e.get("parent", "body")
        if par == "root":
            bones.append({"name": eid, "parent": "root", "pos": list(e["at_px"])})
            continue
        pi = info[par]
        fx, fy = e["at"]
        bones.append({"name": eid, "parent": par, "pos": [round(fx * pi["w"] - pi["pivot"][0], 1), round(fy * pi["h"] - pi["pivot"][1], 1)]})
    parts = []
    swaps = {}
    # parents before children (a part may hang from a swap slot's bone, e.g. tentacles on the head)
    ordered, placed = [], set()
    while len(ordered) < len(bones):
        for b in bones:
            if b["name"] not in placed and (not b["parent"] or b["parent"] in placed):
                ordered.append(b)
                placed.add(b["name"])
    bones = ordered
    for e in elems:
        eid = e["id"]
        if e["kind"] == "part":
            parts.append({"id": eid, "bone": eid, "file": f"parts/{eid}.png", "pivot": info[eid]["pivot"], "z": e["z"]})
        else:
            swaps[eid] = {"bone": eid, "pivot": info[eid]["pivot"], "z": e["z"], "default": e["default"], "frames": info[eid]["frames"]}
    anims = make_anims(spec)
    rig = {"version": 1, "id": cid, "scale": spec.get("scale", 0.5), "bones": bones, "parts": parts, "swaps": swaps, "anims": anims}
    (base / "rig.json").write_text(json.dumps(rig, indent=1), encoding="utf-8")
    problems = validate(rig, base)
    if problems:
        raise SystemExit(f"{cid}: " + "; ".join(problems[:10]))
    return rig


def spec_pivot(elems: list[dict], eid: str) -> tuple[float, float]:
    return next(e for e in elems if e["id"] == eid)["pivot"]


def validate(rig: dict, base: Path) -> list[str]:
    bad = []
    names = {b["name"] for b in rig["bones"]}
    for b in rig["bones"]:
        if b["parent"] and b["parent"] not in names:
            bad.append(f"bone {b['name']} parent")
    for p in rig["parts"]:
        f = base / p["file"]
        if p["bone"] not in names or not f.exists():
            bad.append(f"part {p['id']}")
            continue
        w, h = Image.open(f).size
        if not (0 <= p["pivot"][0] <= w and 0 <= p["pivot"][1] <= h):
            bad.append(f"pivot {p['id']}")
        if f.stat().st_size >= 1_048_576 or w > 1024:
            bad.append(f"size {p['id']}")
    for s, sw in rig["swaps"].items():
        if sw["default"] not in sw["frames"] or sw["bone"] not in names:
            bad.append(f"swap {s}")
        for fn, rel in sw["frames"].items():
            f = base / rel
            if not f.exists() or f.stat().st_size >= 1_048_576:
                bad.append(f"swap file {s}/{fn}")
    for an, a in rig["anims"].items():
        for bn in a["keys"]:
            if bn not in names:
                bad.append(f"anim {an} bone {bn}")
        for sl, seq in a.get("swaps", {}).items():
            if sl not in rig["swaps"]:
                bad.append(f"anim {an} slot {sl}")
                continue
            for _, fn in seq:
                if fn not in rig["swaps"][sl]["frames"]:
                    bad.append(f"anim {an} frame {sl}/{fn}")
        for ks in a["keys"].values():
            for k in ks:
                if k[0] > a["length"]:
                    bad.append(f"anim {an} key past length")
    return bad


# --------------------------------------------------------------------------- animation
def K(f: int, rot: float = 0, dx: float = 0, dy: float = 0, sc: float = 1.0) -> list:
    return [f, rot, [dx, dy], sc]


def _anim(length: int, keys: dict, swaps: dict | None = None, loop: bool = False) -> dict:
    return {"fps": 12, "loop": loop, "length": length, "keys": keys, "swaps": swaps or {}}


def _phase_frames(spec: dict) -> dict:
    return spec["phase_heads"]  # {1: idle frame, 2: ..., 3: ...}


def make_anims(spec: dict) -> dict:
    ph = spec["phase_heads"]
    H = lambda n, d=None: n if n in spec["head_frames"] else (d or ph[1])  # noqa: E731
    head = spec["head_bone"]
    A = spec["arms"]  # list of bone names, [0] primary
    L = spec.get("legs", [])
    arm_a = A[0]
    arm_b = A[1] if len(A) > 1 else A[0]
    leg_a = L[0] if L else arm_a
    extra = spec.get("extra_bones", [])
    sway = spec.get("sway_bones", [])
    anims: dict = {}

    def idle(p: int) -> dict:
        keys = {
            "body": [K(0), K(6, 0, 0, -6, 1.0), K(12, 0, 0, -2), K(18, 0, 0, -8, 1.0), K(24)],
            head: [K(0), K(4, -2, 0, -3), K(12, 0, 0, 0), K(16, 2, 0, -3), K(24)],
        }
        for i, b in enumerate(A + L + extra + sway):
            s = 1 if i % 2 == 0 else -1
            keys[b] = [K(0), K(6, 4 * s), K(12, 0), K(18, -4 * s), K(24)]
        sw = {"head": [[0, ph[p]]], "aura": [[0, spec["aura_for"][p]]]}
        for slot, by_phase in spec.get("phase_swaps", {}).items():
            sw[slot] = [[0, by_phase[p]]]
        return _anim(24, keys, sw, True)

    anims["battle_idle"] = idle(1)
    anims["battle_idle_p2"] = idle(2)
    anims["battle_idle_p3"] = idle(3)
    # telegraph: anticipation held, shaking, angry face
    keys = {"body": [K(0), K(2, 0, 14, 4, 1.0), K(4, 0, 18, 6, 1.04), K(6, 0, 20, 4, 1.05), K(8, 0, 16, 6, 1.05), K(10, 0, 20, 4, 1.06), K(12, 0, 16, 6, 1.06), K(14, 0, 20, 4, 1.07), K(18, 0, 20, 4, 1.07)],
            head: [K(0), K(2, -8, 10, 0), K(8, -10, 12, 2), K(14, -12, 14, 0), K(18, -12, 14, 0)],
            arm_a: [K(0), K(2, -25), K(6, -50), K(12, -60), K(18, -60)],
            arm_b: [K(0), K(2, -15), K(6, -30), K(12, -40), K(18, -40)]}
    anims["telegraph"] = _anim(18, keys, {"head": [[0, H("angry")], [14, H("shout", H("angry"))]]})
    # attacks
    styles = spec["moves"]
    for mid, (sty, *bones) in styles.items():
        if sty == "surge" or any(b not in A + L + extra + sway + [head] for b in bones):
            bones = A[:2] if sty == "surge" else [arm_a]
        anims[f"attack_{mid}"] = attack(sty, bones or [arm_a], spec, H)
    first = next(iter(styles))
    anims["attack"] = json.loads(json.dumps(anims[f"attack_{first}"]))
    # hurt: stepped recoil
    anims["hurt"] = _anim(14, {"body": [K(0), K(2, 4, 40, 6, 0.96), K(4, -3, 26, 0, 1.03), K(6, 2, 34, 4, 0.98), K(8, 0, 14, 0), K(12, 0, 4, 0), K(14)],
                                head: [K(0), K(2, 14, 20, 6), K(6, 8, 14, 0), K(10, 0)]},
                         {"head": [[0, H("hurt")], [10, ph[1]]]})
    # ko: slump down, stay down
    ko_keys = {"body": [K(0), K(2, 4, 30, 0, 1.0), K(4, 10, 50, 10, 1.0), K(6, 24, 80, 40, 0.96), K(8, 42, 110, 90, 0.92), K(10, 62, 130, 150, 0.9), K(12, 72, 140, 190, 0.88), K(14, 74, 140, 200, 0.88), K(16, 74, 140, 200, 0.88)],
               head: [K(0), K(4, 20, 10, 10), K(10, 40, 10, 20), K(16, 44, 10, 24)]}
    for b in A + L + extra + sway:
        ko_keys[b] = [K(0), K(4, 30), K(8, 70), K(12, 80), K(16, 80)]
    anims["ko"] = _anim(16, ko_keys, {"head": [[0, H("hurt")], [6, H("ko")]], "aura": [[0, "none"]], "weak": [[0, "closed"]]})
    # victory: hop and cackle
    vk = {"body": [K(0), K(2, 0, 0, -50, 1.05), K(4, 0, 0, -70, 1.04), K(6, 0, 0, 0, 0.94), K(8, 0, 0, -40, 1.04), K(10, 0, 0, -56), K(12, 0, 0, 0, 0.95), K(14, 0, 0, -30), K(16, 0, 0, 0), K(24)],
          head: [K(0), K(4, -6), K(8, 6), K(12, -6), K(16, 6), K(24)],
          arm_a: [K(0), K(4, 140), K(8, 160), K(12, 140), K(16, 160), K(24, 0)],
          arm_b: [K(0), K(4, 130), K(8, 150), K(12, 130), K(16, 150), K(24, 0)]}
    anims["victory"] = _anim(24, vk, {"head": [[0, H("grin")], [20, ph[1]]]}, False)
    # phase transitions
    for p in (2, 3):
        pk = {"body": [K(0), K(2, 0, 0, 10, 0.94), K(4, 0, 0, 14, 0.92), K(6, 0, 0, -30, 1.12), K(8, 0, 0, -20, 1.14), K(10, 0, 6, -24, 1.16), K(12, 0, -6, -20, 1.16), K(14, 0, 6, -24, 1.16), K(16, 0, -6, -20, 1.14), K(18, 0, 0, -10, 1.08), K(22, 0, 0, 0, 1.0), K(24)],
              head: [K(0), K(4, 10, 0, 6), K(8, -16, 0, -10), K(14, -16, 0, -10), K(22, 0), K(24)]}
        for b in A + L + extra:
            pk[b] = [K(0), K(4, -40 * (1 if b in A[:1] else -1)), K(8, 60), K(16, 60), K(22, 0)]
        psw = {"head": [[0, H("shout", H("angry"))], [10, H("shout", H("angry"))], [20, ph[p]]],
               "aura": [[0, spec["aura_for"][p - 1]], [8, spec["aura_for"][p]]]}
        for slot, by_phase in spec.get("phase_swaps", {}).items():
            psw[slot] = [[0, by_phase[p - 1]], [8, by_phase[p]]]
        anims[f"phase_{p}"] = _anim(24, pk, psw)
    # weak point open: staggered, dizzy wobble, target glowing
    wk = {"body": [K(0), K(2, -3, 10, 6), K(4, 0, 4, 10, 0.98), K(6, 3, -4, 6), K(8, 0, 0, 10, 0.98), K(10, -3, 10, 6), K(12, 0, 4, 10, 0.98), K(14, 3, -4, 6), K(16, 0, 0, 10, 0.98), K(24)],
          head: [K(0), K(4, 10, 6, 6), K(8, -10, 0, 8), K(12, 10, 6, 6), K(16, -10, 0, 8), K(24)]}
    for b in A + L:
        wk[b] = [K(0), K(4, 20), K(8, 6), K(12, 22), K(16, 6), K(24)]
    anims["weak_open"] = _anim(24, wk, {"head": [[0, H("exposed", H("hurt"))]], "weak": [[0, "open"]]}, True)
    return anims


def attack(sty: str, bones: list[str], spec: dict, H) -> dict:
    ph = spec["phase_heads"]
    a = bones[0]
    b = bones[1] if len(bones) > 1 else None
    head = spec["head_bone"]
    sw = {"head": [[0, H("angry")], [8, H("shout", H("angry"))], [18, ph[1]]]}
    L = 24
    if sty == "swing":  # hanging limb: back then forward
        keys = {"body": [K(0), K(2, 0, 20, 2), K(6, 0, 30, 4), K(8, 0, -50, 0, 1.06), K(12, 0, -60, 0, 1.06), K(16, 0, -20), K(20, 0, 0), K(24)],
                a: [K(0), K(2, -30), K(6, -80), K(8, 120), K(12, 130), K(16, 60), K(20, 10), K(24)]}
        if b:
            keys[b] = [K(0), K(6, -30), K(8, 40), K(14, 50), K(20, 0)]
    elif sty == "slam":  # both limbs up, then down hard
        keys = {"body": [K(0), K(2, 0, 10, 4, 1.02), K(6, 0, 14, 10, 1.05), K(8, 0, -30, 50, 0.96), K(10, 0, -34, 54, 0.94), K(12, 0, -20, 20), K(18, 0, 0, 0), K(24)],
                a: [K(0), K(2, -60), K(6, -170), K(8, 20), K(12, 30), K(18, 0), K(24)]}
        keys[b or a] = keys[a] if not b else [K(0), K(2, -50), K(6, -160), K(8, 10), K(12, 20), K(18, 0), K(24)]
    elif sty == "lunge":  # whole body charges
        keys = {"body": [K(0), K(2, 0, 24, 6, 0.96), K(6, 0, 40, 10, 0.94), K(8, 0, -150, -6, 1.1), K(10, 0, -190, -4, 1.12), K(14, 0, -190, 0, 1.12), K(18, 0, -80), K(22, 0, 0), K(24)],
                head: [K(0), K(6, -8, 10, 4), K(8, 6, -20, -4), K(14, 6, -20, -4), K(22, 0)],
                a: [K(0), K(6, -40), K(8, 80), K(14, 80), K(22, 0)]}
    elif sty == "spit":  # head rears back then thrusts, limb recoils
        keys = {"body": [K(0), K(4, 0, 20, 0, 1.0), K(7, 0, 30, 4, 1.02), K(8, 0, -30, 0, 1.04), K(12, 0, -34), K(18, 0, 0), K(24)],
                head: [K(0), K(4, -16, 26, 4), K(7, -22, 36, 8), K(8, 14, -70, -6), K(12, 12, -76, -4), K(18, 0, -10), K(24)],
                a: [K(0), K(4, -20), K(8, 40), K(14, 40), K(20, 0)]}
    elif sty == "lob":  # overhand throw
        keys = {"body": [K(0), K(4, 0, 16, 2), K(6, 0, 24, 4), K(8, 0, -30, 2, 1.04), K(12, 0, -36), K(18, 0, 0), K(24)],
                a: [K(0), K(2, -60), K(6, -160), K(8, 70), K(10, 90), K(14, 80), K(20, 10), K(24)],
                head: [K(0), K(6, -10, 8), K(8, 8, -14), K(14, 6, -10), K(20, 0)]}
        if b:
            keys[b] = [K(0), K(6, -40), K(8, 30), K(14, 30), K(20, 0)]
    elif sty == "kick":
        keys = {"body": [K(0), K(2, 0, 14, 0), K(6, 0, 20, 0), K(8, 0, -60, -10, 1.04), K(12, 0, -70, -10), K(18, 0, -20), K(24)],
                a: [K(0), K(2, -40), K(6, -80), K(8, 80), K(12, 90), K(18, 20), K(24)]}
    elif sty == "spin":
        keys = {"body": [K(0), K(2, -14, 14, 4, 0.96), K(4, -28, 20, 6, 0.95), K(6, 60, -20, -10, 1.04), K(8, 180, -60, -20, 1.08), K(10, 270, -100, -20, 1.1), K(12, 360, -140, -10, 1.1), K(14, 540, -100, -10, 1.1), K(16, 630, -40, -4, 1.06), K(18, 720, 0, 0, 1.02), K(20, 720, 0, 0), K(24, 720)],
                a: [K(0), K(6, 70), K(18, 70), K(22, 0)]}
        keys["body"] = [[f, r % 360 if f >= 20 else r, o, s] for f, r, o, s in keys["body"]]
        keys["body"][-1][1] = 0
        keys["body"][-2][1] = 0
        keys["body"][-3][1] = 0
    elif sty == "surge":  # whole-room attack: swell, shake, release
        keys = {"body": [K(0), K(2, 0, 0, 6, 0.96), K(4, 0, 0, 10, 0.94), K(6, 0, 8, -20, 1.2), K(8, 0, -8, -20, 1.24), K(10, 0, 8, -20, 1.26), K(12, 0, -8, -20, 1.26), K(14, 0, 8, -20, 1.28), K(16, 0, -90, -10, 1.3), K(18, 0, -90, -8, 1.3), K(22, 0, -20, 0, 1.08), K(26, 0), K(28)],
                head: [K(0), K(4, 10, 0, 10), K(6, -14, 0, -16), K(16, 8, -30, -10), K(24, 0)],
                a: [K(0), K(4, -80), K(8, -150), K(16, 40), K(24, 0)]}
        if b:
            keys[b] = [K(0), K(4, -70), K(8, -140), K(16, 40), K(24, 0)]
        for ex in spec.get("extra_bones", []):
            keys[ex] = [K(0), K(4, -30), K(8, 40), K(12, -40), K(16, 60), K(24, 0)]
        L = 28
        sw = {"head": [[0, H("angry")], [6, H("shout", H("angry"))], [24, ph[1]]], "aura": [[0, "none"], [6, spec["aura_for"][3]], [24, "none"]]}
        return _anim(L, keys, sw)
    else:
        raise ValueError(sty)
    return _anim(L, keys, sw)


