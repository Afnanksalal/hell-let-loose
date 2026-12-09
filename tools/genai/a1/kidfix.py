"""Regenerate the kid master in the shared rig pose (first try came back in a fighting stance)."""
from common import *
import masters

d = ("an 8-year-old kid, head about 1/4 of total height, scrappy and skinny, wearing a plain white t-shirt "
     "and plain grey shorts, barefoot")
p = (style.STYLE + " " + masters.BASE.format(desc=d, expr="scheming cheeky smirk")
     + " IMPORTANT: copy the standing rig pose of the SECOND reference image: arms hang down at the sides with open hands, "
       "NOT raised, NOT fists, NOT a fighting stance. " + style.KEY_BG)
gen(p, RAW / "kid" / "master_raw.png", refs=[PILOT, RAW / "toddler" / "master_raw.png"], model=PRO, force=True)
