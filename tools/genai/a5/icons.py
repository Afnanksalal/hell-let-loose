"""A5 icon generator: one icon per paid call, chroma-keyed to transparent PNG."""
from __future__ import annotations

import concurrent.futures as cf
import os
import pathlib
import random
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
os.environ.setdefault("HLL_WORKER", "a5")
os.environ.setdefault("HLL_WORKER_CAP_USD", "40")
import cutout  # noqa: E402
import genai  # noqa: E402
from PIL import Image  # noqa: E402
from style import KEY_BG, STYLE  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[3]
RAW = pathlib.Path(r"D:\hll-genai\a5\raw")
OUT = ROOT / "assets" / "ui"
ICON_RULES = (
    "This is ONE game UI icon: a single object, centred, filling about 80% of a square frame with even margin, "
    "fully inside the frame, slightly tilted for energy, NO hands or characters unless the subject is one. "
    "Bold simple shape with a strong silhouette that stays readable when shrunk to 64 pixels, thick dark-purple outline, "
    "no text, no letters, no numbers, no border or card behind it, no ground shadow."
)


def image(prompt: str, out: pathlib.Path, model: str = "gemini-2.5-flash-image", aspect: str = "1:1", label: str = "") -> pathlib.Path:
    """genai.image with patient retries on 429. A rate-limited call is not billed, so the reservation is returned."""
    for attempt in range(30):
        try:
            return genai.image(prompt, out, model=model, aspect=aspect, label=label)
        except (OSError, TimeoutError):
            time.sleep(1 + random.random() * 4)
        except genai.GenError as e:
            if not str(e).startswith("429"):
                raise
            try:
                genai._reserve(model, -genai.PRICE[model], "refund 429 " + label)
            except OSError:
                pass
            time.sleep(6 + random.random() * 14 + attempt * 4)
    raise genai.GenError("429 persistent")


def prompt(desc: str) -> str:
    return f"{STYLE}\n{ICON_RULES}\nSubject: {desc}\n{KEY_BG}"


def make(rel: str, desc: str, model: str = "gemini-2.5-flash-image", size: int = 256, force: bool = False) -> str:
    dst = OUT / rel
    if dst.exists() and not force:
        return "skip " + rel
    raw = RAW / (rel.replace("/", "__").removesuffix(".png") + f"_{model[7:12]}.png")
    if not raw.exists() or force:
        image(prompt(desc), raw, model=model, label="a5 " + rel)
    tmp = raw.with_suffix(".cut.png")
    cutout.cut(raw, tmp, pad=2)
    im = Image.open(tmp).convert("RGBA")
    side = max(im.size)
    sq = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    sq.paste(im, ((side - im.width) // 2, (side - im.height) // 2))
    sq = sq.resize((int(size * 0.94),) * 2, Image.Resampling.LANCZOS)
    fin = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    fin.paste(sq, ((size - sq.width) // 2, (size - sq.height) // 2))
    dst.parent.mkdir(parents=True, exist_ok=True)
    fin.save(dst, optimize=True)
    return "ok " + rel


def run(jobs: list[tuple], workers: int = 3) -> None:
    with cf.ThreadPoolExecutor(workers) as ex:
        futs = {ex.submit(make, *j): j for j in jobs}
        for f in cf.as_completed(futs):
            try:
                print(f.result(), flush=True)
            except genai.BudgetExceeded as e:
                print("BUDGET", e, flush=True)
                ex.shutdown(cancel_futures=True)
                return
            except Exception as e:
                print("FAIL", futs[f][0], str(e)[:150], flush=True)
