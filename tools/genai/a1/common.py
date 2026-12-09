"""A1 baby art helpers: parallel, retrying generation with logged provenance."""
from __future__ import annotations
import json, os, random, sys, time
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
DEADLINE = float(os.environ.get("A1_DEADLINE", "0") or 0) or time.time() + 3600
def _fast_post(url, body, timeout=300):
    """genai._post without the long 429 backoff: a quota refusal moves on to another region at once."""
    import requests
    last = ""
    for attempt in range(3):
        r = requests.post(url, headers=genai._headers(), json=body, timeout=timeout)
        if r.status_code == 200:
            return dict(r.json())
        last = f"{r.status_code} {r.text[:400]}"
        if r.status_code in (500, 503, 504):
            time.sleep(5)
            continue
        break
    raise genai.GenError(last)


genai._post = _fast_post
REGIONS = ["us-east4", "europe-west4", "us-west1", "us-east1", "europe-west1", "us-central1"]


def gen(prompt: str, out: Path, refs=None, model=FLASH, force=False, tries=3) -> Path | None:
    if out.exists() and not force:
        return out
    last = None
    for i in range(tries):
        # Spread flash calls over regional endpoints of the same project and model: each region has its
        # own per-minute quota, and the fleet saturates us-central1 (D293). Same price, same billing.
        genai.VERTEX = (f"https://{REGIONS[(i + hash(out.name)) % len(REGIONS)]}-aiplatform.googleapis.com/v1/projects/"
                        f"{genai.PROJECT}/locations/{REGIONS[(i + hash(out.name)) % len(REGIONS)]}/publishers/google/models")
        try:
            genai.image(prompt, out, refs=refs, model=model, label=f"a1:{out.name}")
            with LOG.open("a", encoding="utf-8") as f:
                f.write(json.dumps({"file": str(out), "model": model, "prompt": prompt[:300], "t": time.time()}) + "\n")
            return out
        except genai.BudgetExceeded:
            raise
        except Exception as e:  # retry
            last = e
            if str(e).startswith("429"):
                # quota refusal: Google does not bill it, so give the reservation back
                genai._reserve(model, -genai.PRICE[model], f"refund a1:{out.name} (429)")
                if model == PRO and i >= 0:
                    model = FLASH  # pro quota saturated by the fleet: fall back to flash (D292)
            if time.time() > DEADLINE:
                break
            time.sleep(8 + random.random() * 12)
    print("FAILED", out, last)
    return None


def many(jobs, workers=6):
    """jobs: list of dict(prompt,out,refs,model). Returns list of results."""
    with ThreadPoolExecutor(workers) as ex:
        return list(ex.map(lambda j: gen(**j), jobs))
