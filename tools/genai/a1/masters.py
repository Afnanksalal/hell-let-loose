from common import *

AGE = {
 "baby": ("a chubby 1-year-old baby, head is about HALF of the total height, tiny stubby limbs, wearing only a plain white diaper", "huge head, stubby arms and legs, one tooth grin"),
 "toddler": ("a 3-year-old toddler, head about 1/3 of total height, chubby round belly, short limbs, wearing only a plain white diaper", "wild chaotic energy, gap-toothed grin"),
 "kid": ("an 8-year-old kid, head about 1/4 of total height, scrappy and skinny with scabbed knees, wearing only plain blue briefs", "scheming cheeky smirk"),
 "teen": ("a 15-year-old teenager, head about 1/5 of total height, lanky long limbs, awkward posture, wearing only plain grey shorts and no shirt", "dry deadpan unimpressed look"),
 "adult": ("a tired 35-year-old adult, head about 1/6 of total height, sturdy broad build, wearing only plain grey boxer shorts and no shirt", "tired but kind half smile"),
}
BASE = ("The SAME character as the reference image (same face shape, same orange spiky tuft of hair, same pink/peach skin, same ink style), "
        "but at a different age: {desc}. Expression: {expr}. "
        "Pose: straight-on FRONT view, perfectly symmetrical standing rig pose, feet apart, both arms hanging slightly away from the body with open relaxed hands, "
        "so every limb is clearly separated from the torso. Full body head to toe visible with margin. Bare skin everywhere except the underwear mentioned, no pacifier, no hood, no hat. ")
def jobs():
    j = []
    for a, (d, e) in AGE.items():
        j.append(dict(prompt=style.STYLE + " " + BASE.format(desc=d, expr=e) + style.KEY_BG, out=RAW / a / "master_raw.png", refs=[PILOT], model=PRO))
    return j
if __name__ == "__main__":
    many(jobs())
