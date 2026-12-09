"""Google generative AI client for Hell Let Loose asset production.

Every paid call goes through ``_paid_call``. It reserves the estimated cost in a
shared, file-locked ledger before the request and refuses once the cap is hit,
so parallel workers can never overspend together.

Project: My First Project (billing account carries the GFS and welcome credits).
"""

from __future__ import annotations

import base64
import json
import os
import subprocess
import time
import uuid
from pathlib import Path
from typing import Any

import requests

PROJECT = "project-f262e754-ce96-4f0c-b24"
LOCATION = "us-central1"
VERTEX = (
    f"https://{LOCATION}-aiplatform.googleapis.com/v1/projects/{PROJECT}"
    f"/locations/{LOCATION}/publishers/google/models"
)
VERTEX_GLOBAL = (
    f"https://aiplatform.googleapis.com/v1/projects/{PROJECT}"
    "/locations/global/publishers/google/models"
)

LEDGER_DIR = Path(os.environ.get("HLL_GENAI_LEDGER", r"D:\hll-genai"))
LEDGER = LEDGER_DIR / "spend-ledger.jsonl"
LOCK = LEDGER_DIR / "spend.lock"
CAP_USD = float(os.environ.get("HLL_GENAI_CAP_USD", "450"))

# Conservative list prices in USD per call. Rounded up on purpose.
PRICE = {
    "gemini-2.5-flash-image": 0.04,
    "gemini-3-pro-image": 0.14,
    "lyria-002": 0.06,
    "tts-chirp3-hd-per-char": 0.00003,
    "gemini-2.5-flash-text": 0.005,
}


class BudgetExceeded(RuntimeError):
    """Raised before a call that would push total spend past the cap."""


class GenError(RuntimeError):
    """Raised when the API returns an error or no usable payload."""


_token: dict[str, Any] = {"value": "", "at": 0.0}


def _access_token() -> str:
    if _token["value"] and time.time() - _token["at"] < 1500:
        return str(_token["value"])
    out = subprocess.run(
        ["gcloud.cmd", "auth", "application-default", "print-access-token"],
        capture_output=True,
        text=True,
        check=True,
        timeout=60,
    )
    _token["value"] = out.stdout.strip()
    _token["at"] = time.time()
    return str(_token["value"])


def _headers() -> dict[str, str]:
    return {
        "Authorization": f"Bearer {_access_token()}",
        "x-goog-user-project": PROJECT,
        "Content-Type": "application/json",
    }


class _Lock:
    def __enter__(self) -> "_Lock":
        LEDGER_DIR.mkdir(parents=True, exist_ok=True)
        deadline = time.time() + 120
        while True:
            try:
                self.fd = os.open(str(LOCK), os.O_CREAT | os.O_EXCL | os.O_WRONLY)
                return self
            except FileExistsError:
                if time.time() - LOCK.stat().st_mtime > 60:
                    LOCK.unlink(missing_ok=True)
                    continue
                if time.time() > deadline:
                    raise TimeoutError("spend ledger lock held too long")
                time.sleep(0.05)

    def __exit__(self, *exc: object) -> None:
        os.close(self.fd)
        LOCK.unlink(missing_ok=True)


def spent_usd() -> float:
    if not LEDGER.exists():
        return 0.0
    total = 0.0
    for line in LEDGER.read_text(encoding="utf-8").splitlines():
        if line.strip():
            total += float(json.loads(line)["usd"])
    return total


def _reserve(kind: str, usd: float, label: str) -> None:
    with _Lock():
        total = spent_usd()
        if usd > 0 and total + usd > CAP_USD:
            raise BudgetExceeded(f"cap ${CAP_USD:.2f} reached (spent ${total:.2f})")
        worker = os.environ.get("HLL_WORKER", "main")
        wcap = float(os.environ.get("HLL_WORKER_CAP_USD", "0") or 0)
        if usd > 0 and wcap > 0:
            mine = sum(
                float(json.loads(x)["usd"])
                for x in LEDGER.read_text(encoding="utf-8").splitlines()
                if x.strip() and json.loads(x).get("worker") == worker
            ) if LEDGER.exists() else 0.0
            if mine + usd > wcap:
                raise BudgetExceeded(f"worker {worker} share ${wcap:.2f} reached (spent ${mine:.2f})")
        entry = {
            "id": uuid.uuid4().hex,
            "t": time.strftime("%Y-%m-%dT%H:%M:%S"),
            "kind": kind,
            "usd": round(usd, 5),
            "label": label,
            "worker": os.environ.get("HLL_WORKER", "main"),
        }
        with LEDGER.open("a", encoding="utf-8") as f:
            f.write(json.dumps(entry) + "\n")


# Projects on the same credit-backed billing account. Quota is per project, so
# a 429 on one moves the call to the next. Never add the devfest project.
PROJECTS = [PROJECT, "sharp-sandbox-323410"]
_proj_i = {"i": 0}


def _post(url: str, body: dict[str, Any], timeout: int = 300) -> dict[str, Any]:
    last = ""
    for attempt in range(8):
        proj = PROJECTS[_proj_i["i"] % len(PROJECTS)]
        u = url.replace(f"/projects/{PROJECT}/", f"/projects/{proj}/")
        h = _headers()
        h["x-goog-user-project"] = proj
        r = requests.post(u, headers=h, json=body, timeout=timeout)
        if r.status_code == 200:
            return dict(r.json())
        last = f"{r.status_code} {r.text[:400]}"
        if r.status_code == 429:
            _proj_i["i"] += 1
            time.sleep(min(30, 2 * 2 ** (attempt // len(PROJECTS))))
            continue
        if r.status_code in (500, 503, 504):
            time.sleep(min(60, 4 * 2**attempt))
            continue
        break
    raise GenError(last)


def _paid_call(kind: str, usd: float, label: str, url: str, body: dict[str, Any]) -> dict[str, Any]:
    _reserve(kind, usd, label)
    try:
        return _post(url, body)
    except GenError as e:
        # A rejected request (4xx) is not billed; give the reservation back.
        if str(e)[:3] in {"400", "403", "404"}:
            _reserve(kind, -usd, f"refund {label}")
        raise


def image(
    prompt: str,
    out: Path,
    refs: list[Path] | None = None,
    model: str = "gemini-2.5-flash-image",
    aspect: str = "1:1",
    label: str = "",
) -> Path:
    """Generate one image, optionally conditioned on reference images."""
    parts: list[dict[str, Any]] = []
    for ref in refs or []:
        parts.append(
            {"inlineData": {"mimeType": "image/png", "data": base64.b64encode(ref.read_bytes()).decode()}}
        )
    parts.append({"text": prompt})
    body = {
        "contents": [{"role": "user", "parts": parts}],
        "generationConfig": {
            "responseModalities": ["IMAGE"],
            "imageConfig": {"aspectRatio": aspect},
        },
    }
    base = VERTEX_GLOBAL if "3-pro" in model else VERTEX
    data = _paid_call(model, PRICE[model], label or out.name, f"{base}/{model}:generateContent", body)
    for cand in data.get("candidates", []):
        for part in cand.get("content", {}).get("parts", []):
            inline = part.get("inlineData")
            if inline and inline.get("data"):
                out.parent.mkdir(parents=True, exist_ok=True)
                out.write_bytes(base64.b64decode(inline["data"]))
                return out
    raise GenError(f"no image returned: {json.dumps(data)[:400]}")


def music(prompt: str, out: Path, negative: str = "", seed: int | None = None, label: str = "") -> Path:
    """Generate one ~30 s instrumental WAV clip with Lyria."""
    inst: dict[str, Any] = {"prompt": prompt}
    if negative:
        inst["negative_prompt"] = negative
    if seed is not None:
        inst["seed"] = seed
    data = _paid_call("lyria-002", PRICE["lyria-002"], label or out.name, f"{VERTEX}/lyria-002:predict", {"instances": [inst], "parameters": {}})
    preds = data.get("predictions", [])
    if not preds:
        raise GenError(f"no audio returned: {json.dumps(data)[:400]}")
    b64 = preds[0].get("bytesBase64Encoded") or preds[0].get("audioContent")
    if not b64:
        raise GenError(f"no audio bytes: {list(preds[0].keys())}")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(base64.b64decode(b64))
    return out


def speech(text: str, voice: str, out: Path, rate: float = 1.0, pitch: float = 0.0, label: str = "") -> Path:
    """Synthesize one voice line with Cloud Text-to-Speech (WAV, 24 kHz)."""
    usd = max(1, len(text)) * PRICE["tts-chirp3-hd-per-char"]
    audio: dict[str, Any] = {"audioEncoding": "LINEAR16", "sampleRateHertz": 24000, "speakingRate": rate}
    if "Chirp" not in voice:
        audio["pitch"] = pitch
    body = {
        "input": {"text": text},
        "voice": {"languageCode": "-".join(voice.split("-")[:2]), "name": voice},
        "audioConfig": audio,
    }
    data = _paid_call("tts", usd, label or out.name, "https://texttospeech.googleapis.com/v1/text:synthesize", body)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(base64.b64decode(data["audioContent"]))
    return out


if __name__ == "__main__":
    print(f"spent ${spent_usd():.2f} of ${CAP_USD:.2f}")

