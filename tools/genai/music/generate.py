"""Generate the raw Lyria clips for every track in catalog.py.

    HLL_WORKER=m HLL_WORKER_CAP_USD=30 python tools/genai/music/generate.py [track_id ...]

Clips land in D:\\hll-genai\\music-raw\\<track>\\clip_<seed>.wav and are never regenerated:
an existing file is skipped, so a crash or a rerun costs nothing extra.
"""

from __future__ import annotations

import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import genai  # noqa: E402
from catalog import BY_ID, TRACKS, Track  # noqa: E402

RAW = Path(r"D:\hll-genai\music-raw")


def clip_path(track: Track, index: int) -> Path:
    return RAW / track.id / f"clip_{track.seed + index}.wav"


def one(track: Track, index: int) -> str:
    out = clip_path(track, index)
    if out.exists() and out.stat().st_size > 100_000:
        return f"have {out.name}"
    try:
        genai.music(track.full_prompt(), out, negative=track.negative(), seed=track.seed + index, label=f"m {track.id} #{index}")
    except genai.BudgetExceeded as e:
        return f"BUDGET {track.id}#{index}: {e}"
    except genai.GenError as e:
        return f"ERROR {track.id}#{index}: {e}"
    return f"made {track.id}/{out.name}"


def main(ids: list[str]) -> int:
    tracks = [BY_ID[i] for i in ids] if ids else TRACKS
    jobs = [(t, i) for t in tracks for i in range(t.clips)]
    stop = False
    with ThreadPoolExecutor(max_workers=4) as pool:
        for line in pool.map(lambda j: one(*j), jobs):
            print(line, flush=True)
            if line.startswith("BUDGET"):
                stop = True
    print(f"spent ${genai.spent_usd():.2f}")
    return 1 if stop else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
