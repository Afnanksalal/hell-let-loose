"""Checks shipped voice and SFX audio: decodes every OGG and reports loudness spread.

    python assets/audio/source/audio_check.py voice   # integrated loudness of every voice clip
    python assets/audio/source/audio_check.py sfx     # peak and decode check of every SFX file

Exits non-zero when a file fails to decode, is silent, or a dialogue clip is more than 3 LU off
-16 LUFS (peaky FX voices sit a little under target because the true-peak limiter holds them).
"""

from __future__ import annotations

import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
import voice_build as vb  # noqa: E402

AUDIO = vb.ROOT / "assets" / "audio"


def main() -> int:
    which = sys.argv[1] if len(sys.argv) > 1 else "voice"
    files = sorted((AUDIO / which).rglob("*.ogg"))
    bad: list[str] = []

    def check(path: Path) -> tuple[Path, float]:
        audio = vb.decode(path)
        if audio.size == 0:
            return path, float("nan")
        if which == "voice":
            return path, vb.measure_lufs(path)
        return path, 20 * np.log10(float(np.abs(audio).max()) + 1e-9)

    with ThreadPoolExecutor(8) as pool:
        results = list(pool.map(check, files))
    values = [v for _, v in results if v == v]
    for path, v in results:
        if v != v or v < -60.0:
            bad.append(f"{path}: does not decode or is silent")
        elif which == "voice" and abs(v - vb.TARGET_LUFS) > 3.0 and "babble" not in path.parts:
            bad.append(f"{path}: {v:.1f} LUFS")
    if values:
        print(f"{len(files)} files, min {min(values):.1f}, max {max(values):.1f}, median {float(np.median(values)):.1f}")
    for line in bad[:40]:
        print(line)
    print(f"{len(bad)} problems")
    return 1 if bad else 0


if __name__ == "__main__":
    raise SystemExit(main())
