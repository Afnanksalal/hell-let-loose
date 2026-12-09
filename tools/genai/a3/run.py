"""Usage: python run.py <step> [boss_id ...]   steps: master, parts, build, sheet"""

from __future__ import annotations

import os
import sys
from pathlib import Path

os.environ.setdefault("HLL_WORKER", "a3")
os.environ.setdefault("HLL_WORKER_CAP_USD", "95")
sys.path.insert(0, str(Path(__file__).resolve().parent))

import common as C  # noqa: E402
from specs_bosses import SPECS  # noqa: E402
from PIL import Image  # noqa: E402


def master_jobs(spec: dict) -> list[tuple]:
    return [(f"{spec['id']}/master", C.master_prompt(spec["concept"]), C.RAW_DIR / spec["id"] / "master.png", None, C.PRO)]


def part_jobs(spec: dict) -> list[tuple]:
    cid, m = spec["id"], C.RAW_DIR / spec["id"] / "master.png"
    jobs = []
    for p in spec["parts"]:
        if p.get("mirror_of"):
            continue
        jobs.append((f"{cid}/{p['id']}", C.part_prompt(p["desc"]), C.RAW_DIR / cid / f"{p['id']}.png", [m], C.PRO if os.environ.get("A3_PRO") else C.FLASH))
    for s in spec["swaps"]:
        for fn, d in s["frames"].items():
            if d is None:
                continue
            model = C.PRO if os.environ.get("A3_PRO") else C.FLASH
            jobs.append((f"{cid}/{s['id']}_{fn}", C.part_prompt(d), C.RAW_DIR / cid / f"{s['id']}_{fn}.png", [m], model))
    return jobs


def sheet(cid: str) -> Path:
    """Contact sheet of the rest pose and key frames of the main anims."""
    import rig_preview as RP
    d = C.CHARS / cid
    outs = [RP.render(d)]
    for a, f in [("battle_idle_p2", 6), ("battle_idle_p3", 6), ("telegraph", 10), ("hurt", 4), ("ko", 14), ("weak_open", 6)]:
        outs.append(RP.render(d, a, f))
    ims = [Image.open(o) for o in outs]
    cell = 360
    sh = Image.new("RGBA", (cell * 4, cell * 2), (40, 30, 60, 255))
    for i, im in enumerate(ims):
        im.thumbnail((cell - 8, cell - 8))
        sh.alpha_composite(im, ((i % 4) * cell + 4, (i // 4) * cell + 4))
    out = C.RAW_DIR / cid / "sheet.png"
    sh.save(out)
    for o in outs[1:]:
        o.unlink()
    return out


if __name__ == "__main__":
    sys.path.insert(0, str(C.HERE.parent))
    step = sys.argv[1]
    ids = sys.argv[2:] or list(SPECS)
    if step in ("master", "parts"):
        jobs = []
        for i in ids:
            jobs += master_jobs(SPECS[i]) if step == "master" else part_jobs(SPECS[i])
        errs = C.run_parallel(jobs, 8)
        print(len(jobs), "jobs;", "errors:", errs)
    elif step == "build":
        for i in ids:
            C.build(SPECS[i])
            print("built", i)
    elif step == "sheet":
        for i in ids:
            print(sheet(i))





