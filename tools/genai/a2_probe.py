"""Probe which Vertex locations accept a flash image call right now (unbilled when 429/404)."""

import sys
import time
from pathlib import Path

import requests

sys.path.insert(0, str(Path(__file__).parent))
import genai  # noqa: E402

body = {"contents": [{"role": "user", "parts": [{"text": "a small red ball on flat pure green background"}]}],
        "generationConfig": {"responseModalities": ["IMAGE"], "imageConfig": {"aspectRatio": "1:1"}}}
for loc in sys.argv[1:]:
    url = (f"https://{loc}-aiplatform.googleapis.com/v1/projects/{genai.PROJECT}/locations/{loc}"
           "/publishers/google/models/gemini-2.5-flash-image:generateContent")
    t = time.time()
    genai._reserve("gemini-2.5-flash-image", 0.04, f"a2 probe {loc}")
    r = requests.post(url, headers=genai._headers(), json=body, timeout=120)
    if r.status_code != 200:
        genai._reserve("gemini-2.5-flash-image", -0.04, f"refund a2 probe {loc} {r.status_code}")
    print(loc, r.status_code, round(time.time() - t, 1), r.text[:80].replace("\n", " ") if r.status_code != 200 else "")
