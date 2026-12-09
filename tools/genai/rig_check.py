"""Validate rig.json files against the art-production asset contract (version 1).

Usage: python rig_check.py <char_dir> [<char_dir> ...]   (exit 1 on any problem)

Checks: required bones (short-limbed merge allowed), parents, part and swap
files exist, are under 1 MiB and at most 1024 px wide, pivots inside the PNG,
required swap slots and mouth frames, required anims, a special anim with a
smear swap, keys inside the anim length and on twos (unless the anim eases),
and every swap frame an anim names exists.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

from PIL import Image

CORE = ["root", "hips", "torso", "head"]
LIMBS_SPLIT = ["arm_upper_l", "arm_lower_l", "hand_l", "arm_upper_r", "arm_lower_r", "hand_r",
               "leg_upper_l", "leg_lower_l", "foot_l", "leg_upper_r", "leg_lower_r", "foot_r"]
LIMBS_MERGED = ["arm_l", "hand_l", "arm_r", "hand_r", "leg_l", "foot_l", "leg_r", "foot_r"]
ANIMS = ["idle", "walk", "interact", "sneak", "alert", "battle_idle", "attack", "hurt", "ko", "victory"]
MOUTHS = ["closed", "open", "o", "wide", "smile", "frown"]
MiB = 1 << 20


def check(d: Path) -> list[str]:
    probs: list[str] = []
    f = d / "rig.json"
    if not f.exists():
        return ["rig.json missing"]
    r = json.loads(f.read_text(encoding="utf-8"))
    if r.get("version") != 1:
        probs.append("version must be 1")
    bones = {b["name"]: b for b in r.get("bones", [])}
    for b in bones.values():
        if b["parent"] and b["parent"] not in bones:
            probs.append(f"bone {b['name']}: unknown parent {b['parent']}")
    for n in CORE:
        if n not in bones:
            probs.append(f"missing bone {n}")
    for side in "lr":
        for limb in ("arm", "leg"):
            split = all(f"{limb}_{p}_{side}" in bones for p in ("upper", "lower"))
            if not split and f"{limb}_{side}" not in bones:
                probs.append(f"missing bones for {limb}_{side}")
        for end in ("hand", "foot"):
            if f"{end}_{side}" not in bones:
                probs.append(f"missing bone {end}_{side}")

    def png(rel: str, pivot: list, what: str) -> None:
        fp = d / rel
        if not fp.exists():
            probs.append(f"{what}: {rel} missing")
            return
        if fp.stat().st_size >= MiB:
            probs.append(f"{what}: {rel} is 1 MiB or more")
        with Image.open(fp) as im:
            w, h = im.size
            if im.mode != "RGBA":
                probs.append(f"{what}: {rel} is not RGBA")
        if w > 1024:
            probs.append(f"{what}: {rel} wider than 1024 px")
        if not (0 <= pivot[0] <= w and 0 <= pivot[1] <= h):
            probs.append(f"{what}: pivot {pivot} outside {w}x{h}")

    for part in r.get("parts", []):
        if part["bone"] not in bones:
            probs.append(f"part {part['id']}: unknown bone {part['bone']}")
        png(part["file"], part["pivot"], f"part {part['id']}")
    swaps = r.get("swaps", {})
    for slot in ("eyes", "brows", "mouth"):
        if slot not in swaps:
            probs.append(f"missing swap slot {slot}")
    for slot, sw in swaps.items():
        if sw["bone"] not in bones:
            probs.append(f"swap {slot}: unknown bone {sw['bone']}")
        if sw["default"] not in sw["frames"]:
            probs.append(f"swap {slot}: default {sw['default']} not a frame")
        pivots = sw.get("pivots", {})
        for name, rel in sw["frames"].items():
            png(rel, pivots.get(name, sw["pivot"]), f"swap {slot}/{name}")
    for m in MOUTHS:
        if m not in swaps.get("mouth", {}).get("frames", {}):
            probs.append(f"mouth frame {m} missing")
    anims = r.get("anims", {})
    for a in ANIMS:
        if a not in anims:
            probs.append(f"missing anim {a}")
    specials = [k for k in anims if k.startswith("special")]
    if not specials:
        probs.append("missing a special anim")
    elif not any(any("smear" in slot for slot in anims[k].get("swaps", {})) for k in specials):
        probs.append("no special anim uses a smear swap")
    for name, a in anims.items():
        length = a.get("length", 0)
        if a.get("fps") != 12:
            probs.append(f"anim {name}: fps must be 12")
        for bone, keys in a.get("keys", {}).items():
            if bone not in bones:
                probs.append(f"anim {name}: unknown bone {bone}")
            for k in keys:
                if not 0 <= k[0] < length:
                    probs.append(f"anim {name}/{bone}: key {k[0]} outside length {length}")
                if not a.get("ease") and k[0] % 2:
                    probs.append(f"anim {name}/{bone}: key {k[0]} not on twos")
        for slot, seq in a.get("swaps", {}).items():
            for fr, nm in seq:
                if nm not in swaps.get(slot, {}).get("frames", {}):
                    probs.append(f"anim {name}: swap {slot}/{nm} unknown")
                if not 0 <= fr < length:
                    probs.append(f"anim {name}: swap {slot} at {fr} outside length")
    return probs


if __name__ == "__main__":
    total = 0
    for arg in sys.argv[1:]:
        for p in check(Path(arg)):
            print(f"{arg}: {p}")
            total += 1
    print("OK" if total == 0 else f"{total} problems")
    sys.exit(1 if total else 0)
