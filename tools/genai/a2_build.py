"""Worker A2 pipeline: grown-ups and animals (D220-D229).

python tools/genai/a2_build.py gen <char|all>      # generate raw images (paid, resumable)
python tools/genai/a2_build.py rig <char|all>      # cut, scale, write parts/swaps/rig.json/preview
python tools/genai/a2_build.py sheet <char>        # contact sheet of raw images for review
Raw generations live in D:\\hll-genai\\a2\\<char>\\raw (outside the repo); only processed art ships.
A raw file that exists is never regenerated; delete it (reject) to regenerate.
"""

from __future__ import annotations

import json
import math
import os
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageOps

sys.path.insert(0, str(Path(__file__).parent))
import genai  # noqa: E402
from a2_specs import DOG, HUMANS, NARRATOR  # noqa: E402
from cutout import cut  # noqa: E402
from style import KEY_BG, PART_RULES, STYLE  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
CHARS = REPO / "assets" / "characters"
PORTRAITS = CHARS / "portraits" / "grownups"
RAW = Path(r"D:\hll-genai\a2")
STYLE_REF = Path(r"D:\hll-genai\pilot\baby_master_pro.png")
PRO = "gemini-3-pro-image"
FLASH = "gemini-2.5-flash-image"
SEM = threading.Semaphore(int(os.environ.get("A2_PAR", "4")))
LOG_LOCK = threading.Lock()
FLASH_LOCS = ["us-east1", "us-east4", "us-west1", "us-west4", "europe-west1", "europe-west4", "europe-north1", "europe-southwest1"]
_rr = [0]


def log(*a: object) -> None:
    with LOG_LOCK:
        print(*a, flush=True)
        RAW.mkdir(parents=True, exist_ok=True)
        with (RAW / "log.txt").open("a", encoding="utf-8") as f:
            f.write(time.strftime("%H:%M:%S ") + " ".join(str(x) for x in a) + "\n")


# ---------------------------------------------------------------- generation

def image_any(prompt: str, out: Path, refs: list[Path], model: str, aspect: str, label: str) -> Path:
    """genai.image, but flash calls rotate over regional endpoints (D229): us-central1 and
    global flash quota are exhausted by the parallel workers, and each region has its own
    quota pool. Same model, same price, same ledger reservation through genai._paid_call."""
    import base64
    import json as _json
    parts = [{"inlineData": {"mimeType": "image/png", "data": base64.b64encode(r.read_bytes()).decode()}} for r in refs]
    parts.append({"text": prompt})
    body = {"contents": [{"role": "user", "parts": parts}],
            "generationConfig": {"responseModalities": ["IMAGE"], "imageConfig": {"aspectRatio": aspect}}}
    import requests
    usd = genai.PRICE[model]
    data: dict = {}
    for attempt in range(12 if "3-pro" in model else 40):
        with LOG_LOCK:
            _rr[0] += 1
            n = _rr[0]
        # rotate projects (art/main 9477b97: same credit-backed billing account) and regions
        proj = genai.PROJECTS[(n // 2) % len(genai.PROJECTS)] if "3-pro" in model else genai.PROJECTS[n % len(genai.PROJECTS)]
        if "3-pro" in model:
            base = f"https://aiplatform.googleapis.com/v1/projects/{proj}/locations/global/publishers/google/models"
        else:
            loc = FLASH_LOCS[(n // len(genai.PROJECTS)) % len(FLASH_LOCS)]
            base = f"https://{loc}-aiplatform.googleapis.com/v1/projects/{proj}/locations/{loc}/publishers/google/models"
        genai._reserve(model, usd, label)
        hdr = genai._headers()
        hdr["x-goog-user-project"] = proj
        try:
            r = requests.post(f"{base}/{model}:generateContent", headers=hdr, json=body, timeout=240)
        except requests.RequestException as e:
            genai._reserve(model, -usd, f"refund neterr {label}")
            time.sleep(5)
            last = str(e)
            continue
        if r.status_code == 200:
            data = dict(r.json())
            break
        last = f"{r.status_code} {r.text[:200]}"
        if r.status_code in (429, 500, 503, 504, 400, 403, 404):
            # not billed: give the reservation back, rotate to the next region quickly
            genai._reserve(model, -usd, f"refund {r.status_code} {label}")
            if r.status_code in (400, 403):
                raise genai.GenError(last)
            time.sleep(2 if "3-pro" not in model else 10)
            continue
        raise genai.GenError(last)
    else:
        raise genai.GenError(f"gave up: {last}")
    for cand in data.get("candidates", []):
        for part in cand.get("content", {}).get("parts", []):
            inline = part.get("inlineData")
            if inline and inline.get("data"):
                out.parent.mkdir(parents=True, exist_ok=True)
                out.write_bytes(base64.b64decode(inline["data"]))
                return out
    raise genai.GenError(f"no image returned: {_json.dumps(data)[:300]}")


def gen(out: Path, prompt: str, refs: list[Path], model: str = FLASH, aspect: str = "1:1") -> Path | None:
    if out.exists():
        return out
    with SEM:
        label = f"a2 {out.parent.parent.name}/{out.name}"
        for attempt in range(6):
            try:
                image_any(prompt, out, refs, model, aspect, label)
                log("gen", out.parent.parent.name, out.name)
                return out
            except genai.BudgetExceeded:
                raise
            except Exception as e:  # noqa: BLE001
                msg = str(e)
                log("ERR", out, msg[:120].replace("\n", " "))
                if msg.startswith("429"):
                    # Resource exhausted is not billed: give the reservation back (D229).
                    genai._reserve(model, -genai.PRICE[model], f"refund 429 {label}")
                    time.sleep(30 + 30 * attempt)
                elif model == PRO and "gave up" in msg:
                    # Pro quota exhausted by the parallel workers: draw the master with flash (D227).
                    log("PRO->FLASH", out)
                    model = FLASH
                elif "spend.lock" in msg or "gave up" in msg:
                    time.sleep(3 + 5 * attempt)  # ledger lock race between threads, or quota: retry
                elif attempt >= 1:
                    break
    return None


HUMAN_PARTS = {
    "torso": "the TORSO only: chest and belly with the clothing, from a short neck stub at the top down to the waist. "
    "NO head, NO arms (only rounded shoulder sockets), NO legs. Front view, symmetrical",
    "hips": "the HIPS / PELVIS only: the waistband and the top part of the trousers or skirt down to the very top of the thighs, "
    "front view, NO torso, NO legs",
    "arm_upper": "the UPPER ARM only: a short sleeve-covered tube from shoulder to elbow, hanging straight down vertically, a rounded cap at "
    "each end. It STOPS AT THE ELBOW: absolutely NO forearm, NO wrist, NO hand, NO fingers",
    "arm_lower": "the FOREARM only: a sleeve-covered (or bare skin) tube from elbow to wrist, hanging straight down vertically, a rounded "
    "cap at the top, ending in a clean cuff at the wrist. Absolutely NO hand and NO fingers: the hand is a separate part",
    "leg_upper": "the THIGH only (hip to knee, with the trouser or skirt cloth), vertical, a rounded cap at each end, NO shin, NO foot",
    "leg_lower": "the SHIN / CALF only (knee to ankle, with trouser cloth or sock), vertical, a rounded cap at each end, NO foot",
    "foot": "ONE FOOT only with its shoe or slipper, seen from the front three-quarters, toes pointing to the right, a short ankle stub on top",
    "hand_open": "ONE HAND only, open and relaxed, fingers pointing down, a short wrist stub on top, cartoon four-finger hand",
    "hand_fist": "ONE HAND only, clenched into a fist, knuckles facing the viewer, short wrist stub on top, cartoon hand",
    "hand_point": "ONE HAND only, the index finger pointing down, other fingers curled, short wrist stub on top, cartoon hand",
    "hand_grab": "ONE HAND only, fingers spread wide like a grabbing claw reaching down, short wrist stub on top, cartoon hand",
    "smear_arm": "a single Spider-Verse style SMEAR FRAME of this character's arm swinging very fast: one long stretched curved "
    "motion smear of the sleeve colour ending in several ghosted fingers, horizontal, bold and graphic",
}
PARENT_PARTS = {
    "hand_flashlight": "ONE HAND only, gripping a chunky yellow plastic flashlight that points down, light OFF, short wrist stub on top",
}
EYES = {
    "open": "open, looking straight ahead, normal",
    "half": "sleepy, heavy lids half closed",
    "closed": "closed, two curved eyelid lines with lashes",
    "narrow": "narrowed into a suspicious squint",
    "wide": "wide open in shock with tiny pupils",
}
BROWS = {
    "neutral": "relaxed and level",
    "raised": "both raised high in surprise",
    "angry": "slanted down toward the middle, angry",
    "worried": "tilted up toward the middle, worried",
}
MOUTHS = {
    "closed": "closed in a flat neutral line",
    "open": "open mid-word, medium",
    "o": "rounded into a small O shape",
    "wide": "wide open shouting, teeth and tongue visible",
    "smile": "a big closed happy smile",
    "frown": "a grumpy downturned frown",
}
PARENT_MOUTHS = {"yawn": "stretched into a huge sleepy yawn"}


def _human_prompt(name: str, what: str, tint: bool, part: str) -> str:
    grey = ""
    if tint and part in ("torso", "hips", "arm_upper", "arm_lower", "leg_upper", "leg_lower", "smear_arm"):
        grey = (" Draw the CLOTHING in neutral light grey and white tones (around #e0e0e0) with the same dark ink outline and a "
                "single grey cel-shadow tone, so the engine can colour-tint it later; any visible skin keeps its normal colour.")
    return f"{STYLE}\n{KEY_BG}\n{PART_RULES}\nThe reference image shows {name}. Draw ONLY {what} of this exact character, same proportions and style.{grey}"


def _face_prompt(name: str, what: str) -> str:
    return (f"{STYLE}\n{KEY_BG}\nThe reference image shows {name}. Draw ONLY {what} of this exact character, as a separate "
            "cut-out face part for a 2D rig: nothing else, no head, no skin patch around it, no nose, centred, large, "
            "front view, same ink outline as the reference.")


def gen_human(cid: str) -> None:
    sp = HUMANS[cid]
    raw = RAW / cid / "raw"
    name = sp["desc"].split(",")[0]
    master = gen(raw / "master.png", f"{STYLE}\n{KEY_BG}\nCharacter design master: ONE full-body character. {sp['desc']} "
                 "Standing straight and facing the viewer in a relaxed A-pose, arms hanging slightly away from the body and legs "
                 "slightly apart so every limb is clearly separated, whole body visible from head to toe with margin. "
                 "Match the art style of the reference image exactly (it is a baby from the same game).",
                 [STYLE_REF], PRO, "3:4")
    if master is None:
        return
    jobs: list[tuple[Path, str, list[Path], str]] = []
    if sp["tint"]:
        head = ("the BALD HEAD with NO hair at all on it (ears and nose included, any moustache or beard removed) and a completely "
                "BLANK face: no eyes, no eyebrows, no mouth, just smooth skin; a short rounded neck stub at the bottom")
        jobs.append((raw / "hair.png", f"{STYLE}\n{KEY_BG}\nThe reference image shows {name}. Draw ONLY the HAIR of this character: "
                     f"{sp['hair']}, as one separate cut-out part with no head and no face, front view. Draw it in neutral light "
                     "grey (around #d9d9d9) with the same dark ink outline and one grey cel-shadow tone so the engine can colour-tint it.",
                     [master], FLASH))
    else:
        head = ("the HEAD (hair, ears and nose included) with a completely BLANK face: no eyes, no eyebrows, no mouth, just smooth "
                "skin where they go; a short rounded neck stub at the bottom")
    jobs.append((raw / "head.png", _human_prompt(name, head, sp["tint"], "head"), [master], FLASH))
    if sp.get("beard"):
        jobs.append((raw / "beard.png", f"{STYLE}\n{KEY_BG}\nThe reference image shows {name}. Draw ONLY the BEARD of this character: {sp['beard']}, as one separate cut-out part with no head, front view. Draw it in neutral light grey (around #d9d9d9) with the same dark ink outline and one grey cel-shadow tone so the engine can colour-tint it.", [master], FLASH))
    parts = dict(HUMAN_PARTS)
    if "parent" in sp["extra"]:
        parts.update(PARENT_PARTS)
    for p, what in parts.items():
        jobs.append((raw / f"{p}.png", _human_prompt(name, what, sp["tint"], p), [master], FLASH))
    for k, v in EYES.items():
        jobs.append((raw / f"eyes_{k}.png", _face_prompt(name, f"the PAIR OF EYES (both eyes together, with their eyelids, lashes "
                     f"and any eye bags, same eye shape, size and iris colour as the reference), {v}"), [master], FLASH))
    for k, v in BROWS.items():
        jobs.append((raw / f"brows_{k}.png", _face_prompt(name, f"the TWO EYEBROWS, {v}"), [master], FLASH))
    mouths = dict(MOUTHS)
    if "parent" in sp["extra"]:
        mouths.update(PARENT_MOUTHS)
    for k, v in mouths.items():
        jobs.append((raw / f"mouth_{k}.png", _face_prompt(name, f"the MOUTH, {v}"), [master], FLASH))
    with ThreadPoolExecutor(8) as ex:
        list(ex.map(lambda j: gen(*j), jobs))


DOG_PARTS = {
    "body": "the BODY only (chest, belly, back and rump with the collar), side view facing right, NO head, NO legs (rounded leg sockets), NO tail",
    "leg_front": "ONE FRONT LEG only with its paw, side view, vertical, rounded cap at the top, paw pointing right",
    "leg_back": "ONE BACK LEG only with its paw, side view, vertical, rounded cap at the top, paw pointing right",
    "tail": "the TAIL only, pointing up and curving, rounded base cap at the bottom",
    "ear": "ONE floppy EAR only, hanging down, rounded cap at the top",
}
DOG_HEADS = {
    "neutral": "calm, mouth closed, eye open, looking ahead",
    "happy": "panting happily with the tongue hanging out, eye squeezed in joy",
    "bark": "barking loudly, mouth wide open, teeth showing",
    "sniff": "sniffing hard, nose wrinkled, eye closed in concentration, muzzle tilted down",
    "sleep": "asleep, eye closed, mouth closed, peaceful",
    "sad": "sad puppy eyes looking up, mouth closed, tiny frown",
}


def gen_dog() -> None:
    raw = RAW / DOG["id"] / "raw"
    master = gen(raw / "master.png", f"{STYLE}\n{KEY_BG}\nCharacter design master: {DOG['desc']} Whole dog visible with margin, legs clearly "
                 "separated. Match the art style of the reference image exactly (a baby from the same game).", [STYLE_REF], PRO, "4:3")
    if master is None:
        return
    jobs = []
    for p, what in DOG_PARTS.items():
        jobs.append((raw / f"{p}.png", f"{STYLE}\n{KEY_BG}\n{PART_RULES}\nThe reference image shows Biscuit the dog. Draw ONLY {what} of this exact dog.", [master], FLASH))
    for k, v in DOG_HEADS.items():
        jobs.append((raw / f"head_{k}.png", f"{STYLE}\n{KEY_BG}\nThe reference image shows Biscuit the dog. Draw ONLY the HEAD of this exact dog "
                     f"(with both ears and a short neck stub at the lower left), side view facing right, {v}. One separate cut-out part, no body.",
                     [master], FLASH))
    with ThreadPoolExecutor(8) as ex:
        list(ex.map(lambda j: gen(*j), jobs))


def gen_narrator() -> None:
    raw = RAW / NARRATOR["id"] / "raw"
    master = gen(raw / "master.png", f"{STYLE}\n{KEY_BG}\nDialogue portrait master: {NARRATOR['desc']} Expression: "
                 f"{NARRATOR['emotions']['neutral']}. Match the art style of the reference image exactly (a baby from the same game).",
                 [STYLE_REF], PRO, "1:1")
    if master is None:
        return
    jobs = []
    for k, v in NARRATOR["emotions"].items():
        if k == "neutral":
            continue
        jobs.append((raw / f"emo_{k}.png", f"{STYLE}\n{KEY_BG}\nRedraw this exact dialogue portrait of the narrator owl, same character, "
                     f"same framing, same outfit and colours, but with this expression: {v}.", [master], FLASH))
    with ThreadPoolExecutor(6) as ex:
        list(ex.map(lambda j: gen(*j), jobs))


# ---------------------------------------------------------------- processing

def fix_png(path: Path) -> None:
    """Keep every shipped PNG under 1 MiB: quantize (alpha kept) when needed."""
    if path.stat().st_size < 1_000_000:
        return
    im = Image.open(path).convert("RGBA")
    q = im.quantize(colors=256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
    q.save(path, optimize=True)
    if path.stat().st_size >= 1_000_000:
        im.thumbnail((int(im.width * 0.8), int(im.height * 0.8)))
        im.quantize(colors=256, method=Image.Quantize.FASTOCTREE).save(path, optimize=True)


# When a part could not be generated in time (quota), it is derived from a drawn sibling (D228).
FALLBACK = {
    "leg_lower": ["leg_upper"], "leg_upper": ["leg_lower"], "arm_lower": ["arm_upper"], "arm_upper": ["arm_lower"],
    "hips": ["torso"],
    "eyes_wide": ["eyes_open"], "eyes_narrow": ["eyes_half"], "eyes_half": ["eyes_narrow", "eyes_open"],
    "eyes_closed": ["eyes_half"], "eyes_open": ["eyes_half", "eyes_wide"],
    "brows_neutral": ["brows_raised", "brows_worried"], "brows_raised": ["brows_neutral"], "brows_worried": ["brows_neutral", "brows_raised"],
    "brows_angry": ["brows_neutral", "brows_raised"],
    "mouth_smile": ["mouth_closed", "mouth_frown", "mouth_o"], "mouth_yawn": ["mouth_wide", "mouth_open"], "mouth_wide": ["mouth_open", "mouth_o", "mouth_closed"], "mouth_open": ["mouth_wide", "mouth_o"],
    "mouth_o": ["mouth_open", "mouth_closed"], "mouth_frown": ["mouth_closed", "mouth_smile", "mouth_o"], "mouth_closed": ["mouth_frown", "mouth_smile"],
    "hand_point": ["hand_open"], "hand_grab": ["hand_open"], "hand_fist": ["hand_grab", "hand_open"], "hand_open": ["hand_grab", "hand_fist"],
    "head_sad": ["head_sleep", "head_neutral"], "head_neutral": ["head_happy"], "head_sniff": ["head_neutral"],
}
# transform applied to the derived art so it still reads as the intended frame
DERIVE = {"eyes_wide": ("scale", 1.0, 1.25), "eyes_narrow": ("scale", 1.0, 0.6), "eyes_closed": ("scale", 1.0, 0.35),
          "brows_angry": ("tilt", 14), "brows_worried": ("tilt", -14), "brows_raised": ("lift", 0),
          "mouth_smile": ("flip_v",), "mouth_frown": ("flip_v",), "mouth_yawn": ("scale", 0.9, 1.3)}
DERIVED: list[str] = []


def resolve(src: Path) -> tuple[Path, str | None]:
    if src.exists():
        return src, None
    for alt in FALLBACK.get(src.stem, []):
        p = src.with_name(alt + ".png")
        if p.exists():
            DERIVED.append(f"{src.parent.parent.name}/{src.stem}<-{alt}")
            return p, src.stem
    raise FileNotFoundError(src)


def derive(im: Image.Image, stem: str | None) -> Image.Image:
    t = DERIVE.get(stem or "")
    if not t:
        return im
    if t[0] == "scale":
        return im.resize((max(2, int(im.width * t[1])), max(2, int(im.height * t[2]))), Image.Resampling.LANCZOS)
    if t[0] == "flip_v":
        return ImageOps.flip(im)
    if t[0] == "tilt":
        w = im.width // 2
        l = im.crop((0, 0, w, im.height)).rotate(-t[1], expand=True, resample=Image.Resampling.BICUBIC)
        r = im.crop((w, 0, im.width, im.height)).rotate(t[1], expand=True, resample=Image.Resampling.BICUBIC)
        c = Image.new("RGBA", (l.width + r.width, max(l.height, r.height)))
        c.alpha_composite(l, (0, 0))
        c.alpha_composite(r, (l.width, 0))
        return c
    return im


def cut_scaled(src: Path, dst: Path, height: float | None = None, width: float | None = None, mirror: bool = False) -> Image.Image:
    src, stem = resolve(src)
    cut(src, dst)
    if stem:
        derive(Image.open(dst).convert("RGBA"), stem).save(dst)
    im = Image.open(dst).convert("RGBA")
    if height:
        f = height / im.height
    elif width:
        f = width / im.width
    else:
        f = 1.0
    if max(im.width, im.height) * f > 1024:
        f = 1024 / max(im.width, im.height)
    im = im.resize((max(2, round(im.width * f)), max(2, round(im.height * f))), Image.Resampling.LANCZOS)
    if mirror:
        im = ImageOps.mirror(im)
    im.save(dst, optimize=True)
    fix_png(dst)
    return im


def tinted_preview(im: Image.Image, rgb: tuple[int, int, int]) -> Image.Image:
    a = np.asarray(im).astype(np.float32)
    a[..., :3] *= np.array(rgb, np.float32) / 255.0
    return Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGBA")


TEMPLATES = {
    # pixel sizes in the part PNGs; rig scale maps them to the world
    "adult": dict(head_w=330, torso_h=400, hips_h=150, au=220, al=210, hand=120, lu=250, ll=240, foot=170, scale=0.5),
    "slim": dict(head_w=300, torso_h=420, hips_h=150, au=240, al=230, hand=115, lu=285, ll=275, foot=160, scale=0.5),
    "round": dict(head_w=350, torso_h=420, hips_h=160, au=200, al=190, hand=125, lu=200, ll=190, foot=170, scale=0.5),
    "elder": dict(head_w=330, torso_h=330, hips_h=130, au=180, al=170, hand=110, lu=170, ll=160, foot=150, scale=0.5),
    "elder_round": dict(head_w=340, torso_h=320, hips_h=130, au=170, al=160, hand=110, lu=150, ll=145, foot=150, scale=0.5),
    "giant": dict(head_w=470, torso_h=520, hips_h=180, au=300, al=290, hand=150, lu=360, ll=350, foot=210, scale=0.7),
    "giant_wide": dict(head_w=450, torso_h=520, hips_h=200, au=290, al=280, hand=160, lu=330, ll=320, foot=220, scale=0.7),
}


def cap(im: Image.Image) -> int:
    return int(min(im.width * 0.45, im.height * 0.18))


def face_box(head: Image.Image) -> tuple[int, int, int, int]:
    """Find the blank skin area of a head: flood from the lower centre by colour."""
    a = np.asarray(head).astype(np.float32)
    h, w = a.shape[:2]
    sy, sx = int(h * 0.6), int(w * 0.5)
    patch = a[sy - 5:sy + 5, sx - 5:sx + 5, :3].reshape(-1, 3)
    k = np.median(patch, axis=0)
    d = np.sqrt(((a[..., :3] - k) ** 2).sum(axis=2))
    m = (d < 38) & (a[..., 3] > 200)
    from collections import deque
    seen = np.zeros_like(m)
    q = deque([(sy, sx)])
    while q:
        y, x = q.popleft()
        if y < 0 or x < 0 or y >= h or x >= w or seen[y, x] or not m[y, x]:
            continue
        seen[y, x] = True
        q.extend(((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)))
    ys, xs = np.nonzero(seen)
    if len(xs) < (w * h) * 0.08:
        return (int(w * 0.18), int(h * 0.35), int(w * 0.82), int(h * 0.9))
    return int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())


def K(f: int, r: float = 0, dx: float = 0, dy: float = 0, s: float = 1.0) -> list:
    return [f, round(r, 1), [round(dx, 1), round(dy, 1)], s]


def human_anims(parent: bool, battle: bool, L: dict) -> dict:
    up = L["leg"] * 0.12
    A: dict = {}

    def anim(name: str, length: int, keys: dict, swaps: dict | None = None, loop: bool = True, events: list | None = None) -> None:
        a = {"fps": 12, "loop": loop, "length": length, "keys": keys, "swaps": swaps or {}}
        if events:
            a["events"] = events
        A[name] = a

    anim("idle", 24, {
        "torso": [K(0), K(12, 0, 0, -4)], "head": [K(0, 0), K(8, 2), K(16, -1)],
        "arm_upper_l": [K(0, 3), K(12, 5)], "arm_upper_r": [K(0, -3), K(12, -5)], "hips": [K(0), K(12, 0, 0, 2)],
    }, {"eyes": [[0, "open"], [20, "closed"], [22, "open"]], "mouth": [[0, "closed"]], "brows": [[0, "neutral"]]})
    walk = {"hips": [], "leg_upper_l": [], "leg_upper_r": [], "leg_lower_l": [], "leg_lower_r": [], "arm_upper_l": [], "arm_upper_r": [], "torso": [], "head": []}
    for i, f in enumerate(range(0, 16, 2)):
        ph = math.sin(i / 8 * 2 * math.pi)
        walk["leg_upper_l"].append(K(f, 18 * ph))
        walk["leg_upper_r"].append(K(f, -18 * ph))
        walk["leg_lower_l"].append(K(f, -12 * max(0, -ph)))
        walk["leg_lower_r"].append(K(f, 12 * max(0, ph)))
        walk["arm_upper_l"].append(K(f, -14 * ph + 4))
        walk["arm_upper_r"].append(K(f, 14 * ph - 4))
        walk["hips"].append(K(f, 0, 0, -abs(ph) * up * 0.5))
        walk["torso"].append(K(f, 2 * ph))
        walk["head"].append(K(f, -2 * ph))
    anim("walk", 16, walk, {"eyes": [[0, "open"]], "mouth": [[0, "closed"]]})
    anim("interact", 16, {
        "arm_upper_r": [K(0, -10), K(2, -40), K(4, -75), K(12, -60)], "arm_lower_r": [K(0), K(4, -25)],
        "torso": [K(0), K(2, -3, 0, 2), K(4, 4)], "head": [K(0), K(4, 6)],
    }, {"hand_r": [[0, "open"], [4, "point"], [14, "open"]], "mouth": [[0, "closed"], [4, "open"], [8, "smile"]], "brows": [[0, "raised"]]}, False)
    sneak = {"hips": [], "torso": [], "head": [], "leg_upper_l": [], "leg_upper_r": [], "leg_lower_l": [], "leg_lower_r": [], "arm_upper_l": [], "arm_upper_r": [], "arm_lower_l": [], "arm_lower_r": []}
    for i, f in enumerate(range(0, 24, 3)):
        ph = math.sin(i / 8 * 2 * math.pi)
        sneak["hips"].append(K(f, 0, 0, up * 1.2))
        sneak["torso"].append(K(f, 10))
        sneak["head"].append(K(f, -6 + 4 * ph))
        sneak["leg_upper_l"].append(K(f, 25 + 12 * ph))
        sneak["leg_upper_r"].append(K(f, -25 + 12 * ph))
        sneak["leg_lower_l"].append(K(f, -35))
        sneak["leg_lower_r"].append(K(f, 35))
        sneak["arm_upper_l"].append(K(f, 40))
        sneak["arm_upper_r"].append(K(f, -40))
        sneak["arm_lower_l"].append(K(f, -60))
        sneak["arm_lower_r"].append(K(f, 60))
    anim("sneak", 24, sneak, {"eyes": [[0, "narrow"]], "brows": [[0, "angry"]], "mouth": [[0, "closed"]]})
    anim("alert", 16, {
        "root": [K(0), K(2, 0, 0, 6, 0.97), K(4, 0, 0, -30, 1.06), K(8, 0, 0, 0, 1.0)],
        "arm_upper_l": [K(0), K(4, 70), K(10, 50)], "arm_upper_r": [K(0), K(4, -70), K(10, -50)],
        "head": [K(0), K(4, 0, 0, -12)],
    }, {"eyes": [[0, "wide"]], "brows": [[0, "raised"]], "mouth": [[0, "o"], [4, "wide"], [12, "o"]],
        "hand_l": [[0, "grab"]], "hand_r": [[0, "grab"]]}, False, [[4, "fx:sneak_exclamation"]])
    if parent:
        pw = {"hips": [], "leg_upper_l": [], "leg_upper_r": [], "leg_lower_l": [], "leg_lower_r": [], "torso": [], "head": [], "arm_upper_l": []}
        for i, f in enumerate(range(0, 24, 3)):
            ph = math.sin(i / 8 * 2 * math.pi)
            pw["leg_upper_l"].append(K(f, 12 * ph))
            pw["leg_upper_r"].append(K(f, -12 * ph))
            pw["leg_lower_l"].append(K(f, -8 * max(0, -ph)))
            pw["leg_lower_r"].append(K(f, 8 * max(0, ph)))
            pw["hips"].append(K(f, 0, 0, abs(ph) * up * 0.4))
            pw["torso"].append(K(f, 5 + 2 * ph))
            pw["head"].append(K(f, 8 - 3 * ph, 0, 6))
            pw["arm_upper_l"].append(K(f, -8 * ph + 6))
        pw["arm_upper_r"] = [K(0, -80)]
        pw["arm_lower_r"] = [K(0, -10)]
        anim("patrol_walk", 24, pw, {"eyes": [[0, "half"], [15, "closed"], [18, "half"]], "brows": [[0, "neutral"]],
                                     "mouth": [[0, "closed"], [12, "yawn"], [18, "closed"]], "hand_r": [[0, "flashlight"]]},
             True, [[0, "step"], [12, "step"]])
        anim("flashlight_search", 32, {
            "arm_upper_r": [K(0, -70), K(6, -100), K(12, -115), K(18, -85), K(24, -60), K(30, -70)],
            "head": [K(0, -4), K(6, -10, 0, 0), K(12, -14), K(18, 4), K(24, 10), K(30, 0)],
            "torso": [K(0, 2), K(12, -6), K(24, 6)], "arm_upper_l": [K(0, 6)],
        }, {"hand_r": [[0, "flashlight"]], "eyes": [[0, "narrow"], [14, "half"], [20, "narrow"]], "brows": [[0, "angry"]],
            "mouth": [[0, "frown"]]})
        anim("suspicious_look", 24, {
            "torso": [K(0), K(2, 4), K(4, 8, 0, 4)], "head": [K(0), K(4, -10, 8, 10), K(14, 10, -8, 10), K(20, -6, 4, 10)],
            "arm_upper_l": [K(0, 4), K(4, 30)], "arm_lower_l": [K(0), K(4, -100)],
            "arm_upper_r": [K(0, -4), K(4, -30)], "arm_lower_r": [K(0), K(4, 100)],
        }, {"eyes": [[0, "half"], [4, "narrow"]], "brows": [[0, "neutral"], [4, "angry"]], "mouth": [[0, "closed"], [6, "frown"]],
            "hand_l": [[0, "fist"]], "hand_r": [[0, "fist"]]}, False)
        anim("catch", 20, {
            "root": [K(0), K(2, 0, 0, 10, 0.96), K(4, 0, 0, 16, 0.94), K(6, 0, 0, -24, 1.08), K(8, 0, 0, -6, 1.02), K(12, 0, 0, 0, 1.0)],
            "torso": [K(0), K(4, -6), K(6, 14), K(12, 8)],
            "arm_upper_l": [K(0), K(4, 30), K(6, 130), K(10, 110)], "arm_upper_r": [K(0), K(4, -30), K(6, -130), K(10, -110)],
            "arm_lower_l": [K(0), K(6, 20)], "arm_lower_r": [K(0), K(6, -20)], "head": [K(0), K(6, 8, 0, 10)],
        }, {"eyes": [[0, "narrow"], [4, "wide"]], "brows": [[0, "angry"]], "mouth": [[0, "closed"], [4, "wide"], [12, "smile"]],
            "hand_l": [[0, "open"], [6, "grab"], [12, "fist"]], "hand_r": [[0, "open"], [6, "grab"], [12, "fist"]],
            "smear_arm_r": [[0, "none"], [6, "smear"], [8, "none"]]}, False, [[6, "hit"]])
    if battle:
        anim("battle_idle", 16, {
            "root": [K(0), K(4, 0, 0, 4, 0.98), K(8), K(12, 0, 0, 4, 0.98)], "head": [K(0, 2), K(8, -2)],
            "arm_upper_l": [K(0, 30), K(8, 34)], "arm_upper_r": [K(0, -30), K(8, -34)],
            "arm_lower_l": [K(0, -70)], "arm_lower_r": [K(0, 70)],
        }, {"hand_l": [[0, "fist"]], "hand_r": [[0, "fist"]], "eyes": [[0, "open"]], "brows": [[0, "angry"]], "mouth": [[0, "smile"]]})
        anim("attack", 16, {
            "torso": [K(0), K(2, -8), K(4, -12), K(6, 14), K(10, 6), K(14, 0)],
            "arm_upper_r": [K(0, -20), K(2, 20), K(4, 40), K(6, -120), K(10, -90), K(14, -20)],
            "arm_lower_r": [K(0), K(6, -10)], "root": [K(0), K(4, -14, 0, 4), K(6, 24, 0, -4), K(12, 0)],
        }, {"hand_r": [[0, "fist"]], "eyes": [[0, "narrow"], [6, "wide"], [12, "narrow"]], "brows": [[0, "angry"]],
            "mouth": [[0, "closed"], [4, "wide"], [10, "smile"]], "smear_arm_r": [[0, "none"], [6, "smear"], [8, "none"]]},
             False, [[6, "hit"], [6, "fx:hit_light"]])
        anim("hurt", 12, {
            "root": [K(0), K(2, 0, -24, 0), K(6, 0, -10, 0), K(10)], "torso": [K(0), K(2, -14), K(6, -6), K(10)],
            "head": [K(0), K(2, -16), K(8, -4)], "arm_upper_l": [K(0), K(2, 60)], "arm_upper_r": [K(0), K(2, -60)],
        }, {"eyes": [[0, "closed"], [8, "wide"]], "brows": [[0, "worried"]], "mouth": [[0, "wide"], [8, "frown"]]}, False)
        anim("ko", 24, {
            "root": [K(0), K(4, -10, 0, 0), K(8, -50, -20, 20), K(12, -85, -40, 60), K(14, -80, -40, 56), K(16, -88, -40, 62)],
            "head": [K(0), K(8, -20)], "arm_upper_l": [K(0), K(8, 120)], "arm_upper_r": [K(0), K(8, -40)],
        }, {"eyes": [[0, "wide"], [8, "closed"]], "brows": [[0, "worried"]], "mouth": [[0, "o"], [12, "open"]]}, False, [[12, "fx:stars_ko"]])
        anim("victory", 24, {
            "root": [K(0), K(4, 0, 0, -26), K(8), K(16, 0, 0, -16), K(20)],
            "arm_upper_l": [K(0, 150), K(8, 160), K(16, 150)], "arm_upper_r": [K(0, -150), K(8, -160), K(16, -150)],
            "head": [K(0, 4), K(12, -4)],
        }, {"hand_l": [[0, "fist"]], "hand_r": [[0, "fist"]], "eyes": [[0, "closed"], [12, "open"]], "brows": [[0, "raised"]],
            "mouth": [[0, "wide"], [12, "smile"]]}, False, [[4, "fx:confetti"]])
        anim("special", 24, {
            "root": [K(0), K(4, 0, 0, 12, 0.94), K(8, 0, 0, -30, 1.1), K(10, 0, 0, -10, 1.04), K(16, 0, 0, 0, 1.0)],
            "torso": [K(0), K(4, -14), K(8, 18), K(14, 6), K(20, 0)],
            "arm_upper_r": [K(0), K(4, 50), K(8, -150), K(10, -130), K(16, -60), K(20, -10)],
            "arm_upper_l": [K(0), K(4, 40), K(8, 80), K(16, 20)],
        }, {"eyes": [[0, "narrow"], [8, "wide"], [16, "open"]], "brows": [[0, "angry"]], "mouth": [[0, "closed"], [4, "o"], [8, "wide"], [16, "smile"]],
            "hand_r": [[0, "fist"], [8, "open"], [16, "fist"]], "smear_arm_r": [[0, "none"], [8, "smear"], [10, "none"]]},
             False, [[8, "hit"], [8, "fx:hit_heavy"]])
    return A


def build_human(cid: str) -> Path:
    sp = HUMANS[cid]
    raw = RAW / cid / "raw"
    d = CHARS / cid
    T = TEMPLATES[sp["body"]]
    (d / "source").mkdir(parents=True, exist_ok=True)
    m = Image.open(raw / "master.png").convert("RGB")
    m.quantize(colors=256, method=Image.Quantize.MEDIANCUT).save(d / "source" / "master.png", optimize=True)
    P = d / "parts"
    S = d / "swaps"
    im: dict[str, Image.Image] = {}
    im["head"] = cut_scaled(raw / "head.png", P / "head.png", width=T["head_w"])
    im["torso"] = cut_scaled(raw / "torso.png", P / "torso.png", height=T["torso_h"])
    im["hips"] = cut_scaled(raw / "hips.png", P / "hips.png", width=im["torso"].width * 0.62)
    for part, key in (("arm_upper", "au"), ("arm_lower", "al"), ("leg_upper", "lu"), ("leg_lower", "ll")):
        for side, mir in (("l", False), ("r", True)):
            dst = P / f"{part}_{side}.png"
            got = cut_scaled(raw / f"{part}.png", dst, height=T[key], mirror=mir)
            if part == "arm_lower":
                # flash often draws a hand on the forearm; the hand is its own swap, so keep the
                # forearm down to the wrist only (D226)
                got = got.crop((0, 0, got.width, int(got.height * 0.78)))
                got = got.crop(got.getbbox())
                got.save(dst, optimize=True)
            im[f"{part}_{side}"] = got
    im["foot_l"] = cut_scaled(raw / "foot.png", P / "foot_l.png", width=T["foot"], mirror=True)
    im["foot_r"] = cut_scaled(raw / "foot.png", P / "foot_r.png", width=T["foot"])
    if sp["tint"]:
        im["hair"] = cut_scaled(raw / "hair.png", P / "hair.png", width=T["head_w"] * 1.12)
    if sp.get("beard"):
        im["beard"] = cut_scaled(raw / "beard.png", P / "beard.png", width=T["head_w"] * 0.8)
    hands = ["open", "fist", "point", "grab"] + (["flashlight"] if "parent" in sp["extra"] else [])
    for side, mir in (("l", False), ("r", True)):
        for h in hands:
            im[f"hand_{side}_{h}"] = cut_scaled(raw / f"hand_{h}.png", S / f"hand_{side}" / f"{h}.png", height=T["hand"] * (1.3 if h == "flashlight" else 1.0), mirror=mir)
    fx0, fy0, fx1, fy1 = face_box(im["head"])
    fw = fx1 - fx0
    faces = {}
    for slot, names, wf in (("eyes", EYES, 0.78), ("brows", BROWS, 0.8), ("mouth", {**MOUTHS, **(PARENT_MOUTHS if "parent" in sp["extra"] else {})}, 0.36)):
        faces[slot] = {}
        for n in names:
            faces[slot][n] = cut_scaled(raw / f"{slot}_{n}.png", S / slot / f"{n}.png", width=fw * wf)
    sm = cut_scaled(raw / "smear_arm.png", S / "smear_arm_r" / "smear.png", height=(T["au"] + T["al"]) * 0.9)
    Image.new("RGBA", (4, 4)).save(S / "smear_arm_r" / "none.png")

    # ---- skeleton
    c = {k: cap(v) for k, v in im.items()}
    hd, to, hp = im["head"], im["torso"], im["hips"]
    lu_off = im["leg_upper_l"].height - 2 * c["leg_upper_l"]
    ll_off = im["leg_lower_l"].height - 2 * c["leg_lower_l"]
    fo = im["foot_l"]
    foot_piv = (int(fo.width * 0.5), int(min(fo.height * 0.25, 40)))
    hip_joint = -(lu_off + ll_off + fo.height - foot_piv[1])
    hips_piv = (hp.width // 2, int(hp.height * 0.35))
    hips_y = hip_joint - hp.height * 0.2
    torso_piv = (to.width // 2, int(to.height * 0.92))
    head_piv = (hd.width // 2, int(hd.height * 0.94))
    sh_x, sh_y = to.width * 0.32, -to.height * 0.74
    au_off = im["arm_upper_l"].height - 2 * c["arm_upper_l"]
    al_off = im["arm_lower_l"].height - 2 * c["arm_lower_l"]
    eye_y = fy0 + (fy1 - fy0) * 0.36
    brow_y = eye_y - faces["eyes"]["open"].height * 0.62 - faces["brows"]["neutral"].height * 0.3
    mouth_y = fy0 + (fy1 - fy0) * 0.76
    fcx = (fx0 + fx1) / 2
    hx = lambda y: [round(fcx - head_piv[0], 1), round(y - head_piv[1], 1)]  # noqa: E731
    bones = [
        {"name": "root", "parent": "", "pos": [0, 0]},
        {"name": "hips", "parent": "root", "pos": [0, round(hips_y, 1)]},
        {"name": "torso", "parent": "hips", "pos": [0, round(-hp.height * 0.15, 1)]},
        {"name": "head", "parent": "torso", "pos": [0, round(-(to.height * 0.92 - to.height * 0.05), 1)]},
        {"name": "face_eyes", "parent": "head", "pos": hx(eye_y)},
        {"name": "face_brows", "parent": "head", "pos": hx(brow_y)},
        {"name": "face_mouth", "parent": "head", "pos": hx(mouth_y)},
    ]
    for s, sx in (("l", -1), ("r", 1)):
        bones += [
            {"name": f"arm_upper_{s}", "parent": "torso", "pos": [round(sx * sh_x, 1), round(sh_y, 1)]},
            {"name": f"arm_lower_{s}", "parent": f"arm_upper_{s}", "pos": [0, au_off]},
            {"name": f"hand_{s}", "parent": f"arm_lower_{s}", "pos": [0, al_off]},
            {"name": f"leg_upper_{s}", "parent": "hips", "pos": [round(sx * hp.width * 0.24, 1), round(hp.height * 0.2, 1)]},
            {"name": f"leg_lower_{s}", "parent": f"leg_upper_{s}", "pos": [0, lu_off]},
            {"name": f"foot_{s}", "parent": f"leg_lower_{s}", "pos": [0, ll_off]},
        ]
    parts = [
        {"id": "hips", "bone": "hips", "file": "parts/hips.png", "pivot": list(hips_piv), "z": 3},
        {"id": "torso", "bone": "torso", "file": "parts/torso.png", "pivot": list(torso_piv), "z": 4},
        {"id": "head", "bone": "head", "file": "parts/head.png", "pivot": list(head_piv), "z": 8},
    ]
    for s in ("l", "r"):
        for part, z in (("leg_upper", 1), ("leg_lower", 0), ("arm_upper", 6), ("arm_lower", 5)):
            p = im[f"{part}_{s}"]
            parts.append({"id": f"{part}_{s}", "bone": f"{part}_{s}", "file": f"parts/{part}_{s}.png", "pivot": [p.width // 2, cap(p)], "z": z})
        fp = foot_piv if s == "r" else (fo.width - foot_piv[0], foot_piv[1])
        parts.append({"id": f"foot_{s}", "bone": f"foot_{s}", "file": f"parts/foot_{s}.png", "pivot": list(fp), "z": 2})
    tint = {}
    if sp["tint"]:
        hr = im["hair"]
        bones.append({"name": "hair", "parent": "head", "pos": [0, round(-hd.height * 0.94 + hr.height * (0.18 if sp.get("hair_behind") else 0.42) + (hd.height * 0.1 if sp.get("hair_behind") else 0), 1)]})
        parts.append({"id": "hair", "bone": "hair", "file": "parts/hair.png", "pivot": [hr.width // 2, hr.height // 2], "z": 7.5 if sp.get("hair_behind") else 9, "tint": "hair"})
        for p in parts:
            if p["id"].split("_")[0] in ("torso", "hips", "arm", "leg"):
                p["tint"] = "outfit"
        tint = {"hair": {"source": "identity.hair_colour", "parts": ["hair"]},
                "outfit": {"source": "identity.primary_colour", "parts": [p["id"] for p in parts if p.get("tint") == "outfit"]}}
    if (raw / "glasses.png").exists():
        gl = cut_scaled(raw / "glasses.png", P / "glasses.png", width=fw * 0.86)
        ga = np.asarray(gl).astype(np.int32).copy()
        lens = ((ga[..., 1] > ga[..., 0] + 15) & (ga[..., 1] > ga[..., 2] - 5) | (ga[..., :3].sum(axis=2) > 270)) & (ga[..., 3] > 0)
        ga[..., 3] = np.where(lens, 0, ga[..., 3])
        gl = Image.fromarray(ga.clip(0, 255).astype(np.uint8), "RGBA")
        gl.save(P / "glasses.png", optimize=True)
        parts.append({"id": "glasses", "bone": "face_eyes", "file": "parts/glasses.png", "pivot": [gl.width // 2, gl.height // 2], "z": 10.5})
    if sp.get("beard"):
        bd = im["beard"]
        bones.append({"name": "beard", "parent": "head", "pos": hx(fy0 + (fy1 - fy0) * 0.62 + bd.height * 0.25)})
        parts.append({"id": "beard", "bone": "beard", "file": "parts/beard.png", "pivot": [bd.width // 2, bd.height // 2], "z": 9, "tint": "hair"})
        tint["hair"]["parts"].append("beard")
    swaps = {}
    for s in ("l", "r"):
        h0 = im[f"hand_{s}_open"]
        swaps[f"hand_{s}"] = {"bone": f"hand_{s}", "pivot": [h0.width // 2, cap(h0)], "z": 7, "default": "open",
                              "frames": {h: f"swaps/hand_{s}/{h}.png" for h in hands},
                              "pivots": {h: [im[f"hand_{s}_{h}"].width // 2, cap(im[f"hand_{s}_{h}"])] for h in hands}}
    for slot, z in (("eyes", 10), ("brows", 11), ("mouth", 12)):
        first = next(iter(faces[slot].values()))
        swaps[slot] = {"bone": f"face_{slot}", "pivot": [first.width // 2, first.height // 2], "z": z,
                       "default": {"eyes": "half" if "parent" in sp["extra"] else "open", "brows": "neutral", "mouth": "closed"}[slot],
                       "frames": {n: f"swaps/{slot}/{n}.png" for n in faces[slot]},
                       "pivots": {n: [v.width // 2, v.height // 2] for n, v in faces[slot].items()}}
    swaps["smear_arm_r"] = {"bone": "arm_upper_r", "pivot": [sm.width // 2, cap(sm)], "z": 13, "default": "none",
                            "frames": {"none": "swaps/smear_arm_r/none.png", "smear": "swaps/smear_arm_r/smear.png"},
                            "pivots": {"none": [2, 2], "smear": [sm.width // 2, cap(sm)]}}
    rig = {"version": 1, "id": cid, "scale": T["scale"], "kind": "humanoid", "bones": bones, "parts": parts, "swaps": swaps,
           "anims": human_anims("parent" in sp["extra"], "battle" in sp["extra"], {"leg": lu_off + ll_off})}
    if tint:
        rig["tint"] = tint
    (d / "rig.json").write_text(json.dumps(rig, indent=1), encoding="utf-8")
    render(d, out=d / "preview.png", bg=(40, 30, 60, 255), preview_tint=sp["tint"])
    portraits(cid, d, sp)
    return d


# ---------------------------------------------------------------- dog

def dog_anims() -> dict:
    A = {}

    def anim(name, length, keys, swaps=None, loop=True, events=None):
        A[name] = {"fps": 12, "loop": loop, "length": length, "keys": keys, "swaps": swaps or {}}
        if events:
            A[name]["events"] = events

    anim("idle", 24, {"body": [K(0), K(12, 0, 0, -3)], "tail": [K(0, -10), K(6, 10), K(12, -10), K(18, 10)],
                      "head": [K(0), K(12, 3)], "ear_near": [K(0), K(12, 6)]}, {"head": [[0, "neutral"]]})
    wk = {k: [] for k in ("leg_fn", "leg_ff", "leg_bn", "leg_bf", "body", "head", "tail")}
    for i, f in enumerate(range(0, 12, 2)):
        ph = math.sin(i / 6 * 2 * math.pi)
        wk["leg_fn"].append(K(f, 22 * ph)); wk["leg_bf"].append(K(f, 22 * ph))
        wk["leg_ff"].append(K(f, -22 * ph)); wk["leg_bn"].append(K(f, -22 * ph))
        wk["body"].append(K(f, 0, 0, -abs(ph) * 6)); wk["head"].append(K(f, 3 * ph)); wk["tail"].append(K(f, 12 * ph))
    anim("walk", 12, wk, {"head": [[0, "happy"]]}, True, [[0, "step"], [6, "step"]])
    anim("sniff", 24, {"neck": [K(0), K(2, 20), K(4, 35)], "head": [K(4, 10), K(6, 14, 0, 2), K(8, 10), K(10, 14, 0, 2), K(16, 10), K(18, 16)],
                       "body": [K(0), K(4, 6)], "leg_fn": [K(4, -8)], "leg_ff": [K(4, -8)], "tail": [K(0, 0), K(8, 15), K(16, 5)]},
         {"head": [[0, "neutral"], [4, "sniff"]]})
    anim("sleep", 48, {"root": [K(0, 0, 0, 0)], "body": [K(0, 0, 0, 60), K(24, 0, 0, 56)],
                       "leg_fn": [K(0, -80)], "leg_ff": [K(0, -80)], "leg_bn": [K(0, 80)], "leg_bf": [K(0, 80)],
                       "neck": [K(0, 40)], "head": [K(0, 10), K(24, 12)], "tail": [K(0, -80)], "ear_near": [K(0, 20)]},
         {"head": [[0, "sleep"]]})
    anim("happy", 16, {"root": [K(0), K(2, 0, 0, -24), K(4), K(8), K(10, 0, 0, -24), K(12)],
                       "tail": [K(0, -25), K(2, 25), K(4, -25), K(6, 25), K(8, -25), K(10, 25), K(12, -25), K(14, 25)],
                       "leg_fn": [K(0), K(2, -30), K(4)], "leg_ff": [K(0), K(2, -30), K(4)], "ear_near": [K(0), K(2, -30), K(4, 10)]},
         {"head": [[0, "happy"]]})
    anim("bark", 12, {"body": [K(0), K(2, 0, -6, 4), K(4, -4, 10, -4), K(8)], "head": [K(0), K(2, 4), K(4, -6, 4, 0), K(8, 0)],
                      "neck": [K(0), K(4, -4), K(8)], "tail": [K(0, 20)], "ear_near": [K(0), K(4, -40), K(8)]},
         {"head": [[0, "neutral"], [4, "bark"], [8, "neutral"]]}, False, [[4, "fx:bark"]])
    return A


def dark(im: Image.Image, f: float = 0.72) -> Image.Image:
    a = np.asarray(im).astype(np.float32)
    a[..., :3] *= f
    return Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGBA")


def build_dog() -> Path:
    cid = DOG["id"]
    raw = RAW / cid / "raw"
    d = CHARS / cid
    (d / "source").mkdir(parents=True, exist_ok=True)
    Image.open(raw / "master.png").convert("RGB").quantize(colors=256, method=Image.Quantize.MEDIANCUT).save(d / "source" / "master.png", optimize=True)
    P, S = d / "parts", d / "swaps"
    body = cut_scaled(raw / "body.png", P / "body.png", width=520)
    lf = cut_scaled(raw / "leg_front.png", P / "leg_front_near.png", height=230)
    lb = cut_scaled(raw / "leg_back.png", P / "leg_back_near.png", height=230)
    dark(lf).save(P / "leg_front_far.png", optimize=True)
    dark(lb).save(P / "leg_back_far.png", optimize=True)
    tail = cut_scaled(raw / "tail.png", P / "tail.png", height=200)
    ear = cut_scaled(raw / "ear.png", P / "ear_near.png", height=150)
    dark(ear).save(P / "ear_far.png", optimize=True)
    heads = {k: cut_scaled(raw / f"head_{k}.png", S / "head" / f"{k}.png", width=300) for k in DOG_HEADS}
    h0 = heads["neutral"]
    leg_y = lf.height - 2 * cap(lf)
    body_y = -(lf.height - cap(lf) + body.height * 0.22)
    bones = [
        {"name": "root", "parent": "", "pos": [0, 0]},
        {"name": "body", "parent": "root", "pos": [0, round(body_y, 1)]},
        {"name": "neck", "parent": "body", "pos": [round(body.width * 0.38, 1), round(-body.height * 0.22, 1)]},
        {"name": "head", "parent": "neck", "pos": [round(h0.width * 0.05, 1), round(-h0.height * 0.1, 1)]},
        {"name": "ear_near", "parent": "head", "pos": [round(-h0.width * 0.1, 1), round(-h0.height * 0.5, 1)]},
        {"name": "ear_far", "parent": "head", "pos": [round(-h0.width * 0.02, 1), round(-h0.height * 0.55, 1)]},
        {"name": "tail", "parent": "body", "pos": [round(-body.width * 0.45, 1), round(-body.height * 0.2, 1)]},
        {"name": "leg_fn", "parent": "body", "pos": [round(body.width * 0.28, 1), round(body.height * 0.22, 1)]},
        {"name": "leg_ff", "parent": "body", "pos": [round(body.width * 0.20, 1), round(body.height * 0.18, 1)]},
        {"name": "leg_bn", "parent": "body", "pos": [round(-body.width * 0.30, 1), round(body.height * 0.22, 1)]},
        {"name": "leg_bf", "parent": "body", "pos": [round(-body.width * 0.22, 1), round(body.height * 0.18, 1)]},
    ]
    lp = lambda p: [p.width // 2, cap(p)]  # noqa: E731
    parts = [
        {"id": "leg_ff", "bone": "leg_ff", "file": "parts/leg_front_far.png", "pivot": lp(lf), "z": 0},
        {"id": "leg_bf", "bone": "leg_bf", "file": "parts/leg_back_far.png", "pivot": lp(lb), "z": 0},
        {"id": "ear_far", "bone": "ear_far", "file": "parts/ear_far.png", "pivot": [ear.width // 2, cap(ear)], "z": 1},
        {"id": "tail", "bone": "tail", "file": "parts/tail.png", "pivot": [tail.width // 2, int(tail.height * 0.9)], "z": 1},
        {"id": "body", "bone": "body", "file": "parts/body.png", "pivot": [body.width // 2, body.height // 2], "z": 2},
        {"id": "leg_fn", "bone": "leg_fn", "file": "parts/leg_front_near.png", "pivot": lp(lf), "z": 3},
        {"id": "leg_bn", "bone": "leg_bn", "file": "parts/leg_back_near.png", "pivot": lp(lb), "z": 3},
        {"id": "ear_near", "bone": "ear_near", "file": "parts/ear_near.png", "pivot": [ear.width // 2, cap(ear)], "z": 6},
    ]
    swaps = {"head": {"bone": "head", "pivot": [int(h0.width * 0.3), int(h0.height * 0.75)], "z": 5, "default": "neutral",
                      "frames": {k: f"swaps/head/{k}.png" for k in heads},
                      "pivots": {k: [int(v.width * 0.3), int(v.height * 0.75)] for k, v in heads.items()}}}
    rig = {"version": 1, "id": cid, "scale": 0.45, "kind": "quadruped", "bones": bones, "parts": parts, "swaps": swaps, "anims": dog_anims()}
    (d / "rig.json").write_text(json.dumps(rig, indent=1), encoding="utf-8")
    render(d, out=d / "preview.png", bg=(40, 30, 60, 255))
    PORTRAITS.mkdir(parents=True, exist_ok=True)
    for emo, frame in (("neutral", "neutral"), ("happy", "happy"), ("angry", "bark"), ("suspicious", "sniff"), ("sleepy", "sleep"), ("worried", "sad")):
        src = Image.open(S / "head" / f"{frame}.png").convert("RGBA")
        square(src, 384).save(PORTRAITS / f"biscuit_{emo}.png", optimize=True)
    return d


# ---------------------------------------------------------------- render and portraits

def render(d: Path, anim: str = "", frame: int = 0, out: Path | None = None, bg=(0, 0, 0, 0), override: dict | None = None, preview_tint: bool = False) -> Image.Image:
    rig = json.loads((d / "rig.json").read_text(encoding="utf-8"))
    bones = {b["name"]: b for b in rig["bones"]}
    a = rig.get("anims", {}).get(anim, {}) if anim else {}
    keys = a.get("keys", {})
    world: dict = {}

    def held(ks):
        cur = (0.0, (0.0, 0.0), 1.0)
        for k in sorted(ks, key=lambda k: k[0]):
            if k[0] <= frame:
                cur = (float(k[1]), (float(k[2][0]), float(k[2][1])), float(k[3]))
        return cur

    def solve(n):
        if n in world:
            return world[n]
        b = bones[n]
        r, (dx, dy), sc = held(keys.get(n, []))
        lx, ly = b["pos"][0] + dx, b["pos"][1] + dy
        if b["parent"]:
            px, py, pr, ps = solve(b["parent"])
            c, s = math.cos(math.radians(pr)), math.sin(math.radians(pr))
            world[n] = (px + (lx * c - ly * s) * ps, py + (lx * s + ly * c) * ps, pr + r, ps * sc)
        else:
            world[n] = (lx, ly, r, sc)
        return world[n]

    tints = {"hair": (150, 90, 230), "outfit": (60, 200, 230)}
    layers = []
    for p in rig["parts"]:
        layers.append((p["z"], p["bone"], d / p["file"], p["pivot"], p.get("tint")))
    chosen = {s: sw["default"] for s, sw in rig.get("swaps", {}).items()}
    for s, seq in a.get("swaps", {}).items():
        for f, n in sorted(seq, key=lambda x: x[0]):
            if f <= frame:
                chosen[s] = n
    chosen.update(override or {})
    for s, sw in rig.get("swaps", {}).items():
        n = chosen[s]
        layers.append((sw["z"], sw["bone"], d / sw["frames"][n], sw.get("pivots", {}).get(n, sw["pivot"]), None))
    placed = []
    for z, bone, f, piv, tn in sorted(layers, key=lambda l: l[0]):
        wx, wy, wr, ws = solve(bone)
        im = Image.open(f).convert("RGBA")
        if tn and preview_tint:
            im = tinted_preview(im, tints[tn])
        px, py = piv
        w2 = int(max(px, im.width - px) * 2) + 2
        h2 = int(max(py, im.height - py) * 2) + 2
        pad = Image.new("RGBA", (w2, h2))
        pad.paste(im, (int(w2 / 2 - px), int(h2 / 2 - py)))
        pad = pad.rotate(-wr, resample=Image.Resampling.BICUBIC, expand=True)
        placed.append((pad, wx - pad.width / 2, wy - pad.height / 2))
    minx = min(x for _, x, _ in placed); miny = min(y for _, _, y in placed)
    maxx = max(x + i.width for i, x, _ in placed); maxy = max(y + i.height for i, _, y in placed)
    canvas = Image.new("RGBA", (int(maxx - minx) + 8, int(maxy - miny) + 8), bg)
    for i, x, y in placed:
        canvas.alpha_composite(i, (int(x - minx) + 4, int(y - miny) + 4))
    canvas.info["origin"] = (-minx + 4, -miny + 4)
    if out:
        canvas.save(out, optimize=True)
        fix_png(out)
    return canvas


def square(im: Image.Image, size: int) -> Image.Image:
    box = im.getbbox() or (0, 0, im.width, im.height)
    im = im.crop(box)
    s = max(im.width, im.height)
    c = Image.new("RGBA", (s, s))
    c.paste(im, ((s - im.width) // 2, (s - im.height) // 2))
    return c.resize((size, size), Image.Resampling.LANCZOS)


EMOTIONS = {
    "neutral": {"eyes": "open", "brows": "neutral", "mouth": "closed"},
    "happy": {"eyes": "open", "brows": "raised", "mouth": "smile"},
    "suspicious": {"eyes": "narrow", "brows": "angry", "mouth": "frown"},
    "worried": {"eyes": "wide", "brows": "worried", "mouth": "frown"},
    "angry": {"eyes": "narrow", "brows": "angry", "mouth": "wide"},
    "sleepy": {"eyes": "half", "brows": "neutral", "mouth": "closed"},
    "surprised": {"eyes": "wide", "brows": "raised", "mouth": "o"},
    "gross": {"eyes": "closed", "brows": "worried", "mouth": "frown"},
}


def portraits(cid: str, d: Path, sp: dict) -> None:
    PORTRAITS.mkdir(parents=True, exist_ok=True)
    rig = json.loads((d / "rig.json").read_text(encoding="utf-8"))
    for emo, ov in EMOTIONS.items():
        ov = dict(ov)
        if emo == "sleepy" and "yawn" in rig["swaps"]["mouth"]["frames"]:
            ov["mouth"] = "yawn"
        full = render(d, override=ov, preview_tint=sp.get("tint", False))
        # bust: from the top of the art to just below the shoulders
        ox, oy = full.info["origin"]
        bones = {b["name"]: b for b in rig["bones"]}
        y_sh = oy + bones["hips"]["pos"][1] + bones["torso"]["pos"][1] - json.loads(json.dumps(0)) * 0
        y_cut = int(y_sh * 0.55 + (oy + bones["hips"]["pos"][1] + bones["torso"]["pos"][1] + bones["head"]["pos"][1]) * 0.45)
        bust = full.crop((0, 0, full.width, max(10, y_cut)))
        square(bust, 384).save(PORTRAITS / f"{cid}_{emo}.png", optimize=True)


def build_narrator() -> None:
    raw = RAW / NARRATOR["id"] / "raw"
    d = CHARS / "narrator"
    (d / "source").mkdir(parents=True, exist_ok=True)
    Image.open(raw / "master.png").convert("RGB").quantize(colors=256, method=Image.Quantize.MEDIANCUT).save(d / "source" / "master.png", optimize=True)
    PORTRAITS.mkdir(parents=True, exist_ok=True)
    for emo in NARRATOR["emotions"]:
        src = raw / ("master.png" if emo == "neutral" else f"emo_{emo}.png")
        tmp = RAW / "narrator" / f"cut_{emo}.png"
        cut(src, tmp)
        square(Image.open(tmp).convert("RGBA"), 384).save(PORTRAITS / f"narrator_{emo}.png", optimize=True)


def anim_strip(d: Path) -> Path:
    """Every anim at four of its frames, one row per anim, for review (not shipped)."""
    rig = json.loads((d / "rig.json").read_text(encoding="utf-8"))
    th = 180
    names = list(rig["anims"])
    c = Image.new("RGB", (4 * th + 120, len(names) * th), (40, 30, 60))
    dr = ImageDraw.Draw(c)
    for r, n in enumerate(names):
        ln = rig["anims"][n]["length"]
        dr.text((4, r * th + 4), n, fill=(255, 255, 0))
        for i in range(4):
            im = render(d, n, int(ln * i / 4), bg=(40, 30, 60, 255))
            im.thumbnail((th, th))
            c.paste(im.convert("RGB"), (120 + i * th, r * th))
    out = RAW / f"anims_{d.name}.png"
    c.save(out)
    return out


def sheet(cid: str) -> Path:
    raw = RAW / cid / "raw"
    files = sorted(raw.glob("*.png"))
    th = 200
    cols = 8
    rows = math.ceil(len(files) / cols)
    c = Image.new("RGB", (cols * th, rows * (th + 14)), (30, 30, 30))
    dr = ImageDraw.Draw(c)
    for i, f in enumerate(files):
        im = Image.open(f).convert("RGB")
        im.thumbnail((th, th))
        x, y = (i % cols) * th, (i // cols) * (th + 14)
        c.paste(im, (x, y))
        dr.text((x + 2, y + th), f.stem[:30], fill=(255, 255, 0))
    out = RAW / cid / "sheet.png"
    c.save(out)
    return out


def main() -> None:
    cmd, who = sys.argv[1], sys.argv[2]
    if cmd == "gen":
        genai._access_token()  # fetch once before the worker threads start
    hum = list(HUMANS)
    ids = hum[:2] + [DOG["id"], NARRATOR["id"]] + hum[2:] if who == "all" else who.split(",")
    if cmd == "gen":
        def one(cid: str) -> None:
            try:
                if cid == DOG["id"]:
                    gen_dog()
                elif cid == NARRATOR["id"]:
                    gen_narrator()
                else:
                    gen_human(cid)
                log("done", cid)
            except genai.BudgetExceeded as e:
                log("BUDGET", cid, e)
        with ThreadPoolExecutor(int(os.environ.get("A2_CHARS", "3"))) as ex:
            list(ex.map(one, ids))
        return
    for cid in ids:
        if cmd == "rig":
            if cid == DOG["id"]:
                print(build_dog())
            elif cid == NARRATOR["id"]:
                build_narrator()
            else:
                try:
                    print(build_human(cid))
                except FileNotFoundError as e:
                    print("MISSING", cid, e)
        elif cmd == "anims":
            print(anim_strip(CHARS / cid))
        elif cmd == "sheet":
            print(sheet(cid))
    if DERIVED:
        print("DERIVED", " ".join(DERIVED))
        with (RAW / "derived.txt").open("a", encoding="utf-8") as f:
            f.write(" ".join(sorted(set(DERIVED))) + "\n")


if __name__ == "__main__":
    main()
