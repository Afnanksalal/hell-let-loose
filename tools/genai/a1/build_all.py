"""Rebuild every age rig, its previews and portraits: python build_all.py [age ...]"""
import sys

import build
import portraits
import rig_check

ages = sys.argv[1:] or build.AGES
for a in ages:
    build.build(a, True)
    portraits.make(a)
    probs = rig_check.check(build.ROOT / "assets" / "characters" / f"base_{a}")
    print(a, "OK" if not probs else probs, flush=True)
