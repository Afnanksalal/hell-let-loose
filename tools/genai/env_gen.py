"""Generate A4 environment art into D:/hll-genai/a4/raw (skips files that exist).

usage: python env_gen.py props|rooms|stages|all [name-filter] [--model flash]
Env: HLL_WORKER=a4 HLL_WORKER_CAP_USD=55
"""

from __future__ import annotations

import sys
import threading
import random
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import env_jobs as J  # noqa: E402
import genai  # noqa: E402

RAW = Path(r"D:\hll-genai\a4\raw")
REF = Path(r"D:\hll-genai\a4\ref")
stop = threading.Event()


def run(jobs: list[tuple[str, str, list[Path], str]], model: str) -> None:
    def one(job: tuple[str, str, list[Path], str]) -> str:
        name, prompt, refs, aspect = job
        out = RAW / f"{name}.png"
        if out.exists() or stop.is_set():
            return f"skip {name}"
        layered = name.endswith(("_mid", "_fore")) or (name.startswith("stage/") and not name.endswith("_back"))
        if layered and not refs[0].exists():
            return f"wait {name} (no back plate yet)"
        usd = genai.PRICE[model]
        for attempt in range(400):
            try:
                genai.image(prompt, out, refs=[r for r in refs if r.exists()], model=model, aspect=aspect, label=f"a4 {name}")
                return f"ok {name}"
            except genai.BudgetExceeded as e:
                stop.set()
                return f"BUDGET {name}: {e}"
            except genai.GenError as e:
                if str(e).lstrip()[:3] == "429":
                    # Quota errors are not billed: give the reservation back, wait, retry.
                    genai._reserve(model, -usd, f"refund 429 a4 {name}")
                    time.sleep(random.uniform(6, 20))
                    continue
                return f"FAIL {name}: {str(e)[:160]}"
            except Exception as e:  # noqa: BLE001
                return f"FAIL {name}: {str(e)[:160]}"
        return f"FAIL {name}: quota"

    with ThreadPoolExecutor(max_workers=8) as ex:
        for line in ex.map(one, jobs):
            print(line, flush=True)


def prop_jobs() -> list:
    out = []
    for pid, (w, h, _d, _wall) in J.PROPS.items():
        ref = REF / f"{pid}.png"
        out.append((f"prop/{pid}", J.prop_prompt(pid, ref.exists()), [ref], J.nearest_aspect(w, h)))
    return out


def room_jobs(layer: str) -> list:
    out = []
    for room in J.ROOMS:
        asp = J.ROOM_ASPECT.get(room, "16:9")
        for night in (False, True):
            tag = "night" if night else "day"
            back = RAW / f"room/{room}_{tag}_back.png"
            day_back = RAW / f"room/{room}_day_back.png"
            old = REF / f"room_{room}_{tag}.png"
            if layer == "back":
                if night:
                    refs = [day_back, old]
                else:
                    refs = [old]
                out.append((f"room/{room}_{tag}_back", J.room_back_prompt(room, night, old.exists()), refs, asp))
            elif layer == "mid":
                out.append((f"room/{room}_{tag}_mid", J.room_mid_prompt(room, night), [back], asp))
            else:
                out.append((f"room/{room}_{tag}_fore", J.room_fore_prompt(room, night), [back], asp))
    return out


def stage_jobs(layer: str) -> list:
    out = []
    for sid, d in J.STAGES.items():
        back = RAW / f"stage/{sid}_back.png"
        old = REF / f"{sid}.png"
        if layer == "back":
            out.append((f"stage/{sid}_back", J.stage_back_prompt(sid, old.exists()), [old], "16:9"))
        elif layer == "floor":
            out.append((f"stage/{sid}_floor", J.stage_floor_prompt(sid), [back], "16:9"))
        else:
            for pid, desc, _anim in d["pieces"]:
                out.append((f"stage/{sid}_{pid}", J.stage_piece_prompt(sid, desc), [back], "1:1"))
    return out


if __name__ == "__main__":
    what = sys.argv[1]
    filt = sys.argv[2] if len(sys.argv) > 2 and not sys.argv[2].startswith("--") else ""
    model = "gemini-2.5-flash-image" if "--flash" in sys.argv else "gemini-3-pro-image"
    jobs: list = []
    if what in ("props", "all"):
        jobs += prop_jobs()
    if what in ("roomback", "all"):
        jobs += room_jobs("back")
    if what in ("roommid", "all"):
        jobs += room_jobs("mid")
    if what in ("roomfore", "all"):
        jobs += room_jobs("fore")
    if what in ("stageback", "all"):
        jobs += stage_jobs("back")
    if what in ("stagefloor", "all"):
        jobs += stage_jobs("floor")
    if what in ("stagepieces", "all"):
        jobs += stage_jobs("pieces")
    jobs = [j for j in jobs if filt in j[0]]
    print(len(jobs), "jobs", flush=True)
    run(jobs, model)
    print("spent", genai.spent_usd())



