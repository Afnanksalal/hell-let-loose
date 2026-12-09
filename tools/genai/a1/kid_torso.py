"""Regenerate the kid torso, which came back with the arms drawn into it (the arms are their own parts).

Run: HLL_WORKER=int HLL_WORKER_CAP_USD=50 python kid_torso.py, then python build_all.py kid
"""
import shutil

from common import *
import parts

out = RAW / "kid" / "parts" / "torso.png"
keep = RAW / "kid" / "parts" / "torso_with_arms_rejected.png"
if out.exists() and not keep.exists():
    shutil.copy(out, keep)
who = parts.WHO["kid"]
text = (f"The TORSO ONLY of {who} from the reference, front view, from the base of the neck down to the crotch, "
        f"wearing {parts.UNDER['kid']}. The arms are separate drawings and must NOT appear: "
        "the shoulders end in small round skin caps right at the top corners of the shirt, "
        "and both sides of the torso are a clean outline of the shirt with NOTHING hanging beside it. "
        "NO arms, NO elbows, NO hands, NO fists, NO head, NO legs; the drawing ENDS at the bottom hem of the shorts.")
prompt = f"{style.STYLE} {style.PART_RULES} {text} Match the reference character's proportions and ink style. {style.KEY_BG}"
print(gen(prompt, out, refs=[RAW / "kid" / "master_raw.png"], model=FLASH, force=True, tries=3))
