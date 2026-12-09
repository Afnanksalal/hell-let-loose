"""Generate every per-age part for the base rigs and the customization swap sets.

Usage: python parts.py [age ...]   (default: all ages). Skips files that already exist.
Raw outputs go to D:\\hll-genai\\a1\\<age>\\parts\\<name>.png.
"""
from __future__ import annotations

import sys

from common import *

WHO = {
    "baby": "the chubby 1-year-old baby",
    "toddler": "the chubby 3-year-old toddler",
    "kid": "the scrappy 8-year-old kid",
    "teen": "the lanky 15-year-old teenager",
    "adult": "the tired sturdy 35-year-old adult",
}
UNDER = {
    "baby": "a plain white diaper",
    "toddler": "a plain white diaper",
    "kid": "a plain white tank top and plain grey shorts",
    "teen": "a plain white tank top and plain grey shorts",
    "adult": "a plain white tank top and plain grey shorts",
}
TINT = ("Draw it entirely in WHITE with light-grey and mid-grey cel shading only (no other colour, the game tints it), "
        "keeping the dark ink outline. ")


def specs(age: str) -> dict[str, tuple[str, str]]:
    who = WHO[age]
    s: dict[str, tuple[str, str]] = {
        # body (pro for the hero parts)
        "head": (PRO, f"The HEAD of {who} from the reference, front view, including a short neck stub at the bottom. "
                 "Completely BLANK FACE: no eyes, no eyebrows, no mouth (keep only the small nose, the ears and the cheek blush). "
                 "Completely BALD smooth scalp, no hair at all."),
        "torso": (PRO, f"The TORSO of {who} from the reference, front view, from the base of the neck down to the crotch, "
                  f"wearing {UNDER[age]}. NO head, NO arms (round skin shoulder caps where the arms attach), NO legs "
                  "at all: the drawing ENDS at the bottom hem of the underwear, absolutely NO thighs, NO legs, NO feet)."),
        "torso_chunky": (PRO, f"A much CHUBBIER, wider, rounder version of the TORSO of {who}, front view, from the base of the neck "
                         f"down to the crotch, wearing {UNDER[age]}, big round belly. NO head, NO arms; the drawing ENDS at the "
                         "bottom hem of the underwear, absolutely NO thighs, NO legs, NO feet."),
        "arm": (FLASH, f"ONE single right ARM of {who}, bare skin, from the shoulder to the wrist, NO hand, "
                "hanging perfectly straight down vertically, shoulder at the top, wrist at the bottom, rounded caps at both ends."),
        "hand_open": (FLASH, f"ONE single right HAND of {who}, open relaxed hand with fingers spread, palm facing the viewer, "
                      "wrist at the top, fingers pointing DOWN."),
        "hand_fist": (FLASH, f"ONE single right HAND of {who}, tight clenched FIST, wrist at the top, knuckles pointing DOWN."),
        "hand_point": (FLASH, f"ONE single right HAND of {who}, pointing with the index finger, wrist at the top, index finger pointing DOWN."),
        "leg": (FLASH, f"ONE single LEG of {who}, bare skin, from the thigh to the ankle, NO foot, "
                "perfectly straight vertical, thigh at the top, ankle at the bottom, rounded caps at both ends."),
        "foot": (FLASH, f"ONE single bare FOOT of {who}, front three-quarter view, ankle stub at the top, toes at the bottom."),
        "smear": (FLASH, f"An animation SMEAR FRAME of the right arm of {who} punching to the RIGHT: the arm stretched into a long "
                  "horizontal rubbery motion smear ending in a fist on the right, with two ghost fists along the smear, "
                  "Spider-Verse style, shoulder end at the LEFT."),
        # face swaps
        "eyes_open": (FLASH, f"ONLY the pair of EYES of {who} (both eyes side by side, NO ears, NO skin, no eyebrows drawn on them, no face, no skin, no eyebrows), big expressive cartoon eyes looking forward. ABSOLUTELY NO EYEBROWS and nothing drawn above the eyes: only the two eyeballs with their outlines."),
        "eyes_blink": (FLASH, f"ONLY the pair of CLOSED EYES of {who} (both eyes side by side, NO ears, NO skin, no eyebrows drawn on them as curved closed eyelid lines with lashes, no face, no skin, no eyebrows)."),
        "eyes_wide": (FLASH, f"ONLY the pair of terrified WIDE EYES of {who} (both eyes side by side, NO ears, NO skin, no eyebrows drawn on them, huge whites, tiny shaking pupils, no face, no skin, no eyebrows)."),
        "eyes_narrow": (FLASH, f"ONLY the pair of sneaky NARROWED EYES of {who} (both eyes side by side, NO ears, NO skin, no eyebrows drawn on them, half-lidded and glancing sideways, no face, no skin, no eyebrows)."),
        "eyes_happy": (FLASH, f"ONLY the pair of HAPPY SQUINTING EYES of {who} (both eyes side by side, NO ears, NO skin, no eyebrows drawn on them as upside-down U arcs, no face, no skin, no eyebrows)."),
        "eyes_hurt": (FLASH, f"ONLY the pair of HURT EYES of {who} (both eyes side by side, NO ears, NO skin, no eyebrows drawn on them squeezed shut as > < shapes with a tear, no face, no skin, no eyebrows)."),
        "brows_neutral": (FLASH, f"ONLY the pair of EYEBROWS of {who}, relaxed neutral (two thick separate ink brow strokes, nothing else)."),
        "brows_angry": (FLASH, f"ONLY the pair of ANGRY determined EYEBROWS of {who}, slanted down to the middle (two thick separate brow strokes, nothing else)."),
        "brows_worried": (FLASH, f"ONLY the pair of WORRIED scared EYEBROWS of {who}, slanted up in the middle (two thick separate brow strokes, nothing else)."),
        "brows_raised": (FLASH, f"ONLY the pair of RAISED surprised EYEBROWS of {who}, high arched (two thick separate brow strokes, nothing else)."),
        "mouth_closed": (FLASH, f"ONLY the MOUTH of {who}: closed neutral mouth, a simple short line. No face, no skin around it, no nose."),
        "mouth_open": (FLASH, f"ONLY the MOUTH of {who}: open talking mouth, medium open. No face, no skin around it, no nose."),
        "mouth_o": (FLASH, f"ONLY the MOUTH of {who}: small round O-shaped mouth (oo sound). No face, no skin around it, no nose."),
        "mouth_wide": (FLASH, f"ONLY the MOUTH of {who}: wide open mouth (aah sound), showing tongue and teeth. No face, no skin around it, no nose."),
        "mouth_smile": (FLASH, f"ONLY the MOUTH of {who}: big happy toothy grin. No face, no skin around it, no nose."),
        "mouth_frown": (FLASH, f"ONLY the MOUTH of {who}: sad wobbly frown. No face, no skin around it, no nose."),
        "mouth_tongue": (FLASH, f"ONLY the MOUTH of {who}: cheeky mouth sticking the tongue out (raspberry). No face, no skin around it, no nose."),
        "mouth_scream": (FLASH, f"ONLY the MOUTH of {who}: huge screaming mouth, very tall open, wobbling uvula. No face, no skin around it, no nose."),
        # customization swaps
        "outfit_onesie": (FLASH, TINT + f"ONLY the body part of a cosy zip-up ONESIE sized for {who}: the torso piece from neck to crotch, "
                          "with a zip line and a round collar, short round shoulder caps, NO sleeves, NO legs, NO person inside, NO head."),
        "outfit_onesie__arm": (FLASH, TINT + f"ONLY one SLEEVE of a cosy onesie sized for {who}, a straight vertical tube from shoulder to a ribbed cuff, no arm, no hand, no person."),
        "outfit_onesie__leg": (FLASH, TINT + f"ONLY one LEG of a cosy onesie sized for {who}, a straight vertical tube from the thigh to a ribbed ankle cuff, no leg, no foot, no person."),
        "outfit_onesie__chunky": (FLASH, TINT + f"ONLY the body part of a cosy zip-up ONESIE for a very CHUBBY wide version of {who}: "
                                  "big round belly torso piece from neck to crotch, zip line, round collar, NO sleeves, NO legs, NO person, NO head."),
        "outfit_pajamas": (FLASH, TINT + f"ONLY the top of a button-up PAJAMA shirt sized for {who}: torso piece from neck to hips with a collar, "
                           "buttons and a chest pocket, short round shoulder caps, NO sleeves, NO person, NO head."),
        "outfit_pajamas__arm": (FLASH, TINT + f"ONLY one SLEEVE of a button-up pajama shirt sized for {who}, a straight vertical loose tube from shoulder to cuff, no arm, no hand, no person."),
        "outfit_pajamas__leg": (FLASH, TINT + f"ONLY one leg of loose PAJAMA trousers sized for {who}, a straight vertical tube from the thigh to the ankle hem, no leg, no foot, no person."),
        "hair_tuft_1": (FLASH, TINT + f"ONLY a single small flame-shaped curl of HAIR, like one cowlick, about the size of a thumb, drawn alone on the background. NO head, NO face, NO person, NO baby: just the little hair curl."),
        "hair_tuft_2": (FLASH, TINT + f"ONLY a messy crown of short spiky HAIR for the top of the head of {who}, seen from the front, wide as a head, no head, no face, NO outline of a head or face under the hair, only the hair itself."),
        "hair_tuft_3": (FLASH, TINT + f"ONLY a very TALL wild pompadour quiff of HAIR for the top of the head of {who}, seen from the front, no head, no face, NO outline of a head or face under the hair, only the hair itself."),
        "hat_beanie": (FLASH, f"ONLY a knitted BEANIE hat with a pom-pom, striped grape purple and tangerine, front view, sized for the head of {who}, no head, no face, NO outline of a head or face under the hair, only the hair itself."),
        "hat_bow": (FLASH, f"ONLY a big hot-pink polka-dot hair BOW, front view, sized for the head of {who}, no head, no hair."),
        "hat_dino": (FLASH, f"ONLY a lime-green DINOSAUR HOOD seen from the front, a round hood with spikes on top, two big cartoon dino eyes and "
                     f"little teeth around the rim, sized to frame the head of {who}; the centre where the face goes is an empty hole "
                     "showing the green background. No head, no face, no person."),
    }
    return s


PER_AGE = ["head", "torso", "arm", "leg", "smear", "torso_chunky", "outfit_onesie", "outfit_pajamas", "outfit_onesie__chunky"]
GROUP = ["eyes_", "brows_", "mouth_", "hand_", "foot", "__arm", "__leg"]   # shared by baby+toddler and by kid+teen+adult
ALL_AGES = ["hair_", "hat_"]                                                # shared by every age (scaled per head)


def source_age(age: str, name: str) -> str:
    """Which age's raw generation a part is built from (D211)."""
    if any(name.startswith(p) for p in ALL_AGES):
        return "baby"
    if any(p in name for p in GROUP):
        return "baby" if age in ("baby", "toddler") else "teen"
    return age


def job(age: str, name: str) -> dict:
    model, text = specs(age)[name]
    prompt = f"{style.STYLE} {style.PART_RULES} {text} Match the reference character's proportions and ink style. {style.KEY_BG}"
    return dict(prompt=prompt, out=RAW / age / "parts" / f"{name}.png", refs=[RAW / age / "master_raw.png"], model=model, tries=10000)


def plan() -> list[dict]:
    names = list(specs("baby"))
    order: list[tuple[str, str]] = []
    first = ["head", "torso", "arm", "leg", "foot", "hand_open", "hand_fist", "hand_point", "smear"]
    rest = [n for n in names if n not in first]
    for a in AGES:  # age by age, so each finished age can ship (D294)
        for n in first + rest:
            order.append((source_age(a, n), n))
    seen, out = set(), []
    for a, n in order:
        if (a, n) not in seen:
            seen.add((a, n))
            out.append(job(a, n))
    return out


if __name__ == "__main__":
    allj = plan()
    print("jobs", len(allj), flush=True)
    res = many(allj, workers=int(sys.argv[1]) if len(sys.argv) > 1 else 4)
    print("done", sum(1 for r in res if r), "of", len(allj), flush=True)



