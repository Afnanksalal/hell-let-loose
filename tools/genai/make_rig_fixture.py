"""Build the small test rig used by tests/rig (no paid calls).

Usage: python tools/genai/make_rig_fixture.py
Writes tests/fixtures/rig/chars/base_baby/ (parts, swaps, rig.json) and the identity
swap sets tests/fixtures/rig/baby_parts/baby/. The head is the approved pilot head
(D:\\hll-genai\\pilot\\part_head_cut.png) shrunk to 64 px when it is present; every other
part is a flat shape with the ink outline, so tests can check placement by colour.
"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "tests" / "fixtures" / "rig"
CHAR = OUT / "chars" / "base_baby"
PARTS = OUT / "baby_parts" / "baby"
PILOT_HEAD = Path(r"D:\hll-genai\pilot\part_head_cut.png")
INK = (29, 19, 48, 255)
WHITE = (255, 255, 255, 255)


def shape(path: Path, size: tuple[int, int], fill, kind: str = "round") -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    im = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    box = (0, 0, size[0] - 1, size[1] - 1)
    if kind == "round":
        d.rounded_rectangle(box, radius=min(size) // 3, fill=fill, outline=INK, width=2)
    elif kind == "ellipse":
        d.ellipse(box, fill=fill, outline=INK, width=2)
    elif kind == "line":
        d.line((1, size[1] // 2, size[0] - 2, size[1] // 2), fill=INK, width=2)
    elif kind == "empty":
        pass
    im.save(path, optimize=True)


def head(path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if PILOT_HEAD.exists():
        im = Image.open(PILOT_HEAD).convert("RGBA")
        im = im.crop(im.getbbox())
        im.thumbnail((64, 68), Image.Resampling.LANCZOS)
        canvas = Image.new("RGBA", (64, 68), (0, 0, 0, 0))
        canvas.alpha_composite(im, ((64 - im.width) // 2, 68 - im.height))
        canvas.save(path, optimize=True)
    else:
        shape(path, (64, 68), (247, 200, 164, 255), "ellipse")


def build() -> None:
    skin = (255, 255, 255, 255)  # tinted by the skin role
    shape(CHAR / "parts/torso.png", (36, 44), skin)
    head(CHAR / "parts/head.png")
    for side in "lr":
        shape(CHAR / f"parts/arm_{side}.png", (10, 22), skin)
        shape(CHAR / f"parts/hand_{side}.png", (10, 10), skin, "ellipse")
        shape(CHAR / f"parts/leg_{side}.png", (12, 30), skin)
        shape(CHAR / f"parts/foot_{side}.png", (16, 10), (200, 80, 60, 255), "ellipse")
    for f, col in {"open": WHITE, "closed": None, "happy": None}.items():
        shape(CHAR / f"swaps/eyes/{f}.png", (30, 10), col, "ellipse" if col else "line")
    for f in ("flat", "up", "happy"):
        shape(CHAR / f"swaps/brows/{f}.png", (30, 6), None, "line")
    mouths = {"closed": (10, 4), "open": (12, 8), "o": (8, 8), "wide": (16, 10),
              "smile": (14, 6), "frown": (14, 6)}
    for f, size in mouths.items():
        shape(CHAR / f"swaps/mouth/{f}.png", size, (160, 40, 60, 255), "ellipse")
    shape(CHAR / "swaps/smear_arm_r/off.png", (2, 2), None, "empty")
    shape(CHAR / "swaps/smear_arm_r/blur.png", (14, 34), (255, 255, 255, 160), "round")
    shape(CHAR / "swaps/outfit_torso/plain.png", (36, 44), (255, 255, 255, 255))
    shape(CHAR / "swaps/headwear/none.png", (2, 2), None, "empty")
    shape(CHAR / "swaps/hair/none.png", (2, 2), None, "empty")
    # Identity swap sets, aligned to the slot pivots of the base rig.
    shape(PARTS / "outfit_torso/outfit_onesie.png", (36, 44), WHITE)
    shape(PARTS / "outfit_torso/outfit_pajamas.png", (36, 44), (230, 230, 255, 255))
    shape(PARTS / "headwear/hat_beanie.png", (40, 20), WHITE, "round")
    shape(PARTS / "hair/hair_tuft_1.png", (16, 12), WHITE, "ellipse")

    rig = {
        "version": 1,
        "id": "base_baby",
        "kind": "baby",
        "strict": True,
        "scale": 1.0,
        "bones": [
            {"name": "root", "parent": "", "pos": [0, 0]},
            {"name": "hips", "parent": "root", "pos": [0, -40]},
            {"name": "torso", "parent": "hips", "pos": [0, -4]},
            {"name": "head", "parent": "torso", "pos": [0, -36]},
            {"name": "eyes", "parent": "head", "pos": [0, -30]},
            {"name": "brows", "parent": "head", "pos": [0, -40]},
            {"name": "mouth", "parent": "head", "pos": [0, -14]},
            {"name": "crown", "parent": "head", "pos": [0, -62]},
            {"name": "arm_l", "parent": "torso", "pos": [-16, -30]},
            {"name": "hand_l", "parent": "arm_l", "pos": [0, 18]},
            {"name": "arm_r", "parent": "torso", "pos": [16, -30]},
            {"name": "hand_r", "parent": "arm_r", "pos": [0, 18]},
            {"name": "leg_l", "parent": "hips", "pos": [-8, 0]},
            {"name": "foot_l", "parent": "leg_l", "pos": [0, 28]},
            {"name": "leg_r", "parent": "hips", "pos": [8, 0]},
            {"name": "foot_r", "parent": "leg_r", "pos": [0, 28]},
        ],
        "parts": [
            {"id": "leg_l", "bone": "leg_l", "file": "parts/leg_l.png", "pivot": [6, 2], "z": 0, "tint": "skin"},
            {"id": "leg_r", "bone": "leg_r", "file": "parts/leg_r.png", "pivot": [6, 2], "z": 0, "tint": "skin"},
            {"id": "foot_l", "bone": "foot_l", "file": "parts/foot_l.png", "pivot": [8, 2], "z": 1},
            {"id": "foot_r", "bone": "foot_r", "file": "parts/foot_r.png", "pivot": [8, 2], "z": 1},
            {"id": "arm_l", "bone": "arm_l", "file": "parts/arm_l.png", "pivot": [5, 2], "z": 1, "tint": "skin"},
            {"id": "hand_l", "bone": "hand_l", "file": "parts/hand_l.png", "pivot": [5, 2], "z": 1, "tint": "skin"},
            {"id": "torso", "bone": "torso", "file": "parts/torso.png", "pivot": [18, 40], "z": 2, "tint": "skin"},
            {"id": "head", "bone": "head", "file": "parts/head.png", "pivot": [32, 62], "z": 4},
            {"id": "arm_r", "bone": "arm_r", "file": "parts/arm_r.png", "pivot": [5, 2], "z": 6, "tint": "skin"},
            {"id": "hand_r", "bone": "hand_r", "file": "parts/hand_r.png", "pivot": [5, 2], "z": 6, "tint": "skin"},
        ],
        "swaps": {
            "outfit_torso": {"bone": "torso", "pivot": [18, 40], "z": 3, "tint": "clothing",
                             "default": "plain", "frames": {"plain": "swaps/outfit_torso/plain.png"}},
            "eyes": {"bone": "eyes", "pivot": [15, 5], "z": 5, "default": "open",
                     "frames": {f: f"swaps/eyes/{f}.png" for f in ("open", "closed", "happy")}},
            "brows": {"bone": "brows", "pivot": [15, 3], "z": 5, "default": "flat",
                      "frames": {f: f"swaps/brows/{f}.png" for f in ("flat", "up", "happy")}},
            "mouth": {"bone": "mouth", "pivot": [5, 2], "z": 5, "default": "closed",
                      "frames": {f: f"swaps/mouth/{f}.png" for f in mouths}},
            "hair": {"bone": "crown", "pivot": [1, 1], "z": 5, "tint": "hair", "default": "none",
                     "frames": {"none": "swaps/hair/none.png"}},
            "headwear": {"bone": "crown", "pivot": [1, 1], "z": 6, "tint": "clothing", "default": "none",
                         "frames": {"none": "swaps/headwear/none.png"}},
            "smear_arm_r": {"bone": "arm_r", "pivot": [1, 1], "z": 7, "default": "off",
                            "frames": {"off": "swaps/smear_arm_r/off.png", "blur": "swaps/smear_arm_r/blur.png"}},
        },
        "anims": {
            "idle": {"fps": 12, "loop": True, "length": 24,
                     "keys": {"torso": [[0, 0, [0, 0], 1.0], [12, 0, [0, -2], [1.04, 0.96]]],
                              "head": [[0, 0, [0, 0], 1.0], [12, 3, [0, 0], 1.0]]}},
            "walk": {"fps": 12, "loop": True, "length": 12,
                     "keys": {"leg_l": [[0, 20, [0, 0], 1.0], [6, -20, [0, 0], 1.0]],
                              "leg_r": [[0, -20, [0, 0], 1.0], [6, 20, [0, 0], 1.0]],
                              "hips": [[0, 0, [0, 0], 1.0], [3, 0, [0, -3], 1.0], [6, 0, [0, 0], 1.0], [9, 0, [0, -3], 1.0]]},
                     "events": [[0, "step"], [6, "step"]]},
            "interact": {"fps": 12, "loop": False, "length": 12,
                         "keys": {"torso": [[0, 0, [0, 0], 1.0], [4, 10, [4, 0], 1.0], [10, 0, [0, 0], 1.0]],
                                  "arm_r": [[0, 0, [0, 0], 1.0], [4, -80, [0, 0], 1.0], [10, 0, [0, 0], 1.0]]},
                         "events": [[4, "fx:sparkle"]]},
            "sneak": {"fps": 12, "loop": True, "length": 16,
                      "keys": {"hips": [[0, 0, [0, 6], [1.1, 0.9]], [8, 0, [2, 6], [1.1, 0.9]]],
                               "head": [[0, 6, [0, 0], 1.0]]},
                      "swaps": {"eyes": [[0, "happy"]]}, "events": [[0, "step"], [8, "step"]]},
            "alert": {"fps": 12, "loop": False, "length": 8,
                      "keys": {"torso": [[0, 0, [0, 0], [0.9, 1.1]], [2, 0, [0, -6], [1.0, 1.0]]]},
                      "swaps": {"eyes": [[0, "open"]], "brows": [[0, "up"]], "mouth": [[0, "o"]]},
                      "events": [[0, "fx:exclaim"]]},
            "battle_idle": {"fps": 12, "loop": True, "length": 12, "ease": True,
                            "keys": {"torso": [[0, 0, [0, 0], 1.0], [6, 0, [0, -4], 1.0]]}},
            "attack": {"fps": 12, "loop": False, "length": 12,
                       "keys": {"torso": [[0, 0, [0, 0], 1.0], [2, -15, [-6, 0], [0.9, 1.1]],
                                          [6, 20, [10, 0], [1.15, 0.9]], [10, 0, [0, 0], 1.0]],
                                "arm_r": [[0, 0, [0, 0], 1.0], [6, -100, [0, 0], 1.0], [10, 0, [0, 0], 1.0]]},
                       "swaps": {"smear_arm_r": [[0, "off"], [5, "blur"], [7, "off"]], "mouth": [[0, "wide"]]},
                       "events": [[6, "hit"], [6, "fx:hit_light"]]},
            "hurt": {"fps": 12, "loop": False, "length": 8,
                     "keys": {"torso": [[0, -12, [-6, 0], [1.1, 0.9]], [4, 0, [0, 0], 1.0]]},
                     "swaps": {"eyes": [[0, "closed"]], "mouth": [[0, "frown"]]}},
            "ko": {"fps": 12, "loop": False, "length": 16,
                   "keys": {"hips": [[0, 0, [0, 0], 1.0], [8, 90, [0, 20], 1.0]]},
                   "swaps": {"eyes": [[0, "closed"]]}},
            "victory": {"fps": 12, "loop": True, "length": 24,
                        "keys": {"root": [[0, 0, [0, 0], 1.0], [6, 0, [0, -12], [0.95, 1.05]], [12, 0, [0, 0], [1.1, 0.9]]],
                                 "arm_l": [[0, 160, [0, 0], 1.0]], "arm_r": [[0, -160, [0, 0], 1.0]]},
                        "swaps": {"mouth": [[0, "smile"]], "eyes": [[0, "happy"]]}},
            "special_spin": {"fps": 12, "loop": False, "length": 12,
                             "keys": {"root": [[0, 0, [0, 0], 1.0], [4, 180, [0, -10], 1.0], [8, 360, [0, 0], 1.0]]},
                             "swaps": {"smear_arm_r": [[0, "blur"], [8, "off"]]},
                             "events": [[4, "fx:swirl"], [8, "hit"]]},
            "face_happy": {"fps": 12, "loop": False, "length": 1,
                           "swaps": {"eyes": [[0, "happy"]], "brows": [[0, "happy"]], "mouth": [[0, "smile"]]}},
            "face_scared": {"fps": 12, "loop": False, "length": 1,
                            "swaps": {"eyes": [[0, "open"]], "brows": [[0, "up"]], "mouth": [[0, "frown"]]}},
            "face_nod": {"fps": 12, "loop": True, "length": 8,
                         "keys": {"head": [[0, 0, [0, 0], 1.0], [4, 0, [0, 3], 1.0]]}},
        },
    }
    (CHAR / "rig.json").write_text(json.dumps(rig, indent=1) + "\n", encoding="utf-8")


EXPECT_FRAMES = [("", 0), ("idle", 12), ("walk", 6), ("attack", 2), ("attack", 6),
                 ("battle_idle", 3), ("battle_idle", 9), ("victory", 6), ("special_spin", 4), ("sneak", 8)]


def write_expectations() -> None:
    """What rig_preview.py computes, so tests/rig checks the engine agrees with it."""
    import sys
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import rig_preview

    rig = json.loads((CHAR / "rig.json").read_text(encoding="utf-8"))
    out = []
    for anim_name, frame in EXPECT_FRAMES:
        anim = rig["anims"].get(anim_name, {}) if anim_name else {}
        world = rig_preview.bone_world(rig, anim, frame)
        bones = {name: [round(v, 4) for v in m] for name, m in world.items()}
        order = [str(item[3].relative_to(CHAR)).replace("\\", "/")
                 for item in rig_preview.layers(rig, anim, frame, CHAR)]
        out.append({"anim": anim_name, "frame": frame, "bones": bones, "files": order})
    (OUT / "preview_expect.json").write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8")


if __name__ == "__main__":
    build()
    write_expectations()
    print(CHAR / "rig.json")
