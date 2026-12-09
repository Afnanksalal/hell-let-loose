"""A1 baby art helpers: parallel, retrying generation with logged provenance."""
from __future__ import annotations
import json, os, sys, time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

os.environ.setdefault("HLL_WORKER", "a1")
os.environ.setdefault("HLL_WORKER_CAP_USD", "95")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import genai  # noqa: E402
import style  # noqa: E402
import cutout  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
RAW = Path(r"D:\hll-genai\a1")          # raw generations (not committed)
PRO = "gemini-3-pro-image"
FLASH = "gemini-2.5-flash-image"
AGES = ["baby", "toddler", "kid", "teen", "adult"]
PILOT = Path(r"D:\hll-genai\pilot\baby_master_pro.png")
LOG = RAW / "prov.jsonl"


def gen(prompt: str, out: Path, refs=None, model=FLASH, force=False, tries=3) -> Path | None:
    if out.exists() and not force:
        return out
    last = None
    for i in range(tries):
        try:
            genai.image(prompt, out, refs=refs, model=model, label=f"a1:{out.name}")
            with LOG.open("a", encoding="utf-8") as f:
                f.write(json.dumps({"file": str(out), "model": model, "prompt": prompt[:300], "t": time.time()}) + "\n")
            return out
        except genai.BudgetExceeded:
            raise
        except Exception as e:  # retry
            last = e
            time.sleep(3)
    print("FAILED", out, last)
    return None


def many(jobs, workers=6):
    """jobs: list of dict(prompt,out,refs,model). Returns list of results."""
    with ThreadPoolExecutor(workers) as ex:
        return list(ex.map(lambda j: gen(**j), jobs))
